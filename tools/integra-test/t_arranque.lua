-- Arranque con VESPERAL_START (ficha de Vesperal Online del launcher): usa el love.load real de main.lua con los stubs de LÖVE.
-- Casos: sin variable (menú de siempre), con variable y sesión del launcher (menú online), con variable y sin sesión (inicio de
-- sesión online, que al entrar va al menú online y al volver al menú normal) y con otro valor (menú de siempre).
-- Uso: texlua t_arranque.lua   (desde tools/integra-test)
dofile("./lovestub.lua")
local ROOT = (os.getenv("GAME") or "../../game"):gsub("/*$", "") .. "/"
local realGetenv = os.getenv
local ENV = {}
os.getenv = function(k) if ENV[k] ~= nil then return ENV[k] or nil end return realGetenv(k) end

local fails = 0
local function check(cond, msg) if not cond then fails = fails + 1; print("FALLO: " .. msg) else print("ok: " .. msg) end end

local function boot(env, sessionFile)
    for k in pairs(package.loaded) do
        if k:match("^online") or k:match("^scenes") or k == "main" then package.loaded[k] = nil end
    end
    ENV = env
    _VESPERAL_BOOT = nil
    _G.love.load, _G.love.update, _G.love.draw = nil, nil, nil
    local chunk = assert(loadfile(ROOT .. "main.lua"))
    chunk()
    love.load()
    return _G.VESPERAL
end

local function session(path)
    local f = assert(io.open(path, "wb"))
    f:write('{"access_token":"tok","refresh_token":"ref","expires_at":' .. (os.time() + 3000) .. ',"user":{"id":"u-1","username":"luna"}}')
    f:close()
end

local app = boot({VESPERAL_START = false, VESPERAL_SESSION_FILE = false})
check(app.sceneName == "menu", "sin variable: menu principal (" .. tostring(app.sceneName) .. ")")

local path = "./save/sesion-test.json"
session(path)
app = boot({VESPERAL_START = "online", VESPERAL_SESSION_FILE = path})
check(app.sceneName == "online_menu", "VESPERAL_START=online con sesion: menu online (" .. tostring(app.sceneName) .. ")")
check(io.open(path, "rb") == nil, "el archivo de sesion se lee y se borra")
-- el boton de volver lleva al menu principal normal
local go
function app:go(name, args) go = name end
local sc = package.loaded["online.scenes.online_menu"]
sc.keypressed(app, "escape")
check(go == "menu", "escape en el menu online: menu principal (" .. tostring(go) .. ")")

app = boot({VESPERAL_START = "online", VESPERAL_SESSION_FILE = false})
check(app.sceneName == "login", "VESPERAL_START=online sin sesion: login online (" .. tostring(app.sceneName) .. ")")
local login = package.loaded["online.scenes.login"]
check(login.back == "menu" and login.next == "online_menu", "login: volver = menu, tras entrar = menu online")

app = boot({VESPERAL_START = "otra", VESPERAL_SESSION_FILE = false})
check(app.sceneName == "menu", "VESPERAL_START con otro valor: menu principal (" .. tostring(app.sceneName) .. ")")

app = boot({VESPERAL_START = "", VESPERAL_SESSION_FILE = false})
check(app.sceneName == "menu", "VESPERAL_START vacia: menu principal (" .. tostring(app.sceneName) .. ")")

print(fails == 0 and "TODO BIEN" or (fails .. " fallos"))
os.exit(fails == 0 and 0 or 1)
