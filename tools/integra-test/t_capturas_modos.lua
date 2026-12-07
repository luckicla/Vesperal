-- Réplicas del menú de Vesperal (offline, sin nada del online) y del menú de Vesperal Online (sin «Ir al juego normal»; con
-- Álbum, Mazo, Opciones, Mi cuenta y Salir del juego). Usa los motores reales con servidor falso y render.py (PIL).
-- Uso: SRV=<repo del servidor> texlua t_capturas_modos.lua   -> /tmp/dos-juegos-offline-menu.png y /tmp/dos-juegos-online-menu.png
dofile("./lovestub.lua")
dofile("./rec.lua")
math.randomseed(5)
local app = dofile("./appstub.lua")
app.version = "1.0.29"
_G.VESPERAL = app
REC.patch()
local FS = dofile("./fakeserver.lua")
local ME = FS.ME
local Lang = require("idioma")
pcall(Lang.set, "es")
app.data.options.language = "es"
package.loaded["online.auth"] = {userId = function() return ME end, loggedIn = function() return true end, username = function() return "aria" end,
    on = function() end, setProfile = function() end, verifying = function() return false end, profile = function() return {username = "aria"} end}
package.loaded["online.net"] = {reachable = true, available = function() return true end, update = function() end}
package.loaded["online.config"] = {ok = function() return true end}
package.loaded["online.sync"] = {state = "ok", synced = true, pullSoon = function() end, update = function() end, pending = function() return 0 end}
package.loaded["online.api"] = FS.api()

local function frames(scene, n, mx, my)
    for _ = 1, n do
        app.t = app.t + 1 / 30; CLOCK = app.t; app.dt = 1 / 30
        app.mx, app.my = mx or 640, my or 360
        if scene.update then pcall(scene.update, app, 1 / 30) end
        REC.reset(); app.hits = {}
        local ok, err = xpcall(scene.draw, debug.traceback, app)
        if not ok then error(err) end
        if app.modal then app.modal.draw(app) end
    end
end
local function shot(name)
    REC.dump("./" .. name .. ".log")
    os.execute("GAME=../../game python3 ./render.py ./" .. name .. ".log /tmp/" .. name .. ".png")
    print("captura /tmp/" .. name .. ".png")
end

-- Vesperal (offline): menú principal sin ficha de conexión ni botón de amigos
app.mode = "offline"
local Menu = require("scenes.menu")
app.sceneName = "menu"
Menu.enter(app)
frames(Menu, 60, 900, 400)
shot("dos-juegos-offline-menu")

-- Vesperal Online: menú online con sesión
app.mode = "online"
local On = require("online")
app.scenes = {}
On.registerScenes(app.scenes)
local OM = require("online.scenes.online_menu")
app.sceneName = "online_menu"
OM.enter(app)
frames(OM, 60, 900, 400)
shot("dos-juegos-online-menu")
-- confirmación de salir (Esc)
OM.keypressed(app, "escape")
frames(OM, 10, 640, 400)
shot("dos-juegos-online-salir")
app.modal = nil
