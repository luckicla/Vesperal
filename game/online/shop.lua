-- Modelo de la Tienda online: lo que dice el servidor (get_shop), compras con oro, equipar cosméticos y cosméticos
-- de otros jugadores. Todo lo decide el servidor; aquí solo se pide y se enseña.
--
--   Shop.load(force, cb)            lee get_shop() (ofertas del día y de la semana, lotes, carteles, precios de hoy)
--   Shop.item(id) / Shop.list(kind) objetos del catálogo con price_today, percent, owned...
--   Shop.priceToday(id)             precio de hoy de un sobre/objeto (el Bazar online lo usa); nil si no se sabe
--   Shop.secondsLeft(iso)           segundos hasta una fecha del servidor (cuenta atrás con el reloj del servidor)
--   Shop.buy(app, item, cb)         compra con oro (buy_offer si es oferta o lote; buy_item si no)
--   Shop.equip(app, kind, id, cb)   equipa (id nil = quitar)
--   Shop.mine()                     cosméticos equipados por mí: {frame, title, card_back, emblem, background, poker_back,
--                                   nameplate, entry_fx, win_fx, phrase}
--   Shop.cosmeticsOf(ids, cb)       cosméticos equipados de otros jugadores (perfil público), con caché de 60 s
--   Shop.featured()                 los 3 destacados de la semana (objetos) · Shop.seasonKey() · Shop.isNew(it) · Shop.available(it)
local Api = require("online.api")
local Cos = require("online.cosmetics")
local Auth = require("online.auth")
local Sync = require("online.sync")
local J = require("online.json")

local Shop = {}

Shop.data = nil            -- última respuesta de get_shop
Shop.byId = {}
Shop.state = "idle"        -- idle | loading | ok | error
Shop.err = nil
Shop.loadedAt = nil
Shop.mineData = nil        -- cosméticos equipados míos según el servidor
local serverBase, localBase = nil, nil
local loading, mineLoading = false, false
local others = {}          -- uid -> {t, data}

local function clock() return (love and love.timer and love.timer.getTime and love.timer.getTime()) or os.clock() end

local function unwrap(d)
    if type(d) == "table" and d[1] ~= nil and d.items == nil and d.id == nil then return d[1] end
    return d
end

-- Fecha ISO 8601 del servidor ("2026-12-07T00:00:00+00:00", con o sin fracción) -> segundos desde 1970 (UTC).
function Shop.parseTime(s)
    if type(s) ~= "string" then return nil end
    local y, mo, d, h, mi, se, rest = s:match("^(%d+)-(%d+)-(%d+)[T ](%d+):(%d+):(%d+)(.*)$")
    if not y then return nil end
    y, mo, d, h, mi, se = tonumber(y), tonumber(mo), tonumber(d), tonumber(h), tonumber(mi), tonumber(se)
    local frac = tonumber(rest:match("^(%.%d+)")) or 0
    rest = rest:gsub("^%.%d+", "")
    local sign, oh, om = rest:match("^([+-])(%d%d):?(%d?%d?)")
    local off = 0
    if sign then off = (tonumber(oh) * 3600 + (tonumber(om) or 0) * 60) * (sign == "-" and -1 or 1) end
    -- días desde 1970-01-01 (algoritmo de fecha civil)
    local yy = mo <= 2 and y - 1 or y
    local era = math.floor(yy / 400)
    local yoe = yy - era * 400
    local doy = math.floor((153 * (mo + (mo > 2 and -3 or 9)) + 2) / 5) + d - 1
    local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
    local days = era * 146097 + doe - 719468
    return days * 86400 + h * 3600 + mi * 60 + se + frac - off
end

-- Hora actual según el servidor (se corrige con el server_time de la última lectura).
function Shop.serverNow()
    if serverBase and localBase then return serverBase + (clock() - localBase) end
    return nil
end

-- Segundos que faltan para una fecha del servidor (nil si no se sabe; nunca negativo).
function Shop.secondsLeft(iso)
    local t, now = Shop.parseTime(iso), Shop.serverNow()
    if not t or not now then return nil end
    return math.max(0, t - now)
end

-- "05:12:09" (con días si pasa de 24 h: "2 d 05:12:09").
function Shop.formatLeft(sec)
    if not sec then return "--:--:--" end
    sec = math.floor(sec)
    local d = math.floor(sec / 86400)
    local h = math.floor(sec % 86400 / 3600)
    local m = math.floor(sec % 3600 / 60)
    local s = sec % 60
    if d > 0 then return string.format("%d d %02d:%02d:%02d", d, h, m, s) end
    return string.format("%02d:%02d:%02d", h, m, s)
