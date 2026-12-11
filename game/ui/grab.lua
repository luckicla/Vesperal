-- Agarrar y mover cosas del menú principal (offline y online, también el panel de modos de «Jugar»): botones y logotipo.
--   * Un clic corto sigue siendo un clic: el botón se activa AL SOLTAR (si no lo has arrastrado ni lo has mantenido).
--   * Si mantienes pulsado (más de HOLD s) o arrastras (más de MOVE px), lo coges: sigue al ratón con un poco de retraso,
--     se ladea con la velocidad y al soltarlo vuelve a su sitio rápido y casi sin rebote. Entonces NO hace clic.
--   * Solo en el menú, en PC (en móvil el toque ya va al soltar y desliza listas), sin ventana abierta ni transición.
--   * Solo los botones del menú (ids «m_...» y los del panel de modos) y el logotipo: nada más del juego cambia.
-- Enganches: Gb.offset (desde Z.button y el logotipo), Gb.press / Gb.release (desde main.lua).
local Gb = {}

local HOLD, MOVE = .28, 7
local items = {}        -- key -> {dx, dy, vx, vy, r, t}
local extra = {}        -- rectángulos agarrables que no son botones (logotipo), del último fotograma
local held = nil        -- {key, px, py, t0, grabbed, ox, oy}
local function T_inside(r, x, y) return x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h end

-- ¿Está activo? (menú, PC, sin ventanas, ni guía, ni transición, ni intro)
function Gb.on(app)
    if not app or app.mobile or app.sceneName ~= "menu" or app.modal or app.trans or app.loading then return false end
    if app.guide then return false end
    local Z = package.loaded["ui.sello"]
    if Z and Z.blocking then
        local ok, b = pcall(Z.blocking, app)
        if ok and b then return false end
    end
    return true
end

-- botones que se pueden coger: los del menú («m_...») y los del panel de modos de Vesperal Online («mm_...», «mode_...»)
function Gb.grabbable(id)
    return type(id) == "string" and (id:match("^m_") or id:match("^mm_") or id:match("^mode")) and true or false
end

local function step(it, tx, ty, mine, now)
    local dt = math.min(.05, math.max(0, now - (it.t or now)))
    it.t = now
    if dt <= 0 then return end
    local k, damp = mine and 420 or 1100, mine and 26 or 46   -- al soltar: vuelta seca (como mucho un rebote corto)
    for _ = 1, 4 do   -- en 4 pasos: estable aunque un fotograma tarde
        local h = dt / 4
        it.vx = it.vx + ((tx - it.dx) * k - it.vx * damp) * h
        it.vy = it.vy + ((ty - it.dy) * k - it.vy * damp) * h
        it.dx, it.dy = it.dx + it.vx * h, it.dy + it.vy * h
    end
    local tr = math.max(-.3, math.min(.3, it.vx * .0008))
    it.r = it.r + (tr - it.r) * math.min(1, dt * 12)
    -- quieto en su sitio: se borra (así todo vuelve a ser exactamente como antes)
    if not mine and math.abs(it.dx) < .3 and math.abs(it.dy) < .3 and math.abs(it.vx) < 3 and math.abs(it.vy) < 3 then
        it.dx, it.dy, it.vx, it.vy, it.r = 0, 0, 0, 0, 0
        it.rest = true
    else
        it.rest = false
    end
end

-- Desplazamiento (dx, dy) y giro de un elemento este fotograma. rect = true: lo registra como agarrable (logotipo).
function Gb.offset(app, key, x, y, w, h, rect)
    if rect then extra[key] = {x = x, y = y, w = w, h = h, t = app.t} end
    local it = items[key]
    local mine = held and held.key == key and held.grabbed
    if not it and not mine then return 0, 0, 0 end
    if not it then it = {dx = 0, dy = 0, vx = 0, vy = 0, r = 0, t = app.t}; items[key] = it end
    local tx, ty = 0, 0
    if mine then tx, ty = held.ox + (app.mx - held.px), held.oy + (app.my - held.py) end
    step(it, tx, ty, mine, app.t)
    if it.rest and not mine then items[key] = nil; return 0, 0, 0 end
    return it.dx, it.dy, it.r
end

-- Cada fotograma (desde love.update): pasa de «pulsado» a «cogido» al mantener o al arrastrar; cursor de mano cerrada.
function Gb.update(app)
    if not held then return end
    if not Gb.on(app) or not love.mouse.isDown(1) then
        if not love.mouse.isDown(1) then held = nil end
        return
    end
    if not held.grabbed then
        local moved = math.abs(app.mx - held.px) + math.abs(app.my - held.py)
        if moved > MOVE or app.t - held.t0 > HOLD then
            held.grabbed = true
            local it = items[held.key]
            if not it then it = {dx = 0, dy = 0, vx = 0, vy = 0, r = 0, t = app.t}; items[held.key] = it end
            held.ox, held.oy = it.dx, it.dy
            app:play("tap")
        end
    end
    if held.grabbed then require("ui.cursor").hint(app, "agarrar") end
end

-- Pulsación (desde love.mousepressed, antes que la escena): si cae en algo agarrable del menú, se queda pendiente y
-- devuelve true (el clic se decide al soltar).
function Gb.press(app, x, y, b)
    held = nil
    if b ~= 1 or not Gb.on(app) then return false end
    for i = #app.hits, 1, -1 do
        local h = app.hits[i]
        if T_inside(h, x, y) then
            if Gb.grabbable(h.id) then held = {key = h.id, px = x, py = y, t0 = app.t, hit = true}; return true end
            return false   -- otro botón encima: se comporta como siempre
        end
    end
    for key, r in pairs(extra) do
        if app.t - r.t < .2 and T_inside(r, x, y) then held = {key = key, px = x, py = y, t0 = app.t}; return true end
    end
    return false
end

-- Al soltar (desde love.mousereleased): si no se llegó a coger, es un clic normal sobre ese botón.
function Gb.release(app, x, y, b)
    if b ~= 1 or not held then return false end
    local h0 = held
    held = nil
    if h0.grabbed then return true end
    if h0.hit then
        for i = #app.hits, 1, -1 do
            local h = app.hits[i]
            if h.id == h0.key then app:play("tap"); h.fn(); return true end
        end
    end
    return true
end

function Gb.holding() return held ~= nil end


return Gb
