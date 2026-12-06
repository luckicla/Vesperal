-- Cosméticos de perfil de Vesperal Online: marcos de avatar, títulos, dorsos de carta, emblemas y fondos.
--
-- El CATÁLOGO vive en el servidor (shop_items: id "frame:brasas", nombre, texto, rareza, precio). Aquí solo está
-- cómo se DIBUJA cada tipo y de dónde sale su imagen:
--   game/art/cosmeticos/<carpeta>/<id>.png   (<id> = el id sin el prefijo: "frame:brasas" -> marcos/brasas.png)
--   marcos/    PNG cuadrado con el hueco central transparente (se dibuja sobre el avatar)
--   dorsos/    PNG vertical 5:7 (el reverso completo de la carta)
--   emblemas/  PNG cuadrado, fondo transparente
--   fondos/    PNG 16:9
--   (los títulos no llevan imagen: son texto)
-- NO se inventa ningún sprite: si el PNG de un cosmético no existe, la ficha se dibuja con el nombre y un marco
-- que ya existe en el juego. Solo los emblemas y los fondos que coinciden con un dibujo ya presente en
-- game/art (iconos de palo, escenas) lo usan mientras llegue el arte propio.
local T = require("ui.theme")
local V = require("ui.cardview")
local C = require("data.cards")
local g = love.graphics

local Cos = {}

Cos.KINDS = {"frame", "title", "card_back", "emblem", "background"}
Cos.DIR = {frame = "marcos", card_back = "dorsos", emblem = "emblemas", background = "fondos"}
Cos.LABEL = {frame = "Marcos", title = "Títulos", card_back = "Dorsos", emblem = "Emblemas", background = "Fondos"}
Cos.LABEL1 = {frame = "Marco", title = "Título", card_back = "Dorso", emblem = "Emblema", background = "Fondo"}
-- Proporción (ancho/alto) del PNG esperado, para pedirlo a ChatGPT y para dibujarlo
Cos.ASPECT = {frame = 1, card_back = 5 / 7, emblem = 1, background = 16 / 9}
-- El hueco del marco ocupa esta fracción del PNG: el marco se dibuja a tamaño del avatar / FRAME_INNER
Cos.FRAME_INNER = .76

-- Arte que YA existe en el juego y coincide con el cosmético (id -> ruta). Se usa solo si falta el PNG propio.
Cos.EXISTING = {
    ["emblem:llama"] = "art/iconos/palo_ascuas.png",
    ["emblem:gota"] = "art/iconos/palo_marea.png",
    ["emblem:hoja"] = "art/iconos/palo_zarza.png",
    ["emblem:luna_negra"] = "art/iconos/palo_eclipse.png",
    ["emblem:yunque"] = "art/iconos/yunque.png",
    ["emblem:calavera"] = "art/iconos/skull.png",
    ["emblem:estrella"] = "art/iconos/star.png",
    ["emblem:corona"] = "art/iconos/crown.png",
    ["background:tienda_velas"] = "art/fondos/bazaar.png",
    ["background:carro_gitano"] = "art/fondos/shop.png",
    ["background:torre_luna"] = "art/fondos/menu.png",
    ["background:biblioteca"] = "art/fondos/album.png",
    ["background:archivo_marino"] = "art/fondos/event.png",
    ["background:tesoro"] = "art/fondos/reward.png",
}

-- Todos los archivos propios que se esperan (para el informe y para comprobar qué falta).
-- {tipo, id corto, descripción para pedirla}
Cos.EXPECTED = {
    {"frame", "brasas", "marco de avatar con brasas y ascuas encendidas, tonos rojo y naranja"},
    {"frame", "espuma", "marco de avatar de olas y espuma de mar, tonos azul y nácar"},
    {"frame", "espinas", "marco de avatar de zarzas con espinas y florecillas de plata, tonos verdes"},
    {"frame", "umbral", "marco de avatar de sombra con lunas, tonos violeta y negro"},
    {"frame", "oro_viejo", "marco de avatar de filigrana dorada de baraja antigua"},
    {"frame", "vidriera", "marco de avatar de vidriera de colores con cristales"},
    {"frame", "cartomante", "marco de avatar con cartas, velas y un ojo, estilo cartomante"},
    {"frame", "arcano", "marco de avatar con símbolos de los arcanos del tarot girando, dorado y violeta"},
    {"card_back", "brasas", "dorso de carta de ascuas sobre ceniza oscura, filetes dorados"},
    {"card_back", "marea", "dorso de carta de nácar y espuma, filetes dorados"},
    {"card_back", "zarza", "dorso de carta de hojas y espinas entrelazadas, filetes dorados"},
    {"card_back", "eclipse", "dorso de carta con luna negra y corona de luz, filetes dorados"},
    {"card_back", "tarot_dorado", "dorso de carta de tarot en oro con simetría ornamental"},
    {"card_back", "constelaciones", "dorso de carta con un cielo estrellado y constelaciones"},
    {"emblem", "llama", "emblema pequeño: llama (opcional: ya se usa el icono de Ascuas)"},
    {"emblem", "gota", "emblema pequeño: gota (opcional: ya se usa el icono de Marea)"},
    {"emblem", "hoja", "emblema pequeño: hoja (opcional: ya se usa el icono de Zarza)"},
    {"emblem", "luna_negra", "emblema pequeño: luna negra (opcional: ya se usa el icono de Eclipse)"},
    {"emblem", "yunque", "emblema pequeño: yunque (opcional)"},
    {"emblem", "calavera", "emblema pequeño: calavera (opcional)"},
    {"emblem", "estrella", "emblema pequeño: estrella de cuatro puntas (opcional)"},
    {"emblem", "corona", "emblema pequeño: corona (opcional)"},
    {"background", "tienda_velas", "fondo de perfil 16:9: puesto del mercader con lámparas (opcional: ya se usa la escena del Bazar)"},
    {"background", "carro_gitano", "fondo de perfil 16:9: carromato en el bosque bajo la luna (opcional)"},
    {"background", "torre_luna", "fondo de perfil 16:9: torre con escalera de caracol y luna (opcional)"},
    {"background", "biblioteca", "fondo de perfil 16:9: biblioteca con sillones y globo (opcional)"},
    {"background", "archivo_marino", "fondo de perfil 16:9: biblioteca sumergida (opcional)"},
    {"background", "tesoro", "fondo de perfil 16:9: cofre del tesoro abierto (opcional)"},
}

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
function Cos.cardBack(id, cx, cy, w, a, o)
    a = a or 1
    local img = id and Cos.image(id)
    if not img then
        V.back(cx, cy, w, {alpha = a, shadow = (o and o.shadow) ~= false})
        return false
    end
    local h = w * 7 / 5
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

-- Tarjeta de perfil: fondo, avatar con marco, nombre, título y emblema. `eq` = {frame, title, card_back, emblem, background}
-- (ids); `items` = función id -> item del catálogo (para el nombre del título). name: nombre ya recortado.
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
    local nameW = emb and (tw - er * 2 - 8) or tw
    UI.userText(UI.fit(name or "...", "display", 22, nameW), tx, ay + 6, "display", 22, T.paper, nameW)
    if emb then Cos.emblem(eq.emblem, tx + nameW + 8 + er, ay + 6 + 14, er, a) end
    if eq.title then
        local it = itemOf and itemOf(eq.title)
        local col = Cos.suitColor(it) or T.gold
        T.text(Cos.nameOf(eq.title, it), tx, ay + 40, "ui", 15, col, tw)
    else
        T.text("Sin título", tx, ay + 40, "ui", 15, T.faint, tw)
    end
end

return Cos
