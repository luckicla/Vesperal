-- Piezas compartidas: barra de la expedición, visor de mazo y vista previa de cartas.
local T = require("ui.theme")
local V = require("ui.cardview")
local C = require("data.cards")
local K = require("data.content")
local g = love.graphics
local U = {}

-- Vista previa grande con ayudas de palabras clave.
-- Inglés de los textos del combate visual (estado aturdida y fichas de perfil en partida)
pcall(function() require("idioma").add("en", {
    ["No ataca en su próximo turno. Se recupera al terminar ese turno; mientras, sigue defendiendo su carril."] =
        "It won't attack on its next turn. It recovers when that turn ends; meanwhile it still guards its lane.",
    ["Clic derecho en el retrato: ver su perfil"] = "Right-click the portrait: view their profile",
    ["Clic derecho en el retrato: ver tu perfil"] = "Right-click the portrait: view your profile",
    ["¡Aturdidos!"] = "Stunned!",
}) end)
-- Explicación del estado «Aturdida» (panel de la izquierda al mirar una criatura aturdida).
U.STUN_INFO = {name = "Aturdida", text = "No ataca en su próximo turno. Se recupera al terminar ese turno; mientras, sigue defendiendo su carril.",
    first = true, icon = "stun", color = {1,.82,.25}, border = {.85,.66,.12}, fill = {.12,.09,.03}}
-- vopt.stun = true: la carta se ve como la criatura aturdida del tablero (un poco más oscura, cinta de peligro e icono)
-- y el primer cuadro explica qué significa.
-- Carta grande que se inclina hacia el ratón al pasar por encima (giro leve, perspectiva y su foil reacciona con o.tilt);
-- al salir vuelve suave a su sitio. Sin animaciones (Opciones): quieta. key: estado propio de cada carta en pantalla;
-- inModal: la carta está dentro de una ventana (app.modal) y sí debe reaccionar. Devuelve la tabla de opciones y la y.
U._tilt = {}
function U.hoverTilt(app, key, cx, cy, w, vopt, inModal)
    local h0 = w * 1.4
    local pv = U._tilt[key]
    if not pv then pv = {x = 0, y = 0, k = 0}; U._tilt[key] = pv end
    local motion = not (app.data and app.data.options and app.data.options.motion == false)
    local over = motion and (inModal or not app.modal) and app.mx and T.inside(cx - w / 2, cy - h0 / 2, w, h0, app.mx, app.my)
    local tx = over and math.max(-1, math.min(1, (app.mx - cx) / (w / 2))) or 0
    local ty = over and math.max(-1, math.min(1, (app.my - cy) / (h0 / 2))) or 0
    local f = math.min(1, (app.dt or 1/60) * 10)
    pv.x, pv.y = pv.x + (tx - pv.x) * f, pv.y + (ty - pv.y) * f
    pv.k = pv.k + ((over and 1 or 0) - pv.k) * f
    local o = {}
    for k, v in pairs(vopt or {}) do o[k] = v end
    if pv.k > .002 then
        o.rot = (o.rot or 0) + pv.x * .045
        o.flip = (o.flip or 1) * (1 - math.abs(pv.x) * .07)
        o.tilt = {pv.x, pv.y}
        cy = cy - pv.k * 6
    end
    return o, cy
end

