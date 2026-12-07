-- Modo de la aplicación: Vesperal y Vesperal Online son dos juegos que comparten ejecutable y datos personales.
-- Se decide UNA vez al arrancar: «online» si el launcher abre la ficha de Vesperal Online (VESPERAL_START=online);
-- en cualquier otro caso (exe abierto a mano, Android, otra ficha) es «offline», el juego normal.
--   offline: ninguna pantalla ni botón del online; por debajo solo la sincronización silenciosa de los datos personales
--            y la presencia «juego normal».
--   online:  otro juego: ventana «Vesperal Online», arranca en el menú (o el inicio de sesión) y no tiene expediciones.
--            El menú es el mismo del juego (scenes/menu.lua) con su columna propia (online/mainmenu.lua); «Salir» cierra
--            el juego.
-- main.lua guarda el valor en app.mode; el resto lo lee con Mode.get() / Mode.online().
local M = {}

-- Escenas de las expediciones: en el modo online ni se registran (no se puede llegar a ellas).
M.EXPEDITION = {newrun = true, map = true, combat = true, reward = true, shop = true, rest = true,
    event = true, summary = true, cashout = true, stats = true}

function M.detect()
    local v = os.getenv and os.getenv("VESPERAL_START") or ""
    return v == "online" and "online" or "offline"
end

-- Modo actual: el de la aplicación en marcha; si aún no existe (módulos cargados antes de main.lua), el del entorno.
function M.get()
    local app = rawget(_G, "VESPERAL")
    if type(app) == "table" and app.mode then return app.mode end
    return M.detect()
end

function M.online() return M.get() == "online" end
function M.offline() return M.get() ~= "online" end

-- Pantalla de inicio de cada juego (adonde lleva «Volver»): el menú, en los dos (en Vesperal Online, con su columna).
function M.home() return "menu" end

return M
