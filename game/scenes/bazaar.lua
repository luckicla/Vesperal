-- Bazar: sobres de cartas (3D, apertura ritual) y barajas (caja 2.5D con abanico).
local T = require("ui.theme")
local V = require("ui.cardview")
local B = require("ui.backdrop")
local U = require("ui.common")
local X = require("ui.fx")
local Au = require("ui.aura")
local Pf = require("ui.packfx")
local FStyles = require("data.foilstyles")
local FF = require("ui.foilfx")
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

-- Vesperal Online: con sesión, las barajas se compran en el servidor (buy_item) y fn() aplica
-- el efecto local al confirmarse. Sin sesión (o sin la capa online) se compra en local como siempre.
local function buyItem(app, kind, d, fn)
    local ok, On = pcall(require, "online.sync")
    if ok and On.buyItem and On.buyItem(app, kind, d, fn) then return end
    fn()
end
local function smooth(t) t = math.max(0, math.min(1, t)); return t * t * (3 - 2 * t) end

-- Vesperal Online: modo online del Bazar (S.online, solo si se entra desde la tienda online con {online = true}).
-- Cambia únicamente de dónde sale el precio del sobre (el de hoy, con la oferta del día) y quién abre el sobre (el
-- servidor, open_pack_online). Sin S.online todo funciona exactamente igual que siempre.
local function onlineShop()
    if not S.online then return nil end
    local ok, Sh = pcall(require, "online.shop")
    return ok and Sh or nil
end
-- Con sesión (aunque el Bazar no se abra desde la tienda online) el servidor cobra el precio de hoy, con las ofertas: ese es el que se enseña.
local function sessionShop()
    local okA, Auth = pcall(require, "online.auth")
    if not (okA and Auth.loggedIn()) then return nil end
    local ok, Sh = pcall(require, "online.shop")
    return ok and Sh or nil
end
local function packPrice(pack)
    local Sh = onlineShop() or sessionShop()
    if Sh and Sh.hasPack(pack) then return Sh.packPrice(pack) end
    return pack.price
end
-- Precio de una baraja ("deck" | "poker_deck") hoy; sin datos del servidor, el de siempre.
local function deckPrice(kind, d)
    local Sh = sessionShop()
    local p = Sh and not d.mod and Sh.priceToday(kind .. ":" .. tostring(d.id))
    return p or d.price
end

function S.enter(app, args)
    S.online = args and args.online == true or false
    S.back = S.online and args.back or nil
    -- modo depuración con sesión: el oro se rellena en el servidor (solo cuentas de desarrollo; sin sesión no hace nada)
    if app.online then pcall(function() require("online.debug_gold").refill(app, "shop") end) end
    if S.online then
        local Sh = onlineShop()
        if Sh then Sh.load(false) end
    else
        local Sh = sessionShop()
        if Sh then pcall(Sh.load, false) end
    end
    S.tab = (args and args.tab) or S.tab or "packs"
    S.fx = X.new(app)
    S.open = nil
    S.tilt = {}
    if not app.data.seenBazaar then
        app.data.seenBazaar = true
        Gd.tip(app, "bazar", "Sobres con cartas nuevas: gira el sobre y rasga el borde para abrirlo.", {side="right"})
    end
end

-- ¿Esta carta puede salir en este sobre? (los sobres de mods filtran por su lista «cards»)
local function packOk(pack, c)
    if pack.mod then return pack.cardSet and pack.cardSet[c.id] == true end
    -- onlySuit: sobres de una sola Casa (el de las sombras solo trae cartas de Eclipse)
    return pack.set == c.set and (not pack.onlySuit or c.suit == pack.onlySuit)
end

-- Contenido del sobre ---------------------------------------------------------
-- Foils (pack.foil = probabilidad POR SOBRE de traer foil; 3 % normales, 30 % arcanos y prismático): si trae, un 15 % de que sean
-- dos y nunca más de dos. El sobre de foils (pack.allFoil) trae todo foil.
-- BlackCard (Jester...): sorteo aparte, solo en sobres de rareza Rara o mejor, ~1 de cada 400 cartas, y foil 1 de cada 20 de esas.
-- Las black nunca salen en el sorteo normal. (El servidor online hace lo mismo por su cuenta.)
local FOIL_DOUBLE = .15
local BLACK_ODDS, BLACK_FOIL = 1 / 400, 1 / 20
-- ¿Sobre de rareza Rara o mejor? (sin comunes posibles, o con una Rara asegurada)
local function packRareOrBetter(pack)
    return (pack.guarantee or 0) >= 2 or (pack.odds ~= nil and (pack.odds[1] or 0) == 0)
