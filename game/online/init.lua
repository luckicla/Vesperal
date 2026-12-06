-- Punto de entrada de la capa online: require("online").
-- main.lua solo llama a registerScenes, boot, firstScene y update (todo con pcall).
local Build = require("online.build")
local Config = require("online.config")

local Online = {}
Online.build = Build

-- Escenas online (game/online/scenes/<nombre>.lua). Cada agente de pantalla añade la suya aquí.
Online.SCENES = {"login", "online_menu"}
-- Menú online, sala previa, amigos, perfil y clasificación (parte «menú»).
for _, n in ipairs({"lobby", "friends", "profile", "leaderboard"}) do Online.SCENES[#Online.SCENES + 1] = n end
-- Duelo y clasificatoria 1 contra 1 («duel» es el nombre que busca el registro de modos).
for _, n in ipairs({"match_duel", "duel", "match_result", "ranked_queue"}) do Online.SCENES[#Online.SCENES + 1] = n end
-- Cooperativo (coop es alias de coop_game), relevos, todos contra todos y torneos.
for _, n in ipairs({"coop_game", "coop", "relay", "ffa", "tournament"}) do Online.SCENES[#Online.SCENES + 1] = n end
-- Tienda online.
Online.SCENES[#Online.SCENES + 1] = "shop"
-- Archivos de escena que se registran con otro nombre (scenes/shop.lua es la Tienda online; la escena «shop» del juego es la
-- tienda de las expediciones y no se puede pisar).
Online.SCENE_NAMES = {shop = "online_shop"}

Online.active = false
Online.MATCH_SCENES = {match_duel = true, duel = true, coop = true, coop_game = true, relay = true, ffa = true}
Online.errors = {}          -- errores al cargar escenas (para depurar; nunca contienen tokens)

-- Añade las escenas online a la tabla de escenas de main.lua.
function Online.registerScenes(scenes)
    Online.sceneTable = scenes
    for _, name in ipairs(Online.SCENES) do
        local ok, sc = pcall(require, "online.scenes." .. name)
        if ok and type(sc) == "table" then scenes[Online.SCENE_NAMES[name] or name] = sc
        else Online.errors[#Online.errors + 1] = name .. ": " .. tostring(sc) end
    end
    -- entrada del modo relevos en el registro de modos (normas editables de la sala)
    local ok, err = pcall(require, "online.modes_relay")
    if not ok then Online.errors[#Online.errors + 1] = "modes_relay: " .. tostring(err) end
end

-- ¿Hay una escena registrada con ese nombre? (online/modes.lua lo usa para saber qué modos se pueden jugar.)
function Online.hasScene(name)
    return Online.sceneTable ~= nil and Online.sceneTable[name] ~= nil
end

-- Escena con la que arranca el juego.
function Online.firstScene(scenes)
    if Build.ONLINE_BUILD and scenes and scenes.online_menu then return "online_menu" end
    return "menu"
end

-- Escena con la que se abre el juego cuando el launcher lo lanza desde la ficha de Vesperal Online
-- (VESPERAL_START=online). Devuelve nombre y argumentos, o nil si la variable no está (entonces no cambia nada).
-- Se llama después de boot: ya están cargados el perfil y la sesión del launcher (VESPERAL_SESSION_FILE).
-- Con sesión va al menú online; sin ella, a la pantalla de inicio de sesión online y, al entrar, al menú online.
-- «Volver» y «Ir al juego normal» llevan siempre al menú principal normal.
function Online.requestedStart(scenes)
    if (os.getenv and os.getenv("VESPERAL_START") or "") ~= "online" then return nil end
    if not scenes then return nil end
    local ok, Auth = pcall(require, "online.auth")
    local logged = ok and Online.active and Auth.loggedIn()
    if logged and scenes.online_menu then return "online_menu" end
    if scenes.login then return "login", {back = "menu", next = "online_menu"} end
    if scenes.online_menu then return "online_menu" end
    return nil
end

-- Arranque (después de cargar el perfil). Sin servidor configurado ni sesión del launcher,
-- no se inicia nada y el juego normal queda exactamente como siempre.
function Online.boot(app)
    -- panel de amigos superpuesto (Shift derecho): siempre, también sin servidor (enseña «Iniciar sesión»)
    Online.app = app
    pcall(function() require("online.overlay").install(app) end)
    if Build.ONLINE_BUILD then pcall(love.window.setTitle, "Vesperal Online") end
    local hasSessionFile = (os.getenv("VESPERAL_SESSION_FILE") or "") ~= ""
    if not Config.ok() and not hasSessionFile then return end
    Online.active = true
    app.online = Online
    local Net = require("online.net")
    local Auth = require("online.auth")
    local Sync = require("online.sync")
    local Presence = require("online.presence")
    Net.init()
    Sync.init(app)          -- se suscribe a los eventos de sesión ANTES de leerla
    Presence.registerScene("online_menu", "online", "En el menú online")
    Auth.init()
    app.onlineUpdate = Online.update
    -- avisos de invitación en cualquier pantalla (main.lua los dibuja y les da el clic antes que a la escena)
    local okN, Notices = pcall(require, "online.notices")
    if okN then pcall(function() require("online.overlay").setNotices(Notices.draw, Notices.click) end) end
    Online.app = app
    -- la foto del juego es la foto online (sube, baja y borra sola: online/avatar_sync.lua)
    pcall(function() require("online.avatar_sync").install(app) end)
end

function Online.update(dt)
    local app = Online.app
    if app then pcall(require("online.overlay").update, app, dt) end
    if not Online.active then return end
    -- toda escena de partida deja la presencia «en partida» al salir (aunque salga por un camino propio)
    local sn = app and app.sceneName
    if sn ~= Online.lastScene then
        if Online.MATCH_SCENES[Online.lastScene or ""] and not Online.MATCH_SCENES[sn or ""] then
            pcall(function() require("online.presence").clear() end)
        end
        Online.lastScene = sn
    end
    pcall(require("online.net").update, dt)
    pcall(require("online.auth").update, dt)
    pcall(require("online.sync").update, dt)
    pcall(require("online.presence").update, app, dt)
    pcall(require("online.social").update, app, dt)
    pcall(require("online.avatar_sync").update, dt)
end

return Online
