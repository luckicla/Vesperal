-- Cosméticos de Vesperal Online: marcos de avatar, títulos, dorsos de carta y de póker, emblemas, fondos de perfil, placas de
-- nombre, estilos de foil, efectos de entrada y de victoria y frases de sala.
--
-- El CATÁLOGO vive en el servidor (shop_items: id "frame:brasas", nombre, texto, rareza, precio). Aquí solo está
-- cómo se DIBUJA cada tipo y de dónde sale su imagen:
--   game/art/cosmeticos/<carpeta>/<id>.png   (<id> = el id sin el prefijo: "frame:brasas" -> marcos/brasas.png)
--   marcos/        PNG cuadrado con el hueco central transparente (se dibuja sobre el avatar)
--   dorsos/        PNG vertical 5:7 (el reverso completo de la carta)
--   dorsos_poker/  PNG vertical 7:10 (el reverso de una carta de póker)
--   emblemas/      PNG cuadrado, fondo transparente
--   fondos/        PNG 16:9
--   placas/        PNG 4:1, fondo transparente (el nombre del jugador va encima)
--   (títulos y frases son texto; los estilos de foil se ven con una carta del juego; los efectos de entrada y de victoria se
--    componen con ui/fx.lua: ver online/cosfx.lua)
-- NO se inventa ningún sprite: si el PNG de un cosmético no existe, la ficha se dibuja con el nombre y un marco que ya existe
-- en el juego. Los emblemas y los fondos que coinciden con un dibujo ya presente en game/art (iconos, reliquias, escenas)
-- lo usan mientras llegue el arte propio (online/cosdata.lua, generado del catálogo).
local T = require("ui.theme")
local V = require("ui.cardview")
local C = require("data.cards")
local Data = require("online.cosdata")
local g = love.graphics

-- Inglés del catálogo y de la tienda (no pisa el juego normal: son frases propias)
pcall(function() require("idioma").add("en", require("lang_en_tienda")) end)

local Cos = {}

Cos.KINDS = {"frame", "title", "card_back", "emblem", "background", "poker_back", "foil_style", "nameplate", "entry_fx", "win_fx", "phrase"}
Cos.IS = {}
for _, k in ipairs(Cos.KINDS) do Cos.IS[k] = true end
Cos.DIR = {frame = "marcos", card_back = "dorsos", poker_back = "dorsos_poker", emblem = "emblemas", background = "fondos", nameplate = "placas"}
Cos.LABEL = {frame = "Marcos", title = "Títulos", card_back = "Dorsos", emblem = "Emblemas", background = "Fondos",
    poker_back = "Dorsos de póker", foil_style = "Estilos de foil", nameplate = "Placas", entry_fx = "Entradas", win_fx = "Victorias", phrase = "Frases"}
Cos.LABEL1 = {frame = "Marco", title = "Título", card_back = "Dorso", emblem = "Emblema", background = "Fondo",
    poker_back = "Dorso de póker", foil_style = "Estilo de foil", nameplate = "Placa", entry_fx = "Entrada", win_fx = "Victoria", phrase = "Frase"}
-- Proporción (ancho/alto) del PNG esperado, para pedirlo a ChatGPT y para dibujarlo
Cos.ASPECT = {frame = 1, card_back = 5 / 7, poker_back = 7 / 10, emblem = 1, background = 16 / 9, nameplate = 4}
-- El hueco del marco ocupa esta fracción del PNG: el marco se dibuja a tamaño del avatar / FRAME_INNER
Cos.FRAME_INNER = .76

-- Arte que YA existe en el juego y coincide con el cosmético (id -> ruta). Se usa solo si falta el PNG propio.
Cos.EXISTING = Data.existing

