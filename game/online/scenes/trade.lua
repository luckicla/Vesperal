-- Proponer un trueque (o una contraoferta). Escena «trade»:
--   app:go("trade", {partner = {user_id|id, username, display_name, avatar_path, cosmetics}, back = "...", backArgs = {...}})
--   app:go("trade", {counter = <trueque recibido>, back = "trades"})        contraoferta: empieza con lo que te propusieron
--
-- Dos columnas: a la izquierda LO QUE DAS (tu colección comerciable) y a la derecha LO QUE RECIBES (la suya, por RPC
-- trade_collection: solo cartas que se pueden cambiar y cuántas). Arriba de cada columna, lo elegido (pulsa una carta para
-- quitar una copia) y el oro con su selector; abajo, el buscador y la colección (pulsa para añadir). Las foils y las full art
-- salen aparte: son copias distintas. Abajo, el resumen y «Enviar propuesta». Todo lo comprueba de nuevo el servidor (0038).
-- Solo arte del juego: cartas (ui/cardview.lua), iconos de art/iconos (trueque.png si ya está; si no, swap.png) y paneles.
require("online.i18n")
local utf8 = require("utf8")
local T = require("ui.theme")
local B = require("ui.backdrop")
local U = require("ui.common")
local V = require("ui.cardview")
local C = require("data.cards")
local Lang = require("idioma")
local Auth = require("online.auth")
local Api = require("online.api")
local Social = require("online.social")
local Cos = require("online.cosmetics")
local PV = require("online.profileview")
local UI = require("online.ui")
local I = require("online.i18n")
local Tr = require("online.trades")
local O = require("ui.ordenar")
local OO = require("online.offline_only")     -- cartas solo offline: salen en gris y no se pueden cambiar
local g = love.graphics
local S = {}

pcall(function() require("online.presence").registerScene("trade", "online", "Preparando un trueque") end)

local MAX_GOLD = 100000
local CW = 58                        -- ancho de carta en la colección
local CELL_W, CELL_H = 74, 112
local TRAY_W = 50                    -- ancho de carta en lo elegido
local COLS = {give = {x = 40, y = 112, w = 592, h = 486}, want = {x = 648, y = 112, w = 592, h = 486}}
local VAR_LABEL = {foil = "Foil", full = "Full art"}
local VAR_COLOR = {foil = T.gold, full = T.violet}

