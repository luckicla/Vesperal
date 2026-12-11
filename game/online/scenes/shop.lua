-- Tienda online (escena «online_shop»; el archivo se llama shop.lua y se registra con otro nombre para no pisar la
-- tienda de las expediciones, escena «shop»). Abre con app:go("online_shop", {tab = "featured", back = "menu", select = id}).
--
-- Una tira HORIZONTAL larga por secciones (Destacado, Ofertas del día y de la semana, Lotes, Temporada, Marcos, Títulos, Dorsos de
-- carta y de póker, Emblemas, Fondos, Placas, Entradas, Victorias y Frases) que se desplaza con la rueda (la vertical
-- vale), arrastrando, con las flechas y con los botones laterales, con inercia suave. Las cabeceras de sección se quedan pegadas al
-- borde izquierdo mientras su sección está a la vista. Pestañas y minimapa saltan a cada sección. Debajo, el panel de detalle enseña
-- el objeto que tocas (o el seleccionado) puesto en tu perfil, con su precio y la acción: comprar con confirmación y animación,
-- equipar o quitar. Los sobres NO se venden aquí: solo hay carteles que llevan al Bazar.
-- La Tienda es SOLO ESTÉTICA: nada de lo que se vende aquí da ventaja en la partida. Los mazos de duelo son de todos (gratis),
-- las barajas de póker (con efectos) se compran en el Bazar y los estilos de foil ya no se venden (cada copia foil tiene el
-- suyo). RETIRED: tipos que nunca se enseñan aquí aunque el servidor los mande (servidores viejos o datos en caché).
-- Todo se compra con oro en el servidor (Shop.buy) y se equipa con Shop.equip. Solo arte que ya existe en game/art y, si está, el
-- pack de cosméticos de game/art/cosmeticos/ (ver online/cosmetics.lua): nada se dibuja por código.
local T = require("ui.theme")
local Win = require("ui.ventana")
local B = require("ui.backdrop")
local U = require("ui.common")
local X = require("ui.fx")
local Auth = require("online.auth")
local UI = require("online.ui")
local I = require("online.i18n")
local Shop = require("online.shop")
local Cos = require("online.cosmetics")
local Cosfx = require("online.cosfx")
local Lang = require("idioma")
local g = love.graphics
local S = {}

pcall(function() require("online.presence").registerScene("online_shop", "online", "En la tienda") end)

-- ---------------------------------------------------------------------------------------------
-- Medidas (coordenadas virtuales 1280 x 720)
-- ---------------------------------------------------------------------------------------------
local PAD = 64                      -- inicio de la tira (los botones laterales viven en los márgenes)
local VW = 1152                     -- ancho visible de la tira
local RIGHT = PAD + VW              -- 1216
local TAB_Y, TAB_H = 96, 34
local HDR_Y = 140                   -- fila de cabeceras de sección
local ROW_Y, CH = 178, 280          -- tarjetas
local CLIP_Y0, CLIP_Y1 = 136, ROW_Y + CH + 8
local MAP_Y = ROW_Y + CH + 14       -- minimapa
local DOCK = {x = 56, y = 496, w = 1168, h = 216}
local GAP, SEC_GAP = 14, 46
local TALL_W = 176

-- Secciones, en el orden de la tira. kind = tipo del servidor; layout = forma de las tarjetas.
local SECS = {
    {id = "featured", label = "Destacado", tab = "Destacado", layout = "featured"},
    {id = "daily", label = "Ofertas del día", tab = "Hoy", layout = "tall", ends = "daily_ends", offers = "daily"},
    {id = "weekly", label = "Ofertas de la semana", tab = "Semana", layout = "tall", ends = "weekly_ends", offers = "weekly"},
    {id = "bundle", label = "Lotes", tab = "Lotes", layout = "bundle", kind = "bundle"},
    {id = "season", label = "Temporada", tab = "Temporada", layout = "bundle", kind = "bundle", season = true},
    {id = "frame", label = "Marcos", tab = "Marcos", layout = "tall", kind = "frame"},
    {id = "title", label = "Títulos", tab = "Títulos", layout = "rows", rows = 3, cw = 232, kind = "title", style = "title"},
    {id = "card_back", label = "Dorsos de carta", tab = "Dorsos", layout = "tall", kind = "card_back"},
    {id = "poker_back", label = "Dorsos de póker", tab = "Póker", layout = "tall", kind = "poker_back"},
    {id = "emblem", label = "Emblemas", tab = "Emblemas", layout = "rows", rows = 2, cw = 134, kind = "emblem", style = "emblem"},
    {id = "background", label = "Fondos de perfil", tab = "Fondos", layout = "rows", rows = 2, cw = 250, kind = "background", style = "wide"},
    {id = "nameplate", label = "Placas de nombre", tab = "Placas", layout = "rows", rows = 2, cw = 272, kind = "nameplate", style = "plate"},
    {id = "entry_fx", label = "Efectos de entrada", tab = "Entradas", layout = "tall", kind = "entry_fx"},
    {id = "win_fx", label = "Efectos de victoria", tab = "Victorias", layout = "tall", kind = "win_fx"},
    {id = "phrase", label = "Frases de sala", tab = "Frases", layout = "rows", rows = 2, cw = 262, kind = "phrase", style = "phrase"},
    {id = "bazaar", label = "Bazar", tab = "Bazar", layout = "bazaar"},
}
local RETIRED = {deck = true, poker_deck = true, foil_style = true}
S.RETIRED = RETIRED
local SEC_BY_ID = {}
for _, d in ipairs(SECS) do SEC_BY_ID[d.id] = d end
local OLD_TAB = {home = "featured", offers = "daily", bundle = "bundle"}

local KIND_LABEL = {pack = "Sobre", deck = "Mazo", poker_deck = "Baraja de póker", bundle = "Lote"}
local function kindLabel(kind) return Cos.LABEL1[kind] or KIND_LABEL[kind] or "" end
local SEASON_NAME = {invierno = "Invierno", primavera = "Primavera", verano = "Verano", otono = "Otoño"}
local SEASON_MONTHS = {invierno = "De diciembre a febrero", primavera = "De marzo a mayo", verano = "De junio a agosto", otono = "De septiembre a noviembre"}

