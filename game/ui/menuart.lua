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
    local s = math.min(700 / iw, (mob and 210 or 240) / ih)   -- (logo recortado a su contenido: algo más grande que antes)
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

-- ¿Hay nubes? (entonces el menú no pone cartas flotantes a los lados: las nubes son el marco)
function M.hasClouds() return (load(M.PATHS.left) or load(M.PATHS.right)) and true or false end

-- Decoración que flota entre las nubes: estrellitas que titilan y motas doradas, en tres profundidades (parallax con el ratón).
local DECO = {}
for i = 1, 26 do
    local side = i % 2 == 0 and 1 or -1
    DECO[i] = {side = side, x = .04 + (i * 0.137 % 1) * .3, y = .06 + (i * 0.291 % 1) * .88, d = 1 + i % 3,
        r = 3 + (i * 7 % 5), ph = i * 1.31, star = i % 3 ~= 0}
end

local function drawDeco(app, t, e, depthPx)
    for _, d in ipairs(DECO) do
        local px, py = depthPx(d.d)
        local x = d.side < 0 and (T.X0 + d.x * T.W * .9) or (T.X1 - d.x * T.W * .9)
        local y = d.y * T.H + math.sin(t * (.5 + d.d * .2) + d.ph) * (6 + d.d * 3) + py
        x = x + math.sin(t * .3 + d.ph) * 5 + px
        local tw = .55 + .45 * math.sin(t * (1.6 + d.d * .4) + d.ph * 2)
        if d.star then
            T.star(x, y, d.r * (.8 + .25 * tw), d.d == 3 and T.gold or {1, .88, .7}, e * (.35 + .55 * tw))
        else
            T.glow(x, y, d.r * 3, {1, .62, .35}, e * .35 * tw)
        end
    end
end

-- Nubes de los lados. k = entrada 0..1 (entran deslizándose desde el lateral y se funden). Flotan despacio y, con el ratón,
-- se mueven en capas: una capa de nubes al fondo (más oscura, se mueve poco), la decoración en medio y las nubes delante.
function M.clouds(app, k)
    local L, R = load(M.PATHS.left), load(M.PATHS.right)
    if not (L or R) or k <= 0 then return end
    local t = motionOn(app) and app.t or 0
    local mx, my = I.par(app, 1)          -- -1..1 (cero sin ratón o sin movimiento)
    local function depthPx(dd) return mx * (6 + dd * 7), my * (4 + dd * 4) end
    local e = 1 - (1 - math.min(1, k)) ^ 3
    local old = T.gAlpha
    local function layer(back)
        for side = -1, 1, 2 do
            local im = side < 0 and L or R
            if im then
                local iw, ih = im:getDimensions()
                local s = (back and 640 or 760) / ih
                local w, h = iw * s, ih * s
                local ph = side * 1.7 + (back and 2.1 or 0)
                local fx = math.sin(t * .17 + ph) * 14
                local fy = math.sin(t * .23 + ph * 1.3) * 8
                local br = 1 + .015 * math.sin(t * .31 + ph)
                local dx, dy = depthPx(back and 0 or 3)
                local x = side < 0 and (T.X0 - w * (back and .02 or .12) + fx) or (T.X1 - w + w * (back and .02 or .12) + fx)
                x = x + side * (1 - e) * w * .75 + dx + (back and side * -40 or 0)
                local y = (back and -10 or -30) + fy + dy + (back and 40 or 0)
                T.gAlpha = old * e
                if back then g.setColor(.55, .38, .5, e * old * .85) else g.setColor(1, 1, 1, e * old) end
                -- la de atrás, en espejo vertical para que no se repita la misma forma
                g.draw(im, x + w / 2, y + h / 2, 0, s * br, s * br * (back and -1 or 1), iw / 2, ih / 2)
            end
        end
    end
    layer(true)
    T.gAlpha = old
    drawDeco(app, t, e * old, depthPx)
    layer(false)
    T.gAlpha = old
end

return M
