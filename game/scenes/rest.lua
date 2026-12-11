-- Hoguera: un claro de noche con fuego, y tres cosas que hacer (Descansar y dos al azar).
-- Todo el paisaje se pinta con primitivas: una rejilla de píxeles (x3) generada una vez, el
-- shader de fuego, luces aditivas, humo, chispas y luciérnagas.
local T = require("ui.theme")
local V = require("ui.cardview")
local B = require("ui.backdrop")
local U = require("ui.common")
local X = require("ui.fx")
local K = require("data.content")
local C = require("data.cards")
local P = require("data.poker")
local R = require("logic.run")
local g = love.graphics
local CP = require("ui.cardpick")
local S = {}

-- Geometría -------------------------------------------------------------
local PXS = 3                                   -- tamaño de cada píxel del paisaje
local GW, GH = 368, 104                         -- rejilla del paisaje
local SX, SY, SW, SH = 88, 84, GW * PXS, GH * PXS
local FGX, FGY = 184, 88                        -- centro de la hoguera en la rejilla
local FCX, FBY = SX + FGX * PXS, SY + FGY * PXS -- ... y en pantalla
local PW, PH, PY = 352, 196, 424                -- paneles de opción
local PXL = {SX, SX + 376, SX + 752}

local AMB = {
    "Las llamas crepitan y, a lo lejos, un búho decide no preguntar.",
    "El viento trae olor a pino y a ceniza fría.",
    "Alguien dejó una manta doblada junto a los troncos. Nadie la reclama.",
    "La luna escucha en silencio mientras el fuego cuenta sus viejas historias.",
    "Un grillo afina su violín entre las raíces.",
    "Las sombras bailan sobre los árboles. Esta noche son amables.",
    "Huele a resina, a pan duro y a promesas sin cumplir.",
    "Entre las brasas parpadea, un segundo, la silueta de una carta.",
}

local function clamp(v, a, b) return v < a and a or (v > b and b or v) end
local function lerp(a, b, t) return a + (b - a) * t end
local function mixc(c1, c2, t) return {lerp(c1[1], c2[1], t), lerp(c1[2], c2[2], t), lerp(c1[3], c2[3], t)} end
local function rnd(a, b) return a + love.math.random() * (b - a) end

-- Fuego en pixel art con shader: ruido fractal que sube, forma de llama, paleta de 5 tonos y
-- un núcleo amarillo cálido. Cada llamada puede llevar su propio desfase de tiempo.
local FIRE_SRC = [[
extern number time;
extern vec2 size;
extern number pix;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
    vec2 i = floor(p); vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
    float v = 0.0; float a = 0.5;
    for (int i = 0; i < 5; i++) { v += a * noise(p); p *= 2.03; a *= 0.5; }
    return v;
}
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
    vec2 cell = floor(tc * size / pix);
    vec2 uv = cell * pix / size;                      // rejilla de píxeles
    float x = (uv.x - 0.5) * 2.0;
    float y = 1.0 - uv.y;                             // 0 abajo, 1 arriba
    float n = fbm(vec2(x * 3.0, y * 3.6 - time * 2.6));
    float n2 = fbm(vec2(x * 6.0 + 3.0, y * 6.0 - time * 4.0));
    float sway = sin(time * 2.3 + y * 5.0) * 0.06 * y;
    float d = abs(x + (n - 0.5) * 0.35 * y + sway);   // la llama se mece
    float shape = 1.0 - d * (1.9 + y * 1.2) - y * 1.25 + n * 0.9 + n2 * 0.3 - 0.45;
    float dith = (hash(cell) - 0.5) * 0.10;           // bordes con grano de píxel
    float f = clamp(shape * 1.15 + dith, 0.0, 1.0);
    vec3 c; float a = 1.0;
    if (f < 0.10) { a = 0.0; c = vec3(0.0); }
    else if (f < 0.24) { c = vec3(0.42, 0.05, 0.08); }
    else if (f < 0.40) { c = vec3(0.80, 0.16, 0.06); }
    else if (f < 0.58) { c = vec3(0.98, 0.46, 0.08); }
    else if (f < 0.80) { c = vec3(1.00, 0.76, 0.22); }
    else { c = vec3(1.00, 0.88, 0.46); }                     // núcleo cálido, nunca blanco
    return vec4(c, a) * color;
}
]]
local fireShader, white
function S.drawFire(app, cx, by, w, h, toff)
    if fireShader == nil then
        local ok, sh = pcall(g.newShader, FIRE_SRC)
        fireShader = ok and sh or false
        local id = love.image.newImageData(1, 1); id:setPixel(0, 0, 1, 1, 1, 1)
        white = g.newImage(id)
    end
    if not fireShader then return end
    fireShader:send("time", app.t + (toff or 0))
    fireShader:send("size", {w, h})
    fireShader:send("pix", 3)
    local prev = g.getShader()
    g.setShader(fireShader)
    T.color({1,1,1})
    g.draw(white, cx - w / 2, by - h, 0, w, h)
    g.setShader(prev)
end

-- Paisaje en pixel art (rejilla GW x GH) -------------------------------------
local scene   -- {back, front, tw} o false si falla

