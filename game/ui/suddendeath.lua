-- Muerte súbita (pantalla): cartel grande en el centro con el estilo del de Victoria/Derrota (velo, resplandor, título display 84 y
-- subtítulo); después se encoge y viaja a una esquina, donde queda como indicador fijo con el contador de vida que se pierde.
-- Además, el fondo animado (ui/backdrop.lua) se mueve más rápido y tira a rojo mientras dura (SD.backdrop).
-- Solo pantalla: la regla vive en logic/ (fight.lua en el duelo, ffa.lua en el todos contra todos).
--   local st = SD.new()
--   SD.on(st, app, n[, quiet])     llega la muerte súbita (n = vida que se pierde); quiet: ya llevaba tiempo, sin cartel (partida cargada)
--   SD.backdrop(app, st)           cada fotograma antes de B.draw
--   SD.draw(app, st, chip[, sub])  cartel e indicador; chip = {x, y, w, h}: esquina donde se queda
--   SD.chip(app, st, x, y, w, h, text)  solo el indicador (la escena pone su propio texto)
local T = require("ui.theme")
local g = love.graphics
local SD = {}

local POSTER, MOVE = 2.4, .8     -- segundos con el cartel en el centro y que tarda en irse a la esquina
local RED = {1, .30, .26}

function SD.new() return {t0 = nil, n = 0} end

function SD.on(st, app, n, quiet)
    if not st then return end
    if n then st.n = n end
    if not st.t0 then st.t0 = quiet and (app.t - 99) or app.t end
end

function SD.active(st) return st ~= nil and st.t0 ~= nil end

-- Cuánto afecta al fondo (0..1, sube en unos segundos para que no haya saltos).
function SD.backdrop(app, st)
    if st and st.t0 then app.sudden = {t = app.t, k = math.min(1, (app.t - st.t0) / 4)} end
end

local function smooth(k) k = math.max(0, math.min(1, k)); return k * k * (3 - 2 * k) end

function SD.chip(app, st, x, y, w, h, text, a)
    a = a or 1
    local pul = app.data.options.motion and (.75 + .25 * math.sin(app.t * 4)) or 1
    T.rrect(x, y, w, h, 8, {.14, .03, .05}, .88 * a)
    T.rrect(x + .5, y + .5, w - 1, h - 1, 8, RED, (.55 + .4 * pul) * a, "line")
    T.text("¡Muerte súbita!", x + 10, y + 3, "bold", 13, RED, w - 20, "left", a)
    T.text(text, x + 10, y + 3 + 16, "ui", 12, T.paper, w - 20, "left", a)
end

function SD.draw(app, st, chip, sub)
    if not st or not st.t0 then return end
    local t = app.t - st.t0
    local W = T.W
    local n = st.n or 0
    local line = "-" .. n .. " de vida por turno"
    if t >= POSTER + MOVE then
        if chip then SD.chip(app, st, chip.x, chip.y, chip.w, chip.h, line) end
        return
    end
    local m = smooth((t - POSTER) / MOVE)          -- 0 en el centro, 1 en la esquina
    local k = smooth(t / .4)
    local veil = k * (1 - m)
    -- mismo estilo que Victoria / Derrota
    T.fill({.02, .01, .03}, .6 * veil)
    T.glow(W / 2, 300, 380, RED, .3 * veil)
    local tx, ty, sc = W / 2, 262, 1
    if chip then
        local cx, cy = chip.x + 62, chip.y + 10
        tx, ty, sc = W / 2 + (cx - W / 2) * m, 262 + (cy - 262) * m, 1 + (13 / 84 - 1) * m
    end
    g.push()
    g.translate(tx, ty)
    g.scale(sc, sc)
    T.shadowText("¡Muerte súbita!", -W / 2, -42 - (1 - k) * 30, "display", 84, RED, W, "center", chip and (1 - m * m) * k or k * (1 - m))
    g.pop()
    T.text(sub or ("Cada turno pierdes " .. n .. " de vida: alguien tiene que caer"), 0, 330, "ui", 20, T.paper, W, "center", veil)
    if chip and m > .6 then SD.chip(app, st, chip.x, chip.y, chip.w, chip.h, line, (m - .6) / .4) end
end

return SD
