-- Tutorial de Vesperal Online: El Loco (el bufón guía del juego, ui/guide.lua con art/ui/guia.png) explica, la primera vez
-- que entras en el menú online con sesión, la zona de amigos (Mayús derecho), los perfiles, los trueques y el inventario.
--   * Sale UNA vez por cuenta: la marca va en los ajustes (app.data.options.tut_online_amigos), que se guardan en la cuenta
--     (save_settings, online/sync.lua), así que tampoco vuelve a salir en otro ordenador.
--   * Se puede volver a ver desde Ayuda (scenes/help.lua: «Amigos y trueques») con Tut.start(app, true).
-- Lo llama online/init.lua en cada fotograma (solo en Vesperal Online).
require("online.i18n")
local Gd = require("ui.guide")

local Tut = {}
Tut.KEY = "tut_online_amigos"
Tut.DELAY = 1.2              -- segundos en el menú antes de que salga (que se vea el menú primero)

Tut.LINES = {
    "¡Hola, hola! Soy El Loco, el bufón de la Casa. Aquí, en Vesperal Online, se juega contra gente de verdad. Te enseño lo básico.",
    "Pulsa Mayús derecho en cualquier pantalla y se abre la zona de amigos: busca a gente por su nombre, mira quién está en línea e invítalos a tu sala.",
    "¿Quieres cotillear? Pulsa el nombre o el retrato de cualquier jugador (en amigos, la clasificación, la sala o al acabar una partida) y verás su perfil.",
    "Desde su perfil puedes proponerle un trueque: a la izquierda lo que das y a la derecha lo que pides. Cartas, foils y oro, combinados como quieras.",
    "Le llega a su bandeja de trueques (y un aviso en la zona de amigos): puede aceptar, rechazar o hacerte una contraoferta.",
    "El cambio solo se hace si los dos seguís teniendo todo, y de golpe: nada se pierde ni se duplica. Las cartas del regalo inicial no se cambian y las propuestas caducan a los 3 días.",
    "Y en Inventario tienes todo lo que consigues en la Tienda: marcos, dorsos, foils y mazos. Equípalo y presume. ¡Suerte en la mesa!",
}

local inMenu = 0

function Tut.seen(app)
    local o = app and app.data and app.data.options
    return o ~= nil and o[Tut.KEY] == true
end

-- Empieza la explicación (force: aunque ya se haya visto, desde Ayuda).
function Tut.start(app, force)
    if not app or app.guide then return false end
    if not force and Tut.seen(app) then return false end
    app.data.options = app.data.options or {}
    app.data.options[Tut.KEY] = true          -- vista (se guarda en la cuenta con los ajustes)
    pcall(function() app:save() end)
    Gd.say(app, Tut.LINES, {side = "right"})
    return true
end

function Tut.update(app, dt)
    if not app or Tut.seen(app) then inMenu = 0; return end
    local ok, Auth = pcall(require, "online.auth")
    if not ok or not Auth.loggedIn() then inMenu = 0; return end
    if app.sceneName ~= "menu" or app.modal or app.guide or app.trans then inMenu = 0; return end
    -- con el selector de modos abierto, esperar
    local okMP, MP = pcall(require, "online.modepanel")
    if okMP and MP.view and MP.view() ~= "main" then inMenu = 0; return end
    inMenu = inMenu + (dt or 0)
    if inMenu >= Tut.DELAY then
        inMenu = 0
        Tut.start(app)
    end
end

return Tut
