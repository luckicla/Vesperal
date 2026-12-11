-- Sello de cera de Vesperal: intro del arranque (el sello cae, el iris de píxeles descubre el fondo, el sello se agrieta y
-- estalla, aparece el logotipo y caen los botones) y transición de carga entre pantallas del menú (la inversa: el fondo se
-- recoge en el centro, los trozos vuelven a formar el sello, se rompe de nuevo y el iris abre la pantalla nueva).
-- Port de las intros aprobadas (intro-videos/v2/v2.js: «I01» y carga «L3»). Todo se dibuja en coordenadas virtuales (1280x720,
-- T.X0..T.X1 / T.Y0..T.Y1 para pantalla completa). Los estados salen del tiempo (it / tt), así que saltarse la animación es
-- solo adelantar el reloj.
--   Z.update(app, dt)        cada frame (main.lua)
--   Z.drawOverlay(app)       tras dibujar la escena: iris, sello, trozos, destellos, partículas
--   Z.button(...)            botón del menú con las imágenes de art/ui/intro/botones (cae en la intro, pulso propio, parallax)
--   Z.skip(app) / Z.blocking(app)   clic o tecla: la intro se acelera
local T = require("ui.theme")
local Lang = require("idioma")
local FX = require("ui.fx")
local I = require("ui.idle")
local g = love.graphics
local sin, cos, exp, floor, min, max, sqrt, pi = math.sin, math.cos, math.exp, math.floor, math.min, math.max, math.sqrt, math.pi
local function rand() return love.math.random() end

local Z = {intro = nil, shards = {}, shake = 0, flash = 0, irisR = nil, ox = 0, oy = 0}

local DIR = "art/ui/intro/"
local SEAL_S = 340
local CX, CY = 640, 360
local DARK = {.012, .008, .02}
local GOLD = {.83, .67, .31}
local GOLD2 = {.94, .78, .40}
local COLS = {GOLD, GOLD2, {.65, .23, .82}, {1, .96, .84}, {.56, .09, .19}}

local function clamp(v) return v < 0 and 0 or (v > 1 and 1 or v) end
local function prog(t, a, b) return clamp((t - a) / (b - a)) end
local function lerp(a, b, k) return a + (b - a) * k end
local function ei(k) return k * k end
local function eo(k) return 1 - (1 - k) * (1 - k) end
local function eio(k) return k * k * (3 - 2 * k) end
local function back(k) local c = 1.5; return 1 + (c + 1) * (k - 1) ^ 3 + c * (k - 1) ^ 2 end
local function bounce(k)   -- rebote pequeño al caer
    if k < .62 then return (k / .62) ^ 2 end
    if k < .84 then local u = (k - .62) / .22; return 1 - .10 * sin(u * pi) end
    local u = (k - .84) / .16; return 1 - .035 * sin(u * pi)
end

local function motionOn(app) return app.data and app.data.options and app.data.options.motion ~= false end

-- Imágenes -------------------------------------------------------------------
local imgs = {}
local function img(path, filter)
    local im = imgs[path]
    if im == nil then
        im = false
        if love.filesystem.getInfo(path) then
            local ok, i = pcall(g.newImage, path)
            if ok then i:setFilter(filter or "linear", filter or "linear"); im = i end
        end
        imgs[path] = im
    end
    return im