local function buildScene()
    local seed = 20261206
    local function rn() seed = (seed * 16807) % 2147483647; return seed / 2147483647 end
    local back = love.image.newImageData(GW, GH)
    local front = love.image.newImageData(GW, GH)
    local function put(img, x, y, c, a)
        x, y = math.floor(x), math.floor(y)
        if x >= 0 and x < GW and y >= 0 and y < GH then img:setPixel(x, y, c[1], c[2], c[3], a or 1) end
    end
    local function tint(img, x, y, c, t)
        x, y = math.floor(x), math.floor(y)
        if x >= 0 and x < GW and y >= 0 and y < GH then
            local r, gg, b = img:getPixel(x, y)
            img:setPixel(x, y, lerp(r, c[1], t), lerp(gg, c[2], t), lerp(b, c[3], t), 1)
        end
    end
    local BAY = {0,8,2,10, 12,4,14,6, 3,11,1,9, 15,7,13,5}
    local function bayer(x, y) return (BAY[(y % 4) * 4 + (x % 4) + 1] + .5) / 16 end

    -- cielo con degradado tramado
    local SKY = {{.03,.03,.10}, {.06,.05,.17}, {.10,.07,.24}, {.17,.10,.30}, {.28,.14,.34}, {.44,.21,.36}}
    for y = 0, GH - 1 do
        local pos = clamp(y / 70, 0, 1) * (#SKY - 1)
        local i = math.floor(pos); if i > #SKY - 2 then i = #SKY - 2 end
        local fr = pos - i
        for x = 0, GW - 1 do
            put(back, x, y, SKY[i + (fr > bayer(x, y) and 2 or 1)])
        end
    end
    -- estrellas (algunas titilan después, con luz aditiva)
    local tw = {}
    for _ = 1, 100 do
        local x, y = math.floor(rn() * GW), math.floor(rn() ^ 1.5 * 54)
        local b = .45 + rn() * .55
        local k = rn()
        local c = k < .6 and {b, b, b * .92} or (k < .85 and {b * .8, b * .9, b} or {b, b * .8, b * .6})
        put(back, x, y, c)
        if rn() < .12 then
            put(back, x - 1, y, c, 1); put(back, x + 1, y, c, 1); put(back, x, y - 1, c, 1); put(back, x, y + 1, c, 1)
            if #tw < 14 and y < 44 and math.abs(x - 300) > 22 then tw[#tw+1] = {x, y} end
        end
    end
    -- nubes largas y finas
    for _, cl in ipairs({{70, 30, 38, 2}, {250, 40, 44, 2}, {320, 16, 26, 2}, {150, 48, 30, 1.6}}) do
        for dy = -3, 3 do
            for dx = -cl[3], cl[3] do
                local d = (dx / cl[3]) ^ 2 + (dy / cl[4]) ^ 2
                if d < 1 and (1 - d) > bayer(cl[1] + dx, cl[2] + dy) * .9 then
                    tint(back, cl[1] + dx, cl[2] + dy, {.34,.22,.50}, .55)
                end
            end
        end
    end
    -- luna con cráteres
    local MX, MY, MR = 300, 24, 12
    local craters = {{-4, -5, 2.4}, {4, 3, 3}, {-6, 4, 1.6}, {3, -7, 1.5}, {-1, 8, 1.4}}
    for dy = -MR, MR do
        for dx = -MR, MR do
            local d2 = dx * dx + dy * dy
            if d2 <= MR * MR then
                local c = {.96,.94,.84}
                if (dx - dy) * .6 / MR > .42 then c = {.82,.80,.70} end
                if d2 > (MR - 1) * (MR - 1) then c = mixc(c, {.78,.77,.70}, .5) end
                for _, cr in ipairs(craters) do
                    if (dx - cr[1]) ^ 2 + (dy - cr[2]) ^ 2 <= cr[3] * cr[3] then c = mixc(c, {.66,.64,.58}, .75) end
                end
                put(back, MX + dx, MY + dy, c)
            end
        end
    end
    -- montañas lejanas con nieve y neblina
    for x = 0, GW - 1 do
        local r = (1 - math.abs(math.sin(x * .021 + .8))) ^ 1.4 * .65 + (1 - math.abs(math.sin(x * .057 + 2.1))) ^ 2 * .35
        local top = math.floor(64 - r * 26)
        for y = top, 76 do
            local k = math.floor(clamp((y - top) / 22, 0, 1) * 4) / 4
            local c = mixc({.17,.13,.32}, {.38,.20,.38}, k * .85)
            if top < 47 and y - top < 3 + (x % 3) then c = {.66,.64,.84}
            elseif y == top then c = {.42,.35,.60} end
            put(back, x, y, c)
        end
    end
    -- colinas más cercanas
    for x = 0, GW - 1 do
        local top = math.floor(69 - 7 * (.5 + .5 * math.sin(x * .02 + 3.1)) - 4 * (.5 + .5 * math.sin(x * .055 + 1.3)))
        for y = top, 80 do put(back, x, y, y == top and {.17,.14,.30} or {.08,.07,.17}) end
    end

    -- pinos de silueta; los que están cerca de la hoguera reciben un borde cálido
    local function pine(img, cx, by, h, col)
        local dist = math.abs(cx - FGX)
        local warm = h >= 30 and clamp(1 - dist / 170, 0, 1) * .7 or 0
        local side = cx < FGX and 1 or -1
        for r = 0, h - 1 do
            local hw = r < 2 and 0 or (math.floor(r * .34) + ((r % 4) < 2 and 1 or 0))
            for x = -hw, hw do
                local c = col
                if hw > 1 and warm > 0 and x * side == hw then c = mixc(col, {.62,.26,.09}, warm) end
                put(img, cx + x, by - h + r, c)
            end
        end
        for r = 0, 2 do put(img, cx, by + r, col); put(img, cx + 1, by + r, col) end
    end
    local x = -4
    while x < GW + 4 do
        local mid = math.abs(x - FGX) < 62
        if not (mid and rn() < .88) then
            pine(back, math.floor(x), 72 + math.floor(rn() * 3), math.floor(13 + rn() * 12), mixc({.05,.05,.13}, {.09,.08,.19}, rn()))
        end
        x = x + 7 + rn() * 8
    end

    -- suelo
    local function groundY(gx) return 74 + math.floor(1.5 * math.sin(gx * .04)) end
    for gx = 0, GW - 1 do
        for y = groundY(gx), GH - 1 do
            local t = (y - groundY(gx)) / (GH - groundY(gx))
            local c = mixc({.11,.10,.17}, {.04,.035,.06}, t ^ .8)
            if rn() < .07 then c = mixc(c, {.22,.20,.30}, .25) end
            local d = ((gx - FGX) / 76) ^ 2 + ((y - 90) / 12) ^ 2   -- claro de tierra alrededor del fuego
            if d < 1 and (1 - d) > bayer(gx, y) * .9 then c = mixc(c, {.22,.13,.10}, .75) end
            put(back, gx, y, c)
        end
    end
    -- hierba y florecillas lunares fuera del claro
    for _ = 1, 150 do
        local gx, y = math.floor(rn() * GW), 76 + math.floor(rn() * 28)
        if ((gx - FGX) / 80) ^ 2 + ((y - 90) / 14) ^ 2 > 1 then
            local c = {.07,.14,.14}
            put(back, gx, y, c); put(back, gx, y - 1, c); put(back, gx - 1, y - 2, c); put(back, gx + 1, y - 2, c)
        end
    end
    for _ = 1, 16 do
        local gx, y = math.floor(rn() * GW), 80 + math.floor(rn() * 22)
        if ((gx - FGX) / 80) ^ 2 + ((y - 90) / 14) ^ 2 > 1 then put(back, gx, y, rn() < .5 and {.74,.66,.96} or {.96,.86,.62}) end
    end

    -- árboles grandes de los bordes (más oscuros, casi negros)
    for _, t in ipairs({{14, 98, 74}, {42, 96, 58}, {66, 92, 40}, {353, 98, 76}, {326, 96, 60}, {301, 92, 42}}) do
        pine(back, t[1], t[2], t[3], {.025,.022,.055})
    end

    -- ceniza y brasas bajo la hoguera
    for dy = -5, 5 do
        for dx = -26, 26 do
            local d = (dx / 25) ^ 2 + (dy / 5) ^ 2
            if d < 1 then put(back, FGX + dx, 89 + dy, mixc({.05,.03,.04}, {.12,.08,.08}, rn() * .6)) end
        end
    end
    for _ = 1, 46 do
        local dx, dy = rnd(-15, 15), rnd(-2.5, 2.5)
        if (dx / 15) ^ 2 + (dy / 2.6) ^ 2 < 1 then
            put(back, FGX + dx, 89 + dy, rn() < .5 and {.95,.38,.08} or {.70,.16,.06})
        end
    end

    -- piedras del círculo (las de atrás, bajo los troncos; las de delante, sobre el fuego)
    local nst = 15
    for i = 0, nst - 1 do
        local a = i / nst * math.pi * 2 + .2
        local sx = FGX + math.cos(a) * 41 + rnd(-1, 1)
        local sy = 89 + math.sin(a) * 9.5
        local img = math.sin(a) < 0 and back or front
        local w, h = 8 + math.floor(rn() * 3), 5 + math.floor(rn() * 2)
        local inward = FGX - sx > 0 and 1 or -1
        for dy = 0, h - 1 do
            for dx = 0, w - 1 do
                local corner = (dx == 0 or dx == w - 1) and (dy == 0 or dy == h - 1)
                if not corner then
                    local edge = dx == 0 or dx == w - 1 or dy == h - 1 or dy == 0
                    local c
                    if edge then c = {.07,.06,.11}
                    elseif dy == 1 then c = {.54,.52,.64}
                    elseif dy == h - 2 then c = {.22,.20,.30}
                    else c = {.37,.35,.47} end
                    local lit = (inward > 0 and dx >= w - 2) or (inward < 0 and dx <= 1)
                    if lit and dy < h - 1 then c = mixc(c, {.98,.52,.20}, edge and .25 or .55) end
                    put(img, sx + dx - w / 2, sy + dy - h / 2, c)
                end
            end
        end
    end

    -- troncos
    local function logSeg(img, x0, y0, x1, y1, th, hot)
        local dx = x1 - x0
        local slope = (y1 - y0) / dx
        local sgn = dx > 0 and 1 or -1
        for i = 0, math.abs(dx) do
            local lx = x0 + i * sgn
            local yc = y0 + (lx - x0) * slope
            local near = hot and math.abs(lx - FGX) < 15
            for k = -1, th do
                local y = math.floor(yc - th / 2) + k
                local c
                if k == -1 or k == th then c = {.09,.05,.05}
                elseif k == 0 then c = {.54,.33,.17}
                elseif k >= th - 1 then c = {.18,.10,.07}
                elseif k == th - 2 then c = {.26,.15,.09}
                else c = {.38,.23,.12} end
                if k >= 0 and k < th then
                    if rn() < .10 then c = mixc(c, {.10,.05,.04}, .5) end
                    if near then
                        c = mixc(c, {.10,.05,.05}, .65)
                        if rn() < .14 then c = {.96,.42,.10} end
                    end
                end
                put(img, lx, y, c)
            end
        end
        -- tapa cortada con anillos en el extremo exterior
        local ey = math.floor(y0 - th / 2)
        for k = 0, th - 1 do
            local rim = k == 0 or k == th - 1
            put(img, x0 - sgn, ey + k, rim and {.40,.26,.14} or {.78,.58,.34})
            put(img, x0, ey + k, (k == math.floor(th / 2)) and {.52,.35,.19} or {.86,.66,.40})
        end
    end
    logSeg(back, 214, 93, 172, 80, 6, true)
    logSeg(back, 154, 93, 196, 80, 6, true)
    -- tronco-banco a la izquierda y un fardo a la derecha
    logSeg(back, 100, 95, 134, 95, 6, false)
    for dy = -4, 4 do
        for dx = -8, 8 do
            if (dx / 8) ^ 2 + (dy / 4) ^ 2 < 1 then
                local c = dy < -1 and {.46,.32,.20} or {.28,.19,.13}
                if dx == 0 then c = {.15,.10,.08} end
                put(back, 252 + dx, 92 + dy, c)
            end
        end
    end
    -- tronco de delante, ya en primer plano
    logSeg(front, 166, 95, 202, 95, 5, false)

    -- hierba alta del primer plano
    for gx = 0, GW - 1, 2 do
        local near = math.abs(gx - FGX) < 58
        local h = math.floor(2 + rn() * (near and 2 or 6))
        for k = 0, h - 1 do put(front, gx + (k > 3 and 1 or 0), GH - 1 - k, k == h - 1 and {.05,.07,.10} or {.02,.02,.04}) end
    end

    local a, b = g.newImage(back), g.newImage(front)
    a:setFilter("nearest", "nearest"); b:setFilter("nearest", "nearest")
    return {back=a, front=b, tw=tw}
end

-- Luz elíptica aditiva.
local function glowE(x, y, rx, ry, c, a)
    local mode = g.getBlendMode()
    g.setBlendMode("add")
    T.color(c, a)
    g.draw(T.glowImg, x, y, 0, rx / 32, ry / 32, 32, 32)
    g.setBlendMode(mode)
end
local function addRect(x, y, w, h, c, a)
    local mode = g.getBlendMode()
    g.setBlendMode("add")
    T.color(c, a)
    g.rectangle("fill", x, y, w, h)
    g.setBlendMode(mode)
end

-- Oscilación del fuego (intensidad de la luz); sube un momento tras elegir.
local function flicker(app)
    local t = app.t
    local f = 1 + .10 * math.sin(t * 7.1) + .06 * math.sin(t * 12.7 + 1.3) + .04 * math.sin(t * 23.3)
    if S.pulse then f = f + .6 * math.max(0, 1 - (t - S.pulse) / 1.4) end
    return f
end

function S.drawScene(app)
    local t = app.t
    local fl = flicker(app)
    if scene == nil then
        local ok, res = pcall(buildScene)
        scene = ok and res or false
    end
    -- marco: sombra y fondo
    T.rrect(SX - 14, SY - 14, SW + 28, SH + 28, 8, {.02,.01,.04}, .9)
    if not scene then
        T.color({.05,.04,.10}); g.rectangle("fill", SX, SY, SW, SH)
    else
        T.color({1,1,1}); g.draw(scene.back, SX, SY, 0, PXS, PXS)
        -- estrellas que titilan y halo de la luna
        for i, s in ipairs(scene.tw) do
            local a = .15 + .85 * math.sin(t * 1.6 + i * 1.9) ^ 2
            addRect(SX + s[1] * PXS - 3, SY + s[2] * PXS - 3, 3, 3, {.8,.85,1}, a * .8)
        end
        T.glow(SX + 300 * PXS + 1, SY + 24 * PXS + 1, 96, {.62,.68,1}, .26 + .03 * math.sin(t * .7))
        T.glow(SX + 300 * PXS + 1, SY + 24 * PXS + 1, 200, {.40,.45,.85}, .12)
    end

    U.scissorVirtual(SX, SY, SW, SH)
    -- el resplandor del fuego ilumina árboles y suelo
    glowE(FCX, FBY - 36, 470, 190, {1,.46,.16}, .20 * fl)
    glowE(FCX, FBY + 4, 360, 64, {1,.56,.22}, .55 * fl)
    T.glow(FCX, FBY - 44, 170, {1,.62,.28}, .36 * fl)
    -- humo suave que sube, primero cálido y luego azulado
    for i = 0, 6 do
        local ph = (t * .085 + i / 7) % 1
        local x = FCX + math.sin(ph * 6 + i * 1.7) * 16 * ph + ph * 34
        local y = FBY - 120 - ph * 190
        T.glow(x, y, 18 + ph * 46, mixc({.95,.55,.30}, {.50,.46,.64}, math.min(1, ph * 1.4)), math.sin(ph * math.pi) * .17)
    end
    -- llamas: una grande y dos pequeñas a los lados
    S.drawFire(app, FCX - 38, FBY + 2, 62, 84, 1.7)
    S.drawFire(app, FCX + 40, FBY + 4, 66, 90, 3.1)
    S.drawFire(app, FCX, FBY - 2, 150, 176, 0)
    -- brasas vivas sobre los troncos
    for i, p in ipairs({{170,84},{176,82},{192,83},{199,85},{164,87},{206,88},{184,86},{180,89},{190,90}}) do
        local a = .35 + .65 * (.5 + .5 * math.sin(t * 3 + i * 2.2))
        addRect(SX + p[1] * PXS, SY + p[2] * PXS, 3, 3, {1,.46,.12}, a * .85 * fl)
    end
    if scene then
        T.color({1,1,1}); g.draw(scene.front, SX, SY, 0, PXS, PXS)
    end
    glowE(FCX, FBY + 14, 220, 40, {1,.5,.2}, .22 * fl)
    -- luciérnagas
    if app.data.options.particles then
        for i = 0, 8 do
            local gx = 30 + i * 38 + math.sin(t * .35 + i * 2.1) * 14
            local gy = 60 + (i % 3) * 9 + math.cos(t * .5 + i * 1.3) * 8
            if math.abs(gx - FGX) > 38 then
                local a = (.5 + .5 * math.sin(t * 1.8 + i * 2.7)) ^ 2
                local x, y = SX + gx * PXS, SY + gy * PXS
                T.glow(x, y, 16, {.7,1,.4}, a * .55)
                addRect(math.floor(x / 3) * 3, math.floor(y / 3) * 3, 3, 3, {.85,1,.55}, a)
            end
        end
    end
    -- viñeta: oscurece los bordes del cuadro
    for k = 0, 5 do
        local a = .20 * (1 - k / 6)
        T.color({0,0,.03}, a)
        g.rectangle("fill", SX + k * 4, SY + k * 4, SW - k * 8, 4)
        g.rectangle("fill", SX + k * 4, SY + SH - k * 4 - 4, SW - k * 8, 4)
        g.rectangle("fill", SX + k * 4, SY + k * 4 + 4, 4, SH - k * 8 - 8)
        g.rectangle("fill", SX + SW - k * 4 - 4, SY + k * 4 + 4, 4, SH - k * 8 - 8)
    end
    T.vgrad(SX, SY, SW, 130, {0,0,.03}, .45)
    g.setScissor()

    S.drawFrame(app, fl)
    -- título y línea de ambiente, sobre el cielo de la izquierda
    T.text("La hoguera", SX + 44, SY + 22, "display", 42, T.gold, 520)
    T.divider(SX + 44, SY + 84, 300, T.gold, .9)
    local run = app.data.run
    local line = AMB[run.restAmb or 1] or AMB[1]
    T.shadowText(line, SX + 44, SY + 98, "italic", 18, {.88,.84,.94}, 440)
end

-- Marco ornamentado: banda de madera con filetes dorados, esquinas, remaches y medallón.
function S.drawFrame(app, fl)
    local function ring(inset, th, c, a)
        T.color(c, a)
        local x, y, w, h = SX - inset, SY - inset, SW + inset * 2, SH + inset * 2
        g.rectangle("fill", x, y, w, th); g.rectangle("fill", x, y + h - th, w, th)
        g.rectangle("fill", x, y + th, th, h - 2 * th); g.rectangle("fill", x + w - th, y + th, th, h - 2 * th)
    end
    ring(12, 12, {.10,.06,.11})
    ring(12, 2, T.goldDk)
    ring(8, 2, T.gold, .9)
    ring(4, 1, {.30,.20,.12})
    ring(0, 1, T.gold, .55)
    -- remaches
    for i = 1, 16 do
        local x = SX + i * (SW / 17)
        T.color(T.goldDk); g.rectangle("fill", x - 2, SY - 8, 4, 4); g.rectangle("fill", x - 2, SY + SH + 4, 4, 4)
    end
    for i = 1, 4 do
        local y = SY + i * (SH / 5)
        T.color(T.goldDk); g.rectangle("fill", SX - 8, y - 2, 4, 4); g.rectangle("fill", SX + SW + 4, y - 2, 4, 4)
    end
    -- esquinas: rombo dorado con brasa
    local function diamond(cx, cy, r, c, a)
        T.color(c, a); g.polygon("fill", cx, cy - r, cx + r, cy, cx, cy + r, cx - r, cy)
    end
    for _, c in ipairs({{SX - 6, SY - 6}, {SX + SW + 6, SY - 6}, {SX - 6, SY + SH + 6}, {SX + SW + 6, SY + SH + 6}}) do
        diamond(c[1], c[2], 13, T.gold)
        diamond(c[1], c[2], 9, {.10,.06,.11})
        diamond(c[1], c[2], 5, T.goldDk)
        glowE(c[1], c[2], 22, 22, {1,.5,.2}, .22 * fl)
        diamond(c[1], c[2], 2.5, {1,.62,.25})
    end
    -- medallón superior con fuego y filigrana
    local mx, my = SX + SW / 2, SY - 3
    for s = -1, 1, 2 do
        T.color(T.gold, .85); g.rectangle("fill", mx + s * 34 - (s < 0 and 120 or 0), my - 1, 120, 2)
        T.color(T.goldDk, .9); g.rectangle("fill", mx + s * 40 - (s < 0 and 90 or 0), my + 4, 90, 1)
        diamond(mx + s * 168, my, 4, T.gold)
        diamond(mx + s * 182, my, 2.5, T.goldDk)
    end
    T.glow(mx, my, 50, {1,.55,.22}, .30 * fl)
    -- art/ui/emblemas/hoguera_insignia.png sustituye al aro y al icono de código
    if not T.drawEmblem("hoguera_insignia", mx, my, 25) then
        T.color({.07,.04,.08}); g.circle("fill", mx, my, 22, 28)
        g.setLineWidth(3); T.color(T.gold); g.circle("line", mx, my, 22, 28)
        g.setLineWidth(1); T.color(T.goldDk); g.circle("line", mx, my, 17, 28)
        if T.image("art/iconos/fire.png") then T.icon("fire", mx, my + 1, 14) else T.icon("star", mx, my, 14, T.gold) end
    end
    -- adornos del lado y de abajo
    for _, p in ipairs({{SX - 6, SY + SH / 2}, {SX + SW + 6, SY + SH / 2}}) do
        diamond(p[1], p[2], 8, T.gold); diamond(p[1], p[2], 4, {.10,.06,.11})
    end
    local bx, by = SX + SW / 2, SY + SH + 6
    T.color(T.gold, .85); g.rectangle("fill", bx - 90, by - 1, 70, 2); g.rectangle("fill", bx + 20, by - 1, 70, 2)
    diamond(bx, by, 7, T.gold); diamond(bx, by, 3.5, {.10,.06,.11})
end

-- Opciones ---------------------------------------------------------------
local function medallion(cx, cy, r, accent, hv, t, enabled)
    if enabled then T.glow(cx, cy, r * 2.2, accent, .16 + .24 * hv + .04 * math.sin(t * 2.2)) end
    T.color({.04,.025,.06}); g.circle("fill", cx, cy, r, 28)
    g.setLineWidth(3); T.color(enabled and accent or T.faint, enabled and .95 or .5); g.circle("line", cx, cy, r, 28)
    g.setLineWidth(1); T.color(T.goldDk, enabled and .8 or .3); g.circle("line", cx, cy, r - 6, 28)
    for i = 0, 3 do
        local a = i * math.pi / 2 + math.pi / 4 + hv * t * .7
        T.color(enabled and T.gold or T.faint, enabled and .9 or .4)
        g.rectangle("fill", math.floor(cx + math.cos(a) * (r + 6)) - 2, math.floor(cy + math.sin(a) * (r + 6)) - 2, 4, 4)
    end
end

local function picon(name, fallback)
    return function(cx, cy, r, enabled)
        local a = enabled and 1 or .4
        if T.image("art/iconos/" .. name .. ".png") then T.icon(name, cx, cy, r, nil, a)
        else T.icon(fallback or "star", cx, cy, r * .9, T.gold, a) end
    end
end

local function healAmount(run)
    return R.restAmount(run)
end

-- id -> aspecto y textos de cada opción
local DEF = {
    rest = {title="Descansar", tag="Curación", color={1,.45,.42}, sound="heal", icon=picon("heart"),
        desc=function(run)
            local v = healAmount(run)
            if v <= 0 then return "Tu vida ya está llena (" .. run.hp .. " / " .. run.max .. "). Puedes dormir igual, pero no te curará nada." end
            local txt = "Recuperas " .. v .. " de vida y quedas en " .. (run.hp + v) .. " / " .. run.max .. "."
            if R.hasRelic(run, "tizon") then txt = txt .. " Tizón de vigilia: +10 fichas." end
            return txt
        end},
    templar = {title="Templar", tag="Mejora", color={1,.66,.28}, sound="rare", icon=picon("yunque", "star"),
        desc=function() return "Elige una carta de tu mazo y mejórala: las criaturas ganan +1/+1; los hechizos, más efecto o menos coste." end},
    meditar = {title="Meditar", tag="Aligerar el mazo", color={.62,.70,1}, sound="confirm", icon=picon("book"),
        desc=function() return "Cierras los ojos y dejas ir una carta. Elige una de tu mazo: se desvanece para siempre." end},
    sonar = {title="Soñar", tag="Carta nueva", color={.78,.62,1}, sound="confirm", icon=picon("luna", "star"),
        desc=function() return "Duermes bajo las estrellas y sueñas con tres cartas. Al despertar te llevas la que elijas." end},
    entrenar = {title="Entrenar", tag="Vida máxima", color={.55,.92,.55}, sound="confirm", icon=picon("sword"),
        desc=function() return "Practicas junto a las brasas hasta el amanecer: +4 de vida máxima y recuperas 4 de vida." end},
    cenizas = {title="Rebuscar en las cenizas", tag="Fichas", color={1,.82,.40}, sound="chips", icon=picon("chip", "coin"),
        desc=function() return "Entre las cenizas brillan monedas de otros viajeros: ganas de 50 a 70 fichas. A veces te quemas los dedos (−3 de vida)." end},
    ofrenda = {title="Ofrenda a la llama", tag="Reliquia", color={1,.40,.30}, sound="rare", icon=picon("fire"),
        desc=function() return "Entregas un poco de ti al fuego: pierdes 8 de vida y las llamas te dan una reliquia al azar." end},
    brasas = {title="Brasas vivas", tag="Mejora doble", color={1,.55,.20}, sound="rare", icon=picon("mana", "star"),
        desc=function() return "Las brasas prenden en tu mazo: dos cartas al azar se mejoran, pero pierdes 5 de vida." end},
    naipe = {title="Naipe de las brasas", tag="Carta de póker", color={.86,.46,1}, sound="confirm", icon=picon("deck", "card"),
        desc=function() return "Barajas tu baraja de póker junto a las llamas y una carta se tiñe de magia: recibes una carta de póker especial." end},
}

local function leave(app)
    local run = app.data.run
    run.stopResult, run.restOpts, run.restAmb, run.restDone, run.restGift, run.restDream = nil, nil, nil, nil, nil, nil
    run.screen = "map"; app:save(); app:go("map")
end

local function finish(app, id, text, gift)
    local run = app.data.run
    local d = DEF[id]
    S.result, S.done, S.gift, S.dream = text, id, gift, nil
    run.stopResult, run.restDone, run.restGift, run.restDream = text, id, gift, nil
    S.pulse = app.t
    X.burst(S.fx, FCX, FBY - 80, d.color, 46, 230, 1, 6)
    X.ring(S.fx, FCX, FBY - 60, 110, d.color, .8)
    app:play(d.sound or "confirm"); app:save()
end

local function act(app, id)
    local run = app.data.run
    if id == "templar" then
        U.openDeck(app, {title="Templar una carta", subtitle="Elige la carta que quieres mejorar.", forced=true, cancel=function() end,
            filter=function(c) return not c.up and C.canUpgrade(c.id) end, pickLabel="Las cartas mejoradas llevan «+» en el nombre.",
            onPick=function(i)
                local card = run.cards[i]
                local name = C.byId[card.id].name
                card.up = true
                finish(app, id, name .. " ahora es " .. name .. "+.", {cards={{id=card.id, up=true}}})
            end})
    elseif id == "meditar" then
        U.openDeck(app, {title="Meditar una carta", subtitle="Elige la carta que dejas ir. No volverá.", forced=true, cancel=function() end,
            pickLabel="Haz clic en la carta que quieras quitar.",
            onPick=function(i)
                local name = C.byId[run.cards[i].id].name
                R.removeCard(run, i)
                finish(app, id, "Dejas ir " .. name .. ". Se desvanece entre el humo y tu mazo queda más ligero.")
            end})
    elseif id == "sonar" then
        run.restDream = run.restDream or R.cardChoices(run, app.data, "elite")
        S.dream = run.restDream
        app:play("tap")
    else
        local text, gift = R.restDo(run, app.data, id)
        finish(app, id, text, gift)
    end
end

-- Un panel de opción: medallón con icono, título, etiqueta, descripción y adornos.
local function option(app, slot, id)
    local d, run = DEF[id], app.data.run
    local x = PXL[slot]
    local ok = id == "rest" or R.restOk(run, id)
    local over = ok and T.inside(x, PY - 10, PW, PH + 10, app.mx, app.my) and not app.blockHover
    local hv = S.hv[slot] or 0
    hv = hv + ((over and 1 or 0) - hv) * math.min(1, app.dt * 14)
    S.hv[slot] = hv
    local e = clamp((app.t - S.t0 - .10 * slot) * 3, 0, 1)
    e = 1 - (1 - e) ^ 3
    local y = PY - 8 * hv + (1 - e) * 28
    local accent = ok and d.color or T.faint
    local oldA = T.gAlpha
    T.gAlpha = oldA * e
    T.panel(x, y, PW, PH, {fill=T.mix({.085,.062,.115}, {.17,.105,.13}, hv), border=ok and T.mix(T.goldDk, T.gold, hv) or {.24,.20,.30}, gold=ok})
    T.vgrad(x + 3, y + 3, PW - 6, 100, accent, ok and (.13 + .17 * hv) or .04)
    if hv > .02 then glowE(x + PW / 2, y + PH - 6, PW * .6, 40, d.color, .28 * hv) end
    -- esquinas
    for _, c in ipairs({{x + 10, y + 10}, {x + PW - 10, y + 10}, {x + 10, y + PH - 10}, {x + PW - 10, y + PH - 10}}) do
        T.color(ok and T.mix(T.goldDk, T.gold, hv) or T.faint, ok and .9 or .4)
        g.polygon("fill", c[1], c[2] - 4, c[1] + 4, c[2], c[1], c[2] + 4, c[1] - 4, c[2])
    end
    -- art/ui/emblemas/hoguera_<opción>.png sustituye al aro y al icono de código (apagado: más tenue)
    if T.emblem("hoguera_" .. id) then
        if ok then T.glow(x + 54, y + 52, 32 * 2.2, accent, .16 + .24 * hv + .04 * math.sin(app.t * 2.2)) end
        T.drawEmblem("hoguera_" .. id, x + 54, y + 52, 32 * 1.2, ok and 1 or .4, hv)
    else
        medallion(x + 54, y + 52, 32, accent, hv, app.t, ok)
        d.icon(x + 54, y + 52, 19, ok)
    end
    local tw = PW - 112
    local size = 24
    local n, lh = T.lines(d.title, "display", size, tw)
    if n > 2 then size = 21; n, lh = T.lines(d.title, "display", size, tw) end
    local ty = y + 52 - (n * lh + 18) / 2
    T.text(d.title, x + 100, ty, "display", size, ok and T.mix(T.paper, T.gold, hv) or T.faint, tw)
    T.text(d.tag, x + 100, ty + n * lh + 3, "ui", 14, accent, tw)
    T.rule(x + 22, y + 90, PW - 44, T.goldDk, ok and .7 or .3)
    local desc = ok and d.desc(run) or "Ahora mismo no puedes hacer esto."
    T.text(desc, x + 24, y + 99, "body", 16, ok and T.paper or T.faint, PW - 48, "left", .94)
    T.divider(x + 50, y + PH - 13, PW - 100, accent, ok and (.5 + .5 * hv) or .3)
    T.gAlpha = oldA
    if ok then T.hit(app, x, PY - 8, PW, PH + 8, function() act(app, id) end) end
end

local function drawOptions(app)
    local run = app.data.run
    local ids = {"rest"}
    for _, id in ipairs(run.restOpts or {}) do
        if DEF[id] and id ~= "rest" then ids[#ids+1] = id end
    end
    for i, id in ipairs(ids) do
        if i <= 3 then option(app, i, id) end
    end
    T.text("Junto al fuego solo puedes hacer una cosa.", 0, 640, "ui", 16, T.muted, T.W, "center")
end

-- Soñar: tres cartas entre las llamas
local function drawDream(app)
    local run = app.data.run
    S.dreamPk = S.dreamPk or CP.new(app)
    CP.draw(app, S.dreamPk, {cards=S.dream, y=402, dy=146, cw=168, gap=230, noSkip=true, fx=S.fx, taken=S.dreamTaken,
        helpX=1066, helpY=430, pickText="Entre las llamas se dibujan tres cartas. Elige la que te llevas.",
        takenText="Te la llevas a tu mazo",
        take=function(i, c)
            local isNew = R.addCard(run, app.data, c)
            S.dreamTaken = i
            S.dreamDone = {t=app.t, text="Te llevas " .. C.byId[c.id].name .. " a tu mazo." .. (isNew and " Es nueva en tu álbum." or ""),
                gift={cards={{id=c.id, up=c.up}}}}
            -- se guarda ya, por si se cierra el juego durante la animación
            run.stopResult, run.restDone, run.restGift, run.restDream = S.dreamDone.text, "sonar", S.dreamDone.gift, nil
            return isNew
        end})
    if S.dreamDone then
        if app.t - S.dreamDone.t > 1.1 then
            local d = S.dreamDone
            S.dreamDone, S.dreamTaken, S.dreamPk = nil, nil, nil
            finish(app, "sonar", d.text, d.gift)
        end
        return
    end
    T.button(app, "rs_back", "Volver", 96, 520, 150, 48, function() S.dream = nil; S.dreamPk = nil end, {style="ghost", size=17})
    T.text("No gastas la visita.", 96, 578, "ui", 14, T.muted, 150, "center")
end

-- Resultado de lo elegido, con lo que has conseguido a la derecha
local function drawResult(app)
    local run = app.data.run
    local d = DEF[S.done or "rest"] or DEF.rest
    local x, y, w, h = SX, PY, SW, 170
    T.panel(x, y, w, h, {fill={.09,.065,.115}, border=T.goldDk, gold=true})
    T.vgrad(x + 3, y + 3, w - 6, 90, d.color, .18)
    if T.emblem("hoguera_" .. (S.done or "rest")) then
        T.glow(x + 70, y + 66, 38 * 2.2, d.color, .16 + .24 + .04 * math.sin(app.t * 2.2))
        T.drawEmblem("hoguera_" .. (S.done or "rest"), x + 70, y + 66, 38 * 1.2, 1, 1)
    else
        medallion(x + 70, y + 66, 38, d.color, 1, app.t, true)
        d.icon(x + 70, y + 66, 23, true)
    end
    local gift = S.gift
    local tw = gift and 560 or 880
    T.text(d.title, x + 140, y + 22, "display", 30, T.gold, tw)
    T.text(d.tag, x + 140, y + 62, "ui", 14, d.color, tw)
    T.rule(x + 140, y + 88, tw, T.goldDk, .6)
    T.text(S.result or "", x + 140, y + 100, "body", 19, T.paper, tw)
    if gift then
        local gx = x + w - 110
        if gift.cards then
            for i, c in ipairs(gift.cards) do
                V.card(c.id, c.up, gx - (#gift.cards - i) * 120, y + 85, 104, {glow=d.color})
            end
        elseif gift.relic then
            local r = K.relicById[gift.relic]
            local rar = K.relicRar(r)
            T.relicIcon(r.icon, x + w - 330, y + 70, 36, nil, r.id)
            T.text(r.name, x + w - 280, y + 30, "ui", 18, rar.key == "common" and T.gold or rar.color, 250)
            T.text(rar.name, x + w - 280, y + 50, "ui", 12, rar.color, 250)
            T.text(r.text, x + w - 280, y + 70, "body", 14, T.paper, 250)
        elseif gift.poker then
            local m = P.mods[gift.poker.mod]
            V.poker(gift.poker, x + w - 330, y + 86, 76, {glow=m.color})
            T.text(m.name, x + w - 280, y + 38, "ui", 18, m.color, 250)
            T.text(m.text, x + w - 280, y + 66, "body", 14, T.paper, 250)
        end
    end
    T.button(app, "rs_go", "Seguir camino", T.W / 2 - 130, 612, 260, 58, function() leave(app) end, {style="gold", size=21})
end

-- Escena -------------------------------------------------------------------
function S.enter(app)
    local run = app.data.run
    S.fx = X.new(app)
    S.t0 = app.t
    S.hv = {}
    S.dream, S.dreamPk, S.dreamTaken, S.dreamDone = nil, nil, nil, nil
    S.pulse = nil
    S.result = run and run.stopResult
    S.done = run and run.restDone
    S.gift = run and run.restGift
    if run and not run.restOpts then
        run.restOpts = R.restRoll(run)
        run.restAmb = R.rand(run, #AMB)   -- frase de ambiente: también depende de la semilla
        app:save()
    end
end

function S.update(app, dt)
    X.update(S.fx, dt)
    if app.data.options.particles then
        if love.math.random() < dt * 26 then X.embers(S.fx, FCX - 36, FBY - 70, 72, 24, {1,.55,.25}, 1) end
        if love.math.random() < dt * 9 then
            -- chispas que suben despacio y se pierden en el cielo
            local cols = {{1,.80,.35}, {1,.55,.20}, {1,.95,.70}}
            S.fx.parts[#S.fx.parts+1] = {x=FCX + rnd(-24, 24), y=FBY - 100, vx=rnd(-26, 34), vy=rnd(-120, -70),
                life=rnd(1.6, 2.8), t=0, size=rnd(2, 3.4), c=cols[love.math.random(3)], drag=.35, grav=-8}
        end
    end
end

function S.draw(app)
    local run = app.data.run
    B.draw(app, "rest", .3)
    U.runBar(app)
    if not run then return end
    S.drawScene(app)
    if S.result then drawResult(app)
    elseif S.dream then drawDream(app)
    else drawOptions(app) end
    X.draw(S.fx)
end

return S
