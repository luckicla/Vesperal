-- Tienda online (escena «online_shop»; el archivo se llama shop.lua y se registra con otro nombre para no pisar la
-- tienda de las expediciones, escena «shop»). Abre con app:go("online_shop", {tab = "home", back = "online_menu"}).
--
-- Horizontal y llamativa: carrusel de carteles grandes que se desplazan con suavidad (arrastrar, flechas, rueda o solos),
-- ofertas del día y de la semana con cuenta atrás, lotes y cosméticos de perfil (marcos, títulos, dorsos, emblemas y
-- fondos) con vista previa sobre tu propio perfil. Todo se compra con oro en el servidor (Shop.buy) y se equipa con
-- Shop.equip. Los sobres se abren en el Bazar (modo online). Solo arte que ya existe en game/art y, si está, el pack
-- de cosméticos de game/art/cosmeticos/ (ver online/cosmetics.lua): nada se dibuja por código.
local T = require("ui.theme")
local B = require("ui.backdrop")
local U = require("ui.common")
local X = require("ui.fx")
local C = require("data.cards")
local Auth = require("online.auth")
local UI = require("online.ui")
local Shop = require("online.shop")
local Cos = require("online.cosmetics")
local g = love.graphics
local S = {}

pcall(function() require("online.presence").registerScene("online_shop", "online", "En la tienda") end)

local PAD = 56                       -- margen lateral
local RIGHT = T.W - PAD              -- 1224
local TAB_Y = 100
local BW, BH, BY = 840, 280, 160     -- carteles
local STEP = BW + 28
local OFFER_W, OFFER_H = 378, 156    -- ficha de oferta
local CARD_W, CARD_H = 232, 480      -- ficha de cosmético
local BUNDLE_W, BUNDLE_H = 380, 500

local TABS = {
    {id = "home", label = "Destacados"},
    {id = "offers", label = "Ofertas"},
    {id = "frame", label = "Marcos", kind = "frame"},
    {id = "title", label = "Títulos", kind = "title"},
    {id = "card_back", label = "Dorsos", kind = "card_back"},
    {id = "emblem", label = "Emblemas", kind = "emblem"},
    {id = "background", label = "Fondos", kind = "background"},
    {id = "bundle", label = "Lotes", kind = "bundle"},
}
local TAB_BY_ID = {}
for _, tb in ipairs(TABS) do TAB_BY_ID[tb.id] = tb end

local BANNER_BG = {daily = "bazaar", weekly = "menu", bundle = "reward", pack = "opening", cosmetics = "album"}

