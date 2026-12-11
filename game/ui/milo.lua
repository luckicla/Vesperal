-- Presentación de Milo (el guía del juego, ui/guide.lua): la PRIMERA vez que se entra al juego (normal u online) se presenta,
-- halaga al jugador y coquetea un poco, en bocadillos de una línea que avanzan con clic. Después sigue lo de siempre
-- (la pregunta de la mano, ui/cursorpicker.lua, y la del tutorial básico, ui/tutor.lua / online/tutorial.lua).
--   * Se recuerda en los ajustes (app.data.options.milo_intro, que viajan con la cuenta): sale UNA vez, en los dos juegos.
--   * Se puede volver a ver desde Ayuda («Conocer a Milo»): M.start(app, {force = true}).
--   * M.due(app) la pide Cur.maybeAsk (ui/cursor.lua) en el menú; mientras esté pendiente, nada más le pisa el turno.
local Gd = require("ui.guide")

local M = {}
M.KEY = "milo_intro"

M.LINES = {
    "Vaya, vaya... una cara nueva en la mesa. Y qué cara, cielo.",
    "Soy Milo, y esto es Vesperial: naipes, noche y buena compañía.",
    "Me han mandado guiar a los recién llegados. Qué suerte la tuya.",
    "Con esas manos seguro que barajas de maravilla. Lo noto, ¿eh?",
    "No es que me importe si ganas... pero me caerías mejor ganando.",
    "Prometo portarme bien... casi siempre. Vamos, estrella.",
}

function M.seen(app)
    local o = app and app.data and app.data.options
    return o ~= nil and o[M.KEY] == true
end

-- ¿Falta por ver y no hay nada que se lo impida? (el menú es la única escena donde sale sola)
function M.pending(app)
    return app ~= nil and app.data ~= nil and not M.seen(app)
end

-- opts: {force = true (aunque ya se haya visto), done = fn al terminar o saltar}
function M.start(app, opts)
    opts = opts or {}
    if not app or app.guide or not app.data then return false end
    if not opts.force and M.seen(app) then return false end
    app.data.options = app.data.options or {}
    if not app.data.options[M.KEY] then
        app.data.options[M.KEY] = true          -- vista: se guarda ya (también si la salta)
        pcall(function() app:save() end)
    end
    local function fin() if opts.done then opts.done() end end
    Gd.say(app, M.LINES, {side = "left", done = fin, skip = fin})
    return true
end

return M