end

local function index(data)
    Shop.byId = {}
    for _, it in ipairs(data.items or {}) do
        if type(it) == "table" and it.id then Shop.byId[it.id] = it end
    end
end

-- Mis cosméticos equipados según el servidor.
local function loadMine(cb)
    local uid = Auth.userId()
    if not uid or mineLoading then if cb then cb(false) end; return end
    mineLoading = true
    Api.get_cosmetics(J.array({uid}), function(ok, data)
        mineLoading = false
        if ok and type(data) == "table" and type(data[uid]) == "table" then Shop.mineData = data[uid]; Shop.mineAt = clock() end
        if cb then pcall(cb, ok) end
    end)
end

-- Vuelve a leer mis cosméticos equipados (el retrato del menú lleva el marco puesto). Sin `force`, si se leyeron hace
-- menos de MINE_TTL s no se vuelven a pedir (solo cambian al equipar aquí mismo, que ya los actualiza).
Shop.MINE_TTL = 120
function Shop.refreshMine(cb, force)
    if not force and Shop.mineData and Shop.mineAt and clock() - Shop.mineAt < Shop.MINE_TTL then
        if cb then pcall(cb, true) end
        return
    end
    loadMine(cb)
end

Shop.TTL = 120              -- la tienda solo cambia al rotar (la escena vuelve a leerla al llegar la cuenta atrás a cero)
function Shop.load(force, cb)
    if not Auth.loggedIn() then if cb then cb(false) end; return end
    if loading then return end
    if not force and Shop.state == "ok" and Shop.loadedAt and clock() - Shop.loadedAt < Shop.TTL then
        if cb then cb(true) end
        return
    end
    loading = true
    Shop.state = (Shop.state == "ok") and "ok" or "loading"
    Api.get_shop(function(ok, data, err)
        loading = false
        data = unwrap(data)
        if ok and type(data) == "table" and type(data.items) == "table" then
            Shop.data, Shop.err, Shop.state, Shop.loadedAt = data, nil, "ok", clock()
            index(data)
            local st = Shop.parseTime(data.server_time)
            if st then serverBase, localBase = st, clock() end
            if cb then pcall(cb, true) end
        else
            Shop.state = Shop.data and "ok" or "error"
            Shop.err = err or {code = "bad_data"}
            if cb then pcall(cb, false, Shop.err) end
        end
    end)
    Shop.refreshMine(nil, force and not (Shop.mineAt and clock() - Shop.mineAt < 10))
end

function Shop.item(id) return Shop.byId[id] end

