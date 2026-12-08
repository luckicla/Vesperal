-- Réplicas del menú de Vesperal Online (el del juego con su columna y el selector de modos), de Mi cuenta y del menú offline.
-- Uso (desde tools/integra-test): SRV=<repo del servidor> texlua t_menu3.lua  -> /tmp/menu3-*.png (LANG_GAME=en, PFX=, OUT= opcionales).
dofile("./lovestub.lua")
dofile("./rec.lua")
math.randomseed(5)
local app = dofile("./appstub.lua")
app.version = "1.0.31"
_G.VESPERAL = app
REC.patch()
app.logo = love.graphics.newImage("art/vesper.png")
-- Las cartas se pintan en lienzos (canvas) que este grabador no rasteriza: en la réplica, cada carta flotante se sustituye
-- por su ilustración real (art/fullart o art/ilustraciones) con su tamaño, giro y transparencia. Igual en los dos menús.
do
    local V = require("ui.cardview")
    local G = (os.getenv("GAME") or "../../game") .. "/"
    V.card = function(id, up, x, y, w, o)
        o = o or {}
        local p = "art/fullart/" .. id .. ".png"
        local f = io.open(G .. p, "rb")
        local h = w * V.CH / V.CW
        love.graphics.setColor(1, 1, 1, o.alpha or 1)
        if f then
            f:close()
            local img = love.graphics.newImage(p)
            local iw, ih = img:getDimensions()
            love.graphics.draw(img, x, y, o.rot or 0, w / iw, h / ih, iw / 2, ih / 2)
        else
            -- ilustración del atlas (cards.png / tarot.png), recortada a la proporción de la carta
            local img, qx, qy, qw, qh = V.artRect(id)
            local cw = math.min(qw, qh * V.CW / V.CH)
            local q = love.graphics.newQuad(qx + (qw - cw) / 2, qy, cw, qh, img:getDimensions())
            love.graphics.draw(img, q, x, y, o.rot or 0, w / cw, h / qh, cw / 2, qh / 2)
        end
    end
end
local FS = dofile("./fakeserver.lua")
local ME = FS.ME
local Lang = require("idioma")
pcall(Lang.set, os.getenv("LANG_GAME") or "es")
app.data.options.language = os.getenv("LANG_GAME") or "es"
app.data.oro = 1840
app.data.wins = 9
package.loaded["online.auth"] = {userId = function() return ME end, loggedIn = function() return true end, username = function() return "aria" end,
    on = function() end, setProfile = function() end, verifying = function() return false end, profile = function() return {username = "aria"} end,
    email = function() return "aria@correo.es" end, noEmail = function() return false end, source = function() return "launcher" end,
    signOut = function() end}
package.loaded["online.net"] = {reachable = true, available = function() return true end, update = function() end}
package.loaded["online.config"] = {ok = function() return true end}
package.loaded["online.sync"] = {state = "ok", synced = true, pullSoon = function() end, update = function() end, pending = function() return 0 end,
    cosmetics = {equipped = {card_back = "back:eclipse"}}}
package.loaded["online.api"] = FS.api()
local OUT = os.getenv("OUT") or "/tmp"
local PFX = os.getenv("PFX") or "menu3"

local function frames(scene, n, mx, my)
    for _ = 1, n do
        app.t = app.t + 1 / 30; CLOCK = app.t; app.dt = 1 / 30
        app.mx, app.my = mx or 640, my or 360
        if scene.update then pcall(scene.update, app, 1 / 30) end
        REC.reset(); app.hits = {}; app.tip = nil
        local ok, err = xpcall(scene.draw, debug.traceback, app)
        if not ok then error(err) end
        if app.modal then app.modal.draw(app) end
        require("ui.theme").drawTooltip(app)
    end
end
local function shot(name)
    REC.dump("./" .. name .. ".log")
    os.execute("GAME=" .. (os.getenv("GAME") or "../../game") .. " python3 ./render.py ./" .. name .. ".log " .. OUT .. "/" .. name .. ".png")
    print("captura " .. OUT .. "/" .. name .. ".png")
end
local function click(x, y)
    app.mx, app.my = x, y
    for i = #app.hits, 1, -1 do
        local h = app.hits[i]
        if x >= h.x and x <= h.x + h.w and y >= h.y and y <= h.y + h.h then h.fn(); return h.id or true end
    end
end

-- Vesperal (offline)
app.mode = "offline"
local Menu = require("scenes.menu")
app.sceneName = "menu"
Menu.enter(app)
frames(Menu, 60, 900, 400)
shot(PFX .. "-offline")

-- Vesperal Online
app.mode = "online"
local On = require("online")
app.scenes = {}
On.registerScenes(app.scenes)
assert(#On.errors == 0, table.concat(On.errors, "\n"))
app.sceneName = "menu"
Menu.enter(app)
frames(Menu, 60, 900, 400)
shot(PFX .. "-online")
-- Jugar: el selector cae en la columna
assert(click(300, 300), "clic en Jugar")
frames(Menu, 4, 900, 400)
shot(PFX .. "-online-jugar-anim")
frames(Menu, 30, 230, 455)     -- ratón sobre «Duelo» (ayuda emergente)
shot(PFX .. "-online-jugar")
frames(Menu, 10, 230, 378)     -- ratón sobre «Duelo rápido» (arriba, destacada)
shot(PFX .. "-online-rapidas")
-- partidas rápidas arriba: duelo rápido y clasificatoria entran directamente en la cola
app.went = nil
assert(click(230, 378) == "mq_duel" and app.went and app.went[1] == "ranked_queue" and app.went[2].mode == "duel", "duelo rápido -> cola")
app.went = nil
assert(click(500, 378) == "mq_ranked" and app.went and app.went[1] == "ranked_queue" and app.went[2].mode == "ranked", "clasificatoria -> cola")
app.went = nil
-- elegir Duelo: partida rápida (la primera), crear sala y unirse con código
assert(click(230, 455), "clic en Duelo")
frames(Menu, 30, 900, 420)
shot(PFX .. "-online-modo")
-- Esc vuelve a los modos y otro Esc pliega
Menu.keypressed(app, "escape"); frames(Menu, 30, 900, 420)
local MP = require("online.modepanel")
assert(MP.view() == "modes", "Esc: vuelve a los modos")
Menu.keypressed(app, "escape"); frames(Menu, 3, 900, 420)
shot(PFX .. "-online-plegando")
frames(Menu, 30, 900, 420)
assert(MP.view() == "main", "Esc: se pliega")
-- clic fuera lo pliega
click(300, 300); frames(Menu, 30, 900, 420)
assert(MP.view() == "modes")
assert(Menu.mousepressed(app, 1000, 300, 1) == true and MP.view() == "main", "clic fuera: se pliega")
frames(Menu, 30, 900, 420)
-- relevos: jugadores por equipo
click(300, 300); frames(Menu, 30, 900, 420)
click(230 + 285, 509); frames(Menu, 30, 900, 420)
shot(PFX .. "-online-relevos")
MP.reset(app)
-- Mi cuenta
local P = require("online.scenes.profile")
app.sceneName = "profile"
P.enter(app, {back = "menu"})
frames(P, 40, 900, 650)
shot(PFX .. "-micuenta")
print("TODO BIEN")
