-- Punto de entrada de la capa online: require("online").
-- main.lua solo llama a registerScenes, boot, requestedStart y update (todo con pcall).
-- El menú principal de Vesperal Online es el del juego (scenes/menu.lua con online/mainmenu.lua), escena «menu».
local Build = require("online.build")
local Config = require("online.config")
local Mode = require("appmode")

local Online = {}
Online.build = Build

-- Escenas online (game/online/scenes/<nombre>.lua). Cada agente de pantalla añade la suya aquí.
Online.SCENES = {"login"}
-- Sala previa, amigos, perfil («Mi cuenta») y clasificación (parte «menú»).
for _, n in ipairs({"lobby", "friends", "profile", "leaderboard"}) do Online.SCENES[#Online.SCENES + 1] = n end
-- Duelo y clasificatoria 1 contra 1 («duel» es el nombre que busca el registro de modos).
for _, n in ipairs({"match_duel", "duel", "match_result", "ranked_queue"}) do Online.SCENES[#Online.SCENES + 1] = n end
-- Cooperativo (coop es alias de coop_game), relevos, todos contra todos y torneos.
for _, n in ipairs({"coop_game", "coop", "relay", "ffa", "tournament"}) do Online.SCENES[#Online.SCENES + 1] = n end
-- Tienda online e inventario (todo lo comprado, para verlo y equiparlo).
Online.SCENES[#Online.SCENES + 1] = "shop"
Online.SCENES[#Online.SCENES + 1] = "inventory"
-- Trueques: editor (proponer / contraofertar) y bandeja con el historial.
Online.SCENES[#Online.SCENES + 1] = "trade"
Online.SCENES[#Online.SCENES + 1] = "trades"
-- Archivos de escena que se registran con otro nombre (scenes/shop.lua es la Tienda online; la escena «shop» del juego es la
-- tienda de las expediciones y no se puede pisar).
Online.SCENE_NAMES = {shop = "online_shop", inventory = "online_inventory"}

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
    if #Online.errors > 0 then pcall(Online.logErrors) end
end

-- Escribe en la consola y en el registro (online_errores.log, en la carpeta de guardado) los errores al cargar escenas
-- online, para poder diagnosticar un modo que no se abre. Solo nombres de módulos y mensajes de Lua: nunca tokens.
Online.LOG = "online_errores.log"
function Online.logErrors()
    local okV, ver = pcall(require, "version")
    local lines = {os.date("%Y-%m-%d %H:%M:%S") .. " · Vesperal " .. tostring(okV and ver or "?") .. " · "
        .. tostring(jit and jit.version or _VERSION) .. " · " .. #Online.errors .. " escenas online no se pudieron cargar:"}
    for _, e in ipairs(Online.errors) do lines[#lines + 1] = "  " .. e end
    local text = table.concat(lines, "\n") .. "\n"
    print(text)
    local fs = love and love.filesystem
    if fs and fs.append then
        if not pcall(fs.append, Online.LOG, text) then pcall(fs.write, Online.LOG, text) end
    elseif fs and fs.write then pcall(fs.write, Online.LOG, text) end
end

-- ¿Hay una escena registrada con ese nombre? (online/modes.lua lo usa para saber qué modos se pueden jugar.)
function Online.hasScene(name)
    return Online.sceneTable ~= nil and Online.sceneTable[name] ~= nil
end

-- Escena con la que se abre Vesperal Online (modo «online» de la aplicación: el launcher lo lanza con VESPERAL_START=online).
-- Devuelve nombre y argumentos, o nil si no es el modo online (el juego normal no abre nada del online).
-- Se llama después de boot: ya están cargados el perfil y la sesión del launcher (VESPERAL_SESSION_FILE).
-- Con sesión va al menú; sin ella, a la pantalla de inicio de sesión online y, al entrar, al menú. El menú de Vesperal
-- Online es el mismo del juego («menu») con su columna propia (online/mainmenu.lua): sin expediciones; «Salir» cierra
-- el juego (con confirmación).
function Online.requestedStart(scenes)
    if not Mode.online() then return nil end
    if not scenes then return nil end
    local ok, Auth = pcall(require, "online.auth")
    local logged = ok and Online.active and Auth.loggedIn()
    if logged and scenes.menu then return "menu" end
    if scenes.login then return "login", {back = "menu", next = "menu"} end
    if scenes.menu then return "menu" end
    return nil
end

-- Arranque (después de cargar el perfil). Sin servidor configurado ni sesión del launcher,
-- no se inicia nada y el juego normal queda exactamente como siempre.
--
-- Dos juegos con el mismo ejecutable (app.mode, appmode.lua):
--   * «offline» (Vesperal): solo lo que va por debajo, sin interfaz: sincronización silenciosa de los datos personales
--     (colección, oro, mazos, ajustes, foto) y presencia «juego normal». Nada de panel de amigos, avisos de invitación,
--     ficha de conexión ni pantallas de inicio de sesión.
--   * «online» (Vesperal Online): además, el panel de amigos (Shift derecho) y los avisos de invitación.
function Online.boot(app)
    Online.app = app
    -- dorsos y marcos equipados en todas las pantallas del juego (ui/cardview.lua lee V.cos)
    pcall(require, "online.cosmetics")
    local isOnline = (app.mode or Mode.get()) == "online"
    if isOnline then
        -- panel de amigos superpuesto (Shift derecho): también sin servidor (enseña «Iniciar sesión»)
        pcall(function() require("online.overlay").install(app) end)
        -- cartas «solo offline»: no valen en los mazos online (online/offline_only.lua)
        pcall(function() require("online.offline_only").install(app) end)
    end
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
    Auth.init()
    app.onlineUpdate = Online.update
    -- avisos de invitación en cualquier pantalla (main.lua los dibuja y les da el clic antes que a la escena): solo en Vesperal Online
    if isOnline then
        local okN, Notices = pcall(require, "online.notices")
        if okN then pcall(function() require("online.overlay").setNotices(Notices.draw, Notices.click) end) end
    end
    Online.app = app
    -- la foto del juego es la foto online (sube, baja y borra sola: online/avatar_sync.lua)
    pcall(function() require("online.avatar_sync").install(app) end)
end

-- ¿Hay sesión online? (main.lua lo mira cada fotograma: con sesión el oro es del servidor y no se falsea en local)
function Online.loggedIn()
    if not Online.active then return false end
    local ok, Auth = pcall(require, "online.auth")
    return ok and Auth.loggedIn() or false
end

function Online.update(dt)
    local app = Online.app
    local isOnline = Mode.online()
    if app and isOnline then
        pcall(require("online.overlay").update, app, dt)
        pcall(function() require("online.cosfx").liveUpdate(app, dt) end)   -- efectos de entrada y de victoria que has equipado
    end
    if not Online.active then return end
    -- toda escena de partida deja la presencia «en partida» al salir (aunque salga por un camino propio)
    local sn = app and app.sceneName
    if sn ~= Online.lastScene then
        if Online.MATCH_SCENES[Online.lastScene or ""] and not Online.MATCH_SCENES[sn or ""] then
            pcall(function() require("online.presence").clear() end)
            pcall(function() require("online.social").meStale() end)   -- puntuación y estadísticas nuevas tras la partida
        end
        -- al sentarte a la partida sale tu efecto de entrada (cosmético equipado)
        if isOnline and Online.MATCH_SCENES[sn or ""] and not Online.MATCH_SCENES[Online.lastScene or ""] then
            pcall(function() require("online.cosfx").entry(app) end)
        end
        Online.lastScene = sn
    end
    pcall(require("online.net").update, dt)
    pcall(require("online.auth").update, dt)
    pcall(require("online.sync").update, dt)
    pcall(require("online.presence").update, app, dt)
    if isOnline then pcall(require("online.social").update, app, dt) end   -- amigos e invitaciones: solo en Vesperal Online
    if isOnline then pcall(require("online.trades").update, app, dt) end   -- bandeja de trueques (aviso del latido)
    if isOnline then pcall(require("online.tutorial").update, app, dt) end -- Jester enseña el menú online (una vez)
    pcall(require("online.avatar_sync").update, dt)
    pcall(require("online.debug_gold").update, app, dt)   -- modo depuración con sesión: oro del servidor (cuentas de desarrollo)
end

return Online