end
local function rollPack(app, pack, preset)
    if preset then return preset end   -- Vesperal Online: cartas que ya tiró el servidor
    local cards, seen, picks = {}, {}, {}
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
        if i == pack.count and love.math.random() < .2 then rar = math.min(4, rar + 1) end
        if i == pack.count and pack.guarantee then
            local best = 0
            for _, c in ipairs(cards) do best = math.max(best, C.byId[c.id].rarity) end
            for _, pk in ipairs(picks) do best = math.max(best, C.byId[pk.id].rarity) end
            if best < pack.guarantee then rar = math.max(rar, pack.guarantee) end
        end
        local unowned, all = {}, {}
        for _, c in ipairs(C.list) do
            local typeOk = (not pack.types or pack.types[c.type]) and packOk(pack, c)
            if c.rarity == rar and not seen[c.id] and typeOk and not c.black then
                all[#all+1] = c.id
                if (app.data.collection[c.id] or 0) == 0 then unowned[#unowned+1] = c.id end
            end
        end
        local pool = (#unowned > 0 and love.math.random() < .7) and unowned or all
        if #pool == 0 then
            for _, c in ipairs(C.list) do if not seen[c.id] and not c.black and (not pack.types or pack.types[c.type]) and packOk(pack, c) then pool[#pool+1] = c.id end end
        end
        if #pool == 0 then
            -- sobre de mod con menos cartas distintas que «count»: se permiten repetidas
            for _, c in ipairs(C.list) do if not c.black and (not pack.types or pack.types[c.type]) and packOk(pack, c) then pool[#pool+1] = c.id end end
        end
        if #pool == 0 then break end
        -- el sobre prismático busca a propósito cartas con versión especial
        if pack.special and love.math.random() < pack.special then
            local sp = {}
            for _, c in ipairs(C.list) do
                if (C.isFeaturedFoil[c.id] or C.isFull[c.id]) and not c.black and not seen[c.id] and packOk(pack, c) then sp[#sp+1] = c.id end
            end
            if #sp > 0 then pool = sp end
        end
        local id = pool[love.math.random(#pool)]
        local black = false
        -- sorteo aparte de las BlackCard (1 de cada 400 cartas, solo sobres Rara o mejor)
        if packRareOrBetter(pack) and love.math.random() < BLACK_ODDS then
            local bp = {}
            for _, c in ipairs(C.list) do
                -- una BlackCard que ya tienes no te vuelve a tocar
                local have = app.data.collection and (app.data.collection[c.id] or 0) > 0
                if c.black and not seen[c.id] and not have and (not pack.types or pack.types[c.type]) and packOk(pack, c) then bp[#bp+1] = c.id end
            end
            if #bp > 0 then id = bp[love.math.random(#bp)]; black = true end
        end
        seen[id] = true
        picks[#picks+1] = {id=id, black=black}
    end
    -- foils: por sobre (no por carta). Las BlackCard tienen su propio sorteo de foil.
    local foilAt = {}
    if pack.allFoil then
        for k = 1, #picks do foilAt[k] = true end
    else
        local elig = {}
        for k, pk in ipairs(picks) do if not pk.black and C.isFoil[pk.id] then elig[#elig+1] = k end end
        if #elig > 0 and love.math.random() < (pack.foil or .03) then
            local n = math.min(#elig, love.math.random() < FOIL_DOUBLE and 2 or 1)
            for _ = 1, n do
                local r = love.math.random(#elig)
                foilAt[elig[r]] = true
                table.remove(elig, r)
            end
        end
        for k, pk in ipairs(picks) do
            if pk.black and love.math.random() < BLACK_FOIL then foilAt[k] = true end
        end
    end
    for k, pk in ipairs(picks) do
        local id = pk.id
        local foil = foilAt[k] == true
        local full = C.isFull[id] and love.math.random() < (pack.full or .04)
        app.data.foils = app.data.foils or {}
        app.data.fullarts = app.data.fullarts or {}
        local have = app.data.collection[id] or 0
        local isNew = have == 0
        -- copias normales que ya tenías (las que no son foil ni full art)
        local plainHave = math.max(0, have - (app.data.foils[id] or 0) - (app.data.fullarts[id] or 0))
        -- cada copia foil tiene su estilo, sorteado aquí (data/foilstyles.lua: cuanto más bonito, más raro)
        local style, styleNew = nil, false
        if foil then
            style = FStyles.roll()
            styleNew = true
            local list = type(app.data.foilStyles) == "table" and app.data.foilStyles[id] or {}
            for _, st in ipairs(list) do if st == style then styleNew = false; break end end
        end
        -- también es nueva una versión que no tenías: un estilo de foil nuevo, el primer full art o la versión normal de una
        -- carta que solo tenías en foil o full art (antes contaban como repetidas y se convertían en oro)
        local newVariant = (foil and (not app.data.foils[id] or styleNew)) or (full and not app.data.fullarts[id])
            or (not isNew and not foil and not full and plainHave == 0)
        if foil then app.data.foils[id] = (app.data.foils[id] or 0) + 1; style = FStyles.add(app.data, id, style) end
        if full then app.data.fullarts[id] = (app.data.fullarts[id] or 0) + 1 end
        local gold = (isNew or newVariant) and 0 or K.dupGold[C.byId[id].rarity]
        app.data.collection[id] = (app.data.collection[id] or 0) + 1
        app.data.oro = app.data.oro + gold
        cards[#cards+1] = {id=id, new=isNew or newVariant, gold=gold, flipped=false, foil=foil, full=full, foilStyle=style}
    end
    -- de menos a más especial: la última carta es siempre la mejor (a igual rareza, foil y full art al final; el foil más raro, lo último)
    local function weight(c)
        local cd = C.byId[c.id]
        return cd.rarity * 10 + (c.full and 2 or 0) + (c.foil and 1 + FStyles.rankOf(c.foilStyle) * .1 or 0)
    end
    table.sort(cards, function(a, b) return weight(a) < weight(b) end)
    return cards
end

-- Sobres con imagen propia (art/sobres/<id>.png, <id>_dorso.png, <id>_tira.png) ----------
local function lcg(seed)
    local st = seed % 2147483647
    if st <= 0 then st = st + 2147483646 end
    return function() st = (st * 16807) % 2147483647; return st / 2147483647 end
end
-- Los sobres de mods los sirve mods.packImage(pack, "front"|"back") si el módulo existe.
local modsMod
local function getMods()
    if modsMod == nil then
        local ok, M = pcall(require, "mods")
        modsMod = (ok and type(M) == "table") and M or false
    end
    return modsMod
end
local packImgCache = {}
-- Ruta del arte de un sobre (sufijo "", "_dorso" o "_tira"). Si el sobre trae artFallback y su PNG aún
-- no existe, usa el de ese otro sobre (p. ej. el de foils usa el prismático hasta tener el suyo).
local function packArt(pack, suffix)
    local path = "art/sobres/" .. tostring(pack.id) .. suffix .. ".png"
    if pack.artFallback and not love.filesystem.getInfo(path) then
        return "art/sobres/" .. pack.artFallback .. suffix .. ".png"
    end
    return path
end
local function packImage(pack, side)
    side = side or "front"
    local key = tostring(pack.id) .. ":" .. side
    local hit = packImgCache[key]
    if hit then return hit.img, hit.path end
    local M = getMods()
    if M and type(M.packImage) == "function" then
        local ok, img, path = pcall(M.packImage, pack, side)
        if ok and img then
            packImgCache[key] = {img=img, path=(type(path) == "string") and path or nil}
            return img, packImgCache[key].path
        end
    end
    local path = packArt(pack, side == "back" and "_dorso" or "")
    local img = T.image(path)
    if img then return img, path end
end
-- Zona opaca del PNG del sobre (los dibujos suelen traer margen transparente).
local packUV = {}
local function boundsOf(path)
    if not path then return nil end
    if packUV[path] ~= nil then return packUV[path] or nil end
    local ok, data = pcall(love.image.newImageData, path)
    if not ok or not data then packUV[path] = false; return nil end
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
    if x1 <= x0 then packUV[path] = false; return nil end
    packUV[path] = {x0 / w, y0 / h, math.min(1, (x1 + 4) / w), math.min(1, (y1 + 4) / h)}
    return packUV[path]
end
local function packBounds(pack)
    local img, path = packImage(pack)
    return img and boundsOf(path) or nil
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
        if not opts.meshed then
            -- el PNG del sobre (1024x1536, 2:3) entero y sin deformar dentro de PW x PH (antes se estiraba a 320x460)
            T.drawContain(img, 0, 0, PW, PH, 1)
        end
        -- el texto ya viene impreso en la imagen del sobre
        packOverlay(app, pack, opts, 0)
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
    T.text("VESPERIAL", 18, 386, "display", 16, T.gold, 284, "center")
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
    if img then  -- la caja toma la forma real del sobre (sin márgenes vacíos si se conocen) y nunca se estira
        local iw, ih = img:getDimensions()
        local ar = uv and ((uv[3] - uv[1]) * iw) / ((uv[4] - uv[2]) * ih) or iw / ih
        bw = PH * ar
    end
    D.box(0, 0, bw, bh, meshed and 5 or PD, rx, ry, function(fw, fh)
        opts.inset = img and (PW - fw) / 2 or 0
        if img then g.translate((fw - PW) / 2, 0) end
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
    local price = packPrice(pack)
    if app.data.oro < price then app:notify("No tienes oro suficiente."); app:play("error"); return end
    if not confirmed then
        app:confirmBuy(pack.name, price .. " oro", function() buyPack(app, pack, fromX, fromY, true) end)
        return
    end
    -- Vesperal Online (modo online del Bazar): el servidor cobra, tira las cartas y las guarda; aquí solo se anima
    local Sh = onlineShop()
    if Sh and Sh.hasPack(pack) then
        if Sh.busy() then return end
        Sh.openPack(app, pack, function(cards, err)
            if not cards then
                if err and err.code ~= "empty" then app:notify((Sh.errorText(err)), T.red) end
                app:play("error")
                return
            end
            require("save").bump(app.data, "packs")
            S.beginOpen(app, pack, fromX, fromY, cards)
            app:play("whoosh")
            app:play("buy")
        end)
        return
    end
    -- Vesperal Online: con sesión, el servidor tira el sobre (buy_pack) y devuelve las cartas
    local okOn, On = pcall(require, "online.sync")
    if okOn and On.buyPack and On.buyPack(app, pack, function(cards)
        require("save").bump(app.data, "packs")   -- estadísticas offline: se quedan en local
        S.beginOpen(app, pack, fromX, fromY, cards)
        app:play("whoosh")
        app:save()
        app:play("buy")
    end) then return end
    app.data.oro = app.data.oro - pack.price
    require("save").bump(app.data, "packs")   -- estadísticas: sobres abiertos
    S.beginOpen(app, pack, fromX, fromY)
    app:play("whoosh")
    app:save()
    app:play("buy")
end

local function drawPacks(app)
    local np = #K.packs
    local gap = math.min(390, 1180 / np)
    -- con muchos sobres (por ejemplo de mods) no se encogen: carrusel lateral como el de las barajas de póker
    local scroll = np > 4
    local off, left, right = 0, 40, T.W - 40
    if scroll then
        gap = 290
        S.pp = S.pp or {x=0, target=0}
        U.hscrollMove(app, S.pp)
        off = U.hscroll(app, S.pp, np * gap, right - left)
        g.setScissor()
    else
        S.pp = nil
    end
    for i, pack in ipairs(K.packs) do
        local x, y = T.W / 2 + (i - (np + 1) / 2) * gap, 340
        if scroll then
            x = left + gap / 2 + (i - 1) * gap - off
            if x < left - gap or x > right + gap then goto continue end
        end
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
        local price = packPrice(pack)
        local can = app.data.oro >= price
        local bw = math.min(250, gap - 20)
        -- oferta del día (solo en el modo online): etiqueta sobre el sobre y precio de antes tachado
        local Shp = onlineShop()
        local pct = Shp and Shp.percentToday("pack:" .. pack.id) or 0
        if pct > 0 then
            local lbl = "-" .. pct .. "%"
            local lw = 54
            T.rrect(x - lw / 2, 186, lw, 22, 6, {.78,.18,.22}, 1)
            T.rrect(x - lw / 2 + .5, 186.5, lw - 1, 21, 6, {1,.62,.50}, .45, "line")
            T.text(lbl, x - lw / 2, 188, "bold", 14, {1,.96,.9}, lw, "center")
        end
        T.button(app, "buy_" .. pack.id, (np > 3 and "" or "Abrir · ") .. price .. " oro", x - bw / 2, 560, bw, 54, function()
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
        ::continue::
    end
    if scroll then
        U.hscrollBar(app, S.pp, 340, 678, 600)
        T.text("Desliza o usa la rueda para ver más sobres", 0, 94, "ui", 14, T.muted, T.W, "center")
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
    T.spaced(#d.cards .. " cartas · Vesperial", 10 * s, h - 15 * s, "serifR", 5.5 * s, T.faint, w - 20 * s, "center", .25)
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
-- dn (opcional): baile en reposo {dy, yaw, pitch, rz}: la caja flota y se ladea en 3D falso (sombra fija en el suelo)
local function flatBox(x, y, w, h, rot, flip, front, back, alpha, dn)
    local c = math.cos((flip or 0) * math.pi)
    local sx = math.max(.02, math.abs(c))
    local dy = dn and dn.dy or 0
    if dn then sx = sx * math.cos(dn.yaw); rot = (rot or 0) + dn.rz end
    T.color({0,0,0}, (.4 + dy * .006) * (alpha or 1)); g.ellipse("fill", x, y + h * .53, w * .55 * sx + 10 + dy * .6, 12, 32)
    local oa, ol = T.gAlpha, T.localScale
    T.gAlpha = oa * (alpha or 1)
    g.push(); g.translate(x, y + dy); g.rotate(rot or 0); g.scale(sx, 1)
    if dn then g.shear(dn.pitch * .1, dn.yaw * .16) end
    g.translate(-w / 2, -h / 2)
    T.rrect(4, 6, w, h, 8, {0,0,0}, .35)
    if c >= 0 then front(w, h) else back(w, h) end
    g.pop()
    T.gAlpha, T.localScale = oa, ol
end

-- Baile de las cajas de barajas en reposo: flotan suave, se balancean en 3D falso y de vez en cuando pasa
-- un brillo por la tapa. Cada caja tiene su desfase; con el ratón encima se calma sin saltos; sin «movimiento» no baila.
local function boxDance(app, id, hover)
    if not app.data.options.motion then return nil end
    local hs = 0
    for i = 1, #id do hs = (hs * 31 + id:byte(i)) % 997 end
    local ph, t, k = hs * .37, app.t, 1 - math.max(0, math.min(1, hover or 0))
    local cyc = (t + ph) % (6 + hs % 4)
    return {dy=-math.sin(t * 1.35 + ph) * 5 * k, yaw=math.sin(t * .8 + ph * 1.3) * .24 * k,
        pitch=math.sin(t * .6 + ph * .7) * .6 * k, rz=math.sin(t * .95 + ph) * .025 * k,
        glint=cyc < .9 and cyc / .9 or nil}
end
local function boxGlint(x, y, w, h, dn)
    if dn and dn.glint then
        Pf.sheen(x, y + dn.dy, w * math.cos(dn.yaw), h, dn.rz, dn.glint, {color={1, .93, .75}, power=.5, rad=8, wdt=.13})
    end
end

local function drawDeck(app, d, x, y, w, h)
    local t, over = tiltFor("deck_" .. d.id, x, y, w + 40, h + 80, app)
    local col = C.suits[d.suit].color
    local owned = app.data.decks[d.id]
    -- abanico de tres cartas con paralaje
    local sample = {d.cards[#d.cards], d.cards[#d.cards - 2], d.cards[#d.cards - 1]}
    local fan = {{a=-.28, z=0}, {a=.28, z=10}, {a=0, z=22}}
    local lift = t.hover * 24
    local dn = boxDance(app, "deck_" .. d.id, t.hover)
    local bob = dn and dn.dy * 1.25 or 0
    for i, f in ipairs(fan) do
        local px = x + math.sin(f.a) * 48 + t.ry * f.z * 1.6
        local py = y - h * .42 - lift - math.cos(f.a) * 14 - t.rx * f.z + bob
        V.card(sample[i], false, px, py, 108, {rot=f.a + t.ry * .1, dim=not owned})
    end
    flatBox(x, y - t.hover * 10, w, h, t.ry * .06, 0, function(fw, fh) deckFront(app, d, fw, fh) end,
        function(fw, fh) deckBack(app, d, fw, fh) end, owned and 1 or .9, dn)
    boxGlint(x, y - t.hover * 10, w, h, dn)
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
    T.spaced("Vesperial · Naipes de medianoche", 20 * s, h - 17 * s, "serifR", 5 * s, T.faint, w - 40 * s, "center", .25)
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
                -- Vesperal Online no tiene expediciones: ahí solo se avisa de que ya es tuya
                if app.mode == "online" then T.button(app, "dv_buy", "Ya es tuya", px, 640, 280, 52, nil, {size=19})
                else T.button(app, "dv_buy", "Ya es tuya · Jugar", px, 640, 280, 52, function() app.modal = nil; app:go("newrun") end, {size=19}) end
            else
                local can = app.data.oro >= deckPrice(poker and "poker_deck" or "deck", d)
                T.button(app, "dv_buy", "Comprar · " .. deckPrice(poker and "poker_deck" or "deck", d) .. " oro", px, 640, 280, 52, can and function() app:confirmBuy(d.name, deckPrice(poker and "poker_deck" or "deck", d) .. " oro", function() buyItem(app, poker and "poker_deck" or "deck", d, function()
                    app.data.oro = app.data.oro - deckPrice(poker and "poker_deck" or "deck", d)
                    if poker then app.data.pokerDecks[d.id] = true else app.data.decks[d.id] = true end
                    app:save(); app:play("rare"); app:play("chord")
                    app.pulseTime = app.t
                    app:notify("Nueva baraja: " .. d.name, T.gold)
                end) end) end or nil, {style="gold", icon="coin", size=19})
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
    local dn = boxDance(app, "pk_" .. d.id, t.hover)
    local bob = dn and dn.dy * 1.25 or 0
    for i, f in ipairs(fan) do
        local px = x + math.sin(f.a) * 46 + t.ry * f.z * 1.6
        local py = y - h * .44 - lift - math.cos(f.a) * 12 - t.rx * f.z + bob
        V.poker(sample[i], px, py, 74, {rot=f.a + t.ry * .1, dim=not owned})
    end
    flatBox(x, y - t.hover * 10, w, h, t.ry * .06, 0, function(fw, fh) pokerFront(app, d, fw, fh) end,
        function(fw, fh) pokerBack(app, d, fw, fh) end, owned and 1 or .9, dn)
    boxGlint(x, y - t.hover * 10, w, h, dn)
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
            local can = app.data.oro >= deckPrice("poker_deck", d)
            local bw = math.min(170, half * 2 - 6)
            T.button(app, "pkb_" .. d.id, deckPrice("poker_deck", d) .. " oro", x - bw / 2, 592, bw, 46, can and function() app:confirmBuy(d.name, deckPrice("poker_deck", d) .. " oro", function() buyItem(app, "poker_deck", d, function()
                app.data.oro = app.data.oro - deckPrice("poker_deck", d)
                app.data.pokerDecks[d.id] = true
                app:save(); app:play("rare"); app:play("chord")
                X.burst(S.fx, x, 300, d.color, 60, 320, 1.1, 7)
                app.pulseTime = app.t
                app:notify("Nueva baraja de póker: " .. d.name, T.gold)
            end) end) end or nil, {style="gold", icon="coin", size=17})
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
            if app.mode == "online" then T.button(app, "dk_" .. d.id, "Ya es tuya", x - 125, 656, 250, 46, nil, {size=17})
            else T.button(app, "dk_" .. d.id, "Ya es tuya · Jugar", x - 125, 656, 250, 46, function() app:go("newrun") end, {size=17}) end
        else
            local can = app.data.oro >= deckPrice("deck", d)
            T.button(app, "dk_" .. d.id, "Comprar · " .. deckPrice("deck", d) .. " oro", x - 125, 656, 250, 46, can and function() app:confirmBuy(d.name, deckPrice("deck", d) .. " oro", function() buyItem(app, "deck", d, function()
                app.data.oro = app.data.oro - deckPrice("deck", d)
                app.data.decks[d.id] = true
                app:save()
                app:play("rare")
                X.burst(S.fx, x, 300, col, 60, 320, 1.1, 7)
                X.ring(S.fx, x, 300, 160, col, .7)
                app.pulseTime = app.t
                app:notify("Nueva baraja: " .. d.name, T.gold)
            end) end) end or nil, {style="gold", icon="coin", size=17})
        end
    end
end

-- Apertura ---------------------------------------------------------------------
-- El sobre aparece grande: se arrastra, se inclina, se voltea (cara/dorso), se rota y se rasga por
-- donde quieras. Al abrirse salen las cartas: bocabajo si el sobre estaba de cara y bocarriba si
-- estaba volteado. La última carta (la más especial) siempre se ve la última.
local atan2 = math.atan2 or math.atan
local function clamp(v, a, b) if v < a then return a elseif v > b then return b end return v end
local function hypot(x, y) return math.sqrt(x * x + y * y) end
local function lerp(a, b, k) return a + (b - a) * k end
local function wrapPi(a) return (a + math.pi) % (2 * math.pi) - math.pi end

local HOME_X, HOME_Y = 640, 330     -- dónde descansa el sobre
local PACK_SC = 1.08                -- escala del sobre grande (unidades locales -> pantalla)
local CARD_W1 = 190                 -- ancho de las cartas mientras salen del sobre
local STACK_X, STACK_Y, STACK_W = 600, 372, 236
local T_OUT0, T_OUT1, T_FLY0, T_FLY1 = .2, .85, .9, 1.6   -- tiempos de la apertura (s)

local function stackPos(o, i)
    -- apiladas una encima de otra: solo 1-2 px de desfase para que se note el grosor
    local depth = math.min(math.max(0, i - (o.cur or 1)), 8)
    return STACK_X + depth, STACK_Y - depth * 1.5
end
local function viewedPos(k)
    return 1006 + ((k - 1) % 2) * 124, 170 + math.floor((k - 1) / 2) * 168, 100
end

-- Nivel de «especial» de una carta: 1 común, 2 rara, 3 mítica (o foil/full art), 4 arcano.
local function level(c)
    local l = C.byId[c.id].rarity
    if (c.foil or c.full) and l < 3 then l = 3 end
    return clamp(l, 1, 4)
end
local FLIP_DUR = {.16, .7, 1.2, 1.5}       -- las normales giran al instante; cuanto más especial, más despacio
local function flipDur(o, i)
    local lvl = level(o.cards[i])
    local d = FLIP_DUR[lvl]
    if i == #o.cards and lvl >= 2 then d = math.max(d, .95) end
    return d
end

-- Aureola (shader) de una carta especial: power según el nivel; burst = progreso de la explosión
local AURA_POWER = {0, .75, 1, 1.3}
-- Se pinta desde V.card (opción under) con las 4 esquinas reales de la carta en ESTE fotograma: así el hueco del aura tiene
-- siempre la forma de la carta (girada, volteándose, flotando o inclinada en 3D) y no se queda atrás al moverse.
-- Devuelve la función para o.under (o nil si la carta no lleva aureola).
local function cardAura(app, c, w, power, burst)
    local lvl = level(c)
    if lvl < 2 then return nil end
    local rc = C.rarities[C.byId[c.id].rarity].color
    local sp = c.foil or c.full
    return function(q)
        Au.drawQuad(q, rc, {power=power, t=app.t, still=not app.data.options.motion,
            foil=sp and 1 or (lvl >= 4 and .55 or nil), burst=burst, reach=w * (lvl >= 4 and 1.25 or .95),
            punch=lvl >= 4 and 1.7 or (sp and 1.4 or 1)})
    end
end

-- Luz de la apertura (shaders de ui/packfx.lua) ------------------------------------------
-- Todo se apoya en el nivel de la carta (1..4) y respeta las opciones de movimiento y partículas.
local RAY_POWER = {0, .42, .6, .85}        -- rayos tras la carta a la vista
local RAY_FAN = {0, .26, .36, .46}         -- rayos suaves tras las especiales del abanico
local ZOOM_AMP = {0, .016, .03, .05}       -- zoom de cámara al revelar (escala extra)
local FLASH_AMP = {0, .5, .75, 1}          -- destello de color en pantalla (aditivo, muy breve)
local BEAM_UP = {110, 170, 230, 300}       -- alcance de los haces del corte
local BEAM_POW = {.75, .95, 1.15, 1.4}
local WARM = {1, .86, .55}

-- Lo mejor que trae el sobre: nivel, color de su rareza y cuánto irisa (sin decir qué carta es).
local function packBest(o)
    if o.bestLvl then return o.bestLvl, o.bestCol, o.bestIrid end
    local lvl, col, ir, score = 1, WARM, 0, -1
    for _, c in ipairs(o.cards) do
        local l = level(c)
        local sc = l * 10 + C.byId[c.id].rarity + ((c.foil or c.full) and .5 or 0)
        if sc > score then
            score, lvl = sc, l
            col = l >= 2 and C.rarities[C.byId[c.id].rarity].color or WARM
            ir = (c.foil or c.full) and 1 or (l >= 4 and .5 or 0)
        end
    end
    o.bestLvl, o.bestCol, o.bestIrid = lvl, col, ir
    return lvl, col, ir
end

-- Sacudida de píxeles enteros (para que vibre sin desenfocar)
local function jolt(app, amp, seed)
    if amp <= .05 or not app.data.options.motion then return 0, 0 end
    local ph = math.floor(app.t * 40)
    return math.floor(math.sin(ph * 12.9898 + seed) * amp + .5), math.floor(math.sin(ph * 78.233 + seed * 1.7) * amp + .5)
end

-- Zoom de cámara breve al quedar a la vista una carta especial: sube rápido y se asienta.
local function zoomOf(app, o)
    if not o or not app.data.options.motion then return 0 end
    local d = app.t - (o.zoomT0 or -9)
    if d < 0 or d > .6 then return 0 end
    local a = o.zoomAmp or 0
    if d < .07 then return a * d / .07 end
    return a * math.exp(-(d - .07) * 8)
end

local function backOut(x, s)
    x = clamp(x, 0, 1) - 1
    return 1 + (s + 1) * x * x * x + s * x * x
end

-- Caras del sobre ---------------------------------------------------------------
-- frente: mods.packImage / art/sobres/<id>.png; dorso: _dorso.png o, si no existe, el frente
-- oscurecido y espejado con un sello; tira: _tira.png (opcional) para el trozo arrancado.
local faceCache = {}
local function solidImage(r, gc, b)
    local id = love.image.newImageData(4, 4)
    id:mapPixel(function() return r, gc, b, 1 end)
    return g.newImage(id)
end
local function newFaceCanvas(w, h)
    local ok, cv = pcall(g.newCanvas, w, h)
    if ok and cv then cv:setFilter("linear", "linear"); return cv end
end
-- Pinta en un lienzo sin alterar el estado gráfico de quien llama.
local function withCanvas(cv, fn)
    local prev = g.getCanvas()
    local sx, sy, sw, sh = g.getScissor()
    local cr, cg, cb, ca = g.getColor()
    local mode, amode = g.getBlendMode()
    local oa, ol = T.gAlpha, T.localScale
    g.push()
    g.origin()
    g.setCanvas(cv)
    g.setScissor()
    g.clear(0, 0, 0, 0)
    T.gAlpha, T.localScale = 1, 1
    local ok = pcall(fn)
    g.setCanvas(prev)
    g.pop()
    T.gAlpha, T.localScale = oa, ol
    if sx then g.setScissor(sx, sy, sw, sh) else g.setScissor() end
    g.setColor(cr, cg, cb, ca)
    g.setBlendMode(mode, amode)
    return ok
end
local function fallbackFront(app, pack)
    local cv = newFaceCanvas(PW * 2, PH * 2)
    if not cv then return nil end
    withCanvas(cv, function()
        g.scale(2)
        T.localScale = 2
        packFront(app, pack, {})
    end)
    return cv
end
local function fallbackBack(pack, front)
    local img, uv = front.img, front.uv or {0, 0, 1, 1}
    local iw, ih = img:getDimensions()
    local cw = math.max(8, math.floor((uv[3] - uv[1]) * iw + .5))
    local ch = math.max(8, math.floor((uv[4] - uv[2]) * ih + .5))
    local cv = newFaceCanvas(cw, ch)
    if not cv then return nil end
    local col = C.suits[pack.suit].color
    withCanvas(cv, function()
        local quad = g.newQuad(uv[1] * iw, uv[2] * ih, cw, ch, iw, ih)
        g.setBlendMode("replace")
        g.setColor(.4, .36, .46, 1)
        g.draw(img, quad, cw, 0, 0, -1, 1)        -- espejado y oscurecido
        g.setBlendMode("alpha")
        -- sello de cera con el palo del sobre
        local r = cw * .14
        g.setColor(0, 0, 0, .4); g.circle("fill", cw / 2 + r * .1, ch / 2 + r * .14, r * 1.05, 40)
        g.setColor(col[1] * .75, col[2] * .75, col[3] * .75, 1); g.circle("fill", cw / 2, ch / 2, r, 40)
        g.setColor(T.gold[1], T.gold[2], T.gold[3], .9); g.setLineWidth(math.max(2, r * .09)); g.circle("line", cw / 2, ch / 2, r * .86, 40)
        g.setLineWidth(1)
        T.suitIcon(pack.suit, cw / 2, ch / 2, r * .55, T.gold)
    end)
    return cv
end
local function getFaces(app, pack)
    local f = faceCache[pack.id]
    if f then return f end
    f = {}
    local img, path = packImage(pack, "front")
    local uv
    if img then uv = boundsOf(path) else img = fallbackFront(app, pack) or solidImage(.2, .15, .25) end
    f.front = {img=img, uv=uv}
    local bimg, bpath = packImage(pack, "back")
    if bimg then
        f.back = {img=bimg, uv=boundsOf(bpath) or uv}
    else
        local mirrored = fallbackBack(pack, f.front)
        f.back = mirrored and {img=mirrored} or {img=img, uv=uv}
    end
    local strip = T.image(packArt(pack, "_tira"))
    f.strip = strip or nil
    local u = uv or {0, 0, 1, 1}
    local iw, ih = img:getDimensions()
    f.ar = clamp(((u[3] - u[1]) * iw) / ((u[4] - u[2]) * ih), .45, 1.1)
    faceCache[pack.id] = f
    return f
end

-- Hoja del sobre en 3D (malla con perspectiva, abombada y con luz) -------------------
-- p = {x, y, rz, rx, yaw, ox, oy, sc, W, H, hd, bulge, alpha, front, back, slot, quads, dimBack}
-- (ox, oy) es el pivote en coordenadas locales; quads recorta la hoja (trozos del rasgón).
local GX, GY = 8, 12
local meshPool = setmetatable({}, {__mode = "k"})
local function getMesh(img, slot)
    local pool = meshPool[img]
    if not pool then pool = {}; meshPool[img] = pool end
    local m = pool[slot]
    if not m then
        local verts, map = {}, {}
        for j = 0, GY do for i = 0, GX do verts[#verts+1] = {0, 0, i / GX, j / GY, 1, 1, 1, 1} end end
        for j = 0, GY - 1 do
            for i = 0, GX - 1 do
                local a = j * (GX + 1) + i + 1
                local b, c, d = a + 1, a + GX + 1, a + GX + 2
                for _, v in ipairs({a, b, c, b, d, c}) do map[#map+1] = v end
            end
        end
        m = g.newMesh(verts, "triangles", "stream")
        m:setVertexMap(map)
        m:setTexture(img)
        pool[slot] = m
    end
    return m
end
local function bulgeAt(p, lx, ly)
    if p.bulge <= .01 then return 0 end
    local u, v = lx / p.W, ly / p.H
    if u <= 0 or u >= 1 or v <= 0 or v >= 1 then return 0 end
    local fv = clamp((math.min(v, 1 - v) - .04) / .12, 0, 1)   -- los extremos dentados quedan planos
    return p.bulge * (math.sin(math.pi * u) ^ .7) * (math.sin(math.pi * v) ^ .5) * fv
end
-- punto local de la hoja -> pantalla (relativo a p.x, p.y y antes de rotar en el plano)
local function sheetPoint(p, lx, ly)
    local z = (math.cos(p.yaw) < 0 and 1 or -1) * (p.hd + bulgeAt(p, lx, ly)) * p.sc
    local sx, sy = D.project((lx - p.ox) * p.sc, (ly - p.oy) * p.sc, z, p.rx, p.yaw, 0, 0)
    return sx, sy
end
local function drawSheet(p)
    if p.alpha <= .01 then return end
    local back = math.cos(p.yaw) < 0
    local face = back and p.back or p.front
    local uv = face.uv or {0, 0, 1, 1}
    local W, H, sc = p.W, p.H, p.sc
    local cr, sr = math.cos(p.yaw), math.sin(p.yaw)
    local cxr, sxr = math.cos(p.rx), math.sin(p.rx)
    local sgn = back and 1 or -1
    local dim = back and (p.dimBack or 1) or 1
    local verts = {}
    for j = 0, GY do
        local v = j / GY
        for i = 0, GX do
            local u = i / GX
            local lx, ly = u * W, v * H
            local sx, sy = sheetPoint(p, lx, ly)
            -- normal de la hoja (según la pendiente del abombado), girada como el sobre
            local bx, by = 0, 0
            if p.bulge > .01 then
                bx = (bulgeAt(p, lx + 3, ly) - bulgeAt(p, lx - 3, ly)) / 6
                by = (bulgeAt(p, lx, ly + 3) - bulgeAt(p, lx, ly - 3)) / 6
            end
            local nx, ny, nz = -bx * 3.5, -by * 3.5, sgn
            local x1 = nx * cr + nz * sr
            local z1 = -nx * sr + nz * cr
            local y1 = ny * cxr - z1 * sxr
            z1 = ny * sxr + z1 * cxr
            local len = math.sqrt(x1 * x1 + y1 * y1 + z1 * z1)
            local dot = (x1 * -.35 + y1 * -.55 + z1 * -.76) / len
            local c = math.min(1.15, .62 + .42 * math.max(0, dot) + math.max(0, dot) ^ 18 * .35) * dim
            local tu = back and (1 - u) or u
            verts[#verts+1] = {sx, sy, uv[1] + tu * (uv[3] - uv[1]), uv[2] + v * (uv[4] - uv[2]), c, c, c * .98, p.alpha}
        end
    end
    local m = getMesh(face.img, p.slot or 1)
    m:setVertices(verts)
    g.push()
    g.translate(p.x, p.y)
    g.rotate(p.rz)
    local clipped = false
    if p.quads then
        clipped = pcall(g.stencil, function()
            for _, q in ipairs(p.quads) do
                local pts = {}
                for k = 1, 8, 2 do
                    local sx, sy = sheetPoint(p, q[k], q[k + 1])
                    pts[#pts+1] = sx; pts[#pts+1] = sy
                end
                g.polygon("fill", pts)
            end
        end, "replace", 1)
        if clipped then g.setStencilTest("greater", 0) end
    end
    g.setColor(1, 1, 1, T.gAlpha)
    g.draw(m)
    if clipped then g.setStencilTest() end
    g.pop()
end
-- Línea clara sobre una polilínea local de la hoja (fibras del papel rasgado).
local function sheetLine(p, pts, a, width)
    if #pts < 2 then return end
    local flat = {}
    for _, q in ipairs(pts) do
        local sx, sy = sheetPoint(p, q[1], q[2])
        flat[#flat+1] = sx; flat[#flat+1] = sy
    end
    g.push()
    g.translate(p.x, p.y)
    g.rotate(p.rz)
    g.setLineWidth((width or 3) + 3); T.color({0, 0, 0}, .3 * a * p.alpha); g.line(flat)
    g.setLineWidth(width or 3); T.color({1, .97, .88}, .92 * a * p.alpha); g.line(flat)
    g.setLineWidth(1)
    g.pop()
end

-- Geometría del sobre en pantalla ---------------------------------------------
local function packSc(o) return o.sc * (1 + .1 * math.abs(math.sin(o.fl))) end
local function localToScreen(o, lx, ly)
    local sc = packSc(o)
    local x, y = D.project((lx - o.W / 2) * sc, (ly - o.H / 2) * sc, 0, o.rx, o.ry + o.fl, 0, 0)
    local cr, sr = math.cos(o.rz), math.sin(o.rz)
    return o.px + x * cr - y * sr, o.py + x * sr + y * cr
end
-- pantalla -> coordenadas locales del frente (u a lo ancho, v a lo alto); nil si el sobre está de canto
local function toLocal(o, x, y)
    local ax, ay = localToScreen(o, 0, 0)
    local bx, by = localToScreen(o, o.W, 0)
    local cx, cy = localToScreen(o, 0, o.H)
    local e1x, e1y, e2x, e2y = bx - ax, by - ay, cx - ax, cy - ay
    local det = e1x * e2y - e1y * e2x
    if math.abs(det) < 50 then return nil end
    -- primera aproximación afín y unos pasos de refinado (la perspectiva no es afín)
    local u, v = 0, 0
    local dx, dy = x - ax, y - ay
    for _ = 1, 4 do
        u = u + ((dx * e2y - dy * e2x) / det) * o.W
        v = v + ((e1x * dy - e1y * dx) / det) * o.H
        local sx, sy = localToScreen(o, u, v)
        dx, dy = x - sx, y - sy
    end
    return u, v
end
local function mainSheet(o)
    return {x=o.px, y=o.py, rz=o.rz, rx=o.rx, yaw=o.ry + o.fl, ox=o.W / 2, oy=o.H / 2, sc=packSc(o),
        W=o.W, H=o.H, hd=3, bulge=o.bulge, alpha=1, front=o.faces.front, back=o.faces.back, slot=1}
end

-- Rasgón -----------------------------------------------------------------------
-- Un borde (1 arriba, 2 derecha, 3 abajo, 4 izquierda) y una línea paralela a él, dentada.
-- Coordenadas canónicas: s a lo largo del borde, d hacia dentro.
local function tearDims(o, e)
    if e == 1 or e == 3 then return o.W, o.H end
    return o.H, o.W
end
local function toLocalCanon(e, W, H, s, d)
    if e == 1 then return s, d
    elseif e == 3 then return s, H - d
    elseif e == 4 then return d, s end
    return W - d, s
end
local function jagAt(o, s)
    local j = o.jag
    local f = (s + 40) / 9
    local i = math.floor(f)
    local k = f - i
    local a, b = j[i % #j + 1], j[(i + 1) % #j + 1]
    return a + (b - a) * k
end
local function tearOffset(o, gs, s, Ls, Lp)
    if gs.prof then
        -- con _tira.png el corte sigue exactamente el borde rasgado dibujado en la tira
        local f = clamp(s / Ls, 0, 1)
        if gs.profRev then f = 1 - f end
        local x = f * (#gs.prof - 1)
        local i = math.min(#gs.prof - 2, math.floor(x))
        local a, b = gs.prof[i + 1], gs.prof[i + 2]
        return clamp(a + (b - a) * (x - i), 2, Lp * .4)
    end
    local d = clamp(gs.d0 + gs.slope * (s - Ls / 2), Lp * .06, Lp * .30)
    return d + jagAt(o, s)
end
local function polyCentroid(qs)
    local A, cx, cy = 0, 0, 0
    for _, q in ipairs(qs) do
        for _, tr in ipairs({{1, 2, 3}, {1, 3, 4}}) do
            local x1, y1 = q[tr[1] * 2 - 1], q[tr[1] * 2]
            local x2, y2 = q[tr[2] * 2 - 1], q[tr[2] * 2]
            local x3, y3 = q[tr[3] * 2 - 1], q[tr[3] * 2]
            local ar = math.abs((x2 - x1) * (y3 - y1) - (x3 - x1) * (y2 - y1)) / 2
            A = A + ar
            cx = cx + ar * (x1 + x2 + x3) / 3
            cy = cy + ar * (y1 + y2 + y3) / 3
        end
    end
    if A <= 0 then return 0, 0 end
    return cx / A, cy / A
end
-- Borde inferior (rasgado) de la tira, en píxeles de imagen, en 65 columnas entre x0 y x1.
local stripProf = {}
local function stripProfile(pack, x0, x1)
    local key = tostring(pack.id)
    if stripProf[key] ~= nil then return stripProf[key] or nil end
    local ok, data = pcall(love.image.newImageData, packArt(pack, "_tira"))
    if not ok or not data then stripProf[key] = false; return nil end
    local w, h = data:getDimensions()
    local prof = {}
    for i = 0, 64 do
        local col = clamp(math.floor(x0 + (x1 - x0) * i / 64), 0, w - 1)
        local bottom = false
        for y = h - 1, 0, -1 do
            local _, _, _, a = data:getPixel(col, y)
            if a > .5 then bottom = y + 1; break end
        end
        prof[#prof+1] = bottom
    end
    -- las columnas sin tira (los extremos transparentes del PNG) toman el borde de la columna con tira más cercana: si no,
    -- el corte subía hasta el canto del sobre en los lados (dos barras claras) y el resplandor salía más arriba del rasgón
    local first, last
    for i = 1, #prof do if prof[i] then first = first or i; last = i end end
    if not first then stripProf[key] = false; return nil end
    for i = 1, first - 1 do prof[i] = prof[first] end
    for i = last + 1, #prof do prof[i] = prof[last] end
    for i = first + 1, last - 1 do
        if not prof[i] then
            local j = i + 1
            while not prof[j] do j = j + 1 end
            prof[i] = prof[i - 1] + (prof[j] - prof[i - 1]) / (j - i + 1)
        end
    end
    -- y las esquinas redondeadas de la tira (donde se estrecha) no levantan el corte en los cantos
    local sorted = {}
    for i = 1, #prof do sorted[i] = prof[i] end
    table.sort(sorted)
    local floorV = sorted[math.max(1, math.floor(#sorted * .15))]
    for i = 1, #prof do prof[i] = math.max(prof[i], floorV) end
    stripProf[key] = prof
    return prof
end
local function pieceFrom(o, quads, slot, cu, cv)
    local x, y = localToScreen(o, cu, cv)
    return {x=x, y=y, vx=0, vy=0, rz=o.rz, wz=0, rx=o.rx, wrx=0, yaw=o.ry + o.fl, wyaw=0, sc=packSc(o),
        ox=cu, oy=cv, W=o.W, H=o.H, hd=3, bulge=o.bulge, alpha=1, front=o.faces.front, back=o.faces.back,
        slot=slot, quads=quads, age=0}
end

-- Parte el sobre por la línea del rasgón: un trozo pequeño que sale despedido y el resto, que se abre.
local function splitPack(app, o, gs)
    local e = gs.edge
    local W, H = o.W, o.H
    local Ls, Lp = tearDims(o, e)
    local F = o.faces
    local strip = F.strip
    local stripK, stripD0, siw, sih
    if strip then
        -- escala imagen -> unidades locales del sobre, y borde de la tira como línea de corte
        local uv = F.front.uv or {0, 0, 1, 1}
        local fiw, fih = F.front.img:getDimensions()
        local ix0, iy0 = uv[1] * fiw, uv[2] * fih
        local cw, ch = (uv[3] - uv[1]) * fiw, (uv[4] - uv[2]) * fih
        stripK = o.H / ch
        siw, sih = strip:getDimensions()
        stripD0 = (sih / 2 - iy0) * stripK          -- centro de la tira medido desde el borde del sobre
        local prof = stripProfile(o.pack, ix0, ix0 + cw)
        local sum = 0
        if prof then
            gs.prof = {}
            for i, b in ipairs(prof) do gs.prof[i] = (b - iy0) * stripK - 1.5; sum = sum + gs.prof[i] end
            gs.profRev = (e == 3 or e == 4)
            gs.d0 = sum / #prof
        else
            gs.d0 = clamp((sih * .9 - iy0) * stripK, Lp * .07, Lp * .3)
        end
        gs.slope = 0
    end
    local m = 8
    local n = math.max(4, math.ceil((Ls + 2 * m) / 10))
    local pts, smalls, bigs, line = {}, {}, {}, {}
    for k = 0, n do
        local s = -m + (Ls + 2 * m) * k / n
        local d = tearOffset(o, gs, s, Ls, Lp)
        pts[k + 1] = {s, d}
        local lx, ly = toLocalCanon(e, W, H, s, d)
        line[#line+1] = {lx, ly}
    end
    local function Q(a, b, c, d)
        local q = {}
        for _, p in ipairs({a, b, c, d}) do
            local lx, ly = toLocalCanon(e, W, H, p[1], p[2])
            q[#q+1] = lx; q[#q+1] = ly
        end
        return q
    end
    for k = 1, n do
        local a, b = pts[k], pts[k + 1]
        smalls[#smalls+1] = Q({a[1], -m}, {b[1], -m}, b, a)
        bigs[#bigs+1] = Q(a, b, {b[1], Lp + m}, {a[1], Lp + m})
    end
    local cuB, cvB = polyCentroid(bigs)
    local cuS, cvS = polyCentroid(smalls)
    local pcB = pieceFrom(o, bigs, 1, cuB, cvB)
    local pcS = pieceFrom(o, smalls, 2, cuS, cvS)
    pcB.edgeLine, pcS.edgeLine = line, line
    if strip then
        -- el trozo arrancado usa su propia imagen (_tira.png), girada hacia el borde que se rasgó
        local sx = (e == 2 or e == 4) and Ls / W or 1       -- en los lados la tira se estira a lo largo
        local cu, cv = toLocalCanon(e, W, H, Ls / 2, stripD0)
        local x, y = localToScreen(o, cu, cv)
        pcS.quads = nil
        pcS.edgeLine = nil
        pcS.front, pcS.back = {img=strip}, {img=strip}
        pcS.dimBack = .62
        local pw, ph = siw * stripK * sx, sih * stripK
        pcS.W, pcS.H, pcS.ox, pcS.oy, pcS.bulge = pw, ph, pw / 2, ph / 2, 0
        pcS.x, pcS.y = x, y
        pcS.rz = o.rz + ({0, math.pi / 2, math.pi, -math.pi / 2})[e]
    end
    -- hacia dónde se abre: del trozo grande al pequeño
    local nx, ny = pcS.x - pcB.x, pcS.y - pcB.y
    local len = hypot(nx, ny)
    if len < 1 then nx, ny, len = 0, -1, 1 end
    nx, ny = nx / len, ny / len
    local tx, ty = -ny, nx
    local sp = 520 + love.math.random() * 160
    pcS.vx = nx * sp + tx * (love.math.random() - .5) * 240
    pcS.vy = ny * sp + ty * (love.math.random() - .5) * 240 - 120
    pcS.wz = (love.math.random() < .5 and -1 or 1) * (4 + love.math.random() * 7)
    pcS.wyaw = (love.math.random() < .5 and -1 or 1) * (3 + love.math.random() * 5)
    pcS.wrx = (love.math.random() - .5) * 4
    pcB.vx, pcB.vy = -nx * 130, -ny * 130
    pcB.wz = (love.math.random() - .5) * .8
    pcB.x0, pcB.y0 = pcB.x, pcB.y
    -- las cartas salen por la abertura
    local sc = packSc(o)
    local Lopen = (Lp / 2 - gs.d0) * sc
    local ext = math.abs(nx) * CARD_W1 + math.abs(ny) * CARD_W1 * 1.4
    o.out = {nx=nx, ny=ny, cx=o.px, cy=o.py, rot=wrapPi(o.rz), travel=Lopen + .2 * ext}
    o.pcB, o.pcS = pcB, pcS
    o.faceUp = math.cos(o.ry + o.fl) >= 0      -- sobre de cara: las cartas salen de cara; volteado: por el dorso
    -- luz por la línea de corte: su color y su fuerza anticipan lo mejor que hay dentro (sin decir qué carta)
    local best = packBest(o)
    -- el resplandor va justo en la línea del rasgón: la recta media de todo el corte (media de cada mitad), no la de sus
    -- dos extremos, que en los cantos suben y lo dejaban por encima
    local dA, dB, nA, nB = 0, 0, 0, 0
    for k = 0, 32 do
        local sk = Ls * k / 32
        local d = tearOffset(o, gs, sk, Ls, Lp)
        if k <= 16 then dA, nA = dA + d, nA + 1 end
        if k >= 16 then dB, nB = dB + d, nB + 1 end
    end
    dA, dB = dA / nA, dB / nB
    local d0, d1 = dA - (dB - dA) * .5, dB + (dB - dA) * .5     -- las medias caen en Ls/4 y 3Ls/4: se prolonga a los extremos
    local sax, say = localToScreen(o, toLocalCanon(e, W, H, 0, d0))
    local sbx, sby = localToScreen(o, toLocalCanon(e, W, H, Ls, d1))
    o.cut = {ax=sax, ay=say, bx=sbx, by=sby, nx=nx, ny=ny, dur=.62 + .07 * best, seed=o.seed % 97}
    o.stage, o.t0, o.gst, o.cd = "tear", app.t, nil, nil
    o.slid, o.thudN = false, 0
    app:play("rip")
    app:play("whoosh", .8)
    X.shake(S.fx, 3)
    if best >= 2 then X.shake(S.fx, 2.5 + best) end
    if best >= 3 then app:play("chord", .72) end
    if app.data.options.motion then app.pulseTime = app.t end      -- onda de luz en el fondo animado
end

-- Abrir directamente por un borde (teclado)
local function autoTear(app, o, e)
    local Ls, Lp = tearDims(o, e)
    splitPack(app, o, {edge=e, d0=Lp * .13, slope=0})
end

-- Estado inicial de la apertura -------------------------------------------------
function S.beginOpen(app, pack, fromX, fromY, preset)
    local F = getFaces(app, pack)
    local H = PH
    local o = {pack=pack, stage="arrive", t0=app.t, cards=rollPack(app, pack, preset), fromX=fromX, fromY=fromY, faces=F,
        W=H * F.ar, H=H, bulge=24, seed=love.math.random(1, 99999), jag={},
        px=fromX, py=fromY, vx=0, vy=0, sc=.62, scT=PACK_SC,
        rz=0, wz=0, rzRest=(love.math.random() - .5) * .12, wzRest=0,
        rx=0, vrx=0, ry=0, vry=0, fl=0, vfl=0, flT=0, lastTap=-9, tapX=0, tapY=0}
    o.rz = o.rzRest
    local r = lcg(o.seed)
    for i = 1, 64 do o.jag[i] = (r() - .5) * 11 end
    S.open = o
    return o
end

-- Física del sobre (arrastre, inercia, inclinación, giro) ----------------------------
local function flipPack(app, o, dir)
    o.flT = o.flT + math.pi * (dir or 1)
    o.vfl = o.vfl + 5 * (dir or 1)
    app:play("whoosh", .7)
end

local function stepPose(app, o, dt)
    local gs = o.gst
    local drag = gs and gs.mode == "drag"
    local trx, try
    if drag then
        trx, try = clamp(-o.vy / 1500, -.55, .55), clamp(o.vx / 1500, -.7, .7)
    else
        trx = clamp(-(app.my - o.py) / 1100, -.3, .3) + math.sin(app.t * .9) * .03
        try = clamp((app.mx - o.px) / 1100, -.4, .4) + math.sin(app.t * .7) * .05
    end
    o.vrx = o.vrx + ((trx - o.rx) * 85 - o.vrx * 9) * dt
    o.rx = o.rx + o.vrx * dt
    o.vry = o.vry + ((try - o.ry) * 85 - o.vry * 9) * dt
    o.ry = o.ry + o.vry * dt
    o.vfl = o.vfl + ((o.flT - o.fl) * 70 - o.vfl * 8.5) * dt
    o.fl = o.fl + o.vfl * dt
    o.rzRest = o.rzRest + o.wzRest * dt
    o.wzRest = o.wzRest * math.exp(-3 * dt)
    o.wz = o.wz + ((o.rzRest - o.rz) * 40 - o.wz * 9) * dt
    o.rz = o.rz + o.wz * dt
    if o.stage ~= "hold" then return end
    o.sc = o.sc + (o.scT - o.sc) * math.min(1, dt * 10)
    if drag then
        local cr, sr = math.cos(o.rz), math.sin(o.rz)
        local offx, offy = gs.gx * cr - gs.gy * sr, gs.gx * sr + gs.gy * cr
        local fx = (app.mx - offx - o.px) * 520 - o.vx * 34
        local fy = (app.my - offy - o.py) * 520 - o.vy * 34
        o.vx, o.vy = o.vx + fx * dt, o.vy + fy * dt
        -- agarrado por una esquina, el sobre gira un poco al tirar de él
        o.wz = o.wz + (offx * fy - offy * fx) * 7e-6 * dt
        o.rz = clamp(o.rz, o.rzRest - .7, o.rzRest + .7)
    else
        local ax, ay = (HOME_X - o.px) * 5 - o.vx * 3.2, (HOME_Y - o.py) * 5 - o.vy * 3.2
        o.vx, o.vy = o.vx + ax * dt, o.vy + ay * dt
    end
    o.px, o.py = o.px + o.vx * dt, o.py + o.vy * dt
    if o.px < 150 then o.px = 150; o.vx = math.abs(o.vx) * .35
    elseif o.px > 1130 then o.px = 1130; o.vx = -math.abs(o.vx) * .35 end
    if o.py < 150 then o.py = 150; o.vy = math.abs(o.vy) * .35
    elseif o.py > 530 then o.py = 530; o.vy = -math.abs(o.vy) * .35 end
end

-- Dos dedos: rotar (y pellizcar para acercar o alejar)
local function pollTouches(app, o, dt)
    if not (love.touch and love.touch.getTouches) then return end
    local ids = love.touch.getTouches()
    if #ids >= 2 then
        local x1, y1 = app.toVirtual(love.touch.getPosition(ids[1]))
        local x2, y2 = app.toVirtual(love.touch.getPosition(ids[2]))
        local ang, dist = atan2(y2 - y1, x2 - x1), hypot(x2 - x1, y2 - y1)
        local tt = o.tt
        if tt then
            local da = wrapPi(ang - tt.ang)
            o.rzRest = o.rzRest + da
            o.wzRest = lerp(o.wzRest, da / math.max(dt, 1e-3), .3)
            if tt.dist > 20 and dist > 20 then o.scT = clamp(o.scT * dist / tt.dist, PACK_SC * .75, PACK_SC * 1.35) end
        end
        o.tt = {ang=ang, dist=dist}
        o.gst = nil
        o.twoUntil = app.t + .3
    else
        o.tt = nil
    end
end

-- Gestos de un dedo / ratón sobre el sobre ------------------------------------------
local EDGE_BAND = .17        -- franja (fracción de la dimensión perpendicular) donde empieza un rasgón
-- ¿Empieza un rasgón? Debe arrancar junto a un borde y avanzar a lo largo de él.
local function tearStart(o, u0, v0, du, dv)
    local len = hypot(du, dv)
    if len < 1e-3 then return nil end
    local best, bestD
    for e = 1, 4 do
        local Ls, Lp = tearDims(o, e)
        local dEdge = (e == 1 and v0) or (e == 2 and o.W - u0) or (e == 3 and o.H - v0) or u0
        local along = ((e == 1 or e == 3) and math.abs(du) or math.abs(dv)) / len
        if dEdge <= Lp * EDGE_BAND and along >= .8 and (not bestD or dEdge < bestD) then best, bestD = e, dEdge end
    end
    return best
end

local function beginTear(app, o, gs, e, u, v)
    local Ls, Lp = tearDims(o, e)
    local function sd(uu, vv)
        if e == 1 then return uu, vv elseif e == 3 then return uu, o.H - vv
        elseif e == 4 then return vv, uu end
        return vv, o.W - uu
    end
    local s0, d0 = sd(gs.u0, gs.v0)
    local s1, d1 = sd(u, v)
    gs.mode, gs.edge = "tear", e
    gs.smin, gs.smax = math.min(s0, s1), math.max(s0, s1)
    gs.sFirst, gs.dFirst = s0, clamp(d0, Lp * .06, Lp * .3)
    gs.dSum, gs.dN = gs.dFirst, 1
    gs.d0, gs.slope = gs.dFirst, 0
    gs.sd = sd
    app:play("pack", 1.3)
end

local function endGesture(app, o)
    local gs = o.gst
    o.gst = nil
    if not gs then return end
    if gs.mode == "pending" then
        -- toque: dos toques seguidos voltean el sobre
        if app.t - o.lastTap < .34 and hypot(gs.sx - o.tapX, gs.sy - o.tapY) < 70 then
            o.lastTap = -9
            flipPack(app, o, 1)
        else
            o.lastTap, o.tapX, o.tapY = app.t, gs.sx, gs.sy
        end
    elseif gs.mode == "drag" then
        -- arrastre horizontal rápido: voltea el sobre
        local quick = app.t - gs.t0 < .45
        if quick and math.abs(gs.pvx) > 1300 and math.abs(gs.pvx) > 2 * math.abs(gs.pvy) then
            local dir = gs.pvx > 0 and 1 or -1
            flipPack(app, o, dir)
            o.vx, o.vy = o.vx * .5, o.vy * .5
        elseif hypot(o.vx, o.vy) > 700 then
            app:play("pack", .9)
        end
    elseif gs.mode == "tear" then
        local Ls = tearDims(o, gs.edge)
        if (gs.smax - gs.smin) / Ls >= .45 then splitPack(app, o, gs)
        else o.hintT = app.t end
    end
end

local function updateGesture(app, o, dt)
    local gs = o.gst
    -- cursor de tijeras sobre el sobre (corta deprisa mientras rasgas; agarrar mientras lo mueves)
    if o.stage == "hold" then
        local Cu = require("ui.cursor")
        if gs and gs.mode == "tear" then Cu.hint(app, "tijera_rapida")
        elseif gs and gs.mode == "drag" then Cu.hint(app, "agarrar")
        elseif toLocal(o, app.mx or -9999, app.my or -9999) then Cu.hint(app, "tijera") end
    end
    if not gs then return end
    if o.stage ~= "hold" then o.gst = nil; return end
    if not love.mouse.isDown(1) then endGesture(app, o); return end
    local mx, my = app.mx, app.my
    local d = math.max(dt, 1e-3)
    gs.pvx = lerp(gs.pvx, (mx - gs.lx) / d, .35)
    gs.pvy = lerp(gs.pvy, (my - gs.ly) / d, .35)
    gs.lx, gs.ly = mx, my
    if gs.mode == "pending" then
        if hypot(mx - gs.sx, my - gs.sy) > 12 then
            local u, v = toLocal(o, mx, my)
            local e = u and tearStart(o, gs.u0, gs.v0, u - gs.u0, v - gs.v0)
            if e then
                beginTear(app, o, gs, e, u, v)
            else
                gs.mode = "drag"
                gs.gx, gs.gy = (gs.u0 - o.W / 2) * packSc(o), (gs.v0 - o.H / 2) * packSc(o)
            end
        end
    elseif gs.mode == "tear" then
        local u, v = toLocal(o, mx, my)
        if u then
            local Ls, Lp = tearDims(o, gs.edge)
            local s, dd = gs.sd(u, v)
            gs.smin, gs.smax = math.min(gs.smin, s), math.max(gs.smax, s)
            gs.dSum, gs.dN = gs.dSum + clamp(dd, Lp * .06, Lp * .3), gs.dN + 1
            gs.d0 = gs.dSum / gs.dN
            if math.abs(s - gs.sFirst) > 60 then
                gs.slope = clamp((clamp(dd, Lp * .06, Lp * .3) - gs.dFirst) / (s - gs.sFirst), -.3, .3)
            end
            gs.head = s
            local cov = (gs.smax - gs.smin) / Ls
            if cov >= .72 or (cov >= .4 and (gs.smin <= Ls * .1 or gs.smax >= Ls * .9)) then splitPack(app, o, gs) end
        end
    end
end

-- Cartas ---------------------------------------------------------------------------
local function onShown(app, o, c)
    if c.shown then return end
    c.shown, c.shownAt, c.fp = true, app.t, 1
    local lvl = level(c)
    if lvl == 2 then app:play("confirm")
    elseif lvl == 3 then app:play("rare"); X.shake(S.fx, 5)
    elseif lvl >= 4 then
        app:play("reveal_boom"); app:play("reveal_jingle"); X.shake(S.fx, 10)
    end
    -- foil: fanfarria según la rareza de su estilo (ui/foilfx.lua); full art: el acorde de siempre
    -- foil (o BlackCard): además, la animación «muy loca» (la del Jester es la más loca y trae su mensaje)
    local black = C.byId[c.id].black == true
    if c.foil or black then
        c.ffx = FF.reveal(app, S.fx, c.foil and c.foilStyle or "eclipse", c.drawX or STACK_X, c.drawY or STACK_Y, c.drawW or STACK_W)
        FF.crazy(app, S.fx, c.ffx, c.drawX or STACK_X, c.drawY or STACK_Y, c.drawW or STACK_W, {jester = black})
    elseif c.full then app:play("chord", 1.12) end
    if c.new then app:play("ding", 1.5) end
    if lvl >= 2 then c.burstT0 = app.t end     -- explosión de luz (shader) al quedar a la vista
    -- las normales pasan rápido con un brillo mínimo; las especiales sueltan destello, onda de fondo y zoom
    c.glintT0 = app.t + (lvl >= 2 and .08 or 0)
    if lvl >= 2 then
        o.flashT0, o.flashCol, o.flashAmp = app.t, C.rarities[C.byId[c.id].rarity].color, FLASH_AMP[lvl]
        o.zoomT0, o.zoomAmp = app.t, ZOOM_AMP[lvl]
        if app.data.options.motion then app.pulseTime = app.t end
        if lvl == 2 then app:play("ding", .8) else app:play("whoosh", .5) end
    end
end

local function dismissTop(app, o)
    local c = o.cards[o.cur]
    if not c then return end
    c.vt = app.t
    FF.cancel(c.ffx)
    c.sx, c.sy, c.sw = c.drawX or STACK_X, c.drawY or STACK_Y, c.drawW or STACK_W
    o.cur = o.cur + 1
    o.cd = nil
    app:play("slide", 1 + o.cur * .04)
    if o.cur > #o.cards then o.endAt = app.t + .6 end
end

-- Tocar: girar la carta de arriba o pasar a la siguiente
local function tapTop(app, o)
    local c = o.cards[o.cur]
    if not c or o.stage ~= "cards" then return end
    if not c.shown then
        if not o.faceUp then c.fpT = 1 end
    elseif app.t - c.shownAt > (level(c) >= 2 and .3 or .1) then
        dismissTop(app, o)
    end
end

-- Arrastrar solo deja asomarse a la carta de atrás (vuelve con un muelle); un toque gira o aparta la carta.
local function releaseCard(app, o, c, cd)
    if cd.moved then return end
    tapTop(app, o)
end

local function startCards(app, o)
    o.stage, o.t0, o.cur = "cards", app.t, 1
    for _, c in ipairs(o.cards) do
        c.fp = o.faceUp and 1 or 0
        c.fpT = c.fp
        c.shown, c.ox, c.oy, c.ovx, c.ovy = false, 0, 0, 0, 0
    end
end

local function updateCards(app, o, dt)
    local n = #o.cards
    if o.endAt then
        if app.t >= o.endAt then o.endAt = nil; o.stage = "summary"; o.t0 = app.t; o.sel = n end
        return
    end
    local c = o.cards[o.cur]
    if not c then return end
    local cd = o.cd
    if cd then
        if love.mouse.isDown(1) then
            cd.dx, cd.dy = app.mx - cd.x0, app.my - cd.y0
            if not cd.moved and hypot(cd.dx, cd.dy) > 10 then cd.moved = true end
        else
            o.cd = nil
            releaseCard(app, o, c, cd)
            cd = nil
        end
    end
    -- la carta de arriba sigue al dedo con un límite y vuelve a su sitio con un muelle suave
    local lim = STACK_W * .38
    if cd and cd.moved then
        local sk = 1 / math.sqrt(1 + (hypot(cd.dx, cd.dy) / lim) ^ 2)
        c.ox, c.oy = cd.dx * sk, cd.dy * sk * .6
        c.ovx, c.ovy = 0, 0
    else
        local sd = math.min(dt, .03)
        c.ovx = (c.ovx or 0) + (-(c.ox or 0) * 220 - (c.ovx or 0) * 21) * sd
        c.ovy = (c.ovy or 0) + (-(c.oy or 0) * 220 - (c.ovy or 0) * 21) * sd
        c.ox, c.oy = (c.ox or 0) + c.ovx * sd, (c.oy or 0) + c.ovy * sd
    end
    if not c.shown then
        local lvl = level(c)
        local rate = 1 / flipDur(o, o.cur)
        if c.fp < c.fpT then c.fp = math.min(c.fpT, c.fp + rate * dt)
        elseif c.fp > c.fpT then c.fp = math.max(c.fpT, c.fp - rate * dt * 1.5) end
        if c.fp > .02 and not c.sndStart and not o.faceUp then
            c.sndStart = true
            -- la carga dura lo que el giro (a más especial, más grave)
            if lvl >= 3 then app:play("reveal_charge", 1.2 / flipDur(o, o.cur))
            else app:play("flip", 1 - lvl * .04) end
        end
        if c.fp >= 1 then onShown(app, o, c) end
    end
end

-- Sobre rasgándose: piezas con física y cartas saliendo -------------------------------
local function stepPiece(pc, dt, gravity)
    pc.age = pc.age + dt
    pc.vy = pc.vy + gravity * dt
    pc.x, pc.y = pc.x + pc.vx * dt, pc.y + pc.vy * dt
    pc.rz = pc.rz + pc.wz * dt
    pc.yaw = pc.yaw + pc.wyaw * dt
    pc.rx = pc.rx + pc.wrx * dt
    pc.bulge = pc.bulge * math.exp(-7 * dt)       -- el papel rasgado se aplana
end

local function updateTear(app, o, dt, t)
    local n = #o.cards
    local pcS, pcB = o.pcS, o.pcB
    stepPiece(pcS, dt, 1500)
    pcS.vx = pcS.vx * math.exp(-.3 * dt)
    pcS.alpha = clamp(1 - (pcS.age - 1.0) / .6, 0, 1)
    -- el trozo grande retrocede un poco, se asienta y al final cae
    if t < T_OUT1 - .1 then
        pcB.vx = pcB.vx + ((pcB.x0 - pcB.x) * 60 - pcB.vx * 10) * dt
        pcB.vy = pcB.vy + ((pcB.y0 - pcB.y) * 60 - pcB.vy * 10) * dt
        pcB.x, pcB.y = pcB.x + pcB.vx * dt, pcB.y + pcB.vy * dt
        pcB.rz = pcB.rz + pcB.wz * dt
        pcB.wz = pcB.wz * math.exp(-4 * dt)
        pcB.bulge = pcB.bulge * math.exp(-5 * dt)
    else
        stepPiece(pcB, dt, 2200)
        pcB.alpha = clamp(1 - (t - (T_OUT1 - .1)) / .55, 0, 1)
    end
    if not o.slid and t > T_OUT0 then o.slid = true; app:play("slide", .9) end
    for i = 1, n do
        local c = o.cards[i]
        if not c.landed and t > T_FLY0 + (n - i) * .05 + .7 then
            c.landed = true
            c.landT = app.t
            app:play("thud", .9 + i * .05)
            X.shake(S.fx, 2)
        end
    end
    if t > T_FLY1 + n * .05 + .15 then startCards(app, o) end
end

-- Dibujo: sobre -------------------------------------------------------------------
local function cardTearPos(o, i, t)
    local n = #o.cards
    local out = o.out
    local x0 = clamp((t - T_OUT0) / (T_OUT1 - T_OUT0), 0, 1)
    local e1 = 1 - (1 - x0) ^ 4            -- salen disparadas y frenan (misma duración que antes)
    -- salen apiladas, una encima de otra (solo 1-2 px de desfase)
    local trav = out.travel - (i - 1) * 1.5
    local x1, y1 = out.cx + out.nx * trav * e1, out.cy + out.ny * trav * e1
    local rot1 = out.rot + (i - (n + 1) / 2) * .004 * e1
    if t <= T_FLY0 then return x1, y1, CARD_W1, rot1 end
    local tx, ty = stackPos(o, i)
    local k = smooth((t - T_FLY0 - (n - i) * .05) / .7)
    -- vuelo en arco hasta la pila: cada carta se abre hacia un lado distinto, sube y se ladea
    local arc = math.sin(k * math.pi)
    local dx, dy = tx - x1, ty - y1
    local dl = math.max(1, hypot(dx, dy))
    local side = (i % 2 == 0 and 1 or -1) * (.55 + .45 * ((i * 37) % 5) / 4)
    local lat = arc * 70 * side
    return lerp(x1, tx, k) - dy / dl * lat, lerp(y1, ty, k) + dx / dl * lat - arc * 90,
        lerp(CARD_W1, STACK_W, k) * (1 + .06 * arc), lerp(rot1, 0, k) + arc * side * .2
end

local function drawPackHold(app, o)
    local col = C.suits[o.pack.suit].color
    local sc = packSc(o)
    local yaw = o.ry + o.fl
    T.glow(o.px, o.py, o.W * sc * 1.35, col, .13)
    T.color({0, 0, 0}, .38)
    g.ellipse("fill", o.px, o.py + o.H * sc * .5 + 16, o.W * sc * .4 * (.45 + .55 * math.abs(math.cos(yaw))), 14, 32)
    local gs = o.gst
    -- al rasgar, si el sobre trae algo especial vibra un poco (más cuanto más rasgado y mejor es lo de dentro)
    local best, bcol, birid = packBest(o)
    local cov = 0
    if gs and gs.mode == "tear" then
        local Lsg = tearDims(o, gs.edge)
        cov = clamp((gs.smax - gs.smin) / Lsg, 0, 1)
    end
    local jx, jy = jolt(app, (best >= 2 and cov > .05) and (best - 1) * .45 * (.4 + cov) or 0, 3)
    local p = mainSheet(o)
    p.x, p.y = p.x + jx, p.y + jy
    drawSheet(p)
    if gs and gs.mode == "tear" then
        -- tramo ya rasgado
        local e = gs.edge
        local Ls, Lp = tearDims(o, e)
        local pts = {}
        local a, b = math.max(0, gs.smin), math.min(Ls, gs.smax)
        local s = a
        while s < b do
            local lx, ly = toLocalCanon(e, o.W, o.H, s, tearOffset(o, gs, s, Ls, Lp))
            pts[#pts+1] = {lx, ly}
            s = s + 7
        end
        local lx, ly = toLocalCanon(e, o.W, o.H, b, tearOffset(o, gs, b, Ls, Lp))
        pts[#pts+1] = {lx, ly}
        -- (sin línea blanca sobre el rasgón: solo se ve el sobre abierto)
        -- luz que se cuela por el rasgón: crece con lo rasgado y toma el color de lo mejor que hay dentro
        if cov > .03 then
            local function scr(q)
                local sx, sy = sheetPoint(p, q[1], q[2])
                local cr, sr = math.cos(p.rz), math.sin(p.rz)
                return p.x + sx * cr - sy * sr, p.y + sx * sr + sy * cr
            end
            local ax, ay = scr(pts[1])
            local bx, by = scr(pts[#pts])
            local cr, sr = math.cos(p.rz), math.sin(p.rz)
            local ox, oy = unpack(({{0, -1}, {1, 0}, {0, 1}, {-1, 0}})[e])
            Pf.beam(ax, ay, bx, by, ox * cr - oy * sr, ox * sr + oy * cr, {prog=-1, color=bcol, irid=birid,
                power=BEAM_POW[best] * (.3 + .55 * cov), up=26 + 50 * cov + (best - 1) * 22, seed=o.seed % 97,
                t=app.t, still=not app.data.options.motion, shafts=app.data.options.particles and 1 or 0})
        end
    elseif not gs and o.stage == "hold" and not app.mobile then
        -- al acercar el puntero a un borde se insinúa por dónde rasgar
        local u, v = toLocal(o, app.mx, app.my)
        if u and u > -10 and u < o.W + 10 and v > -10 and v < o.H + 10 then
            for e = 1, 4 do
                local Ls, Lp = tearDims(o, e)
                local dEdge = (e == 1 and v) or (e == 2 and o.W - u) or (e == 3 and o.H - v) or u
                if dEdge <= Lp * EDGE_BAND then
                    local pts = {}
                    local gh = {d0=Lp * .11, slope=0}
                    for s = 0, Ls, 12 do
                        local lx, ly = toLocalCanon(e, o.W, o.H, s, tearOffset(o, gh, s, Ls, Lp))
                        pts[#pts+1] = {lx, ly}
                    end
                    sheetLine(p, pts, .28 + .12 * math.sin(app.t * 4), 2)
                    break
                end
            end
        end
    end
end

local function drawCardsInPack(app, o, t, jx, jy)
    for i = #o.cards, 1, -1 do
        local c = o.cards[i]
        local x, y, w, rot = cardTearPos(o, i, t)
        V.card(c.id, false, x + (jx or 0), y + (jy or 0), w, {flip=o.faceUp and 1 or -1, rot=rot, foil=c.foil and true or false, foilStyle=c.foilStyle, full=c.full and true or false})
    end
end

-- Estelas de luz de las cartas al salir y volar a la pila (el mismo color para todas: no delata cuál es la buena)
local function drawTrails(app, o, t, bcol, best)
    if not app.data.options.particles then return end
    local n = #o.cards
    if t < T_OUT0 + .02 or t > T_FLY1 + n * .05 + .1 then return end
    for i = 1, n do
        local x, y, w = cardTearPos(o, i, t)
        local x0, y0 = cardTearPos(o, i, t - .06)
        local len = hypot(x - x0, y - y0)
        if len > 14 then
            Pf.streak(x0, y0, x, y, {wid=w * .5, color=bcol, power=(.4 + .12 * best) * clamp((len - 14) / 50, 0, 1),
                seed=i * 3.1 + o.seed % 97})
        end
    end
end

-- Destello breve en la pila cuando cada carta aterriza
local function drawLandings(app, o, bcol, best)
    for i, c in ipairs(o.cards) do
        local k = c.landT and (app.t - c.landT) / .4
        if k and k < 1 then
            local x, y = stackPos(o, i)
            Pf.rays(x, y, STACK_W * 1.05, {prog=k, power=best >= 2 and .45 or .2, color=bcol, cnt=10, seed=i * 5.3,
                t=app.t, still=not app.data.options.motion})
        end
    end
end

-- Haz de luz por la línea de corte (sale hacia donde salen las cartas y se apaga en menos de un segundo)
local function drawCut(app, o, t, bcol, best, birid, jx, jy)
    local cut = o.cut
    if not cut then return end
    local k = t / cut.dur
    if k >= 1 then return end
    local pcB = o.pcB
    local dx, dy = (pcB.x - (pcB.x0 or pcB.x)) + jx, (pcB.y - (pcB.y0 or pcB.y)) + jy
    Pf.beam(cut.ax + dx, cut.ay + dy, cut.bx + dx, cut.by + dy, cut.nx, cut.ny, {prog=k, color=bcol, irid=birid,
        power=BEAM_POW[best], up=BEAM_UP[best], seed=cut.seed, t=app.t, still=not app.data.options.motion,
        shafts=app.data.options.particles and 1 or 0})
end

local function drawTear(app, o, t)
    local behind = t < T_OUT1 + .05
    local pcB, pcS = o.pcB, o.pcS
    local best, bcol, birid = packBest(o)
    -- al abrirse vibra más si trae algo especial; se calma en menos de un segundo
    local jx, jy = jolt(app, (best >= 2 and (1.2 + best * .8) or .6) * math.max(0, 1 - t / .8), o.seed % 97)
    drawTrails(app, o, t, bcol, best)
    drawLandings(app, o, bcol, best)
    if behind then drawCardsInPack(app, o, t, jx, jy) end
    pcB.x, pcB.y = pcB.x + jx, pcB.y + jy
    drawSheet(pcB)
    pcB.x, pcB.y = pcB.x - jx, pcB.y - jy
    if not behind then drawCardsInPack(app, o, t) end
    drawCut(app, o, t, bcol, best, birid, jx, jy)
    drawSheet(pcS)
end

-- Dibujo: mazo de cartas ---------------------------------------------------------------
local function drawCards(app, o)
    local n = #o.cards
    local cur = o.cur
    local faceUp = o.faceUp
    local hovered
    local motion = app.data.options.motion
    -- cámara: zoom breve al revelar una especial (el fondo se mueve menos, con paralaje)
    local z = zoomOf(app, o)
    g.push()
    if z ~= 0 then
        g.translate(STACK_X, STACK_Y); g.scale(1 + z); g.translate(-STACK_X, -STACK_Y)
    end
    -- destello del color de la rareza: aditivo, un instante, siempre bajo las cartas y los textos
    local fk = (app.t - (o.flashT0 or -9)) / .34
    if motion and o.flashCol and fk >= 0 and fk < 1 then
        local mode = g.getBlendMode()
        g.setBlendMode("add")
        T.fill(o.flashCol, .2 * (o.flashAmp or 0) * (1 - fk) ^ 2)
        g.setBlendMode(mode)
    end
    for i = n, cur + 1, -1 do
        local c = o.cards[i]
        local x, y = stackPos(o, i)
        V.card(c.id, false, x, y, STACK_W, {flip=faceUp and 1 or -1, foil=c.foil and true or false, foilStyle=c.foilStyle, full=c.full and true or false})
    end
    local c = o.cards[cur]
    if c then
        local card = C.byId[c.id]
        local rc = C.rarities[card.rarity].color
        local lvl = level(c)
        local x, y = stackPos(o, cur)
        local w = STACK_W
        local fparam, rot = 2 * c.fp - 1, 0
        local lift = 0
        if not c.shown then
            lift = math.sin(c.fp * math.pi)
        else
            fparam = 1   -- ya vista: la inclinación hacia el ratón la pone V.card (3D); sin el estrechado de antes, que se sumaba y la deformaba
        end
        o.topRect = {x - w / 2, y - w * .7, w, w * 1.4}
        y = y - lift * 26 * (1 + .3 * (lvl - 1) / 3)
        w = w * (1 + lift * .12 + (lvl >= 2 and .06 * smooth(c.fp) or 0))
        x, y = x + (c.ox or 0), y + (c.oy or 0)
        rot = rot + (c.ox or 0) * .0012
        c.drawX, c.drawY, c.drawW = x, y, w
        -- animación «muy loca» de los foils: la carta da vueltas (flip), se menea y late
        if c.ffx and c.shown then
            local sf, sr, ss = FF.crazySpin(app, c.ffx)
            if sf then fparam, rot, w = sf, rot + sr, w * ss end
        end
        -- aureola de las especiales: crece mientras gira y respira al quedar a la vista
        local aura, under = false, nil
        local special = c.foil or c.full
        if lvl >= 2 then
            local k = c.shown and smooth((app.t - c.shownAt) / .35) or smooth(c.fp) * .85
            local bk = Au.burstAt(app.t, c.burstT0, lvl >= 4 and 1.1 or Au.BURST_DUR)
            -- rayos de luz tras la carta (se abren con la explosión y quedan de fondo, quietos si no hay movimiento)
            Pf.rays(x, y, w * (lvl >= 4 and 2.2 or 1.9), {prog=bk, power=RAY_POWER[lvl] * k * (app.data.options.particles and 1 or .6),
                color=rc, irid=special and 1 or (lvl >= 4 and .5 or 0), cnt=lvl >= 4 and 16 or 12, seed=o.cur * 7.3,
                t=app.t, still=not motion})
            under = cardAura(app, c, w, AURA_POWER[lvl] * k, bk)
            aura = under ~= nil and Au.available()
        end
        if c.ffx then FF.crazyBack(app, c.ffx, x, y, w); FF.behind(app, c.ffx, x, y, w) end
        V.card(c.id, false, x, y, w, {flip=fparam, rot=rot, face=card.black and "euforica" or nil, foil=c.foil and true or false, foilStyle=c.foilStyle, full=c.full and true or false,
            glow=(c.shown and lvl >= 2 and not aura) and rc or nil, glowPulse=.35 + .25 * math.sin(app.t * 3),
            shadow=(lvl < 2) and nil or false, under=under})   -- con aureola, sin sombra: sobre la luz se veía como una franja oscura
        c.box = V.lastBox
        if c.ffx then FF.front(app, c.ffx, x, y, w); FF.crazyFront(app, c.ffx, x, y, w) end
        -- brillo que recorre la carta al verse: mínimo en las normales, más largo y de color en las especiales
        if c.shown and c.glintT0 and motion then
            local gk = (app.t - c.glintT0) / (lvl >= 2 and .55 or .26)
            if gk > 0 and gk < 1 then
                Pf.sheen(x, y, w, w * 1.4, rot, gk, {color=lvl >= 2 and rc or {1, 1, 1}, power=lvl >= 2 and .8 or .3})
            end
        end
        if c.shown then
            hovered = c
            if c.new then T.newTag(x, y - w * .7 - 24)
            else T.text("Repetida · +" .. c.gold .. " oro", x - w / 2, y + w * .7 + 10, "ui", 15, T.muted, w, "center") end
            if not card.black then T.text(C.rarities[card.rarity].name, x - w / 2, y + w * .7 + (c.new and 10 or 30), "display", 18, rc, w, "center") end
            if c.foil and c.foilStyle then
                local pk = c.ffx and math.min(1, (app.t - c.ffx.t0) / .25) or 1
                FF.plate(c.foilStyle, x + w / 2 + 128, y - 24, pk, {pop = pk})   -- a la derecha de la carta (abajo van rareza y contador)
            end
            if card.black and c.ffx then FF.jesterPlate(app, c.ffx, x, y, w) end
        end
    end
    -- cartas ya vistas: vuelan a la derecha y se colocan en el montón
    for k = 1, math.min(n, cur - 1) do
        local c = o.cards[k]
        local vx, vy, vw = viewedPos(k)
        local e = smooth(math.min(1, (app.t - (c.vt or 0)) / .4))
        local sx, sy, sw = c.sx or STACK_X, c.sy or STACK_Y, c.sw or STACK_W
        local x = sx + (vx - sx) * e
        local y = sy + (vy - sy) * e - math.sin(e * math.pi) * 40
        local w = sw + (vw - sw) * e
        local over = e >= 1 and T.inside(x - w / 2, y - w * .7, w, w * 1.4, app.mx, app.my)
        V.card(c.id, false, x, y, w, {foil=c.foil and true or false, foilStyle=c.foilStyle, full=c.full and true or false, rot=(1 - e) * .2,
            glow=over and C.rarities[C.byId[c.id].rarity].color or nil})
        if over then hovered = c end
    end
    g.pop()
    if hovered then V.keywordHelp(hovered.id, 40, 160, 220, nil, 620) end
    T.text((math.min(cur, n)) .. " / " .. n, STACK_X - 60, STACK_Y + STACK_W * .7 + 50, "ui", 15, T.muted, 120, "center")
    if c and not c.shown and not faceUp and level(c) >= 2 then
        T.shadowText("¡Algo especial! Tócala para girarla", 0, 74, "ui", 22, T.paper, T.W, "center")
    end
end

-- Dibujo: abanico final ----------------------------------------------------------------
local function fanSlot(o, i)
    local n = #o.cards
    local A = math.min(.95, .15 * (n - 1))
    local a = (n == 1) and 0 or (-A / 2 + A * (i - 1) / (n - 1))
    local R = 620
    local cw = n >= 5 and 176 or 196
    return 640 + math.sin(a) * R, 930 - math.cos(a) * R, a, cw
end
local function inFanCard(x, y, a, w, px, py)
    local dx, dy = px - x, py - y
    local lx = dx * math.cos(a) + dy * math.sin(a)
    local ly = -dx * math.sin(a) + dy * math.cos(a)
    return math.abs(lx) <= w / 2 and math.abs(ly) <= w * .7
end
-- ¿Qué carta del abanico hay bajo el puntero? (la seleccionada, levantada, tiene prioridad)
local function pickFan(o, px, py)
    local n = #o.cards
    if o.sel and o.sel >= 1 and o.sel <= n then
        local x, y, a, w = fanSlot(o, o.sel)
        if inFanCard(x + math.sin(a) * 34, y - math.cos(a) * 34, a, w * 1.08, px, py) then return o.sel end
    end
    for i = n, 1, -1 do
        local x, y, a, w = fanSlot(o, i)
        if inFanCard(x, y, a, w, px, py) then return i end
    end
end

local function drawSummary(app, o)
    local n = #o.cards
    local pack = o.pack
    local t = app.t - o.t0
    local settled = t > .55 + (n - 1) * .07
    if settled and not app.mobile then
        local hi = pickFan(o, app.mx, app.my)
        if hi then o.sel = hi end
    end
    o.sel = o.sel or n
    local order = {}
    for i = 1, n do if i ~= o.sel then order[#order+1] = i end end
    order[#order+1] = o.sel
    local motion = app.data.options.motion
    -- onda de luz en el fondo cuando la cascada llega al abanico (una vez, solo si hay algo especial)
    if not o.fanPulsed and t > .35 then
        o.fanPulsed = true
        if motion and packBest(o) >= 2 then app.pulseTime = app.t end
    end
    local pose = {}
    for _, i in ipairs(order) do
        local c = o.cards[i]
        local card = C.byId[c.id]
        local rc = C.rarities[card.rarity].color
        local tx, ty, a, cw = fanSlot(o, i)
        local raw = (t - (i - 1) * .07) / .55
        local k = smooth(raw)
        -- entrada en cascada con un pequeño rebote (pasa un pelín del sitio y se asienta, misma duración)
        local kb = motion and backOut(raw, 1.5) or k
        local sx, sy, sw
        if c.vt then
            sx, sy, sw = viewedPos(i)
        else
            sx, sy, sw = STACK_X, STACK_Y, STACK_W
        end
        local sel = (i == o.sel and k >= 1)
        -- la carta elegida sube y crece con suavidad (y la anterior baja igual), sin saltos
        c.selK = c.selK or 0
        c.selK = c.selK + ((sel and 1 or 0) - c.selK) * math.min(1, (app.dt or .016) * 11)
        local sk = smooth(c.selK)
        local lift = 34 * sk
        -- movimiento en reposo: cada carta flota arriba y abajo y se ladea un poco, con desfase
        local idle = app.data.options.motion and smooth((t - (i - 1) * .07 - .55) / .4) or 0
        local bob = idle * math.sin(app.t * 1.25 + i * .9) * 5
        local sway = idle * math.sin(app.t * .85 + i * 1.7) * .02
        local x = lerp(sx, tx, kb) + math.sin(a) * lift
        local y = lerp(sy, ty, kb) - math.sin(k * math.pi) * 50 - math.cos(a) * lift + bob
        local w = lerp(sw, cw, kb) * (1 + .08 * sk)
        local rot = a * kb + (1 - k) * .12 + sway
        local alpha = o.skipped and not c.vt and clamp(k * 3, 0, 1) or 1
        pose[#pose+1] = {i=i, c=c, rc=rc, x=x, y=y, w=w, rot=rot, a=a, k=k, sk=sk, sel=sel, alpha=alpha, raw=raw}
    end
    -- primero los rayos de todas las especiales (así nunca pintan encima de otra carta)
    for _, q in ipairs(pose) do
        local lvl = level(q.c)
        if lvl >= 2 and q.k >= .5 then
            local lk = (t - (q.i - 1) * .07 - .4) / .6          -- destello al aterrizar en el abanico
            Pf.rays(q.x, q.y, q.w * 1.25, {prog=(lk >= 0 and lk < 1) and lk or nil,
                power=RAY_FAN[lvl] * (.6 + .4 * q.sk) * q.alpha * smooth((q.k - .5) * 2) * (app.data.options.particles and 1 or .6),
                color=q.rc, irid=(q.c.foil or q.c.full) and 1 or (lvl >= 4 and .5 or 0), cnt=lvl >= 4 and 14 or 10,
                seed=q.i * 4.7, t=app.t, still=not motion})
        end
    end
    for _, q in ipairs(pose) do
        local c, x, y, w, rot, a, k, sk = q.c, q.x, q.y, q.w, q.rot, q.a, q.k, q.sk
        -- aureola suave de las especiales (más viva en la seleccionada)
        local aura, under = false, nil
        if level(c) >= 2 and k >= .5 then
            under = cardAura(app, c, w, AURA_POWER[level(c)] * (.45 + .35 * sk) * q.alpha * smooth((k - .5) * 2), nil)
            aura = under ~= nil and Au.available()
        end
        V.card(c.id, false, x, y, w, {rot=rot, foil=c.foil and true or false, foilStyle=c.foilStyle, full=c.full and true or false,
            glow=(q.sel and not aura) and q.rc or nil, glowPulse=.6, alpha=q.alpha, shadow=(level(c) < 2) and nil or false, under=under})
        c.box = V.lastBox
        if k >= 1 and c.new then
            T.newTag(x + math.sin(a) * w * .7, y - math.cos(a) * w * .7 - 26)
        end
    end
    local sc = o.cards[o.sel]
    if sc and settled then
        local card = C.byId[sc.id]
        local rc = C.rarities[card.rarity].color
        if not card.black then T.text(C.rarities[card.rarity].name, 0, 482, "display", 22, rc, T.W, "center") end
        if sc.new then T.text("Nueva en tu álbum", 0, 514, "ui", 17, T.gold, T.W, "center")
        else T.text("Repetida · +" .. sc.gold .. " oro", 0, 514, "ui", 17, T.muted, T.W, "center") end
        if sc.foil and sc.foilStyle then FF.plate(sc.foilStyle, T.W / 2, 542, 1, {size = 16}) end
        V.keywordHelp(sc.id, 40, 170, 230, nil, 600)
    end
    local nNew, gold = 0, 0
    for _, c in ipairs(o.cards) do if c.new then nNew = nNew + 1 else gold = gold + c.gold end end
    T.shadowText(pack.name, 0, 76, "display", 34, T.gold, T.W, "center")
    T.text(nNew .. " nuevas" .. (gold > 0 and (" · repetidas convertidas en " .. gold .. " oro") or ""), 0, 120, "ui", 18, T.paper, T.W, "center")
    local can = app.data.oro >= packPrice(pack)
    T.button(app, "op_again", "Abrir otro · " .. packPrice(pack), T.W / 2 - 390, 630, 250, 54, can and function()
        buyPack(app, pack, HOME_X, HOME_Y + 400)
    end or nil, {style="gold", icon="coin", size=18})
    T.button(app, "op_album", "Ver álbum", T.W / 2 - 125, 630, 250, 54, function() S.open = nil; app:go("album") end, {size=18, icon="book"})
    T.button(app, "op_back", "Seguir", T.W / 2 + 140, 630, 250, 54, function() S.open = nil end, {size=18, style="ghost"})
end

local function skipAll(app, o)
    for _, c in ipairs(o.cards) do c.shown, c.fp, c.fpT = true, 1, 1 end
    o.cur = #o.cards + 1
    o.stage, o.t0, o.skipped, o.sel = "summary", app.t, true, #o.cards
    o.gst, o.cd, o.endAt = nil, nil, nil
    FF.reset()
    app:play("whoosh", .6)
end

local function drawOpening(app)
    local o = S.open
    T.fill({.02, .01, .03}, .72)
    local st = o.stage
    local t = app.t - o.t0
    if st == "arrive" or st == "hold" then
        drawPackHold(app, o)
        local a = (o.hintT and app.t - o.hintT < 2) and 1 or 0
        T.shadowText("Arrastra para girar · Rasga un borde para abrir", 0, 632, "ui", 22, T.paper, T.W, "center")
        T.text(app.mobile and "Doble toque: dar la vuelta · Dos dedos: rotar" or "Doble clic o desliza rápido: dar la vuelta · Rueda: rotar",
            0, 664, "ui", 15, T.muted, T.W, "center")
        if a > 0 then T.shadowText("Sigue hasta el otro lado del borde", 0, 590, "ui", 20, T.gold, T.W, "center") end
    elseif st == "tear" then
        drawTear(app, o, t)
    elseif st == "cards" then
        drawCards(app, o)
        local c = o.cards[o.cur]
        if c then
            local hint
            if not c.shown then hint = "Toca la carta para girarla"
            elseif o.cur < #o.cards then hint = "Toca la carta para ver la siguiente"
            else hint = "Toca la carta para terminar" end
            T.text(hint, 0, 668, "ui", 17, T.muted, T.W, "center")
        end
    elseif st == "summary" then
        drawSummary(app, o)
    end
    if st ~= "summary" then
        T.button(app, "op_skip", "Saltar", 40, 650, 140, 44, function() skipAll(app, o) end, {style="ghost", size=16})
    end
end

-- Entrada ------------------------------------------------------------------------------
function S.wheelmoved(app, dx, dy)
    local o = S.open
    if o then
        if o.stage == "hold" then o.wzRest = o.wzRest - dy * 1.6 - dx * 1.6; return true end
        return true
    end
    if S.tab == "poker" and S.pk and not S.view then
        S.pk.target = (S.pk.target or 0) - (dy + dx) * 120
        return true
    end
    if S.tab == "packs" and S.pp and (S.pp.max or 0) > 0 then
        S.pp.target = (S.pp.target or 0) - (dy + dx) * 120
        return true
    end
end

function S.mousepressed(app, x, y, b)
    local o = S.open
    if o then
        if b ~= 1 then return nil end
        if o.stage == "hold" and not o.gst and app.t >= (o.twoUntil or 0) then
            local u, v = toLocal(o, x, y)
            if u and u >= -16 and u <= o.W + 16 and v >= -16 and v <= o.H + 16 then
                o.gst = {mode="pending", sx=x, sy=y, lx=x, ly=y, t0=app.t, u0=u, v0=v, pvx=0, pvy=0}
                return true
            end
        elseif o.stage == "cards" and not o.endAt and not o.cd and o.topRect then
            local r = o.topRect
            if T.inside(r[1] - 30, r[2] - 30, r[3] + 60, r[4] + 60, x, y) then
                o.cd = {x0=x, y0=y, t0=app.t, dx=0, dy=0, moved=false}
                return true
            end
        elseif o.stage == "summary" then
            local i = pickFan(o, x, y)
            if i then o.sel = i; return true end
        end
        return nil
    end
    if b == 1 and S.tab == "poker" and not S.view and S.pk and (S.pk.max or 0) > 0 then
        return U.hscrollPress(S.pk, x, y, 150, 585)
    end
    if b == 1 and S.tab == "packs" and S.pp and (S.pp.max or 0) > 0 then
        return U.hscrollPress(S.pp, x, y, 100, 545)
    end
end
function S.mousereleased(app, x, y, b)
    if b == 1 and S.pk and S.pk.drag then U.hscrollRelease(app, S.pk, x, y) end
    if b == 1 and S.pp and S.pp.drag then U.hscrollRelease(app, S.pp, x, y) end
end

function S.update(app, dt)
    X.update(S.fx, dt)
    FF.update(app)
    local o = S.open
    if not o then return end
    local t = app.t - o.t0
    if o.stage == "arrive" then
        local k = ease(t / .7)
        o.px = o.fromX + (HOME_X - o.fromX) * k
        o.py = o.fromY + (HOME_Y - o.fromY) * k - math.sin(k * math.pi) * 60
        o.sc = lerp(.62, PACK_SC, k)
        if t >= .7 then o.stage = "hold"; o.t0 = app.t; o.px, o.py, o.sc = HOME_X, HOME_Y, PACK_SC end
    end
    if o.stage == "arrive" or o.stage == "hold" then
        pollTouches(app, o, dt)
        updateGesture(app, o, dt)
        local n = math.max(1, math.ceil(dt / .012))
        for _ = 1, n do stepPose(app, o, dt / n) end
    elseif o.stage == "tear" then
        updateTear(app, o, dt, t)
    elseif o.stage == "cards" then
        updateCards(app, o, dt)
    end
end

function S.keypressed(app, key)
    local o = S.open
    if not o then
        if S.online and key == "escape" then app:go(S.back or "online_shop"); return true end
        return
    end
    if key == "escape" and o.stage ~= "summary" then
        skipAll(app, o)
    elseif o.stage == "hold" then
        if key == "space" then flipPack(app, o, 1)
        elseif key == "return" then autoTear(app, o, 1)
        elseif key == "left" then o.wzRest = o.wzRest - 1.6
        elseif key == "right" then o.wzRest = o.wzRest + 1.6 end
    elseif o.stage == "cards" and (key == "space" or key == "return") then
        tapTop(app, o)
    elseif key == "escape" then
        S.open = nil
    end
    return true
end

function S.draw(app)
    -- el fondo acompaña el zoom de cámara de las cartas especiales, con menos amplitud (paralaje)
    local bz = (S.open and S.open.stage == "cards") and zoomOf(app, S.open) * .6 or 0
    if bz ~= 0 then
        g.push(); g.translate(640, 360); g.scale(1 + bz); g.translate(-640, -360)
    end
    B.draw(app, S.open and "opening" or "bazaar", .3)
    if bz ~= 0 then g.pop() end
    if not S.open then
        U.header(app, "El Bazar", nil, S.online and S.back or nil)
        local tw = T.font("display", 42):getWidth(require("idioma").tr("El Bazar"))
        local gx = math.max(290, 56 + tw + 26)
        T.icon("coin", gx, 64, 14, T.gold)
        T.text(require("ui.oro").str(app.data.oro) .. " oro", gx + 22, 48, "display", 24, T.gold)
        if S.tab ~= "poker" then S.tab = "packs" end
        T.button(app, "tab_packs", "Sobres", 520, 40, 140, 48, function() S.tab = "packs" end, {selected=S.tab == "packs", style=S.tab == "packs" and "normal" or "ghost", size=18})
        T.button(app, "tab_poker", "Barajas de póker", 670, 40, 210, 48, function() S.tab = "poker" end, {selected=S.tab == "poker", style=S.tab == "poker" and "normal" or "ghost", size=18})
        if S.online and S.back ~= "online_shop" then
            T.button(app, "tab_shop", "Ir a la Tienda", 900, 40, 190, 48, function() app:go("online_shop", {back = S.back}) end, {style="ghost", size=17, icon="bag"})
        end
        if S.tab == "packs" then drawPacks(app) else drawPokerDecks(app) end
    else
        drawOpening(app)
    end
    local ox, oy = X.offset(S.fx)
    g.push(); g.translate(ox, oy); X.draw(S.fx); g.pop()
    X.drawBanners(S.fx)
end

return S
