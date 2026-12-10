-- Elegir baraja y dificultad para empezar una expedición.
local T = require("ui.theme")
local V = require("ui.cardview")
local B = require("ui.backdrop")
local U = require("ui.common")
local K = require("data.content")
local C = require("data.cards")
local R = require("logic.run")
local Sd = require("logic.seed")
local P = require("data.poker")
local Mz = require("logic.mazo")
local Mods = require("mods")
local g = love.graphics
local S = {}

function S.wheelmoved(app, dx, dy)
    if S.modView then S.mscroll = (S.mscroll or 0) - dy; return true end
end

-- Campo de semilla (opcional). seedText: lo escrito; seedRolled: viene del botón «Al azar» y no se ha tocado
-- (una semilla al azar no cuenta como «fijada»); focus: el campo recibe el teclado.
S.seedText, S.seedRolled, S.focus = "", false, false
local SX, SY, SW, SH = 790, 88, 220, 34

local function focus(app, on)
    S.focus = on
    if app.mobile then pcall(love.keyboard.setTextInput, on) end
end

local function pasteSeed(app)
    local ok, clip = pcall(love.system.getClipboardText)
    local txt = ok and Sd.normalize(clip) or ""
    if txt == "" then app:notify("No hay ninguna semilla que pegar."); return end
    S.seedText, S.seedRolled = txt, false
end

function S.textinput(app, text)
    if not S.focus then return end
    S.seedText = Sd.normalize(S.seedText .. text)
    S.seedRolled = false
end

function S.keypressed(app, key)
    if not S.focus then return false end
    if key == "backspace" then
        S.seedText = S.seedText:sub(1, -2)
        S.seedRolled = false
    elseif key == "return" or key == "kpenter" or key == "escape" or key == "tab" then
        focus(app, false)
    elseif key == "v" and (love.keyboard.isDown("lctrl", "rctrl", "lgui", "rgui")) then
        pasteSeed(app)
    end
    return true
end

function S.mousepressed(app, x, y, b)
    -- un clic fuera del campo le quita el teclado (el clic sigue su camino)
    if S.focus and not T.inside(SX, SY, SW, SH, x, y) then focus(app, false) end
    return false
end

-- Campo de texto de la semilla, con «Pegar» y «Al azar».
local function drawSeedField(app)
    T.text("Semilla", 716, 97, "ui", 15, T.muted)
    local over = T.inside(SX, SY, SW, SH, app.mx, app.my)
    T.rrect(SX, SY, SW, SH, 7, {.05,.04,.08}, .95)
    T.rrect(SX + .5, SY + .5, SW - 1, SH - 1, 7, S.focus and T.gold or (over and T.goldDk or T.line), 1, "line")
    local shown = Sd.format(S.seedText)
    if shown == "" and not S.focus then
        T.text("Opcional · vacía = al azar", SX + 10, SY + 8, "ui", 14, T.faint, SW - 20)
    else
        T.noWave = true
        T.text(shown, SX + 10, SY + 6, "bold", 18, T.paper, SW - 20)
        T.noWave = false
        if S.focus and math.floor(app.t * 2) % 2 == 0 then
            T.color(T.gold)
            g.rectangle("fill", SX + 11 + T.width(shown, "bold", 18), SY + 7, 2, SH - 14)
        end
    end
    T.hit(app, SX, SY, SW, SH, function() focus(app, true) end)
    T.button(app, "nr_seedpaste", "Pegar", SX + SW + 8, SY - 2, 76, 36, function() pasteSeed(app) end, {style="ghost", size=14})
    T.button(app, "nr_seedrand", "Al azar", SX + SW + 92, SY - 2, 130, 36, function()
        S.seedText, S.seedRolled = Sd.random(), true
    end, {style="ghost", size=14})
    if over and not app.blockHover then
        T.tooltip(app, "Semilla de la expedición",
            "Con la misma semilla, mazo y dificultad, la expedición sale igual: mapa, rivales, recompensas, tiendas y sucesos. Escríbela o pégala; si la dejas vacía se elige una al azar. Una semilla escrita a mano marca la expedición como «semilla fijada» y no cuenta para los récords.")
    end