-- Objetos de un tipo ("frame", "bundle"...). Las ofertas primero (salvo plain = true), luego por precio.
function Shop.list(kind, plain)
    local out = {}
    for _, it in ipairs(Shop.data and Shop.data.items or {}) do
        if it.kind == kind then out[#out + 1] = it end
    end
    table.sort(out, function(a, b)
        local pa, pb = (a.percent or 0) > 0 and 1 or 0, (b.percent or 0) > 0 and 1 or 0
        if pa ~= pb and not plain then return pa > pb end
        if (a.price or 0) ~= (b.price or 0) then return (a.price or 0) < (b.price or 0) end
        return tostring(a.id) < tostring(b.id)
    end)
    return out
end

function Shop.offers(which)   -- "daily" | "weekly" -> lista de objetos con su % y precio
    local out = {}
    for _, o in ipairs(Shop.data and Shop.data[which] or {}) do
        local it = Shop.byId[o.id]
        if it then out[#out + 1] = it end
    end
    return out
end

function Shop.priceToday(id)
    local it = Shop.byId[id]
    return it and tonumber(it.price_today) or nil
end
function Shop.percentToday(id)
    local it = Shop.byId[id]
    return it and tonumber(it.percent) or 0
end

-- Cosméticos equipados míos (los del servidor; antes de la primera lectura, los de get_my_state).
function Shop.mine()
    if Shop.mineData then return Shop.mineData end
    local eq = Sync.cosmetics and Sync.cosmetics.equipped or {}
    local out = {}
    for _, k in ipairs(Cos.KINDS) do out[k] = eq[k] end
    return out
end

-- Los 3 destacados de la semana que manda el servidor (get_shop().featured), como objetos del catálogo.
function Shop.featured()
    local out = {}
    for _, id in ipairs(Shop.data and Shop.data.featured or {}) do
        local it = Shop.byId[id]
        if it then out[#out + 1] = it end
    end
    return out
end

-- Temporada del servidor: "invierno" | "primavera" | "verano" | "otono" (nil si aún no se sabe).
function Shop.seasonKey()
    local s = Shop.data and Shop.data.season
    return type(s) == "table" and s.key or nil
end

-- ¿Se vende ahora? (el servidor lo calcula: temporadas y objetos limitados)
function Shop.available(it)
    return it ~= nil and it.available ~= false
end

-- ¿Es una novedad? (data.since = fecha de alta; se marca «Nuevo» durante 21 días de la hora del servidor)
function Shop.isNew(it)
    local since = it and it.data and it.data.since
    if type(since) ~= "string" then return false end
    local t, now = Shop.parseTime(since .. "T00:00:00Z"), Shop.serverNow()
    if not t or not now then return false end
    return now >= t and now - t < 21 * 86400
end

-- Temporada de un objeto (data.season) o nil
function Shop.seasonOf(it) return it and it.data and it.data.season or nil end

function Shop.owns(it)
    if not it then return false end
    return it.owned == true
end

-- Mensajes de error al comprar o equipar (en español; están traducidos en lang_en_online.lua).
local ERRORS = {
    insufficient_gold = "No tienes oro suficiente.",
    already_owned = "Ya lo tienes.",
    price_changed = "El precio ha cambiado. Se actualiza la tienda.",
    not_in_offer = "Esa oferta ya ha terminado. Se actualiza la tienda.",
    not_available = "Ese objeto no está disponible ahora.",
    item_not_found = "Ese objeto ya no existe.",
    not_owned = "Aún no tienes ese objeto.",
    wrong_kind = "Ese objeto se compra en el Bazar.",
    not_authenticated = "Tu sesión ha caducado. Vuelve a iniciar sesión.",
    wallet_missing = "Tu cuenta aún no tiene monedero. Vuelve a entrar.",
    invalid_range = "El sobre no tiene cartas disponibles.",
}
-- Texto para el jugador y clave del error (nil si no se reconoce). Mira el mensaje y el código que manda el servidor
-- (PostgREST: {code = "P0001", message = "item_not_found"}) y, si no, el estado HTTP.
function Shop.errorText(err)
    local code = tostring(err and (err.message or "") or "") .. " " .. tostring(err and err.code or "")
    local keys = {}
    for k in pairs(ERRORS) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do if code:find(k, 1, true) then return ERRORS[k], k end end
    if err and err.status == 0 then return "Sin conexión con el servidor." end
    local st = err and tonumber(err.status)
    if st == 401 or st == 403 then return "Tu sesión ha caducado. Vuelve a iniciar sesión.", "not_authenticated" end
    if code:find("PGRST202", 1, true) or code:find("Could not find the function", 1, true) then
        return "El servidor aún no tiene esta función (actualización pendiente).", "function_missing"
    end
    return "No se pudo completar. Inténtalo de nuevo."
end

local busy = false
function Shop.busy() return busy end

-- Compra con oro. cb(ok, result|err). Aplica el efecto local (oro, barajas) y vuelve a leer la cuenta.
function Shop.buy(app, item, cb)
    if busy then return end
    if not Api.available() then
        if cb then cb(false, {code = "network", status = 0}) end
        return
    end
    busy = true
    local useOffer = item.kind == "bundle" or (tonumber(item.percent) or 0) > 0
    local price = tonumber(item.price_today) or tonumber(item.price)
    local function done(ok, data, err)
        busy = false
        data = unwrap(data)
        if not ok then
            local _, code = Shop.errorText(err)
            if code == "price_changed" or code == "not_in_offer" or code == "not_available" then Shop.load(true) end
            if code == "insufficient_gold" then pcall(function() require("online.debug_gold").refill(app, "buy") end) end
            if cb then pcall(cb, false, err) end
            return
        end
        local d = app.data
        if type(data) == "table" and tonumber(data.gold) then d.oro = math.max(0, math.floor(tonumber(data.gold))) end
        local granted = type(data) == "table" and type(data.granted) == "table" and data.granted or {item.id}
        for _, gid in ipairs(granted) do
            local it = Shop.byId[gid]
            if it then it.owned = true end
            local kind, key = tostring(gid):match("^([%w_]+):(.+)$")
            if kind == "deck" then d.decks = d.decks or {}; d.decks[key] = true
            elseif kind == "poker_deck" then d.pokerDecks = d.pokerDecks or {}; d.pokerDecks[key] = true
            elseif Sync.cosmetics and kind then
                Sync.cosmetics.owned = Sync.cosmetics.owned or {}
                Sync.cosmetics.owned[kind] = Sync.cosmetics.owned[kind] or {}
                Sync.cosmetics.owned[kind][gid] = true
            end
        end
        -- un lote deja marcado como tuyo lo que ya tenía su contenido
        if item.kind == "bundle" then item.owned = true end
        -- el contenido de los lotes cambia: se vuelve a leer la tienda y la cuenta
        pcall(function() app:save() end)
        Sync.pullSoon(1.5)
        Shop.load(true)
        pcall(function() require("online.debug_gold").afterPurchase(app) end)
        if cb then pcall(cb, true, data) end
    end
    if useOffer then Api.buy_offer(item.id, price, done) else Api.buy_item(item.id, done) end
end

-- Precio de un sobre del Bazar ahora mismo (con la oferta del día si la hay). Sin datos de la tienda, el de siempre.
function Shop.packPrice(pack)
    local p = Shop.priceToday("pack:" .. tostring(pack.id))
    return p or pack.price
end
-- ¿El servidor conoce este sobre? (los sobres de mods no están en su catálogo)
function Shop.hasPack(pack)
    return not pack.mod and Shop.byId["pack:" .. tostring(pack.id)] ~= nil
end

-- Abre un sobre en el servidor (open_pack_online: cobra, tira las cartas y las guarda). cb(cards|nil, err).
-- El cliente solo enseña el precio que ve (expected_price): si el servidor tiene otro, responde price_changed.
function Shop.openPack(app, pack, cb)
    if busy then return end
    if not Api.available() then if cb then cb(nil, {code = "network", status = 0}) end; return end
    busy = true
    Api.open_pack_online("pack:" .. tostring(pack.id), Shop.packPrice(pack), function(ok, data, err)
        busy = false
        if not ok then
            local _, code = Shop.errorText(err)
            if code == "price_changed" or code == "not_available" then Shop.load(true) end
            if code == "insufficient_gold" then pcall(function() require("online.debug_gold").refill(app, "buy") end) end
            if cb then pcall(cb, nil, err) end
            return
        end
        local cards = Sync.cardsFromServer(pack, data)
        if not cards or #cards == 0 then
            Sync.pullSoon(1)
            if cb then pcall(cb, nil, {code = "empty"}) end
            return
        end
        pcall(function() app:save() end)
        Sync.pullSoon(2)
        Shop.load(true)
        pcall(function() require("online.debug_gold").afterPurchase(app) end)
        if cb then pcall(cb, cards) end
    end)
end

-- Equipa un cosmético (id nil = quitar el del tipo). cb(ok, err).
function Shop.equip(app, kind, id, cb)
    if busy then return end
    if not Api.available() then if cb then cb(false, {code = "network", status = 0}) end; return end
    busy = true
    Api.equip_cosmetic(kind, id, function(ok, data, err)
        busy = false
        data = unwrap(data)
        if not ok then if cb then pcall(cb, false, err) end; return end
        local eq = type(data) == "table" and type(data.equipped) == "table" and data.equipped or nil
        if eq then Shop.mineData = eq
        else
            Shop.mineData = Shop.mineData or {}
            Shop.mineData[kind] = id
        end
        if Sync.cosmetics then
            Sync.cosmetics.equipped = Sync.cosmetics.equipped or {}
            Sync.cosmetics.equipped[kind] = id
        end
        local uid = Auth.userId()
        if uid then others[uid] = nil end
        if cb then pcall(cb, true) end
    end)
end

-- Cosméticos equipados de otros jugadores: cb(map uid -> {frame, title, card_back, emblem, background}).
-- Con caché de 60 s por jugador. Los que no se conocen llegan como tabla vacía.
function Shop.cosmeticsOf(ids, cb)
    local now, need, out = clock(), {}, {}
    for _, id in ipairs(ids or {}) do
        local c = others[id]
        if c and now - c.t < 60 then out[id] = c.data else need[#need + 1] = id end
    end
    if #need == 0 or not Api.available() then
        if cb then cb(out) end
        return out
    end
    while #need > 50 do table.remove(need) end
    Api.get_cosmetics(J.array(need), function(ok, data)
        if ok and type(data) == "table" then
            for _, id in ipairs(need) do
                local d = type(data[id]) == "table" and data[id] or {}
                others[id] = {t = clock(), data = d}
                out[id] = d
            end
        end
        if cb then pcall(cb, out) end
    end)
    return out
end

function Shop.reset()
    Shop.data, Shop.byId, Shop.state, Shop.err, Shop.loadedAt, Shop.mineData = nil, {}, "idle", nil, nil, nil
    Shop.mineAt = nil
    others = {}
    busy, loading, mineLoading = false, false, false
end

-- Al cerrar sesión se olvida todo.
Auth.on(function(ev)
    if ev == "logout" or ev == "expired" or ev == "login" then Shop.reset() end
end)

return Shop