local function ease(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end
local function clamp(v, a, b) return math.max(a, math.min(b, v)) end
local function keyOf(id, var) return id .. "|" .. (var or "normal") end
local function unwrap(d) if type(d) == "table" and d.id == nil and d.user_id == nil and type(d[1]) == "table" then return d[1] end; return d end

local function newCol()
    return {data = nil, err = nil, loading = false, search = "", scroll = 0, target = 0, contentH = 0, viewH = 0,
        sel = {}, order = {}, gold = 0, hv = {}}
end

function S.enter(app, args)
    args = args or {}
    S.app = app
    S.back, S.backArgs = args.back or "menu", args.backArgs
    if S.back == "trade" then S.back = "menu" end
    S.t0 = app.t
    S.counter = type(args.counter) == "table" and args.counter or nil
    local p = S.counter and S.counter.partner or args.partner or {}
    S.partner = {id = PV.uidOf(p), username = p.username, display_name = p.display_name, avatar_path = p.avatar_path,
        cosmetics = p.cosmetics, is_bot = p.is_bot}
    S.cols = {give = newCol(), want = newCol()}
    S.focus = nil
    S.msg, S.msgT, S.msgKind = nil, 0, "ok"
    S.busy = false
    S.tip = nil
    -- contraoferta: empieza con lo que te propusieron (desde tu lado)
    if S.counter then
        local sd = Tr.sides(S.counter)
        for side, lines in pairs({give = sd.give, want = sd.want}) do
            for _, l in ipairs(lines) do S.add(side, l.card_id, l.variant, tonumber(l.qty) or 1, true) end
        end
        S.cols.give.gold, S.cols.want.gold = sd.giveGold, sd.wantGold
    end
    S.load(app)
    -- su perfil (¿es un bot? ¿nombre?)
    if S.partner.id then
        PV.fetch(S.partner, function(ok, data)
            if ok and type(data) == "table" then
                for _, k in ipairs({"username", "display_name", "avatar_path", "cosmetics", "is_bot"}) do
                    if data[k] ~= nil then S.partner[k] = data[k] end
                end
            end
        end)
    end
end

-- Colecciones comerciables (la tuya con tus reservas y la suya)
function S.load(app, force)
    for side, uid in pairs({give = false, want = S.partner.id or false}) do
        local col = S.cols[side]
        col.loading, col.err = true, nil
        if side == "want" and not uid then col.loading, col.err = false, I.tr("No se ha encontrado.") else
            Tr.collection(uid or nil, function(ok, data, err)
                col.loading = false
                if ok then col.data = data else col.err = Tr.errText(err, "No se pudo cargar la colección.") end
            end, force)
        end
    end
end

-- Copias libres de una carta y variante en una columna (lo tuyo descuenta lo que ya ofreces en otros trueques).
function S.avail(side, id, var)
    local d = S.cols[side].data
    if type(d) ~= "table" then return 0 end
    local n = 0
    for _, c in ipairs(d.cards or {}) do if c.card_id == id and (c.variant or "normal") == var then n = tonumber(c.qty) or 0 end end
    if side == "give" then
        for _, r in ipairs(d.reserved or {}) do if r.card_id == id and (r.variant or "normal") == var then n = n - (tonumber(r.qty) or 0) end end
    end
    return math.max(0, n)
end

function S.add(side, id, var, n, force)
    local col = S.cols[side]
    var = var or "normal"
    local k = keyOf(id, var)
    local cur = col.sel[k]
    local have = cur and cur.qty or 0
    if not force then
        if have + 1 > S.avail(side, id, var) then return false, "No quedan más copias libres de esa carta." end
        if have >= 5 then return false, "Como mucho 5 copias de cada carta." end
        if not cur and #col.order >= 12 then return false, "Como mucho 12 cartas distintas por lado." end
    end
    if cur then cur.qty = have + (n or 1)
    else col.sel[k] = {card_id = id, variant = var, qty = n or 1}; col.order[#col.order + 1] = k end
    return true
end

function S.remove(side, k)
    local col = S.cols[side]
    local cur = col.sel[k]
    if not cur then return end
    cur.qty = cur.qty - 1
    if cur.qty <= 0 then
        col.sel[k] = nil
        for i, o in ipairs(col.order) do if o == k then table.remove(col.order, i); break end end
    end
end

local function lines(side)
    local out = {}
    for _, k in ipairs(S.cols[side].order) do out[#out + 1] = S.cols[side].sel[k] end
    return out
end
S.lines = lines

local function say(app, text, kind) S.msg, S.msgT, S.msgKind = text, app.t, kind or "ok" end

-- Oro libre: el de tu cartera menos el que ya ofreces en otros trueques abiertos.
function S.freeGold(app)
    local d = S.cols.give.data
    local res = type(d) == "table" and tonumber(d.reserved_gold) or 0
    return math.max(0, math.floor((tonumber(app.data.oro) or 0) - res))
end

-- ¿Qué impide enviar? nil si nada.
function S.problem(app)
    if S.partner.is_bot then return "Los rivales automáticos no hacen trueques." end
    if PV.isSelf(S.partner) then return "No puedes hacer un trueque contigo." end
    local g1, w1 = lines("give"), lines("want")
    if #g1 == 0 and S.cols.give.gold <= 0 then return "Elige qué das: cartas, oro o las dos cosas." end
    if #w1 == 0 and S.cols.want.gold <= 0 then return "Elige qué pides: cartas, oro o las dos cosas." end
    for _, l in ipairs(g1) do if l.qty > S.avail("give", l.card_id, l.variant) then return "Ya no tienes libres todas las cartas que das." end end
    for _, l in ipairs(w1) do if S.cols.want.data and l.qty > S.avail("want", l.card_id, l.variant) then return "Ya no tiene todas las cartas que pides." end end
    if S.cols.give.gold > S.freeGold(app) then return "No tienes tanto oro libre." end
    return nil
end

local function send(app)
    if S.busy or S.problem(app) then return end
    S.busy = true
    local function done(ok, t, msg)
        S.busy = false
        if ok then
            app:notify(I.tr(S.counter and "Contraoferta enviada." or "Propuesta enviada."), T.gold)
            pcall(function() app:play("chord") end)
            app:go("trades", {open = type(t) == "table" and t.id or nil, tab = "out", back = S.back == "trades" and "menu" or S.back, backArgs = S.backArgs})
        else
            say(app, msg or "No se pudo enviar.", "err")
            S.load(app, true)
        end
    end
    if S.counter then Tr.counter(S.counter.id, lines("give"), lines("want"), S.cols.give.gold, S.cols.want.gold, done)
    else Tr.create(S.partner.id, lines("give"), lines("want"), S.cols.give.gold, S.cols.want.gold, done) end
end
S.send = send

local function leave(app) app:go(S.back or "menu", S.backArgs) end

-- Lista visible de la colección de una columna (filtrada por el buscador), sin lo ya elegido del todo.
function S.list(side)
    local col = S.cols[side]
    local d = col.data
    local out = {}
    if type(d) ~= "table" then return out end
    local q = col.search:lower()
    for _, c in ipairs(d.cards or {}) do
        local card = C.byId[c.card_id]
        local var = c.variant or "normal"
        local free = S.avail(side, c.card_id, var)
        if card and free > 0 then
            local name = card.name or c.card_id
            local hit = q == "" or name:lower():find(q, 1, true) or Lang.tr(name):lower():find(q, 1, true)
                or (VAR_LABEL[var] and VAR_LABEL[var]:lower():find(q, 1, true))
            if hit then
                local used = col.sel[keyOf(c.card_id, var)]
                out[#out + 1] = {card_id = c.card_id, variant = var, free = free - (used and used.qty or 0), rarity = card.rarity or 1,
                    name = name, attrs = c.attrs}
            end
        end
    end
    -- tus cartas solo offline: se enseñan en gris (el servidor no las deja cambiar, 0052) y al tocarlas avisan
    if side == "give" and S.app and S.app.data and S.app.data.collection then
        for _, card in ipairs(C.list) do
            if card.offlineOnly and (S.app.data.collection[card.id] or 0) > 0 then
                local name = card.name or card.id
                if q == "" or name:lower():find(q, 1, true) or Lang.tr(name):lower():find(q, 1, true) then
                    out[#out + 1] = {card_id = card.id, variant = "normal", free = 0, rarity = card.rarity or 1, name = name, offline = true}
                end
            end
        end
    end
    -- orden elegido por el jugador (el mismo en las dos columnas); por defecto, el de siempre: rareza y variante
    O.sort(out, S.app, "sort_trade", {default = "rarity", def = function(it) return C.byId[it.card_id] end,
        qty = function(it) return it.free end,
        extra = function(a, b)
            if a.variant ~= b.variant then return a.variant > b.variant and -1 or 1 end
            if a.card_id ~= b.card_id then return a.card_id < b.card_id and -1 or 1 end
            return 0
        end})
    return out
end

function S.update(app, dt)
    for _, col in pairs(S.cols) do
        local max = math.max(0, col.contentH - col.viewH)
        col.target = clamp(col.target, 0, max)
        col.scroll = col.scroll + (col.target - col.scroll) * math.min(1, dt * 14)
        if math.abs(col.target - col.scroll) < .3 then col.scroll = col.target end
    end
    if S.msg and app.t - S.msgT > 5 then S.msg = nil end
end

-- Dibujo --------------------------------------------------------------------------------------------------------------
local function cardOpts(var, attrs)
    return {shadow = false, foil = var == "foil", full = var == "full",
        foilStyle = type(attrs) == "table" and type(attrs.style) == "string" and attrs.style or nil}
end

local function badge(x, y, text, col)
    local w = math.max(22, T.width(text, "bold", 13) + 10)
    T.rrect(x - w / 2, y - 10, w, 20, 9, {.03,.02,.05}, .95)
    T.rrect(x - w / 2 + .5, y - 9.5, w - 1, 19, 9, col or T.gold, 1, "line")
    T.text(text, x - w / 2, y - 8, "bold", 13, col or T.gold, w, "center")
end

local function field(app, id, x, y, w, h, value, placeholder, focused)
    local over = T.inside(x, y, w, h, app.mx, app.my) and not app.blockHover and not app.modal
    T.rrect(x, y, w, h, 7, {.05,.04,.08}, .95)
    T.rrect(x + .5, y + .5, w - 1, h - 1, 7, focused and T.gold or (over and T.mix(T.line, T.gold, .5) or T.line), 1, "line")
    if value == "" and not focused then
        T.text(placeholder, x + 34, y + (h - 18) / 2, "ui", 15, T.faint, w - 44)
    else
        T.noWave = true
        UI.userText(value, x + 34, y + (h - 20) / 2, "bold", 16, T.paper, w - 44)
        T.noWave = false
        if focused and (not app.data.options.motion or math.floor(app.t * 2) % 2 == 0) then
            T.color(T.gold); g.rectangle("fill", x + 35 + UI.userWidth(value, "bold", 16), y + 8, 2, h - 16)
        end
    end
    T.icon("eye", x + 17, y + h / 2, 8, T.muted, .8)
    T.hit(app, x, y, w, h, function() S.setFocus(app, id) end, id)
end

function S.setFocus(app, id)
    S.focus = id
    pcall(love.keyboard.setKeyRepeat, id ~= nil)
    if app.mobile then pcall(love.keyboard.setTextInput, id ~= nil) end
end

-- Lo elegido de una columna (pulsar quita una copia).
local function drawTray(app, side, x, y, w, h)
    local col = S.cols[side]
    T.rrect(x, y, w, h, 8, {.04,.03,.065}, .92)
    T.rrect(x + .5, y + .5, w - 1, h - 1, 8, T.line, .7, "line")
    local ls = lines(side)
    if #ls == 0 then
        T.text(side == "give" and "Pulsa cartas de tu colección para ofrecerlas." or "Pulsa cartas de su colección para pedirlas.",
            x + 20, y + h / 2 - 10, "ui", 15, T.faint, w - 40, "center")
        return
    end
    local ch = TRAY_W * 1.4
    local step = math.min(TRAY_W + 10, (w - 24 - TRAY_W) / math.max(1, #ls - 1))
    local cy = y + 10 + ch / 2
    local hovered
    for i, l in ipairs(ls) do
        local cx = x + 12 + TRAY_W / 2 + (i - 1) * step
        local k = keyOf(l.card_id, l.variant)
        local over = T.inside(cx - TRAY_W / 2, cy - ch / 2, i == #ls and TRAY_W or math.min(step, TRAY_W), ch, app.mx, app.my) and not app.blockHover and not app.modal
        if over then hovered = {i = i, l = l, cx = cx} end
        local hv = col.hv[k] or 0
        hv = hv + ((over and 1 or 0) - hv) * math.min(1, app.dt * 14)
        col.hv[k] = hv
        V.card(l.card_id, false, cx, cy - hv * 4, TRAY_W, cardOpts(l.variant))
        local bad = l.qty > S.avail(side, l.card_id, l.variant) and (side == "give" or S.cols.want.data ~= nil)
        if bad then g.setLineWidth(2); T.rrect(cx - TRAY_W / 2 - 2, cy - ch / 2 - 2, TRAY_W + 4, ch + 4, 5, T.red, 1, "line"); g.setLineWidth(1) end
        if l.qty > 1 then badge(cx + TRAY_W / 2 - 6, cy - ch / 2 + 4, "×" .. l.qty) end
        if VAR_LABEL[l.variant] then T.text(VAR_LABEL[l.variant], cx - 34, cy + ch / 2 + 2, "ui", 11, VAR_COLOR[l.variant], 68, "center") end
        T.hit(app, cx - TRAY_W / 2, cy - ch / 2, i == #ls and TRAY_W or math.min(step, TRAY_W), ch, function()
            S.remove(side, k); pcall(function() app:play("tap") end)
        end, "tq_sel_" .. side .. "_" .. k)
    end
    if hovered then
        local card = C.byId[hovered.l.card_id]
        T.tooltip(app, card and card.name or hovered.l.card_id, I.tr("Pulsa para quitar una copia."), {w = 220})
    end
end

local GOLD_STEPS = {{"-100", -100}, {"-10", -10}, {"+10", 10}, {"+100", 100}}
local function drawGold(app, side, x, y, w)
    local col = S.cols[side]
    T.rrect(x, y, w, 40, 8, {.04,.03,.065}, .92)
    T.rrect(x + .5, y + .5, w - 1, 39, 8, col.gold > 0 and T.goldDk or T.line, .8, "line")
    T.icon("coin", x + 20, y + 20, 10, T.gold)
    T.text(side == "give" and "Oro que das" or "Oro que pides", x + 38, y + 11, "ui", 15, T.muted, 140)
    -- cifra (se puede escribir)
    local fid = "tq_g_" .. side
    local vx, vw = x + 166, 110
    local focused = S.focus == fid
    T.rrect(vx, y + 5, vw, 30, 6, {.06,.045,.09}, 1)
    T.rrect(vx + .5, y + 5.5, vw - 1, 29, 6, focused and T.gold or T.line, 1, "line")
    T.noWave = true
    T.text(tostring(col.gold), vx, y + 10, "bold", 17, col.gold > 0 and T.gold or T.paper, vw - 10, "right")
    T.noWave = false
    if focused and (not app.data.options.motion or math.floor(app.t * 2) % 2 == 0) then T.color(T.gold); g.rectangle("fill", vx + vw - 8, y + 11, 2, 18) end
    T.hit(app, vx, y + 5, vw, 30, function() S.setFocus(app, fid) end, fid)
    local bx = vx + vw + 8
    local bw = (x + w - 8 - bx - 3 * 5) / 4
    for i, st in ipairs(GOLD_STEPS) do
        T.button(app, "tq_g" .. side .. st[1], st[1], bx + (i - 1) * (bw + 5), y + 5, bw, 31, function()
            local max = side == "give" and math.min(MAX_GOLD, S.freeGold(app)) or MAX_GOLD
            col.gold = clamp(col.gold + st[2], 0, max)
            pcall(function() app:play("tap") end)
        end, {style = st[2] > 0 and "normal" or "ghost", size = 13, r = 6})
    end
end

local function drawGrid(app, side, x, y, w, h)
    local col = S.cols[side]
    local items = S.list(side)
    local cols = math.max(1, math.floor((w - 12) / CELL_W))
    local padX = (w - cols * CELL_W) / 2
    local rows = math.ceil(#items / cols)
    col.contentH = rows * CELL_H
    col.viewH = h
    local vp = {x = x, y = y, w = w, h = h}
    col.vp = vp
    if col.loading and not col.data then
        T.text(I.tr("Cargando") .. string.rep(".", math.floor(app.t * 2.5) % 4), x, y + h / 2 - 10, "ui", 16, T.muted, w, "center")
        return
    elseif col.err then
        T.text(col.err, x + 20, y + h / 2 - 10, "ui", 15, T.red, w - 40, "center")
        return
    elseif #items == 0 then
        local empty = col.search ~= "" and "Ninguna carta coincide." or
            (side == "give" and "No tienes cartas que se puedan cambiar (las del regalo inicial se quedan)." or "No tiene cartas que se puedan cambiar.")
        T.text(empty, x + 20, y + h / 2 - 10, "ui", 15, T.faint, w - 40, "center")
        return
    end
    U.scissorVirtual(x, y, w, h)
    local hits0 = #app.hits
    local hovered
    for i, it in ipairs(items) do
        local r, c = math.floor((i - 1) / cols), (i - 1) % cols
        local cx = x + padX + c * CELL_W + CELL_W / 2
        local top = y + r * CELL_H - col.scroll
        if top + CELL_H >= y - 4 and top <= y + h + 4 then
            local cy = top + 6 + CW * 1.4 / 2
            local k = keyOf(it.card_id, it.variant)
            local over = T.inside(cx - CELL_W / 2, top, CELL_W, CELL_H, app.mx, app.my) and T.inside(x, y, w, h, app.mx, app.my)
                and not app.blockHover and not app.modal
            local hv = col.hv["g" .. k] or 0
            hv = hv + ((over and 1 or 0) - hv) * math.min(1, app.dt * 14)
            col.hv["g" .. k] = hv
            local a = it.free > 0 and 1 or .35
            local old = T.gAlpha
            T.gAlpha = old * a
            if hv > .02 then T.glow(cx, cy, CW * .9, it.variant == "foil" and T.gold or (C.rarities[it.rarity] or C.rarities[1]).color, .25 * hv) end
            local copts = cardOpts(it.variant, it.attrs)
            if it.offline then copts.gray = true end
            V.card(it.card_id, false, cx, cy - hv * 3, CW, copts)
            T.gAlpha = old
            badge(cx + CW / 2 - 4, top + 8, "×" .. it.free, it.free > 0 and T.paper or T.faint)
            local label = VAR_LABEL[it.variant]
            if label then T.text(label, cx - CELL_W / 2, top + 8 + CW * 1.4 + 2, "bold", 11, VAR_COLOR[it.variant], CELL_W, "center")
            else T.text((C.byId[it.card_id] and C.byId[it.card_id].black) and "" or C.rarities[it.rarity] and C.rarities[it.rarity].name or "", cx - CELL_W / 2, top + 8 + CW * 1.4 + 2, "ui", 11, T.faint, CELL_W, "center") end
            if over then hovered = it end
            T.hit(app, cx - CELL_W / 2, top, CELL_W, CELL_H, function()
                if it.offline then say(app, OO.MSG, "err"); pcall(function() app:play("error") end); return end
                local ok, why = S.add(side, it.card_id, it.variant)
                if ok then pcall(function() app:play("slide") end) else say(app, why, "err"); pcall(function() app:play("error") end) end
            end, "tq_card_" .. side .. "_" .. k)
        end
    end
    g.setScissor()
    require("online.friendspanel").clipHits(app, hits0, vp)
    -- barra
    local max = math.max(0, col.contentH - h)
    if max > 0 then
        local bx = x + w - 7
        T.rrect(bx, y, 6, h, 3, {.03,.02,.05}, .8)
        local kh = math.max(24, h * h / col.contentH)
        T.rrect(bx, y + (h - kh) * (col.scroll / max), 6, kh, 3, T.goldDk, 1)
    end
    if hovered then
        local name = Lang.tr(hovered.name)
        local body = (VAR_LABEL[hovered.variant] and (I.tr(VAR_LABEL[hovered.variant]) .. " · ") or "") ..
            I.f(side == "give" and "Te quedan %d libres" or "Tiene %d", hovered.free) .. "\n" .. I.tr(hovered.offline and OO.MSG or "Pulsa para añadir una copia.")
        T.tooltip(app, name, body, {w = 240})
    end
end

local function drawColumn(app, side, k)
    local r = COLS[side]
    local x, y, w, h = r.x, r.y + (1 - k) * 14, r.w, r.h
    T.panel(x, y, w, h, {gold = side == "want"})
    local title = side == "give" and "Lo que das" or "Lo que recibes"
    T.icon(side == "give" and "bag" or "chest", x + 30, y + 26, 12, T.gold)
    T.text(title, x + 50, y + 10, "display", 26, T.gold, w - 70)
    local sub
    if side == "give" then sub = require("ui.oro").on() and I.f("Tu oro libre: %s", require("ui.oro").SYMBOL) or I.f("Tu oro libre: %d", S.freeGold(app))
    else sub = I.f("Colección de %s", Social.nameOf(S.partner)) end
    local sw = math.min(w * .5, UI.userWidth(sub, "ui", 14) + 4)
    UI.userText(UI.fit(sub, "ui", 14, w * .5), x + w - 20 - sw, y + 18, "ui", 14, T.muted, sw + 2, "right")
    drawTray(app, side, x + 14, y + 50, w - 28, 100)
    drawGold(app, side, x + 14, y + 158, w - 28)
    local fid = "tq_s_" .. side
    field(app, fid, x + 14, y + 206, w - 28, 34, S.cols[side].search, side == "give" and "Buscar en tu colección" or "Buscar en su colección", S.focus == fid)
    if S.cols[side].search ~= "" then
        T.button(app, "tq_clr_" .. side, "", x + w - 14 - 32, y + 209, 28, 28, function() S.cols[side].search = ""; S.cols[side].target = 0 end,
            {style = "ghost", icon = "x", size = 15, r = 6})
    end
    drawGrid(app, side, x + 10, y + 248, w - 20, h - 256)
end

function S.draw(app)
    B.draw(app, "menu", .35)
    local k = app.data.options.motion and ease((app.t - S.t0) / .35) or 1
    local old = T.gAlpha
    T.gAlpha = old * k
    -- cabecera: con quién
    local p = S.partner
    Cos.avatar(app, 56, 30, 58, PV.eqOf(p).frame, 1, 0, p)
    T.text(S.counter and "Contraoferta" or "Proponer un trueque", 132, 26, "display", 38, T.gold)
    local who = I.f("Con %s", Social.nameOf(p))
    UI.userText(UI.fit(who, "ui", 18, 600), 134, 72, "ui", 18, T.paper, 600)
    T.button(app, "tq_back", "Volver", 1110, 38, 130, 42, function() leave(app) end, {style = "ghost", size = 17})
    T.button(app, "tq_inbox", "Mis trueques", 940, 38, 160, 42, function() app:go("trades", {back = S.back, backArgs = S.backArgs}) end,
        {style = "ghost", size = 16, icon = Tr.icon("oferta")})
    if not Auth.loggedIn() then
        T.text("Inicia sesión para hacer trueques.", 0, 340, "ui", 20, T.paper, T.W, "center")
        T.gAlpha = old
        return
    end
    drawColumn(app, "give", k)
    drawColumn(app, "want", k)
    O.button(app, "sort_trade", 732, 40, 200, 38, {default = "rarity", qty = true,
        onChange = function() for _, col in pairs(S.cols) do col.target = 0 end end})
    -- el sello del trueque entre las dos columnas
    local cx, cy = 640, COLS.give.y + 30
    T.rrect(cx - 24, cy - 24, 48, 48, 24, {.03,.02,.05}, .95)
    g.setLineWidth(2); T.rrect(cx - 23, cy - 23, 46, 46, 23, T.gold, 1, "line"); g.setLineWidth(1)
    T.icon(Tr.icon("trueque"), cx, cy, 15, T.gold)
    -- resumen y enviar
    local by = 606
    T.panel(40, by, 1200, 98, {fill = {.06,.045,.085}})
    local giveS = Tr.summary(lines("give"), S.cols.give.gold)
    local wantS = Tr.summary(lines("want"), S.cols.want.gold)
    T.text(I.tr("Das") .. ":", 64, by + 16, "ui", 15, T.muted, 80)
    T.text(giveS, 130, by + 14, "bold", 18, T.paper, 380)
    T.text(I.tr("Recibes") .. ":", 64, by + 44, "ui", 15, T.muted, 80)
    T.text(wantS, 130, by + 42, "bold", 18, T.gold, 380)
    local prob = S.problem(app)
    local note
    if S.msg then note = {S.msg, S.msgKind == "err" and T.red or T.green}
    elseif prob then note = {prob, T.muted}
    else
        -- aviso: alguna carta que das está en tu mazo online
        local okM, Mz = pcall(require, "logic.mazo")
        local mazo = okM and Mz.online and (Mz.online(app.data) or {}).mazo or {}
        for _, l in ipairs(lines("give")) do
            for _, id in ipairs(mazo or {}) do
                if id == l.card_id then note = {I.f("Ojo: %s está en tu mazo online.", Lang.tr((C.byId[id] or {}).name or id)), T.gold}; break end
            end
            if note then break end
        end
        note = note or {"Caduca en 3 días si no responde. Se comprueba todo al aceptar.", T.faint}
    end
    T.text(note[1], 64, by + 72, "ui", 13, note[2], 640)
    T.button(app, "tq_clear", "Vaciar", 740, by + 24, 130, 50, function()
        for _, col in pairs(S.cols) do col.sel, col.order, col.gold = {}, {}, 0 end
    end, {style = "ghost", size = 16})
    T.button(app, "tq_send", S.counter and "Enviar contraoferta" or "Enviar propuesta", 884, by + 18, 336, 60,
        (not prob and not S.busy) and function() send(app) end or nil, {style = "gold", size = 21, icon = Tr.icon("trueque"), disabled = prob ~= nil or S.busy})
    T.gAlpha = old
    O.flush(app)   -- menú desplegable de «Ordenar», por encima de todo
end

-- Entrada ------------------------------------------------------------------------------------------------------------
function S.mousepressed(app, x, y, b)
    if S.focus and b == 1 then
        local keep = false
        for _, h in ipairs(app.hits) do if h.id == S.focus and T.inside(h.x, h.y, h.w, h.h, x, y) then keep = true end end
        if not keep then S.setFocus(app, nil) end
    end
    return false
end

function S.wheelmoved(app, dx, dy)
    for _, col in pairs(S.cols) do
        local vp = col.vp
        if vp and T.inside(vp.x, vp.y, vp.w, vp.h, app.mx, app.my) then
            col.target = clamp(col.target - dy * 60, 0, math.max(0, col.contentH - col.viewH))
            return true
        end
    end
end

function S.textinput(app, text)
    local f = S.focus
    if not f then return end
    local side = f:match("_(%a+)$")
    local col = S.cols[side]
    if not col then return end
    if f:find("^tq_g_") then
        local v = tostring(col.gold == 0 and "" or col.gold)
        for d in text:gmatch("%d") do if #v < 6 then v = v .. d end end
        local max = side == "give" and math.min(MAX_GOLD, S.freeGold(app)) or MAX_GOLD
        col.gold = clamp(tonumber(v) or 0, 0, max)
    else
        local q = col.search
        for _, cp in utf8.codes(text) do if utf8.len(q) < 24 then q = q .. utf8.char(cp) end end
        col.search = q
        col.target = 0
    end
end

function S.keypressed(app, key)
    local f = S.focus
    if f then
        local side = f:match("_(%a+)$")
        local col = S.cols[side]
        if key == "backspace" and col then
            if f:find("^tq_g_") then
                local v = tostring(col.gold)
                col.gold = tonumber(v:sub(1, -2)) or 0
            else
                local q = col.search
                local off = utf8.offset(q, -1)
                col.search = off and q:sub(1, off - 1) or ""
            end
        elseif key == "escape" or key == "return" or key == "kpenter" or key == "tab" then
            S.setFocus(app, nil)
        end
        return true
    end
    if key == "escape" then leave(app); return true end
end

S._cols = COLS
return S
