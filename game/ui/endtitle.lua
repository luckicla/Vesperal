-- Final de partida con la MISMA animación que el combate sin conexión (scenes/combat.lua): el gran título «Victoria» / «Derrota»
-- sobre la pantalla oscurecida, con sus efectos (derrota: onda roja hacia dentro, fondo rojo, cenizas que caen, sonido y música de
-- muerte; victoria: onda dorada, destello, sonido y acorde). Lo usan los finales online (duelo, relevos, cooperativo, todos contra
-- todos y torneo): primero esta animación y, después (o con un clic), el panel con los datos de la partida.
--
--   local es = E.new(app, {win = true|false, draw = true (empate), sub = "texto", fx = <fx ya existente>, silent = true (sin efectos:
--       ya se dispararon), force = true (repite la derrota aunque ya esté en curso), dur = 2.6, title = "..." })
--   E.active(app, es)        -> true mientras dura la animación (y no se ha saltado)
--   E.draw(app, es)          dibuja fondo oscuro, brillo, título y subtítulo; con fx propio, también las cenizas
--   E.skip(es)               la corta (clic / tecla)
--   E.k(app, es)             0..1 de cuánto ha aparecido el título
local T = require("ui.theme")
local X = require("ui.fx")
local E = {}

function E.new(app, o)
    o = o or {}
    local es = {t0 = app.t, win = o.win and true or false, draw = o.draw and true or false, sub = o.sub, title = o.title,
        dur = o.dur or 2.6, delay = o.delay or 0, dim = o.dim or .6}
    es.own = o.fx == nil
    es.fx = o.fx or X.new(app)
    if not o.silent then
        if es.draw then
            app:play("chord")
        elseif es.win then
            app:play("win")
            X.shockwave(app, 640, 360, 1.5)
            app:play("chord")
            X.flashScreen(es.fx, T.gold, .35)
            app.pulseTime = app.t
        else
            if o.force then app.defeatAt = nil end
            X.defeat(app, es.fx)
        end
    end
    return es
end

function E.active(app, es)
    return es ~= nil and not es.skipped and (app.t - es.t0) < es.dur
end

function E.skip(es) if es then es.skipped = true end end

function E.k(app, es)
    return math.max(0, math.min(1, (app.t - es.t0 - es.delay) / .4))
end

function E.draw(app, es)
    local k = E.k(app, es)
    -- se va en el último cuarto de segundo
    local left = es.dur - (app.t - es.t0)
    if left < .25 then k = k * math.max(0, left / .25) end
    local col = es.draw and T.paper or (es.win and T.gold or T.red)
    local old = T.gAlpha
    T.fill({.02, .01, .03}, es.dim * k)
    T.glow(T.W / 2, 300, 380, col, .3 * k)
    T.shadowText(es.title or (es.draw and "Empate" or (es.win and "Victoria" or "Derrota")), 0, 220 - (1 - k) * 30, "display", 84, col, T.W, "center", k)
    if es.sub and es.sub ~= "" then T.text(es.sub, 0, 330, "ui", 20, T.paper, T.W, "center", k) end
    if es.own then
        X.update(es.fx, math.min(app.dt or 0, .05))
        X.draw(es.fx)
    end
    T.gAlpha = old
end

return E
