-- Imágenes opcionales del menú principal (offline y online) y su composición: logo grande centrado arriba, nubes a izquierda y
-- derecha enmarcando, botones centrados debajo. Todo es opcional (si falta un archivo se usa lo de siempre):
--   art/ui/logo_vesperial.png          logo del juego normal (PNG con fondo transparente, ~2000x800, proporción 5:2 o similar)
--   art/ui/logo_vesperial_online.png   logo de Vesperial Online (igual; con el rótulo ONLINE ya dibujado)
--   art/ui/nubes_izq.png / nubes_der.png   nubes de cada lado (fondo transparente, ~900x1000; los bordes que tocan el lateral
--                                      de la pantalla pueden ir cortados, el resto debe fundirse a transparente)
-- Se cargan una vez, con filtro lineal y mipmaps (suaves, sin pixelar). Con la opción de movimiento apagada todo queda quieto.
local T = require("ui.theme")
local I = require("ui.idle")
local g = love.graphics

local M = {}
M.PATHS = {logo = "art/ui/logo_vesperial.png", online = "art/ui/logo_vesperial_online.png",
    left = "art/ui/nubes_izq.png", right = "art/ui/nubes_der.png"}

local imgs = {}
local function load(path)
    local im = imgs[path]
    if im == nil then
        im = false
        if love.filesystem.getInfo(path) then
            local ok, i = pcall(g.newImage, path, {mipmaps = true})
            if not ok or not i then ok, i = pcall(g.newImage, path) end
            if ok and i then
                pcall(function() i:setFilter("linear", "linear") end)
                pcall(function() i:setMipmapFilter("linear", 0) end)
                im = i
            end
        end
        imgs[path] = im
    end
    return im
end

-- Carga las cuatro imágenes opcionales de golpe (pantalla de carga: así no hay tirón al verlas por primera vez).
function M.preload()
    for _, p in pairs(M.PATHS) do load(p) end
end

-- Logo nuevo (o nil si no existe el archivo).
function M.logo(online) return load(online and M.PATHS.online or M.PATHS.logo) or nil end

local function motionOn(app) return not (app.data and app.data.options) or app.data.options.motion ~= false end
M.motionOn = motionOn

-- Rectángulo del logo (coordenadas virtuales): centrado en x, pegado arriba. s = escala de la imagen.
function M.rect(app, img)
    local iw, ih = img:getDimensions()
    local mob = app.mobile
    local s = math.min(640 / iw, (mob and 216 or 236) / ih)
    local w, h = iw * s, ih * s
    return {x = T.W / 2 - w / 2, y = mob and 14 or 24, w = w, h = h, s = s}
end

-- Respiración del logo: desplazamiento vertical y escala (alrededor de su centro).
function M.breath(app)
    if not motionOn(app) then return 0, 1 end
    return math.sin(app.t * 1.3) * 3, 1 + .012 * math.sin(app.t * 1.1)
end

-- Dónde empiezan los botones: debajo del logo.
function M.buttonsY(app, rect)
    local mob = app.mobile
    return math.max(mob and 250 or 270, rect.y + rect.h + 12)
end

-- Luz detrás del logo: elipse suave (imagen radial T.glowImg, que llega a 0 en el borde: sin cortes cuadrados).
function M.glow(cx, cy, rx, ry, col, a)
    if a <= 0 or not T.glowImg then return end
    local mode = g.getBlendMode()
    g.setBlendMode("add")
    T.color(col, a)
    g.draw(T.glowImg, cx, cy, 0, rx / 32, ry / 32, 32, 32)
    g.setBlendMode(mode)
end

-- Nubes de los lados. k = entrada 0..1 (entran deslizándose desde el lateral y se funden). Flotan despacio.
function M.clouds(app, k)
    local L, R = load(M.PATHS.left), load(M.PATHS.right)
    if not (L or R) or k <= 0 then return end
    local t = motionOn(app) and app.t or 0
    local px, py = I.par(app, 2.4)
    local e = 1 - (1 - math.min(1, k)) ^ 3
    local old = T.gAlpha
    for side = -1, 1, 2 do
        local im = side < 0 and L or R
        if im then
            local iw, ih = im:getDimensions()
            local s = math.min(520 / ih, 470 / iw)
            local w, h = iw * s, ih * s
            local ph = side * 1.7
            local fx = math.sin(t * .17 + ph) * 16
            local fy = math.sin(t * .23 + ph * 1.3) * 7
            local br = 1 + .018 * math.sin(t * .31 + ph)
            -- pegada al lateral de la pantalla (también en pantallas más anchas) y algo metida fuera
            local x = side < 0 and (T.X0 - w * .06 + fx) or (T.X1 - w + w * .06 + fx)
            x = x + side * (1 - e) * w * .75 + px * side * .6
            local y = -30 + fy + py
            T.gAlpha = old * e
            g.setColor(1, 1, 1, e * old)
            g.draw(im, x + w / 2, y + h / 2, 0, s * br, s * br, iw / 2, ih / 2)
        end
    end
    T.gAlpha = old
end

return M
