-- Modo de la aplicación: Vesperal y Vesperal Online son dos juegos que comparten datos personales (misma identidad de guardado)
-- pero se instalan y se actualizan por separado desde el launcher.
-- Se decide UNA vez al arrancar: «online» si la compilación es la de Vesperal Online (game/build_mode.lua con
-- `return "online"`, que solo genera .github/workflows/release-online.yml) o si el launcher fija VESPERAL_START=online;
-- en cualquier otro caso (juego normal, exe abierto a mano, Android) es «offline».
--   offline: ninguna pantalla ni botón del online; por debajo solo la sincronización silenciosa de los datos personales
--            y la presencia «juego normal».
--   online:  otro juego: ventana «Vesperal Online», arranca en el menú (o el inicio de sesión) y no tiene expediciones.
--            El menú es el mismo del juego (scenes/menu.lua) con su columna propia (online/mainmenu.lua); «Salir» cierra
--            el juego. Su versión es online_version.lua.
-- main.lua guarda el valor en app.mode; el resto lo lee con Mode.get() / Mode.online().
local M = {}

-- Escenas de las expediciones: en el modo online ni se registran (no se puede llegar a ellas).
M.EXPEDITION = {newrun = true, map = true, combat = true, reward = true, shop = true, rest = true,
    event = true, summary = true, cashout = true, stats = true, runstart = true}

-- Valor de game/build_mode.lua ("online" / "offline"), o nil si no existe (el juego normal no lo lleva).
function M.buildMode()
    local ok, v = pcall(require, "build_mode")
    return ok and (v == "online" or v == "offline") and v or nil
end

-- Decisión pura (se prueba sin LÖVE): online si la compilación lo dice o si el launcher fija VESPERAL_START=online.
function M.decide(build, env)
    return (build == "online" or env == "online") and "online" or "offline"
end

function M.detect()
    local v = os.getenv and os.getenv("VESPERAL_START") or ""
    return M.decide(M.buildMode(), v)
end

-- Modo actual: el de la aplicación en marcha; si aún no existe (módulos cargados antes de main.lua), el del entorno.
function M.get()
    local app = rawget(_G, "VESPERAL")
    if type(app) == "table" and app.mode then return app.mode end
    return M.detect()
end

-- Versión que se enseña y se compara: la de Vesperal Online (online_version.lua) o la del juego normal (version.lua).
function M.version(mode)
    local ok, v = pcall(require, (mode or M.get()) == "online" and "online_version" or "version")
    return ok and type(v) == "string" and v or "0"
end

function M.online() return M.get() == "online" end
function M.offline() return M.get() ~= "online" end

-- Pantalla de inicio de cada juego (adonde lleva «Volver»): el menú, en los dos (en Vesperal Online, con su columna).
function M.home() return "menu" end

return M