function U.preview(app, id, up, x, y, w, extra, maxY, vopt)
    local cx, cy = x + w/2, y + w * 1.4 / 2
    local stun = vopt and vopt.stun
    if stun then
        local o = {}
        for k, v in pairs(vopt) do o[k] = v end
        o.stun = nil; o.dimK = .8
        vopt = o
        local ex = {U.STUN_INFO}
        for _, e in ipairs(extra or {}) do ex[#ex + 1] = e end
        extra = ex
    end
    local o
    o, cy = U.hoverTilt(app, "preview:" .. tostring(id), cx, cy, w, vopt)
    V.card(id, up, cx, cy, w, o)   -- grande: siempre con su foil (V.BIG_W en ui/cardview.lua)
    if stun then
        local h = w * 1.4
        local t = V.animTime()
        local s = w / V.CW
        local bw = math.max(4, 12 * s)
        -- silueta de la carta: el rectángulo redondeado en escalón de su borde (T.rrect de radio 20)
        V.hazardTape(cx - w / 2, cy - h / 2, w, h, 16 * s, bw, function(x0, y0, ww, hh) T.rrect(x0, y0, ww, hh, 20 * s, {1,1,1}) end, t)
        V.stunIcon(cx + w / 2 - 6, cy - h / 2 + 8, math.max(22, 84 * s), t)   -- esquina de arriba a la derecha (no tapa el nombre)
    end
    local ky = y + w * 1.4 + 12
    if ky < (maxY or 640) then V.keywordHelp(id, x, ky, w, extra, maxY or 700) end
end

-- Reacción común de las cartas al ratón (Álbum y visor de mazo) --------------------------
-- Cada carta lleva un estado {h, r, ph} en la tabla st: h = cuánto está bajo el ratón (0..1, con
-- lerp exponencial, sin saltos), r = peso del movimiento en reposo y ph = desfase propio.
local sin, exp = math.sin, math.exp

local function phaseOf(k)
    local h = 0
    for c in tostring(k):gmatch(".") do h = (h * 31 + c:byte()) % 9973 end
    return h * .0063
end

-- Devuelve s (hover suavizado 0..1), dy y rot (flotación en reposo, apagada con hover, scroll o
-- sin la opción de movimiento). still = true mientras se arrastra o se hace scroll.
function U.cardAnim(app, st, key, over, still)
    local e = st[key]
    if not e then e = {h=0, r=0, ph=phaseOf(key)}; st[key] = e end
    local dt = math.min(app.dt or .016, .05)
    local th = over and 1 or 0
    e.h = e.h + (th - e.h) * (1 - exp(-dt * (over and 15 or 11)))
    if math.abs(th - e.h) < .002 then e.h = th end
    local idleOn = app.data.options.motion and not still
    e.r = e.r + ((idleOn and 1 or 0) - e.r) * (1 - exp(-dt * 6))
    local s = e.h * e.h * (3 - 2 * e.h)
    local calm = (1 - s) * e.r
    if calm < .002 then return s, 0, 0 end
    local t, ph = app.t, e.ph
    return s, (sin(t * 1.25 + ph) * .65 + sin(t * .63 + ph * 1.9) * .35) * 1.5 * calm,
        sin(t * .8 + ph * 1.3) * .01 * calm
end

-- Carta realzada: sube (lift px) y crece (grow = fracción) según s, y si está en un borde crece
-- hacia dentro. bx0..by1 es la zona visible; solo se compensa lo que añade la ampliación, así que
-- una carta ya recortada por el scroll no se tira hacia dentro: si está cortada arriba su canto
-- superior no sube (crece hacia abajo) y si está cortada abajo no baja. Devuelve x, y, w.
function U.cardRaise(x, y, w, s, grow, lift, bx0, by0, bx1, by1)
    if s <= 0 then return x, y, w end
    local r = V.CH / V.CW
    local ww = w * (1 + grow * s)
    local gx, gy = x, y - lift * s
    local hw, hh, bh = ww / 2, ww * r / 2, w * r / 2
    -- sin nada visible dentro de la zona: no se realza (nunca entra en ella al crecer)
    if y + bh <= by0 or y - bh >= by1 or x + w / 2 <= bx0 or x - w / 2 >= bx1 then return x, y, w end
    -- conforme se realza, la carta se desliza hacia dentro de la zona hasta verse entera
    -- (también si el scroll la tenía cortada); con s = 0 no se mueve
    local function fit(c, half, lo, hi)
        if hi - lo < 2 * half then return (lo + hi) / 2 end
        return c < lo + half and lo + half or (c > hi - half and hi - half or c)
    end
    local tx, ty = fit(gx, hw, bx0, bx1), fit(gy, hh, by0, by1)
    return gx + (tx - gx) * s, gy + (ty - gy) * s, ww
end

-- Dibuja las celdas con s <= .004 en su orden y, encima, las realzadas (la más alta, la última),
-- para que la carta bajo el ratón quede por encima de sus vecinas. cells[1..n] llevan los campos
-- gx, gy, gw (rectángulo ya realzado) y s. Llámalo con el recorte (scissor) de la rejilla activo.
-- zone = {x0, y0, x1, y1, below=px extra bajo la carta} (opcional): las celdas que no tocan la zona
-- no se dibujan, así que nada de la rejilla puede acabar fuera de ella aunque falle el recorte.
local CR = V.CH / V.CW
local function bySmooth(a, b) return a.s < b.s end
local function inZone(c, z)
    local hw, hh = c.gw / 2, c.gw * CR / 2
    return c.gx + hw > z[1] and c.gx - hw < z[3] and c.gy + hh + (z.below or 0) > z[2] and c.gy - hh < z[4]
end
function U.drawRaisedLast(cells, n, drawFn, zone)
    local r = cells.raised
    if not r then r = {}; cells.raised = r end
    -- el recorte de la rejilla se vuelve a fijar antes de cada carta: lo que pinte una carta
    -- (lienzos de efectos, retratos...) nunca puede dejar otro recorte a las siguientes
    local sx, sy, sw, sh = g.getScissor()
    local function draw(c)
        if sx then g.setScissor(sx, sy, sw, sh) end
        drawFn(c)
    end
    local m = 0
    for i = 1, n do
        local c = cells[i]
        if not zone or inZone(c, zone) then
            if c.s <= .004 then draw(c) else m = m + 1; r[m] = c end
        end
    end
    for i = #r, m + 1, -1 do r[i] = nil end
    if m > 1 then table.sort(r, bySmooth) end
    for i = 1, m do draw(r[i]) end
    if sx then g.setScissor(sx, sy, sw, sh) end
end

-- Palabras clave de la carta ampliada, como tooltip junto a ella con fundido suave (nunca en el
-- centro). st = {id, a, dwell, x, y, w, h}; llámalo cada fotograma con id = carta bajo el ratón
-- (o nil) y su rectángulo ya ampliado. maxX: borde derecho de la zona; maxY: límite inferior;
-- minY: límite superior (el tooltip nunca sube por encima, p. ej. sobre los botones de filtro).
function U.cardTip(app, st, id, gx, gy, gw, gh, maxX, maxY, minY)
    local dt = math.min(app.dt or .016, .05)
    if id and id == st.id then
        st.x, st.y, st.w, st.h = gx, gy, gw, gh
        st.maxX, st.maxY, st.minY = maxX, maxY, minY   -- el fundido de salida (id = nil) conserva los mismos límites
        st.dwell = (st.dwell or 0) + dt
        if st.dwell > .2 then st.a = math.min(1, (st.a or 0) + dt * 6) end
    else
        st.a = (st.a or 0) - dt * 9
        if st.a <= 0 then st.a = 0; st.id = id; st.dwell = 0 end
    end
    if not st.id or (st.a or 0) <= .01 or not st.x then return end
    local e = st.a * st.a * (3 - 2 * st.a)
    local tw = 230
    local tx = st.x + st.w / 2 + 10
    if tx + tw > (st.maxX or T.W) then tx = st.x - st.w / 2 - 10 - tw end
    local oa = T.gAlpha
    T.gAlpha = oa * e
    local lim = st.maxY or 712
    local ty = st.y - st.h / 2 + (1 - e) * 6
    ty = math.max(st.minY or -1e9, math.min(ty, lim - 96))   -- dentro de la zona aunque la carta esté cortada
    V.keywordHelp(st.id, math.max(8, tx), ty, tw, nil, lim)
    T.gAlpha = oa
end

-- Desplazamiento lateral (rueda del ratón, arrastrar con el dedo o con el ratón, o la barra).
-- sc = {x=0, target=0}; content = ancho total; view = ancho visible.
function U.hscroll(app, sc, content, view, dt)
    local max = math.max(0, content - view)
    sc.target = math.max(0, math.min(max, sc.target or 0))
    sc.x = (sc.x or 0) + (sc.target - (sc.x or 0)) * math.min(1, (dt or app.dt) * 12)
    sc.max = max
    return sc.x
end
function U.hscrollPress(sc, x, y, y0, y1)
    if y < y0 or y > y1 then return false end
    sc.drag = {x=x, start=sc.target or 0, moved=false}
    return true
end
function U.hscrollMove(app, sc)
    local d = sc.drag
    if not d then return end
    if not love.mouse.isDown(1) then return end
    local dx = app.mx - d.x
    if math.abs(dx) > 8 then d.moved = true end
    if d.moved then sc.target = d.start - dx; sc.x = sc.target end
end
function U.hscrollRelease(app, sc, x, y)
    local d = sc.drag
    sc.drag = nil
    if d and not d.moved then app.clickHits(x, y) end   -- fue un clic normal
end
-- Barra de desplazamiento en pixel art.
function U.hscrollBar(app, sc, x, y, w)
    if (sc.max or 0) <= 0 then return end
    local P = 3
    x, y, w = math.floor(x / P) * P, math.floor(y / P) * P, math.floor(w / P) * P
    T.color({.04,.02,.05}); g.rectangle("fill", x, y, w, 3 * P)
    T.color({.16,.12,.22}); g.rectangle("fill", x + P, y + P, w - 2 * P, P)
    local kw = math.max(12 * P, math.floor(w * w / (w + sc.max) / P) * P)
    local kx = x + math.floor((w - kw) * (sc.x / sc.max) / P) * P
    T.color({.04,.02,.05}); g.rectangle("fill", kx, y - P, kw, 5 * P)
    T.color(T.gold); g.rectangle("fill", kx + P, y, kw - 2 * P, 3 * P)
    T.color({1,.95,.7}); g.rectangle("fill", kx + P, y, kw - 2 * P, P)
    if T.inside(x, y - 2 * P, w, 7 * P, app.mx, app.my) and love.mouse.isDown(1) and not sc.drag then
        sc.target = (app.mx - x - kw / 2) / (w - kw) * sc.max
    end
end

-- Semilla de la expedición en una esquina: rótulo, texto y botón para copiarla al portapapeles.
-- (x, y) es la esquina superior derecha; id distingue el botón si hay varios en pantalla.
function U.seedChip(app, x, y, run, id, align)
    local Sd = require("logic.seed")
    local seed = require("logic.run").ensureSeed(run)
    local label = run.seedFixed and "Semilla fijada" or "Semilla"
    local txt = Sd.format(seed)
    local lw, sw = T.width(label, "ui", 13), T.width(txt, "bold", 18)
    local bw = 70
    local w = 12 + lw + 8 + sw + 10 + bw + 6
    local h = 36
    -- x es el borde derecho; con align "center", x es el centro
    if align == "center" then x = math.floor(x - w / 2) else x = x - w end
    T.rrect(x, y, w, h, 8, {.04,.03,.06}, .82)
    T.rrect(x + .5, y + .5, w - 1, h - 1, 8, T.goldDk, .5, "line")
    T.text(label, x + 12, y + 11, "ui", 13, run.seedFixed and T.gold or T.muted)
    T.text(txt, x + 12 + lw + 8, y + 7, "bold", 18, T.gold)
    T.button(app, id or "seed_copy", "Copiar", x + w - bw - 6, y + 3, bw, 30, function()
        pcall(love.system.setClipboardText, txt)
        app:notify("Semilla copiada.", T.gold)
    end, {style="ghost", size=13})
    if T.inside(x, y, w - bw - 6, h, app.mx, app.my) then
        local body = "Con la misma semilla, mazo y dificultad, la expedición genera el mismo mapa, rivales, recompensas, tiendas y sucesos."
        if run.seedFixed then body = body .. " La elegiste a mano: esta expedición no cuenta para los récords." end
        if run.seedLegacy then body = body .. " La expedición empezó antes de las semillas: esta semilla solo controla lo que se genere a partir de ahora." end
        T.tooltip(app, "Semilla de la expedición", body)
    end
end

-- Barra superior durante la expedición.
function U.runBar(app, opts)
    opts = opts or {}
    local run = app.data.run
    T.rrect(T.X0, T.Y0, T.X1 - T.X0, 58 - T.Y0, 0, {.035,.025,.055}, .92)
    T.color(T.gold, .35); g.rectangle("fill", T.X0, 58, T.X1 - T.X0, 1)
    T.button(app, "rb_menu", "Volver", 16, 10, 92, 38, opts.noMenu and nil or function() app:go(opts.back or "menu") end,
        {style="ghost", size=16})
    if run.mode == "infinito" then
        T.text("Modo infinito", 124, 8, "display", 20, T.gold)
        T.text("Ciclo " .. run.act .. " · récord " .. (app.data.bestEndless or 0), 124, 32, "ui", 13, T.muted)
    else
        local RR = require("logic.run")
        T.text(RR.actName(run) or "", 124, 8, "display", 20, T.gold)
        T.text("Acto " .. run.act .. " de " .. RR.actCount(run), 124, 32, "ui", 13, T.muted)
    end
    -- vida
    local x = 370
    T.icon("heart", x, 29, 13, T.red)
    T.text(run.hp .. " / " .. run.max, x + 20, 17, "bold", 21, T.paper)
    if T.inside(x - 16, 8, 120, 42, app.mx, app.my) then
        T.tooltip(app, "Vida", "Tu vida se mantiene entre duelos. Recupérala en hogueras, con Zarza o con algunas cartas.")
    end
    x = 500
    T.icon("chip", x, 29, 12, T.gold)
    T.text(tostring(run.fichas), x + 20, 17, "bold", 21, T.gold)
    if T.inside(x - 16, 8, 100, 42, app.mx, app.my) then
        T.tooltip(app, "Fichas", "Moneda de la expedición. Gástalas en el Mercader. Desaparecen al terminar.")
    end
    -- reliquias
    x = 610
    for i, id in ipairs(run.relics) do
        local r = K.relicById[id]
        local rx = x + (i - 1) * 38
        if rx < 1060 then
            T.relicIcon(r.icon, rx, 29, 15, nil, r.id)
            if T.inside(rx - 16, 13, 32, 32, app.mx, app.my) then T.relicTip(app, r) end
        end
    end
    if #run.relics == 0 then T.text("Sin reliquias", x - 10, 20, "ui", 14, T.faint) end
    T.button(app, "rb_deck", "Mazo (" .. #run.cards .. ")", 1110, 10, 154, 38, function()
        U.openDeck(app, {title="Tu mazo"})
    end, {icon="deck", size=16})
    -- ver el mapa un momento desde cualquier parada de la expedición y volver
    if app.sceneName ~= "map" then
        T.button(app, "rb_map", "Mapa", 1000, 10, 100, 38, function()
            app:go("map", {peek=true, back=app.sceneName})
        end, {style="ghost", size=16})
    end
end

-- Visor de mazo (inventario) como ventana modal.
-- opts: title, subtitle, filter(card) -> bool, onPick(index), cards (lista {id,up}), pickLabel, forced, cancel
local PKD = require("data.poker")
local SORTS = {"Coste", "Palo", "Rareza"}

local function groupCards(cards, sortBy, suitF, typeF)
    local groups, byKey = {}, {}
    for i, c in ipairs(cards) do
        local d = C.byId[c.id]
        local pass = (not suitF or d.suit == suitF) and (not typeF or d.type == typeF)
        if pass then
            local key = c.id .. (c.up and "+" or "")
            local gr = byKey[key]
            if not gr then
                gr = {key=key, id=c.id, up=c.up, idx={}}
                byKey[key] = gr; groups[#groups+1] = gr
            end
            gr.idx[#gr.idx+1] = i
        end
    end
    table.sort(groups, function(a, b)
        local da, db = C.byId[a.id], C.byId[b.id]
        local ka, kb = C.cost(a.id, a.up), C.cost(b.id, b.up)
        if sortBy == "Palo" and da.suit ~= db.suit then return da.suit < db.suit end
        if sortBy == "Rareza" and da.rarity ~= db.rarity then return da.rarity > db.rarity end
        if ka ~= kb then return ka < kb end
        if da.name ~= db.name then return da.name < db.name end
        return (a.up and 1 or 0) < (b.up and 1 or 0)
    end)
    return groups
end

local function scissorVirtual(x, y, w, h)
    local sx, sy = love.graphics.getDimensions()
    local sc = math.min(sx / T.W, sy / T.H)
    local ox, oy = (sx - T.W * sc) / 2, (sy - T.H * sc) / 2
    -- siempre hacia dentro del rectángulo pedido y sin salirse de la pantalla
    local x0, y0 = math.max(0, math.ceil(ox + x * sc - 1e-6)), math.max(0, math.ceil(oy + y * sc - 1e-6))
    local x1, y1 = math.min(sx, math.floor(ox + (x + w) * sc + 1e-6)), math.min(sy, math.floor(oy + (y + h) * sc + 1e-6))
    g.setScissor(x0, y0, math.max(0, x1 - x0), math.max(0, y1 - y0))
end

U.scissorVirtual = scissorVirtual

function U.openDeck(app, opts)
    -- visor de consulta (combate: mazo por robar y usadas): la misma interfaz que el Mazo del Álbum, ui/deckview.lua
    if opts.cards and not opts.onPick and not opts.forced then return require("ui.deckview").open(app, opts) end
    local run = app.data.run
    local cards = opts.cards or run.cards
    local picking = opts.onPick ~= nil or opts.forced
    local st = {scroll=0, target=0, sort="Coste", suit=nil, type=nil, tab="cards", anim={}, cells={}, t0=app.t,
        groups=nil, dirty=true}
    local showTabs = not picking and not opts.cards and run ~= nil
    local GX, GY, GW = 40, 150, 840
    local cols, cw, gap = 5, 148, 20
    local ch = cw * 1.4
    local function refresh()
        st.groups = groupCards(cards, st.sort, st.suit, st.type)
        st.lastHover = nil
        st.dirty = false
    end
    local function maxScroll()
        if st.tab == "relics" then
            local n = run and #run.relics or 0
            return math.max(0, math.ceil(n / 3) * 118 + 110 - (T.H - 10))
        end
        local rows = math.ceil(#st.groups / cols)
        return math.max(0, rows * (ch + gap) + 20 - (T.H - GY - 10))
    end
    app.modal = {
        music = (not picking) and "inventario" or nil,   -- el inventario tiene su propia canción
        sticky = picking,
        outside = function() if not opts.forced then app.modal = nil end end,
        wheel = function(_, dy) st.target = math.max(0, math.min(maxScroll(), st.target - dy * 80)) end,
        draw = function()
            if st.dirty then refresh() end
            local age = app.t - st.t0
            st.target = math.max(0, math.min(maxScroll(), st.target))
            st.scroll = st.scroll + (st.target - st.scroll) * math.min(1, math.min(app.dt, .05) * 14)
            if math.abs(st.target - st.scroll) < .25 then st.scroll = st.target end
            T.fill({.025,.015,.04}, .97)
            -- cabecera
            T.text(opts.title or "Mazo", 44, 20, "display", 34, T.gold)
            T.text(opts.subtitle or (#cards .. " cartas"), 46, 64, "ui", 16, T.muted)
            if not opts.forced then
                T.button(app, "deck_close", "Cerrar", 1120, 22, 130, 42, function() app.modal = nil end, {style="ghost"})
            elseif opts.cancel then
                T.button(app, "deck_cancel", opts.cancelLabel or "Cancelar", 1070, 22, 180, 42, function()
                    app.modal = nil; opts.cancel()
                end, {style="ghost"})
            end
            if showTabs then
                local tabs = {{"cards", "Cartas"}, {"poker", "Baraja de póker"}, {"relics", "Reliquias (" .. #run.relics .. ")"}}
                local tx = 470
                for _, tb in ipairs(tabs) do
                    local w = 150 + (tb[1] == "poker" and 40 or 0)
                    local sel = st.tab == tb[1]
                    T.button(app, "dtab_" .. tb[1], tb[2], tx, 22, w, 42, function() st.tab = tb[1]; st.t0 = app.t; st.target = 0; st.scroll = 0; app:play("tap") end,
                        {style=sel and "normal" or "ghost", selected=sel, size=15})
                    tx = tx + w + 8
                end
            end
            if st.tab == "poker" then return U.drawPokerInventory(app, run, age) end
            if st.tab == "relics" then return U.drawRelicInventory(app, run, age, st.scroll) end
            -- filtros por palo y tipo
            local fx = 44
            local function chip(id, label, active, fn, color, icon)
                local w = math.max(64, T.width(label, "ui", 14) + (icon and 44 or 26))
                local x0 = fx
                T.button(app, "dchip_" .. id, icon and "" or label, fx, 98, w, 34, fn, {style=active and "normal" or "ghost", selected=active, size=14,
                    content=icon and function()
                        T.suitIcon(icon, x0 + 18, 113, 8, color)
                        T.shadowText(label, x0 + 30, 104, "ui", 14, active and T.paper or {.86,.82,.90})
                    end})
                fx = fx + w + 6
            end
            local counts = {0, 0, 0, 0}
            for _, c in ipairs(cards) do local sidx = C.byId[c.id].suit; counts[sidx] = counts[sidx] + 1 end
            chip("all", "Todas " .. #cards, st.suit == nil and st.type == nil, function() st.suit = nil; st.type = nil; st.dirty = true; st.target = 0 end)
            for k = 1, 4 do
                chip("s" .. k, tostring(counts[k]), st.suit == k, function()
                    st.suit = st.suit ~= k and k or nil; st.dirty = true; st.target = 0
                end, C.suits[k].color, k)
            end
            chip("unit", "Criaturas", st.type == "unit", function() st.type = st.type ~= "unit" and "unit" or nil; st.dirty = true; st.target = 0 end)
            chip("spell", "Hechizos", st.type == "spell", function() st.type = st.type ~= "spell" and "spell" or nil; st.dirty = true; st.target = 0 end)
            -- orden
            local sx = 690
            for _, so in ipairs(SORTS) do
                local sel = st.sort == so
                T.button(app, "dsort_" .. so, so, sx, 98, 62, 34, function() st.sort = so; st.dirty = true end,
                    {style=sel and "normal" or "ghost", selected=sel, size=12})
                sx = sx + 66
            end
            -- rejilla
            local hovered
            scissorVirtual(T.X0 - 10, GY - 14, 880 - T.X0 + 10, T.H - GY + 20)
            local cells, nc = st.cells, 0
            local still = math.abs(st.target - st.scroll) > 1.5
            local zone = {T.X0 - 10, GY - 14, 880, T.H + 6}
            for n, gr in ipairs(st.groups) do
                local col = (n - 1) % cols
                local row = math.floor((n - 1) / cols)
                local x = GX + col * (cw + gap) + cw / 2
                local y = GY + row * (ch + gap) + ch / 2 - st.scroll + 6
                if y > GY - ch and y < T.H + ch / 2 then
                    local first
                    for _, i in ipairs(gr.idx) do if not opts.filter or opts.filter(cards[i]) then first = i; break end end
                    local ok = first ~= nil
                    local over = T.inside(x - cw / 2, y - ch / 2, cw, ch, app.mx, app.my) and app.my > GY - 10 and app.my < T.H - 4
                    -- misma reacción que las cartas del Álbum: sube, crece y pasa por encima de las vecinas
                    local a, dy, rot = U.cardAnim(app, st.anim, gr.key, over and not still, still)
                    -- entrada escalonada
                    local appear = math.max(0, math.min(1, (age - n * .025) * 5))
                    local e = 1 - (1 - appear) ^ 3
                    nc = nc + 1
                    local cell = cells[nc]
                    if not cell then cell = {}; cells[nc] = cell end
                    cell.gr, cell.s, cell.rot, cell.e, cell.ok = gr, a, rot, e, ok
                    cell.gx, cell.gy, cell.gw = U.cardRaise(x, y + (1 - e) * 40 + dy, cw, a, .14, 10, T.X0 + 20, GY - 10, 876, T.H - 4)
                    if over and not still then hovered = gr end
                    if over and ok and opts.onPick then
                        app.hits[#app.hits+1] = {x=x - cw / 2, y=y - ch / 2, w=cw, h=ch, fn=function()
                            app.modal = nil
                            opts.onPick(first)
                        end}
                    end
                end
            end
            U.drawRaisedLast(cells, nc, function(cell)
                local gr, a, e, w, x, yy = cell.gr, cell.s, cell.e, cell.gw, cell.gx, cell.gy
                -- copias apiladas detrás
                local extra = math.min(#gr.idx - 1, 3)
                for k = extra, 1, -1 do
                    V.card(gr.id, gr.up, x + k * 5, yy - k * 6, w, {float=false, lazy=true, alpha=e * .9, dim=true, shadow=false, back=false, rot=cell.rot})
                end
                V.card(gr.id, gr.up, x, yy, w, {float=false, lazy=true, alpha=e, dim=not cell.ok, rot=cell.rot,
                    glow=(a > .02 and cell.ok and opts.onPick) and T.gold or nil, glowPulse=a,
                    outline=a > .02 and T.gold or nil, outlineAlpha=.6 * a})
                if #gr.idx > 1 then
                    local bx, by = x + w / 2 - 6, yy - w * .7 + 6
                    T.color({.08,.05,.1}, e); g.circle("fill", bx, by, 17, 24)
                    T.color(T.gold, e); g.setLineWidth(2); g.circle("line", bx, by, 17, 24); g.setLineWidth(1)
                    T.text("x" .. #gr.idx, bx - 17, by - 10, "display", 17, T.gold, 34, "center", e)
                end
            end, zone)
            g.setScissor()
            -- mientras se hace scroll el panel lateral se queda con la última carta (sin saltos)
            if hovered then st.lastHover = hovered
            elseif still and st.lastHover then hovered = st.lastHover
            else st.lastHover = nil end
            if #st.groups == 0 then T.text("No hay cartas con este filtro.", GX, GY + 120, "ui", 18, T.muted, GW, "center") end
            local ms = maxScroll()
            if ms > 0 then
                local trackH = T.H - GY - 20
                local bh = math.max(40, trackH * trackH / (trackH + ms))
                local by = GY + (trackH - bh) * (st.scroll / ms)
                T.rrect(884, GY, 5, trackH, 2, {1,1,1}, .06)
                T.rrect(884, by, 5, bh, 2, T.gold, .6)
            end
            -- panel lateral: carta grande o resumen del mazo
            T.panel(908, 96, 346, 610, {fill={.06,.045,.085}})
            if hovered then
                U.preview(app, hovered.id, hovered.up, 946, 112, 270)
            else
                U.deckSummary(app, cards, 926, 116, 310, opts.pickLabel)
            end
        end,
    }
end

-- Resumen del mazo: curva de costes, tipos y palos.
function U.deckSummary(app, cards, x, y, w, label)
    T.text(label or "Pasa el ratón por una carta para verla en grande.", x, y, "ui", 15, T.muted, w, "center")
    y = y + 60
    T.text("Curva de maná", x, y, "ui", 15, T.gold)
    local curve, maxc, units, spells, ups, total = {}, 1, 0, 0, 0, 0
    for k = 0, 6 do curve[k] = 0 end
    for _, c in ipairs(cards) do
        local k = math.min(6, C.cost(c.id, c.up))
        curve[k] = curve[k] + 1
        maxc = math.max(maxc, curve[k])
        if C.byId[c.id].type == "unit" then units = units + 1 else spells = spells + 1 end
        if c.up then ups = ups + 1 end
        total = total + C.cost(c.id, c.up)
    end
    local bw = (w - 6 * 8) / 7
    for k = 0, 6 do
        local bx = x + k * (bw + 8)
        local hh = 110 * curve[k] / maxc
        T.rrect(bx, y + 30, bw, 110, 3, {1,1,1}, .05)
        if curve[k] > 0 then
            T.rrect(bx, y + 140 - hh, bw, hh, 3, T.violet, .85)
            T.text(tostring(curve[k]), bx, y + 120 - hh, "ui", 13, T.paper, bw, "center")
        end
        T.text(k == 6 and "6+" or tostring(k), bx, y + 146, "ui", 13, T.muted, bw, "center")
    end
    y = y + 186
    local function line(a, b, c)
        T.text(a, x, y, "ui", 15, T.muted)
        T.text(b, x, y, "display", 18, c or T.paper, w, "right")
        y = y + 30
    end
    line("Criaturas", tostring(units))
    line("Hechizos", tostring(spells))
    line("Mejoradas", tostring(ups), T.green)
    line("Coste medio", #cards > 0 and string.format("%.1f", total / #cards) or "-", T.violet)
    y = y + 10
    local counts = {0, 0, 0, 0}
    for _, c in ipairs(cards) do local sidx = C.byId[c.id].suit; counts[sidx] = counts[sidx] + 1 end
    local bx = x
    for k = 1, 4 do
        local ww = #cards > 0 and w * counts[k] / #cards or 0
        if ww > 0 then T.rrect(bx, y, ww - 2, 12, 2, C.suits[k].color, .9); bx = bx + ww end
    end
    y = y + 22
    for k = 1, 4 do
        local cx = x + (k - 1) * (w / 4)
        T.suitIcon(k, cx + 10, y + 10, 8, C.suits[k].color)
        T.text(tostring(counts[k]), cx + 24, y + 1, "ui", 15, T.paper)
    end
end

-- Pestaña de la baraja de póker: una fila por palo, especiales resaltadas.
function U.drawPokerInventory(app, run, age)
    local deck = PKD.deckById[run.pokerDeck or "clasica"] or PKD.decks[1]
    T.text(deck.name, 46, 100, "display", 24, deck.color)
    T.text(#run.poker .. " cartas · " .. deck.perk, 46, 132, "ui", 14, T.muted, 820)
    local rows = {{}, {}, {}, {}}
    for _, c in ipairs(run.poker) do
        local s = c.s or 1
        if rows[s] then rows[s][#rows[s]+1] = c end
    end
    local hovered
    for s = 1, 4 do
        table.sort(rows[s], function(a, b) return a.r < b.r end)
        local y = 214 + (s - 1) * 124
        T.suitIcon(s, 64, y, 14, C.suits[s].color)
        T.text(C.suits[s].name, 40, y + 22, "ui", 13, C.suits[s].color, 48, "center")
        T.text(C.suits[s].effect, 40, y + 38, "ui", 11, T.faint, 48, "center")
        local n = #rows[s]
        local step = math.min(78, 760 / math.max(1, n))
        for i, c in ipairs(rows[s]) do
            local x = 140 + (i - 1) * step
            local appear = math.max(0, math.min(1, (age - (s * .06 + i * .02)) * 5))
            local over = T.inside(x - 34, y - 48, step, 96, app.mx, app.my)
            V.poker(c, x, y - (over and 10 or 0) + (1 - appear) * 30, 68, {alpha=appear,
                glow=c.mod and PKD.mods[c.mod].color or nil})
            if over then hovered = c end
        end
    end
    -- leyenda de especiales
    T.panel(908, 96, 346, 610, {fill={.06,.045,.085}})
    local counts = {}
    for _, c in ipairs(run.poker) do if c.mod then counts[c.mod] = (counts[c.mod] or 0) + 1 end end
    if hovered then
        V.poker(hovered, 1081, 250, 150, {})
        local name = PKD.rankName[hovered.r] .. " de " .. C.suits[hovered.s].name
        T.text(name, 926, 380, "display", 22, T.paper, 310, "center")
        if hovered.mod then
            local m = PKD.mods[hovered.mod]
            T.text(m.name, 926, 414, "ui", 17, m.color, 310, "center")
            T.text(m.text, 936, 442, "body", 15, T.paper, 290, "center")
        else
            T.text("Carta normal. Si puntúa en tu baza, da " .. C.suits[hovered.s].effect:lower() .. ".", 936, 418, "body", 15, T.muted, 290, "center")
        end
    else
        T.text("Cartas especiales", 926, 116, "ui", 16, T.gold)
        local y = 150
        for _, k in ipairs({"gold", "glass", "wild", "steel"}) do
            local m = PKD.mods[k]
            T.rrect(926, y, 310, 104, 6, {1,1,1}, .03)
            V.poker({r=13, s=1, mod=k, st=run.pokerDeck}, 960, y + 52, 46, {})
            T.text(m.name .. "  x" .. (counts[k] or 0), 996, y + 10, "ui", 16, (counts[k] or 0) > 0 and m.color or T.faint)
            T.text(m.text, 996, y + 34, "body", 13, T.paper, 232)
            y = y + 114
        end
        T.text("Consíguelas en el Mercader o con barajas del Bazar.", 926, 614, "ui", 13, T.faint, 310, "center")
    end
end

-- Pestaña de reliquias.
function U.drawRelicInventory(app, run, age, scroll)
    if #run.relics == 0 then
        T.text("Aún no tienes reliquias. Se consiguen en élites, tesoros, eventos y en el Mercader.", 140, 320, "ui", 18, T.muted, 1000, "center")
        return
    end
    scroll = scroll or 0
    scissorVirtual(0, 96, T.W, T.H - 96)
    for i, id in ipairs(run.relics) do
        local r = K.relicById[id]
        local col = (i - 1) % 3
        local row = math.floor((i - 1) / 3)
        local x, y = 44 + col * 404, 104 + row * 118 - scroll
        local appear = math.max(0, math.min(1, (age - i * .04) * 5))
        local over = T.inside(x, y, 392, 106, app.mx, app.my)
        local rar = K.relicRar(r)
        local special = rar.key ~= "common"
        local bcol = special and rar.color or T.gold
        T.rrect(x, y + (1 - appear) * 20, 392, 106, 8, over and {.16,.11,.2} or {.09,.065,.12}, appear)
        T.rrect(x, y + (1 - appear) * 20, 392, 106, 8, bcol, ((over and .7 or .3) + (special and .25 or 0)) * appear, "line")
        T.glow(x + 52, y + 53, 90, bcol, (over and .35 or .15) * appear)
        T.relicIcon(r.icon, x + 52, y + 53 + (1 - appear) * 20, 30, appear, r.id)
        T.text(r.name, x + 100, y + 15, "display", 17, bcol, 214, nil, appear)
        T.text(rar.name, x + 314, y + 19, "ui", 13, rar.color, 68, "right", appear)
        T.text(r.text, x + 100, y + 44, "body", 14, T.paper, 280, nil, appear)
    end
    g.setScissor()
end

-- Fondo con el logotipo pequeño y título de pantalla.
function U.header(app, title, sub, back)
    T.text(title, 56, 36, "display", 42, T.gold)
    if sub then T.text(sub, 58, 90, "ui", 17, T.muted) end
    T.button(app, "hdr_back", "Volver", 1110, 38, 130, 42, function() app:go(back or "menu") end, {style="ghost", size=17})
end


-- Interruptor redondo en pixel art de Ajustes (52x24). a: 0 apagado .. 1 encendido. disabled: apagado y gris.
function U.pixelSwitch(app, x, by, a, disabled)
    local Q = 2
    local h = 12 * Q
    local w = 26 * Q
    local r = h / 2
    local function pill(px, py, pw, ph, col)
        local rr = ph / 2
        T.color(col)
        V.pixelDisc(px + rr, py + rr, rr, Q)
        V.pixelDisc(px + pw - rr, py + rr, rr, Q)
        g.rectangle("fill", px + rr, py, pw - 2 * rr, ph)
    end
    pill(x - Q, by - Q, w + 2 * Q, h + 2 * Q, {.04,.02,.06})
    local onCol = disabled and {.20,.16,.26} or {.30,.64,.38}
    pill(x, by, w, h, T.mix({.20,.16,.26}, onCol, a))
    -- brillo de arriba
    T.color({1,1,1}, .16); g.rectangle("fill", x + r, by + Q, w - 2 * r, Q)
    -- botón redondo que se desliza
    local kx = math.floor((x + r + a * (w - 2 * r)) / Q) * Q
    local kr = r - Q
    local over = T.inside(x, by, w, h, app.mx, app.my)
    T.color({.04,.02,.06}); V.pixelDisc(kx, by + r, kr + Q, Q)
    T.color(over and {.86,.66,.36} or {.76,.58,.36}); V.pixelDisc(kx, by + r + Q, kr, Q)
    T.color(over and {1,.92,.66} or {.98,.88,.64}); V.pixelDisc(kx, by + r, kr - Q, Q)
    T.color({1,1,.96}); g.rectangle("fill", kx - kr + 2 * Q, by + r - kr + Q, 2 * Q, Q)
end

return U
