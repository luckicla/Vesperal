-- Inicio de expedición (~2,3 s): tras confirmar en «Nueva expedición» y antes del primer mapa.
--   0,00  la mesa se oscurece y el mazo elegido aparece en un montón
--   0,10  se baraja (las cartas se parten en dos mitades y se entrelazan)
--   0,85  el mazo se abre en abanico
--   0,95  dos velas se encienden a los lados (chispa, llama que titila) y suben ascuas
--   1,15  un arcano sale del abanico, sube al centro y se da la vuelta: «Acto I» y el nombre del acto
--   1,50  golpe de luz con ascuas; el arcano brilla un instante
--   2,00  el telón se cierra en negro y se abre el mapa (con su propia apertura: la niebla se aclara desde el primer lugar)
-- Clic o tecla: salta directamente al mapa. Sin movimiento (Opciones): sin barajado ni vuelo; el arcano aparece con fundidos.
-- Sonidos existentes: shuffle, draw, reveal_charge, flip, reveal_boom, chord.
local T = require("ui.theme")
local V = require("ui.cardview")
local B = require("ui.backdrop")
local K = require("data.content")
local R = require("logic.run")
local X = require("ui.fx")
local RF = require("ui.runfx")
local g = love.graphics
local S = {}

S.TOTAL = 2.4
local GOLD = {1, .82, .38}
local CX = 640

local function clamp(x) return math.max(0, math.min(1, x)) end
local function easeOut(t) t = clamp(t); return 1 - (1 - t) ^ 3 end
local function easeInOut(t) t = clamp(t); return t < .5 and 4 * t * t * t or 1 - (-2 * t + 2) ^ 3 / 2 end
local function lerp(a, b, k) return a + (b - a) * k end

local ROMAN = {"I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"}

function S.enter(app, args)
    local run = app.data.run
    S.t0 = app.t
    S.done = false
    S.fired = {}
    S.fx = X.new(app)
    S.motion = app.data.options.motion ~= false
    S.act = run and run.act or 1
    S.name = (run and R.actName(run)) or K.acts[1] or ""
    S.deck = run and K.deckById[run.deck]
    S.embT = 0
end

local function once(key, fn)
    if S.fired[key] then return end
    S.fired[key] = true
    pcall(fn)
end

local function finish(app)
    if S.done then return end
    S.done = true
    -- directo al mapa (sin fundido): su apertura (ui/runfx.lua) coge el relevo desde el negro
    if app.sceneName == "runstart" then app:switch("map") end
end

function S.update(app, dt)
    if S.done then return end
    local t = app.t - S.t0
    if RF.disabled() then finish(app); return end
    X.update(S.fx, dt)
    local fx = S.fx
    once("shuf", function() app:play("shuffle") end)
    if t >= .85 then once("fan", function() app:play("draw") end) end
    if t >= .95 then once("chg", function() app:play("reveal_charge") end) end
    if t >= 1.32 then once("flip", function() app:play("flip") end) end
    if t >= 1.5 then
        once("boom", function()
            app:play("reveal_boom"); app:play("chord")
            if S.motion then
                X.burst(fx, CX, 330, GOLD, 30, 520, .9, 5)
                X.burst(fx, CX, 330, {1, .55, .25}, 18, 380, .8, 4)
                X.ring(fx, CX, 330, 230, GOLD, .5)
                X.shake(fx, 6)
            end
            X.flashScreen(fx, {1, .93, .78}, S.motion and .55 or .2)
        end)
    end
    -- ascuas de las velas
    if S.motion and t > 1.0 and t < 2.1 then
        S.embT = S.embT + dt
        while S.embT > .06 do
            S.embT = S.embT - .06
            local d = 330 + 40
            X.embers(fx, CX - d - 6, 470, 12, 6, {1, .6, .25}, 1)
            X.embers(fx, CX + d - 6, 470, 12, 6, {1, .6, .25}, 1)
        end
    end
    if t >= S.TOTAL then finish(app) end
