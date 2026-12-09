-- Sobre del Bazar online -> las cartas aparecen en la colección, el álbum y el mazo online (aunque haya una lectura de la cuenta
-- en vuelo con la colección vieja), y se ven en el juego normal (misma colección). Uso: SRV=<vesperal-online> texlua t_sobre_inventario.lua
dofile("./lovestub.lua")
dofile("./rec.lua")
math.randomseed(7)
local app = dofile("./appstub.lua")
REC.patch()
local K = require("data.content")
local C = require("data.cards")
package.loaded["online.auth"] = {userId = function() return "u-me" end, loggedIn = function() return true end, username = function() return "aria" end,
    on = function() end, setProfile = function() end, verifying = function() return false end, profile = function() return {username = "aria"} end}
package.loaded["online.net"] = {reachable = true, available = function() return true end, update = function() end}
package.loaded["online.config"] = {ok = function() return true end}
local FS = dofile("./fakeserver.lua")
package.loaded["online.api"] = FS.api()
local Api = package.loaded["online.api"]
Api.available = function() return true end
Api.itemId = function(kind, id) return tostring(kind) .. ":" .. tostring(id) end
local errors = {}
local function check(cond, what) if not cond then errors[#errors + 1] = what; print("FALLO: " .. what) else print("ok: " .. what) end end

-- cartas que no son comunes de serie (para que solo las dé el sobre)
local new = {}
local gift = {}
for _, id in ipairs(require("logic.mazo").GIFT) do gift[id] = true end
for _, c in ipairs(C.list) do if not c.mod and c.rarity >= 2 and not c.set and not gift[c.id] and #new < 3 then new[#new + 1] = c.id end end
local server = {gold = 5000}   -- colección del servidor: {id = {count, foils, fullarts}}
for _, id in ipairs(require("logic.mazo").GIFT) do server[id] = {(server[id] and server[id][1] or 0) + 1, 0, 0} end
local function rows() local t = {}; for id, v in pairs(server) do if id ~= "gold" then t[#t + 1] = {card_id = id, count = v[1], foils = v[2], fullarts = v[3]} end end; return t end
local held
Api.get_shop = function(cb) cb(true, {items = {{id = "pack:" .. K.packs[1].id, kind = "pack", price = K.packs[1].price, price_today = K.packs[1].price, data = {}}}, daily = {}, weekly = {}, bundles = {}, banners = {}, featured = {}, server_time = "2026-12-07T10:00:00+00:00"}) end
Api.get_cosmetics = function(ids, cb) cb(true, {}) end
Api.get_foil_styles = function(cb) cb(true, {styles = {}}) end
Api.get_my_state = function(cb)
    local snapshot = {collection = rows(), gold = server.gold}
    if held == "hold" then held = function() cb(true, snapshot) end; return end   -- lectura en vuelo: responde después
    cb(true, snapshot)
end
Api.open_pack_online = function(id, price, cb)
    local cards = {}
    for i, cid in ipairs(new) do server[cid] = {(server[cid] and server[cid][1] or 0) + 1, 0, 0}; cards[i] = {id = cid, foil = false, full = false, gold = 0} end
    server.gold = server.gold - price
    cb(true, {pack = id, price = price, cards = cards, gold = server.gold})
end

pcall(love.filesystem.write, "coleccion_subida_u-me", "1")   -- ya subida la colección local (caso normal)
local Mz = require("logic.mazo")
local Shop = require("online.shop")
local Sync = require("online.sync")
Sync.init(app)
Sync.state = "ok"
Shop.load(true)
app.mode = "online"
app.data.oro = 5000
for _, id in ipairs(new) do app.data.collection[id] = nil end

-- 1. una lectura de la cuenta empieza (colección vieja) y justo entonces se abre el sobre
held = "hold"
Sync.pull()
check(type(held) == "function", "hay una lectura en vuelo")
local got
Shop.openPack(app, K.packs[1], function(cards) got = cards end)
check(got and #got == #new, "el sobre devuelve sus cartas")
for _, id in ipairs(new) do check((app.data.collection[id] or 0) == 1, "carta del sobre en la colección local: " .. id) end
held()
for _, id in ipairs(new) do check((app.data.collection[id] or 0) == 1, "la lectura vieja no borra la carta: " .. id) end

-- 2. inventario / álbum / mazo online (mismos datos que el juego normal)
local d = Mz.data(app)
check(d ~= app.data, "en online el mazo es el online")
for _, id in ipairs(new) do
    check(Mz.available(d, id) == 1, "disponible para el mazo online: " .. id)
    check(Mz.available(app.data, id) == 1, "disponible en el juego normal: " .. id)
end
local inPool = {}
for _, c in ipairs(Mz.pool(d)) do inPool[c.id] = true end
for _, id in ipairs(new) do check(inPool[id], "en la rejilla del mazo online: " .. id) end
-- comunes de serie: también cuentan
local common
for _, c in ipairs(C.list) do if not c.mod and c.rarity == 1 and not c.set and (app.data.collection[c.id] or 0) == 0 then common = c.id; break end end
check(common == nil or Mz.available(d, common) == 3, "común de serie utilizable en el mazo")
-- el álbum las dibuja sin error
local Album = require("scenes.album")
app.sceneName = "album"
Album.enter(app, {mode = "mazo"})
app.hits = {}
for _ = 1, 5 do app.t = app.t + 1 / 30; app.dt = 1 / 30; REC.reset(); local ok, e = xpcall(Album.draw, debug.traceback, app); check(ok, "álbum online dibuja " .. tostring(e)) end
print(#errors == 0 and "SOBRE INVENTARIO OK" or ("FALLOS: " .. #errors))
os.exit(#errors == 0 and 0 or 1)