-- Todos los archivos propios que se esperan: {tipo, id corto, descripción corta}. La lista completa con descripciones visuales
-- para ChatGPT está en la entrega de la Tienda 3 (tienda3-imagenes.md).
Cos.EXPECTED = {}
for _, e in ipairs(Data.expected) do
    Cos.EXPECTED[#Cos.EXPECTED + 1] = {e[1], e[2], string.format("%dx%d%s", e[3], e[4], e[5] and "" or " (opcional)")}
end

function Cos.isCosmetic(kind) return Cos.IS[kind] == true end

function Cos.short(id)
    id = tostring(id or "")
    return (id:gsub("^[%w_]+:", ""))
end
function Cos.kindOf(id)
    return tostring(id or ""):match("^([%w_]+):")
end

-- Ruta del PNG propio de un cosmético ("frame:brasas") o nil si ese tipo no lleva imagen.
function Cos.path(id)
    local kind = Cos.kindOf(id)
    local dir = kind and Cos.DIR[kind]
    if not dir then return nil end
    local short = Cos.short(id)
    if short == "" or short:find("[^%w_]") then return nil end
    return "art/cosmeticos/" .. dir .. "/" .. short .. ".png"
end

-- Imagen del cosmético: el PNG propio o, si no existe, el dibujo que ya está en el juego (o nil). Segundo valor:
-- "own" o "existing".
function Cos.image(id)
    local p = Cos.path(id)
    local img = p and T.image(p)
    if img then return img, "own" end
    local ex = Cos.EXISTING[id]
    img = ex and T.image(ex)
    if img then return img, "existing" end
    return nil
end

function Cos.hasOwnArt(id)
    local p = Cos.path(id)
    return p ~= nil and T.image(p) ~= nil
end

function Cos.rarityColor(item)
    local r = item and item.data and tonumber(item.data.rarity) or 1
    r = math.max(1, math.min(4, math.floor(r)))
    return C.rarities[r].color, C.rarities[r].name
end

-- Color del palo de un objeto (para títulos y detalles), o nil.
function Cos.suitColor(item)
    local s = item and item.data and tonumber(item.data.suit)
    return s and C.suits[s] and C.suits[s].color or nil
end

local function ease(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end
Cos.ease = ease

-- Recorta el dibujo al rectángulo (coordenadas virtuales) sin perder un recorte anterior: si ya había uno, se
-- queda la intersección. Devuelve el recorte anterior para Cos.unclip.
local function clip(x, y, w, h)
    local ox, oy, ow, oh = g.getScissor()
    local ok, U = pcall(require, "ui.common")
    if ok and U.scissorVirtual then U.scissorVirtual(x, y, w, h) else g.setScissor(x, y, w, h) end
    if ox then
        local nx, ny, nw, nh = g.getScissor()
        if nx then
            local x0, y0 = math.max(ox, nx), math.max(oy, ny)
            local x1, y1 = math.min(ox + ow, nx + nw), math.min(oy + oh, ny + nh)
            g.setScissor(x0, y0, math.max(0, x1 - x0), math.max(0, y1 - y0))
        end
    end
    return ox, oy, ow, oh
end
local function unclip(ox, oy, ow, oh)
    if ox then g.setScissor(ox, oy, ow, oh) else g.setScissor() end
end
Cos.clip, Cos.unclip = clip, unclip

-- Fondo: la imagen del cosmético cubriendo el rectángulo, o un degradado oscuro del juego si no hay ninguno.
function Cos.background(id, x, y, w, h, a)
    a = a or 1
    local img = id and Cos.image(id)
    local o1, o2, o3, o4 = clip(x, y, w, h)
    if img then
        T.drawCover(img, x, y, w, h, a)
    else
        T.rrect(x, y, w, h, 0, {.07,.05,.11}, a)
        T.vgrad(x, y, w, h, {.30,.18,.40}, .55 * a)
    end
    unclip(o1, o2, o3, o4)
end

-- Avatar del jugador (foto de perfil o retrato por defecto, con el marco de píxeles del juego) y, encima,
-- el marco cosmético si hay PNG. Devuelve true si se dibujó el marco cosmético.
function Cos.avatar(app, x, y, size, frameId, a, hover)
    local UI = require("online.ui")
    UI.avatar(app, x, y, size, a, hover)
    local img = frameId and Cos.image(frameId)
    if not img then return false end
    local full = size / Cos.FRAME_INNER
    local iw, ih = img:getDimensions()
    local s = full / math.max(iw, ih)
    T.color({1,1,1}, a)
    g.draw(img, x + size / 2, y + size / 2, 0, s, s, iw / 2, ih / 2)
    return true
end

-- Dorso de carta centrado en (cx, cy) con ancho w. Sin PNG propio: el dorso que ya tiene el juego.
-- aspect (alto/ancho): 7/5 en las cartas del juego y 10/7 en las de póker.
local function backWith(id, cx, cy, w, a, o, aspect)
    a = a or 1
    local img = id and Cos.image(id)
    if not img then
        V.back(cx, cy, w, {alpha = a, shadow = (o and o.shadow) ~= false})
        return false
    end
    local h = w * aspect
    local x, y = cx - w / 2, cy - h / 2
    local r = math.max(4, w * .07)
    T.rrect(x + 3, y + 6, w, h, r, {0,0,0}, .35 * a)
    T.rrect(x, y, w, h, r, {.03,.02,.04}, a)
    local pad = math.max(2, w * .03)
    T.drawCover(img, x + pad, y + pad, w - 2 * pad, h - 2 * pad, a)
    g.setLineWidth(2)
    T.rrect(x + 1.5, y + 1.5, w - 3, h - 3, r, T.gold, .85 * a, "line")
    g.setLineWidth(1)
    return true
end
function Cos.cardBack(id, cx, cy, w, a, o) return backWith(id, cx, cy, w, a, o, 7 / 5) end
-- Dorso de una carta de póker (7:10). Sin PNG propio se enseña el dorso del juego (no hay otro).
function Cos.pokerBack(id, cx, cy, w, a, o) return backWith(id, cx, cy, w, a, o, 10 / 7) end

-- Placa de nombre: el PNG (4:1) cubriendo el rectángulo, o una placa de interfaz del color de la rareza si aún no hay arte.
-- Devuelve true si se dibujó el PNG. Con `label` escribe el nombre encima (alineado a la izquierda con un margen).
function Cos.nameplate(id, x, y, w, h, a, color, label, size)
    a = a or 1
    local img = id and Cos.image(id)
    local o1, o2, o3, o4 = Cos.clip(x, y, w, h)
    if img then
        T.drawCover(img, x, y, w, h, a)
    else
        T.rrect(x, y, w, h, 6, {.10,.07,.16}, a)
        T.vgrad(x, y, w, h, color or T.goldDk, .22 * a)
    end
    Cos.unclip(o1, o2, o3, o4)
    if not img then
        g.setLineWidth(2)
        T.rrect(x + 1, y + 1, w - 2, h - 2, 6, color or T.goldDk, .8 * a, "line")
        g.setLineWidth(1)
    end
    if label then T.text(label, x + 14, y + (h - (size or 20) * 1.25) / 2, "display", size or 20, T.paper, w - 28, "left", a) end
    return img ~= nil and img ~= false
end

-- Carta del juego con foil, para ver un estilo de foil (foilStyle = "foil" | "holo" | "poly" | "eclipse").
Cos.FOIL_SAMPLE = "s4_6"
function Cos.foilCard(style, cx, cy, w, a, flip)
    local id = Cos.FOIL_SAMPLE
    if not C.byId[id] then
        for _, c in ipairs(C.list or {}) do if c.id then id = c.id; break end end
    end
    local ok = pcall(V.card, id, false, cx, cy, w, {foil = true, foilStyle = style, alpha = a or 1, prio = true, shadow = true})
    return ok
end

-- Emblema centrado en (cx, cy) con radio r.
function Cos.emblem(id, cx, cy, r, a)
    local img = id and Cos.image(id)
    if not img then return false end
    local ex = Cos.EXISTING[id]
    if ex and not Cos.hasOwnArt(id) then
        -- icono que ya existe: se pinta como el resto de iconos del juego
        local name = ex:match("iconos/([%w_]+)%.png")
        if name then T.icon(name, cx, cy, r, nil, a); return true end
    end
    T.drawFit(img, cx, cy, r, a)
    return true
end

-- Nombre mostrado de un cosmético: el del catálogo (server) o el id sin prefijo.
function Cos.nameOf(id, item)
    if item and item.data and item.data.name then return item.data.name end
    return Cos.short(id):gsub("_", " ")
end

-- Tarjeta de perfil: fondo, avatar con marco, placa y nombre, título, frase y emblema. `eq` = {frame, title, card_back, emblem,
-- background, nameplate, phrase, ...} (ids); `itemOf` = función id -> item del catálogo (para el nombre del título y de la frase).
-- name: nombre ya recortado.
function Cos.profileCard(app, x, y, w, h, eq, name, itemOf, a)
    a = a or 1
    eq = eq or {}
    local UI = require("online.ui")
    -- borde y fondo
    T.rrect(x - 2, y - 2, w + 4, h + 4, 8, {.30,.24,.38}, a)
    Cos.background(eq.background, x, y, w, h, a)
    -- velo para que se lea el texto
    T.vgrad(x, y + h * .35, w, h * .65, {.02,.01,.04}, .78 * a)
    local size = math.min(h - 36, 92)
    local ax, ay = x + 20, y + (h - size) / 2 - 4
    Cos.avatar(app, ax, ay, size, eq.frame, a)
    local tx = ax + size + 22
    local tw = x + w - 14 - tx
    local emb = eq.emblem and Cos.image(eq.emblem)
    local er = 15
    -- con placa: el nombre va dentro de ella; sin placa, como siempre
    local ny, ty = ay + 6, ay + 40
    local nameW = emb and (tw - er * 2 - 8) or tw
    local nx = tx
    if eq.nameplate then
        local pw, ph = math.min(tw + 10, 252), 56
        local pit = itemOf and itemOf(eq.nameplate)
        Cos.nameplate(eq.nameplate, tx - 10, ay - 6, pw, ph, a, pit and Cos.rarityColor(pit) or nil)
        nx, ny = tx + 4, ay - 6 + (ph - 28) / 2
        nameW = pw - 28 - (emb and er * 2 + 4 or 0)
        ty = ay - 6 + ph + 4
    end
    UI.userText(UI.fit(name or "...", "display", 22, nameW), nx, ny, "display", 22, T.paper, nameW)
    if emb then
        local ex = eq.nameplate and (tx - 10 + math.min(tw + 10, 252) - 12 - er) or (tx + nameW + 8 + er)
        Cos.emblem(eq.emblem, ex, ny + 14, er, a)
    end
    if eq.title then
        local it = itemOf and itemOf(eq.title)
        local col = Cos.suitColor(it) or T.gold
        T.text(Cos.nameOf(eq.title, it), tx, ty, "ui", 15, col, tw)
    else
        T.text("Sin título", tx, ty, "ui", 15, T.faint, tw)
    end
    if eq.phrase then
        local it = itemOf and itemOf(eq.phrase)
        local txt = require("idioma").tr(Cos.nameOf(eq.phrase, it))
        if y + h - (ty + 22) >= 18 then
            T.text("«" .. txt .. "»", tx, ty + 21, "ui", 13, T.muted, tw, nil, a)
        end
    end
end

return Cos
