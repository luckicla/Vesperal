-- Fotos de perfil de otros jugadores (Storage, bucket avatars) con caché en memoria.
-- Sin foto (o mientras baja): la inicial del nombre sobre un fondo del color del jugador.
-- La foto propia sale de perfil.png (la misma que usa el juego normal); aquí solo están las ajenas.
require("online.i18n")
local T = require("ui.theme")
local Api = require("online.api")
local UI = require("online.ui")
local g = love.graphics

local Av = {}

local cache = {}          -- avatar_path -> {img, at, loading, failAt}
local active, MAXACTIVE = 0, 2
local queue = {}
local TTL = 600           -- una foto se vuelve a pedir tras 10 min (el nombre del objeto no cambia al cambiar la foto)
local RETRY = 60
local RES = 40

local function now() return love.timer.getTime() end

-- Reduce una imagen a RES x RES (recorte cuadrado centrado, media de 4 muestras) para el aspecto pixel art.
local function pixelate(src)
    local sw, sh = src:getDimensions()
    local side = math.min(sw, sh)
    local ox, oy = (sw - side) / 2, (sh - side) / 2
    local out = love.image.newImageData(RES, RES)
    local step = side / RES
    for j = 0, RES - 1 do
        for i = 0, RES - 1 do
            local r, gg, b = 0, 0, 0
            for _, d in ipairs({{.25, .25}, {.75, .25}, {.25, .75}, {.75, .75}}) do
                local sx = math.min(sw - 1, math.floor(ox + (i + d[1]) * step))
                local sy = math.min(sh - 1, math.floor(oy + (j + d[2]) * step))
                local r2, g2, b2 = src:getPixel(sx, sy)
                r, gg, b = r + r2, gg + g2, b + b2
            end
            out:setPixel(i, j, r / 4, gg / 4, b / 4, 1)
        end
    end
    local ok, im = pcall(g.newImage, out)
    if ok then im:setFilter("nearest", "nearest"); return im end
end

local function pump()
    while active < MAXACTIVE and #queue > 0 do
        local path = table.remove(queue, 1)
        local e = cache[path]
        if e then
            active = active + 1
            Api.avatar_download(path, function(ok, bytes)
                active = active - 1
                e.loading = false
                if ok then
                    local okI, img = pcall(function()
                        local fd = love.filesystem.newFileData(bytes, "avatar.png")
                        return pixelate(love.image.newImageData(fd))
                    end)
                    if okI and img then e.img, e.at, e.failAt = img, now(), nil
                    else e.failAt = now() end
                else
                    e.failAt = now()
                end
                pump()
            end)
        end
    end
end

-- Imagen ya pixelada de la foto (o nil si no hay o todavía baja). Lanza la descarga si hace falta.
function Av.image(path)
    if type(path) ~= "string" or path == "" or not Api.available() then return nil end
    local e = cache[path]
    if not e then e = {}; cache[path] = e end
    if not e.loading then
        local stale = e.img and now() - (e.at or 0) > TTL
        local retry = not e.img and (not e.failAt or now() - e.failAt > RETRY)
        if stale or retry then
            e.loading = true
            queue[#queue + 1] = path
            pump()
        end
    end
    return e.img
end

function Av.forget(path) if path then cache[path] = nil else cache = {} end end

-- Colores de fondo de la inicial (derivados del nombre, con la paleta del juego).
local TINTS = {{.34,.20,.46}, {.18,.30,.50}, {.46,.22,.22}, {.20,.40,.30}, {.46,.34,.16}, {.30,.22,.50}}
local function tint(name)
    local h = 0
    for i = 1, #name do h = (h * 31 + name:byte(i)) % 997 end
    return TINTS[h % #TINTS + 1]
end

-- Primera letra (en mayúscula) de un nombre.
function Av.initial(name)
    name = tostring(name or "?")
    local c = name:match("^[%z\1-\127\194-\244][\128-\191]*") or "?"
    return T.upper(c)
end

-- Avatar cuadrado con el marco en píxeles del juego. u = {avatar_path, username, display_name}.
-- Devuelve el tamaño efectivo. hover: 0..1 (borde dorado).
function Av.draw(app, u, x, y, size, alpha, hover)
    local a = alpha or 1
    local img = Av.image(u and u.avatar_path)
    local border = T.mix(T.goldDk, T.gold, hover or 0)
    T.rrect(x - 4, y - 4, size + 8, size + 8, 6, {.04,.02,.06}, a)
    T.rrect(x - 3, y - 3, size + 6, size + 6, 6, border, a)
    T.rrect(x - 1, y - 1, size + 2, size + 2, 4, {.04,.02,.06}, a)
    if img then
        T.drawCover(img, x, y, size, size, a)
    else
        local name = (u and (u.username or u.display_name)) or "?"
        T.rrect(x, y, size, size, 3, tint(name), a)
        T.color({1,1,1}, .08 * a); g.rectangle("fill", x, y, size, math.max(2, size * .08))
        local fs = math.floor(size * .56)
        UI.userText(Av.initial(u and (u.display_name or u.username)), x, y + (size - fs * 1.12) / 2 + 1, "display", fs, T.paper, size, "center", a)
    end
    return size
end

-- Avatar propio: usa la foto del juego (perfil.png) si existe.
function Av.drawSelf(app, x, y, size, alpha, hover)
    UI.avatar(app, x, y, size, alpha, hover)
end

-- Punto de presencia (color según el tipo de estado). kind: ver social.lua
local DOT = {
    online = T.green, game = T.blue, launcher = T.violet, lobby = T.gold, match = {1.00, .55, .30}, offline = T.faint,
}
function Av.dot(app, cx, cy, r, kind)
    local col = DOT[kind] or T.faint
    T.color({.03,.02,.05}); g.circle("fill", cx, cy, r + 2.5, 20)
    T.color(col, kind == "offline" and .8 or 1); g.circle("fill", cx, cy, r, 20)
    if kind ~= "offline" then T.color({1,1,1}, .25); g.circle("fill", cx - r * .3, cy - r * .3, r * .35, 12) end
end
Av.DOT = DOT

return Av
