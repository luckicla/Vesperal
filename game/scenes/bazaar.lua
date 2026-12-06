-- Bazar: sobres de cartas (3D, apertura ritual) y barajas (caja 2.5D con abanico).
local T = require("ui.theme")
local V = require("ui.cardview")
local B = require("ui.backdrop")
local U = require("ui.common")
local X = require("ui.fx")
local D = require("ui.three")
local Gd = require("ui.guide")
local K = require("data.content")
local C = require("data.cards")
local PK = require("data.poker")
local Mods = require("mods")
local g = love.graphics
local S = {}

local PW, PH, PD = 320, 460, 34     -- sobre (unidades locales) y grosor
local RUNES = 12

local function ease(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end
local function smooth(t) t = math.max(0, math.min(1, t)); return t * t * (3 - 2 * t) end

function S.enter(app, args)
    S.tab = (args and args.tab) or S.tab or "packs"
    S.fx = X.new(app)
    S.open = nil
    S.tilt = {}
    if not app.data.seenBazaar then
        app.data.seenBazaar = true
        Gd.say(app, {"¡El Bazar! Aquí gastas el oro que ganas en las expediciones.",
            "Los sobres traen cartas nuevas para tu álbum. Al abrir uno, mantén pulsado el sobre para cargar el ritual... y disfruta.",
            "En «Barajas de póker» compras barajas con cartas especiales: rubíes, comodines, cristal... Cambian mucho tus bazas."}, {side="right"})
    end
end

-- ¿Esta carta puede salir en este sobre? (los sobres de mods filtran por su lista «cards»)
local function packOk(pack, c)
    if pack.mod then return pack.cardSet and pack.cardSet[c.id] == true end
    return pack.set == c.set
end

-- Contenido del sobre ---------------------------------------------------------
local function rollPack(app, pack)
    local cards, seen = {}, {}
    local function pickRarity()
        local x, acc = love.math.random(), 0
        for i, w in ipairs(pack.odds) do
            acc = acc + w
            if x <= acc then return i end
        end
        return 4
    end
    for i = 1, pack.count do
        local rar = pickRarity()
        -- las últimas cartas suelen ser especiales (pero no siempre)
        if i == pack.count and love.math.random() < .5 then rar = math.min(4, rar + 1) end
        if i == pack.count - 1 and love.math.random() < .25 then rar = math.min(4, rar + 1) end
        if i == pack.count and pack.guarantee then
            local best = 0
            for _, c in ipairs(cards) do best = math.max(best, C.byId[c.id].rarity) end
            if best < pack.guarantee then rar = math.max(rar, pack.guarantee) end
        end
        local unowned, all = {}, {}
        for _, c in ipairs(C.list) do
            local typeOk = (not pack.types or pack.types[c.type]) and packOk(pack, c)
            if c.rarity == rar and not seen[c.id] and typeOk then
                all[#all+1] = c.id
                if (app.data.collection[c.id] or 0) == 0 then unowned[#unowned+1] = c.id end
            end
        end
        local pool = (#unowned > 0 and love.math.random() < .7) and unowned or all
        if #pool == 0 then
            for _, c in ipairs(C.list) do if not seen[c.id] and (not pack.types or pack.types[c.type]) and packOk(pack, c) then pool[#pool+1] = c.id end end
        end
        -- el sobre prismático busca a propósito cartas con versión especial
        if pack.special and love.math.random() < pack.special then
            local sp = {}
            for _, c in ipairs(C.list) do
                if (C.isFoil[c.id] or C.isFull[c.id]) and not seen[c.id] and packOk(pack, c) then sp[#sp+1] = c.id end
            end
            if #sp > 0 then pool = sp end
        end
        local id = pool[love.math.random(#pool)]
        seen[id] = true
        local foil = C.isFoil[id] and love.math.random() < (pack.foil or .05)
        local full = C.isFull[id] and love.math.random() < (pack.full or .04)
        app.data.foils = app.data.foils or {}
        app.data.fullarts = app.data.fullarts or {}
        local isNew = (app.data.collection[id] or 0) == 0
        local newVariant = (foil and not app.data.foils[id]) or (full and not app.data.fullarts[id])
        if foil then app.data.foils[id] = (app.data.foils[id] or 0) + 1 end
        if full then app.data.fullarts[id] = (app.data.fullarts[id] or 0) + 1 end
        local gold = (isNew or newVariant) and 0 or K.dupGold[C.byId[id].rarity]
        app.data.collection[id] = (app.data.collection[id] or 0) + 1
        app.data.oro = app.data.oro + gold
        cards[#cards+1] = {id=id, new=isNew or newVariant, gold=gold, flipped=false, foil=foil, full=full}
    end
    table.sort(cards, function(a, b) return C.byId[a.id].rarity < C.byId[b.id].rarity end)
    return cards
end

-- Sobres con imagen propia (art/sobres/<id>.png) y rotura irregular ----------------
local TEAR_Y = 54
local function lcg(seed)
    local st = seed % 2147483647
    if st <= 0 then st = st + 2147483646 end
    return function() st = (st * 16807) % 2147483647; return st / 2147483647 end
end
local function tearPoints(seed)
    local r = lcg(seed)
    local pts = {}
    local n = 22
    for i = 0, n do
        local x = i / n * PW
        local y = TEAR_Y + (r() - .5) * 16 + math.sin(i * 1.7) * 3
        if i == 0 or i == n then y = TEAR_Y end
        pts[#pts+1] = {x, y}
    end
    return pts
end
local function uvVert(x, y) return {x, y, x / PW, y / PH, 1, 1, 1, 1} end
local tearMeshes = {}
local function packMeshes(img, seed)
    local key = tostring(img) .. seed
    local m = tearMeshes[key]
    if m then return m end
    local pts = tearPoints(seed)
    local bottom = {uvVert(PW / 2, PH * .62)}
    for _, p in ipairs(pts) do bottom[#bottom+1] = uvVert(p[1], p[2]) end
    bottom[#bottom+1] = uvVert(PW, PH); bottom[#bottom+1] = uvVert(0, PH); bottom[#bottom+1] = uvVert(pts[1][1], pts[1][2])
    local top = {uvVert(PW / 2, TEAR_Y * .35), uvVert(0, 0), uvVert(PW, 0)}
    for i = #pts, 1, -1 do top[#top+1] = uvVert(pts[i][1], pts[i][2]) end
    top[#top+1] = uvVert(0, 0)
    m = {bottom=g.newMesh(bottom, "fan", "static"), top=g.newMesh(top, "fan", "static"), pts=pts}
    m.bottom:setTexture(img); m.top:setTexture(img)
    tearMeshes[key] = m
    return m
end
local function packImage(pack)
    if pack.mod then return Mods.packImage(pack, "front") end   -- sobres de mods: imagen desde el mod
    return T.image("art/sobres/" .. pack.id .. ".png")
end
-- Zona opaca del PNG del sobre (los dibujos suelen traer margen transparente).
local packUV = {}
local function packBounds(pack)
    if packUV[pack.id] ~= nil then return packUV[pack.id] or nil end
    local ok, data = pcall(love.image.newImageData, pack.mod and (Mods.packPath(pack, "front") or "") or ("art/sobres/" .. pack.id .. ".png"))
    if not ok or not data then packUV[pack.id] = false; return nil end
    local w, h = data:getDimensions()
    local x0, y0, x1, y1 = w, h, 0, 0
    for y = 0, h - 1, 4 do
        for x = 0, w - 1, 4 do
            local _, _, _, a = data:getPixel(x, y)
            if a > .5 then
                if x < x0 then x0 = x end; if x > x1 then x1 = x end
                if y < y0 then y0 = y end; if y > y1 then y1 = y end
            end
        end
    end
    if x1 <= x0 then packUV[pack.id] = false; return nil end
    packUV[pack.id] = {x0 / w, y0 / h, math.min(1, (x1 + 4) / w), math.min(1, (y1 + 4) / h)}
    return packUV[pack.id]
end

-- Cara frontal del sobre (coordenadas locales 320x460) ------------------------
local function zigzag(y, dir, col, a)
    T.color(col, a)
    for i = 0, 15 do
        local x = i * 20
        g.polygon("fill", x, y, x + 10, y + 9 * dir, x + 20, y)
    end
end

local function packOverlay(app, pack, opts, top)
    -- runas del borde (se encienden al cargar)
    local charge = opts.charge or 0
    for i = 1, RUNES do
        local side = i <= RUNES / 2 and 0 or 1
        local k = (i - 1) % (RUNES / 2)
        local ins = (opts.inset or 0) + 14
        local rx = side == 0 and ins or PW - ins
        local ry = 96 + k * 50
        local lit = charge * RUNES >= i
        if lit or not packImage(pack) then
            T.color(lit and {1,.85,.45} or {.3,.25,.35}, lit and 1 or .8)
            g.polygon("fill", rx, ry - 7, rx + 5, ry, rx, ry + 7, rx - 5, ry)
        end
        if lit then T.glow(rx, ry, 18, {1,.8,.4}, .8) end
    end
    local gx = PW * (.5 + (opts.glint or 0))
    local mode = g.getBlendMode()
    g.setBlendMode("add")
    local L, R = (opts.inset or 0) + 6, PW - (opts.inset or 0) - 6
    local function cl(v) return math.max(L, math.min(R, v)) end
    for i = -5, 5 do
        local a = (1 - math.abs(i) / 6) * .07
        T.color({1, .8 + i * .03, .9 - i * .04}, a)
        local x = gx + i * 8
        g.polygon("fill", cl(x - 4), top + 20, cl(x + 4), top + 20, cl(x + 4 - 60), PH - 20, cl(x - 4 - 60), PH - 20)
    end
    g.setBlendMode(mode)
    if opts.hot and opts.hot > 0 then T.rrect(0, top, PW, PH - top, 10, {1,.9,.6}, opts.hot * .35) end
end

local function packFront(app, pack, opts)
    opts = opts or {}
    local img = packImage(pack)
    if img then
        local top = opts.torn and TEAR_Y or 0
        if opts.torn then
            local m = packMeshes(img, opts.seed or 1)
            T.color({1,1,1})
            g.draw(m.bottom)
            local k = opts.light or 1
            g.setBlendMode("add")
            T.color({1,.9,.6}, .9 * k)
            for i = 1, #m.pts - 1 do
                g.setLineWidth(3)
                g.line(m.pts[i][1], m.pts[i][2] + 2, m.pts[i + 1][1], m.pts[i + 1][2] + 2)
            end
            g.setLineWidth(1)
            g.setBlendMode("alpha")
            T.glow(PW / 2, TEAR_Y, 230, {1,.85,.5}, .75 * k)
        elseif not opts.meshed then
            local iw, ih = img:getDimensions()
            T.color({1,1,1})
            g.draw(img, 0, 0, 0, PW / iw, PH / ih)
        end
        -- el texto ya viene impreso en la imagen del sobre
        packOverlay(app, pack, opts, top)
        return
    end
    local col = C.suits[pack.suit].color
    local dark = C.suits[pack.suit].dark
    local t = app.t
    local top = opts.torn and 52 or 0
    -- cuerpo de lámina
    T.rrect(0, top, PW, PH - top, 10, T.mix(dark, {0,0,0}, .25))
    T.vgrad(0, top, PW, (PH - top) * .7, col, .45)
    T.vgrad(0, PH * .45, PW, PH * .55, {0,0,0}, .5, true)
    -- franjas diagonales de la lámina
    T.color({1,1,1}, .05)
    local function cx(v) return math.max(2, math.min(PW - 2, v)) end
    for i = 0, 13 do
        local x = i * 34 + (t * 6) % 34
        local y0 = math.max(top, 58)
        g.polygon("fill", cx(x), y0, cx(x + 14), y0, cx(x + 14 - 120), 410, cx(x - 120), 410)
    end
    -- tiras dentadas
    if not opts.torn then
        T.rrect(0, 0, PW, 50, 6, T.mix(col, {1,1,1}, .25))
        T.vgrad(0, 0, PW, 50, {1,1,1}, .35)
        zigzag(0, 1, {.05,.03,.07}, .5)
        T.color({.05,.03,.07}, .45)
        for x = 8, PW - 8, 12 do g.rectangle("fill", x, 50, 6, 2) end
    else
        -- luz que sale del interior
        local k = opts.light or 1
        T.rrect(6, top - 2, PW - 12, 10, 3, {1,.95,.75}, .9 * k)
        T.glow(PW / 2, top, 220, {1,.85,.5}, .7 * k)
    end
    T.rrect(0, 412, PW, 48, 6, T.mix(col, {1,1,1}, .15))
    T.vgrad(0, 412, PW, 48, {0,0,0}, .3, true)
    zigzag(PH, -1, {.05,.03,.07}, .5)
    -- ventana con la ilustración
    T.rrect(28, 70, 264, 214, 8, {.03,.02,.05})
    V.art(pack.art, 34, 76, 252, 202, .4)
    g.setLineWidth(3); T.rrect(30, 72, 260, 210, 8, T.gold, .9, "line"); g.setLineWidth(1)
    T.star(34, 76, 7, T.gold); T.star(286, 76, 7, T.gold); T.star(34, 278, 7, T.gold); T.star(286, 278, 7, T.gold)
    -- títulos
    T.rrect(18, 296, 284, 58, 8, {.04,.02,.06}, .85)
    T.shadowText(pack.name, 18, 302, "display", 30, T.paper, 284, "center")
    T.text(pack.count .. " cartas", 18, 338, "ui", 15, col, 284, "center")
    T.divider(40, 376, 240, T.gold, .8)
    T.text("VESPERAL", 18, 386, "display", 16, T.gold, 284, "center")
    -- runas del borde (se encienden al cargar)
    local charge = opts.charge or 0
    for i = 1, RUNES do
        local side = i <= RUNES / 2 and 0 or 1
        local k = (i - 1) % (RUNES / 2)
        local rx = side == 0 and 12 or PW - 12
        local ry = 96 + k * 50
        local lit = charge * RUNES >= i
        T.color(lit and {1,.85,.45} or {.3,.25,.35}, lit and 1 or .8)
        g.polygon("fill", rx, ry - 7, rx + 5, ry, rx, ry + 7, rx - 5, ry)
        if lit then T.glow(rx, ry, 18, {1,.8,.4}, .8) end
    end
    -- brillo holográfico que sigue la inclinación
    local glint = (opts.glint or 0)
    local gx = PW * (.5 + glint)
    local mode = g.getBlendMode()
    g.setBlendMode("add")
    for i = -5, 5 do
        local a = (1 - math.abs(i) / 6) * .07
        local hue = {1, .8 + i * .03, .9 - i * .04}
        T.color(hue, a)
        local x = gx + i * 8
        local x0, x1 = math.max(2, x - 80), math.min(PW - 2, x + 80)
        if x1 > x0 then g.polygon("fill", math.max(2, x - 4), top + 4, math.min(PW - 2, x + 4), top + 4,
            math.max(2, math.min(PW - 2, x + 4 - 60)), PH - 4, math.max(2, math.min(PW - 2, x - 4 - 60)), PH - 4) end
    end
    g.setBlendMode(mode)
    if opts.hot then
        T.rrect(0, top, PW, PH - top, 10, {1,.9,.6}, opts.hot * .35)
    end
end

-- Sobre en 3D centrado en (x,y). scale = ancho en pantalla / PW.
local function drawPack(app, pack, x, y, scale, rx, ry, opts)
    opts = opts or {}
    local a = opts.alpha or 1
    local col = C.suits[pack.suit].color
    -- sombra elíptica
    T.color({0,0,0}, .45 * a)
    g.ellipse("fill", x, y + PH * scale * .56, PW * scale * .42, PW * scale * .07, 32)
    if opts.glow then T.glow(x, y, PW * scale * 1.3, opts.glowColor or col, opts.glow * a) end
    opts.glint = opts.glint or (ry * 1.6 + math.sin(app.t * .6) * .15)
    g.push()
    g.translate(x, y)
    g.scale(scale)
    local img = packImage(pack)
    local meshed = img and not opts.torn
    opts.meshed = meshed
    local uv = meshed and packBounds(pack)
    local bw, bh = PW, PH
    if uv then  -- la caja toma la forma real del sobre, sin márgenes vacíos
        local iw, ih = img:getDimensions()
        local ar = ((uv[3] - uv[1]) * iw) / ((uv[4] - uv[2]) * ih)
        bw = PH * ar
    end
    D.box(0, 0, bw, bh, meshed and 5 or PD, rx, ry, function(fw, fh)
        opts.inset = meshed and (PW - fw) / 2 or 0
        if meshed then g.translate((fw - PW) / 2, 0) end
        packFront(app, pack, opts)
    end, T.mix(C.suits[pack.suit].dark, col, .35), T.mix(col, {1,1,1}, .2), a,
        meshed and {frontImg=img, bulge=24, uv=uv, overlayZ=18, noSides=true} or nil)
    g.pop()
end

-- Estantería ------------------------------------------------------------------
local function tiltFor(id, x, y, w, h, app)
    local t = S.tilt[id] or {rx=0, ry=0, hover=0}
    local over = T.inside(x - w/2, y - h/2, w, h, app.mx, app.my)
    local trx = over and -(app.my - y) / h * .5 or math.sin(app.t * .7 + x) * .05
    local tryy = over and (app.mx - x) / w * .7 or math.sin(app.t * .5 + x * .01) * .12
    local k = math.min(1, app.dt * 8)
    t.rx = t.rx + (trx - t.rx) * k
    t.ry = t.ry + (tryy - t.ry) * k
    t.hover = t.hover + ((over and 1 or 0) - t.hover) * k
    S.tilt[id] = t
    return t, over
end

local function buyPack(app, pack, fromX, fromY, confirmed)
    if app.data.oro < pack.price then app:notify("No tienes oro suficiente."); app:play("error"); return end
    if not confirmed then
        app:confirmBuy(pack.name, pack.price .. " oro", function() buyPack(app, pack, fromX, fromY, true) end)
        return
    end
    app.data.oro = app.data.oro - pack.price
    S.open = {pack=pack, stage="arrive", t0=app.t, cards=rollPack(app, pack), charge=0, fromX=fromX, fromY=fromY,
        shake=0, seed=love.math.random(1, 99999)}
    app:play("whoosh")
    app:save()
    app:play("buy")
end

local function drawPacks(app)
    local np = #K.packs
    local gap = math.min(390, 1180 / np)
    for i, pack in ipairs(K.packs) do
        local x, y = T.W / 2 + (i - (np + 1) / 2) * gap, 340
        local t, over = tiltFor(pack.id, x, y, 200, 300, app)
        local float = math.sin(app.t * 1.2 + i * 1.7) * 6
        local scale = (np > 3 and .5 or .62) + t.hover * .05
        -- nombre en una sola línea (se reduce si no cabe) y la descripción justo debajo
        local ns = np > 3 and 22 or 28
        while T.width(pack.name, "display", ns) > gap - 16 and ns > 13 do ns = ns - 1 end
        T.text(pack.name, x - gap / 2 + 6, 112 + (22 - math.min(22, ns)) / 2, "display", ns, T.paper, gap - 12, "center")
        T.text(pack.text, x - gap / 2 + 6, 146, "ui", np > 3 and 13 or 17, C.suits[pack.suit].color, gap - 12, "center")
        local idle = 1 - t.hover
        local rx = t.rx * 1.3 + math.sin(app.t * .8 + i) * .06 * idle
        local ry = t.ry * 1.5 + math.sin(app.t * .55 + i * 2) * .22 * idle
        drawPack(app, pack, x, y + float - t.hover * 10, scale, rx, ry, {glow=.15 + t.hover * .35})
        T.hit(app, x - 90, y - 140, 180, 280, function() buyPack(app, pack, x, y) end)
        local can = app.data.oro >= pack.price
        local bw = math.min(250, gap - 20)
        T.button(app, "buy_" .. pack.id, (np > 3 and "" or "Abrir · ") .. pack.price .. " oro", x - bw / 2, 560, bw, 54, function()
            buyPack(app, pack, x, y)
        end, {style=can and "gold" or "normal", disabled=not can, icon="coin", size=19})
        -- probabilidades: una línea discreta bajo el sobre (sin ventana encima de los sobres)
        do
            local short = {"C", "R", "M", "A"}
            local cols = {T.paper, {.45,.7,1}, {1,.62,.28}, {1,.86,.45}}
            local parts = {}
            for r = 1, 4 do
                if pack.odds[r] > 0 then parts[#parts+1] = {short[r] .. " " .. math.floor(pack.odds[r] * 100 + .5) .. "%", cols[r]} end
            end
            local tw = 0
            for _, pt in ipairs(parts) do tw = tw + T.width(pt[1], "ui", 13) + 10 end
            local px = x - (tw - 10) / 2
            for _, pt in ipairs(parts) do
                T.text(pt[1], px, 520, "ui", 13, pt[2], nil, nil, over and 1 or .65)
                px = px + T.width(pt[1], "ui", 13) + 10
            end
        end
    end
    T.text("Probabilidad por carta: C común · R rara · M mítica · A arcano. Las repetidas se convierten en oro.", 0, 630, "ui", 14, T.muted, T.W, "center")
end

-- Barajas: caja 2.5D con abanico de cartas --------------------------------------
local function deckFront(app, d, w, h)
    local img = T.image("art/barajas/" .. d.id .. "_frente.png") or T.image("art/barajas/" .. d.id .. ".png")
    if img then
        local iw, ih = img:getDimensions()
        T.drawCover(img, 0, 0, w, h)
        return
    end
    local col = C.suits[d.suit].color
    T.rrect(0, 0, w, h, 6, T.mix(C.suits[d.suit].dark, {0,0,0}, .2))
    V.art(d.art, 8, 8, w - 16, h * .62, .4)
    T.vgrad(8, 8 + h * .62 - 50, w - 16, 50, {0,0,0}, .75, true)
    g.setLineWidth(2); T.rrect(8, 8, w - 16, h * .62, 4, T.gold, .9, "line"); g.setLineWidth(1)
    local s = w / 150
    T.spaced(d.name, 10 * s, h * .62 + 14 * s, "serif", 15 * s, T.paper, w - 20 * s, "center", .18)
    T.rule(w * .2, h * .62 + 36 * s, w * .6, T.gold, .8)
    T.spaced(d.style, 10 * s, h * .62 + 42 * s, "serif", 7.5 * s, col, w - 20 * s, "center", .3)
end

-- Parte de atrás: descripción completa de la baraja.
local function deckBack(app, d, w, h)
    local col = C.suits[d.suit].color
    local img = T.image("art/barajas/" .. d.id .. "_dorso.png")
    if img then
        local iw, ih = img:getDimensions()
        T.drawCover(img, 0, 0, w, h)
        T.rrect(10, 10, w - 20, h - 20, 6, {.02,.01,.04}, .55)
    else
        T.rrect(0, 0, w, h, 6, T.mix(C.suits[d.suit].dark, {0,0,0}, .35))
        g.setLineWidth(2); T.rrect(6, 6, w - 12, h - 12, 5, T.gold, .7, "line"); g.setLineWidth(1)
    end
    local s = w / 150
    T.spaced(d.name, 12 * s, 14 * s, "serif", 13 * s, T.gold, w - 24 * s, "center", .18)
    T.spaced(d.style, 12 * s, 32 * s, "serif", 6.5 * s, col, w - 24 * s, "center", .35)
    T.rule(w * .18, 44 * s, w * .64, T.gold, .8)
    T.text(d.summary, 14 * s, 50 * s, "serifR", 8 * s, T.paper, w - 28 * s, "center")
    T.spaced("Ventaja", 12 * s, 88 * s, "serif", 6.5 * s, T.gold, w - 24 * s, "center", .35)
    T.text(d.passive, 14 * s, 98 * s, "serifR", 7.5 * s, T.paper, w - 28 * s, "center")
    T.text(d.pokerNote, 14 * s, 128 * s, "serifR", 7 * s, T.muted, w - 28 * s, "center")
    local stats = {{"Ataque", d.stats.ataque, T.red}, {"Defensa", d.stats.defensa, T.blue}, {"Póker", d.stats.poker, T.violet}, {"Dificultad", d.stats.dificultad, T.gold}}
    for i, st in ipairs(stats) do
        local yy = (152 + (i - 1) * 8) * s
        T.text(st[1], 12, yy - 2 * s, "ui", 7 * s, T.muted)
        for j = 1, 5 do T.rrect(70 * s + (j - 1) * 11 * s, yy, 9 * s, 6 * s, 1, j <= st[2] and st[3] or {.2,.16,.24}) end
    end
    T.spaced(#d.cards .. " cartas · Vesperal", 10 * s, h - 15 * s, "serifR", 5.5 * s, T.faint, w - 20 * s, "center", .25)
end

-- Lomo: nombre en vertical.
local function deckSpine(app, d, dd, h)
    local col = C.suits[d.suit].color
    if not T.image("art/barajas/" .. d.id .. "_lomo.png") then
        T.rrect(2, 4, dd - 4, h - 8, 3, T.mix(C.suits[d.suit].dark, col, .25))
        T.color(T.gold, .8); g.rectangle("fill", 3, 14, dd - 6, 2); g.rectangle("fill", 3, h - 16, dd - 6, 2)
    end
    T.suitIcon(d.suit, dd / 2, 26, dd * .2, col)
    T.color(T.gold, .7); g.rectangle("fill", dd * .25, 44, dd * .5, 1); g.rectangle("fill", dd * .25, h - 40, dd * .5, 1)
    g.push(); g.translate(dd / 2, h / 2); g.rotate(math.pi / 2)
    local size = math.min(dd * .42, 20)
    T.spaced(d.name, -(h - 110) / 2, -size * .62, "serif", size, T.gold, h - 110, "center", .3)
    g.pop()
end


-- Caja plana en 2D. flip: 0 = frente, 1 = dorso (se voltea como una carta).
local function flatBox(x, y, w, h, rot, flip, front, back, alpha)
    local c = math.cos((flip or 0) * math.pi)
    local sx = math.max(.02, math.abs(c))
    T.color({0,0,0}, .4 * (alpha or 1)); g.ellipse("fill", x, y + h * .53, w * .55 * sx + 10, 12, 32)
    local oa, ol = T.gAlpha, T.localScale
    T.gAlpha = oa * (alpha or 1)
    g.push(); g.translate(x, y); g.rotate(rot or 0); g.scale(sx, 1); g.translate(-w / 2, -h / 2)
    T.rrect(4, 6, w, h, 8, {0,0,0}, .35)
    if c >= 0 then front(w, h) else back(w, h) end
    g.pop()
    T.gAlpha, T.localScale = oa, ol
end

local function drawDeck(app, d, x, y, w, h)
    local t, over = tiltFor("deck_" .. d.id, x, y, w + 40, h + 80, app)
    local col = C.suits[d.suit].color
    local owned = app.data.decks[d.id]
    -- abanico de tres cartas con paralaje
    local sample = {d.cards[#d.cards], d.cards[#d.cards - 2], d.cards[#d.cards - 1]}
    local fan = {{a=-.28, z=0}, {a=.28, z=10}, {a=0, z=22}}
    local lift = t.hover * 24
    for i, f in ipairs(fan) do
        local px = x + math.sin(f.a) * 48 + t.ry * f.z * 1.6
        local py = y - h * .42 - lift - math.cos(f.a) * 14 - t.rx * f.z
        V.card(sample[i], false, px, py, 108, {rot=f.a + t.ry * .1, dim=not owned})
    end
    flatBox(x, y - t.hover * 10, w, h, t.ry * .06, 0, function(fw, fh) deckFront(app, d, fw, fh) end,
        function(fw, fh) deckBack(app, d, fw, fh) end, owned and 1 or .9)
    T.hit(app, x - w/2 - 20, y - h/2 - 20, w + 40, h + 40, function() S.viewDeck(app, d) end)

    return over
end

-- Barajas de póker -------------------------------------------------------------
local boxTitle

-- Texto impreso de las cajas: serif en mayúsculas espaciadas, centrado y siempre dentro.
local function specials(d)
    local deck = d.build()
    local counts, order = {}, {"gold", "glass", "wild", "steel"}
    for _, c in ipairs(deck) do if c.mod then counts[c.mod] = (counts[c.mod] or 0) + 1 end end
    local parts = {}
    for _, k in ipairs(order) do
        if counts[k] then
            local n = PK.mods[k].name:lower()
            if counts[k] > 1 then n = (k == "wild") and "comodines" or n .. "s" end
            parts[#parts+1] = counts[k] .. " " .. n
        end
    end
    return #deck, parts, counts
end

boxTitle = function(d, w, h, ink, accent)
    local s = w / 150
    local y = h * .6
    T.spaced(d.short or d.name, 18 * s, y, "serif", 19 * s, ink, w - 36 * s, "center", .2)
    T.rule(w * .22, y + 27 * s, w * .56, ink, .8)
    T.spaced(d.style, 20 * s, y + 32 * s, "serif", 7.5 * s, accent, w - 40 * s, "center", .3)
    local n, parts = specials(d)
    local line = n .. " cartas" .. (parts[1] and (" · " .. parts[1]) or "")
    T.spaced(line, 22 * s, y + 45 * s, "serifR", 6 * s, ink, w - 44 * s, "center", .22, .8)
end

local function boxSpine(name, dd, h, ink, accent, suit)
    T.suitIcon(suit, dd / 2, 26, dd * .2, accent)
    T.color(ink, .7); g.rectangle("fill", dd * .25, 44, dd * .5, 1); g.rectangle("fill", dd * .25, h - 40, dd * .5, 1)
    g.push(); g.translate(dd / 2, h / 2); g.rotate(math.pi / 2)
    local avail = h - 110
    local size = math.min(dd * .5, 22)
    local tw = 0
    T.spaced(name, -avail / 2, -size * .62, "serif", size, ink, avail, "center", .35)
    g.pop()
    T.spaced("VSP", 0, h - 30, "serifR", math.min(9, dd * .2), ink, dd, "center", .2, .7)
end

local function pokerFront(app, d, w, h)
    local img = T.image("art/barajas/" .. d.id .. "_frente.png")
    if img then
        local iw, ih = img:getDimensions()
        T.drawCover(img, 0, 0, w, h)
        return   -- el nombre ya viene impreso en la caja
    else
        T.rrect(0, 0, w, h, 6, d.dark)
        T.vgrad(0, 0, w, h * .6, d.color, .35)
        g.setLineWidth(3); T.rrect(7, 7, w - 14, h - 14, 6, T.gold, .85, "line"); g.setLineWidth(1)
        T.rrect(14, 14, w - 28, h - 28, 4, T.gold, .35, "line")
        local cx, cy = w / 2, h * .38
        T.glow(cx, cy, w * .6, d.color, .35)
        local r = w * .2
        T.color(T.gold, .6); g.circle("line", cx, cy, r * 1.35, 40)
        for i = 1, 4 do
            local an = (i - 1) * math.pi / 2 - math.pi / 2
            T.suitIcon(i, cx + math.cos(an) * r, cy + math.sin(an) * r, w * .075, C.suits[i].color)
        end
        T.star(cx, cy, w * .07, T.gold)
        for _, c in ipairs({{20, 20}, {w - 20, 20}, {20, h - 20}, {w - 20, h - 20}}) do T.star(c[1], c[2], 5, T.gold) end
    end
    boxTitle(d, w, h, T.gold, d.color)
end

local function pokerBack(app, d, w, h)
    local img = T.image("art/barajas/" .. d.id .. "_dorso.png")
    if img then
        local iw, ih = img:getDimensions()
        T.drawCover(img, 0, 0, w, h)
        T.rrect(10, 10, w - 20, h - 20, 6, {.02,.01,.04}, .55)
    else
        T.rrect(0, 0, w, h, 6, T.mix(d.dark, {0,0,0}, .3))
        g.setLineWidth(2); T.rrect(6, 6, w - 12, h - 12, 5, T.gold, .7, "line"); g.setLineWidth(1)
    end
    local s = w / 150
    T.color(T.gold, .8); g.circle("line", w / 2, 22 * s, 6 * s, 20)
    T.suitIcon(d.suit, w / 2, 22 * s, 4 * s, T.gold)
    T.spaced(d.short or d.name, 12 * s, 34 * s, "serif", 15 * s, T.gold, w - 24 * s, "center", .2)
    T.spaced("Baraja de póker", 12 * s, 54 * s, "serif", 6.5 * s, d.color, w - 24 * s, "center", .35)
    T.rule(w * .18, 66 * s, w * .64, T.gold, .8)
    T.text(d.perk, 14 * s, 74 * s, "serifR", 8.5 * s, T.paper, w - 28 * s, "center")
    local n, parts, counts = specials(d)
    local yy = 136 * s
    T.rule(w * .3, yy, w * .4, T.gold, .5)
    yy = yy + 8 * s
    T.spaced(n .. " cartas", 12 * s, yy, "serif", 7 * s, T.paper, w - 24 * s, "center", .3)
    yy = yy + 12 * s
    for _, k in ipairs({"gold", "glass", "wild", "steel"}) do
        if counts[k] then
            local nm = PK.mods[k].name:lower()
            if counts[k] > 1 then nm = (k == "wild") and "comodines" or nm .. "s" end
            T.spaced(counts[k] .. " " .. nm, 12 * s, yy, "serif", 6.5 * s, PK.mods[k].color, w - 24 * s, "center", .3)
            yy = yy + 10 * s
        end
    end
    T.spaced("Vesperal · Naipes de medianoche", 20 * s, h - 17 * s, "serifR", 5 * s, T.faint, w - 40 * s, "center", .25)
end

local function pokerSpine(app, d, dd, h)
    if not T.image("art/barajas/" .. d.id .. "_lomo.png") then
        T.rrect(2, 4, dd - 4, h - 8, 3, T.mix(d.dark, d.color, .25))
        T.color(T.gold, .8); g.rectangle("fill", 3, 14, dd - 6, 2); g.rectangle("fill", 3, h - 16, dd - 6, 2)
    end
    boxSpine(d.short or d.name, dd, h, T.gold, d.color, d.suit)
end

local function pokerSample(d)
    local deck = d.build()
    local special, plain = {}, {}
    for _, c in ipairs(deck) do if c.mod then special[#special+1] = c else plain[#plain+1] = c end end
    local out = {}
    for i = 1, 3 do out[i] = special[i] or plain[#plain - i * 5] or plain[1] end
    return out
end

-- Caja genérica: kind = "poker" o "mazo"
local function faces(app, kind, d)
    if kind == "poker" then
        return function(w, h) pokerFront(app, d, w, h) end, function(w, h) pokerBack(app, d, w, h) end,
            function(dd, h) pokerSpine(app, d, dd, h) end, d.dark, d.color
    end
    return nil
end

-- Visor grande: frente y dorso de la caja.
function S.viewDeck(app, d, kind)
    local st = {f=0, side=0}
    local poker = kind == "poker"
    local col = poker and d.color or C.suits[d.suit].color
    local dark = poker and d.dark or C.suits[d.suit].dark
    local NR = require("scenes.newrun")
    app.modal = {
        sticky = true,
        outside = function() app.modal = nil end,
        draw = function()
            T.fill({.02,.01,.03}, .85)
            local cx, cy = 330, 380
            local bw, bh = 270, 360
            st.f = st.f + (st.side - st.f) * math.min(1, app.dt * 9)
            T.glow(cx, cy, 300, col, .25)
            local bob = math.sin(app.t * 1.6) * 4
            local front = poker and function(fw, fh) pokerFront(app, d, fw, fh) end or function(fw, fh) deckFront(app, d, fw, fh) end
            local back = poker and function(fw, fh) pokerBack(app, d, fw, fh) end or function(fw, fh) deckBack(app, d, fw, fh) end
            flatBox(cx, cy - 20 + bob, bw, bh, 0, st.f, front, back, 1)
            T.hit(app, cx - bw / 2, cy - 20 - bh / 2, bw, bh, function() st.side = 1 - st.side; app:play("flip") end)
            T.text("Pulsa la caja para darle la vuelta", cx - 200, 650, "ui", 15, T.muted, 400, "center")
            T.button(app, "dv_f", "Frente", cx - 130, 590, 120, 40, function() if st.side ~= 0 then st.side = 0; app:play("flip") end end,
                {style=st.side == 0 and "normal" or "ghost", selected=st.side == 0, size=15})
            T.button(app, "dv_d", "Dorso", cx + 10, 590, 120, 40, function() if st.side ~= 1 then st.side = 1; app:play("flip") end end,
                {style=st.side == 1 and "normal" or "ghost", selected=st.side == 1, size=15})
            -- información
            local px = 640
            T.text(d.name, px, 70, "display", 40, T.gold)
            T.text(d.style, px + 2, 120, "ui", 18, col)
            local owned
            if poker then
                T.text(d.perk, px, 156, "body", 18, T.paper, 590)
                T.text("Cartas especiales de esta baraja", px, 250, "ui", 15, T.muted)
                local deck = d.build()
                local shown, seen = {}, {}
                for _, c in ipairs(deck) do
                    if c.mod and not seen[c.mod .. c.r] then seen[c.mod .. c.r] = true; shown[#shown+1] = c end
                end
                if #shown == 0 then shown = {deck[8], deck[16], deck[24], deck[32]} end
                for i, c in ipairs(shown) do
                    if i <= 6 then
                        local x = px + 40 + (i - 1) * 96
                        V.poker(c, x, 340, 70)
                        if c.mod then T.text(PK.mods[c.mod].name, x - 46, 400, "ui", 14, PK.mods[c.mod].color, 92, "center") end
                    end
                end
                T.text(#deck .. " cartas en total. Úsala al empezar una expedición (elige la baraja de póker junto a tu mazo).", px, 440, "body", 15, T.muted, 590)
                for i, k in ipairs({"gold", "glass", "wild", "steel"}) do
                    local m = PK.mods[k]
                    T.text(m.name .. ": ", px, 486 + (i - 1) * 24, "ui", 14, m.color)
                    T.text(m.text, px + 90, 486 + (i - 1) * 24, "body", 14, T.paper, 500)
                end
                owned = app.data.pokerDecks[d.id]
            else
                T.text(d.summary, px, 152, "body", 17, T.paper, 580)
                T.text("Ventaja", px, 206, "ui", 15, T.gold)
                T.text(d.passive, px + 90, 206, "body", 16, T.paper, 490)
                T.text("Póker", px, 246, "ui", 15, T.gold)
                T.text(d.pokerNote, px + 90, 246, "body", 16, T.paper, 490)
                T.text("Cartas (" .. #d.cards .. ")", px, 290, "ui", 15, T.muted)
                local hovered = NR.cardList(app, d.cards, px, 314, 560)
                if hovered then V.card(hovered, false, 1150, 470, 200, {}) end
                owned = app.data.decks[d.id]
            end
            if owned then
                T.button(app, "dv_buy", "Ya es tuya · Jugar", px, 640, 280, 52, function() app.modal = nil; app:go("newrun") end, {size=19})
            else
                local can = app.data.oro >= d.price
                T.button(app, "dv_buy", "Comprar · " .. d.price .. " oro", px, 640, 280, 52, can and function() app:confirmBuy(d.name, d.price .. " oro", function()
                    app.data.oro = app.data.oro - d.price
                    if poker then app.data.pokerDecks[d.id] = true else app.data.decks[d.id] = true end
                    app:save(); app:play("rare"); app:play("chord")
                    app.pulseTime = app.t
                    app:notify("Nueva baraja: " .. d.name, T.gold)
                end) end or nil, {style="gold", icon="coin", size=19})
            end
            T.button(app, "dv_close", "Cerrar", px + 300, 640, 160, 52, function() app.modal = nil end, {style="ghost", size=18})
        end,
    }
end

local function drawPokerDeck(app, d, x, y, w, h)
    local t = tiltFor("pk_" .. d.id, x, y, w + 40, h + 80, app)
    local owned = app.data.pokerDecks[d.id]
    -- abanico de cartas de póker
    local sample = pokerSample(d)
    local fan = {{a=-.3, z=0}, {a=.3, z=10}, {a=0, z=22}}
    local lift = t.hover * 26
    for i, f in ipairs(fan) do
        local px = x + math.sin(f.a) * 46 + t.ry * f.z * 1.6
        local py = y - h * .44 - lift - math.cos(f.a) * 12 - t.rx * f.z
        V.poker(sample[i], px, py, 74, {rot=f.a + t.ry * .1, dim=not owned})
    end
    flatBox(x, y - t.hover * 10, w, h, t.ry * .06, 0, function(fw, fh) pokerFront(app, d, fw, fh) end,
        function(fw, fh) pokerBack(app, d, fw, fh) end, owned and 1 or .9)
    T.hit(app, x - w/2 - 20, y - h/2 - 20, w + 40, h + 40, function() S.viewDeck(app, d, "poker") end)
end

local function drawPokerDecks(app)
    -- carrusel lateral: rueda del ratón o arrastrar (con el dedo en el móvil)
    local nd = #PK.decks
    local gap = 206
    local sc = 1
    S.pk = S.pk or {x=0, target=0}
    U.hscrollMove(app, S.pk)
    local left, right = 40, T.W - 40
    local content = nd * gap
    local off = U.hscroll(app, S.pk, content, right - left)
    if content <= right - left then off = -((right - left) - content) / 2 end
    g.setScissor()
    for i, d in ipairs(PK.decks) do
        local x = left + gap / 2 + (i - 1) * gap - off
        if x < left - gap or x > right + gap then goto continue end
        local owned = app.data.pokerDecks[d.id]
        local half = gap / 2 - 4
        drawPokerDeck(app, d, x, 340, 132 * sc, 176 * sc)
        T.text(d.name, x - half, 460, "display", sc < 1 and 16 or 18, owned and T.paper or T.muted, half * 2, "center")
        T.text(d.style, x - half, 486, "ui", 14, d.color, half * 2, "center")
        T.text(d.perk, x - half + 4, 510, "body", 12, T.paper, half * 2 - 8, "center")
        if owned then
            T.text(d.price == 0 and "Incluida" or "Ya es tuya", x - half, 604, "ui", 16, T.green, half * 2, "center")
        else
            local can = app.data.oro >= d.price
            local bw = math.min(170, half * 2 - 6)
            T.button(app, "pkb_" .. d.id, d.price .. " oro", x - bw / 2, 592, bw, 46, can and function() app:confirmBuy(d.name, d.price .. " oro", function()
                app.data.oro = app.data.oro - d.price
                app.data.pokerDecks[d.id] = true
                app:save(); app:play("rare"); app:play("chord")
                X.burst(S.fx, x, 300, d.color, 60, 320, 1.1, 7)
                app.pulseTime = app.t
                app:notify("Nueva baraja de póker: " .. d.name, T.gold)
            end) end or nil, {style="gold", icon="coin", size=17})
        end
        ::continue::
    end
    U.hscrollBar(app, S.pk, 340, 678, 600)
    T.text("Pulsa una baraja para verla de cerca · desliza o usa la rueda para ver más", 0, 120, "ui", 15, T.muted, T.W, "center")
end

local function drawDecks(app)
    local list = {}
    for _, d in ipairs(K.decks) do if d.price > 0 then list[#list+1] = d end end
    for i, d in ipairs(list) do
        local x = 180 + (i - 1) * 306
        local owned = app.data.decks[d.id]
        local col = C.suits[d.suit].color
        drawDeck(app, d, x, 330, 150, 200)
        T.panel(x - 140, 450, 280, 196, {r=10, fill={.06,.04,.09}, alpha=.92})
        T.text(d.summary, x - 126, 460, "body", 15, T.paper, 252)
        T.text("Ventaja", x - 126, 524, "ui", 13, T.gold)
        T.text(d.passive, x - 126, 541, "body", 14, T.paper, 252)
        T.text(d.pokerNote, x - 126, 590, "body", 13, T.muted, 252)
        if owned then
            T.button(app, "dk_" .. d.id, "Ya es tuya · Jugar", x - 125, 656, 250, 46, function() app:go("newrun") end, {size=17})
        else
            local can = app.data.oro >= d.price
            T.button(app, "dk_" .. d.id, "Comprar · " .. d.price .. " oro", x - 125, 656, 250, 46, can and function() app:confirmBuy(d.name, d.price .. " oro", function()
                app.data.oro = app.data.oro - d.price
                app.data.decks[d.id] = true
                app:save()
                app:play("rare")
                X.burst(S.fx, x, 300, col, 60, 320, 1.1, 7)
                X.ring(S.fx, x, 300, 160, col, .7)
                app.pulseTime = app.t
                app:notify("Nueva baraja: " .. d.name, T.gold)
            end) end or nil, {style="gold", icon="coin", size=17})
        end
    end
end

-- Apertura ---------------------------------------------------------------------
local CENTER_X, CENTER_Y = 640, 350

-- Mazo de revelado (como en los juegos de cartas coleccionables) ----------------
local STACK_X, STACK_Y, STACK_W = 600, 372, 236
local function stackPos(o, i)
    local depth = i - (o.cur or 1)
    return STACK_X + depth * 5, STACK_Y - depth * 5
end
local function viewedPos(k)
    return 1006 + ((k - 1) % 2) * 124, 170 + math.floor((k - 1) / 2) * 168, 100
end
-- Aura en pixel art alrededor de una carta: contornos escalonados que laten hacia fuera.
local function pixelAura(x, y, w, col, strength)
    local h = w * 1.4
    local P = 3
    for layer = 1, 4 do
        local grow = layer * 7 + math.floor(math.sin(love.timer.getTime() * 3 + layer) * 2)
        local a = strength * (.55 - layer * .11)
        if a > 0 then
            local x0, y0 = math.floor((x - w / 2 - grow) / P) * P, math.floor((y - h / 2 - grow) / P) * P
            local ww, hh = math.floor((w + 2 * grow) / P) * P, math.floor((h + 2 * grow) / P) * P
            local k = 2 + layer
            T.color(col, a)
            g.rectangle("fill", x0 + k * P, y0, ww - 2 * k * P, P)
            g.rectangle("fill", x0 + k * P, y0 + hh - P, ww - 2 * k * P, P)
            g.rectangle("fill", x0, y0 + k * P, P, hh - 2 * k * P)
            g.rectangle("fill", x0 + ww - P, y0 + k * P, P, hh - 2 * k * P)
            for st = 1, k - 1 do   -- esquinas en escalón
                g.rectangle("fill", x0 + st * P, y0 + (k - st) * P, P, P)
                g.rectangle("fill", x0 + ww - (st + 1) * P, y0 + (k - st) * P, P, P)
                g.rectangle("fill", x0 + st * P, y0 + hh - (k - st + 1) * P, P, P)
                g.rectangle("fill", x0 + ww - (st + 1) * P, y0 + hh - (k - st + 1) * P, P, P)
            end
        end
    end
end
-- Ondas expansivas en pixel art, como ondas de sonido: anillos que crecen, se apagan y pueden
-- ondular (wob = amplitud, lobes = número de crestas, spin = giro) o cambiar de color (rainbow).
S.waves = {}
local function addWave(x, y, col, maxR, dur, thick, opts)
    opts = opts or {}
    S.waves[#S.waves + 1] = {x=x, y=y, col=col, r=maxR or 420, d=dur or .9, th=thick or 9, t0=love.timer.getTime() + (opts.delay or 0),
        wob=opts.wob, lobes=opts.lobes or 6, spin=opts.spin or 0, rainbow=opts.rainbow, dash=opts.dash}
end
local RAINBOW = {{1,.35,.35}, {1,.7,.25}, {1,.95,.4}, {.4,.95,.5}, {.35,.7,1}, {.7,.45,1}}
local function drawWaves()
    local now = love.timer.getTime()
    local P = 3
    for i = #S.waves, 1, -1 do
        local wv = S.waves[i]
        local k = (now - wv.t0) / wv.d
        if k >= 1 then table.remove(S.waves, i)
        elseif k >= 0 then
            local e = 1 - (1 - k) ^ 3
            local r = 20 + wv.r * e
            local th = math.max(P, math.floor(wv.th * (1 - k) / P + .5) * P)
            local cx, cy = math.floor(wv.x / P) * P, math.floor(wv.y / P) * P
            if not wv.wob and not wv.rainbow and not wv.dash then
                T.color(wv.col, (1 - k) * .75)
                V.pixelRing(cx, cy, r, th, P)
            else
                -- anillo ondulado píxel a píxel
                local steps = math.max(24, math.floor(2 * math.pi * r / P))
                local amp = (wv.wob or 0) * (1 - k) * r * .08
                for st = 0, steps - 1 do
                    if not wv.dash or (st % 6) < 3 then
                        local an = st / steps * math.pi * 2
                        local rr = r + amp * math.sin(an * wv.lobes + wv.spin * now * 6)
                        local col = wv.rainbow and RAINBOW[(math.floor(st / steps * 6 + now * 4) % 6) + 1] or wv.col
                        T.color(col, (1 - k) * .8)
                        for tt = 0, th - 1, P do
                            local qx = math.floor((cx + math.cos(an) * (rr - tt)) / P) * P
                            local qy = math.floor((cy + math.sin(an) * (rr - tt)) / P) * P
                            g.rectangle("fill", qx, qy, P, P)
                        end
                    end
                end
            end
        end
    end
end
S.drawWaves = drawWaves

-- ¿Merece revelación épica? La última si es Mítica o mejor, y cualquier Arcano.
local function isSpecial(o, i)
    local r = C.byId[o.cards[i].id].rarity
    return r >= 4 or (i == #o.cards and r >= 3)
end
S.isSpecial = isSpecial

-- Toca la carta de arriba: darle la vuelta (o cargar la especial) o pasar a la siguiente.
local function advanceStack(app, o)
    local i = o.cur or 1
    local c = o.cards[i]
    if not c or o.stage ~= "reveal" then return end
    if not c.flipped then
        if isSpecial(o, i) then
            if not c.charging then
                c.charging = app.t
                app:play("reveal_charge")
            end
        else
            S.flipCard(app, o, c, STACK_X, STACK_Y)
        end
        return
    end
    if app.t - c.ft < .35 then return end
    c.vt = app.t
    o.cur = i + 1
    app:play("slide", 1 + i * .04)
    if o.cur > #o.cards then o.endAt = app.t + .5 end
end
S.advanceStack = advanceStack

function S.drawStack(app, o, t)
    local n = #o.cards
    o.cur = o.cur or 1
    local hovered
    -- resto del mazo (de atrás hacia delante)
    for i = n, o.cur, -1 do
        local c = o.cards[i]
        local card = C.byId[c.id]
        local rc = C.rarities[card.rarity].color
        local tx, ty = stackPos(o, i)
        local x, y, w, rot, flip = tx, ty, STACK_W, 0, -1
        if o.stage == "tear" then
            -- salen del sobre una a una y caen en el mazo
            local ts = .5 + (n - i) * .09
            local k = smooth((t - ts) / .7)
            if k <= 0 then goto skip end
            local sx, sy = CENTER_X, CENTER_Y - 110
            x = sx + (tx - sx) * k
            y = sy + (ty - sy) * k - math.sin(k * math.pi) * 120
            w = STACK_W * (.45 + .55 * k)
            rot = (1 - k) * ((i % 2 == 0) and .5 or -.5)
        elseif i == o.cur then
            -- carta de arriba
            if c.flipped then
                local fk = math.min(1, math.max(0, (app.t - c.ft) / .32))
                flip = fk * 2 - 1
                -- al girar se acerca a ti (sube y crece un poco), así se ve que gira por delante
                local lift = math.sin(fk * math.pi)
                y = y - lift * 26
                w = w * (1 + lift * .12)
            end
            local special = isSpecial(o, i) and not c.flipped
            if special then
                local p = math.sin(app.t * 5) * .5 + .5
                local chg = c.charging and math.min(1, (app.t - c.charging) / 1.4) or 0
                T.glow(x, y, w * (1.1 + chg * .6), rc, .18 + .12 * p + chg * .25)
                pixelAura(x, y, w * (1 + chg * .08), rc, .6 + .4 * p + chg)
                if chg > 0 then
                    x = x + (love.math.random() - .5) * 14 * chg
                    y = y + (love.math.random() - .5) * 14 * chg
                    w = w * (1 + chg * .08)
                    if love.math.random() < chg * .6 then
                        X.inward(S.fx, x, y, 260, rc, 1)
                    end
                else
                    rot = math.sin(app.t * 20) * .015
                end
            end
            local popK = c.flipped and math.max(0, 1 - math.max(0, app.t - c.ft - .32) * 3) or 0
            w = w * (1 + popK * .12)
            local over = T.inside(x - w / 2, y - w * .7, w, w * 1.4, app.mx, app.my)
            if over and not c.flipped then y = y - 6 end
            if c.flipped and flip >= 1 then hovered = c end
            T.hit(app, x - w / 2, y - w * .7, w, w * 1.4, function() advanceStack(app, o) end)
        end
        V.card(c.id, false, x, y, w, {flip=flip, rot=rot, foil=c.foil or nil, full=c.full or nil,
            glow=(c.flipped and flip >= 1) and rc or nil, glowPulse=.6})
        if i == o.cur and c.flipped and flip >= 1 then
            if c.new then T.newTag(x, y - w * .7 - 24)
            else T.text("Repetida · +" .. c.gold .. " oro", x - w / 2, y + w * .7 + 10, "ui", 15, T.muted, w, "center") end
            T.text(C.rarities[card.rarity].name, x - w / 2, y + w * .7 + (c.new and 10 or 30), "display", 18, rc, w, "center")
        end
        ::skip::
    end
    -- cartas ya vistas: vuelan por delante del mazo y se colocan a la derecha
    for k = 1, math.min(n, o.cur - 1) do
        local c = o.cards[k]
        local vx, vy, vw = viewedPos(k)
        local e = smooth(math.min(1, (app.t - (c.vt or 0)) / .35))
        local x = STACK_X + (vx - STACK_X) * e
        local y = STACK_Y + (vy - STACK_Y) * e - math.sin(e * math.pi) * 40
        local w = STACK_W + (vw - STACK_W) * e
        local over = e >= 1 and T.inside(x - w / 2, y - w * .7, w, w * 1.4, app.mx, app.my)
        V.card(c.id, false, x, y, w, {foil=c.foil or nil, full=c.full or nil, rot=(1 - e) * .2,
            glow=over and C.rarities[C.byId[c.id].rarity].color or nil})
        if over then hovered = c end
    end
    if o.stage == "reveal" then
        local c = o.cards[o.cur]
        local msg
        if not c then msg = ""
        elseif not c.flipped then
            msg = isSpecial(o, o.cur) and (c.charging and "..." or "¡Algo especial! Tócala") or "Toca la carta para darle la vuelta"
        else msg = (o.cur < n) and "Toca para pasar a la siguiente" or "Toca para terminar" end
        T.shadowText(msg, 0, 74, "ui", 22, T.paper, T.W, "center")
        T.text((math.min(o.cur, n)) .. " / " .. n, STACK_X - 60, STACK_Y + STACK_W * .7 + 50, "ui", 15, T.muted, 120, "center")
        T.button(app, "reveal_skip", "Saltar", 40, 650, 140, 44, function()
            for _, cc in ipairs(o.cards) do cc.flipped = true; cc.ft = app.t - 1 end
            o.stage = "summary"; o.t0 = app.t
        end, {style="ghost", size=16})
        if hovered then V.keywordHelp(hovered.id, 40, 160, 220) end
    end
end


local function slotPos(o, i)
    local n = #o.cards
    local w = n >= 5 and 182 or 200
    local gap = w + 26
    return CENTER_X + (i - (n + 1) / 2) * gap, 340, w
end

local function startTear(app, o)
    o.stage = "tear"
    o.t0 = app.t
    app:play("pack")
end

function S.wheelmoved(app, dx, dy)
    if not S.open and not S.view and S.tab == "poker" and S.pk then
        S.pk.target = (S.pk.target or 0) - (dy + dx) * 120
        return true
    end
end
function S.mousepressed(app, x, y, b)
    if b == 1 and not S.open and not S.view and S.tab == "poker" and S.pk and (S.pk.max or 0) > 0 then
        return U.hscrollPress(S.pk, x, y, 150, 585)
    end
end
function S.mousereleased(app, x, y, b)
    if b == 1 and S.pk and S.pk.drag then U.hscrollRelease(app, S.pk, x, y) end
end

function S.update(app, dt)
    X.update(S.fx, dt)
    local o = S.open
    if not o then return end
    local t = app.t - o.t0
    if o.stage == "arrive" and t > .7 then o.stage = "charge"; o.t0 = app.t end
    if o.stage == "charge" then
        local holding = love.mouse.isDown(1) or love.keyboard.isDown("space")
        if holding then o.charge = o.charge + dt * .75
        elseif o.charge < .42 then o.charge = math.max(0, o.charge - dt * .35)
        else o.charge = o.charge + dt * .4 end
        if holding and love.math.random() < dt * 30 then X.inward(S.fx, CENTER_X, CENTER_Y, 300, {1,.8,.45}, 2) end
        if math.floor(o.charge * RUNES) > (o.lastRune or 0) then
            o.lastRune = math.floor(o.charge * RUNES)
            app:play("ding", .7 + o.lastRune * .07)
            o.pop = app.t
            X.shake(S.fx, 2 + o.lastRune * .4)
            X.inward(S.fx, CENTER_X, CENTER_Y, 260, {1,.85,.5}, 14)
            app.pulseTime = app.t - .6
        end
        if o.charge >= 1 then o.stage = "ritual"; o.t0 = app.t; app:play("rare", 1.2); app:play("whoosh", .6) end
    elseif o.stage == "ritual" and t > .55 then
        startTear(app, o)
    elseif o.stage == "tear" then
        if not o.ripped then o.ripped = true; app:play("rip") end
        if not o.sparked and t > .42 then
            o.sparked = true
            app:play("chord"); app:play("bighit")
            local col = C.suits[o.pack.suit].color
            X.burst(S.fx, CENTER_X, CENTER_Y - 170, {1,.92,.7}, 70, 420, 1.2, 7)
            X.burst(S.fx, CENTER_X, CENTER_Y - 170, col, 40, 300, 1, 6)
            X.flashScreen(S.fx, {1,.95,.85}, .55)
            X.shake(S.fx, 8)
            app.pulseTime = app.t
        end
        for i, c in ipairs(o.cards) do
            local ts = .5 + (#o.cards - i) * .09
            if not c.launched and t > ts then c.launched = true; app:play("slide", .9 + i * .06) end
            if not c.landed and t > ts + .7 then
                c.landed = true
                app:play("thud", .9 + i * .05)
                local x, y = stackPos(o, i)
                X.burst(S.fx, x, y + 120, {.9,.8,.6}, 10, 140, .5, 4)
                X.shake(S.fx, 3)
            end
        end
        if t > 1.8 then o.stage = "reveal"; o.t0 = app.t; o.cur = 1 end
    end
    if o.stage == "reveal" then
        local c = o.cards[o.cur or 1]
        if c and c.charging and not c.flipped and app.t - c.charging >= 1.4 then
            S.flipCard(app, o, c, STACK_X, STACK_Y)
        end
        if o.endAt and app.t >= o.endAt then o.endAt = nil; o.stage = "summary"; o.t0 = app.t end
    end
    if o.slowUntil and app.t > o.slowUntil then o.slowUntil = nil end
end

local function flipCard(app, o, c, x, y, bulk)
    if c.flipped then return end
    c.flipped = true
    c.ft = app.t
    if c.charging then
        -- ¡boom! tras la carga: explosión, destello y fanfarria
        local rc0 = C.rarities[C.byId[c.id].rarity].color
        app:play("reveal_boom"); app:play("reveal_jingle")
        X.flashScreen(S.fx, rc0, .35)
        X.shake(S.fx, 14)
        -- cada categoría con su propia onda
        local r0 = C.byId[c.id].rarity
        if r0 >= 4 then
            -- Arcano: ondas de sonido que ondulan en sentidos opuestos y un anillo de colores
            addWave(x, y, {1,1,1}, 520, .7, 12)
            addWave(x, y, rc0, 680, 1.3, 9, {wob=1, lobes=8, spin=1})
            addWave(x, y, rc0, 680, 1.3, 9, {wob=1, lobes=8, spin=-1, delay=.12})
            addWave(x, y, nil, 820, 1.7, 6, {rainbow=true, delay=.25})
            addWave(x, y, rc0, 900, 2.0, 3, {dash=true, delay=.4})
        else
            -- Mítica: tres pulsos ondulados, como un latido
            addWave(x, y, {1,1,1}, 460, .6, 10)
            addWave(x, y, rc0, 600, 1.1, 8, {wob=.8, lobes=5})
            addWave(x, y, rc0, 600, 1.1, 6, {wob=.8, lobes=5, delay=.18})
            addWave(x, y, rc0, 700, 1.4, 4, {dash=true, delay=.36})
        end
        if c.foil or c.full then addWave(x, y, nil, 560, 1.4, 6, {rainbow=true, wob=.4, lobes=12, delay=.5}) end
        X.burst(S.fx, x, y, rc0, 70, 420, 1.2, 6)
        o.slowUntil = app.t + .25
    end
    local card = C.byId[c.id]
    local rc = C.rarities[card.rarity].color
    if card.rarity == 1 then
        app:play("flip")
        X.burst(S.fx, x, y, rc, 14, 160, .6, 4)
    elseif card.rarity == 2 then
        app:play("confirm")
        addWave(x, y, rc, 280, .6, 6, {dash=true})
        X.burst(S.fx, x, y, rc, 30, 240, .8, 5)
    elseif card.rarity == 3 then
        app:play("rare")
        addWave(x, y, rc, 340, .8, 8)
        addWave(x, y, {.8,.5,1}, 240, .6, 5)
        X.burst(S.fx, x, y, rc, 60, 340, 1, 6)
        X.shake(S.fx, 6)
    end
    if bulk and card.rarity < bulk then return end
    if card.rarity == 3 then
    end
    if card.rarity == 4 then
        app:play("chord", 1.12)
    end
    if c.new then app:play("ding", 1.5) end
    if card.rarity == 4 then
        app:play("rare")
        app:play("win")
        addWave(x, y, rc, 420, 1.0, 9)
        X.burst(S.fx, x, y, rc, 90, 420, 1.3, 7)
        X.burst(S.fx, x, y, {1,1,1}, 40, 300, 1, 5)
        addWave(x, y, rc, 480, 1.0, 9)
        X.shake(S.fx, 12)
        app.pulseTime = app.t
    end
end

S.flipCard = flipCard
local function drawOpening(app)
    local o = S.open
    local pack = o.pack
    local col = C.suits[pack.suit].color
    T.fill({.02,.01,.03}, .72)
    local t = app.t - o.t0
    -- sobre
    if o.stage == "arrive" or o.stage == "charge" or o.stage == "ritual" or o.stage == "tear" then
        local x, y, sc = CENTER_X, CENTER_Y, .78
        local a = 1
        if o.stage == "arrive" then
            local k = ease(t / .7)
            x = o.fromX + (CENTER_X - o.fromX) * k
            y = o.fromY + (CENTER_Y - o.fromY) * k - math.sin(k * math.pi) * 60
            sc = .62 + (.78 - .62) * k
        end
        local charge = o.stage == "charge" and o.charge or 1
        local intensity = o.stage == "ritual" and 1 or charge
        local shake = intensity * (o.stage == "ritual" and 9 or 4)
        x = x + math.sin(app.t * 47) * shake
        y = y + math.cos(app.t * 39) * shake * .6 + math.sin(app.t * 1.4) * 6
        local rx = -(app.my - y) / 600 * .4
        local ry = (app.mx - x) / 600 * .5 + math.sin(app.t * 30) * intensity * .03
        local torn = o.stage == "tear" and t > .42
        if o.stage == "tear" then
            local fall = smooth((t - 1.1) / .8)
            y = y + fall * 260
            a = 1 - fall
            rx, ry = rx * (1 - fall), ry * (1 - fall)
        end
        -- círculo de runas detrás
        local ra = (o.stage == "arrive" and ease(t / .7) or 1) * (o.stage == "tear" and math.max(0, 1 - t) or 1)
        T.color({1,.8,.4}, .25 * ra)
        g.setLineWidth(2)
        g.circle("line", CENTER_X, CENTER_Y, 250 + math.sin(app.t) * 6, 64)
        g.circle("line", CENTER_X, CENTER_Y, 214, 64)
        for i = 0, 23 do
            local an = i / 24 * math.pi * 2 + app.t * .15
            local lit = i / 24 <= charge
            T.star(CENTER_X + math.cos(an) * 232, CENTER_Y + math.sin(an) * 232, lit and 7 or 4, lit and {1,.85,.45} or {.5,.4,.55}, ra)
        end
        g.setLineWidth(1)
        local pop = o.pop and math.max(0, 1 - (app.t - o.pop) * 6) or 0
        sc = sc * (1 + pop * .06)
        -- rayos detrás del sobre al abrirse
        if o.stage == "tear" and t > .42 then
            local ra = math.max(0, 1 - (t - .42) / 1.4)
            for r = 0, 13 do
                local an = app.t * .5 + r * math.pi / 7
                T.color({1,.85,.5}, .16 * ra)
                g.polygon("fill", x, y - 120, x + math.cos(an) * 900, y - 120 + math.sin(an) * 900,
                    x + math.cos(an + .1) * 900, y - 120 + math.sin(an + .1) * 900)
            end
        end
        drawPack(app, pack, x, y, sc, rx, ry, {seed=o.seed, charge=charge, torn=torn, light=torn and math.max(0, 1 - (t - .42)) + .3 or 0,
            glow=.25 + intensity * .5, glowColor={1,.8,.45}, hot=o.stage == "ritual" and smooth(t / .55) or 0, alpha=a})
        -- chispa recorriendo la tira
        if o.stage == "tear" and t <= .42 then
            local k = t / .42
            local sx = x - PW * sc / 2 + PW * sc * k
            local sy = y - PH * sc / 2 + 50 * sc
            T.glow(sx, sy, 60, {1,.9,.6}, 1)
            T.glow(sx, sy, 20, {1,1,1}, 1)
            X.burst(S.fx, sx, sy, {1,.85,.5}, 2, 140, .4, 3)
        end
        -- tira arrancada volando
        if torn then
            local k = smooth((t - .42) / .75)
            g.push()
            g.translate(x + k * 280, y - PH * sc / 2 + 25 * sc - k * 230 + k * k * 120)
            g.rotate(k * 1.8)
            g.scale(sc)
            local img = packImage(pack)
            if img then
                local m = packMeshes(img, o.seed)
                T.color({1,1,1}, 1 - k)
                g.translate(-PW / 2, -25)
                g.draw(m.top)
            else
                T.rrect(-PW / 2, -25, PW, 50, 6, T.mix(col, {1,1,1}, .25), 1 - k)
                zigzag(-25, 1, {.05,.03,.07}, .5 * (1 - k))
            end
            g.pop()
        end
        if o.stage == "charge" then
            local tip = o.charge < .05 and "Mantén pulsado el sobre para cargarlo" or "Sigue… las runas se encienden"
            T.shadowText(tip, 0, 640, "ui", 22, T.paper, T.W, "center", .7 + .3 * math.sin(app.t * 3))
            T.bar(T.W / 2 - 160, 676, 320, 10, o.charge, 1, {1,.8,.4})
            T.hit(app, CENTER_X - 160, CENTER_Y - 220, 320, 440, function()
                o.charge = math.min(1, o.charge + .12)
            end)
        end
    end
    -- cartas: salen del sobre, forman un mazo delante de ti y las vas pasando una a una
    if o.stage == "tear" or o.stage == "reveal" then
        S.drawStack(app, o, t)
        return
    end
    if o.stage == "summary" then
        local allFlipped = true
        local hovered
        local emerge = 1
        for i, c in ipairs(o.cards) do
            local tx, ty, w = slotPos(o, i)
            -- al terminar, las cartas vuelan desde la derecha (o desde el mazo) y se alinean en el centro
            local k = smooth((app.t - o.t0 - (i - 1) * .07) / .55)
            local sx, sy, sw
            if c.vt then sx, sy, sw = viewedPos(i) else sx, sy, sw = STACK_X, STACK_Y, STACK_W end
            local cx = sx + (tx - sx) * k
            local cy = sy + (ty - sy) * k - math.sin(k * math.pi) * 50
            w = sw + (w - sw) * k
            local card = C.byId[c.id]
            local rc = C.rarities[card.rarity].color
            local flip = 1
            local over = k >= 1 and T.inside(cx - w/2, cy - w * .7, w, w * 1.4, app.mx, app.my)
            V.card(c.id, false, cx, cy - (over and 6 or 0), w * (over and 1.04 or 1),
                {flip=flip, rot=(1 - k) * .15, foil=c.foil or nil, full=c.full or nil, glow=over and rc or nil, glowPulse=.6})
            if k >= 1 then
                if c.new then
                    T.newTag(cx, cy - (over and 6 or 0) - w * (over and 1.04 or 1) * .7 - 22)
                else
                    T.text("Repetida · +" .. c.gold .. " oro", cx - w/2, cy + w * .7 + 12, "ui", 15, T.muted, w, "center")
                end
                T.text(C.rarities[card.rarity].name, cx - w/2, cy + w * .7 + (c.new and 12 or 32), "display", 16, rc, w, "center")
            end
            if over then hovered = c end
        end
        if hovered then V.keywordHelp(hovered.id, 1040, 560, 220) end
        if false then
        elseif o.stage == "summary" then
            local nNew, gold = 0, 0
            for _, c in ipairs(o.cards) do if c.new then nNew = nNew + 1 else gold = gold + c.gold end end
            T.shadowText(pack.name, 0, 76, "display", 34, T.gold, T.W, "center")
            T.text(nNew .. " nuevas" .. (gold > 0 and (" · repetidas convertidas en " .. gold .. " oro") or ""), 0, 120, "ui", 18, T.paper, T.W, "center")
            local can = app.data.oro >= pack.price
            T.button(app, "op_again", "Abrir otro · " .. pack.price, T.W/2 - 390, 630, 250, 54, can and function()
                buyPack(app, pack, CENTER_X, CENTER_Y + 400)
            end or nil, {style="gold", icon="coin", size=18})
            T.button(app, "op_album", "Ver álbum", T.W/2 - 125, 630, 250, 54, function() S.open = nil; app:go("album") end, {size=18, icon="book"})
            T.button(app, "op_back", "Volver", T.W/2 + 140, 630, 250, 54, function() S.open = nil end, {size=18, style="ghost"})
        end
    end
end

function S.draw(app)
    B.draw(app, S.open and "opening" or "bazaar", .3)
    if not S.open then
        U.header(app, "El Bazar", nil)
        local tw = T.font("display", 42):getWidth(require("idioma").tr("El Bazar"))
        local gx = math.max(290, 56 + tw + 26)
        T.icon("coin", gx, 64, 14, T.gold)
        T.text(app.data.oro .. " oro", gx + 22, 48, "display", 24, T.gold)
        if S.tab ~= "poker" then S.tab = "packs" end
        T.button(app, "tab_packs", "Sobres", 520, 40, 140, 48, function() S.tab = "packs" end, {selected=S.tab == "packs", style=S.tab == "packs" and "normal" or "ghost", size=18})
        T.button(app, "tab_poker", "Barajas de póker", 670, 40, 210, 48, function() S.tab = "poker" end, {selected=S.tab == "poker", style=S.tab == "poker" and "normal" or "ghost", size=18})
        if S.tab == "packs" then drawPacks(app) else drawPokerDecks(app) end
    else
        drawOpening(app)
    end
    local ox, oy = X.offset(S.fx)
    g.push(); g.translate(ox, oy); drawWaves(); X.draw(S.fx); g.pop()
    X.drawBanners(S.fx)
end

function S.keypressed(app, key)
    local o = S.open
    if o then
        if (key == "return") and o.stage == "charge" then startTear(app, o) end
        if (key == "space" or key == "return") and o.stage == "reveal" then advanceStack(app, o) end
        if key == "escape" and o.stage == "summary" then S.open = nil end
        return true
    end
end

return S