end
local shardMeta
local function shardList()
    if shardMeta then return shardMeta end
    shardMeta = {}
    local ok, txt = pcall(love.filesystem.read, DIR .. "sello/meta.json")
    if ok and txt then
        for obj in txt:gmatch("{(.-)}") do
            local f = obj:match('"f":%s*"([^"]+)"')
            local x, y = obj:match('"x":%s*(-?[%d%.]+)'), obj:match('"y":%s*(-?[%d%.]+)')
            local w, h = obj:match('"w":%s*([%d%.]+)'), obj:match('"h":%s*([%d%.]+)')
            if f and x and y and w and h then
                shardMeta[#shardMeta + 1] = {f = f, x = tonumber(x), y = tonumber(y), w = tonumber(w), h = tonumber(h)}
            end
        end
    end
    return shardMeta
end

-- FX (partículas de ui/fx) ------------------------------------------------------
local function fxOf(app)
    if not Z.fx or Z.fx.app ~= app then Z.fx = FX.new(app) end
    return Z.fx
end
local function dust(app, x, y, n, speed, life, size)
    local fx = fxOf(app)
    local cols = COLS
    if app.mobile then n = math.floor(n * .5) end
    for i = 1, n do FX.burst(fx, x, y, cols[(i % #cols) + 1], 1, speed, life or .9, size or 6) end
end
local function hit(app, shake, flash)
    if motionOn(app) then Z.shake = max(Z.shake, shake or 0) end
    Z.flash = max(Z.flash, flash or 0)
end

local KINDS_PRE = {"boton_grande_a_", "boton_a_", "boton_peq_a_"}
-- Trozos del sello ------------------------------------------------------------
local function explode(app, power, every)
    if Z.sealLogo and Z.sealLogo() then return end   -- con el logo como sello no hay trozos de sello
    local k = SEAL_S / 512
    local list = shardList()
    Z.shards = {}
    for i, s in ipairs(list) do
      if not every or i % every == 0 then
        local ox, oy = (s.x + s.w / 2 - 256) * k, (s.y + s.h / 2 - 256) * k
        local a = math.atan2(oy, ox)
        local sp = (420 + rand() * 380) * (power or 1)
        Z.shards[#Z.shards + 1] = {im = img(DIR .. "sello/" .. s.f), x = CX + ox, y = CY + oy, w = s.w * k, h = s.h * k,
            vx = cos(a) * sp, vy = sin(a) * sp - 180, g = 1100, r = 0, vr = (rand() - .5) * 9, age = 0}
      end
    end
end

-- Precarga de las imágenes del sello y de los botones (pantalla de carga de main.lua): tick(f) con f entre 0 y 1.
function Z.preload(tick)
    local list = {DIR .. "sello/sello_v.png"}
    for i = 1, 4 do list[#list + 1] = DIR .. "sello/sello_v_grietas_" .. i .. ".png" end
    for _, s in ipairs(shardList()) do list[#list + 1] = DIR .. "sello/" .. s.f end
    for _, K in pairs(KINDS_PRE) do
        for _, st in ipairs({"normal", "hover", "pulsado", "apagado"}) do list[#list + 1] = DIR .. "botones/" .. K .. st .. ".png" end
    end
    for i, p in ipairs(list) do
        img(p, p:find("botones", 1, true) and "nearest" or nil)
        if tick then tick(i / #list) end
    end
    pcall(function() require("ui.menuart").preload() end)   -- logo y nubes opcionales del menú
end

local function playSfx(app, name, pitch) app:play(name, pitch) end

-- Iris de píxeles -------------------------------------------------------------
-- Rmax: radio que cubre toda la pantalla desde el centro.
local function irisMax()
    local dx = max(math.abs(T.X0 - CX), math.abs(T.X1 - CX))
    local dy = max(math.abs(T.Y0 - CY), math.abs(T.Y1 - CY))
    return sqrt(dx * dx + dy * dy) + 40
end

-- Todo lo de fuera del disco se pinta de oscuro en bloques (borde escalonado, pixel art, nunca un círculo liso).
-- Una fila de bloques = un rectángulo a cada lado: barato.
local function drawIris(app, R, edgeA)
    local P = app.mobile and 24 or 16
    local jmin, jmax = floor((T.Y0 - CY) / P) - 1, floor((T.Y1 - CY) / P) + 1
    local xl, xr = T.X0 - 2, T.X1 + 2
    local R2 = R * R
    local half = {}
    for j = jmin - 1, jmax + 1 do
        local dy = j * P
        local d = R2 - dy * dy
        half[j] = d > 0 and floor(sqrt(d) / P + .5) or -1
    end
    g.setColor(DARK[1], DARK[2], DARK[3], 1)
    for j = jmin, jmax do
        local y0 = CY + (j - .5) * P
        local h = half[j]
        if h < 0 then
            g.rectangle("fill", xl, y0, xr - xl, P)
        else
            local ex = (h + .5) * P
            if CX - ex > xl then g.rectangle("fill", xl, y0, CX - ex - xl, P) end
            if CX + ex < xr then g.rectangle("fill", CX + ex, y0, xr - CX - ex, P) end
        end
    end
    -- borde dorado de píxeles + motas sueltas cerca del filo
    if edgeA > 0 then
        local mode = g.getBlendMode()
        g.setBlendMode("add")
        for j = jmin, jmax do
            local h = half[j]
            local y0 = CY + (j - .5) * P
            if h >= 0 then
                local inner = max(0, min(half[j - 1] < 0 and 0 or half[j - 1], half[j + 1] < 0 and 0 or half[j + 1], h - 1))
                local o0, o1 = (inner + .5) * P, (h + .5) * P
                if h == 0 then o0 = 0 end
                local a = edgeA * (.55 + .35 * (((j * 7919) % 5) / 5))
                g.setColor(GOLD2[1], GOLD2[2], GOLD2[3], a)
                g.rectangle("fill", CX + o0, y0, o1 - o0, P)
                g.rectangle("fill", CX - o1, y0, o1 - o0, P)
                -- motas dentro y fuera del borde (dither fijo)
                for q = 1, 2 do
                    local hsh = (j * 31 + q * 17) % 11
                    if hsh < 5 then
                        local off = (h + .5 + (hsh % 3) * (q == 1 and -1 or 1) - (q == 2 and 1 or 0)) * P
                        local s2 = P * .5
                        g.setColor(1, .86, .5, edgeA * .45)
                        g.rectangle("fill", CX + off, y0 + P * .25, s2, s2)
                        g.rectangle("fill", CX - off - s2, y0 + P * .25, s2, s2)
                    end
                end
            end
        end
        g.setBlendMode(mode)
    end
end

-- Sello ------------------------------------------------------------------------
-- Con logo nuevo (art/ui/logo_vesperial*.png) el «sello» es el logo EN TODAS PARTES: intro y cargas, normal y online.
local function sealLogo()
    local MA = require("ui.menuart")
    return (Z.online and MA.logo(true)) or MA.logo(false)
end
Z.sealLogo = sealLogo

local function drawSeal(stage, x, y, sc, rot, flash, alpha)
    local logo = sealLogo()
    if logo then
        local iw, ih = logo:getDimensions()
        local s = math.min(SEAL_S * 1.9 / iw, SEAL_S * 1.1 / ih) * sc
        g.setColor(0, 0, 0, .4 * alpha)
        g.draw(logo, x + 8 * sc, y + 16 * sc, rot, s, s, iw / 2, ih / 2)
        g.setColor(1, 1, 1, alpha)
        g.draw(logo, x, y, rot, s, s, iw / 2, ih / 2)
        if flash and flash > .01 then
            local mode = g.getBlendMode()
            g.setBlendMode("add")
            g.setColor(1, .9, .7, clamp(flash) * .5 * alpha)
            g.draw(logo, x, y, rot, s, s, iw / 2, ih / 2)
            g.setBlendMode(mode)
        end
        return
    end
    local im = img(DIR .. "sello/" .. (stage > 0 and ("sello_v_grietas_" .. stage) or "sello_v") .. ".png")
    if not im then return end
    local s = SEAL_S / 512 * sc
    g.setColor(0, 0, 0, .4 * alpha)
    g.draw(im, x + 8 * sc, y + 16 * sc, rot, s, s, 256, 256)
    g.setColor(1, 1, 1, alpha)
    g.draw(im, x, y, rot, s, s, 256, 256)
    if flash and flash > .01 then
        local mode = g.getBlendMode()
        g.setBlendMode("add")
        g.setColor(1, .9, .7, clamp(flash) * .55 * alpha)
        g.draw(im, x, y, rot, s, s, 256, 256)
        g.setBlendMode(mode)
    end
end

local function drawShards()
    for _, s in ipairs(Z.shards) do
        local a = clamp(1 - s.age / 1.2)
        if a > 0 and s.im then
            g.setColor(0, 0, 0, .35 * a)
            g.draw(s.im, s.x + 5, s.y + 9, s.r, s.w / s.im:getWidth(), s.h / s.im:getHeight(), s.im:getWidth() / 2, s.im:getHeight() / 2)
            g.setColor(1, 1, 1, a)
            g.draw(s.im, s.x, s.y, s.r, s.w / s.im:getWidth(), s.h / s.im:getHeight(), s.im:getWidth() / 2, s.im:getHeight() / 2)
        end
    end
end

-- Motas de energía: antes de cada estallido, chispas de luz llegan desde todo alrededor en curvas, cada vez más rápido, y el sello
-- las absorbe: se ilumina, late y se agrieta por etapas (1-4) según lo absorbido; con las últimas, estalla.
local function newMotes(t0, t1, n)
    local m = {t0 = t0, t1 = t1, n = n, landed = 0, stage = 0, list = {}, lastDing = -9}
    for i = 1, n do
        local ta = t0 + .5 + (t1 - t0 - .5) * ((i - 1 + rand() * .8) / n) ^ .85
        local dur = .6 + rand() * .45
        local c = COLS[({1, 1, 2, 2, 4, 4, 3})[floor(rand() * 7) + 1]]
        m.list[i] = {ta = min(ta, t1), dur = dur, a0 = rand() * pi * 2, r0 = 430 + rand() * 330,
            swirl = (rand() < .5 and -1 or 1) * (.7 + rand() * 1.5), size = 2 + rand() * 4.5, c = c, done = false}
    end
    return m
end

local function motePos(o, t)
    local k = clamp((t - (o.ta - o.dur)) / o.dur)
    local e = k ^ 2.3                       -- acelera al acercarse
    local r = o.r0 * (1 - e)
    local a = o.a0 + o.swirl * (e * .55 + k * .45)
    return CX + cos(a) * r * 1.15, CY + sin(a) * r * .9, k
end

-- Avanza las motas hasta el tiempo t: sonidos al llegar y etapa de grietas. quiet = saltando (sin sonidos).
local function updateMotes(app, m, t, quiet)
    if not m then return end
    for _, o in ipairs(m.list) do
        if not o.done and t >= o.ta then
            o.done = true
            m.landed = m.landed + 1
            if not quiet and t - m.lastDing > .06 then
                m.lastDing = t
                playSfx(app, "tap", .95 + m.landed / m.n * .9)
                Z.flash = max(Z.flash, .07)
            end
        end
    end
    local st = min(4, floor(m.landed / m.n * 4 + .3))
    if st > m.stage then
        m.stage = st
        if not quiet then
            playSfx(app, "hit", .7 + st * .12); hit(app, 3 + st * 2, .1)
            dust(app, CX + (rand() - .5) * 140, CY + (rand() - .5) * 140, 6 + st * 2, 200, .6, 4)
        end
    end
    if quiet then m.stage = 4 end
end

local function moteFrac(m) return m and m.landed / m.n or 0 end

local function drawMotes(m, t)
    if not m then return end
    local mode = g.getBlendMode()
    g.setBlendMode("add")
    for _, o in ipairs(m.list) do
        if not o.done and t > o.ta - o.dur then
            local x, y, k = motePos(o, t)
            local al = min(1, k * 5) * (.55 + .45 * k)
            for j = 3, 1, -1 do   -- cola corta
                local tx, ty = motePos(o, t - j * .035)
                local f = (4 - j) / 4
                g.setColor(o.c[1], o.c[2], o.c[3], al * .22 * f)
                g.circle("fill", tx, ty, o.size * (.5 + .4 * f))
            end
            g.setColor(o.c[1], o.c[2], o.c[3], al * .16)
            g.circle("fill", x, y, o.size * 3.2)
            g.setColor(o.c[1], o.c[2], o.c[3], al * .4)
            g.circle("fill", x, y, o.size * 1.7)
            g.setColor(1, .97, .85, al)
            g.circle("fill", x, y, o.size * .8)
        end
    end
    g.setBlendMode(mode)
end

-- Frente de aparición del fondo: máscara en shader sobre la escena ya dibujada. Todo lo que queda fuera del frente es oscuro; el
-- frente nace en el sello, con radio distorsionado por ruido (lóbulos, zarcillos y ondas) y un borde brillante con los colores del
-- propio fondo. Z.rev = radio del frente en píxeles virtuales (nil = sin frente: se usa el oscurecido liso Z.dark).
local revShader, revTried
local REV_PIX = [[
#ifdef GL_ES
#ifdef GL_FRAGMENT_PRECISION_HIGH
precision highp float;   // en móvil LÖVE usa mediump por defecto: el remolino se rompía (casi todo negro)
#endif
#define LP mediump       // la cabecera de LÖVE declara effect() en mediump: su firma tiene que coincidir
#else
#define LP
#endif

extern vec2 ctr; extern float pxs; extern float R; extern float time; extern float fade;
extern vec3 dark; extern vec3 gc1; extern vec3 gc2;
float h21(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float vn(vec2 p) {
    vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
    return mix(mix(h21(i), h21(i + vec2(1.0, 0.0)), f.x), mix(h21(i + vec2(0.0, 1.0)), h21(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) { float a = 0.5, s = 0.0; for (int i = 0; i < 4; i++) { s += a * vn(p); p = p * 2.03 + 7.1; a *= 0.5; } return s; }
LP vec4 effect(LP vec4 col, Image tex, LP vec2 tc, LP vec2 sc) {
    // en píxeles reales de pantalla (LÖVE agrupa los dibujos ya transformados): se pasa a unidades virtuales con pxs
    vec2 p = (sc - ctr) / pxs;
    float d = length(p);
    float ang = atan(p.y, p.x);
    vec2 u = vec2(cos(ang), sin(ang));
    float n = fbm(p * 0.0045 + vec2(time * 0.22, -time * 0.17));
    float lobes = fbm(u * 1.7 + vec2(time * 0.31, R * 0.006));
    float ten = pow(abs(sin(ang * 9.0 + n * 9.0 + time * 0.8)), 8.0) * fbm(u * 3.0 + time * 0.4);
    float rip = sin(d * 0.07 - time * 7.0) * 0.012;
    float front = R * (1.0 + (n - 0.5) * 0.38 + (lobes - 0.5) * 0.30 + ten * 0.16 + rip);
    float w = 8.0 + R * 0.035;
    float a = smoothstep(front - w, front + w, d);
    float edge = exp(-pow((d - front) / (w * 1.7), 2.0));
    float tail = exp(-pow((d - (front - w * 3.5)) / (w * 2.6), 2.0)) * (0.5 + 0.5 * sin(d * 0.09 - time * 5.0));
    vec3 gcol = mix(gc1, gc2, clamp(n * 1.4, 0.0, 1.0)) * 1.25 + vec3(0.10);
    float e = clamp(edge * 1.25, 0.0, 1.0) * fade;
    vec3 rgb = mix(dark, gcol, e);
    float al = max(a, edge * 0.8 * fade);
    al = max(al, tail * 0.22 * fade);
    if (R <= 0.0) { rgb = dark; al = 1.0; }
    return vec4(rgb, al);
}
]]
local REV_VERT = [[
varying vec2 vpos;
vec4 position(mat4 tp, vec4 vp) { vpos = vp.xy; return tp * vp; }
]]
local function revealShader()
    if not revTried then
        revTried = true
        local ok, sh = pcall(g.newShader, REV_PIX)
        if ok then revShader = sh end
    end
    return revShader
end

-- Radio del frente: nace bajo el sello antes del estallido (despacio) y después acelera hacia fuera hasta cubrir la pantalla.
local function revRadius(t, tStart, tBrk, tEnd, Rmax)
    if t < tStart then return 0 end
    local pre = 60 + 190 * eio(prog(t, tStart, tBrk))
    if t <= tBrk then return pre end
    local k = prog(t, tBrk, tEnd)
    return pre + (Rmax * 1.45 - pre) * (k * k * (1.4 - .4 * k))
end

local function drawReveal(app)
    local sh = revealShader()
    if not sh then return false end
    local c1, c2 = {.3, .2, .5}, GOLD
    local okB, B = pcall(require, "ui.backdrop")
    if okB and B.glowColors then c1, c2 = B.glowColors(app) end
    -- centro del sello en píxeles reales (cualquier tamaño de ventana, retina o lienzo)
    local cv = g.getCanvas()
    local dpi = (cv and cv.getDPIScale and cv:getDPIScale()) or (g.getDPIScale and g.getDPIScale()) or 1
    local ax, ay, bx = CX, CY, CX + 100
    if g.transformPoint then ax, ay = g.transformPoint(CX, CY); bx = g.transformPoint(CX + 100, CY) end
    local pxs = math.max(.01, (bx - ax) / 100 * dpi)
    sh:send("ctr", {ax * dpi, ay * dpi}); sh:send("pxs", pxs); sh:send("R", Z.rev); sh:send("time", app.t or 0)
    sh:send("fade", Z.revFade or 1)
    sh:send("dark", DARK); sh:send("gc1", c1); sh:send("gc2", c2)
    g.setShader(sh)
    g.setColor(1, 1, 1, 1)
    g.rectangle("fill", T.X0 - 2, T.Y0 - 2, T.X1 - T.X0 + 4, T.Y1 - T.Y0 + 4)
    g.setShader()
    return true
end

-- ===================================================================================
-- INTRO
-- ===================================================================================
local TI = {fall0 = .15, hit = .6, irisA = .65, irisB = 1.75, charge = .9, moteA = .75, brk = 2.0,
    logo = 2.15, btn = 2.4, gap = .07, dur = .3}

function Z.startIntro(app)
    if not motionOn(app) then return end
    app.introDone = true
    -- juego normal con logo nuevo: el sello es el logo (en Vesperial Online el sello se queda como está)
    Z.online = app.mode == "online"
    local logoMode = sealLogo() ~= nil
    Z.intro = {fresh = true, t = 0, speed = 1, skipped = false, ev = {}, order = {}, landed = {}, nBtn = 0, Rmax = irisMax(), logoMode = logoMode}
    Z.dark = 1
    local it = Z.intro
    local function ev(t, f) it.ev[#it.ev + 1] = {t = t, f = f} end
    ev(.12, function() playSfx(app, "whoosh") end)
    ev(TI.hit, function() playSfx(app, "thud"); hit(app, 14, .35); dust(app, CX, CY, 40, 380, .9, 6); FX.ring(fxOf(app), CX, CY, 150, GOLD2, .6) end)
    ev(TI.irisA, function() playSfx(app, "slide") end)
    ev(TI.charge, function() playSfx(app, "reveal_charge") end)
    Z.intro.motes = newMotes(TI.moteA, TI.brk - .06, 34)
    ev(1.35, function() playSfx(app, "reveal_charge", 1.25) end)
    ev(TI.brk, function()
        playSfx(app, "rip"); playSfx(app, "reveal_boom"); hit(app, 22, .6)
        FX.shockwave(app, CX, CY, 1.5)   -- la misma onda expansiva que la victoria
        if not logoMode then explode(app, 1) end   -- (con el logo como sello no hay trozos de sello)
        dust(app, CX, CY, 90, 640, 1.2, 8)
        FX.ring(fxOf(app), CX, CY, 220, GOLD2, .7)
    end)
    ev(TI.logo, function() playSfx(app, "reveal_jingle"); hit(app, 6, .12); dust(app, CX, 150, 30, 300, .8, 6) end)
    table.sort(it.ev, function(a, b) return a.t < b.t end)
end

-- Estado para el menú (nil = sin intro). logo: 0..1 del pop del logotipo; ui: 0..1 de paneles y cartas.
function Z.introState()
    local it = Z.intro
    if not it then return nil end
    -- logo: 0..1 de la llegada del logo a su sitio (con logo nuevo, el viaje desde el centro tras el estallido);
    -- clouds: 0..1 de la entrada de las nubes de los lados
    local l0, l1 = TI.logo, TI.logo + .5
    if it.logoMode then l0, l1 = TI.brk, TI.brk + .6 end
    return {logo = prog(it.t, l0, l1), logoT = it.t - l1, ui = prog(it.t, TI.logo + .1, TI.logo + .6), online = prog(it.t, TI.logo + .5, TI.logo + .75),
        clouds = prog(it.t, l0 + .1, l0 + .9), logoMode = it.logoMode, t = it.t}
end

function Z.blocking(app)
    return Z.intro ~= nil or (app.trans ~= nil and app.trans.kind == "seal")
end

function Z.skip(app)
    local it = Z.intro
    if it and not it.skipped then
        it.skipped = true
        if it.t < TI.brk - .05 then
            -- salta al estallido: los sonidos y efectos intermedios no se disparan
            for _, e in ipairs(it.ev) do if e.t < TI.brk and not e.done then e.done = true end end
            it.t = TI.brk - .04
            if it.motes then for _, o in ipairs(it.motes.list) do o.ta = min(o.ta, TI.brk - .05) end end
            playSfx(app, "whoosh")
        end
        it.speed = 3.4
    elseif app.trans and app.trans.kind == "seal" then
        Z.skipTrans(app, app.trans)
    end
end

local function updateIntro(app, dt)
    local it = Z.intro
    if it.fresh then it.fresh = false; return end   -- el primer frame (con el hipo de la primera carga) no cuenta
    it.t = it.t + dt * it.speed
    updateMotes(app, it.motes, it.t, it.skipped and it.t >= TI.brk - .05)
    for _, e in ipairs(it.ev) do
        if not e.done and it.t >= e.t then e.done = true; e.f() end
    end
    -- el fondo empieza a verse en las últimas grietas (no al principio) y se descubre del todo con la onda del estallido
    Z.dark = 1
    Z.rev = revRadius(it.t, 1.0, TI.brk, TI.brk + 1.0, it.Rmax)
    Z.revFade = 1 - prog(it.t, TI.brk + .55, TI.brk + 1.0)
    -- aterrizaje de cada botón: polvo y un golpecito
    for id, i in pairs(it.order) do
        local s = TI.btn + (i - 1) * TI.gap
        if not it.landed[id] and it.t >= s + TI.dur * .6 and it.pos and it.pos[id] then
            it.landed[id] = true
            local p = it.pos[id]
            dust(app, p[1], p[2] + p[4] / 2, 8, 170, .5, 4)
            if i % 2 == 1 or it.skipped then playSfx(app, "place", 1.1 + min(i, 8) * .03) end
        end
    end
    local last = TI.btn + max(it.nBtn, 1) * TI.gap + TI.dur + .15
    if (it.t >= last and it.t >= TI.logo + .8 and it.nBtn > 0) or it.t > 9 then
        Z.intro = nil; Z.dark = nil; Z.rev = nil
    end
end

-- ===================================================================================
-- TRANSICIÓN DE CARGA (inversa de la intro)
-- ===================================================================================
local ZONE = {menu = true, bazaar = true, album = true, options = true, stats = true, newrun = true, mods = true, login = true,
    online_shop = true, friends = true, leaderboard = true, online_inventory = true}
local TLB = {close = .55, flyA = .1, flyB = .78, asm = .78, sw = .8, stages = {.88, .97, 1.06, 1.15}, charge = 1.2, moteA = 1.2, brk = 2.1, openB = 2.8}
-- Pantallas que cargan recursos de verdad la primera vez que se abren en la sesión (imágenes, mods, listas grandes).
local HEAVY = {album = true, bazaar = true, newrun = true, mods = true, stats = true, online_shop = true, leaderboard = true, online_inventory = true}
local visited = {}
local ROMAN = {"I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"}

-- El sello solo al empezar o continuar una expedición sin conexión: quien llama pone app.sealNext = true justo antes de app:go.
-- En el resto de pantallas (Bazar, Álbum, Opciones...) vale el fundido normal.
function Z.wantsSeal(app, from, to)
    local want = app.sealNext
    app.sealNext = nil
    visited[to] = true
    return want and from ~= to and motionOn(app) and app.scene ~= nil and not Z.intro
end
function Z.markVisited(name) visited[name] = true end

function Z.newTrans(app, name, args)
    local k = SEAL_S / 512
    local TL = {}
    for k2, v2 in pairs(TLB) do TL[k2] = v2 end
    local run = app.data and app.data.run
    local title
    if run then
        local okR, R = pcall(require, "logic.run")
        local okN, nm = pcall(function() return R.actName(run) end)
        title = {act = run.act or 1, name = okN and nm or ""}
        -- con título: el sello aguanta más para que se lea el acto
        TL.brk, TL.openB = 2.6, 3.3
    end
    Z.online = app.mode == "online"
    local tr = {kind = "seal", TL = TL, motes = newMotes(TL.moteA, TL.brk - .06, title and 36 or 28), title = title, to = name, args = args, t = 0, tt = 0, speed = 1, switched = false, ev = {}, fl = {}, Rmax = irisMax()}
    for i, s in ipairs(shardList()) do
        local ox, oy = (s.x + s.w / 2 - 256) * k, (s.y + s.h / 2 - 256) * k
        local a = math.atan2(oy, ox) + (rand() - .5) * .5
        local d = 300 + rand() * 160
        tr.fl[i] = {f = s.f, hx = CX + ox, hy = CY + oy, w = s.w * k, h = s.h * k, sx = CX + ox + cos(a) * d, sy = CY + oy + sin(a) * d - 30,
            r0 = (rand() - .5) * 3, delay = rand() * .15}
    end
    local function ev(t, f) tr.ev[#tr.ev + 1] = {t = t, f = f} end
    ev(0, function() playSfx(app, "whoosh"); FX.shockwave(app, CX, CY, 1.0, {inward = true}) end)
    ev(TL.asm, function() playSfx(app, "thud", 1.1); hit(app, 1.5, .15); dust(app, CX, CY, 10, 200, .8, 4); FX.ring(fxOf(app), CX, CY, 120, GOLD2, .4) end)
    for i, c in ipairs(TL.stages) do ev(c, function() playSfx(app, "tap", .8 + i * .12) end) end
    ev(TL.charge, function() playSfx(app, "reveal_charge") end)
    ev(TL.moteA + (TL.brk - TL.moteA) * .55, function() playSfx(app, "reveal_charge", 1.25) end)
    ev(TL.brk, function()
        playSfx(app, "rip", .9); playSfx(app, "reveal_boom", .9); hit(app, 3, .22)
        FX.shockwave(app, CX, CY, 1.4)
        explode(app, .5, 2)
        dust(app, CX, CY, 24, 320, 1.0, 5)
        FX.ring(fxOf(app), CX, CY, 170, GOLD2, .45)
    end)
    table.sort(tr.ev, function(a, b) return a.t < b.t end)
    return tr
end

function Z.skipTrans(app, tr)
    local TL = tr.TL
    if tr.skipped then return end
    tr.skipped = true
    if tr.tt < TL.brk - .02 then
        for _, e in ipairs(tr.ev) do if e.t < TL.brk and not e.done then e.done = true end end
        tr.tt = TL.brk - .02
    end
    for _, o in ipairs(tr.motes.list) do o.ta = min(o.ta, TL.brk - .05) end
    tr.speed = 2.4
end

-- Devuelve true al terminar.
function Z.updateTrans(app, tr, dt)
    local TL = tr.TL
    tr.tt = tr.tt + dt * tr.speed
    local tt = tr.tt
    for _, e in ipairs(tr.ev) do
        if not e.done and tt >= e.t then e.done = true; e.f() end
    end
    updateMotes(app, tr.motes, tt, tr.skipped and tt >= TL.brk - .05)
    if not tr.switched and tt >= TL.sw then
        tr.switched = true
        app:switch(tr.to, tr.args)
    end
    -- el hold: chispas que convergen en el sello
    if tt > TL.asm and tt < TL.moteA and floor(tt * 30) ~= tr.lastSpark then
        tr.lastSpark = floor(tt * 30)
        if tr.lastSpark % 4 == 0 then FX.inward(fxOf(app), CX, CY, 240, GOLD2, 1) end
    end
    Z.rev, Z.revFade = nil, nil
    if tt < TL.close then Z.dark = eio(prog(tt, 0, TL.close))
    elseif tt < TL.brk - .75 then Z.dark = 1
    else
        Z.dark = 1
        Z.rev = revRadius(tt, TL.brk - .75, TL.brk, TL.openB, tr.Rmax)
        Z.revFade = 1 - prog(tt, TL.brk + (TL.openB - TL.brk) * .6, TL.openB)
    end
    if tt >= TL.openB and tr.switched then
        Z.dark, Z.rev = nil, nil
        return true
    end
    return false
end

local function drawTrans(app, tr)
    local TL = tr.TL
    local tt = tr.tt
    -- trozos que vuelan hacia su sitio
    if tt < TL.asm then
        for _, s in ipairs(tr.fl) do
            local k = prog(tt, TL.flyA + s.delay, TL.flyB)
            if k > 0 then
                local e = eio(k)
                local im = img(DIR .. "sello/" .. s.f)
                if im then
                    local x, y = lerp(s.sx, s.hx, e), lerp(s.sy, s.hy, e)
                    local iw, ih = im:getDimensions()
                    g.setColor(0, 0, 0, .35 * min(1, k * 4))
                    g.draw(im, x + 5, y + 9, s.r0 * (1 - e), s.w / iw, s.h / ih, iw / 2, ih / 2)
                    g.setColor(1, 1, 1, min(1, k * 5))
                    g.draw(im, x, y, s.r0 * (1 - e), s.w / iw, s.h / ih, iw / 2, ih / 2)
                end
            end
        end
    elseif tt < TL.brk then
        -- sello recompuesto: las grietas se cierran en orden inverso, luego late
        local stage = 4
        for i, c in ipairs(TL.stages) do if tt >= c then stage = 4 - i end end
        local since = tt - TL.asm
        local sc = 1 + .03 * exp(-since * 6) * cos(since * 18)
        local fr = moteFrac(tr.motes)
        local fl = max(0, 1 - since * 4) * .2
        if tt >= TL.moteA then
            stage = tr.motes.stage
            fl = fr * .4 + fr * .18 * sin(tt * (10 + fr * 24))
            sc = sc * (1 + .03 * fr * sin(tt * (9 + fr * 22)))
        end
        sc = sc * (1 + .015 * sin(tt * 8) * prog(tt, TL.stages[4], TL.brk))
        drawSeal(stage, CX, CY, sc, 0, fl, 1)
    end
    -- título del acto bajo el sello: entra mientras aguanta y se desvanece al abrirse
    if tr.title and tt > 1.15 then
        local aIn = eo(prog(tt, 1.15, 1.75))
        local aOut = 1 - prog(tt, TL.brk, TL.brk + .5)
        local a = aIn * aOut
        if a > .01 then
            local idioma = require("idioma")
            local rise = (1 - aIn) * 14
            local y = CY + SEAL_S / 2 + 34 + rise
            T.spaced(idioma.tr("Acto ") .. (ROMAN[tr.title.act] or tostring(tr.title.act)), CX - 300, y, "display", 34, GOLD2, 600, "center", .12, a)
            T.color(GOLD2, a * .7)
            g.rectangle("fill", CX - 60 * aIn, y + 52, 120 * aIn, 2)
            T.text("— " .. idioma.tr(tr.title.name) .. " —", CX - 300, y + 64, "ui", 20, T.paper, 600, "center", a)
        end
    end
end

-- ===================================================================================
-- Actualización y dibujo comunes
-- ===================================================================================
function Z.update(app, dt)
    dt = min(dt, 1 / 30)
    if Z.intro then updateIntro(app, dt) end
    -- trozos
    local sh = Z.shards
    for i = #sh, 1, -1 do
        local s = sh[i]
        s.age = s.age + dt
        s.vy = s.vy + s.g * dt
        s.x = s.x + s.vx * dt; s.y = s.y + s.vy * dt; s.r = s.r + s.vr * dt
        if s.age > 1.3 then table.remove(sh, i) end
    end
    if Z.fx then FX.update(Z.fx, dt) end
    Z.shake = max(0, Z.shake - dt * 40)
    Z.flash = max(0, Z.flash - dt * 2.4)
end

function Z.shakeOff(app)
    if Z.shake <= 0 or not motionOn(app) then return 0, 0 end
    return sin(app.t * 91) * Z.shake * .6, cos(app.t * 77) * Z.shake * .6
end

-- Intro del juego normal con logo nuevo (art/ui/logo_vesperial.png): el «sello» es el propio logo. Cae al centro, late con la
-- energía de las motas y, con el estallido, sube a su sitio del menú (Z.menuLogo, que rellena scenes/menu.lua cada fotograma).
local function drawIntroLogo(it, t)
    local M = Z.menuLogo
    local im = M.img
    local k = prog(t, TI.fall0, TI.hit)
    local f = ei(k)
    local x, y, sc, rot = CX, lerp(-140, CY, f), lerp(1.6, 1, f), (1 - f) * -.3
    local since = t - TI.hit
    if since > 0 then sc = sc * (1 + .05 * exp(-since * 9) * cos(since * 40)) end
    local fr = moteFrac(it.motes)
    local jit = prog(t, TI.moteA + .3, TI.brk) * 4
    local fl = fr * .35 + fr * .15 * sin(t * (10 + fr * 24)) + prog(t, 1.75, TI.brk) * .35
    sc = sc * (1 + .02 * fr * sin(t * (9 + fr * 22)))
    local m = prog(t, TI.brk, TI.brk + .6)
    if m > 0 then
        local e = back(m)
        x, y, rot, jit = lerp(CX, M.cx, e), lerp(CY, M.cy, e), 0, 0
        fl = max(0, .5 * (1 - m * 2))
    else x, y = x + (rand() - .5) * jit, y + (rand() - .5) * jit end
    local alpha = clamp(k * 5)
    local s = M.s * sc
    local iw, ih = im:getDimensions()
    g.setColor(0, 0, 0, .4 * alpha)
    g.draw(im, x + 7 * sc, y + 14 * sc, rot, s, s, iw / 2, ih / 2)
    g.setColor(1, 1, 1, alpha)
    g.draw(im, x, y, rot, s, s, iw / 2, ih / 2)
    if fl > .01 then
        local mode = g.getBlendMode()
        g.setBlendMode("add")
        g.setColor(1, .9, .7, clamp(fl) * .5 * alpha)
        g.draw(im, x, y, rot, s, s, iw / 2, ih / 2)
        g.setBlendMode(mode)
    end
end

function Z.drawOverlay(app)
    local it, tr = Z.intro, (app.trans and app.trans.kind == "seal") and app.trans or nil
    if (it or tr) and Z.dark and Z.dark > .003 then
        if not (Z.rev and drawReveal(app)) then
            local a = Z.dark
            if Z.rev then a = a * (1 - prog(Z.rev, 0, (it and it.Rmax or tr.Rmax) * 1.1)) end   -- sin shader: fundido liso
            g.setColor(DARK[1], DARK[2], DARK[3], a)
            g.rectangle("fill", T.X0 - 2, T.Y0 - 2, T.X1 - T.X0 + 4, T.Y1 - T.Y0 + 4)
        end
    end
    if it then
        local t = it.t
        if it.logoMode and Z.menuLogo then
            if t > TI.fall0 and t < TI.brk + .6 then drawIntroLogo(it, t) end
        elseif t > TI.fall0 and t < TI.brk then
            local k = prog(t, TI.fall0, TI.hit)
            local f = ei(k)
            local y, sc, rot = lerp(-80, CY, f), lerp(2.6, 1, f), (1 - f) * -.5
            local since = t - TI.hit
            if since > 0 then sc = sc * (1 + .07 * exp(-since * 9) * cos(since * 40)) end
            local stage = it.motes and it.motes.stage or 0
            local fr = moteFrac(it.motes)
            local jit = prog(t, TI.moteA + .3, TI.brk) * 5
            local fl = fr * .4 + fr * .18 * sin(t * (10 + fr * 24)) + prog(t, 1.75, TI.brk) * .4
            sc = sc * (1 + .03 * fr * sin(t * (9 + fr * 22)))
            drawSeal(stage, CX + (rand() - .5) * jit, y + (rand() - .5) * jit, sc, rot, fl, clamp(k * 5))
        end
    elseif tr then
        drawTrans(app, tr)
    end
    if it then if it.motes and it.t < TI.brk then drawMotes(it.motes, it.t) end
    elseif tr and tr.motes and tr.tt < tr.TL.brk then drawMotes(tr.motes, tr.tt) end
    drawShards()
    if Z.fx then FX.draw(Z.fx) end
    if Z.flash > .01 then
        local mode = g.getBlendMode()
        g.setBlendMode("add")
        g.setColor(1, .93, .75, Z.flash * .55)
        g.rectangle("fill", T.X0, T.Y0, T.X1 - T.X0, T.Y1 - T.Y0)
        g.setBlendMode(mode)
    end
end

-- ===================================================================================
-- BOTONES DEL MENÚ (imágenes boton_a / boton_grande_a / boton_peq_a)
-- ===================================================================================
local KINDS = {
    -- cap: caperuza que se dibuja sin deformar; gem: hasta dónde llegan gema y adornos (px de la imagen); pad: aire a cada lado del texto
    grande = {prefix = "boton_grande_a_", W = 480, H = 120, cap = 62, gem = 80, pad = 6},
    normal = {prefix = "boton_a_", W = 320, H = 80, cap = 42, gem = 53, pad = 5},
    peq    = {prefix = "boton_peq_a_", W = 200, H = 56, cap = 30, gem = 38, pad = 4},
}
local quads = {}
local function quadsFor(kind, im)
    local q = quads[kind]
    if q then return q end
    local K = KINDS[kind]
    q = {
        g.newQuad(0, 0, K.cap, K.H, im),
        g.newQuad(K.cap, 0, K.W - 2 * K.cap, K.H, im),
        g.newQuad(K.W - K.cap, 0, K.cap, K.H, im),
    }
    quads[kind] = q
    return q
end

-- Recoloreado de la piel (rojo para las partidas rápidas, violeta para las salas): el tono sale del brillo del píxel, no de multiplicar
-- (multiplicar el verde azulado de la piel nunca da rojo). Sin shader, cae al multiplicado de siempre.
local rcShader, rcTried
local function recolorShader()
    if not rcTried then
        rcTried = true
        local ok, sh = pcall(g.newShader, [[
extern vec3 tint;
vec4 effect(vec4 col, Image tex, vec2 tc, vec2 sc) {
    vec4 p = Texel(tex, tc);
    float l = dot(p.rgb, vec3(0.30, 0.59, 0.11));
    vec3 c = mix(p.rgb, clamp(vec3(l) * tint + vec3(0.02), 0.0, 1.0), 0.88);
    return vec4(c, p.a) * col;
}]])
        if ok then rcShader = sh end
    end
    return rcShader
end

-- Dibuja la imagen del botón en (x,y,w,h): caperuzas a su escala (sin deformar) y el centro liso estirado.
-- Variante recoloreada de la piel, hecha una vez en memoria (sin shader): solo cambia el tono de los verdes azulados
-- (el relleno y las gemas) al tono pedido; el oro del marco se queda como está.
local recol = {}
local function rgb2hsv(r, g2, b)
    local mx, mn = max(r, g2, b), min(r, g2, b)
    local d = mx - mn
    local h = 0
    if d > 0 then
        if mx == r then h = ((g2 - b) / d) % 6 elseif mx == g2 then h = (b - r) / d + 2 else h = (r - g2) / d + 4 end
        h = h * 60
    end
    return h, mx > 0 and d / mx or 0, mx
end
local function hsv2rgb(h, s2, v)
    local c = v * s2
    local x2 = c * (1 - math.abs((h / 60) % 2 - 1))
    local m = v - c
    local r, g2, b
    if h < 60 then r, g2, b = c, x2, 0 elseif h < 120 then r, g2, b = x2, c, 0 elseif h < 180 then r, g2, b = 0, c, x2
    elseif h < 240 then r, g2, b = 0, x2, c elseif h < 300 then r, g2, b = x2, 0, c else r, g2, b = c, 0, x2 end
    return r + m, g2 + m, b + m
end
local function recolored(path, hue)
    local key = path .. "@" .. hue
    local im = recol[key]
    if im == nil then
        im = false
        local ok, data = pcall(love.image.newImageData, path)
        if ok and data then
            data:mapPixel(function(_, _, r, g2, b, a)
                if a > 0 then
                    local h, s2, v = rgb2hsv(r, g2, b)
                    if h >= 135 and h <= 225 and s2 > .12 then
                        r, g2, b = hsv2rgb(hue, math.min(1, s2 * 1.05), v)
                    end
                end
                return r, g2, b, a
            end)
            local ok2, i = pcall(g.newImage, data)
            if ok2 then i:setFilter("nearest", "nearest"); im = i end
        end
        recol[key] = im
    end
    return im
end
-- Botones sin gemas (mesas de combate, salvo «Terminar turno»): el rombo de cada caperuza se rellena con la columna central
-- (el relleno liso) y, pegado al marco, con el color del borde. Medidas en px de cada imagen (centro del rombo y radio).
local NOGEM = {
    normal = {R = 21, ext = 53, inT = 14, cx = 33, cy = 39},
    peq    = {R = 17, ext = 38, inT = 14, cx = 25, cy = 27},
}
local function stripGems(data, kind)
    local P = NOGEM[kind]
    if not P then return end
    local W, H = data:getDimensions()
    local src = data:clone()
    -- centro del rombo (el pulsado va 2 px más abajo): media de los píxeles de la piedra
    local sx, sy, n = 0, 0, 0
    for y = 0, H - 1 do
        for x = 0, P.ext - 1 do
            local r, g2, b, a = src:getPixel(x, y)
            if a > 0 and g2 > 150 / 255 and b > 140 / 255 and r < 200 / 255 then sx, sy, n = sx + x, sy + y, n + 1 end
        end
    end
    local cx, cy = P.cx, P.cy
    if n > 0 then cx, cy = sx / n + .5, sy / n + .5 end
    local mid = math.floor(W / 2)
    for y = P.inT, H - 1 - P.inT do
        for x = 6, W - 7 do
            local d1 = math.abs(x + .5 - cx) + math.abs(y + .5 - cy)
            local d2 = math.abs(x + .5 - (W - cx)) + math.abs(y + .5 - cy)
            if d1 <= P.R + .5 or d2 <= P.R + .5 then
                local fx = (x < 14) and 7 or ((x >= W - 14) and (W - 8) or mid)
                data:setPixel(x, y, src:getPixel(fx, y))
            end
        end
    end
end
local nogemImgs = {}
local function skin(path, hue, kind, nogem)
    if not nogem then return (hue and recolored(path, hue)) or img(path, "nearest") end
    local key = path .. "@" .. tostring(hue) .. "#ng"
    local im = nogemImgs[key]
    if im == nil then
        im = false
        local ok, data = pcall(love.image.newImageData, path)
        if ok and data then
            pcall(stripGems, data, kind)
            if hue then
                data:mapPixel(function(_, _, r, g2, b2, a2)
                    if a2 > 0 then
                        local hh, s2, v = rgb2hsv(r, g2, b2)
                        if hh >= 135 and hh <= 225 and s2 > .12 then r, g2, b2 = hsv2rgb(hue, math.min(1, s2 * 1.05), v) end
                    end
                    return r, g2, b2, a2
                end)
            end
            local ok2, i = pcall(g.newImage, data)
            if ok2 then i:setFilter("nearest", "nearest"); im = i end
        end
        nogemImgs[key] = im
    end
    return im or ((hue and recolored(path, hue)) or img(path, "nearest"))
end
Z.HUE = {red = 352, violet = 272, gold = 40}

local function drawFrame(kind, state, x, y, w, h, r, gc, ga)
    local K = KINDS[kind]
    local path = DIR .. "botones/" .. K.prefix .. state .. ".png"
    if not love.filesystem.getInfo(path) then path = DIR .. "botones/" .. K.prefix .. "normal.png" end
    local im = skin(path, Z.recolorHue, kind, Z.noGem)
    if not im then return false end
    local q = quadsFor(kind, im)
    local s = h / K.H
    local cap = min(floor(K.cap * s + .5), floor(w / 2))   -- caperuzas en píxeles enteros: sin costuras al estirar el centro
    local csx = cap / K.cap
    local rc = nil
    g.setColor(gc[1], gc[2], gc[3], ga)
    g.draw(im, q[1], x, y, 0, csx, s)
    g.draw(im, q[3], x + w - cap, y, 0, csx, s)
    local mw = w - 2 * cap
    if mw > 0 then g.draw(im, q[2], x + cap, y, 0, mw / (K.W - 2 * K.cap), s) end
    if rc then g.setShader() end
    return true
end

-- Recorta la etiqueta con «...» hasta que mida <= maxW. Un sufijo « · precio» se conserva entero (es lo que importa).
local function fitLabel(lbl, fkind, size, maxW)
    local f = T.font(fkind, size)
    if f:getWidth(lbl) <= maxW then return lbl end
    local head, tail = lbl, ""
    local i, last = 1, nil
    while true do
        local a = lbl:find(" \194\183 ", i, true)
        if not a then break end
        last = a; i = a + 1
    end
    if last then head, tail = lbl:sub(1, last - 1), lbl:sub(last) end
    local function cut(str, room)
        local n = #str
        while n > 0 do
            n = n - 1
            while n > 0 and str:byte(n + 1) >= 128 and str:byte(n + 1) < 192 do n = n - 1 end   -- no partir un carácter UTF-8
            local c = (str:sub(1, n):gsub("[%s%p]+$", ""))
            if f:getWidth(c .. "...") <= room then return c .. "..." end
        end
        return ""
    end
    local out = cut(head, maxW - f:getWidth(tail))
    if out == "" and tail ~= "" then return cut(lbl, maxW) end
    return out .. tail
end

local hov = {}
local WHITE = {1, 1, 1}
local BLACK = {0, 0, 0}

-- Z.button(app, id, label, x, y, w, h, fn, opts): igual que T.button. opts: kind ("grande" | "normal" | "peq"), icon, size, font,
-- disabled, selected, pulse, tint (color que multiplica el marco), content (function(x, y, w, h, txtColor) dibuja el interior). Devuelve over, lift.
-- ¿Mesa de batalla? (combate offline y online, todos contra todos, relevos y la fase de combate del cooperativo)
local BATTLE = {combat = true, ffa = true, match_duel = true, duel = true, relay = true}
local function inBattle(app)
    local sn = app and app.sceneName
    if BATTLE[sn] then return true end
    if sn == "coop_game" then
        local v = app.scene and app.scene.view   -- la escena activa del cooperativo: su fase (mapa, combate...)
        return type(v) == "table" and v.phase == "fight"
    end
    return false
end
Z.inBattle = inBattle

function Z.button(app, id, label, x, y, w, h, fn, opts)
    opts = opts or {}
    local kind = opts.kind or "normal"
    local it = Z.intro
    local enabled = fn ~= nil and not opts.disabled
    -- animación de entrada (intro): cada botón cae en su turno
    local ia, idx, iflash = 1, 0, 0
    if it then
        local ord = it.order[id]
        if not ord then
            if id == "m_new" or id == "m_cont" then ord = 1; for k2, v in pairs(it.order) do it.order[k2] = v + 1 end
            else ord = it.nBtn + 1 end
            it.order[id] = ord
            it.nBtn = it.nBtn + 1
        end
        local s = TI.btn + (ord - 1) * TI.gap
        local k = (it.t - s) / TI.dur
        if k <= 0 then ia = 0
        else
            local kc = clamp(k)
            local c = .9   -- entran deslizándose desde la izquierda, con un pequeño pasarse
            local b = 1 + (c + 1) * (kc - 1) ^ 3 + c * (kc - 1) ^ 2
            idx = -(1 - b) * 620
            ia = clamp(k * 6)
            iflash = k >= 1 and max(0, 1 - (k - 1) * 3) or 0
        end
        it.pos = it.pos or {}
        it.pos[id] = {x + w / 2, y + h / 2, w, h}
    end
    if ia <= 0 then return false, 0 end
    local ox, oy = Z.ox, Z.oy
    -- menú principal: el botón se puede coger y mover (ui/grab.lua); vuelve a su sitio con un rebote
    local grot = 0
    do
        local Gb = require("ui.grab")
        if Gb.grabbable(id) and Gb.on(app) then
            local gx, gy, gr = Gb.offset(app, id, x, y, w, h)
            x, y, grot = x + gx, y + gy, gr
        end
    end
    if opts.disabled and not it then require("ui.cursor").noHit(app, x + ox, y + oy, w, h) end   -- cursor «prohibido» encima
    local over = enabled and not it and T.inside(x + ox, y + oy, w, h, app.mx, app.my) and not app.blockHover
    local hv = hov[id] or 0
    hv = hv + ((over and 1 or 0) - hv) * min(1, (app.dt or .016) * 16)
    hov[id] = hv
    local pressed = over and love.mouse.isDown(1)
    local state = not enabled and "apagado" or pressed and "pulsado" or (hv > .45 or opts.selected) and "hover" or "normal"
    -- latido propio y desfasado de cada botón (no se mueven los hits)
    local pk, bob = 1, 0
    if motionOn(app) and enabled then
        local ph = I.phase("btn:" .. tostring(id))
        local period = 3 + ph % 2
        pk = 1 + sin(app.t * 6.2832 / period + ph) * .012
        bob = sin(app.t * 1.9 + ph * 1.3) * 1.2
    end
    local lift = pressed and 2 or 0
    local cx, cy = x + w / 2, y + h / 2
    local oldA = T.gAlpha
    g.push()
    g.translate(cx + idx, cy + bob)
    if grot ~= 0 then g.rotate(grot) end
    g.scale(pk, pk)
    g.translate(-cx, -cy)
    -- sombra
    local alpha = oldA * ia
    local okk = true
    if kind == "peq" and state == "apagado" then state = "normal" end
    do   -- botones sin gemas solo en batalla, menos los que piden opts.gems («Terminar turno»); fuera de batalla, con gemas
        Z.noGem = (not opts.gems and NOGEM[kind] and inBattle(app)) and true or false
        -- fuera de batalla: si con las gemas el texto no cabe (pestañas estrechas), el botón va sin ellas
        if not Z.noGem and not opts.gems and NOGEM[kind] and not opts.content and label and label ~= "" then
            local K0 = KINDS[kind]
            local room = w - 2 * K0.gem * h / K0.H - 2 * K0.pad * h / K0.H - (opts.icon and ((opts.size or 20) * 1.05 + 5) or 0)
            local sz = math.max(opts.minSize or 10, (opts.size or (h < 46 and 17 or 20)) - 2)
            local okW, tw = pcall(function() return T.font(opts.font or "ui", sz):getWidth(Lang.tr(label)) end)
            if okW and tw > room then Z.noGem = true end
        end
    end
    local noGem = Z.noGem
    g.setColor(0, 0, 0, .38 * alpha)
    do
        local K = KINDS[kind]
        -- sombra: el mismo marco en negro, desplazado
        drawFrame(kind, "normal", x + 1, y + 6, w, h, 0, BLACK, .38 * alpha)
    end
    -- opts.recolor: número de tono (Z.HUE.red / Z.HUE.violet); la variante se hace una vez en memoria
    -- por defecto, violeta (dorado si va `selected`); opts.recolor = otro tono (Z.HUE.red / Z.HUE.gold...) o false para la piel verde azulada original
    -- (el botón elegido, `selected`, es dorado; todo lo demás, violeta)
    Z.recolorHue = type(opts.recolor) == "number" and opts.recolor or (opts.recolor ~= false and (opts.selected and Z.HUE.gold or Z.HUE.violet) or nil)
    local ftint = opts.tint
    okk = drawFrame(kind, state, x, y + lift, w, h, 0, (kind == "peq" and not enabled) and {.5, .5, .55} or (ftint and enabled and ftint) or WHITE, alpha)
    -- pulso dorado de los botones principales / seleccionado
    if enabled and (opts.pulse or opts.selected) and okk then
        local p = sin(app.t * 5) * .5 + .5
        local mode = g.getBlendMode()
        g.setBlendMode("add")
        drawFrame(kind, "hover", x, y + lift, w, h, 0, WHITE, (.10 + .22 * p) * alpha)
        g.setBlendMode(mode)
    end
    if iflash > .01 then
        local mode = g.getBlendMode()
        g.setBlendMode("add")
        drawFrame(kind, "hover", x, y + lift, w, h, 0, WHITE, iflash * .7 * alpha)
        g.setBlendMode(mode)
    end
    Z.recolorHue = nil
    Z.noGem = false
    -- texto + icono, centrados en el hueco interior liso (entre las gemas de las caperuzas)
    local K = KINDS[kind]
    local capD = (noGem and 16 or K.gem) * h / K.H   -- las gemas sobresalen de la caperuza: zona prohibida a su escala real (sin gemas, solo el marco)
    local inner = w - 2 * capD - 2 * K.pad * h / K.H   -- hueco seguro = ancho - ambas caperuzas - margen
    local fkind = opts.font or "ui"
    local size = opts.size or (h < 46 and 17 or 20)
    local minSize = opts.minSize or 10
    local hasIcon = opts.icon ~= nil
    local lbl = Lang.tr(label or "")
    local gap = lbl ~= "" and max(5, floor(h / 10)) or 0
    -- 1) reduce el cuerpo hasta que icono + hueco + etiqueta quepan; 2) si en el mínimo no cabe, abrevia con «...»
    local function total(sz, str)
        return (hasIcon and sz * 1.05 + gap or 0) + (str ~= "" and T.font(fkind, sz):getWidth(str) or 0)
    end
    if not opts.content then
        while size > minSize and total(size, lbl) > inner do size = size - 1 end
        if total(size, lbl) > inner then lbl = fitLabel(lbl, fkind, size, inner - (hasIcon and size * 1.05 + gap or 0)) end
    end
    local f = T.font(fkind, size)
    local oWB = T.waveBtn; T.waveBtn = .4   -- etiqueta de botón: onda mínima
    local txt = enabled and {1, .97, .88} or {.80, .76, .84}   -- apagado: más claro que antes, pero distinguible del activo
    if state == "hover" and enabled then txt = {1, 1, .92} end
    local ty = y + lift + (h - f:getHeight()) / 2 + 1
    local cyy = y + lift + h / 2
    T.gAlpha = oldA * ia
    if opts.content then
        -- contenido propio (icono + título + subtítulo): content(x, y, w, h, color) en el hueco seguro del botón
        local pw = capD + K.pad * h / K.H
        opts.content(x + pw, y + lift, w - pw * 2, h, txt)
    elseif hasIcon then
        local tw = lbl ~= "" and f:getWidth(lbl) or 0
        local iw = size * 1.05
        local tot = tw + iw + (lbl ~= "" and gap or 0)
        local sx = x + (w - tot) / 2
        T.icon(opts.icon, sx + iw / 2 + 1, cyy + 1, size * .52, {0, 0, 0}, .4)
        T.icon(opts.icon, sx + iw / 2, cyy, size * .52, opts.iconColor or txt)
        if lbl ~= "" then T.shadowText(lbl, sx + iw + gap, ty, fkind, size, txt) end
    else
        local tw = f:getWidth(lbl)
        T.shadowText(lbl, x + (w - tw) / 2, ty, fkind, size, txt)
    end
    T.gAlpha = oldA
    T.waveBtn = oWB
    g.pop()
    if enabled and not it then
        app.hits[#app.hits + 1] = {x = x + ox, y = y + oy, w = w, h = h, fn = fn, id = id}
    end
    return over, lift
end

return Z