local function ease(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end
local function motion(app) return app.data.options.motion ~= false end
local function now(app) return app.t end

-- Interpolación suave de un valor guardado por clave (hover, etc.)
local hv = {}
local function hover(app, key, on, speed)
    local v = hv[key] or 0
    v = v + ((on and 1 or 0) - v) * math.min(1, app.dt * (speed or 14))
    hv[key] = v
    return v
end

local function overRect(app, x, y, w, h)
    return T.inside(x, y, w, h, app.mx, app.my) and not app.blockHover and not app.modal
end

-- Recorta las zonas clicables añadidas desde el índice n al rectángulo [x0, x1] (lo que hay fuera del recorte no se pulsa).
local function clipHits(app, n, x0, x1)
    for i = #app.hits, n + 1, -1 do
        local h = app.hits[i]
        local a, b = math.max(h.x, x0), math.min(h.x + h.w, x1)
        if b <= a then table.remove(app.hits, i) else h.x, h.w = a, b - a end
    end
end

local function shortOf(id) return Cos.short(id) end

local function isCosmetic(kind) return Cos.DIR[kind] ~= nil or kind == "title" end

-- ---------------------------------------------------------------------------------------------
-- Piezas
-- ---------------------------------------------------------------------------------------------
local function containImage(img, x, y, w, h, a, rot)
    local iw, ih = img:getDimensions()
    local s = math.min(w / iw, h / ih)
    T.color({1,1,1}, a)
    g.draw(img, x + w / 2, y + h / 2, rot or 0, s, s, iw / 2, ih / 2)
end

local function itemName(it) return it and it.data and it.data.name or (it and shortOf(it.id)) or "" end

local function badge(x, y, pct, a, w)
    w = w or 54
    T.rrect(x, y, w, 22, 6, {.78,.18,.22}, a)
    T.rrect(x + .5, y + .5, w - 1, 21, 6, {1,.62,.50}, .45 * a, "line")
    T.text("-" .. pct .. "%", x, y + 2, "bold", 14, {1,.96,.9}, w, "center", a)
end

-- Precio de hoy con moneda; si hay descuento, el de antes tachado. Devuelve el ancho usado.
local function priceRow(it, x, y, size, a, color)
    local pt = tonumber(it.price_today) or tonumber(it.price) or 0
    local base = tonumber(it.price) or pt
    T.icon("coin", x + size * .5, y + size * .55, size * .5, T.gold, a)
    local s = tostring(pt)
    T.text(s, x + size + 4, y, "bold", size, color or T.gold, nil, nil, a)
    local used = size + 4 + T.width(s, "bold", size)
    if pt < base then
        local old = tostring(base)
        local osz = math.max(12, math.floor(size * .7))
        local ow = T.width(old, "ui", osz)
        local ox = x + used + 8
        T.text(old, ox, y + (size - osz) * .5, "ui", osz, T.faint, nil, nil, a)
        T.color(T.faint, a)
        g.rectangle("fill", ox, y + size * .5, ow, 1.5)
        used = used + 8 + ow
    end
    return used
end

-- Marco de ficha con borde del color de la rareza.
local function box(x, y, w, h, it, a)
    local col = it and Cos.rarityColor(it) or T.line
    T.rrect(x, y, w, h, 8, {.045,.03,.075}, a)
    T.rrect(x + .5, y + .5, w - 1, h - 1, 8, col, .55 * a, "line")
end

-- Vista previa de un objeto dentro de (x, y, w, h): sobre, baraja, marco sobre tu foto, título, dorso, emblema, fondo o lote.
local Thumb
function Thumb(app, it, x, y, w, h, a, nested)
    a = a or 1
    if not it then return end
    if not nested then box(x, y, w, h, it, a) end
    local k = it.kind
    local cx, cy = x + w / 2, y + h / 2
    local sh = shortOf(it.id)
    if k == "pack" then
        local img = T.image("art/sobres/" .. sh .. ".png")
        if img then containImage(img, x + 8, y + 8, w - 16, h - 16, a) end
    elseif k == "deck" or k == "poker_deck" then
        local img = T.image("art/barajas/" .. sh .. "_frente.png")
        if img then containImage(img, x + 6, y + 6, w - 12, h - 12, a) end
    elseif k == "frame" then
        local size = math.min(w, h) * .56
        Cos.avatar(app, cx - size / 2, cy - size / 2, size, it.id, a)
    elseif k == "title" then
        local name = itemName(it)
        local sz = w < 120 and 13 or 17
        local nb, lh = T.lines(name, "ui", sz, w - 28)
        if nb > 3 then sz = 12; nb, lh = T.lines(name, "ui", sz, w - 28) end
        local th = nb * lh
        T.rrect(x + 8, cy - th / 2 - 9, w - 16, th + 18, 6, {.10,.07,.16}, a)
        T.rrect(x + 8.5, cy - th / 2 - 8.5, w - 17, th + 17, 6, T.goldDk, .8 * a, "line")
        T.text(name, x + 14, cy - th / 2, "ui", sz, Cos.suitColor(it) or T.gold, w - 28, "center", a)
    elseif k == "card_back" then
        local cw = math.min(w * .7, (h - 20) * 5 / 7)
        Cos.cardBack(it.id, cx, cy, cw, a)
    elseif k == "emblem" then
        Cos.emblem(it.id, cx, cy, math.min(w, h) * .32, a)
    elseif k == "background" then
        local bw = w - 16
        local bh = bw * 9 / 16
        if bh > h - 16 then bh = h - 16; bw = bh * 16 / 9 end
        Cos.background(it.id, cx - bw / 2, cy - bh / 2, bw, bh, a)
        T.rrect(cx - bw / 2, cy - bh / 2, bw, bh, 0, T.goldDk, .8 * a, "line")
    elseif k == "bundle" and not nested then
        local list = {}
        for _, c in ipairs(it.contents or {}) do
            local ci = Shop.item(c.id)
            if ci then list[#list + 1] = ci end
        end
        local n = math.min(4, #list)
        local gap = 6
        local cw, ch = (w - 16 - gap) / 2, (h - 16 - gap) / 2
        for i = 1, n do
            local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
            Thumb(app, list[i], x + 8 + col * (cw + gap), y + 8 + row * (ch + gap), cw, ch, a, true)
        end
    end
end

-- Estado de un objeto para el jugador: "pack" | "owned" | "equipped" | "buy"
local function stateOf(it)
    if it.kind == "pack" then return "pack" end
    if it.owned then
        if isCosmetic(it.kind) and Shop.mine()[it.kind] == it.id then return "equipped" end
        return "owned"
    end
    return "buy"
end

local function toast(app, text, color)
    app:notify(text, color or T.gold)
end

local function equip(app, kind, id)
    Shop.equip(app, kind, id, function(ok, err)
        if ok then
            app:play("chord")
            local it = id and Shop.item(id)
            toast(app, id and ("Equipado: " .. itemName(it)) or "Quitado.", T.gold)
        else
            toast(app, (Shop.errorText(err)), T.red)
            app:play("error")
        end
    end)
end

-- Ventana de «¡Es tuyo!» con su animación (usa el modal del juego para bloquear lo de detrás).
local function reveal(app, it)
    local t0 = app.t
    local kind = it.kind
    local cosmetic = isCosmetic(kind)
    local function close() app.modal = nil end
    app:play("rare")
    app.pulseTime = app.t
    X.burst(S.fx, T.W / 2, 330, T.gold, 70, 340, 1.2, 6)
    X.confetti(S.fx, 30, T.W / 2 - 180, T.W / 2 + 180, 150)
    app.modal = {
        outside = close,
        draw = function()
            local k = motion(app) and ease((app.t - t0) / .45) or 1
            T.fill({.02,.01,.03}, .72 * k)
            local old = T.gAlpha
            T.gAlpha = old * k
            local w, h = 480, 440
            local px, py = (T.W - w) / 2, math.floor((T.H - h) / 2) + (1 - k) * 26
            T.panel(px, py, w, h, {gold = true})
            T.text("¡Es tuyo!", px, py + 22, "display", 34, T.gold, w, "center")
            T.glow(T.W / 2, py + 170, 130 + 10 * math.sin(app.t * 3), T.gold, .35)
            Thumb(app, it, T.W / 2 - 110, py + 74, 220, 192, 1)
            local name = itemName(it)
            local nb, lh = T.lines(name, "ui", 22, w - 60)
            T.text(name, px + 30, py + 280, "ui", 22, T.paper, w - 60, "center")
            local col, rname = Cos.rarityColor(it)
            T.text(rname, px + 30, py + 284 + nb * lh, "ui", 14, col, w - 60, "center")
            local by = py + h - 74
            if cosmetic then
                local bw = (w - 60 - 12) / 2
                T.button(app, "rv_equip", "Equipar ahora", px + 30, by, bw, 52, function()
                    close(); equip(app, kind, it.id)
                end, {style = "gold", size = 18})
                T.button(app, "rv_ok", "Seguir", px + 30 + bw + 12, by, bw, 52, close, {style = "ghost", size = 18})
            else
                T.button(app, "rv_ok", "Seguir", px + 120, by, w - 240, 52, close, {style = "gold", size = 18})
            end
            T.gAlpha = old
            X.draw(S.fx)
        end,
    }
end

local function doBuy(app, it)
    Shop.buy(app, it, function(ok, res)
        if ok then
            local obj = Shop.item(it.id) or it
            reveal(app, obj)
        else
            toast(app, (Shop.errorText(res)), T.red)
            app:play("error")
        end
    end)
end

local function confirm(app, it)
    local pt = tonumber(it.price_today) or tonumber(it.price) or 0
    if app.data.oro < pt then toast(app, "No tienes oro suficiente.", T.red); app:play("error"); return end
    app:confirmBuy(itemName(it), pt .. " oro", function() doBuy(app, it) end)
end

-- Botón principal de una ficha según el estado.
local function actionButton(app, it, id, x, y, w, h, size)
    local st = stateOf(it)
    size = size or 16
    if st == "pack" then
        T.button(app, id, "Ir al Bazar", x, y, w, h, function()
            app:go("bazaar", {online = true, back = "online_shop", tab = "packs"})
        end, {style = "normal", size = size})
    elseif st == "equipped" then
        T.button(app, id, "Quitar", x, y, w, h, function() equip(app, it.kind, nil) end, {style = "ghost", size = size})
    elseif st == "owned" then
        if isCosmetic(it.kind) then
            T.button(app, id, "Equipar", x, y, w, h, function() equip(app, it.kind, it.id) end, {style = "gold", size = size})
        else
            T.button(app, id, "Ya es tuya", x, y, w, h, nil, {style = "ghost", size = size})
        end
    else
        local pt = tonumber(it.price_today) or tonumber(it.price) or 0
        local can = app.data.oro >= pt
        T.button(app, id, "Comprar", x, y, w, h, can and function() confirm(app, it) end or nil,
            {style = can and "gold" or "normal", size = size})
    end
end

-- Etiqueta de tipo de objeto
local KIND_LABEL = {pack = "Sobre", deck = "Baraja", poker_deck = "Baraja de póker", frame = "Marco", title = "Título",
    card_back = "Dorso", emblem = "Emblema", background = "Fondo", bundle = "Lote"}

-- Ficha de oferta (del día / de la semana): vista previa, nombre, tipo, precio con descuento y botón.
local function offerCard(app, it, x, y, w, h, id)
    local over = overRect(app, x, y, w, h)
    local lift = -hover(app, id, over, 12) * 3
    y = y + lift
    T.panel(x, y, w, h, {r = 10, gold = over})
    local tw = math.min(120, math.floor((h - 28) * .8))
    Thumb(app, it, x + 14, y + 14, tw, h - 28, 1)
    local tx = x + 14 + tw + 16
    local cw = x + w - 14 - tx
    local name = itemName(it)
    local nb, lh = T.lines(name, "ui", 19, cw)
    if nb > 2 then nb = 2 end
    T.text(name, tx, y + 12, "ui", 19, T.paper, cw)
    T.text(KIND_LABEL[it.kind] or "", tx, y + 12 + 2 * lh + 2, "ui", 13, T.muted, cw)
    local py = y + h - 14 - 32 - 8 - 24
    local used = priceRow(it, tx, py, 20, 1)
    local pct = tonumber(it.percent) or 0
    if pct > 0 and tx + used + 8 + 54 <= x + w - 14 then badge(x + w - 14 - 54, py + 1, pct, 1) end
    actionButton(app, it, id .. "_b", tx, y + h - 14 - 32, cw, 32, 15)
end

-- ---------------------------------------------------------------------------------------------
-- Carteles
-- ---------------------------------------------------------------------------------------------
local function buildBanners()
    local out = {}
    local data = Shop.data or {}
    for _, b in ipairs(data.banners or {}) do
        local kind = b.kind
        local target = b.target and Shop.item(b.target)
        local ok = true
        if kind == "bundle" or kind == "pack" then ok = target ~= nil end
        if kind == "daily" then ok = #Shop.offers("daily") > 0 end
        if kind == "weekly" then ok = #Shop.offers("weekly") > 0 end
        if ok then out[#out + 1] = {kind = kind, target = target, ends = b.ends_at} end
    end
    if #out == 0 and Shop.data then out[1] = {kind = "cosmetics"} end
    return out
end

local function maxPercent(list)
    local m = 0
    for _, it in ipairs(list) do m = math.max(m, tonumber(it.percent) or 0) end
    return m
end

local function bannerInfo(b)
    local d = Shop.data or {}
    if b.kind == "daily" then
        return {kicker = "Solo hoy", title = "Ofertas del día", ends = d.daily_ends, cta = "Ver ofertas",
            sub = "Descuentos en sobres, barajas y cosméticos de perfil. Cambian cada día."}
    elseif b.kind == "weekly" then
        return {kicker = "Esta semana", title = "Ofertas de la semana", ends = d.weekly_ends, cta = "Ver ofertas",
            sub = "Barajas y cosméticos rebajados hasta el domingo."}
    elseif b.kind == "bundle" and b.target then
        return {kicker = "Lote destacado", title = itemName(b.target), sub = b.target.data and b.target.data.text or "",
            ends = b.ends or d.weekly_ends, cta = "Ver el lote", price = b.target}
    elseif b.kind == "pack" and b.target then
        return {kicker = "Sobre del día", title = itemName(b.target), sub = b.target.data and b.target.data.text or "",
            ends = b.ends or d.daily_ends, cta = "Ir al Bazar", price = b.target}
    end
    return {kicker = "Tu perfil", title = "Cosméticos de perfil", cta = "Ver cosméticos",
        sub = "Marcos, títulos, dorsos, emblemas y fondos para que te reconozcan en la mesa."}
end

local function bannerAction(app, b)
    if b.kind == "daily" or b.kind == "weekly" then S.setTab(app, "offers")
    elseif b.kind == "bundle" then
        S.setTab(app, "bundle")
        if b.target then S.sel.bundle = b.target.id end
    elseif b.kind == "pack" then app:go("bazaar", {online = true, back = "online_shop", tab = "packs"})
    else S.setTab(app, "frame") end
end

local function bannerArt(app, b, x, y, w, h, a)
    -- zona del arte: la parte derecha del cartel
    local ax, aw = x + w - 366, 346
    if b.kind == "pack" and b.target then
        local img = T.image("art/sobres/" .. shortOf(b.target.id) .. ".png")
        local cx, cy = ax + aw / 2 - 40, y + h / 2
        T.glow(cx, cy, 170, T.gold, .45 * a)
        if img then containImage(img, cx - 90, y + 12, 180, h - 24, a, -.07) end
        local pct = tonumber(b.target.percent) or 0
        if pct > 0 then badge(ax + aw - 70, y + 24, pct, a, 62) end
    elseif b.kind == "daily" or b.kind == "weekly" then
        local list = Shop.offers(b.kind)
        local n = math.min(3, #list)
        local cw, gap = 104, 12
        local total = n * cw + (n - 1) * gap
        local sx = ax + (aw - total) / 2
        for i = 1, n do
            local it = list[i]
            local cx = sx + (i - 1) * (cw + gap)
            Thumb(app, it, cx, y + 26, cw, 150, a)
            local pct = tonumber(it.percent) or 0
            if pct > 0 then badge(cx + (cw - 54) / 2, y + 186, pct, a) end
            local pt = tostring(tonumber(it.price_today) or tonumber(it.price) or 0)
            local pw = 18 + 4 + T.width(pt, "bold", 16)
            T.icon("coin", cx + (cw - pw) / 2 + 9, y + 222 + 9, 8, T.gold, a)
            T.text(pt, cx + (cw - pw) / 2 + 22, y + 222, "bold", 16, T.gold, nil, nil, a)
        end
    elseif b.kind == "bundle" and b.target then
        local list = {}
        for _, c in ipairs(b.target.contents or {}) do
            local ci = Shop.item(c.id)
            if ci then list[#list + 1] = ci end
        end
        local cw, gap = 104, 12
        for i = 1, math.min(5, #list) do
            local row = i <= 3 and 0 or 1
            local inRow = row == 0 and math.min(3, #list) or (math.min(5, #list) - 3)
            local idx = row == 0 and i or (i - 3)
            local total = inRow * cw + (inRow - 1) * gap
            local cx = ax + (aw - total) / 2 + (idx - 1) * (cw + gap)
            Thumb(app, list[i], cx, y + 22 + row * (cw + gap + 8), cw, cw, a)
        end
    else
        local eq = Shop.mine()
        Cos.profileCard(app, ax, y + 44, aw, 192, eq, Auth.username(), Shop.item, a)
    end
end

local function drawBanner(app, b, x, y, focus, center)
    local info = bannerInfo(b)
    local a = .5 + .5 * focus
    local old = T.gAlpha
    T.gAlpha = old * a
    -- borde y fondo (ilustración del juego recortada al cartel)
    T.rrect(x - 3, y - 3, BW + 6, BH + 6, 10, center and T.goldDk or {.30,.24,.38}, 1)
    local bg = T.image("art/fondos/" .. (BANNER_BG[b.kind] or "bazaar") .. ".png")
    local o1, o2, o3, o4 = Cos.clip(math.max(x, PAD), y, math.min(x + BW, RIGHT) - math.max(x, PAD), BH)
    if bg then T.drawCover(bg, x, y, BW, BH, 1) else T.rrect(x, y, BW, BH, 0, {.07,.05,.11}, 1) end
    -- velo a la izquierda para que se lea el texto
    for i = 0, 19 do
        T.color({.03,.02,.06}, .86 * (1 - i / 20) ^ 1.25)
        g.rectangle("fill", x + i * 26, y, 26, BH)
    end
    T.vgrad(x, y, BW, 46, {0,0,0}, .35)
    Cos.unclip(o1, o2, o3, o4)
    if center then
        g.setLineWidth(2)
        T.rrect(x + 5, y + 5, BW - 10, BH - 10, 8, T.gold, .35, "line")
        g.setLineWidth(1)
    end
    -- texto
    local tx, tw = x + 36, 420
    T.spaced(info.kicker, tx, y + 22, "ui", 14, T.gold, tw, "left", .3)
    local size = 34
    local nb, lh = T.lines(info.title, "display", size, tw)
    if nb > 2 then size = 28; nb, lh = T.lines(info.title, "display", size, tw) end
    nb = math.min(nb, 2)
    T.text(info.title, tx, y + 44, "display", size, T.paper, tw)
    local sy = y + 44 + nb * lh + 6
    if info.sub and info.sub ~= "" then T.text(info.sub, tx, sy, "ui", 16, T.paper, tw, nil, .9) end
    -- cuenta atrás y precio
    if info.ends then
        local lbl = "Termina en"
        T.text(lbl, tx, y + 168, "ui", 14, T.muted)
        T.text(Shop.formatLeft(Shop.secondsLeft(info.ends)), tx + T.width(lbl, "ui", 14) + 10, y + 166, "bold", 18, T.gold)
    end
    if info.price then
        local used = priceRow(info.price, tx, y + 190, 22, 1)
        local pct = tonumber(info.price.percent) or 0
        if pct > 0 then badge(tx + used + 14, y + 192, pct, 1) end
    end
    bannerArt(app, b, x, y, BW, BH, 1)
    T.gAlpha = old
end

local function setTab(app, id)
    if S.tab == id then return end
    S.tab = id
    S.tabT0 = app.t
    S.hovered = nil
end
S.setTab = setTab

local function drawCarousel(app)
    local list = S.banners
    local n = #list
    if n == 0 then return end
    -- movimiento
    if S.drag then
        if love.mouse.isDown(1) then
            local dx = app.mx - S.drag.x0
            if math.abs(dx) > 8 then S.drag.moved = true end
            if S.drag.moved then S.pos = S.drag.pos0 - dx / STEP end
        end
    elseif motion(app) then
        S.pos = S.pos + (S.cur - S.pos) * math.min(1, app.dt * 7)
    else
        S.pos = S.cur
    end
    local order = {}
    for i = 0, n - 1 do
        local off = ((i - S.pos + n / 2) % n) - n / 2
        order[#order + 1] = {i = i, off = off}
    end
    -- los lejanos primero, el centro encima
    table.sort(order, function(p, q) return math.abs(p.off) > math.abs(q.off) end)
    local centerIdx = ((math.floor(S.pos + .5)) % n)
    for _, o in ipairs(order) do
        local x = T.W / 2 + o.off * STEP - BW / 2
        if x + BW > PAD - 4 and x < RIGHT + 4 then
            local focus = math.max(0, 1 - math.abs(o.off))
            drawBanner(app, list[o.i + 1], x, BY, focus, o.i == centerIdx)
            local vx0, vx1 = math.max(x, PAD), math.min(x + BW, RIGHT)
            local isCenter = o.i == centerIdx
            local b = list[o.i + 1]
            T.hit(app, vx0, BY, vx1 - vx0, BH, function()
                if isCenter then bannerAction(app, b) else S.cur = math.floor(S.pos + .5) + math.floor(o.off + (o.off >= 0 and .5 or -.5)); S.auto = 0 end
            end)
            if isCenter then
                -- botón del cartel (encima de la zona clicable del cartel)
                local info = bannerInfo(b)
                local n0 = #app.hits
                T.button(app, "bn_cta", info.cta, x + 36, BY + BH - 54, 210, 42, function() bannerAction(app, b) end,
                    {style = "gold", size = 17, pulse = true})
                clipHits(app, n0, PAD, RIGHT)
            end
        end
    end
    -- flechas y puntos
    local cy = BY + BH + 18
    local dots = n
    local dw = dots * 22
    local dx0 = T.W / 2 - dw / 2
    T.button(app, "bn_prev", "<", T.W / 2 - dw / 2 - 66, cy - 17, 48, 34, function() S.cur = math.floor(S.pos + .5) - 1; S.auto = 0 end, {style = "ghost", size = 18})
    T.button(app, "bn_next", ">", T.W / 2 + dw / 2 + 18, cy - 17, 48, 34, function() S.cur = math.floor(S.pos + .5) + 1; S.auto = 0 end, {style = "ghost", size = 18})
    for i = 0, n - 1 do
        local on = i == centerIdx
        local k = hover(app, "dot" .. i, on, 10)
        local w = 10 + 12 * k
        local x = dx0 + i * 22 + 11 - w / 2
        T.rrect(x, cy - 4, w, 8, 4, T.mix(T.faint, T.gold, k), .5 + .5 * k)
        T.hit(app, dx0 + i * 22, cy - 11, 22, 22, function()
            S.cur = math.floor(S.pos + .5) + (((i - centerIdx + n / 2) % n) - n / 2); S.auto = 0
        end)
    end
end

-- ---------------------------------------------------------------------------------------------
-- Pestañas
-- ---------------------------------------------------------------------------------------------
local function drawTabs(app)
    local x = PAD
    for _, tb in ipairs(TABS) do
        local w = T.width(tb.label, "ui", 16) + 34
        local sel = S.tab == tb.id
        T.button(app, "tab_" .. tb.id, tb.label, x, TAB_Y, w, 40, function() setTab(app, tb.id) end,
            {selected = sel, style = sel and "normal" or "ghost", size = 16})
        x = x + w + 8
    end
end

local function sectionHeader(app, label, ends, y)
    T.text(label, PAD, y, "display", 24, T.gold)
    if ends then
        local lbl = "Cambian en"
        local ts = Shop.formatLeft(Shop.secondsLeft(ends))
        local tw = T.width(ts, "bold", 20)
        local lw = T.width(lbl, "ui", 15)
        T.text(ts, RIGHT - tw, y + 4, "bold", 20, T.gold)
        T.text(lbl, RIGHT - tw - 10 - lw, y + 7, "ui", 15, T.muted)
    end
end

local function drawHome(app)
    drawCarousel(app)
    local y0 = BY + BH + 56
    sectionHeader(app, "Ofertas del día", Shop.data.daily_ends, y0)
    local list = Shop.offers("daily")
    local gap = (RIGHT - PAD - 3 * OFFER_W) / 2
    for i, it in ipairs(list) do
        if i > 3 then break end
        offerCard(app, it, PAD + (i - 1) * (OFFER_W + gap), y0 + 34, OFFER_W, OFFER_H, "hd" .. i)
    end
end

local function drawOffers(app)
    local gap = (RIGHT - PAD - 3 * OFFER_W) / 2
    sectionHeader(app, "Ofertas del día", Shop.data.daily_ends, BY + 4)
    for i, it in ipairs(Shop.offers("daily")) do
        if i > 3 then break end
        offerCard(app, it, PAD + (i - 1) * (OFFER_W + gap), BY + 40, OFFER_W, OFFER_H, "od" .. i)
    end
    local y2 = BY + 40 + OFFER_H + 34
    sectionHeader(app, "Ofertas de la semana", Shop.data.weekly_ends, y2)
    for i, it in ipairs(Shop.offers("weekly")) do
        if i > 3 then break end
        offerCard(app, it, PAD + (i - 1) * (OFFER_W + gap), y2 + 36, OFFER_W, OFFER_H, "ow" .. i)
    end
    T.text("Las ofertas del día cambian a medianoche (hora del servidor) y las de la semana, cada lunes.",
        PAD, y2 + 36 + OFFER_H + 14, "ui", 14, T.muted, RIGHT - PAD)
end

-- Estantería horizontal: fichas con desplazamiento (rueda, arrastre o barra). drawItem(app, it, x, y, w, h, idx)
local function shelf(app, key, list, x0, x1, y, itemW, itemH, gap, drawItem)
    local sc = S.scroll[key]
    if not sc then sc = {x = 0, target = 0}; S.scroll[key] = sc end
    S.sc = sc
    S.shelfZone = {x0, y - 6, x1, y + itemH + 10}
    U.hscrollMove(app, sc)
    local content = #list * (itemW + gap) - gap
    local view = x1 - x0
    local off = U.hscroll(app, sc, content, view)
    local start = 0
    if content < view then start = 0 end
    local o1, o2, o3, o4 = Cos.clip(x0 - 4, y - 8, view + 8, itemH + 24)
    for i, it in ipairs(list) do
        local ix = x0 + (i - 1) * (itemW + gap) - off + start
        if ix + itemW > x0 - 4 and ix < x1 + 4 then
            local n0 = #app.hits
            drawItem(app, it, ix, y, itemW, itemH, i)
            clipHits(app, n0, x0, x1)
        end
    end
    Cos.unclip(o1, o2, o3, o4)
    if (sc.max or 0) > 0 then U.hscrollBar(app, sc, x0 + view / 2 - 150, y + itemH + 16, 300) end
end

local function rarityLine(it, x, y, w, a)
    local col, rname = Cos.rarityColor(it)
    T.text(rname, x, y, "ui", 13, col, w, nil, a)
    local kl = KIND_LABEL[it.kind] or ""
    T.text(kl, x, y, "ui", 13, T.muted, w, "right", a)
end

-- Ficha grande de un cosmético o baraja en la estantería.
local function cosmeticCard(app, it, x, y, w, h, idx)
    local over = overRect(app, x, y, w, h)
    local inView = T.inside(S.shelfZone[1], S.shelfZone[2], S.shelfZone[3] - S.shelfZone[1], S.shelfZone[4] - S.shelfZone[2], app.mx, app.my)
    over = over and inView
    local k = hover(app, "cc" .. it.id, over, 12)
    local selected = S.sel[S.tab] == it.id
    y = y - k * 4
    T.panel(x, y, w, h, {r = 10, gold = selected or over, border = selected and T.gold or nil})
    Thumb(app, it, x + 10, y + 10, w - 20, 220, 1)
    rarityLine(it, x + 14, y + 240, w - 28, 1)
    local name = itemName(it)
    local nb, lh = T.lines(name, "ui", 19, w - 28)
    T.text(name, x + 14, y + 262, "ui", 19, T.paper, w - 28)
    local text = it.data and it.data.text or ""
    if text ~= "" then T.text(text, x + 14, y + 262 + math.min(nb, 2) * lh + 6, "body", 14, T.muted, w - 28) end
    local st = stateOf(it)
    local by = y + h - 14 - 44
    -- la zona de la ficha se registra antes que el botón: el botón (que va encima) gana al pulsar
    T.hit(app, x, y, w, h, function() S.sel[S.tab] = it.id end)
    if st == "buy" then
        priceRow(it, x + 14, by - 34, 22, 1)
        local pct = tonumber(it.percent) or 0
        if pct > 0 then badge(x + w - 14 - 54, by - 33, pct, 1) end
    elseif st == "equipped" then
        T.text("Equipado", x + 14, by - 30, "ui", 17, T.green, w - 28)
    elseif st == "owned" then
        T.text("Tuyo", x + 14, by - 30, "ui", 17, T.green, w - 28)
    end
    actionButton(app, it, "cb" .. it.id, x + 14, by, w - 28, 44, 17)
    if over then S.hovered = it.id end
end

-- Cosméticos equipados con la vista previa aplicada.
local function previewEq(it)
    local eq = {}
    for k, v in pairs(Shop.mine()) do eq[k] = v end
    if it then
        if it.kind == "bundle" then
            for _, c in ipairs(it.contents or {}) do
                local kind = Cos.kindOf(c.id)
                if kind and Cos.DIR[kind] or kind == "title" then eq[kind] = c.id end
            end
        elseif isCosmetic(it.kind) then
            eq[it.kind] = it.id
        end
    end
    return eq
end

local SLOT_ORDER = {"frame", "title", "card_back", "emblem", "background"}

local function drawPreviewPanel(app, it)
    local x, y, w, h = PAD, BY, 330, 536
    T.panel(x, y, w, h, {gold = true})
    T.text("Vista previa", x + 20, y + 14, "display", 22, T.gold)
    local eq = previewEq(it)
    Cos.profileCard(app, x + 18, y + 56, w - 36, 160, eq, Auth.username(), Shop.item, 1)
    -- dorso de carta
    local cw = 100
    Cos.cardBack(eq.card_back, x + 18 + cw / 2 + 4, y + 232 + 72, cw, 1)
    local tx, tw = x + 18 + cw + 24, w - 36 - cw - 24
    if it then
        T.text(KIND_LABEL[it.kind] or "", tx, y + 236, "ui", 13, T.muted, tw)
        local name = itemName(it)
        local nb, lh = T.lines(name, "ui", 19, tw)
        T.text(name, tx, y + 254, "ui", 19, T.paper, tw)
        local col, rname = Cos.rarityColor(it)
        T.text(rname, tx, y + 254 + math.min(nb, 3) * lh + 4, "ui", 14, col, tw)
        local st = stateOf(it)
        local sy = y + 254 + math.min(nb, 3) * lh + 26
        if st == "equipped" then T.text("Equipado", tx, sy, "ui", 15, T.green, tw)
        elseif st == "owned" then T.text("Tuyo", tx, sy, "ui", 15, T.green, tw) end
    else
        T.text("Pulsa un objeto para verlo aplicado a tu perfil.", tx, y + 240, "ui", 15, T.muted, tw)
    end
    -- lo equipado ahora
    local ly = y + 392
    T.text("Equipado ahora", x + 20, ly, "ui", 14, T.gold, w - 40)
    local mine = Shop.mine()
    for i, kind in ipairs(SLOT_ORDER) do
        local ry = ly + 22 + (i - 1) * 22
        T.text(Cos.LABEL1[kind], x + 20, ry, "ui", 13, T.muted, 86)
        local id = mine[kind]
        if id then
            T.text(itemName(Shop.item(id)) ~= "" and itemName(Shop.item(id)) or shortOf(id), x + 110, ry, "ui", 14, T.paper, w - 130)
        else
            T.text("Nada", x + 110, ry, "ui", 14, T.faint, w - 130)
        end
    end
end

local function drawCategory(app, tb)
    local list = Shop.list(tb.kind)
    local it = S.hovered and Shop.item(S.hovered) or (S.sel[S.tab] and Shop.item(S.sel[S.tab])) or nil
    S.hovered = nil
    drawPreviewPanel(app, it)
    local x0, x1 = PAD + 330 + 20, RIGHT
    if #list == 0 then
        T.text("No hay objetos de este tipo ahora mismo.", x0, BY + 120, "ui", 18, T.muted, x1 - x0, "center")
        return
    end
    shelf(app, S.tab, list, x0, x1, BY + 4, CARD_W, CARD_H - 10, 16, cosmeticCard)
end

-- Ficha de lote: tu perfil con el lote puesto, contenido y precio.
local function bundleCard(app, it, x, y, w, h, idx)
    local over = overRect(app, x, y, w, h) and T.inside(S.shelfZone[1], S.shelfZone[2], S.shelfZone[3] - S.shelfZone[1], S.shelfZone[4] - S.shelfZone[2], app.mx, app.my)
    local k = hover(app, "bc" .. it.id, over, 12)
    y = y - k * 4
    T.panel(x, y, w, h, {r = 10, gold = over or S.sel.bundle == it.id})
    T.hit(app, x, y, w, h, function() S.sel.bundle = it.id end)
    T.text(itemName(it), x + 16, y + 12, "display", 22, T.gold, w - 32)
    local text = it.data and it.data.text or ""
    T.text(text, x + 16, y + 44, "ui", 14, T.muted, w - 32)
    Cos.profileCard(app, x + 16, y + 86, w - 32, 140, previewEq(it), Auth.username(), Shop.item, 1)
    -- contenido
    local ry = y + 238
    for i, c in ipairs(it.contents or {}) do
        local ci = Shop.item(c.id)
        local yy = ry + (i - 1) * 32
        T.text(Cos.LABEL1[Cos.kindOf(c.id)] or "", x + 16, yy + 4, "ui", 13, T.muted, 84)
        T.text(ci and itemName(ci) or shortOf(c.id), x + 104, yy + 3, "ui", 15, c.owned and T.faint or T.paper, w - 104 - 16 - 56)
        if c.owned then T.text("Tuyo", x + w - 16 - 56, yy + 4, "ui", 13, T.green, 56, "right")
        else T.text("Nuevo", x + w - 16 - 56, yy + 4, "ui", 13, T.gold, 56, "right") end
    end
    local py = y + h - 14 - 46 - 34
    if it.owned then
        T.text("Lote completo", x + 16, py + 4, "ui", 17, T.green, w - 32)
    else
        local used = priceRow(it, x + 16, py, 22, 1)
        local missing = false
        for _, c in ipairs(it.contents or {}) do if c.owned then missing = true end end
        if missing then T.text("Se descuenta lo que ya tienes", x + 16 + used + 12, py + 4, "ui", 12, T.muted, w - 32 - used - 12) end
    end
    local st = it.owned and "owned" or "buy"
    local pt = tonumber(it.price_today) or tonumber(it.price) or 0
    local can = app.data.oro >= pt
    if st == "owned" then
        T.button(app, "bb" .. it.id, "Lote completo", x + 16, y + h - 14 - 46, w - 32, 46, nil, {style = "ghost", size = 17})
    else
        T.button(app, "bb" .. it.id, "Comprar el lote", x + 16, y + h - 14 - 46, w - 32, 46, can and function() confirm(app, it) end or nil,
            {style = can and "gold" or "normal", size = 17})
    end
end

local function drawBundles(app)
    local list = Shop.list("bundle")
    if #list == 0 then
        T.text("No hay lotes ahora mismo.", PAD, BY + 120, "ui", 18, T.muted, RIGHT - PAD, "center")
        return
    end
    -- el lote destacado primero
    local feat = Shop.data and Shop.data.bundle
    table.sort(list, function(a, b)
        if (a.id == feat) ~= (b.id == feat) then return a.id == feat end
        return tostring(a.id) < tostring(b.id)
    end)
    shelf(app, "bundle", list, PAD, RIGHT, BY + 4, BUNDLE_W, BUNDLE_H, 14, bundleCard)
end

-- ---------------------------------------------------------------------------------------------
-- Escena
-- ---------------------------------------------------------------------------------------------
function S.enter(app, args)
    args = args or {}
    S.back = args.back or "online_menu"
    S.tab = TAB_BY_ID[args.tab or ""] and args.tab or "home"
    S.tabT0, S.t0 = app.t, app.t
    S.pos, S.cur, S.auto, S.drag = 0, 0, 0, nil
    S.scroll, S.sel, S.hovered = {}, {}, nil
    S.banners, S.bannersAt = {}, nil
    S.fx = X.new(app)
    S.reloadAt = nil
    Shop.load(true)
end

local function backTarget() return S.back or "online_menu" end

local function drawGate(app)
    local w, h = 560, 220
    local px, py = (T.W - w) / 2, 250
    T.panel(px, py, w, h, {gold = true})
    if not Auth.loggedIn() then
        T.text("Inicia sesión para entrar en la tienda.", px + 30, py + 40, "display", 26, T.gold, w - 60, "center")
        T.text("Tu oro y tus compras se guardan en tu cuenta.", px + 30, py + 110, "ui", 17, T.muted, w - 60, "center")
        T.button(app, "sh_login", "Iniciar sesión", px + 150, py + 150, w - 300, 48,
            function() app:go("login", {back = "online_shop"}) end, {style = "gold", size = 18})
    elseif Shop.state == "error" and not Shop.data then
        T.text("No se pudo abrir la tienda.", px + 30, py + 40, "display", 28, T.gold, w - 60, "center")
        T.text((Shop.errorText(Shop.err)), px + 30, py + 100, "ui", 17, T.muted, w - 60, "center")
        T.button(app, "sh_retry", "Reintentar", px + 150, py + 150, w - 300, 48,
            function() Shop.load(true) end, {style = "gold", size = 18})
    else
        local dots = string.rep(".", 1 + math.floor(app.t * 2.5) % 3)
        T.text("Cargando la tienda" .. dots, px + 30, py + 84, "display", 28, T.gold, w - 60, "center")
    end
end

function S.update(app, dt)
    X.update(S.fx, dt)
    if not Shop.data then return end
    -- carteles
    if S.bannersAt ~= Shop.loadedAt then
        S.banners = buildBanners()
        S.bannersAt = Shop.loadedAt
        if S.cur >= #S.banners and #S.banners > 0 then S.cur = S.cur % #S.banners; S.pos = S.cur end
    end
    if S.tab == "home" and #S.banners > 1 and not S.drag and not app.modal then
        local over = overRect(app, PAD, BY, RIGHT - PAD, BH)
        if not over then S.auto = S.auto + dt end
        if S.auto > 7 then S.auto = 0; S.cur = math.floor(S.pos + .5) + 1 end
    end
    -- las cuentas atrás llegan a cero: se vuelve a leer lo de hoy
    local left = Shop.secondsLeft(Shop.data.daily_ends)
    if left and left <= 0 and not S.reloadAt then S.reloadAt = app.t end
    if S.reloadAt and app.t - S.reloadAt > 2 then
        S.reloadAt = nil
        Shop.load(true)
    end
end

function S.draw(app)
    B.draw(app, "bazaar", .35)
    local k = motion(app) and ease((app.t - S.t0) / .45) or 1
    local old = T.gAlpha
    T.gAlpha = old * k
    U.header(app, "La Tienda", nil, backTarget())
    local tw = T.font("display", 42):getWidth(require("idioma").tr("La Tienda"))
    local gx = math.max(290, 56 + tw + 26)
    T.icon("coin", gx, 64, 14, T.gold)
    T.text(app.data.oro .. " oro", gx + 22, 48, "display", 24, T.gold)
    T.button(app, "sh_bazaar", "Bazar", 960, 38, 130, 42, function()
        app:go("bazaar", {online = true, back = "online_shop"})
    end, {style = "ghost", size = 17, icon = "bag"})
    if not (Shop.data and Auth.loggedIn()) then
        drawGate(app)
        T.gAlpha = old
        return
    end
    drawTabs(app)
    -- contenido con un pequeño fundido al cambiar de pestaña
    local tk = motion(app) and ease((app.t - S.tabT0) / .28) or 1
    T.gAlpha = old * k * tk
    g.push()
    g.translate(0, (1 - tk) * 14)
    if S.tab == "home" then drawHome(app)
    elseif S.tab == "offers" then drawOffers(app)
    elseif S.tab == "bundle" then drawBundles(app)
    else drawCategory(app, TAB_BY_ID[S.tab]) end
    g.pop()
    T.gAlpha = old
    if not app.modal then
        local ox, oy = X.offset(S.fx)
        g.push(); g.translate(ox, oy); X.draw(S.fx); g.pop()
    end
end

function S.keypressed(app, key)
    if key == "escape" then app:go(backTarget()); return true end
    if S.tab == "home" and #S.banners > 1 then
        if key == "left" then S.cur = math.floor(S.pos + .5) - 1; S.auto = 0; return true end
        if key == "right" then S.cur = math.floor(S.pos + .5) + 1; S.auto = 0; return true end
    end
end

function S.wheelmoved(app, dx, dy)
    if S.tab == "home" then
        if (S.wheelAt or -9) + .25 < app.t and #S.banners > 1 then
            S.wheelAt = app.t
            S.cur = math.floor(S.pos + .5) + ((dy + dx) < 0 and 1 or -1)
            S.auto = 0
        end
        return true
    end
    local sc = S.scroll and S.scroll[S.tab]
    if sc and (sc.max or 0) > 0 then
        sc.target = (sc.target or 0) - (dy + dx) * 120
        return true
    end
end

function S.mousepressed(app, x, y, b)
    if b ~= 1 then return nil end
    if S.tab == "home" and #S.banners > 1 and T.inside(PAD, BY, RIGHT - PAD, BH, x, y) then
        S.drag = {x0 = x, pos0 = S.pos, moved = false}
        return true
    end
    local sc = S.scroll and S.scroll[S.tab]
    if sc and (sc.max or 0) > 0 and S.shelfZone and S.tab ~= "home" and S.tab ~= "offers" then
        return U.hscrollPress(sc, x, y, S.shelfZone[2], S.shelfZone[4])
    end
end

function S.mousereleased(app, x, y, b)
    if b ~= 1 then return end
    local d = S.drag
    if d then
        S.drag = nil
        local dx = x - d.x0
        if d.moved then
            S.cur = math.floor(d.pos0 + .5) + (dx < -40 and 1 or dx > 40 and -1 or 0)
            S.auto = 0
        else
            app.clickHits(x, y)
        end
        return
    end
    local sc = S.scroll and S.scroll[S.tab]
    if sc and sc.drag then U.hscrollRelease(app, sc, x, y) end
end

return S