end

function S.enter(app)
    focus(app, false)
    S.sel = S.sel or "starter"
    if not app.data.decks[S.sel] then S.sel = "starter" end
    app.data.pokerDecks = app.data.pokerDecks or {clasica=true}
    S.psel = S.psel or "clasica"
    if not app.data.pokerDecks[S.psel] then S.psel = "clasica" end
end

-- Lista compacta de cartas agrupadas.
function S.cardList(app, ids, x, y, w, maxH)
    local counts, order = {}, {}
    for _, id in ipairs(ids) do
        if not counts[id] then counts[id] = 0; order[#order+1] = id end
        counts[id] = counts[id] + 1
    end
    table.sort(order, function(a, b)
        local ca, cb = C.byId[a], C.byId[b]
        if ca.cost ~= cb.cost then return ca.cost < cb.cost end
        return ca.name < cb.name
    end)
    local hovered
    local colW = w / 2
    local rows = math.ceil(#order / 2)
    -- las filas se encogen para que la lista quepa siempre en su hueco
    local rowH = 30
    if maxH and rows * rowH > maxH then rowH = math.max(18, math.floor(maxH / rows)) end
    local bh = rowH - 3
    local fs = rowH >= 28 and 15 or rowH >= 23 and 14 or 12
    for i, id in ipairs(order) do
        local c = C.byId[id]
        local col = (i - 1) % 2
        local row = math.floor((i - 1) / 2)
        local cx, cy = x + col * colW, y + row * rowH
        local over = T.inside(cx, cy, colW - 8, bh, app.mx, app.my)
        T.rrect(cx, cy, colW - 8, bh, 6, over and {.22,.16,.26} or {.10,.07,.13}, .95)
        T.rrect(cx, cy, 4, bh, 2, C.suits[c.suit].color)
        V.costGem(cx + 18, cy + bh / 2, math.min(10, bh * .38), c.cost)
        T.text(c.name, cx + 34, cy + (bh - T.font("ui", fs):getHeight()) / 2, "ui", fs, T.paper, colW - 80)
        T.text("×" .. counts[id], cx + colW - 50, cy + (bh - T.font("bold", fs):getHeight()) / 2, "bold", fs, T.gold, 36, "right")
        if over then hovered = id end
    end
    return hovered, rows * rowH
end

local function statBar(label, v, x, y, c)
    T.text(label, x, y, "ui", 14, T.muted)
    for i = 1, 5 do
        T.rrect(x + 92 + (i - 1) * 22, y + 3, 18, 12, 3, i <= v and c or {.18,.14,.22})
    end
end

-- Las mesas de siempre: lista de barajas y detalle. Devuelve la mesa elegida y si la tienes.
local function drawTables(app)
    -- lista de barajas
    for i, d in ipairs(K.decks) do
        local x, y = 56, 130 + (i - 1) * 104
        local owned = app.data.decks[d.id]
        local sel = S.sel == d.id
        local over = T.inside(x, y, 330, 92, app.mx, app.my)
        T.panel(x, y, 330, 92, {r=12, fill=sel and {.18,.12,.20} or {.08,.06,.11}, border=sel and T.gold or (over and T.goldDk or T.line)})
        V.art(d.art, x + 8, y + 8, 76, 76, .4, owned and 1 or .4)
        T.rrect(x + 8.5, y + 8.5, 75, 75, 4, d.suit and C.suits[d.suit].color or T.gold, .7, "line")
        T.text(d.name, x + 98, y + 12, "display", 22, owned and T.paper or T.faint)
        T.text(d.style, x + 98, y + 42, "ui", 15, d.suit and C.suits[d.suit].color or T.gold, nil, nil, owned and 1 or .6)
        if not owned then
            T.icon("coin", x + 106, y + 72, 8, T.gold)
            T.text(d.price .. " oro · en el Bazar", x + 118, y + 63, "ui", 13, T.muted)
        else
            T.text("Dificultad " .. ("•"):rep(d.stats.dificultad), x + 98, y + 64, "ui", 13, T.muted)
        end
        T.hit(app, x, y, 330, 92, function() S.sel = d.id end)
    end
    -- detalle
    local d = K.deckById[S.sel]
    local owned = app.data.decks[d.id]
    local px, py, pw = 410, 130, 830
    T.panel(px, py, pw, 508, {fill={.07,.05,.10}, gold=true})
    T.text(d.name, px + 26, py + 18, "display", 34, T.gold)
    T.text(d.summary, px + 28, py + 62, "body", 17, T.paper, 470)
    statBar("Ataque", d.stats.ataque, px + 520, py + 26, T.red)
    statBar("Defensa", d.stats.defensa, px + 520, py + 48, T.blue)
    statBar("Póker", d.stats.poker, px + 520, py + 70, T.violet)
    statBar("Dificultad", d.stats.dificultad, px + 520, py + 92, T.gold)
    local y = py + 124
    T.divider(px + 26, y, pw - 52, T.goldDk, .6)
    y = y + 16
    T.text("Ventaja", px + 28, y, "ui", 14, T.gold)
    T.text(d.passive, px + 120, y, "body", 16, T.paper, pw - 150)
    y = y + 28
    T.text("Póker", px + 28, y, "ui", 14, T.gold)
    T.text(d.pokerNote, px + 120, y, "body", 16, T.paper, pw - 150)
    y = y + 28
    T.text("Vida", px + 28, y, "ui", 14, T.gold)
    T.text(d.hp .. " de vida máxima", px + 120, y, "body", 16, T.paper)
    y = y + 38
    -- las cartas salen de tu mazo (álbum > Mazo); la mesa da la vida, la ventaja y el póker
    Mz.ensure(app.data)
    local useMazo = Mz.valid(app.data)
    local ids = useMazo and app.data.mazo or d.cards
    T.text(useMazo and ("Tu mazo (" .. #ids .. ")") or ("Cartas de la mesa (" .. #ids .. ") · tu mazo no está completo"), px + 28, y, "ui", 15, useMazo and T.muted or T.red)
    T.button(app, "nr_mazo", "Editar mazo", px + 400, y - 8, 146, 30, function() app:go("album", {mode="mazo"}) end, {style="ghost", size=13})
    -- el texto de la baraja de póker (1-3 líneas) se coloca para que acabe dentro del panel
    local pdesc = P.deckById[S.psel]
    local pn, plh = T.lines(pdesc.perk, "body", 14, 520)
    pn = math.min(pn, 3)
    local py2 = py + 508 - 18 - pn * plh - 36
    local hovered = S.cardList(app, ids, px + 26, y + 24, 520, py2 - 18 - (y + 24))
    -- baraja de póker
    T.divider(px + 26, py2 - 12, 520, T.goldDk, .6)
    T.text("Baraja de póker", px + 28, py2 + 2, "ui", 16, T.gold)
    local bx = px + 172
    local nOwned = 0
    for _, pd in ipairs(P.decks) do
        if app.data.pokerDecks[pd.id] then
            local sel = S.psel == pd.id
            local bw = 92
            if bx + bw <= px + 556 then
                T.button(app, "pd_" .. pd.id, pd.short or pd.name, bx, py2 - 3, bw, 30, function() S.psel = pd.id end,
                    {selected=sel, style=sel and "normal" or "ghost", size=13})
                bx = bx + bw + 8
            end
            nOwned = nOwned + 1
        end
    end
    local pd = P.deckById[S.psel]
    T.text(pd.perk, px + 28, py2 + 36, "body", 14, T.paper, 520)
    if nOwned == 1 then
        T.text("Compra más en el Bazar.", bx + 4, py2 + 4, "ui", 13, T.faint, px + 556 - bx)
    end
    if hovered then
        V.card(hovered, false, px + 690, py + 318, 214, {})
    else
        V.card(ids[#ids] or d.cards[#d.cards], false, px + 690, py + 318, 214, {alpha=.85})
    end
    return d, owned
end

-- «Expediciones de mods»: lista a la izquierda y detalle de la elegida a la derecha.
local function drawModRuns(app)
    local runs = Mods.runs
    if not S.msel or not K.deckById[S.msel] or not K.deckById[S.msel].custom then S.msel = runs[1].id end
    local rowsMax = 5
    S.mscroll = math.max(0, math.min(S.mscroll or 0, math.max(0, #runs - rowsMax)))
    local rw = #runs > rowsMax and 296 or 330
    for i = 1, math.min(rowsMax, #runs - S.mscroll) do
        local d = runs[i + S.mscroll]
        local x, y = 56, 130 + (i - 1) * 104
        local sel = S.msel == d.id
        local over = T.inside(x, y, rw, 92, app.mx, app.my)
        T.panel(x, y, rw, 92, {r=12, fill=sel and {.18,.12,.20} or {.08,.06,.11}, border=sel and T.gold or (over and T.goldDk or T.line)})
        V.art(d.art, x + 8, y + 8, 76, 76, .4, 1)
        T.rrect(x + 8.5, y + 8.5, 75, 75, 4, T.gold, .7, "line")
        T.text(d.name, x + 98, y + 12, "display", 20, T.paper, rw - 108)
        local mod = Mods.byId[d.mod]
        T.text(mod and mod.name or d.mod, x + 98, y + 42, "ui", 14, T.gold, rw - 108)
        T.text("Actos: " .. #d.custom.acts .. " · Cartas: " .. #d.cards, x + 98, y + 64, "ui", 13, T.muted, rw - 108)
        T.hit(app, x, y, rw, 92, function() S.msel = d.id end)
    end
    if #runs > rowsMax then
        T.button(app, "nr_mup", "^", 56 + rw + 6, 130, 28, 44, function() S.mscroll = math.max(0, S.mscroll - 1) end, {style="ghost", size=16, disabled=S.mscroll <= 0})
        T.button(app, "nr_mdn", "v", 56 + rw + 6, 130 + 4 * 104 + 48, 28, 44, function() S.mscroll = math.min(#runs - rowsMax, S.mscroll + 1) end,
            {style="ghost", size=16, disabled=S.mscroll >= #runs - rowsMax})
    end
    -- detalle
    local d = K.deckById[S.msel]
    local c = d.custom
    local px, py, pw = 410, 130, 830
    T.panel(px, py, pw, 508, {fill={.07,.05,.10}, gold=true})
    T.text(d.name, px + 26, py + 18, "display", 34, T.gold, 480)
    local mod = Mods.byId[d.mod]
    local by = mod and mod.author and (" · " .. mod.author) or ""
    T.text((mod and mod.name or d.mod) .. by, px + 28, py + 62, "ui", 15, T.muted, 480)
    T.text(c.description ~= "" and c.description or "Una expedición creada por un mod.", px + 28, py + 88, "body", 17, T.paper, 470)
    local function stat(i, label, value)
        T.text(label, px + 520, py + 26 + i * 24, "ui", 15, T.muted)
        T.text(value, px + 630, py + 26 + i * 24, "bold", 16, T.paper, 170)
    end
    stat(0, "Vida", tostring(d.hp))
    stat(1, "Fichas", tostring(c.fichas))
    stat(2, "Actos", tostring(#c.acts))
    stat(3, "Rivales", c.enemyHp and c.enemyHp ~= 1 and ("vida x" .. tostring(c.enemyHp):gsub("%.", ",")) or "vida normal")
    local y = py + 138
    T.divider(px + 26, y, pw - 52, T.goldDk, .6)
    y = y + 14
    T.text("Actos", px + 28, y, "ui", 14, T.gold)
    for i, a in ipairs(c.acts) do
        local boss = a.boss and K.enemyById[a.boss]
        T.text(i .. ". " .. a.name .. " · " .. (boss and boss.name or "guardián del juego"), px + 120, y, "body", 15, T.paper, pw - 150)
        y = y + 24
    end
    T.text("Reliquias", px + 28, y, "ui", 14, T.gold)
    local names = {}
    for _, rid in ipairs(c.relics or {}) do local r = K.relicById[rid]; if r then names[#names+1] = r.name end end
    T.text(#names > 0 and table.concat(names, ", ") or "Ninguna al empezar", px + 120, y, "body", 15, T.paper, pw - 150)
    y = y + 24
    T.text("Póker", px + 28, y, "ui", 14, T.gold)
    local pd = P.deckById[c.poker]
    T.text(pd and pd.name or "Clásica", px + 120, y, "body", 15, T.paper, pw - 150)
    y = y + 30
    T.text("Mazo de la expedición", px + 28, y, "ui", 15, T.muted)
    T.text("(" .. #d.cards .. ")", px + 190, y, "ui", 15, T.muted)
    local py2 = py + 448
    local hovered = S.cardList(app, d.cards, px + 26, y + 24, 520, py2 - 18 - (y + 24))
    if hovered then
        V.card(hovered, false, px + 690, py + 318, 214, {})
    else
        V.card(d.cards[#d.cards], false, px + 690, py + 318, 214, {alpha=.85})
    end
    return d, true
end

function S.draw(app)
    B.draw(app, "newrun", .3)
    U.header(app, "Nueva expedición", S.modView and "Expediciones creadas por mods. Llevan su propio mazo, vida, rivales y recompensas."
        or "Elige tu mesa. Juegas con tu mazo; durante el viaje ganarás cartas y reliquias.")
    if S.modView and #Mods.runs == 0 then S.modView = false end
    drawSeedField(app)
    local d, owned
    if S.modView then d, owned = drawModRuns(app) else d, owned = drawTables(app) end
    -- cambio entre las mesas del juego y las expediciones de mods
    T.button(app, "nr_modsv", S.modView and "Mesas del juego" or "Expediciones de mods", 840, 38, 250, 42, function()
        if S.modView then S.modView = false
        elseif #Mods.runs == 0 then app:notify("Ningún mod activo trae expediciones. Instala uno en la pantalla Mods.")
        else S.modView = true end
    end, {style="ghost", size=16})
    -- dificultad y empezar
    local diffs = {"Aprendiz", "Normal", "Experto"}
    T.text("Dificultad", 56, 664, "ui", 15, T.muted)
    -- Experto se desbloquea al ganar la primera expedición
    local expertOpen = (app.data.wins or 0) > 0
    if not expertOpen and app.data.options.difficulty == "Experto" then app.data.options.difficulty = "Normal" end
    for i, name in ipairs(diffs) do
        local locked = name == "Experto" and not expertOpen
        local bx = 150 + (i - 1) * 108
        local over = T.button(app, "diff" .. i, locked and "" or name, bx, 654, 100, 40, (not locked) and function()
            app.data.options.difficulty = name; app:save()
        end or nil, {selected=app.data.options.difficulty == name, style=app.data.options.difficulty == name and "normal" or "ghost", size=15,
            icon=locked and "lock" or nil})
        if locked and T.inside(bx, 654, 100, 40, app.mx, app.my) then
            T.tooltip(app, "Experto (bloqueado)", "Gana tu primera expedición para desbloquearlo. Rivales más duros, niebla en el mapa (solo ves el siguiente paso) y +30% de oro.")
        end
    end
    local note = ({Aprendiz="Rivales con menos vida y menos astutos.", Normal="La experiencia prevista.", Experto="Rivales más duros, niebla en el mapa y +30% de oro."})[app.data.options.difficulty]
    local nn, nlh = T.lines(note, "ui", 14, 440)
    T.text(note, 478, 674 - math.min(nn, 3) * nlh / 2, "ui", 14, T.faint, 440)
    S.mode = "normal"   -- el infinito se alcanza al vencer al último guardián y decidir seguir
    if owned then
        T.button(app, "start", "Empezar expedición", 960, 646, 280, 52, function()
            local seed = Sd.normalize(S.seedText)
            app.data.run = R.new(app.data, d.id, app.data.options.difficulty, S.psel, S.mode, seed, seed ~= "" and not S.seedRolled)
            S.seedText, S.seedRolled = "", false
            app.data.runs = (app.data.runs or 0) + 1
            app:save()
            app.sealNext = true   -- carga con el sello y el título del acto (ui/sello.lua)
            app:go("map")
        end, {style="gold", size=21, font="display"})
    else
        T.button(app, "tobazaar", "Ver en el Bazar (" .. d.price .. " oro)", 930, 646, 310, 52, function() app:go("bazaar", {tab="decks"}) end, {size=17})
    end
end

return S
