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
Online.SCENES = {"login", "online_menu", "coop_game", "coop"}
Online.SCENES = {"login", "online_menu", "relay"}
Online.SCENES = {"login", "online_menu", "ffa"}
Online.SCENES = {"login", "online_menu", "tournament"}   -- tournament: torneos (parte «torneos»)
Online.SCENES = {"login", "online_menu", "shop"}
-- Archivos de escena que se registran con otro nombre (scenes/shop.lua es la Tienda online; la escena «shop» del juego es la
-- tienda de las expediciones y no se puede pisar).
Online.SCENE_NAMES = {shop = "online_shop"}

Online.active = false
Online.errors = {}          -- errores al cargar escenas (para depurar; nunca contienen tokens)

-- Duelo y clasificatoria 1 contra 1 («duel» es el nombre que busca el registro de modos).
for _, name in ipairs({"match_duel", "duel", "match_result", "ranked_queue"}) do Online.SCENES[#Online.SCENES + 1] = name end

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

-- ¿Hay una escena registrada con ese nombre? (online/modes.lua lo usa para saber qué modos se pueden jugar.)
function Online.hasScene(name)
    return Online.sceneTable ~= nil and Online.sceneTable[name] ~= nil
end

-- Escena con la que arranca el juego.
function Online.firstScene(scenes)
    if Build.ONLINE_BUILD and scenes and scenes.online_menu then return "online_menu" end
    return "menu"
end

-- Arranque (después de cargar el perfil). Sin servidor configurado ni sesión del launcher,
-- no se inicia nada y el juego normal queda exactamente como siempre.
function Online.boot(app)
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
    if okN then app.onlineDraw, app.onlineClick = Notices.draw, Notices.click end
    Online.app = app
end

function Online.update(dt)
    if not Online.active then return end
    local app = Online.app
    pcall(require("online.net").update, dt)
    pcall(require("online.auth").update, dt)
    pcall(require("online.sync").update, dt)
    pcall(require("online.presence").update, app, dt)
    pcall(require("online.social").update, app, dt)
end

return Online
