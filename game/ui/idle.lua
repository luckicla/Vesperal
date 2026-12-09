-- Animación viva por elemento (solo dibujo; los hits y los clics NUNCA se mueven). Nada rebota todo a la vez:
-- cada elemento tiene su movimiento (retrato: balanceo, mazo: destello, botones: pulso, maná: titileo,
-- rótulos: onda por letra con T.waveText) y lo estático no se mueve.
--  * Combate: I.begin(app, still) al empezar a dibujar y I.finish() al acabar. Con la opción de movimiento apagada,
--    o mientras se arrastra / se elige objetivo (still), todo queda quieto.
--  * Menú: I.par(app) da el parallax del ratón (muy sutil, suavizado; en móvil, quieto).
local g = love.graphics
local sin, min, max, floor = math.sin, math.min, math.max, math.floor
local I = {active = false, k = 1}

local function motionOn(app)
    return app and app.data and app.data.options and app.data.options.motion ~= false
end
I.motionOn = motionOn

-- Fase propia de cada clave (número o texto).
local function phaseOf(k)
    if type(k) == "number" then return (k * 2.399) % 6.2832 end
    local h = 0
    for c in tostring(k):gmatch(".") do h = (h * 31 + c:byte()) % 9973 end
    return h * .0063
end
I.phase = phaseOf

-- Empieza el dibujo del combate. still = true (arrastrando o eligiendo objetivo): se calma suavemente.
function I.begin(app, still)
    I.app = app
    I.active = motionOn(app) and true or false
    local dt = min(app.dt or .016, .05)
    local target = still and 0 or 1
    I.k = I.k + (target - I.k) * min(1, dt * 7)
    if math.abs(target - I.k) < .003 then I.k = target end
    if not I.active then I.k = 1 end
end
function I.finish() I.active = false end

-- Sin vaivén global: el fondo y lo estático (mesa, huecos, paneles, marcos, rótulos) NO se mueven.
-- Estas funciones se conservan por compatibilidad y devuelven siempre "quieto".
-- I.off(key, amp): baile suave de UNA carta (dx, dy, dr, sc). Cada clave tiene periodo y fase propios; el fondo no usa esto.
function I.off(key, amp)
    if not I.active or not I.app then return 0, 0, 0, 1 end
    local dy, r = I.dance(I.app, key, (amp or 2) * .9, 1.2)
    return 0, dy * I.k, r * I.k, 1
end
function I.beat() return .5 end
-- I.push/I.pop: g.push/g.pop sin movimiento (los bloques estáticos). Para animar un elemento concreto: I.sway, I.pulse, I.twinkle...
function I.push() g.push() end
function I.pop() g.pop() end
function I.wrap(key, cx, cy, amp, fn)
    g.push()
    local ok, err = pcall(fn)
    g.pop()
    if not ok then error(err, 0) end
end

-- Animaciones PROPIAS de cada elemento (pequeñas y desincronizadas por clave; solo dibujo).
-- Cada una necesita su g.pop() y devuelve 0 de movimiento si el combate no está animando.
-- Balanceo lento del retrato: giro de ±deg grados alrededor de (cx, cy).
function I.sway(key, cx, cy, deg, period)
    g.push()
    if not I.active then return end
    local ph = phaseOf(key)
    local r = sin(I.app.t * 6.2832 / (period or 7) + ph) * (deg or 1.2) * .01745 * I.k
    g.translate(cx, cy); g.rotate(r); g.translate(-cx, -cy)
end
-- Pulso suave de escala (botones): amt = fracción (0.02 = 2 %).
function I.pulse(key, cx, cy, amt, period)
    g.push()
    if not I.active then return end
    local ph = phaseOf(key)
    local k = 1 + sin(I.app.t * 6.2832 / (period or 3.6) + ph) * (amt or .02) * I.k
    g.translate(cx, cy); g.scale(k, k); g.translate(-cx, -cy)
end
-- Baile de una carta de la baza de póker: vaivén vertical y giro mínimos, con periodo y fase propios.
-- Devuelve dy (px), rot (rad). Quieto con la opción de movimiento apagada.
function I.dance(app, key, amp, deg)
    if not motionOn(app) then return 0, 0 end
    local ph = phaseOf(key)
    local per = 2.6 + (ph % 1.7)            -- 2.6..4.3 s, distinto por carta
    local per2 = 3.4 + ((ph * 1.7) % 2.1)
    local t = app.t or 0
    local dy = sin(t * 6.2832 / per + ph) * (amp or 1.5)
    local r = sin(t * 6.2832 / per2 + ph * 2.3) * (deg or 1.5) * .01745
    return dy, r
end
-- Destello ocasional 0..1: una vez cada `period` s dura `dur` s (el resto del tiempo, 0).
function I.shimmer(key, period, dur)
    if not I.active then return 0 end
    period, dur = period or 6, dur or .9
    local t = (I.app.t + phaseOf(key) * period / 6.2832) % period
    if t > dur then return 0 end
    return sin(t / dur * 3.1416)
end
-- Titileo 0..1 (centelleo de un icono): rápido e irregular, propio de cada clave.
function I.twinkle(key, rate)
    if not I.active then return .5 end
    local ph = phaseOf(key)
    local t = I.app.t * (rate or 1)
    local v = sin(t * 2.3 + ph) * .6 + sin(t * 3.7 + ph * 1.9) * .4
    return .5 + v * .5
end

-- Parallax del ratón del menú ---------------------------------------------------
-- Devuelve el desplazamiento en px de una capa: depth = px máximos de esa capa (3-4 lejanas, 1-2 botones).
local P = {x = 0, y = 0, t = -1}
function I.par(app, depth)
    if not motionOn(app) or app.mobile or not app.mx then return 0, 0 end
    if P.t ~= app.t then
        local dt = min(app.dt or .016, .05)
        local W, H = 1280, 720
        local tx = max(-1, min(1, (app.mx - W / 2) / (W / 2)))
        local ty = max(-1, min(1, (app.my - H / 2) / (H / 2)))
        local f = min(1, dt * 1.6)   -- lerp lento
        P.x, P.y = P.x + (tx - P.x) * f, P.y + (ty - P.y) * f
        P.t = app.t
    end
    return -P.x * depth, -P.y * depth
end

return I
