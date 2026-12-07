-- Réplicas del Álbum de Vesperal Online: pestaña Mazo (mazo online) y pestaña Barajas (con «Usar en Vesperal Online»).
-- Uso: texlua t_capturas_mazos.lua   -> /tmp/o3-mazos-online-mazo.png y /tmp/o3-mazos-online-barajas.png (y las del juego normal)
dofile("./lovestub.lua")
dofile("./rec.lua")
math.randomseed(5)
local app = dofile("./appstub.lua")
app.version = "1.0.32"
_G.VESPERAL = app
REC.patch()
local Lang = require("idioma")
pcall(Lang.set, "es")
app.data.options.language = "es"
local Mz = require("logic.mazo")
local K = require("data.content")
app.data.mazo = {}
for _, id in ipairs(K.deckById.starter.cards) do app.data.mazo[#app.data.mazo + 1] = id end
app.data.pokerDecks = {clasica = true, cristal = true, rubi = true, dorada = true}
app.data.seenMazo = true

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
    os.remove("./" .. name .. ".log")
end

local Album = require("scenes.album")
app.sceneName = "album"
-- el mazo online es distinto del normal
app.mode = "online"
local o = Mz.online(app.data)
o.mazo = {}
for i = 1, 11 do o.mazo[i] = K.deckById.starter.cards[i] end
o.poker = "cristal"
Album.enter(app, {mode = "mazo"})
frames(Album, 40, 1000, 300)
shot("o3-mazos-online-mazo")
Album.enter(app, {mode = "decks"})
Album.deck = "dorada"
frames(Album, 40, 300, 500)
shot("o3-mazos-online-barajas-otra")
Album.deck = "cristal"
frames(Album, 40, 300, 500)
shot("o3-mazos-online-barajas-enuso")
-- el juego normal: igual que siempre
app.mode = "offline"
Album.enter(app, {mode = "mazo"})
frames(Album, 40, 1000, 300)
shot("o3-mazos-normal-mazo")
Album.enter(app, {mode = "decks"})
frames(Album, 40, 300, 500)
shot("o3-mazos-normal-barajas")