-- ---------------------------------------------------------------------------------------------
-- Utilidades
-- ---------------------------------------------------------------------------------------------
local function ease(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end
local function motion(app) return app.data.options.motion ~= false end
local function tr(s) return require("idioma").tr(s) end
local function clamp(v, a, b) return math.max(a, math.min(b, v)) end

-- Interpolación suave de un valor guardado por clave (hover, etc.)
local hv = {}
local function hover(app, key, on, speed)
    local v = hv[key] or 0
    v = v + ((on and 1 or 0) - v) * math.min(1, app.dt * (speed or 14))
    hv[key] = v
    return v
end

-- Recorta las zonas clicables añadidas desde el índice n al rectángulo [x0, x1] (lo que hay fuera no se pulsa).
local function clipHits(app, n, x0, x1)
    for i = #app.hits, n + 1, -1 do
        local h = app.hits[i]
        local a, b = math.max(h.x, x0), math.min(h.x + h.w, x1)
        if b <= a then table.remove(app.hits, i) else h.x, h.w = a, b - a end
    end
end

local function inStrip(x, y) return x >= PAD and x <= RIGHT and y >= CLIP_Y0 and y <= CLIP_Y1 end

-- Quita el último carácter UTF-8
local function chop(s)
    s = s:sub(1, -2)
    while #s > 0 and s:byte(#s) >= 0x80 and s:byte(#s) < 0xC0 do s = s:sub(1, -2) end
    if #s > 0 and s:byte(#s) >= 0xC0 then s = s:sub(1, -2) end
    return s
end
-- Texto traducido que cabe en maxLines líneas de ancho w (se acorta con "..." si hace falta). Devuelve texto, nº de líneas.
local function fitText(s, kind, size, w, maxLines)
    s = tr(tostring(s or ""))
    local n = T.lines(s, kind, size, w)
    if n <= maxLines then return s, n end
    while #s > 1 do
        s = chop(s)
        local t = s .. "..."
        if T.lines(t, kind, size, w) <= maxLines then return t, maxLines end
    end
    return s, 1
end
-- Texto de una sola línea que cabe en w (reduce el cuerpo hasta minSize y luego acorta).
local function oneLine(s, kind, size, w, minSize)
    s = tr(tostring(s or ""))
    local sz = size
    while sz > (minSize or 11) and T.width(s, kind, sz) > w do sz = sz - 1 end
    if T.width(s, kind, sz) > w then
        while #s > 1 and T.width(s .. "...", kind, sz) > w do s = chop(s) end
        s = s .. "..."
    end
    return s, sz
end

local function itemName(it) return it and it.data and it.data.name or (it and Cos.short(it.id)) or "" end
local function priceOf(it) return tonumber(it.price_today) or tonumber(it.price) or 0 end
local function sumOf(it)   -- precio de catálogo de lo que lleva un lote
    local t = 0
    for _, c in ipairs(it.contents or {}) do
        local ci = Shop.item(c.id)
        t = t + (ci and tonumber(ci.price) or 0)
    end
    return t
end
local function containImage(img, x, y, w, h, a, rot)
    local iw, ih = img:getDimensions()
    local s = math.min(w / iw, h / ih)
    T.color({1,1,1}, a)
    g.draw(img, x + w / 2, y + h / 2, rot or 0, s, s, iw / 2, ih / 2)
end

local function badge(x, y, pct, a, w)
    w = w or 52
    T.rrect(x, y, w, 22, 6, {.78,.18,.22}, a)
    T.rrect(x + .5, y + .5, w - 1, 21, 6, {1,.62,.50}, .45 * a, "line")
    T.text("-" .. pct .. "%", x, y + 2, "bold", 14, {1,.96,.9}, w, "center", a)
end
local function chip(x, y, label, col, a, w)
    local sz = 12
    local lw = w or (T.width(label, "bold", sz) + 14)
    T.rrect(x, y, lw, 18, 5, {.05,.03,.09}, .86 * a)
    T.rrect(x + .5, y + .5, lw - 1, 17, 5, col, .8 * a, "line")
    T.text(label, x, y + 2, "bold", sz, col, lw, "center", a)
    return lw
end

-- Marca de una tarjeta (descuento, o «Nuevo» si no hay descuento), alineada a la derecha en rx. No se dibuja si no cabe en maxw.
local function markSlot(it, rx, y, a, maxw, mode)   -- mode: "discount" (solo descuento) o nil (descuento o «Nuevo»)
    local pct = tonumber(it.percent) or 0
    if pct > 0 and it.kind ~= "bundle" and not it.owned and Shop.available(it) then
        local w = 46
        if maxw and w > maxw then return end
        badge(rx - w, y - 2, pct, a, w)
    elseif mode ~= "discount" and Shop.isNew(it) then
        local label = tr("Nuevo")
        local w = T.width(label, "bold", 12) + 14
        if maxw and w > maxw then return end
        chip(rx - w, y, label, T.gold, a, w)
    end
end

-- Precio de hoy con moneda; si hay descuento, el de antes tachado. Devuelve el ancho usado.
local function priceRow(it, x, y, size, a, color)
    local pt = priceOf(it)
    local base = tonumber(it.price) or pt
    T.icon("coin", x + size * .5, y + size * .55, size * .5, T.gold, a)
    local s = tostring(pt)
    T.text(s, x + size + 4, y, "bold", size, color or T.gold, nil, nil, a)
    local used = size + 4 + T.width(s, "bold", size)
    if pt < base and it.kind ~= "bundle" then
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

-- ---------------------------------------------------------------------------------------------
-- Estado de un objeto
-- ---------------------------------------------------------------------------------------------
-- "pack" | "owned" | "equipped" | "locked" (no se vende ahora) | "buy"
local function stateOf(it)
    if it.kind == "pack" then return "pack" end
    if it.owned then
        if Cos.isCosmetic(it.kind) and Shop.mine()[it.kind] == it.id then return "equipped" end
        return "owned"
    end
    if not Shop.available(it) then return "locked" end
    return "buy"
end

local function toast(app, text, color) app:notify(text, color or T.gold) end

local function equip(app, kind, id)
    Shop.equip(app, kind, id, function(ok, err)
        if ok then
            app:play("chord")
            local it = id and Shop.item(id)
            if id then toast(app, I.tr("Equipado:") .. " " .. tr(itemName(it)), T.gold) else toast(app, I.tr("Quitado."), T.gold) end
            S.flash[id or ("k_" .. kind)] = app.t
        else
            toast(app, (Shop.errorText(err)), T.red)
            app:play("error")
        end
    end)
end

-- Cosméticos equipados con la vista previa aplicada.
local function previewEq(it)
    local eq = {}
    for k, v in pairs(Shop.mine()) do eq[k] = v end
    if it then
        if it.kind == "bundle" then
            for _, c in ipairs(it.contents or {}) do
                local kind = Cos.kindOf(c.id)
                if kind and Cos.isCosmetic(kind) then eq[kind] = c.id end
            end
        elseif Cos.isCosmetic(it.kind) then
            eq[it.kind] = it.id
        end
    end
    return eq
end

-- ---------------------------------------------------------------------------------------------
-- Vista previa de un objeto dentro de (x, y, w, h)
-- ---------------------------------------------------------------------------------------------
local function box(x, y, w, h, it, a)
    local col = it and it.data and it.data.rarity and Cos.rarityColor(it) or T.line
    T.rrect(x, y, w, h, 8, {.045,.03,.075}, a)
    T.rrect(x + .5, y + .5, w - 1, h - 1, 8, col, .55 * a, "line")
end

local Thumb
function Thumb(app, it, x, y, w, h, a, nested)
    a = a or 1
    if not it then return end
    if not nested then box(x, y, w, h, it, a) end
    local k = it.kind
    local cx, cy = x + w / 2, y + h / 2
    local sh = Cos.short(it.id)
    if k == "pack" then
        local img = T.image("art/sobres/" .. sh .. ".png")
        if img then containImage(img, x + 8, y + 8, w - 16, h - 16, a) end
    elseif k == "deck" or k == "poker_deck" then
        local img = T.image("art/barajas/" .. sh .. "_frente.png")
        if img then
            containImage(img, x + 6, y + 6, w - 12, h - 12, a)
            if k == "deck" then
                -- las cajas de los mazos de duelo traen una franja lisa para el rótulo (68 %-86 % de su altura): se escribe ahí
                -- el nombre del mazo, como en una caja de verdad (las de póker ya lo traen impreso)
                local iw, ih = img:getDimensions()
                local sc = math.min((w - 12) / iw, (h - 12) / ih)
                local dw, dh = iw * sc, ih * sc
                local dx, dy = x + w / 2 - dw / 2, y + h / 2 - dh / 2
                local by, bh = dy + dh * .68, dh * .18
                local sz = math.max(12, math.min(22, math.floor(bh * .36)))
                local nm, n = fitText(tr(itemName(it)), "bold", sz, dw * .86, 2)
                local lh = T.font("bold", sz):getHeight()
                local col = Cos.suitColor(it) or T.gold
                T.text(nm, dx + dw * .07, by + bh / 2 - n * lh / 2, "bold", sz, col, dw * .86, "center", a)
                local ds = it.data and (it.data.style or it.data.tag)
                if ds and bh > 34 then
                    local s2 = math.max(10, math.floor(sz * .5))
                    T.text(oneLine(Lang.tr(ds), "ui", s2, dw * .8, 9), dx + dw * .1, by + bh / 2 + sz * .5, "ui", s2, T.paper, dw * .8, "center", .85 * a)
                end
            end
        end
    elseif k == "frame" then
        local size = math.min(w, h) * .58
        if not Cos.avatar(app, cx - size / 2, cy - size / 2, size, it.id, a) and cy + size / 2 + 25 <= y + h then
            Cos.pendingChip(cx, cy + size / 2 + 5, w - 12, a)   -- marco sin PNG: se ve tu retrato y la etiqueta
        end
    elseif k == "title" then
        local nm, sz = oneLine(itemName(it), "ui", w < 120 and 13 or 17, w - 36, 11)
        T.rrect(x + 8, cy - 15, w - 16, 30, 6, {.10,.07,.16}, a)
        T.rrect(x + 8.5, cy - 14.5, w - 17, 29, 6, T.goldDk, .8 * a, "line")
        T.text(nm, x + 18, cy - sz * .62, "ui", sz, Cos.suitColor(it) or T.gold, w - 36, "center", a)
    elseif k == "phrase" then
        local txt, n = fitText("«" .. itemName(it) .. "»", "ui", 14, w - 28, 3)
        local lh = T.font("ui", 14):getHeight()
        T.text(txt, x + 14, cy - n * lh / 2, "ui", 14, T.paper, w - 28, "center", a)
    elseif k == "card_back" then
        local cw = math.min(w * .7, (h - 16) * 5 / 7)
        Cos.cardBack(it.id, cx, cy, cw, a)
        -- sin PNG propio se ve el dorso del juego: se marca para que no parezca que es ese
        if Cos.missing(it.id) then Cos.pendingChip(cx, cy + cw * 7 / 10 - 26, w - 8, a) end
    elseif k == "poker_back" then
        local cw = math.min(w * .7, (h - 16) * 7 / 10)
        Cos.pokerBack(it.id, cx, cy, cw, a)
        if Cos.missing(it.id) then Cos.pendingChip(cx, cy + cw * 5 / 7 - 26, w - 8, a) end
    elseif k == "emblem" then
        if not Cos.emblem(it.id, cx, cy, math.min(w, h) * .32, a) then
            Cos.placeholder("emblem", x + 6, y + 6, w - 12, h - 12, a, {box = false, name = false})
        end
    elseif k == "nameplate" then
        local ph = math.min(h - 16, (w - 16) / 4)
        if not Cos.nameplate(it.id, x + 8, cy - ph / 2, w - 16, ph, a,
            Cos.rarityColor(it), Auth.username() or "...", math.min(20, (w - 16) / 4 * .42)) and cy + ph / 2 + 24 <= y + h then
            Cos.pendingChip(cx, cy + ph / 2 + 4, w - 12, a)
        end
    elseif k == "entry_fx" or k == "win_fx" then
        local r = Cosfx.recipe(it.id)
        local col = r and r.color or T.gold
        T.glow(cx, cy, math.min(w, h) * .6, col, .32 * a)
        T.icon(r and r.icon or "star", cx, cy, math.min(w, h) * .2, nil, a)
        for i = 1, 6 do
            local an = app.t * .9 + i * math.pi / 3
            local rr = math.min(w, h) * (.30 + .04 * math.sin(app.t * 2 + i))
            T.star(cx + math.cos(an) * rr, cy + math.sin(an) * rr * .85, 3 + (i % 2) * 2, col, .75 * a)
        end
    elseif k == "background" then
        local bw = w - 16
        local bh = bw * 9 / 16
        if bh > h - 16 then bh = h - 16; bw = bh * 16 / 9 end
        Cos.background(it.id, cx - bw / 2, cy - bh / 2, bw, bh, a, nested and true or itemName(it))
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

-- ---------------------------------------------------------------------------------------------
-- Acciones: comprar con confirmación y animación, equipar, quitar, ir al Bazar
-- ---------------------------------------------------------------------------------------------
-- Ventana de «¡Es tuyo!» con su animación (usa el modal del juego para bloquear lo de detrás).
local function reveal(app, it)
    local t0 = app.t
    local kind = it.kind
    local cosmetic = Cos.isCosmetic(kind) or kind == "bundle"
    local function close() app.modal = nil end
    app:play("rare")
    app.pulseTime = app.t
    X.burst(S.fx, T.W / 2, 330, T.gold, 70, 340, 1.2, 6)
    X.confetti(S.fx, 30, T.W / 2 - 180, T.W / 2 + 180, 150)
    S.flash[it.id] = app.t
    local single = Cos.isCosmetic(kind)
    app.modal = {
        outside = close,
        draw = function()
            local k = 1   -- la apertura y el fundido los lleva la ventana (ui/ventana.lua)
            Win.dim(app, .72 * k)
            local old = T.gAlpha
            T.gAlpha = old * k
            local w, h = 480, 440
            local px, py = (T.W - w) / 2, math.floor((T.H - h) / 2) + (1 - k) * 26
            Win.begin(app, px, py, w, h)
            T.text("¡Es tuyo!", px, py + 22, "display", 34, T.gold, w, "center")
            T.glow(T.W / 2, py + 170, 130 + 10 * math.sin(app.t * 3), T.gold, .35)
            Thumb(app, it, T.W / 2 - 110, py + 74, 220, 192, 1)
            local name = fitText(itemName(it), "ui", 22, w - 60, 2)
            local nb, lh = T.lines(name, "ui", 22, w - 60)
            T.text(name, px + 30, py + 280, "ui", 22, T.paper, w - 60, "center")
            if it.data and it.data.rarity then
                local col, rname = Cos.rarityColor(it)
                T.text(rname, px + 30, py + 284 + nb * lh, "ui", 14, col, w - 60, "center")
            end
            local by = py + h - 74
            if single then
                local bw = (w - 60 - 12) / 2
                Win.button(app, "rv_equip", "Equipar ahora", px + 30, by, bw, 52, function()
                    close(); equip(app, kind, it.id)
                end, {style = "gold", size = 18})
                Win.button(app, "rv_ok", "Seguir", px + 30 + bw + 12, by, bw, 52, close, {style = "ghost", size = 18})
            else
                Win.button(app, "rv_ok", "Seguir", px + 120, by, w - 240, 52, close, {style = "gold", size = 18})
            end
            T.gAlpha = old
            X.draw(S.fx)
        end,
    }
end

local function doBuy(app, it)
    Shop.buy(app, it, function(ok, res)
        if ok then
            reveal(app, Shop.item(it.id) or it)
        else
            toast(app, (Shop.errorText(res)), T.red)
            app:play("error")
        end
    end)
end

local function confirm(app, it)
    local pt = priceOf(it)
    if app.data.oro < pt then toast(app, I.tr("No tienes oro suficiente."), T.red); app:play("error"); return end
    app:confirmBuy(tr(itemName(it)), pt .. " " .. tr("oro"), function() doBuy(app, it) end)
end

local function toBazaar(app) app:go("bazaar", {online = true, back = "online_shop", tab = "packs"}) end

-- Acción principal de un objeto: etiqueta, función (nil = desactivada) y estilo del botón.
local function primary(app, it)
    local st = stateOf(it)
    if st == "pack" then return "Ir al Bazar", function() toBazaar(app) end, "normal" end
    if st == "equipped" then return "Quitar", function() equip(app, it.kind, nil) end, "ghost" end
    if st == "owned" then
        if Cos.isCosmetic(it.kind) then return "Equipar", function() equip(app, it.kind, it.id) end, "gold" end
        if it.kind == "bundle" then return "Lote completo", nil, "ghost" end
        return "Ya la tienes", nil, "ghost"
    end
    if st == "locked" then return "Fuera de temporada", nil, "ghost" end
    local can = app.data.oro >= priceOf(it)
    return it.kind == "bundle" and "Comprar el lote" or "Comprar", can and function() confirm(app, it) end or nil, can and "gold" or "normal"
end

-- ---------------------------------------------------------------------------------------------
-- Diseño de la tira
-- ---------------------------------------------------------------------------------------------
local function isSeasonBundle(it) return it.data and it.data.season ~= nil end

-- ¿Se puede enseñar en la Tienda? (nada de los tipos retirados, ni lotes que lleven alguno)
local function sellable(it)
    if not it or RETIRED[it.kind] then return false end
    if it.kind == "bundle" then
        for _, c in ipairs(it.contents or {}) do if RETIRED[Cos.kindOf(c.id) or ""] then return false end end
        for _, id in ipairs(it.data and it.data.items or {}) do if RETIRED[Cos.kindOf(id) or ""] then return false end end
    end
    return true
end
S.sellable = sellable

local function sectionItems(def)
    if def.offers then
        local out = {}
        for _, it in ipairs(Shop.offers(def.offers)) do if sellable(it) then out[#out + 1] = it end end
        return out
    end
    if def.kind == "bundle" then
        local out = {}
        local feat = Shop.data and Shop.data.bundle
        local cur = Shop.seasonKey()
        for _, it in ipairs(Shop.list("bundle", true)) do
            if not sellable(it) then
            elseif def.season == isSeasonBundle(it) or (not def.season and not isSeasonBundle(it)) then out[#out + 1] = it end
        end
        table.sort(out, function(a, b)
            if def.season then
                local ca, cb = Shop.seasonOf(a) == cur, Shop.seasonOf(b) == cur
                if ca ~= cb then return ca end
            else
                if (a.id == feat) ~= (b.id == feat) then return a.id == feat end
            end
            if (a.price or 0) ~= (b.price or 0) then return (a.price or 0) < (b.price or 0) end
            return tostring(a.id) < tostring(b.id)
        end)
        return out
    end
    if def.kind and not RETIRED[def.kind] then return Shop.list(def.kind, true) end
    return {}
end

local function packOfTheDay()
    for _, it in ipairs(Shop.offers("daily")) do if it.kind == "pack" then return it end end
    return nil
end

-- Construye las celdas de una sección. Devuelve celdas (con x relativo a la sección) y el ancho.
local function layoutSection(def)
    local cells, w = {}, 0
    local function add(c) cells[#cells + 1] = c; w = math.max(w, c.x + c.w) end
    if def.layout == "featured" then
        local x = 0
        local feat = Shop.data and Shop.item(Shop.data.bundle or "")
        if feat and not sellable(feat) then feat = nil end
        if feat then add({it = feat, x = x, y = 0, w = 560, h = CH, style = "poster"}); x = x + 560 + GAP end
        for _, it in ipairs(Shop.featured()) do
            if sellable(it) then add({it = it, x = x, y = 0, w = TALL_W, h = CH, style = "tall", tag = "Destacado"}); x = x + TALL_W + GAP end
        end
        local pk = packOfTheDay()
        add({it = pk, x = x, y = 0, w = 330, h = CH, style = "bazaar", kicker = "Sobre del día"})
        return cells, w, #cells > 0
    elseif def.layout == "bazaar" then
        add({x = 0, y = 0, w = 460, h = CH, style = "bazaar", kicker = "En el Bazar", big = true})
        return cells, w, true
    end
    local items = sectionItems(def)
    if #items == 0 and not (def.offers == "daily" and packOfTheDay()) then return cells, 0, false end
    if def.layout == "tall" then
        local x = 0
        if def.offers == "daily" then
            local pk = packOfTheDay()
            if pk then add({it = pk, x = x, y = 0, w = 250, h = CH, style = "bazaar", kicker = "Sobre del día"}); x = x + 250 + GAP end
        end
        for _, it in ipairs(items) do
            if it.kind ~= "pack" then add({it = it, x = x, y = 0, w = TALL_W, h = CH, style = "tall"}); x = x + TALL_W + GAP end
        end
    elseif def.layout == "bundle" then
        for i, it in ipairs(items) do add({it = it, x = (i - 1) * (300 + GAP), y = 0, w = 300, h = CH, style = "bundle"}) end
    else   -- rows: columnas de varias filas
        local rows = def.rows
        local rh = (CH - (rows - 1) * GAP) / rows
        for i, it in ipairs(items) do
            local col, row = math.floor((i - 1) / rows), (i - 1) % rows
            add({it = it, x = col * (def.cw + GAP), y = row * (rh + GAP), w = def.cw, h = rh, style = def.style})
        end
    end
    return cells, w, #cells > 0
end

local function buildLayout()
    local secs, x = {}, 0
    for _, def in ipairs(SECS) do
        local cells, w, ok = layoutSection(def)
        if ok and #cells > 0 then
            for _, c in ipairs(cells) do c.ax = x + c.x end
            secs[#secs + 1] = {def = def, x = x, w = w, cells = cells}
            x = x + w + SEC_GAP
        end
    end
    S.secs = secs
    S.total = math.max(0, x - SEC_GAP + 44)   -- margen final: que el último cartel (y su borde) no quede bajo la flecha
    S.layoutAt = Shop.loadedAt
    -- pestañas
    S.tabs = {}
    for i, sec in ipairs(secs) do
        if sec.def.tab then S.tabs[#S.tabs + 1] = {label = sec.def.tab, sec = i, id = sec.def.id} end
    end
    S.pos = clamp(S.pos or 0, 0, math.max(0, S.total - VW))
    S.target = clamp(S.target or S.pos, 0, math.max(0, S.total - VW))
end

local function maxScroll() return math.max(0, (S.total or 0) - VW) end
local function setTarget(v) S.target = clamp(v, 0, maxScroll()) end
local function jumpSection(i)
    local sec = S.secs[i]
    if sec then setTarget(sec.x - 2) end
end
local function secIndexOf(id)
    for i, sec in ipairs(S.secs or {}) do if sec.def.id == id then return i end end
end
local function activeSection()
    local idx = 1
    for i, sec in ipairs(S.secs) do if sec.x <= S.pos + 70 then idx = i end end
    if S.pos >= maxScroll() - 2 and #S.secs > 1 then idx = #S.secs end
    return idx
end

-- ---------------------------------------------------------------------------------------------
-- Tarjetas
-- ---------------------------------------------------------------------------------------------
-- Prepara una tarjeta: zona clicable, hover, selección y brillo de compra. Devuelve over, selected, y (con elevación).
local function prep(app, c, x, y)
    local it = c.it
    local over = S.dragging == nil and inStrip(app.mx, app.my) and not app.blockHover and not app.modal
        and T.inside(x, y, c.w, c.h, app.mx, app.my)
    local k = hover(app, "c" .. it.id, over, 12)
    local sel = S.sel == it.id
    T.hit(app, x, y, c.w, c.h, function() S.sel = it.id; S.selAt = app.t end)
    if over then S.hovered = it.id end
    return over, sel, y - k * 3
end

local function flashOver(app, id, x, y, w, h)
    local t0 = S.flash[id]
    if not t0 then return end
    local k = (app.t - t0) / .9
    if k >= 1 then S.flash[id] = nil; return end
    local mode = g.getBlendMode()
    g.setBlendMode("add")
    T.rrect(x, y, w, h, 10, T.gold, .5 * (1 - k))
    g.setBlendMode(mode)
end

-- Estado de abajo de una tarjeta: precio (con descuento), «Tuyo», «Equipado» o fuera de temporada. Devuelve el ancho usado.
local function statusLine(it, x, y, w, size, a)
    local st = stateOf(it)
    if st == "equipped" then T.text("Equipado", x, y, "ui", size, T.green, w, nil, a)
    elseif st == "owned" then T.text("Tuyo", x, y, "ui", size, T.green, w, nil, a)
    elseif st == "locked" then
        local s = it.data and it.data.season
        T.text(s and SEASON_NAME[s] and "Fuera de temporada" or "No disponible", x, y, "ui", math.max(12, size - 3), T.muted, w, nil, a)
    else
        return priceRow(it, x, y, size, a)
    end
    return w
end

local function drawRarity(it, x, y, w, size, a, align)
    if it.data and it.data.rarity then
        local col, rname = Cos.rarityColor(it)
        T.text(rname, x, y, "ui", size, col, w, align or "left", a)
    elseif it.data and it.data.style then
        T.text(it.data.style, x, y, "ui", size, Cos.suitColor(it) or T.muted, w, align or "left", a)
    end
end

local function drawTall(app, c, x, y)
    local it = c.it
    local over, sel, yy = prep(app, c, x, y)
    local w, h = c.w, c.h
    T.panel(x, yy, w, h, {r = 10, gold = sel or over, border = sel and T.gold or nil})
    local dim = (stateOf(it) == "locked") and .55 or 1
    Thumb(app, it, x + 8, yy + 8, w - 16, 150, dim)
    local nm = fitText(itemName(it), "ui", 16, w - 20, 2)
    T.text(nm, x + 10, yy + 164, "ui", 16, T.paper, w - 20, nil, dim)
    -- línea de rareza: a la derecha «Nuevo»
    local rarityW = 0
    if it.data and it.data.rarity then
        local _, rname = Cos.rarityColor(it)
        rarityW = T.width(rname, "ui", 13)
    elseif it.data and it.data.style then
        rarityW = T.width(it.data.style, "ui", 13)
    end
    drawRarity(it, x + 10, yy + 206, w - 20, 13, dim)
    if Shop.isNew(it) then
        local label = tr("Nuevo")
        local cw = T.width(label, "bold", 12) + 14
        if rarityW + cw + 8 <= w - 20 then chip(x + w - 10 - cw, yy + 205, label, T.gold, dim, cw) end
    end
    -- línea de precio: a la derecha el descuento
    local used = statusLine(it, x + 10, yy + 240, w - 20, 18, dim)
    if stateOf(it) == "buy" then markSlot(it, x + w - 10, yy + 241, dim, w - 20 - used - 8, "discount") end
    flashOver(app, it.id, x, yy, w, h)
end

-- Fila de abajo de una tarjeta apaisada: estado/precio a la izquierda, rareza a la derecha y, entre medias, la marca (descuento o «Nuevo»).
local function bottomRow(it, x, y, w, size, dim, withRarity)
    local used = statusLine(it, x, y, w, size, dim)
    local rw = 0
    if withRarity and it.data and it.data.rarity then
        local _, rname = Cos.rarityColor(it)
        rw = T.width(rname, "ui", 13)
        drawRarity(it, x + w - rw, y + 2, rw + 2, 13, dim, "right")
    end
    if stateOf(it) == "buy" or Shop.isNew(it) then
        local free = w - used - rw - 16
        markSlot(it, x + w - rw - (rw > 0 and 10 or 0), y + 1, dim, free)
    end
end

local function drawRows(app, c, x, y)
    local it, st = c.it, c.style
    local over, sel, yy = prep(app, c, x, y)
    local w, h = c.w, c.h
    T.panel(x, yy, w, h, {r = 8, gold = sel or over, border = sel and T.gold or nil})
    local dim = (stateOf(it) == "locked") and .55 or 1
    if st == "wide" then
        local o1, o2, o3, o4 = Cos.clip(x + 6, yy + 6, w - 12, h - 12)
        Cos.background(it.id, x + 6, yy + 6, w - 12, h - 12, dim)
        -- sin imagen: icono y «Imagen en camino» en la parte de arriba (el nombre ya va abajo)
        if Cos.missing(it.id) then Cos.placeholder("background", x + 6, yy + 6, w - 12, h * .58, dim, {box = false, name = false}) end
        T.vgrad(x + 6, yy + h * .45, w - 12, h * .55 - 6, {.02,.01,.04}, .86 * dim)
        Cos.unclip(o1, o2, o3, o4)
        local nm, nsz = oneLine(itemName(it), "ui", 15, w - 24, 12)
        T.shadowText(nm, x + 12, yy + h - 48, "ui", nsz, T.paper, w - 24, nil, dim)
        bottomRow(it, x + 12, yy + h - 26, w - 24, 16, dim, false)
    elseif st == "emblem" then
        box(x + 8, yy + 8, w - 16, 76, it, dim)
        if not Cos.emblem(it.id, x + w / 2, yy + 46, 26, dim) then
            Cos.placeholder("emblem", x + 8, yy + 8, w - 16, 76, dim, {box = false, name = false})
        end
        bottomRow(it, x + 10, yy + 92, w - 20, 16, dim, false)
        local nm, nsz = oneLine(itemName(it), "ui", 11, w - 20, 10)
        T.text(nm, x + 10, yy + 114, "ui", nsz, T.muted, w - 20, nil, dim)
    elseif st == "plate" then
        local ph = (w - 16) / 4
        if not Cos.nameplate(it.id, x + 8, yy + 8, w - 16, ph, dim, it.data and it.data.rarity and (Cos.rarityColor(it)) or nil,
            Auth.username() or "...", 17) then
            Cos.pendingChip(x + w - 14, yy + 8 + ph - 24, (w - 16) * .55, dim, "right")   -- placa de interfaz: aún sin PNG
        end
        local nm, nsz = oneLine(itemName(it), "ui", 13, w - 24, 11)
        T.text(nm, x + 12, yy + 8 + ph + 5, "ui", nsz, T.muted, w - 24, nil, dim)
        bottomRow(it, x + 12, yy + h - 28, w - 24, 16, dim, true)
    elseif st == "phrase" then
        local bh = h - 8 - 36
        T.rrect(x + 8, yy + 8, w - 16, bh, 6, {.10,.07,.16}, dim)
        T.rrect(x + 8.5, yy + 8.5, w - 17, bh - 1, 6, T.goldDk, .8 * dim, "line")
        local txt, n = fitText("«" .. itemName(it) .. "»", "ui", 15, w - 40, 3)
        local lh = T.font("ui", 15):getHeight()
        T.text(txt, x + 20, yy + 8 + (bh - n * lh) / 2, "ui", 15, T.paper, w - 40, "center", dim)
        bottomRow(it, x + 12, yy + h - 28, w - 24, 16, dim, true)
    else   -- title
        local nm, sz = oneLine(itemName(it), "ui", 17, w - 36, 11)
        T.rrect(x + 8, yy + 8, w - 16, 34, 6, {.10,.07,.16}, dim)
        T.rrect(x + 8.5, yy + 8.5, w - 17, 33, 6, T.goldDk, .8 * dim, "line")
        T.text(nm, x + 18, yy + 25 - sz * .62, "ui", sz, Cos.suitColor(it) or T.gold, w - 36, "center", dim)
        bottomRow(it, x + 12, yy + h - 28, w - 24, 16, dim, true)
    end
    flashOver(app, it.id, x, yy, w, h)
end

local function drawBundle(app, c, x, y)
    local it = c.it
    local over, sel, yy = prep(app, c, x, y)
    local w, h = c.w, c.h
    T.panel(x, yy, w, h, {r = 10, gold = sel or over, border = sel and T.gold or nil})
    local locked = stateOf(it) == "locked"
    local dim = locked and .6 or 1
    local nm, nsz = oneLine(itemName(it), "display", 21, w - 28 - (Shop.isNew(it) and 64 or 0), 15)
    T.text(nm, x + 14, yy + 10, "display", nsz, T.gold, w - 28, nil, dim)
    local season = Shop.seasonOf(it)
    local sub = season and SEASON_NAME[season] and (tr(SEASON_NAME[season]) .. " · " .. tr(SEASON_MONTHS[season])) or (it.data and it.data.text) or ""
    local subT = fitText(sub, "ui", 13, w - 28, 2)
    T.text(subT, x + 14, yy + 40, "ui", 13, T.muted, w - 28, nil, dim)
    -- contenido: hasta 6 miniaturas
    local list = {}
    for _, ct in ipairs(it.contents or {}) do
        local ci = Shop.item(ct.id)
        if ci then list[#list + 1] = {item = ci, owned = ct.owned} end
    end
    local cols, gx = 3, 8
    local cw = (w - 28 - gx * (cols - 1)) / cols
    local chh = 66
    for i = 1, math.min(6, #list) do
        local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
        local tx, ty = x + 14 + col * (cw + gx), yy + 80 + row * (chh + 8)
        Thumb(app, list[i].item, tx, ty, cw, chh, list[i].owned and .45 * dim or dim)
    end
    -- precio y ahorro
    local py = yy + h - 56
    if it.owned then
        T.text("Lote completo", x + 14, py + 4, "ui", 17, T.green, w - 28, nil, dim)
    elseif locked then
        T.text("Fuera de temporada", x + 14, py + 4, "ui", 15, T.muted, w - 28, nil, dim)
    else
        local used = priceRow(it, x + 14, py, 22, dim)
        local save = sumOf(it) - priceOf(it)
        if save > 0 then
            T.text(I.f("Ahorras %d", save), x + 14, py + 28, "ui", 13, T.green, w - 28, nil, dim)
        end
    end
    if Shop.isNew(it) then chip(x + w - 66, yy + 12, tr("Nuevo"), T.gold, dim) end
    flashOver(app, it.id, x, yy, w, h)
end

-- Carteles ------------------------------------------------------------------------------------
local function posterBack(x, y, w, h, art, a)
    T.rrect(x - 3, y - 3, w + 6, h + 6, 10, T.goldDk, a)
    local bg = T.image("art/fondos/" .. art .. ".png")
    local o1, o2, o3, o4 = Cos.clip(x, y, w, h)
    if bg then T.drawCover(bg, x, y, w, h, a) else T.rrect(x, y, w, h, 0, {.07,.05,.11}, a) end
    -- sombra de izquierda a derecha para leer el texto: columnas de 2 px contiguas (antes eran franjas solapadas
    -- de ancho fraccionario y se veían rayas verticales)
    local span = math.floor(w * 1.2)
    for i = 0, math.min(span, math.ceil(w)) - 1, 2 do
        T.color({.03,.02,.06}, .88 * (1 - i / span) ^ 1.2 * a)
        g.rectangle("fill", x + i, y, 2, h)
    end
    T.vgrad(x, y, w, 42, {0,0,0}, .35 * a)
    Cos.unclip(o1, o2, o3, o4)
    g.setLineWidth(2)
    T.rrect(x + 5, y + 5, w - 10, h - 10, 8, T.gold, .3 * a, "line")
    g.setLineWidth(1)
end

local function drawPoster(app, c, x, y)
    local it = c.it
    local over, sel, yy = prep(app, c, x, y)
    local w, h = c.w, c.h
    posterBack(x, yy, w, h, "reward", 1)
    if sel then g.setLineWidth(3); T.rrect(x - 3, yy - 3, w + 6, h + 6, 10, T.gold, 1, "line"); g.setLineWidth(1) end
    local tx, tw = x + 28, 250
    T.spaced(tr(it.kind == "bundle" and "Lote destacado" or "Destacado"), tx, yy + 20, "ui", 13, T.gold, tw, "left", .3)
    local nm2, n2 = fitText(itemName(it), "display", 28, tw, 2)
    T.text(nm2, tx, yy + 42, "display", 28, T.paper, tw)
    local lh = T.font("display", 28):getHeight()
    local sub = fitText(it.data and it.data.text or "", "ui", 14, tw, 3)
    T.text(sub, tx, yy + 46 + n2 * lh, "ui", 14, T.paper, tw, nil, .9)
    local left = Shop.secondsLeft(Shop.data and Shop.data.weekly_ends)
    if left then
        T.text("Termina en", tx, yy + 152, "ui", 13, T.muted)
        T.text(Shop.formatLeft(left), tx + T.width("Termina en", "ui", 13) + 8, yy + 150, "bold", 17, T.gold)
    end
    if not it.owned then
        local used = priceRow(it, tx, yy + 176, 22, 1)
        local save = sumOf(it) - priceOf(it)
        if save > 0 then T.text(I.f("Ahorras %d", save), tx + used + 12, yy + 181, "ui", 13, T.green) end
    else
        T.text("Lote completo", tx, yy + 178, "ui", 17, T.green)
    end
    local label, fn, style = primary(app, it)
    T.button(app, "cta_" .. it.id, label, tx, yy + h - 56, 200, 42, fn or function() S.sel = it.id end, {style = fn and style or "ghost", size = 16, pulse = fn ~= nil and style == "gold"})
    -- derecha: tu perfil con el lote puesto
    Cos.profileCard(app, x + w - 266, yy + 26, 240, 150, previewEq(it), Auth.username(), Shop.item, 1)
    local n = #(it.contents or {})
    T.text(I.f("%d objetos en el lote", n), x + w - 266, yy + 186, "ui", 13, T.muted, 240, "center")
    flashOver(app, it.id, x, yy, w, h)
end

-- Cartel del Bazar (sobres): lleva al Bazar. Con `it` (el sobre del día) enseña su arte y su descuento.
-- Dos formas: estrecha (c.big nil: 250-330 px, arte en el centro) y ancha (460 px, texto a la izquierda y arte a la derecha).
local function drawBazaarSign(app, c, x, y)
    local it = c.it
    local w, h = c.w, c.h
    local over = S.dragging == nil and inStrip(app.mx, app.my) and not app.blockHover and not app.modal and T.inside(x, y, w, h, app.mx, app.my)
    local yy = y - hover(app, "bz" .. x .. (c.kicker or ""), over, 12) * 3
    posterBack(x, yy, w, h, "opening", 1)
    local tx = x + 24
    local img = it and T.image("art/sobres/" .. Cos.short(it.id) .. ".png")
    T.spaced(tr(c.kicker or "En el Bazar"), tx, yy + 16, "ui", 13, T.gold, w - 48, "left", .3)
    if c.big then
        local tw = 190
        if it then
            local nm2 = fitText(itemName(it), "display", 28, tw, 3)
            T.text(nm2, tx, yy + 40, "display", 28, T.paper, tw)
            local pct = tonumber(it.percent) or 0
            local py = yy + 168
            local used = priceRow(it, tx, py, 22, 1)
            if pct > 0 then badge(tx + used + 10, py + 1, pct, 1, 46) end
            local left = Shop.secondsLeft(Shop.data and Shop.data.daily_ends)
            if left then
                T.text("Termina en", tx, py + 32, "ui", 12, T.muted)
                T.text(Shop.formatLeft(left), tx + T.width("Termina en", "ui", 12) + 8, py + 30, "bold", 15, T.gold)
            end
            local ax = x + w - 120
            T.glow(ax, yy + h / 2 - 20, 120, T.gold, .35)
            if img then containImage(img, ax - 90, yy + 26, 180, h - 100, 1, -.06) end
        else
            local tw2 = 200
            local nm3, nl = fitText("Sobres y barajas de cartas", "display", 24, tw2, 3)
            T.text(nm3, tx, yy + 40, "display", 24, T.paper, tw2)
            local lh = T.font("display", 24):getHeight()
            T.text("Los sobres se compran en el Bazar con tu oro.", tx, yy + 48 + nl * lh, "ui", 14, T.paper, tw2, nil, .9)
            -- tres sobres en abanico a la derecha, sin pisar el texto
            local fanX = math.max(tx + tw2 + 12, x + w - 24 - 220)
            for i, nmx in ipairs({"vela", "forja", "eclipse"}) do
                local pk = T.image("art/sobres/" .. nmx .. ".png")
                if pk then containImage(pk, fanX + (i - 1) * 70, yy + 40 + (i - 2) ^ 2 * 10, 84, 150, 1, (i - 2) * .12) end
            end
        end
        T.button(app, "bz_go" .. x, "Ir al Bazar", tx, yy + h - 56, 190, 42, function() toBazaar(app) end,
            {style = "gold", size = 16, icon = "bag", pulse = true})
        return
    end
    -- estrecha
    local tw = w - 48
    if it then
        local nm2 = fitText(itemName(it), "display", 20, tw, 2)
        T.text(nm2, tx, yy + 38, "display", 20, T.paper, tw)
        T.glow(x + w / 2, yy + 120, 90, T.gold, .3)
        if img then containImage(img, x + w / 2 - 42, yy + 84, 84, 92, 1, -.05) end
        local pct = tonumber(it.percent) or 0
        local py = yy + 182
        local used = priceRow(it, tx, py, 20, 1)
        if pct > 0 and used + 10 + 46 <= tw then badge(tx + used + 10, py, pct, 1, 46) end
        local left = Shop.secondsLeft(Shop.data and Shop.data.daily_ends)
        if left then
            T.text("Termina en", tx, py + 27, "ui", 12, T.muted)
            T.text(Shop.formatLeft(left), tx + T.width("Termina en", "ui", 12) + 8, py + 25, "bold", 14, T.gold)
        end
    else
        T.text("Sobres y barajas de cartas", tx, yy + 38, "display", 20, T.paper, tw)
        T.text("Los sobres se compran en el Bazar con tu oro.", tx, yy + 100, "ui", 13, T.paper, tw, nil, .9)
    end
    T.button(app, "bz_go" .. x, "Ir al Bazar", tx, yy + h - 48, tw, 38, function() toBazaar(app) end,
        {style = "gold", size = 15, icon = "bag"})
end

-- ---------------------------------------------------------------------------------------------
-- Dibujo de la tira
-- ---------------------------------------------------------------------------------------------
local function drawCell(app, c, sx)
    local y = ROW_Y + c.y
    if c.style == "poster" then drawPoster(app, c, sx, y)
    elseif c.style == "bazaar" then drawBazaarSign(app, c, sx, y)
    elseif c.style == "bundle" then drawBundle(app, c, sx, y)
    elseif c.style == "tall" then drawTall(app, c, sx, y)
    else drawRows(app, c, sx, y) end
end

local function drawHeaders(app)
    for i, sec in ipairs(S.secs) do
        local sx = PAD + sec.x - S.pos
        local ex = sx + sec.w
        if ex > PAD and sx < RIGHT then
            local def = sec.def
            local label = tr(def.label)
            local lw = T.width(label, "display", 22)
            local extra, ew = nil, 0
            if def.ends and Shop.data then
                local t = Shop.formatLeft(Shop.secondsLeft(Shop.data[def.ends]))
                extra = {I.tr("Cambian en"), t}
                ew = T.width(extra[1], "ui", 13) + 8 + T.width(extra[2], "bold", 16)
            elseif def.id == "season" then
                extra = {nil, tr(SEASON_NAME[Shop.seasonKey() or ""] or "")}
                ew = T.width(extra[2], "ui", 15)
            end
            local function place()
                local hw = lw + (extra and (16 + ew) or 0)
                -- pegada al borde izquierdo mientras su sección está a la vista; la siguiente la empuja
                local hx = math.max(sx, PAD)
                hx = math.min(hx, ex - hw - 8)
                hx = math.max(hx, sx)
                return hw, hx
            end
            local hw, hx = place()
            if extra and hx + hw > RIGHT - 4 then extra, ew = nil, 0; hw, hx = place() end   -- la cuenta atrás solo si cabe entera
            T.rrect(hx - 8, HDR_Y - 2, hw + 16, 32, 8, {.04,.02,.07}, .8)
            T.text(label, hx, HDR_Y, "display", 22, T.gold)
            if extra then
                local ex0 = hx + lw + 16
                if extra[1] then
                    T.text(extra[1], ex0, HDR_Y + 6, "ui", 13, T.muted)
                    T.text(extra[2], ex0 + T.width(extra[1], "ui", 13) + 8, HDR_Y + 3, "bold", 16, T.gold)
                else
                    T.text(extra[2], ex0, HDR_Y + 5, "ui", 15, T.paper)
                end
            end
            -- filete de la sección
            local lx0, lx1 = hx + hw + 14, ex - 4
            if lx1 > lx0 then
                T.color(T.goldDk, .6)
                g.rectangle("fill", math.max(lx0, PAD), HDR_Y + 14, math.min(lx1, RIGHT) - math.max(lx0, PAD), 2)
            end
            -- separador entre secciones
            if i > 1 then
                T.color(T.goldDk, .35)
                g.rectangle("fill", sx - SEC_GAP / 2, ROW_Y + 8, 2, CH - 16)
            end
        end
    end
end

local function drawStrip(app)
    S.hovered = nil
    local o1, o2, o3, o4 = Cos.clip(PAD, CLIP_Y0, VW, CLIP_Y1 - CLIP_Y0)
    drawHeaders(app)
    for _, sec in ipairs(S.secs) do
        local sx0 = PAD + sec.x - S.pos
        if sx0 < RIGHT + 30 and sx0 + sec.w > PAD - 30 then
            for _, c in ipairs(sec.cells) do
                local sx = PAD + c.ax - S.pos
                if sx + c.w > PAD - 6 and sx < RIGHT + 6 then
                    local n0 = #app.hits
                    drawCell(app, c, sx)
                    clipHits(app, n0, PAD, RIGHT)
                end
            end
        end
    end
    -- bordes que se funden
    for i = 0, 7 do
        T.color({.02,.01,.04}, .5 * (1 - i / 8) ^ 1.4)
        g.rectangle("fill", PAD + i * 3, CLIP_Y0, 3, CLIP_Y1 - CLIP_Y0)
        g.rectangle("fill", RIGHT - (i + 1) * 3, CLIP_Y0, 3, CLIP_Y1 - CLIP_Y0)
    end
    Cos.unclip(o1, o2, o3, o4)
end

-- Botones laterales y minimapa
local function drawNav(app)
    local cy = ROW_Y + CH / 2 - 26
    local pos, mx = S.target or S.pos, maxScroll()
    T.button(app, "st_prev", "<", 10, cy, 46, 52, pos > 1 and function() setTarget((S.target or S.pos) - 480) end or nil, {style = "ghost", size = 22})
    T.button(app, "st_next", ">", 1224, cy, 46, 52, pos < mx - 1 and function() setTarget((S.target or S.pos) + 480) end or nil, {style = "ghost", size = 22})
    -- minimapa: una pastilla por sección, proporcional a su ancho
    local x0, w = PAD, VW
    local total = math.max(1, S.total)
    T.rrect(x0 - 2, MAP_Y - 2, w + 4, 12, 4, {.03,.02,.05}, .85)
    local act = activeSection()
    for i, sec in ipairs(S.secs) do
        local a = x0 + sec.x / total * w
        local b = x0 + (sec.x + sec.w) / total * w
        T.rrect(a + 1, MAP_Y, math.max(2, b - a - 2), 8, 2, i == act and T.gold or T.goldDk, i == act and .75 or .35)
    end
    local vx = x0 + (S.pos / total) * w
    local vw = math.min(w, VW / total * w)
    g.setLineWidth(2)
    T.rrect(vx, MAP_Y - 2, vw, 12, 4, T.paper, .95, "line")
    g.setLineWidth(1)
    T.hit(app, x0, MAP_Y - 4, w, 16, function() setTarget((app.mx - x0) / w * total - VW / 2) end)
end

-- Pestañas: saltos rápidos a cada sección (con su propio desplazamiento si no caben)
local function drawTabs(app)
    local act = activeSection()
    local tabs = S.tabs
    local sizes, total = {}, 0
    for i, tb in ipairs(tabs) do
        sizes[i] = T.width(tb.label, "ui", 14) + 22
        total = total + sizes[i] + 5
    end
    total = total - 5
    -- pestaña activa: la última cuya sección ya empezó
    local actTab = 1
    for i, tb in ipairs(tabs) do if tb.sec <= act then actTab = i end end
    local over = total > VW
    S.tabMax = math.max(0, total - VW)
    -- el desplazamiento de las pestañas sigue a la activa
    local tx = 0
    for i = 1, actTab - 1 do tx = tx + sizes[i] + 5 end
    local want = clamp(tx + sizes[actTab] / 2 - VW / 2, 0, S.tabMax)
    if motion(app) then S.tabX = (S.tabX or want) + (want - (S.tabX or want)) * math.min(1, app.dt * 8) else S.tabX = want end
    local o1, o2, o3, o4 = Cos.clip(PAD - 4, TAB_Y - 6, VW + 8, TAB_H + 12)
    local x = PAD - (S.tabX or 0)
    for i, tb in ipairs(tabs) do
        local n0 = #app.hits
        if x + sizes[i] > PAD - 4 and x < RIGHT + 4 then
            local sel = i == actTab
            T.button(app, "tab_" .. tb.id, tb.label, x, TAB_Y, sizes[i], TAB_H, function() jumpSection(tb.sec) end,
                {selected = sel, style = sel and "normal" or "ghost", size = 14})
            clipHits(app, n0, PAD, RIGHT)
        end
        x = x + sizes[i] + 5
    end
    Cos.unclip(o1, o2, o3, o4)
    if over then
        T.button(app, "tab_prev", "<", 14, TAB_Y, 38, TAB_H, function() jumpSection(math.max(1, act - 1)) end, {style = "ghost", size = 16})
        T.button(app, "tab_next", ">", 1228, TAB_Y, 38, TAB_H, function() jumpSection(math.min(#S.secs, act + 1)) end, {style = "ghost", size = 16})
    end
end

-- ---------------------------------------------------------------------------------------------
-- Panel de detalle (vista previa, texto y acción)
-- ---------------------------------------------------------------------------------------------
local function drawStage(app, it, x, y, w, h)
    local k = it.kind
    local mine = Shop.mine()
    if k == "card_back" or k == "poker_back" then
        T.rrect(x, y, w, h, 8, {.045,.03,.075}, 1)
        T.rrect(x + .5, y + .5, w - 1, h - 1, 8, Cos.rarityColor(it), .5, "line")
        local nowId = mine[k]
        local small, big = h * .5, h * .82
        local cx0 = x + w * .27
        -- lo que llevas ahora
        T.text("Ahora llevas", x + 10, y + 8, "ui", 12, T.muted, w * .4, "center")
        if k == "card_back" then Cos.cardBack(nowId, cx0 + 10, y + h * .56, small * 5 / 7 * 1.15, .85)
        else Cos.pokerBack(nowId, cx0 + 10, y + h * .56, small * 7 / 10 * 1.15, .85) end
        T.icon("swap", x + w * .5, y + h * .55, 12, T.gold, .8)
        local cx1 = x + w * .74
        T.text("Nuevo", x + w * .55, y + 8, "ui", 12, T.gold, w * .4, "center")
        T.glow(cx1, y + h * .55, big * .6, Cos.rarityColor(it), .25)
        if k == "card_back" then Cos.cardBack(it.id, cx1, y + h * .55, big * 5 / 7)
        else Cos.pokerBack(it.id, cx1, y + h * .55, big * 7 / 10) end
        if Cos.missing(it.id) then Cos.pendingChip(cx1, y + h * .55 + big / 2 - 26, w * .4, 1) end
    elseif k == "entry_fx" or k == "win_fx" then
        T.rrect(x - 2, y - 2, w + 4, h + 4, 8, {.30,.24,.38}, 1)
        T.rrect(x, y, w, h, 0, {.05,.03,.08}, 1)
        T.vgrad(x, y + h * .4, w, h * .6, {.20,.12,.30}, .55)
        local o1, o2, o3, o4 = Cos.clip(x, y, w, h)
        if k == "win_fx" then
            T.text("¡Victoria!", x, y + 30, "display", 34, T.gold, w, "center")
        else
            T.text("Tu sitio en la mesa", x, y + 14, "ui", 14, T.muted, w, "center")
        end
        Cos.avatar(app, x + w / 2 - 36, y + h - 96, 72, mine.frame, 1)
        Cosfx.draw(S.cfx)
        Cos.unclip(o1, o2, o3, o4)
        T.button(app, "st_replay", "Repetir", x + w - 96, y + 8, 88, 28, function() S.stageT0 = nil end, {style = "ghost", size = 13})
    elseif k == "deck" or k == "poker_deck" then
        T.rrect(x, y, w, h, 8, {.045,.03,.075}, 1)
        T.rrect(x + .5, y + .5, w - 1, h - 1, 8, T.line, .8, "line")
        Thumb(app, it, x + 8, y + 8, w - 16, h - 16, 1, true)
    else
        Cos.profileCard(app, x, y, w, h, previewEq(it), Auth.username(), Shop.item, 1)
        -- marco, emblema o placa que aún no tienen PNG (el fondo ya lo marca la tarjeta)
        if k ~= "background" and Cos.missing(it.id) then Cos.pendingChip(x + w - 10, y + 10, w * .6, 1, "right") end
    end
end

local function drawDock(app)
    local it = (S.hovered and Shop.item(S.hovered)) or (S.sel and Shop.item(S.sel)) or nil
    local d = DOCK
    T.panel(d.x, d.y, d.w, d.h, {gold = true})
    if not it then
        T.text("Pulsa un objeto para verlo aplicado a tu perfil.", d.x + 20, d.y + 90, "ui", 17, T.muted, d.w - 40, "center")
        return
    end
    -- efecto de entrada / victoria: se lanza al cambiar de objeto y se repite
    if it.kind == "entry_fx" or it.kind == "win_fx" then
        if S.stageId ~= it.id or not S.stageT0 then
            S.stageId, S.stageT0 = it.id, app.t
            S.cfx.q, S.cfx.fx = {}, X.new(app)
            Cosfx.play(S.cfx, it.id, {x = d.x + 16, y = d.y + 16, w = 392, h = 184}, true)
        elseif not Cosfx.busy(S.cfx) and app.t - (S.stageEnd or app.t) > .7 then
            Cosfx.play(S.cfx, it.id, {x = d.x + 16, y = d.y + 16, w = 392, h = 184}, true)
            S.stageEnd = nil
        end
        if Cosfx.busy(S.cfx) then S.stageEnd = nil elseif not S.stageEnd then S.stageEnd = app.t end
    else
        S.stageId = nil
    end
    local sx, sy, sw, sh = d.x + 16, d.y + 16, 392, 184
    drawStage(app, it, sx, sy, sw, sh)
    -- texto
    local ix, iw = d.x + 428, 392
    local nm, nsz = oneLine(itemName(it), "display", 24, iw - 70, 16)
    T.text(nm, ix, d.y + 14, "display", nsz, T.gold, iw)
    local sub = kindLabel(it.kind)
    T.text(sub, ix, d.y + 46, "ui", 14, T.muted, 200)
    if it.data and it.data.rarity then
        local col, rname = Cos.rarityColor(it)
        T.text(rname, ix + T.width(sub, "ui", 14) + 12, d.y + 46, "ui", 14, col, 150)
    elseif it.data and it.data.style then
        T.text(it.data.style, ix + T.width(sub, "ui", 14) + 12, d.y + 46, "ui", 14, Cos.suitColor(it) or T.muted, 200)
    end
    if Shop.isNew(it) then chip(ix + iw - 56, d.y + 16, tr("Nuevo"), T.gold, 1, 56) end
    local body = it.data and (it.data.text or it.data.summary or it.data.perk) or ""
    local ty = d.y + 68
    if it.kind == "bundle" then
        local bt = fitText(body, "ui", 14, iw, 2)
        T.text(bt, ix, ty, "ui", 14, T.paper, iw)
        local ry = ty + 40
        for i, ct in ipairs(it.contents or {}) do
            if i > 6 then break end
            local ci = Shop.item(ct.id)
            local yy = ry + (i - 1) * 17
            T.text(kindLabel(Cos.kindOf(ct.id)), ix, yy + 1, "ui", 12, T.muted, 90)
            local cn, csz = oneLine(ci and itemName(ci) or Cos.short(ct.id), "ui", 13, iw - 90 - 60, 11)
            T.text(cn, ix + 94, yy, "ui", csz, ct.owned and T.faint or T.paper, iw - 150)
            if ct.owned then T.text("Tuyo", ix + iw - 56, yy + 1, "ui", 12, T.green, 56, "right")
            else T.text("Nuevo", ix + iw - 56, yy + 1, "ui", 12, T.gold, 56, "right") end
        end
    else
        local bt, nb = fitText(body, "ui", 14, iw, 4)
        T.text(bt, ix, ty, "ui", 14, T.paper, iw)
        local extra = nil
        if it.kind == "deck" and it.data then extra = it.data.passive end
        if extra then
            local et = fitText(extra, "ui", 13, iw, 2)
            T.text(et, ix, ty + nb * 18 + 8, "ui", 13, T.muted, iw)
        end
        -- lo que llevas puesto de este tipo
        if Cos.isCosmetic(it.kind) then
            local cur = Shop.mine()[it.kind]
            local ly = d.y + d.h - 44
            T.text(I.tr("Equipado ahora"), ix, ly, "ui", 12, T.gold, iw)
            local cn = cur and itemName(Shop.item(cur)) or ""
            if cur and cn == "" then cn = Cos.short(cur) end
            T.text(cur and fitText(cn, "ui", 14, iw, 1) or I.tr("Nada"), ix, ly + 16, "ui", 14, cur and T.paper or T.faint, iw)
        elseif it.kind == "deck" or it.kind == "poker_deck" then
            -- nada más
        end
    end
    -- acción
    local ax, aw = d.x + 842, 310
    local st = stateOf(it)
    local pct = tonumber(it.percent) or 0
    if st == "buy" or st == "locked" then
        local used = priceRow(it, ax, d.y + 20, 30, 1)
        if pct > 0 and ax + used + 10 + 52 <= ax + aw then badge(ax + used + 10, d.y + 25, pct, 1) end
    elseif st == "equipped" then T.text("Equipado", ax, d.y + 22, "display", 26, T.green, aw)
    elseif st == "owned" then T.text("Tuyo", ax, d.y + 22, "display", 26, T.green, aw)
    elseif st == "pack" then priceRow(it, ax, d.y + 20, 30, 1) end
    -- cuenta atrás de la oferta
    local scope = it.scope
    if st == "buy" and scope and Shop.data then
        local left = Shop.secondsLeft(Shop.data[scope == "weekly" and "weekly_ends" or "daily_ends"])
        if left then
            T.text("Termina en", ax, d.y + 64, "ui", 13, T.muted)
            T.text(Shop.formatLeft(left), ax + T.width("Termina en", "ui", 13) + 8, d.y + 62, "bold", 16, T.gold)
        end
    elseif st == "locked" then
        local s = Shop.seasonOf(it)
        T.text(s and SEASON_MONTHS[s] or "No disponible", ax, d.y + 64, "ui", 13, T.muted, aw)
    end
    if st == "buy" then
        local pt = priceOf(it)
        if require("ui.oro").on() then
            T.text(I.f("Tienes %s de oro", require("ui.oro").SYMBOL), ax, d.y + 92, "ui", 14, T.muted, aw)
        elseif app.data.oro < pt then
            T.text(I.f("Te faltan %d de oro", pt - app.data.oro), ax, d.y + 92, "ui", 14, T.red, aw)
        else
            T.text(I.f("Tienes %d de oro", app.data.oro), ax, d.y + 92, "ui", 14, T.muted, aw)
        end
    end
    local label, fn, style = primary(app, it)
    T.button(app, "dock_act", label, ax, d.y + d.h - 74, aw, 54, fn, {style = style, size = 19, pulse = fn ~= nil and style == "gold"})
    flashOver(app, it.id, d.x, d.y, d.w, d.h)
end

-- ---------------------------------------------------------------------------------------------
-- Escena
-- ---------------------------------------------------------------------------------------------
local TAB_ALIAS = {frame = "frame", title = "title", card_back = "card_back", emblem = "emblem", background = "background"}

function S.enter(app, args)
    args = args or {}
    S.back = args.back or "menu"
    S.t0 = app.t
    S.pos, S.target, S.vel, S.drag, S.dragging = 0, 0, 0, nil, nil
    S.secs, S.total, S.tabs, S.layoutAt = {}, 0, {}, nil
    S.sel, S.hovered, S.flash = args.select, nil, {}
    S.pendingTab = OLD_TAB[args.tab or ""] or args.tab
    S.fx = X.new(app)
    S.cfx = Cosfx.new(app)
    S.stageId, S.stageT0, S.stageEnd = nil, nil, nil
    S.reloadAt = nil
    S.tabX = nil
    Shop.load(false)        -- con caché de Shop.TTL s (al rotar se vuelve a leer sola; «Reintentar» la fuerza)
    pcall(function() require("online.debug_gold").refill(app, "shop") end)   -- modo depuración: oro del servidor
end

local function backTarget() return S.back or "menu" end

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

-- Objeto seleccionado por defecto: el primero destacado
local function defaultSelection()
    local feat = Shop.data and Shop.item(Shop.data.bundle or "")
    if feat and sellable(feat) then return feat.id end
    for _, f in ipairs(Shop.featured()) do if sellable(f) then return f.id end end
    local first = S.secs[1] and S.secs[1].cells[1]
    return first and first.it and first.it.id or nil
end

function S.update(app, dt)
    X.update(S.fx, dt)
    if S.cfx then Cosfx.update(S.cfx, dt) end
    if not Shop.data then return end
    if S.layoutAt ~= Shop.loadedAt then
        buildLayout()
        if not S.sel or not Shop.item(S.sel) or not sellable(Shop.item(S.sel)) then S.sel = defaultSelection() end
        if S.pendingTab then
            local i = secIndexOf(S.pendingTab)
            if i then jumpSection(i); S.pos = S.target end
            S.pendingTab = nil
        end
    end
    -- arrastre con el ratón (o el dedo)
    local d = S.drag
    if d then
        if love.mouse.isDown(1) then
            local dx = app.mx - d.x0
            if math.abs(dx) > 7 then d.moved = true end
            if d.moved then
                S.dragging = true
                S.pos = clamp(d.pos0 - dx, 0, maxScroll()); S.target = S.pos
                d.s[#d.s + 1] = {t = app.t, x = app.mx}
                while #d.s > 1 and app.t - d.s[1].t > .2 do table.remove(d.s, 1) end
            end
        end
    elseif motion(app) then
        local diff = (S.target or S.pos) - S.pos
        if math.abs(diff) < .4 then S.pos = S.target else S.pos = S.pos + diff * (1 - math.exp(-dt * 9)) end
    else
        S.pos = S.target or S.pos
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
    T.text(require("ui.oro").str(app.data.oro) .. " oro", gx + 22, 48, "display", 24, T.gold)
    T.button(app, "sh_bazaar", "Bazar", 960, 38, 130, 42, function()
        app:go("bazaar", {online = true, back = "online_shop"})
    end, {style = "ghost", size = 17, icon = "bag"})
    if not (Shop.data and Auth.loggedIn()) then
        drawGate(app)
        T.gAlpha = old
        return
    end
    if S.layoutAt ~= Shop.loadedAt then buildLayout() end
    drawTabs(app)
    g.push()
    g.translate(0, (1 - k) * 12)
    drawStrip(app)
    drawNav(app)
    drawDock(app)
    g.pop()
    T.gAlpha = old
    if not app.modal then
        local ox, oy = X.offset(S.fx)
        g.push(); g.translate(ox, oy); X.draw(S.fx); g.pop()
    end
end

-- Teclado: flechas, inicio/fin, Re Pág / Av Pág, Tab y Mayús+Tab saltan de sección, Intro actúa sobre el objeto elegido
function S.keypressed(app, key)
    if key == "escape" then app:go(backTarget()); return true end
    if not Shop.data then return end
    local base = S.target or S.pos
    if key == "left" then setTarget(base - 230); return true end
    if key == "right" then setTarget(base + 230); return true end
    if key == "pageup" then setTarget(base - VW * .8); return true end
    if key == "pagedown" then setTarget(base + VW * .8); return true end
    if key == "home" then setTarget(0); return true end
    if key == "end" then setTarget(maxScroll()); return true end
    if key == "tab" then
        local shift = love.keyboard.isDown("lshift") or love.keyboard.isDown("rshift")
        local act = activeSection()
        local i = shift and math.max(1, act - 1) or math.min(#S.secs, act + 1)
        if not shift and S.secs[act] and S.secs[act].x < S.pos - 4 then i = act + 1 end
        jumpSection(i); return true
    end
    if key == "return" or key == "kpenter" then
        local it = S.sel and Shop.item(S.sel)
        if it then
            local _, fn = primary(app, it)
            if fn then fn() end
        end
        return true
    end
end

-- La rueda (la vertical también) desplaza la tira en horizontal con inercia
function S.wheelmoved(app, dx, dy)
    if not Shop.data then return end
    setTarget((S.target or S.pos) - (dy + dx) * 150)
    return true
end

function S.mousepressed(app, x, y, b)
    if b ~= 1 or not Shop.data then return nil end
    if inStrip(x, y) and y < MAP_Y - 4 then
        S.drag = {x0 = x, pos0 = S.pos, moved = false, s = {{t = app.t, x = x}}}
        return true
    end
end

function S.mousereleased(app, x, y, b)
    if b ~= 1 then return end
    local d = S.drag
    if not d then return end
    S.drag, S.dragging = nil, nil
    if d.moved then
        -- inercia: velocidad de los últimos 0,2 s
        local a, z = d.s[1], d.s[#d.s]
        local v = 0
        if z and a and z.t - a.t > .02 then v = -(z.x - a.x) / (z.t - a.t) end
        S.target = clamp(S.pos + v * .28, 0, maxScroll())
    else
        app.clickHits(x, y)
    end
end

-- Miniatura de un objeto (la usa también el Inventario, online/scenes/inventory.lua).
S.Thumb = function(...) return Thumb(...) end

return S
