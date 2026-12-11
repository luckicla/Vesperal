-- Mazo y baraja de póker de cada jugador EN LA SALA (servidor 0037: room_set_loadout, room_state().members[].loadout).
-- Cada uno elige, sin salir de la sala:
--   * su mazo: el mazo online guardado (Álbum de Vesperal Online) o un MAZO TEMPORAL solo para esta partida, que se monta
--     aquí mismo con las cartas de su colección y las normas de la sala (10 a 17 cartas, máx. 3 copias, nunca más de las que
--     tiene, rareza máxima de la sala) y que no se guarda en sus mazos salvo que lo pida;
--   * su baraja de póker: cualquiera de las compradas (o la clásica).
-- Si el anfitrión fija el mazo (Aleatorio) o la baraja de póker, esa parte se bloquea con un aviso.
-- Lo elegido se manda al servidor al momento; el servidor lo valida y es lo que se usa al empezar.
--
--   local Ld = require("online.loadout")
--   Ld.bind(app, {room_id =, rules = fn() -> normas, members = fn() -> miembros, apply = fn(room_state), tag = "lb"})
--   Ld.sync(room_state)                 -- en cada estado nuevo de la sala (lee my_loadout)
--   Ld.chip(app, member, x, y, h, {mine = bool, compact = bool, clip = vp}) -> ancho (el icono del mazo y la caja de la baraja)
--   Ld.open(app)                        -- panel de elección encima de la sala
--   Ld.openEditor(app)                  -- editor del mazo temporal encima de la sala
--   Ld.problem(app, member)             -- por qué el mazo de ese miembro no vale con las normas (o nil)
require("online.i18n")
local T = require("ui.theme")
local V = require("ui.cardview")
local U = require("ui.common")
local C = require("data.cards")
local PK = require("data.poker")
local Mz = require("logic.mazo")
local O = require("ui.ordenar")
local OO = require("online.offline_only")      -- cartas solo offline: en gris y con aviso
local Api = require("online.api")
local Err = require("online.errors")
local I = require("online.i18n")
local g = love.graphics

local Ld = {}

local ctx = {}          -- sala atada: room_id, rules(), members(), apply(state), tag
local sel = {deck = "saved", temp = nil, poker = nil}   -- lo elegido (lo que se ha mandado o se va a mandar)
local net = {seq = 0, busy = false, err = nil}
local ed = nil          -- editor abierto: {list, filter, scroll, target, save}

local function copy(t) local r = {}; for i, v in ipairs(t or {}) do r[i] = v end; return r end

-- Normas y datos -------------------------------------------------------------------------------------------------------------
local function rules() return (ctx.rules and ctx.rules()) or {} end
local function deckLocked(r) r = r or rules(); return (r.deck_rule or "own") ~= "own" end
local function pokerLocked(r) r = r or rules(); return (r.poker_deck or "own") ~= "own" end
local function maxRarity(r) r = r or rules(); return tonumber(r.max_rarity) or 4 end
Ld.deckLocked, Ld.pokerLocked = deckLocked, pokerLocked

local function online(app) return Mz.data(app) end
local function ownsPoker(app, id) return id == "clasica" or ((app.data.pokerDecks or {})[id] and true or false) end

