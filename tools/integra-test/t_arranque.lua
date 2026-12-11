-- Dos juegos con el mismo ejecutable: Vesperal (modo offline) y Vesperal Online (VESPERAL_START=online). Usa el love.load real
-- de main.lua con los stubs de LÖVE y comprueba, para cada modo, con y sin sesión del launcher:
--   * escena inicial, título e icono de ventana;
--   * qué escenas son alcanzables (en offline ninguna del online; en online ninguna de expedición ni el menú normal);
--   * que en offline no hay panel de amigos (Shift derecho), avisos, ficha de conexión ni errores de red visibles aunque no haya red;
--   * que en online «Volver» y «Salir» cierran el juego con confirmación y que álbum/opciones vuelven al menú online.
-- Uso: texlua t_arranque.lua   (desde tools/integra-test)
dofile("./lovestub.lua")
local ROOT = (os.getenv("GAME") or "../../game"):gsub("/*$", "") .. "/"
local realGetenv = os.getenv
local ENV = {}
os.getenv = function(k) if ENV[k] ~= nil then return ENV[k] or nil end return realGetenv(k) end

local fails = 0
local function check(cond, msg) if not cond then fails = fails + 1; print("FALLO: " .. msg) else print("ok: " .. msg) end end

-- registro de llamadas a la ventana y al sistema
local calls
local origNewImageData = love.image.newImageData
love.window.setTitle = function(t) calls.title[#calls.title + 1] = t end
love.window.setIcon = function(i) calls.icon[#calls.icon + 1] = i end
love.image = setmetatable({newImageData = function(a, ...)
    if type(a) == "string" then calls.images[#calls.images + 1] = a end
    return Any
end}, {__index = function() return function() return Any end end})
rawset(love.graphics, "getScissor", function() return nil end)
love.event = {quit = function() calls.quit = (calls.quit or 0) + 1 end, push = function() end}

local FULL = {"menu", "bazaar", "album", "newrun", "map", "combat", "reward", "shop", "rest", "event", "summary", "options", "help",
    "cashout", "mods", "stats"}
local ONLINE_SCENES = {"login", "lobby", "friends", "profile", "leaderboard", "match_duel", "duel", "match_result",
    "ranked_queue", "coop_game", "coop", "relay", "ffa", "tournament", "online_shop"}
local EXPED = {newrun = 1, map = 1, combat = 1, reward = 1, shop = 1, rest = 1, event = 1, summary = 1, cashout = 1, stats = 1}

local authCb
-- build: contenido simulado de game/build_mode.lua ("online" / "offline"); nil = el archivo no existe (juego normal).
local function boot(env, build)
    for k in pairs(package.loaded) do
        if k:match("^online") or k:match("^scenes") or k == "main" or k == "idioma" or k == "appmode" or k == "build_mode" or k == "version" then
            package.loaded[k] = nil
        end
    end
    package.preload.build_mode = build and function() return build end or nil
    ENV = env
    calls = {title = {}, icon = {}, images = {}}
    authCb = nil
    _VESPERAL_BOOT = nil
    _G.love.load, _G.love.update, _G.love.draw = nil, nil, nil
    _G.love.keypressed, _G.love.mousepressed = nil, nil
    local chunk = assert(loadfile(ROOT .. "main.lua"))
    chunk()
    -- captura el oyente de sesión de la sincronización para poder simular «sesión caducada»
    local okA, Auth = pcall(require, "online.auth")
    if okA then
        local orig = Auth.on
        Auth.on = function(fn) authCb = authCb or fn; return orig(fn) end
    end
    love.load()
    do local Z = require("ui.sello"); Z.intro, Z.irisR = nil, nil end   -- sin la intro del sello (bloquea clics y teclas)
    return _G.VESPERAL
end

local function session(path)
    local f = assert(io.open(path, "wb"))
    f:write('{"access_token":"tok","refresh_token":"ref","expires_at":' .. (os.time() + 3000) .. ',"user":{"id":"u-1","username":"luna"}}')
    f:close()
end

-- Escena a la que lleva app:switch(name) (si no existe en este modo, a la pantalla de inicio del modo).
local function reach(app, name)
    app.trans = nil
    pcall(app.switch, app, name)
    return app.sceneName
end

local errs = {}
local function frames(app, n)
    for _ = 1, n do
        local ok, e = pcall(love.update, 1 / 60)
        if not ok then errs[#errs + 1] = "update(" .. tostring(app.sceneName) .. "): " .. tostring(e) end
        ok, e = pcall(love.draw)
        if not ok then errs[#errs + 1] = "draw(" .. tostring(app.sceneName) .. "): " .. tostring(e) end
    end
end

-- Cambia de escena con transición (app:go) y la deja terminar.
local function goAndWait(app, name, args)
    app:go(name, args)
    frames(app, 120)
    return app.sceneName
end

------------------------------------------------------------------------------------------------------------------------
print("-- VESPERAL (offline): sin variable")
local app = boot({VESPERAL_START = false, VESPERAL_SESSION_FILE = false})
check(app.mode == "offline", "sin variable: app.mode = offline")
check(app.sceneName == "menu", "sin variable: menu principal (" .. tostring(app.sceneName) .. ")")
check(#calls.title == 0, "offline: no se cambia el título de la ventana")
for _, p in ipairs(calls.images) do check(p ~= "art/vesperal-online-icon.png", "offline: no se carga el icono de Vesperal Online") end
local bad = {}
for _, n in ipairs(ONLINE_SCENES) do if reach(app, n) ~= "menu" then bad[#bad + 1] = n end end
check(#bad == 0, "offline: ninguna escena online es alcanzable (" .. table.concat(bad, ",") .. ")")
bad = {}
for _, n in ipairs(FULL) do if reach(app, n) ~= n then bad[#bad + 1] = n end end
check(#bad == 0, "offline: todas las escenas del juego normal son alcanzables (" .. table.concat(bad, ",") .. ")")
local loadedOnlineScene = false
for k in pairs(package.loaded) do if k:match("^online%.scenes%.") or k == "online.overlay" or k == "online.notices" or k == "online.friendspanel" or k == "online.social" then loadedOnlineScene = true end end
check(not loadedOnlineScene, "offline: no se carga ninguna pantalla, panel ni aviso del online")
check(app.onlineKey == nil and app.onlineDraw == nil and app.onlineClick == nil and app.onlineBlocks == nil and app.onlineText == nil,
    "offline: sin ganchos del panel de amigos ni de los avisos")
app:switch("menu")
love.keypressed("rshift")
check(app.sceneName == "menu" and app.modal == nil and not (app.onlineBlocks and app.onlineBlocks()), "offline: Shift derecho no hace nada")
frames(app, 5)
-- el menú se dibuja sin la ficha de conexión (nada de online.ui)
check(package.loaded["online.ui"] == nil, "offline: el menú no carga online.ui (ficha de conexion ni boton de amigos)")
check(package.loaded["online.mainmenu"] == nil and package.loaded["online.modepanel"] == nil,
    "offline: el menú no carga su columna online (online.mainmenu ni el selector de modos)")
-- panel de opciones: sin mención a Shift derecho
do
    local f = assert(io.open(ROOT .. "scenes/options.lua", "rb")); local src = f:read("*a"); f:close()
    check(src:find("app.mode == \"online\" then displayInfo", 1, true) ~= nil, "opciones: la mención a Shift derecho es solo del modo online")
end
-- traducciones: el juego normal se traduce igual que antes del online (las frases del online no pisan las suyas)
do
    local Lang = require("idioma")
    Lang.set("en")
    check(package.loaded["lang_en_torneos"] == nil and package.loaded["lang_en_duelo"] == nil and package.loaded["lang_en_online_menu"] == nil,
        "offline: no se cargan los diccionarios de torneos, duelo ni menú online")
    check(Lang.tr("Salir") == "Quit" and Lang.tr("Tiempo") == "Time" and Lang.tr("No tienes oro suficiente.") == "You don't have enough gold.",
        "offline: «Salir», «Tiempo» y «No tienes oro suficiente.» como antes (" .. Lang.tr("Salir") .. ", " .. Lang.tr("Tiempo") .. ")")
    check(Lang.tr("Faltan ") == "", "offline: «Faltan » (mazo incompleto) como antes")
    Lang.set("es")
end
-- presencia de «juego normal»
local Presence = require("online.presence")
app.sceneName = "menu"
local w, d = Presence.current(app)
check(w == "offline", "offline: presencia = juego normal (" .. tostring(w) .. " / " .. tostring(d) .. ")")
app.sceneName = "options"
check(Presence.current(app) == "offline", "offline: presencia en opciones = juego normal")

------------------------------------------------------------------------------------------------------------------------
print("-- VESPERAL (offline) con sesion del launcher y sin red")
local path = "./save/sesion-test.json"
session(path)
app = boot({VESPERAL_START = false, VESPERAL_SESSION_FILE = path})
check(app.mode == "offline" and app.sceneName == "menu", "offline con sesión: menú principal (" .. tostring(app.sceneName) .. ")")
check(io.open(path, "rb") == nil, "offline con sesión: el archivo de sesión se lee y se borra")
check(package.loaded["online.sync"] ~= nil, "offline con sesión: la sincronización silenciosa sigue activa")
check(app.onlineUpdate ~= nil, "offline con sesión: el ciclo de red y presencia sigue activo")
frames(app, 600)
check(app.sceneName == "menu" and app.modal == nil and app.notice == nil and app.trans == nil, "offline sin red: sin avisos, pantallas ni errores visibles tras 10 s")
if authCb then
    authCb("expired")
    frames(app, 3)
    check(app.notice == nil, "offline: sesión caducada = sin aviso visible")
end
check(not package.loaded["online.overlay"], "offline con sesión: sin panel de amigos")
love.keypressed("rshift"); frames(app, 3)
check(app.modal == nil and app.sceneName == "menu", "offline con sesión: Shift derecho no hace nada")
Presence = require("online.presence")
app.sceneName = "menu"
check(Presence.current(app) == "offline", "offline con sesión: presencia = juego normal")

------------------------------------------------------------------------------------------------------------------------
print("-- VESPERAL ONLINE con sesion del launcher")
session(path)
app = boot({VESPERAL_START = "online", VESPERAL_SESSION_FILE = path})
check(app.mode == "online", "VESPERAL_START=online: app.mode = online")
check(app.sceneName == "menu", "VESPERAL_START=online con sesion: menu de Vesperal Online (" .. tostring(app.sceneName) .. ")")
check(io.open(path, "rb") == nil, "el archivo de sesion se lee y se borra")
check(calls.title[#calls.title] == "Vesperial Online", "online: título de ventana «Vesperial Online» (" .. tostring(calls.title[#calls.title]) .. ")")
local gotIcon = false
for _, p in ipairs(calls.images) do if p == "art/vesperal-online-icon.png" then gotIcon = true end end
check(gotIcon and #calls.icon > 0, "online: icono de ventana art/vesperal-online-icon.png")
check(realGetenv and io.open(ROOT .. "art/vesperal-online-icon.png", "rb") ~= nil, "online: el icono existe en game/art")
bad = {}
for n in pairs(EXPED) do if reach(app, n) ~= "menu" then bad[#bad + 1] = n end end
for _, n in ipairs({"online_menu", "stats"}) do if reach(app, n) ~= "menu" then bad[#bad + 1] = n end end
table.sort(bad)
check(#bad == 0, "online: ninguna escena de expedición (ni el menú online antiguo) es alcanzable: llevan al menú (fallan: " .. table.concat(bad, ",") .. ")")
bad = {}
for _, n in ipairs({"menu", "login", "lobby", "friends", "profile", "leaderboard", "match_duel", "duel", "match_result", "ranked_queue",
    "coop_game", "relay", "ffa", "tournament", "online_shop", "album", "options", "bazaar", "help", "mods"}) do
    if reach(app, n) ~= n then bad[#bad + 1] = n end
end
check(#bad == 0, "online: escenas online y de datos personales alcanzables (fallan: " .. table.concat(bad, ",") .. ")")
check(app.onlineKey ~= nil and app.onlineDraw ~= nil, "online: panel de amigos (Shift derecho) y avisos instalados")
do
    local Lang = require("idioma")
    Lang.set("en")
    check(Lang.tr("Faltan ") == "Missing " and Lang.tr("Salir del juego") == "Quit game", "online: sus frases en inglés (" .. Lang.tr("Faltan ") .. ", " .. Lang.tr("Salir del juego") .. ")")
    Lang.set("es")
end
-- menú de Vesperal Online (el del juego): Esc pide confirmación; Jugar despliega el selector y Esc lo pliega
check(package.loaded["online.scenes.online_menu"] == nil, "online: el menú online antiguo ya no existe")
app:switch("menu")
frames(app, 5)
check(package.loaded["online.mainmenu"] ~= nil, "online: el menú del juego carga su columna online")
love.keypressed("escape")
check(app.sceneName == "menu" and app.modal ~= nil, "online: Esc en el menú abre la confirmación de salir")
check(calls.quit == nil, "online: Esc no cierra el juego sin confirmar")
frames(app, 2)
love.keypressed("escape")
check(app.modal == nil, "online: Esc cierra la confirmación (me quedo)")
local MPm = require("online.modepanel")
love.keypressed("return")
check(MPm.view() == "modes" and app.modal == nil, "online: Intro (Jugar) despliega el selector de modos")
love.keypressed("escape")
check(MPm.view() == "main" and app.modal == nil, "online: Esc pliega el selector sin salir")
-- los tres pasos de la confirmación terminan cerrando el juego
local Menu = require("scenes.menu")
local m = Menu.quitModal(app, 1)
check(m and m.draw, "online: confirmación de salida del menú principal reutilizada")
-- cada «Volver» lleva al menú online
check(goAndWait(app, "album", {mode = "mazo"}) == "album", "online: Mazo abre el álbum en mazo")
check(goAndWait(app, "menu") == "menu", "online: «Volver» desde el álbum/mazo vuelve al menú")
check(goAndWait(app, "options") == "options", "online: Opciones abre las opciones")
check(goAndWait(app, "menu") == "menu", "online: «Volver» desde opciones vuelve al menú")
check(goAndWait(app, "map") == "menu", "online: pedir una expedición lleva al menú")
check(goAndWait(app, "online_menu") == "menu", "online: una vuelta antigua a «online_menu» lleva al menú")
local Pres = require("online.presence")
app.sceneName = "album"
check(Pres.current(app) == "online", "online: presencia en el álbum = en línea")

------------------------------------------------------------------------------------------------------------------------
print("-- VESPERAL ONLINE sin sesion")
app = boot({VESPERAL_START = "online", VESPERAL_SESSION_FILE = false})
check(app.mode == "online" and app.sceneName == "login", "VESPERAL_START=online sin sesion: login online (" .. tostring(app.sceneName) .. ")")
local login = package.loaded["online.scenes.login"]
check(login.back == "menu" and login.next == "menu", "login: volver = menu, tras entrar = menu")
frames(app, 5)
check(goAndWait(app, "menu") == "menu", "online: «menu» es el menú de Vesperal Online")
check(calls.quit == nil, "online sin sesión: no se cierra el juego solo")

------------------------------------------------------------------------------------------------------------------------
print("-- otros valores")
app = boot({VESPERAL_START = "otra", VESPERAL_SESSION_FILE = false})
check(app.mode == "offline" and app.sceneName == "menu", "VESPERAL_START con otro valor: juego normal (" .. tostring(app.sceneName) .. ")")
app = boot({VESPERAL_START = "", VESPERAL_SESSION_FILE = false})
check(app.mode == "offline" and app.sceneName == "menu", "VESPERAL_START vacia: juego normal (" .. tostring(app.sceneName) .. ")")

------------------------------------------------------------------------------------------------------------------------
print("-- build_mode.lua (Vesperal Online como compilación aparte)")
local Ver = dofile(ROOT .. "version.lua")
local OVer = dofile(ROOT .. "online_version.lua")
check(Ver ~= OVer, "version.lua y online_version.lua son independientes (" .. Ver .. " / " .. OVer .. ")")
local cases = {
    {"build online, sin variable", {VESPERAL_START = false}, "online", "online"},
    {"build online, variable online", {VESPERAL_START = "online"}, "online", "online"},
    {"build offline, sin variable", {VESPERAL_START = false}, "offline", "offline"},
    {"sin build_mode, sin variable", {VESPERAL_START = false}, nil, "offline"},
    {"sin build_mode, variable online", {VESPERAL_START = "online"}, nil, "online"},
    {"sin build_mode, variable rara", {VESPERAL_START = "otra"}, nil, "offline"},
}
for _, c in ipairs(cases) do
    local a = boot(c[2], c[3])
    local isOn = c[4] == "online"
    check(a.mode == c[4], c[1] .. ": app.mode = " .. c[4] .. " (" .. tostring(a.mode) .. ")")
    check(a.version == (isOn and OVer or Ver), c[1] .. ": versión que se ve = " .. (isOn and "online_version" or "version") .. " (" .. tostring(a.version) .. ")")
    check(a.sceneName == (isOn and "login" or "menu"), c[1] .. ": escena inicial (" .. tostring(a.sceneName) .. ")")
    check((calls.title[1] == "Vesperial Online") == isOn, c[1] .. ": título de ventana " .. (isOn and "Vesperial Online" or "sin cambios"))
end
-- la compilación online no monta el update/Vesperal.love (es del juego normal y la carpeta de guardado es compartida)
local SAVE = "./save"
local function updateMounted(bm)
    os.execute("mkdir -p " .. SAVE .. "/update")
    local f = assert(io.open(SAVE .. "/update/Vesperal.love", "wb")); f:write("PK"); f:close()
    if bm then f = assert(io.open(SAVE .. "/build_mode.lua", "wb")); f:write('return "' .. bm .. '"\n'); f:close() end
    local mounted = false
    local origMount = love.filesystem.mount
    love.filesystem.mount = function(p) if p == "update/Vesperal.love" then mounted = true end; return false end
    boot({VESPERAL_START = false}, bm)
    love.filesystem.mount = origMount
    os.remove(SAVE .. "/update/Vesperal.love"); os.remove(SAVE .. "/build_mode.lua")
    return mounted
end
check(updateMounted(nil) == true, "juego normal: sigue intentando montar update/Vesperal.love (arranque heredado)")
check(updateMounted("offline") == true, "build offline: igual que el juego normal con update/Vesperal.love")
check(updateMounted("online") == false, "Vesperal Online: no toca update/Vesperal.love del juego normal")

check(#errs == 0, "ninguna escena falla al actualizarse ni al dibujarse" .. (errs[1] and (": " .. errs[1]) or ""))

-- exploración estática: lo único que el juego normal sabe del online son los enganches de sincronización
print("-- enganches del online en el juego normal")
-- scenes/menu.lua: Vesperal Online usa el mismo menú y solo carga online/mainmenu.lua con app.mode == "online" (en el juego
-- normal no se carga: lo comprueba arriba «offline: sin nada del online cargado»).
local allowed = {["scenes/bazaar.lua"] = true, ["scenes/summary.lua"] = true, ["save.lua"] = true, ["main.lua"] = true, ["idioma.lua"] = true,
    ["scenes/menu.lua"] = true, ["scenes/options.lua"] = true, ["scenes/help.lua"] = true,
    ["ui/runfx.lua"] = true}   -- runfx: la presentación VS de online/versus.lua, reutilizada antes de cada combate de la expedición   -- help: botón «Amigos y trueques» solo en Vesperal Online   -- options: rellenar el oro de depuración con sesión (online/debug_gold.lua)
local p = io.popen("cd " .. ROOT .. " && grep -rlE '^[^-]*(\"online[.]|require[(]\"online\"|package.loaded\\[\"online)' scenes ui logic data audio.lua mods.lua save.lua idioma.lua main.lua 2>/dev/null")
local hooks = {}
for line in p:lines() do hooks[#hooks + 1] = line end
p:close()
for _, f in ipairs(hooks) do check(allowed[f], "enganche permitido en el juego normal: " .. f) end

print(fails == 0 and "TODO BIEN" or (fails .. " fallos"))
os.exit(fails == 0 and 0 or 1)
