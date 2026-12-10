-- Sensación física al arrastrar una carta de la mano (compartido por el duelo, el cooperativo y todos contra todos).
--  * Dg.step: la carta sigue al ratón, se levanta (escala y sombra desplazada) y se inclina según la velocidad con un muelle (vaivén).
--  * Dg.release: al soltar/cancelar la sombra vuelve a su sitio mientras la carta regresa suave a la mano.
--  * Dg.slotMark / Dg.slotDim: huecos válidos (borde encendido, relleno suave, brillitos) y no válidos (apagados).
--  * Dg.squash: aplastamiento corto al aterrizar en el hueco.
local g = love.graphics
local T = require("ui.theme")
local V = require("ui.cardview")
local Dg = {}
local sin, min, max = math.sin, math.min, math.max

-- v = visual de la carta {x, y, s, r}; (tx, ty) = ratón. Sustituye a approach() mientras se arrastra.
function Dg.step(v, tx, ty, dt, scale)
    dt = min(dt or .016, .05)
    local k = min(1, dt * 30)
    -- velocidad suavizada del ratón -> inclinación objetivo
    local mvx = (tx - (v.dmx or tx)) / max(dt, .001)
    v.dmx = tx
    v.dmv = (v.dmv or 0) + (mvx - (v.dmv or 0)) * min(1, dt * 12)
    local target = max(-.38, min(.38, v.dmv * .00045))
    v.x = v.x + (tx - v.x) * k
    v.y = v.y + (ty - v.y) * k
    v.s = v.s + ((scale or 1) - v.s) * min(1, dt * 14)
    -- muelle amortiguado: la carta se balancea al cambiar de velocidad
    v.rv = (v.rv or 0) + ((target - v.r) * 140 - (v.rv or 0) * 13) * dt
    v.r = v.r + v.rv * dt
    v.lift = (v.lift or 0) + (1 - (v.lift or 0)) * min(1, dt * 12)
    v.flash = max(0, (v.flash or 0) - dt * 3)
end

-- Cuando la carta ya no se arrastra: la sombra se recoge y se olvida la velocidad.
function Dg.release(v, dt)
    if (v.lift or 0) > 0 then v.lift = v.lift * (1 - min(1, (dt or .016) * 9)); if v.lift < .01 then v.lift = 0 end end
    v.dmx, v.dmv, v.rv = nil, nil, nil
end

-- Sombra desplazada hacia abajo según lo levantada que esté: dx, dy, alpha para V.card (shadowDX, shadowDY, shadowA).
function Dg.shadow(v)
    local l = v.lift or 0
    if l <= 0 then return nil, nil, nil end
    return 6 + l * 8, 10 + l * 24, .35 + l * .15
end

-- Aplastamiento (más ancha y baja) al aterrizar; land = 1 -> 0 durante la caída.
function Dg.squash(land)
    if not land or land <= 0 or land >= 1 then return 0 end
    return .09 * sin((1 - land) * math.pi)
end

-- Hueco válido para soltar (x, y, w, h esquina): relleno suave, borde encendido y luz suave.
function Dg.slotMark(x, y, w, h, r, col, seed)
    local p = .5 + .5 * sin((love.timer.getTime() or 0) * 4 + (seed or 0))
    T.rrect(x, y, w, h, r, col, .10 + .06 * p)
    g.setLineWidth(2); T.rrect(x + 1, y + 1, w - 2, h - 2, r, col, .75 + .2 * p, "line"); g.setLineWidth(1)
    V.cardLight(x + w / 2, y + h / 2, w, h, 0, col, 1, seed, true)
end

-- Hueco no válido mientras se arrastra: se apaga.
function Dg.slotDim(x, y, w, h, r)
    T.rrect(x, y, w, h, r, {0, 0, 0}, .38)
end

return Dg