end

function S.mousepressed(app, x, y, b)
    if b == 1 then finish(app) end
    return true
end
function S.keypressed(app, key)
    finish(app)
    return true
end

-- Una vela: cera, mecha y llama que titila (capas).
local function candle(app, x, y, lit, t)
    local w, h = 22, 92
    T.rrect(x - w / 2 + 3, y + 6, w, h, 4, {0, 0, 0}, .4)
    T.rrect(x - w / 2, y, w, h, 4, {.88, .82, .66}, 1)
    T.rrect(x - w / 2, y, w * .38, h, 4, {1, 1, 1}, .18)
    T.rrect(x - w / 2, y, w, 10, 4, {.98, .94, .80}, 1)
    T.color({.12, .08, .06}, 1)
    g.rectangle("fill", x - 1, y - 10, 2, 11)
    if lit <= 0 then return end
    local fl = S.motion and (math.sin(t * 17 + x) * .5 + math.sin(t * 29 + x * .3) * .3) or 0
    local s = lit * (1 + .08 * fl)
    T.glow(x, y - 28, 130 * s, {1, .6, .25}, .38 * lit)
    T.glow(x, y - 24, 60 * s, {1, .85, .5}, .5 * lit)
    T.color({1, .45, .12}, lit)
    g.ellipse("fill", x + fl * 1.5, y - 22, 9 * s, 20 * s)
    T.color({1, .78, .28}, lit)
    g.ellipse("fill", x + fl, y - 18, 5.5 * s, 13 * s)
    T.color({1, .98, .85}, lit)
    g.ellipse("fill", x + fl * .6, y - 14, 2.6 * s, 7 * s)
end

-- Cara del arcano: marco dorado, ilustración del mazo, «Acto I» y el nombre del acto.
local function tarotFace(w, h, a)
    local x, y = -w / 2, -h / 2
    T.rrect(x - 4, y - 4, w + 8, h + 8, 14, {.55, .40, .14}, a)
    T.rrect(x - 1, y - 1, w + 2, h + 2, 12, GOLD, a)
    T.rrect(x + 3, y + 3, w - 6, h - 6, 10, {.07, .04, .10}, a)
    local ax, ay, aw, ah = x + 14, y + 14, w - 28, h * .56
    if S.deck and S.deck.art then
        V.art(S.deck.art, ax, ay, aw, ah, nil, a)
    else
        T.rrect(ax, ay, aw, ah, 4, {.18, .10, .26}, a)
    end
    T.color(GOLD, a * .9)
    g.setLineWidth(2)
    g.rectangle("line", ax, ay, aw, ah)
    g.setLineWidth(1)
    T.vgrad(ax, ay + ah * .55, aw, ah * .45, {.07, .04, .10}, .8 * a, true)
    local ty = ay + ah + 12
    local idioma = require("idioma")
    local roman = ROMAN[S.act] or tostring(S.act)
    T.spaced(idioma.tr("Acto ") .. roman, x, ty, "display", 26, GOLD, w, "center", .08, a)
    T.color(GOLD, a * .6)
    g.rectangle("fill", -40, ty + 38, 80, 2)
    T.text("— " .. idioma.tr(S.name) .. " —", x + 14, ty + 48, "ui", 16, T.paper, w - 28, "center", a)
end

