-- Arnés de la compra del Bazar con sesión (online.sync + online.shop reales, API falsa): todos los sobres que vende el cliente
-- (K.packs) y las barajas de póker llegan al servidor con el id «pack:<id>» / «poker_deck:<id>», con el precio de hoy como guarda,
-- y los códigos de error del servidor se traducen (no queda solo «No se pudo comprar ahora»).
-- Uso: SRV=<vesperal-online> texlua t_bazar_compra.lua
dofile("./lovestub.lua")
dofile("./rec.lua")
math.randomseed(7)
local app = dofile("./appstub.lua")
REC.patch()
local K = require("data.content")
local P = require("data.poker")
local ME = "u-me"
local LOGGED = true
package.loaded["online.auth"] = {userId = function() return ME end, loggedIn = function() return LOGGED end, username = function() return "aria" end,
    on = function() end, setProfile = function() end, verifying = function() return false end, profile = function() return {username = "aria"} end}
package.loaded["online.net"] = {reachable = true, available = function() return true end, update = function() end}
package.loaded["online.config"] = {ok = function() return true end}
local FS = dofile("./fakeserver.lua")
package.loaded["online.api"] = FS.api()
local Api = package.loaded["online.api"]
Api.available = function() return true end
Api.itemId = function(kind, id) return tostring(kind) .. ":" .. tostring(id) end
local errors = {}
local function check(cond, what) if not cond then errors[#errors + 1] = what; print("FALLO: " .. what) end end

-- precios de hoy del servidor: arcano -30 %, dorada -35 %
local TODAY = {}
local items = {}
for _, p in ipairs(K.packs) do local pr = p.id == "arcano" and math.floor(p.price * .7) or p.price; TODAY["pack:" .. p.id] = pr
    items[#items + 1] = {id = "pack:" .. p.id, kind = "pack", price = p.price, price_today = pr, percent = p.id == "arcano" and 30 or 0, data = {}} end
for _, d in ipairs(P.decks) do if d.price > 0 then local pr = d.id == "dorada" and math.floor(d.price * .65) or d.price; TODAY["poker_deck:" .. d.id] = pr
    items[#items + 1] = {id = "poker_deck:" .. d.id, kind = "poker_deck", price = d.price, price_today = pr, percent = d.id == "dorada" and 35 or 0, data = {}} end end
Api.get_shop = function(cb) cb(true, {items = items, daily = {}, weekly = {}, bundles = {}, banners = {}, featured = {}, server_time = "2026-12-07T10:00:00+00:00"}) end
Api.get_cosmetics = function(ids, cb) cb(true, {}) end

local Shop = require("online.shop")
local Sync = require("online.sync")
Sync.state = "ok"
Sync.init(app)
Sync.state = "ok"
Sync.pullSoon = function() end
Shop.load(true)

local calls, nextErr = {}, nil
local function fakeCards(n) local t = {}; for i = 1, n do t[i] = {id = require("data.cards").list[i].id, foil = false, full = false, gold = 0} end; return t end
Api.open_pack_online = function(id, price, cb)
    calls[#calls + 1] = {"open_pack_online", id, price}
    if nextErr then local e = nextErr; nextErr = nil; return cb(false, nil, e) end
    cb(true, {pack = id, price = price, cards = fakeCards(3), gold = 900})
end
Api.buy_pack = function(id, cb) calls[#calls + 1] = {"buy_pack", id}; cb(true, {cards = fakeCards(3), gold = 900}) end
Api.buy_item = function(id, cb)
    calls[#calls + 1] = {"buy_item", id}
    if nextErr then local e = nextErr; nextErr = nil; return cb(false, nil, e) end
    cb(true, {item = id, price = TODAY[id], gold = 4321, granted = {id}})
end

-- 1. cada sobre del cliente: id con prefijo y precio de hoy; el servidor lo conoce
for _, p in ipairs(K.packs) do
    check(Shop.hasPack(p), "el servidor falso no conoce pack:" .. p.id)
    check(Shop.packPrice(p) == TODAY["pack:" .. p.id], "precio mostrado de " .. p.id)
    calls = {}
    local got
    Sync.buyPack(app, p, function(cards) got = cards end)
    check(#calls == 1 and calls[1][1] == "open_pack_online" and calls[1][2] == "pack:" .. p.id and calls[1][3] == TODAY["pack:" .. p.id], "llamada de compra de " .. p.id)
    check(got and #got == 3, "cartas de " .. p.id)
end
-- sobre desconocido para el servidor (mod): buy_pack sin guarda
calls = {}
Sync.buyPack(app, {id = "modx", mod = true, price = 99, name = "Mod"}, function() end)
check(calls[1] and calls[1][1] == "buy_pack", "sobre de mod por buy_pack")

-- 2. errores traducidos
local function failWith(err)
    nextErr = err
    app.notes = {}
    local orig = app.notify
    local msg
    app.notify = function(_, t) msg = t end
    Sync.buyPack(app, K.packs[1], function() end)
    app.notify = orig
    return msg
end
for code, want in pairs({item_not_found = "ya no existe", not_available = "no está disponible", price_changed = "precio ha cambiado",
        wrong_kind = "se compra en el Bazar", insufficient_gold = "oro suficiente", not_in_offer = "oferta ya ha terminado"}) do
    local m = failWith({status = 400, code = "P0001", message = code})
    check(m and m:find(want, 1, true), code .. " -> " .. tostring(m))
end
local m = failWith({status = 0, code = "network", message = "network"})
check(m and m:find("Sin conexión", 1, true), "sin red -> " .. tostring(m))
m = failWith({status = 404, code = "PGRST202", message = "Could not find the function public.buy_pack(pack_id) in the schema cache"})
check(m and m:find("actualización pendiente", 1, true), "función ausente -> " .. tostring(m))
m = failWith({status = 500, code = "XX000", message = "algo raro"})
check(m and m:find("No se pudo comprar ahora", 1, true) and m:find("algo raro", 1, true), "genérico con detalle -> " .. tostring(m))

-- 3. barajas de póker: id con prefijo y oro del servidor
for _, d in ipairs(P.decks) do
    if d.price > 0 then
        calls = {}
        app.data.oro = 5000
        local applied = false
        Sync.buyItem(app, "poker_deck", d, function() applied = true; app.data.oro = app.data.oro - d.price end)
        check(calls[1] and calls[1][2] == "poker_deck:" .. d.id, "id de la baraja " .. d.id .. " " .. tostring(calls[1] and calls[1][1]) .. " " .. tostring(calls[1] and calls[1][2]) .. " n=" .. #calls)
        check(applied and app.data.oro == 4321, "oro del servidor tras comprar " .. d.id .. " (" .. tostring(app.data.oro) .. ")")
        check(Shop.priceToday("poker_deck:" .. d.id) == TODAY["poker_deck:" .. d.id], "precio de hoy de " .. d.id)
    end
end
print(string.format("bazar compra: errores=%d", #errors))
print(#errors == 0 and "BAZAR COMPRA OK" or "BAZAR COMPRA FALLA")
os.exit(#errors == 0 and 0 or 1)
