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
local function drawSeal(stage, x, y, sc, rot, flash, alpha)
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

-- ===================================================================================
-- INTRO
-- ===================================================================================
local TI = {fall0 = .15, hit = .6, irisA = .65, irisB = 1.75, charge = .9, cracks = {1.0, 1.25, 1.5, 1.75}, brk = 2.0,
    logo = 2.15, btn = 2.4, gap = .07, dur = .3}

function Z.startIntro(app)
    if not motionOn(app) then return end
    app.introDone = true
    Z.intro = {fresh = true, t = 0, speed = 1, skipped = false, ev = {}, order = {}, landed = {}, nBtn = 0, Rmax = irisMax()}
    Z.dark = 1
    local it = Z.intro
    local function ev(t, f) it.ev[#it.ev + 1] = {t = t, f = f} end
    ev(.12, function() playSfx(app, "whoosh") end)
    ev(TI.hit, function() playSfx(app, "thud"); hit(app, 14, .35); dust(app, CX, CY, 40, 380, .9, 6); FX.ring(fxOf(app), CX, CY, 150, GOLD2, .6) end)
    ev(TI.irisA, function() playSfx(app, "slide") end)
    ev(TI.charge, function() playSfx(app, "reveal_charge") end)
    for i, c in ipairs(TI.cracks) do
        ev(c, function() playSfx(app, "hit", .7 + i * .08); hit(app, 4 + i * 2, .1)
            dust(app, CX + (rand() - .5) * 140, CY + (rand() - .5) * 140, 8 + i * 3, 220, .7, 5) end)
    end
    ev(TI.brk, function()
        playSfx(app, "rip"); playSfx(app, "reveal_boom"); hit(app, 22, .6)
        FX.shockwave(app, CX, CY, 1.5)   -- la misma onda expansiva que la victoria
        explode(app, 1)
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
    return {logo = prog(it.t, TI.logo, TI.logo + .5), logoT = it.t - TI.logo, ui = prog(it.t, TI.logo + .1, TI.logo + .6), online = prog(it.t, TI.logo + .5, TI.logo + .75), t = it.t}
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
    for _, e in ipairs(it.ev) do
        if not e.done and it.t >= e.t then e.done = true; e.f() end
    end
    -- el fondo empieza a verse en las últimas grietas (no al principio) y se descubre del todo con la onda del estallido
    local target = 1 - .65 * eio(prog(it.t, 1.5, TI.brk)) - .35 * eio(prog(it.t, TI.brk, TI.brk + .5))
    local cur = Z.dark or 1
    if target < cur then cur = it.skipped and max(target, cur - dt * 4) or target end
    Z.dark = cur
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
        Z.intro = nil; Z.dark = nil
    end
end

-- ===================================================================================
-- TRANSICIÓN DE CARGA (inversa de la intro)
-- ===================================================================================
local ZONE = {menu = true, bazaar = true, album = true, options = true, stats = true, newrun = true, mods = true, login = true,
    online_shop = true, friends = true, leaderboard = true, online_inventory = true}
local TL = {close = .55, flyA = .1, flyB = .78, asm = .78, sw = .8, stages = {.88, .97, 1.06, 1.15}, charge = .9, brk = 1.4, openB = 2.1}
-- Pantallas que cargan recursos de verdad la primera vez que se abren en la sesión (imágenes, mods, listas grandes).
local HEAVY = {album = true, bazaar = true, newrun = true, mods = true, stats = true, online_shop = true, leaderboard = true, online_inventory = true}
local visited = {}

-- El sello solo cuando hay algo que cargar de verdad: primera visita de la sesión a una pantalla pesada. Siempre se marca la visita.
function Z.wantsSeal(app, from, to)
    local first = not visited[to]
    visited[to] = true
    return first and HEAVY[to] and ZONE[from] and ZONE[to] and from ~= to and motionOn(app) and app.scene ~= nil and not Z.intro
end
function Z.markVisited(name) visited[name] = true end

function Z.newTrans(app, name, args)
    local k = SEAL_S / 512
    local tr = {kind = "seal", to = name, args = args, t = 0, tt = 0, speed = 1, switched = false, ev = {}, fl = {}, Rmax = irisMax()}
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
    if tr.skipped then return end
    tr.skipped = true
    if tr.tt < TL.brk - .02 then
        for _, e in ipairs(tr.ev) do if e.t < TL.brk and not e.done then e.done = true end end
        tr.tt = TL.brk - .02
    end
    tr.speed = 2.4
end

-- Devuelve true al terminar.
function Z.updateTrans(app, tr, dt)
    tr.tt = tr.tt + dt * tr.speed
    local tt = tr.tt
    for _, e in ipairs(tr.ev) do
        if not e.done and tt >= e.t then e.done = true; e.f() end
    end
    if not tr.switched and tt >= TL.sw then
        tr.switched = true
        app:switch(tr.to, tr.args)
    end
    -- el hold: chispas que convergen en el sello
    if tt > TL.asm and tt < TL.brk and floor(tt * 30) ~= tr.lastSpark then
        tr.lastSpark = floor(tt * 30)
        if tr.lastSpark % 4 == 0 then FX.inward(fxOf(app), CX, CY, 240, GOLD2, 1) end
    end
    if tt < TL.close then Z.dark = eio(prog(tt, 0, TL.close))
    elseif tt < TL.brk then Z.dark = 1
    else Z.dark = 1 - eio(prog(tt, TL.brk, TL.openB)) end
    if tt >= TL.openB and tr.switched then
        Z.dark = nil
        return true
    end
    return false
end

local function drawTrans(app, tr)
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
        local hold = prog(tt, TL.stages[4], TL.brk)
        sc = sc * (1 + .015 * sin(tt * 8) * hold)
        drawSeal(stage, CX, CY, sc, 0, hold * .3 + max(0, 1 - since * 4) * .2, 1)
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

function Z.drawOverlay(app)
    local it, tr = Z.intro, (app.trans and app.trans.kind == "seal") and app.trans or nil
    if (it or tr) and Z.dark and Z.dark > .003 then
        g.setColor(DARK[1], DARK[2], DARK[3], Z.dark)
        g.rectangle("fill", T.X0 - 2, T.Y0 - 2, T.X1 - T.X0 + 4, T.Y1 - T.Y0 + 4)
    end
    if it then
        local t = it.t
        if t > TI.fall0 and t < TI.brk then
            local k = prog(t, TI.fall0, TI.hit)
            local f = ei(k)
            local y, sc, rot = lerp(-80, CY, f), lerp(2.6, 1, f), (1 - f) * -.5
            local since = t - TI.hit
            if since > 0 then sc = sc * (1 + .07 * exp(-since * 9) * cos(since * 40)) end
            local stage = 0
            for _, c in ipairs(TI.cracks) do if t >= c then stage = stage + 1 end end
            local jit = prog(t, 1.6, TI.brk) * 5
            local lastC = TI.hit
            for _, c in ipairs(TI.cracks) do if t >= c then lastC = c end end
            local fl = max(0, 1 - (t - lastC) * 6) * .5 + prog(t, 1.75, TI.brk) * .5
            drawSeal(stage, CX + (rand() - .5) * jit, y + (rand() - .5) * jit, sc, rot, fl, clamp(k * 5))
        end
    elseif tr then
        drawTrans(app, tr)
    end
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
    grande = {prefix = "boton_grande_a_", W = 480, H = 120, cap = 62},
    normal = {prefix = "boton_a_", W = 320, H = 80, cap = 42},
    peq    = {prefix = "boton_peq_a_", W = 200, H = 56, cap = 30},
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

-- Dibuja la imagen del botón en (x,y,w,h): caperuzas a su escala (sin deformar) y el centro liso estirado.
local function drawFrame(kind, state, x, y, w, h, r, gc, ga)
    local K = KINDS[kind]
    local im = img(DIR .. "botones/" .. K.prefix .. state .. ".png", "nearest") or img(DIR .. "botones/" .. K.prefix .. "normal.png", "nearest")
    if not im then return false end
    local q = quadsFor(kind, im)
    local s = h / K.H
    local cap = min(K.cap * s, w / 2)
    local csx = cap / K.cap
    g.setColor(gc[1], gc[2], gc[3], ga)
    g.draw(im, q[1], x, y, 0, csx, s)
    g.draw(im, q[3], x + w - cap, y, 0, csx, s)
    local mw = w - 2 * cap
    if mw > 0 then g.draw(im, q[2], x + cap, y, 0, mw / (K.W - 2 * K.cap), s) end
    return true
end

local hov = {}
local WHITE = {1, 1, 1}
local BLACK = {0, 0, 0}

-- Z.button(app, id, label, x, y, w, h, fn, opts): igual que T.button. opts: kind ("grande" | "normal" | "peq"), icon, size, font,
-- disabled, selected, pulse, tint (color que multiplica el marco), content (function(x, y, w, h, txtColor) dibuja el interior). Devuelve over, lift.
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
    g.scale(pk, pk)
    g.translate(-cx, -cy)
    -- sombra
    local alpha = oldA * ia
    local okk = true
    if kind == "peq" and state == "apagado" then state = "normal" end
    g.setColor(0, 0, 0, .38 * alpha)
    do
        local K = KINDS[kind]
        -- sombra: el mismo marco en negro, desplazado
        drawFrame(kind, "normal", x + 1, y + 6, w, h, 0, BLACK, .38 * alpha)
    end
    okk = drawFrame(kind, state, x, y + lift, w, h, 0, (kind == "peq" and not enabled) and {.5, .5, .55} or (opts.tint and enabled and opts.tint) or WHITE, alpha)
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
    -- texto + icono, centrados en el hueco interior
    local K = KINDS[kind]
    local capD = K.cap * h / K.H
    local inner = w - 2 * capD
    local size = opts.size or (h < 46 and 17 or 20)
    local fkind = opts.font or "ui"
    local iconW = opts.icon and 1.05 or 0
    while size > 11 do
        local tw = label ~= "" and T.width(label, fkind, size) or 0
        if tw + size * iconW + (opts.icon and label ~= "" and 8 or 0) <= inner - 6 then break end
        size = size - 1
    end
    local f = T.font(fkind, size)
    local oWB = T.waveBtn; T.waveBtn = .4   -- etiqueta de botón: onda mínima
    local txt = enabled and {1, .97, .88} or {.55, .5, .58}
    if state == "hover" and enabled then txt = {1, 1, .92} end
    local ty = y + lift + (h - f:getHeight()) / 2 + 1
    local cyy = y + lift + h / 2
    T.gAlpha = oldA * ia
    if opts.content then
        -- contenido propio (icono + título + subtítulo): content(x, y, w, h, color) en el hueco del botón
        opts.content(x + capD * .85, y + lift, w - capD * 1.7, h, txt)
    elseif opts.icon then
        local tw = label ~= "" and f:getWidth(label) or 0
        local iw = size * 1.05
        local total = tw + iw + (label ~= "" and 8 or 0)
        local sx = x + (w - total) / 2
        T.icon(opts.icon, sx + iw / 2 + 1, cyy + 1, size * .52, {0, 0, 0}, .4)
        T.icon(opts.icon, sx + iw / 2, cyy, size * .52, opts.iconColor or txt)
        if label ~= "" then T.shadowText(label, sx + iw + 8, ty, fkind, size, txt) end
    else
        T.shadowText(label, x + capD * .4, ty, fkind, size, txt, w - capD * .8, "center")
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