-- Barajas de póker que tienes (la clásica siempre), en el orden del Bazar.
function Ld.pokerList(app)
    local out = {}
    for _, d in ipairs(PK.decks) do if ownsPoker(app, d.id) then out[#out + 1] = d end end
    return out
end

local function pokerName(id)
    local d = PK.deckById[id or "clasica"]
    return d and (d.short or d.name) or tostring(id)
end
Ld.pokerName = pokerName

-- Baraja de póker con la que jugarías (la elegida en la sala, si no la guardada para online, si no la clásica).
function Ld.myPoker(app)
    local r = rules()
    if pokerLocked(r) then return r.poker_deck end
    local p = sel.poker or online(app).poker or "clasica"
    if not ownsPoker(app, p) then p = "clasica" end
    return p
end

-- Lista de cartas con la que jugarías ahora (nil si el mazo lo fija la norma).
function Ld.myCards(app)
    if deckLocked() then return nil end
    if sel.deck == "temp" and sel.temp then return sel.temp end
    return online(app).mazo or {}
end

-- ¿Vale esta lista con las normas de la sala? Devuelve nil o el motivo (para el jugador).
function Ld.check(app, list, r)
    r = r or rules()
    list = list or {}
    local n = #list
    if n < Mz.MIN then return I.f("Le faltan cartas: tiene %d y necesita al menos %d.", n, Mz.MIN) end
    if n > Mz.SIZE then return I.f("Tiene %d cartas: caben %d como mucho.", n, Mz.SIZE) end
    local d = online(app)
    local used = {}
    local maxr = maxRarity(r)
    for _, id in ipairs(list) do
        local c = C.byId[id]
        if not c or c.mod then return "Tiene cartas que no valen online." end
        used[id] = (used[id] or 0) + 1
        if used[id] > Mz.available(d, id) then return "Tiene cartas que ya no tienes." end
        if c.rarity > maxr then
            return I.f("Tiene cartas de más rareza de la permitida (%s).", I.tr(C.rarities[maxr].name))
        end
    end
    return nil
end

-- Por qué el mazo de un miembro no vale (el tuyo con tus datos; el de los demás, según lo que diga el servidor).
function Ld.problem(app, m)
    local lo = type(m) == "table" and m.loadout or nil
    if m and m.mine then
        if deckLocked() then return nil end
        return Ld.check(app, Ld.myCards(app))
    end
    if type(lo) == "table" and lo.ok == false then return "Su mazo no cumple las normas de la sala." end
    return nil
end

-- Sala atada --------------------------------------------------------------------------------------------------------------------
function Ld.bind(app, o)
    if ctx.room_id ~= o.room_id then
        sel = {deck = "saved", temp = nil, poker = nil}
        net = {seq = 0, busy = false, err = nil}
        ed = nil
    end
    ctx = o
end

function Ld.roomId() return ctx.room_id end
function Ld.busy() return net.busy end
function Ld.selection() return sel end

-- Estado nuevo del servidor: lo mío (my_loadout) manda, salvo mientras se está mandando un cambio.
function Ld.sync(st)
    if type(st) ~= "table" or net.busy then return end
    if st.my_loadout == nil and not ctx.knowsLoadout then
        -- servidor sin 0037 (o primer estado sin el campo): se queda lo local
        for _, m in ipairs(st.members or {}) do if m.loadout ~= nil then ctx.knowsLoadout = true end end
        if not ctx.knowsLoadout then return end
    end
    ctx.knowsLoadout = true
    local lo = type(st.my_loadout) == "table" and st.my_loadout or nil
    if lo and type(lo.mazo) == "table" and #lo.mazo > 0 then sel.deck, sel.temp = "temp", copy(lo.mazo)
    else sel.deck = "saved" end
    sel.poker = lo and type(lo.poker) == "string" and lo.poker or nil
end

-- Manda lo elegido (completo: lo que no va, vuelve a lo guardado).
local function send(app)
    local id = ctx.room_id
    if not id then return end
    local lo = {}
    if sel.deck == "temp" and sel.temp and not deckLocked() then lo.mazo = copy(sel.temp) end
    if sel.poker and not pokerLocked() then lo.poker = sel.poker end
    if next(lo) == nil then lo = nil end
    net.seq = net.seq + 1
    local seq = net.seq
    net.busy, net.err = true, nil
    Api.room_set_loadout(id, lo, function(ok, data, err)
        if seq ~= net.seq then return end
        net.busy = false
        if ok then
            if ctx.apply then ctx.apply(data) end
        else
            net.err = Err.text(err, "No se pudo cambiar tu mazo.")
            app:notify(net.err, T.red)
            if ctx.refresh then ctx.refresh() end
        end
    end)
end
Ld._send = send

function Ld.pickSaved(app) sel.deck = "saved"; send(app) end
function Ld.pickTemp(app, list) sel.deck, sel.temp = "temp", copy(list); send(app) end
function Ld.pickPoker(app, id) sel.poker = id; send(app) end

-- Dibujo: icono del mazo y caja de la baraja ------------------------------------------------------------------------------------------
local function pokerBox(id, x, y, w, h, a)
    local img = T.image("art/barajas/" .. tostring(id) .. "_frente.png")
    T.rrect(x - 1, y - 1, w + 2, h + 2, 3, {.02,.01,.03}, .9 * (a or 1))
    if img then T.drawCover(img, x, y, w, h, a)
    else
        local d = PK.deckById[id] or PK.deckById.clasica
        T.rrect(x, y, w, h, 2, d.dark, a)
        T.rrect(x + 2, y + 2, w - 4, h - 4, 2, d.color, .5 * (a or 1), "line")
    end
end
Ld.pokerBox = pokerBox

-- Lo que se ve de un miembro: tipo de mazo, cartas y baraja de póker. Para ti, con tus datos (al momento).
local function summary(app, m, mine)
    local r = rules()
    if mine then
        local cards = Ld.myCards(app)
        return {kind = deckLocked(r) and "random" or (sel.deck == "temp" and sel.temp and "temp" or "saved"),
            size = cards and #cards or 17, poker = Ld.myPoker(app), ok = Ld.problem(app, {mine = true}) == nil,
            deck_locked = deckLocked(r), poker_locked = pokerLocked(r)}
    end
    local lo = type(m) == "table" and m.loadout or nil
    if type(lo) ~= "table" then return nil end
    return lo
end
Ld.summary = summary

local KIND = {saved = "Mazo online", temp = "Mazo temporal", random = "Mazo aleatorio"}

local function chipTip(app, s, mine)
    local title = KIND[s.kind] or "Mazo"
    local body
    if s.kind == "random" then body = "Lo fija el anfitrión: cada uno juega con un mazo al azar."
    else body = I.f("%d cartas", tonumber(s.size) or 0) .. (s.kind == "temp" and (". " .. I.tr("Solo para esta partida.")) or ".") end
    body = body .. "\n" .. I.f("Baraja de póker: %s", I.tr(pokerName(s.poker))) .. (s.poker_locked and (" (" .. I.tr("la fija el anfitrión") .. ")") or "")
    if s.ok == false then body = body .. "\n" .. I.tr(mine and (Ld.problem(app, {mine = true}) or "") or "Su mazo no cumple las normas de la sala.") end
    if mine then body = body .. "\n" .. I.tr("Pulsa para cambiarlo.") end
    T.tooltip(app, title, body)
end

-- Textos del chip: tipo de mazo (arriba, pequeño) y «cartas · baraja» (abajo).
local KIND_SHORT = {saved = "Mazo online", temp = "Temporal", random = "Mazo al azar"}
local function chipLines(s)
    local top = KIND_SHORT[s.kind] or "Mazo"
    local cards = s.kind == "random" and "17" or tostring(s.size or "?")
    return top, cards .. " · " .. I.tr(pokerName(s.poker))
end

-- Ancho que ocupa el chip.
function Ld.chipWidth(app, m, mine, compact)
    local s = summary(app, m, mine)
    if not s then return 0 end
    if compact then return 58 end
    local top, bottom = chipLines(s)
    local tw = math.max(T.width(top, "ui", 12), T.width(bottom, "bold", 14))
    return math.min(196, 8 + 22 + 10 + tw + (mine and 26 or 12))
end

-- Chip de un miembro en su fila: la caja de su baraja de póker, el tipo de mazo y sus cartas. El tuyo se pulsa para cambiarlo.
-- Devuelve el ancho dibujado (0 si no hay datos).
function Ld.chip(app, m, x, y, h, o)
    o = o or {}
    local mine = o.mine
    local s = summary(app, m, mine)
    if not s then return 0 end
    local w = Ld.chipWidth(app, m, mine, o.compact)
    local bad = s.ok == false
    local vis = not o.clip or T.inside(o.clip.x, o.clip.y, o.clip.w, o.clip.h, app.mx, app.my)
    local over = vis and T.inside(x, y, w, h, app.mx, app.my) and not app.blockHover
    local face = mine and (over and {.26,.19,.34} or {.18,.13,.25}) or {.08,.06,.11}
    T.rrect(x, y, w, h, 7, face, .97)
    T.rrect(x + .5, y + .5, w - 1, h - 1, 7, bad and T.red or (mine and (over and T.gold or T.goldDk) or {.28,.22,.34}), 1, "line")
    local bh = math.min(h - 8, 32)
    local bw = math.floor(bh * .68)
    pokerBox(s.poker, x + 6, y + (h - bh) / 2, bw, bh)
    local tx = x + 6 + bw + 8
    local kcol = bad and T.red or (s.kind == "temp" and T.blue or T.muted)
    if o.compact then
        T.icon(s.kind == "random" and "question" or "deck", tx + 7, y + h / 2 - 7, 7, bad and T.red or T.gold)
        T.text(s.kind == "random" and "?" or tostring(s.size or "?"), tx - 2, y + h / 2 - 1, "bold", 13, bad and T.red or T.paper, w - (tx - x) - 2, "center")
    else
        local top, bottom = chipLines(s)
        local tw = w - (tx - x) - (mine and 22 or 6)
        T.text(top, tx, y + h / 2 - 17, "ui", 12, kcol, tw)
        T.text(bottom, tx, y + h / 2 - 1, "bold", 14, bad and T.red or T.paper, tw)
        if mine then T.text(">", x + w - 20, y + (h - 19) / 2, "bold", 16, over and T.gold or T.muted, 14, "center") end
    end
    if over then chipTip(app, s, mine) end
    if mine and o.onClick and vis then T.hit(app, x, y, w, h, o.onClick) end
    return w
end

-- Panel de elección (encima de la sala) -------------------------------------------------------------------------------------------
local PW, PH = 900, 560

local function optionCard(app, id, x, y, w, h, o)
    local over = T.inside(x, y, w, h, app.mx, app.my) and not o.disabled
    T.rrect(x, y + 3, w, h, 10, {0,0,0}, .35)
    T.rrect(x, y, w, h, 10, o.selected and {.20,.14,.10} or (over and {.17,.13,.24} or {.11,.08,.15}), .97)
    g.setLineWidth(o.selected and 2 or 1)
    T.rrect(x + .5, y + .5, w - 1, h - 1, 10, o.selected and T.gold or (o.bad and T.red or T.line), 1, "line")
    g.setLineWidth(1)
    if o.fn and not o.disabled then T.hit(app, x, y, w, h, o.fn, id) end
    return over
end

-- Mini curva de maná (7 columnas).
local function curve(list, x, y, w, h)
    local cv = {0, 0, 0, 0, 0, 0, 0}
    for _, id in ipairs(list or {}) do local c = C.byId[id]; if c then local k = math.min(7, c.cost + 1); cv[k] = cv[k] + 1 end end
    local mx = 1
    for _, v in ipairs(cv) do mx = math.max(mx, v) end
    local bw = math.floor((w - 12) / 7)
    for i, v in ipairs(cv) do
        local bx = x + (i - 1) * (bw + 2)
        local bh = math.floor(v / mx * h)
        T.color({.12,.09,.16}); g.rectangle("fill", bx, y, bw, h)
        T.color(T.violet); g.rectangle("fill", bx, y + h - bh, bw, bh)
    end
end

local function lockNote(x, y, w, text)
    T.rrect(x, y, w, 64, 10, {.07,.05,.10}, .95)
    T.rrect(x + .5, y + .5, w - 1, 63, 10, T.goldDk, .8, "line")
    T.icon("lock", x + 30, y + 32, 13, T.gold)
    T.text(text, x + 54, y + 12, "ui", 15, T.paper, w - 70)
end

function Ld.drawPicker(app)
    T.fill({.02,.01,.03}, .72)
    local x0, y0 = math.floor(T.W / 2 - PW / 2), math.floor(T.H / 2 - PH / 2)
    T.panel(x0, y0, PW, PH, {gold = true})
    T.text("Tu mazo para esta partida", x0 + 28, y0 + 18, "display", 30, T.gold, PW - 120)
    T.text("Solo para esta sala: tus mazos guardados no cambian.", x0 + 30, y0 + 58, "ui", 15, T.muted, PW - 120)
    T.button(app, "ld_x", "", x0 + PW - 52, y0 + 16, 36, 36, function() app.modal = nil end, {style = "ghost", icon = "x", size = 16, r = 6})
    local r = rules()
    -- Mazo (izquierda) ------------------------------------------------------------------------------------------
    local lx, ly, lw = x0 + 28, y0 + 96, 440
    T.text("Mazo", lx, ly, "bold", 20, T.paper, lw)
    ly = ly + 32
    if deckLocked(r) then
        lockNote(lx, ly, lw, "El anfitrión ha puesto «Mazo: Aleatorio»: todos jugáis con un mazo al azar.")
    else
        local d = online(app)
        local saved = d.mazo or {}
        local why = Ld.check(app, saved, r)
        local isSaved = sel.deck ~= "temp" or not sel.temp
        local h1 = 112
        optionCard(app, "ld_saved", lx, ly, lw, h1, {selected = isSaved, bad = why ~= nil,
            fn = function() if not isSaved then Ld.pickSaved(app) end end})
        T.icon("deck", lx + 34, ly + 36, 16, T.gold)
        T.text("Mi mazo online", lx + 62, ly + 14, "bold", 19, T.paper, lw - 200)
        T.text(I.f("%d cartas", #saved), lx + 62, ly + 40, "ui", 15, T.muted, 200)
        curve(saved, lx + lw - 150, ly + 16, 130, 36)
        if why then T.text(why, lx + 20, ly + 72, "ui", 14, T.red, lw - 40)
        else T.text("El que tienes en el Álbum de Vesperial Online.", lx + 20, ly + 72, "ui", 14, T.faint, lw - 40) end
        if isSaved then T.text("ELEGIDO", lx + lw - 150, ly + 60, "bold", 12, T.gold, 130, "center") end
        ly = ly + h1 + 14
        local temp = sel.temp
        local isTemp = sel.deck == "temp" and temp ~= nil
        local whyT = temp and Ld.check(app, temp, r) or nil
        optionCard(app, "ld_temp", lx, ly, lw, h1, {selected = isTemp, bad = whyT ~= nil,
            fn = (temp and not isTemp and not whyT) and function() Ld.pickTemp(app, temp) end or nil})
        T.icon("card", lx + 34, ly + 36, 16, T.blue)
        T.text("Mazo temporal", lx + 62, ly + 14, "bold", 19, T.paper, lw - 200)
        if temp then
            T.text(I.f("%d cartas · solo esta partida", #temp), lx + 62, ly + 40, "ui", 15, T.muted, lw - 220)
            curve(temp, lx + lw - 150, ly + 16, 130, 36)
            if whyT then T.text(whyT, lx + 20, ly + 72, "ui", 14, T.red, lw - 170) end
            if isTemp then T.text("ELEGIDO", lx + lw - 150, ly + 60, "bold", 12, T.gold, 130, "center") end
        else
            T.text("Móntalo aquí con tus cartas, solo para esta partida.", lx + 62, ly + 40, "ui", 15, T.muted, lw - 80)
        end
        T.button(app, "ld_edit", temp and "Editar" or "Crear", lx + lw - 140, ly + h1 - 46, 124, 36, function() Ld.openEditor(app) end,
            {style = temp and "normal" or "gold", size = 16})
    end
    -- Baraja de póker (derecha) -------------------------------------------------------------------------------------
    local rx, ry, rw = x0 + 500, y0 + 96, PW - 528
    T.text("Baraja de póker", rx, ry, "bold", 20, T.paper, rw)
    ry = ry + 32
    if pokerLocked(r) then
        lockNote(rx, ry, rw, I.f("El anfitrión ha fijado la baraja %s para todos.", I.tr(pokerName(r.poker_deck))))
        pokerBox(r.poker_deck, rx + rw / 2 - 50, ry + 86, 100, 146)
    else
        local list = Ld.pokerList(app)
        local cur = Ld.myPoker(app)
        local cols = 4
        local bw, bh, gap = 74, 108, 10
        for i, d in ipairs(list) do
            local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
            local bx, by = rx + col * (bw + gap), ry + row * (bh + 34)
            local selected = cur == d.id
            local over = T.inside(bx, by, bw, bh + 22, app.mx, app.my)
            if selected then T.rrect(bx - 4, by - 4, bw + 8, bh + 8, 6, T.gold, 1) end
            pokerBox(d.id, bx, by - (over and 3 or 0), bw, bh)
            T.text(d.short or d.name, bx - 6, by + bh + 4, "ui", 13, selected and T.gold or T.muted, bw + 12, "center")
            T.hit(app, bx, by - 4, bw, bh + 24, function() if not selected then Ld.pickPoker(app, d.id) end end, "ld_pk_" .. d.id)
            if over then T.tooltip(app, d.name, (d.style or "") .. ". " .. (d.perk or "")) end
        end
        if #list <= 1 then
            T.text("Compra más barajas de póker en el Bazar.", rx, ry + bh + 40, "ui", 14, T.faint, rw)
        end
    end
    -- pie ----------------------------------------------------------------------------------------------------------------------
    local fy = y0 + PH - 74
    T.color(T.line, .6); g.rectangle("fill", x0 + 24, fy - 10, PW - 48, 1)
    local status, col
    if net.busy then status, col = "Guardando tu elección...", T.muted
    elseif net.err then status, col = net.err, T.red
    else
        local p = Ld.problem(app, {mine = true})
        if p then status, col = p, T.red else status, col = "Todo listo: se jugará con esto al empezar.", T.green end
    end
    T.text(status, x0 + 30, fy + 14, "ui", 15, col, PW - 300)
    T.button(app, "ld_done", "Hecho", x0 + PW - 230, fy, 200, 54, function() app.modal = nil end, {style = "gold", size = 20})
end

function Ld.open(app)
    app.modal = {
        outside = function() app.modal = nil end,
        draw = function() Ld.drawPicker(app) end,
    }
end

-- Editor del mazo temporal ---------------------------------------------------------------------------------------------------------------
local EX, EY, EW, EH = 30, 24, 1220, 672
local GX, GY, GW, GH = EX + 20, EY + 124, 830, EH - 124 - 20
local CW, CSTEP, RSTEP = 92, 102, 140

local function edCount(id)
    local n = 0
    for _, x in ipairs(ed.list) do if x == id then n = n + 1 end end
    return n
end

local function edPool(app)
    local d = online(app)
    local maxr = maxRarity()
    local out = {}
    for _, c in ipairs(Mz.pool(d)) do
        if c.rarity <= maxr and (ed.filter == 0 or c.suit == ed.filter) then out[#out + 1] = c end
    end
    O.sort(out, app, "sort_editor", {default = "cost", def = function(c) return c end,
        qty = function(c) return Mz.available(d, c.id) end})
    return out
end

local function edAdd(app, id)
    local c = C.byId[id]
    if OO.touch(app, id) then return end
    if #ed.list >= Mz.SIZE then app:notify(I.f("Caben %d cartas como mucho.", Mz.SIZE), T.red); return end
    if edCount(id) >= Mz.available(online(app), id) then app:notify("No tienes más copias de esa carta.", T.red); return end
    if c.rarity > maxRarity() then return end
    ed.list[#ed.list + 1] = id
    ed.pop = {id = id, t = app.t}
    app:play("tap")
end

local function edRemove(id)
    for i = #ed.list, 1, -1 do if ed.list[i] == id then table.remove(ed.list, i); return end end
end

-- Mazo automático con las normas de la sala (solo cartas de la rareza permitida).
local function edAuto(app)
    local d = online(app)
    local maxr = maxRarity()
    local coll = {}
    for id, n in pairs(d.collection or {}) do
        local c = C.byId[id]
        if c and c.rarity <= maxr then coll[id] = n end
    end
    local proxy = setmetatable({mazo = {}, collection = coll}, {__index = d, __d = getmetatable(d) and getmetatable(d).__d or d})
    Mz.auto(proxy)
    ed.list = copy(proxy.mazo)
    app:play("chord")
end

function Ld.drawEditor(app)
    T.fill({.02,.01,.03}, .82)
    T.panel(EX, EY, EW, EH, {gold = true})
    T.text("Mazo temporal", EX + 24, EY + 14, "display", 30, T.gold, 500)
    local maxr = maxRarity()
    local note = I.tr("Solo para esta partida, con tus cartas.") .. " " ..
        I.f("Rareza máxima de la sala: %s.", I.tr(C.rarities[maxr].name))
    T.text(note, EX + 26, EY + 54, "ui", 15, T.muted, 760)
    -- filtros: los mismos botones que la pestaña Mazo del Álbum
    local filters = {{0, "Todas"}}
    for s = 1, 4 do filters[#filters + 1] = {s, C.suits[s].name} end
    for i, f in ipairs(filters) do
        local on = ed.filter == f[1]
        T.button(app, "lde_f" .. f[1], f[2], GX + (i - 1) * 140, EY + 80, 132, 44, function() ed.filter = f[1]; ed.target = 0; ed.scroll = 0 end,
            {selected = on, style = on and "normal" or "ghost", size = 15})
    end
    O.button(app, "sort_editor", 752, EY + 80, 138, 44, {default = "cost", qty = true,
        onChange = function() ed.target = 0; ed.scroll = 0 end})
    -- rejilla de cartas: la del Álbum (7 por fila, carta que sube y crece al pasar el ratón, copias «en mazo/tengo»)
    local A = require("scenes.album")
    ed.hv, ed.cells, ed.tip = ed.hv or {}, ed.cells or {}, ed.tip or {}
    local list = edPool(app)
    local perRow = 7
    local rows = math.ceil(#list / perRow)
    local maxS = math.max(0, rows * 166 + 20 - GH)
    ed.max = maxS
    ed.target = math.max(0, math.min(maxS, ed.target))
    ed.scroll = ed.scroll + (ed.target - ed.scroll) * math.min(1, math.min(app.dt, .05) * 12)
    if math.abs(ed.target - ed.scroll) < .3 then ed.scroll = ed.target end
    local zx0, zx1 = GX - 6, GX + 840
    U.scissorVirtual(zx0, GY, zx1 - zx0, GH)
    local hovered, hx, hy, hw
    ed.hov = nil
    local d = online(app)
    local cells, nc = ed.cells, 0
    local still = math.abs(ed.target - ed.scroll) > 1.5
    for i, c in ipairs(list) do
        local col, row = (i - 1) % perRow, math.floor((i - 1) / perRow)
        local w = 104
        local x = GX + 6 + col * 118 + w / 2
        local y = GY + 6 + row * 166 + w * .7 - ed.scroll
        if y + w * .7 > GY and y - w * .7 < GY + GH then
            local over = not still and T.inside(x - w / 2, y - w * .7, w, w * 1.4, app.mx, app.my) and app.my > GY and app.my < GY + GH
            local s, dy, rot = U.cardAnim(app, ed.hv, c.id, over, still)
            nc = nc + 1
            local cell = cells[nc]
            if not cell then cell = {}; cells[nc] = cell end
            cell.c, cell.s, cell.rot = c, s, rot
            cell.gx, cell.gy, cell.gw = U.cardRaise(x, y + dy, w, s, .20, 8, zx0 + 4, GY + 2, zx1 - 4, GY + GH - 2)
            if over then hovered, hx, hy, hw = c.id, cell.gx, cell.gy, cell.gw end
            local top, bot = math.max(GY, y - w * .7), math.min(GY + GH, y + w * .7)
            if bot > top then
                T.hit(app, x - w / 2, top, w, bot - top, function()
                    OO.touch(app, c.id)
                    -- un clic selecciona; doble clic mete la carta en el mazo (como en la zona de Mazo del Álbum)
                    local lc = ed.lastClick
                    if lc and lc.id == c.id and app.t - lc.t <= .4 then ed.lastClick = nil; edAdd(app, c.id)
                    else ed.lastClick = {id = c.id, t = app.t}; ed.selId = c.id; app:play("tap") end
                end, "lde_c_" .. c.id)
            end
        end
    end
    U.drawRaisedLast(cells, nc, function(cell)
        local c, gx, gy, gw, s = cell.c, cell.gx, cell.gy, cell.gw, cell.s
        local avail, used = Mz.available(d, c.id), edCount(c.id)
        local full = used >= avail or #ed.list >= Mz.SIZE
        V.card(c.id, false, gx, gy, gw, A.copt(cell.rot, nil, full,
            (s > .02 or ed.selId == c.id) and C.rarities[c.rarity].color or nil, math.max(s, ed.selId == c.id and .8 or 0),
            s > .02 and T.gold or nil, .5 * s, true, OO.gray(app, c.id)))
        local tx, ty = gx - 26, gy + gw * .7 - 4
        T.color({.03,.02,.05}, .95); V.chamfer(tx, ty, 52, 18, 1, 3)
        T.text(used .. "/" .. avail, tx, ty + 1, "bold", 13, used > 0 and T.gold or T.muted, 52, "center")
    end, {zx0, GY, zx1, GY + GH})
    g.setScissor()
    U.cardTip(app, ed.tip, hovered, hx, hy, hw, hw and hw * 1.4, GX + 840, nil, GY + 2)
    if maxS > 0 then
        local P = 3
        local bx, by, bh = GX + 823, GY + 6, GH - 12
        T.color({.04,.02,.05}); g.rectangle("fill", bx, by, 3 * P, bh)
        T.color({.16,.12,.22}); g.rectangle("fill", bx + P, by + P, P, bh - 2 * P)
        local kh = math.max(12 * P, math.floor(bh * bh / (bh + maxS) / P) * P)
        local ky = by + math.floor((bh - kh) * (ed.scroll / maxS) / P) * P
        T.color({.04,.02,.05}); g.rectangle("fill", bx - P, ky, 5 * P, kh)
        T.color(T.gold); g.rectangle("fill", bx, ky + P, 3 * P, kh - 2 * P)
        T.color({1,.95,.7}); g.rectangle("fill", bx, ky + P, P, kh - 2 * P)
    end
    if #list == 0 then T.text("No tienes cartas que valgan con estas normas.", GX, GY + 120, "ui", 17, T.muted, GW, "center") end
    -- panel derecho: el mazo
    local px, py, pw, ph = EX + EW - 360, EY + 16, 340, EH - 32
    T.panel(px, py, pw, ph, {fill = {.06,.045,.085}})
    local n = #ed.list
    T.text("Tu mazo", px + 18, py + 12, "display", 24, T.gold, 200)
    local ncol = (n >= Mz.MIN and n <= Mz.SIZE) and (n == Mz.SIZE and T.green or T.gold) or T.red
    T.text(n .. " / " .. Mz.SIZE, px + pw - 118, py + 16, "bold", 21, ncol, 100, "right")
    curve(ed.list, px + 20, py + 52, pw - 40, 34)
    local counts, order = {}, {}
    for _, id in ipairs(ed.list) do
        if not counts[id] then counts[id] = 0; order[#order + 1] = id end
        counts[id] = counts[id] + 1
    end
    O.sort(order, app, "sort_editor", {default = "cost", def = function(id) return C.byId[id] end, qty = function(id) return counts[id] end})
    local ly = py + 98
    local rowH = math.min(26, math.floor(300 / math.max(1, #order)))
    for _, id in ipairs(order) do
        local c = C.byId[id]
        local over = T.inside(px + 14, ly, pw - 28, rowH - 3, app.mx, app.my)
        local pop = ed.pop and ed.pop.id == id and math.max(0, 1 - (app.t - ed.pop.t) * 3) or 0
        T.color(over and {.30,.12,.14} or T.mix({.11,.08,.14}, T.gold, pop * .5), .95)
        V.chamfer(px + 14, ly, pw - 28, rowH - 3, 1, 3)
        T.color(C.suits[c.suit].color); g.rectangle("fill", px + 14, ly + 3, 3, rowH - 9)
        V.costGem(px + 32, ly + (rowH - 3) / 2, math.min(9, rowH * .35), c.cost)
        local fs = rowH >= 24 and 15 or 13
        T.text(c.name, px + 48, ly + (rowH - 3 - T.font("ui", fs):getHeight()) / 2, "ui", fs, over and T.red or T.paper, pw - 120)
        T.text("×" .. counts[id], px + pw - 66, ly + (rowH - 3 - T.font("bold", fs):getHeight()) / 2, "bold", fs, T.gold, 40, "right")
        if over then hovered = id end
        T.hit(app, px + 14, ly, pw - 28, rowH - 3, function() edRemove(id); app:play("tap") end, "lde_r_" .. id)
        ly = ly + rowH
    end
    if n == 0 then T.text("Pulsa una carta de la izquierda para meterla; pulsa una de esta lista para sacarla.", px + 20, py + 150, "body", 15, T.muted, pw - 40, "center") end
    -- ayudas
    local by = py + ph - 222
    T.button(app, "lde_copy", "Copiar mi mazo", px + 14, by, 152, 40, function()
        local src = {}
        for _, id in ipairs(online(app).mazo or {}) do
            local c = C.byId[id]
            if c and c.rarity <= maxr then src[#src + 1] = id end
        end
        ed.list = src
        app:play("tap")
    end, {style = "ghost", size = 14})
    T.button(app, "lde_auto", "Automático", px + 174, by, 152, 40, function() edAuto(app) end, {style = "gold", size = 14})
    T.button(app, "lde_clear", "Vaciar", px + 14, by + 46, 312, 34, function() ed.list = {}; app:play("tap") end, {style = "ghost", size = 14})
    -- guardar también como mi mazo online
    local sy = by + 92
    ed.swA = (ed.swA or 0) + (((ed.save and 1) or 0) - (ed.swA or 0)) * math.min(1, app.dt * 14)
    U.pixelSwitch(app, px + 18, sy + 2, ed.swA, false)
    T.hit(app, px + 14, sy - 2, pw - 28, 32, function() ed.save = not ed.save end, "lde_save")
    T.text("Guardar también como mi mazo", px + 80, sy + 6, "ui", 13, ed.save and T.gold or T.muted, pw - 94)
    -- validez y botones
    local why = Ld.check(app, ed.list)
    T.text(why or "Listo para jugar.", px + 14, sy + 38, "ui", 13, why and T.red or T.green, pw - 28, "center")
    local fy = py + ph - 62
    T.button(app, "lde_cancel", "Cancelar", px + 14, fy, 116, 50, function() Ld.closeEditor(app) end, {style = "ghost", size = 16})
    T.button(app, "lde_use", "Usar en la partida", px + 138, fy, pw - 152, 50, function() Ld.useEditor(app) end,
        {style = "gold", size = 16, disabled = why ~= nil})
    -- carta de la lista bajo el ratón, en grande, junto al panel
    if hovered then
        local hw = 170
        local hx = px - 16 - hw / 2
        local hy = math.max(EY + hw * .7 + 10, math.min(EY + EH - hw * .7 - 10, app.my))
        V.card(hovered, false, hx, hy, hw, {glow = C.rarities[C.byId[hovered].rarity].color})
    end
    O.flush(app)   -- menú desplegable de «Ordenar», por encima de todo
end

function Ld.openEditor(app)
    local start = sel.temp and copy(sel.temp) or nil
    if not start then
        -- se empieza con tu mazo online (lo que valga con las normas de la sala)
        start = {}
        local maxr = maxRarity()
        for _, id in ipairs(online(app).mazo or {}) do
            local c = C.byId[id]
            if c and c.rarity <= maxr then start[#start + 1] = id end
        end
    end
    local back = app.modal
    ed = {list = start, filter = 0, scroll = 0, target = 0, save = false, back = back}
    app.modal = {
        sticky = true,                  -- un clic fuera no lo cierra (es grande); Escape sí
        outside = function() Ld.closeEditor(app) end,
        draw = function() Ld.drawEditor(app) end,
        wheel = function(_, dy) if ed then ed.target = math.max(0, math.min(ed.max or 0, ed.target - dy * 90)) end end,
    }
end

function Ld.closeEditor(app)
    local back = ed and ed.back
    ed = nil
    app.modal = back
end

function Ld.useEditor(app)
    if not ed or Ld.check(app, ed.list) then return end
    local list = copy(ed.list)
    if ed.save then
        local d = online(app)
        d.mazo = copy(list)
        pcall(app.save, app)
        app:notify("Guardado también como tu mazo online.", T.gold)
    end
    Ld.closeEditor(app)
    Ld.pickTemp(app, list)
    app:play("chord")
end

Ld._editor = function() return ed end

return Ld