function S.draw(app)
    local t = app.t - S.t0
    local fx = S.fx
    B.draw(app, "newrun", .3)
    -- telón: oscurece la mesa al empezar y se cierra en negro al acabar
    local veil = .55 * easeOut(t / .3)
    local close = clamp((t - 1.95) / (S.TOTAL - 1.95))
    T.color({.02, .01, .04}, math.max(veil, close))
    g.rectangle("fill", T.X0, T.Y0, T.X1 - T.X0, T.Y1 - T.Y0)
    local ox, oy = X.offset(fx)
    g.push()
    g.translate(ox, oy)
    local m = S.motion
    local fade = easeOut(t / .25) * (1 - close)
    -- brillo de fondo que crece con la revelación
    local reveal = clamp((t - 1.32) / .4)
    T.glow(CX, 330, 360 + 120 * reveal, {.55, .3, .85}, .18 * fade + .18 * reveal * fade)
    -- velas
    local lit = clamp((t - .95) / .25)
    local d = 330 + 40
    candle(app, CX - d, 500, lit * fade, app.t)
    candle(app, CX + d, 500, lit * fade, app.t)
    -- el mazo: montón -> barajado -> abanico
    local N = 11
    local w = 150
    local shufK = clamp((t - .1) / .75)
    local fanK = easeInOut((t - .85) / .55)
    local settle = 1 - easeOut((t - 1.3) / .4) * .55      -- el abanico se apaga cuando sale el arcano
    for i = 1, N do
        local u = (i - 1) / (N - 1)                       -- 0..1
        -- montón
        local sx, sy, rot = CX + (i - 6) * .8, 450 - i * 1.6, 0
        if m and t >= .1 and t < .85 then
            -- partido en dos mitades que se entrelazan (cada carta va a un lado y vuelve)
            local side = (i % 2 == 0) and 1 or -1
            local sp = math.sin(shufK * math.pi * 3) ^ 2 * 110 * (1 - shufK * .3)
            sx = sx + side * sp
            sy = sy - math.abs(math.sin(shufK * math.pi * 3 + i)) * 18 * (1 - shufK)
            rot = side * math.sin(shufK * math.pi * 3) * .12
        end
        -- abanico
        local an = lerp(-.8, .8, u)
        local fxp, fyp = CX + math.sin(an) * 430, 840 - math.cos(an) * 430
        local x, y = lerp(sx, fxp, fanK), lerp(sy, fyp, fanK)
        local r = lerp(rot, an, fanK)
        if not m then x, y, r = (t < .85) and sx or fxp, (t < .85) and sy or fyp, (t < .85) and 0 or an end
        local a = fade * (t < .85 and 1 or settle)
        if a > 0 then
            V.back(x, y, w, {rot = r, alpha = a, shadow = true, owner = false})
        end
    end
    -- el arcano: sale del abanico, sube al centro y se da la vuelta
    if t > .98 then
        local rise = easeInOut((t - .98) / .5)
        local flipK = clamp((t - 1.3) / .4)
        local cx, cy = CX, lerp(520, 330, rise)
        local cw = lerp(150, 280, rise)
        local ch = cw * V.CH / V.CW
        local glowK = clamp((t - 1.5) / .15) * (1 - clamp((t - 1.75) / .4))
        T.glow(cx, cy, cw * 1.1, GOLD, (.18 * rise + .45 * glowK) * fade)
        local fxs = m and math.max(.02, math.abs(math.cos(flipK * math.pi))) or 1
        local a = fade * clamp((t - .98) / .12)
        if flipK < .5 then
            V.back(cx, cy, cw, {flip = fxs, alpha = a, shadow = true, owner = false})
        else
            g.push()
            g.translate(cx, cy)
            g.scale(fxs, 1)
            tarotFace(cw, ch, a * (m and 1 or clamp((t - 1.5) / .3)))
            g.pop()
        end
    end
    X.draw(fx)
    g.pop()
    if fx.flash > 0 then
        T.color(fx.flashColor, fx.flash * .8)
        g.rectangle("fill", T.X0, T.Y0, T.X1 - T.X0, T.Y1 - T.Y0)
    end
    if t > .5 and t < 1.6 then
        T.text("Clic o Espacio para saltar", 0, T.Y1 - 34, "ui", 13, T.muted, T.X1 - 24, "right", .7 * clamp((t - .5) / .3) * (1 - clamp((t - 1.3) / .3)))
    end
end

return S
