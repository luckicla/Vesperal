-- Micro-movimiento vivo (solo dibujo; los hits y los clics NUNCA se mueven).
--  * Combate: I.begin(app, still) al empezar a dibujar y I.finish() al acabar. Mientras está activo,
--    I.off(key, amp) da un desplazamiento/giro/escala diminutos y desfasados por clave, I.push/I.pop
--    (o I.wrap) mueven un bloque entero, y ui/theme.lua aplica el idle a botones, barras e iconos.
--    Amplitudes: amp en px (1-3 px, ±1 % de escala por cada 2 de amp, ≤ ±1° de giro).
--    Con la opción de movimiento apagada, o mientras se arrastra / se elige objetivo (still), todo queda quieto.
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

-- dx, dy (px), rot (rad) y sc (escala, ~1) de reposo para la clave. amp en px.
function I.off(key, amp, rate)
    if not I.active or I.k <= 0 then return 0, 0, 0, 1 end
    amp = amp or 2
    local t = I.app.t * (rate or 1)
    local ph = phaseOf(key)
    local k = I.k
    local dx = sin(t * .52 + ph * 1.7) * amp * .45 * k
    local dy = (sin(t * 1.15 + ph) * .65 + sin(t * .58 + ph * 1.9) * .35) * amp * k
    local rot = sin(t * .76 + ph * 1.3) * .0175 * min(1, amp / 2.4) * k
    local sc = 1 + sin(t * .64 + ph * .7) * .012 * min(1.6, amp / 2) * k
    return dx, dy, rot, sc
end

-- Pulso 0..1 muy lento (alpha, latido de bordes). Devuelve .5 (neutro) si no hay movimiento.
function I.beat(key, rate)
    if not I.active then return .5 end
    return .5 + sin(I.app.t * (rate or 1.7) + phaseOf(key)) * .5 * I.k
end

-- Mueve el dibujo de un bloque alrededor de (cx, cy). o.noRot / o.noScale / o.noMove lo recortan.
function I.push(key, cx, cy, amp, o)
    g.push()
    if not I.active then return end
    local dx, dy, rot, sc = I.off(key, amp)
    if o then
        if o.noRot then rot = 0 end
        if o.noScale then sc = 1 end
        if o.noMove then dx, dy = 0, 0 end
        if o.rot then rot = rot * o.rot end
    end
    g.translate(cx + dx, cy + dy)
    if rot ~= 0 then g.rotate(rot) end
    if sc ~= 1 then g.scale(sc, sc) end
    g.translate(-cx, -cy)
end
function I.pop() g.pop() end
function I.wrap(key, cx, cy, amp, fn, o)
    I.push(key, cx, cy, amp, o)
    local ok, err = pcall(fn)
    g.pop()
    if not ok then error(err, 0) end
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
