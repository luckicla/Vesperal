-- Trueques de Vesperal Online (servidor 0038): estado compartido de la bandeja, colecciones comerciables y acciones.
--
--   Tr.refresh(cb) / Tr.refreshHistory(cb)       my_trades('open' | 'history')
--   Tr.open, Tr.history                           listas de trueques tal y como llegan (ver 0038_trueques.sql)
--   Tr.incoming() / Tr.incomingCount()            abiertos que te han propuesto (aviso rojo del panel de amigos y del menú)
--   Tr.outgoing()                                 abiertos que has propuesto tú
--   Tr.collection(uid|nil, cb, force)             trade_collection: lo comerciable de alguien (nil = tú, con tus reservas)
--   Tr.create / Tr.counter / Tr.respond / Tr.cancel   acciones; cb(ok, trueque, mensaje, err)
--   Tr.sides(t)                                    desde TU lado: {give = lo que das, want = lo que recibes, giveGold, wantGold}
--   Tr.icon(name)                                  icono de art/iconos («trueque», «oferta», «trato») o uno de reserva si aún no está
--   Tr.canOpenFrom(app)                            ¿se puede ir a las pantallas de trueque desde aquí? (no en partida ni en sala)
--   Tr.update(app, dt)                             lo llama online/init.lua: pide la bandeja cuando el latido avisa de cambios
-- Una línea es {card_id, variant = "normal"|"foil"|"full", qty, attrs}. Una foil es una copia distinta de la normal.
require("online.i18n")
local Api = require("online.api")
local Auth = require("online.auth")
local Err = require("online.errors")
local I = require("online.i18n")

local Tr = {}
Tr.open = {}
Tr.history = nil
Tr.loaded = false
Tr.loading = false
Tr.POLL = 60                 -- sondeo de seguridad (el latido avisa antes de los nuevos)
Tr.COLL_TTL = 20

local acc, lastHB = 0, nil
local colls = {}             -- uid|"me" -> {t, data} | {loading, waiters}
local listeners = {}

local function clock() return (love and love.timer and love.timer.getTime and love.timer.getTime()) or os.clock() end
local function asList(v) if type(v) ~= "table" then return {} end; if v.id ~= nil then return {v} end; return v end
local function unwrap(d) if type(d) == "table" and d.id == nil and type(d[1]) == "table" then return d[1] end; return d end

function Tr.on(fn) listeners[#listeners + 1] = fn end
local function emit(ev, data) for _, fn in ipairs(listeners) do pcall(fn, ev, data) end end

-- Iconos: los nuevos (pedidos) si ya están en game/art/iconos; si no, uno que ya existe.
local FALLBACK = {trueque = "swap", oferta = "book", trato = "star"}
local have = {}
function Tr.icon(name)
    if have[name] == nil then
        local ok, info = pcall(function() return love.filesystem.getInfo("art/iconos/" .. name .. ".png") end)
        have[name] = (ok and info) and true or false
    end
    return have[name] and name or (FALLBACK[name] or "question")
end

-- Escenas desde las que NO se sale a la bandeja / al editor (partidas, salas, colas y torneos: perderías tu sitio).
local STAY = {lobby = true, ranked_queue = true, tournament = true, match_duel = true, duel = true, coop = true, coop_game = true,
    relay = true, ffa = true}
function Tr.canOpenFrom(app) return not STAY[app and app.sceneName or ""] end

-- Mensaje de error de una acción de trueque.
function Tr.errText(err, fallback)
    local code = Err.code(err)
    if code == "insufficient_gold" then return I.tr("No hay oro suficiente.") end
    return Err.text(err, fallback or "No se pudo completar el trueque.")
end

-- Bandeja ---------------------------------------------------------------------------------------------------------
function Tr.refresh(cb)
    if not Api.available() or not Auth.loggedIn() then if cb then cb(false) end return end
    if Tr.loading then if cb then cb(false) end return end
    Tr.loading = true
    Api.my_trades("open", 60, function(ok, data, err)
        Tr.loading = false
        acc = 0
        if ok then
            Tr.open = asList(data)
            Tr.loaded = true
            emit("open", Tr.open)
        end
        if cb then cb(ok, Tr.open, err) end
    end)
end

function Tr.refreshHistory(cb)
    if not Api.available() then if cb then cb(false) end return end
    Api.my_trades("history", 40, function(ok, data, err)
        if ok then Tr.history = asList(data); emit("history", Tr.history) end
        if cb then cb(ok, Tr.history, err) end
    end)
end

function Tr.incoming()
    local out = {}
    for _, t in ipairs(Tr.open) do if not t.mine and t.status == "open" then out[#out + 1] = t end end
    return out
end
function Tr.outgoing()
    local out = {}
    for _, t in ipairs(Tr.open) do if t.mine and t.status == "open" then out[#out + 1] = t end end
    return out
end
function Tr.incomingCount()
    if Tr.loaded then return #Tr.incoming() end
    local ok, P = pcall(require, "online.presence")
    return ok and tonumber(P.trades) or 0
end
function Tr.find(id)
    for _, t in ipairs(Tr.open) do if t.id == id then return t end end
    for _, t in ipairs(Tr.history or {}) do if t.id == id then return t end end
end

-- Lo que das y lo que recibes en un trueque, desde tu lado.
function Tr.sides(t)
    if type(t) ~= "table" then return {give = {}, want = {}, giveGold = 0, wantGold = 0} end
    local g, w = asList(t.give), asList(t.want)
    local gg, wg = tonumber(t.give_gold) or 0, tonumber(t.want_gold) or 0
    if t.mine then return {give = g, want = w, giveGold = gg, wantGold = wg} end
    return {give = w, want = g, giveGold = wg, wantGold = gg}
end

-- Cuántas cartas hay en una lista de líneas.
function Tr.count(lines)
    local n = 0
    for _, l in ipairs(lines or {}) do n = n + (tonumber(l.qty) or 1) end
    return n
end

-- Resumen corto: «3 cartas + 200 de oro», «1 carta», «50 de oro».
function Tr.summary(lines, gold)
    local n = Tr.count(lines)
    gold = tonumber(gold) or 0
    local parts = {}
    if n == 1 then parts[#parts + 1] = I.tr("1 carta") elseif n > 1 then parts[#parts + 1] = I.f("%d cartas", n) end
    if gold > 0 then parts[#parts + 1] = I.f("%d de oro", gold) end
    if #parts == 0 then return I.tr("nada") end
    return table.concat(parts, " + ")
end

-- Tiempo que le queda a un trueque abierto («2 d», «5 h», «20 min»).
local function parseIso(s)
    if type(s) ~= "string" then return nil end
    local y, mo, d, h, mi, se = s:match("^(%d+)-(%d+)-(%d+)[T ](%d+):(%d+):(%d+)")
    if not y then return nil end
    local t = os.time({year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = tonumber(h), min = tonumber(mi), sec = tonumber(se)})
    return t
end
function Tr.timeLeft(t)
    local e, now = parseIso(t and t.expires_at), parseIso(t and t.server_time)
    if not e or not now then return nil end
    local s = e - now
    if s <= 0 then return I.tr("caducado") end
    if s >= 86400 then return I.f("%d d", math.floor(s / 86400)) end
    if s >= 3600 then return I.f("%d h", math.floor(s / 3600)) end
    return I.f("%d min", math.max(1, math.floor(s / 60)))
end

-- Colecciones comerciables -------------------------------------------------------------------------------------------
function Tr.collection(uid, cb, force)
    local key = uid or "me"
    local c = colls[key]
    if c and c.data and not force and clock() - c.t < Tr.COLL_TTL then if cb then cb(true, c.data) end; return c.data end
    if c and c.loading then if cb then c.waiters[#c.waiters + 1] = cb end; return end
    colls[key] = {loading = true, waiters = {cb}}
    Api.trade_collection(uid, function(ok, data, err)
        local w = colls[key] and colls[key].waiters or {}
        data = unwrap(data)
        if ok and type(data) == "table" then colls[key] = {t = clock(), data = data} else colls[key] = nil end
        for _, fn in ipairs(w) do if fn then pcall(fn, ok and type(data) == "table", data, err) end end
    end)
end
function Tr.forgetCollections() colls = {} end

-- Acciones -----------------------------------------------------------------------------------------------------------------
local function cleanLines(lines)
    local out = {}
    for _, l in ipairs(lines or {}) do
        if (tonumber(l.qty) or 0) > 0 then out[#out + 1] = {card_id = l.card_id, variant = l.variant or "normal", qty = math.floor(tonumber(l.qty))} end
    end
    return require("online.json").array(out)
end

local function after(cb, pull)
    return function(ok, data, err)
        data = unwrap(data)
        if ok then
            Tr.forgetCollections()
            Tr.refresh()
            if pull then pcall(function() require("online.sync").pullSoon() end) end
        end
        if cb then cb(ok, data, (not ok) and Tr.errText(err) or nil, err) end
    end
end

function Tr.create(to, give, want, giveGold, wantGold, cb)
    Api.trade_create(to, cleanLines(give), cleanLines(want), math.floor(giveGold or 0), math.floor(wantGold or 0), after(cb))
end
function Tr.counter(id, give, want, giveGold, wantGold, cb)
    Api.trade_counter(id, cleanLines(give), cleanLines(want), math.floor(giveGold or 0), math.floor(wantGold or 0), after(cb))
end
function Tr.respond(id, accept, cb)
    -- al aceptar cambian tu colección y tu oro: se piden de nuevo al servidor (sync)
    Api.trade_respond(id, accept and true or false, after(cb, accept))
end
function Tr.cancel(id, cb) Api.trade_cancel(id, after(cb)) end

-- Bucle -----------------------------------------------------------------------------------------------------------------
function Tr.update(app, dt)
    if not Auth.loggedIn() or not Api.available() then lastHB = nil; return end
    acc = acc + dt
    local ok, P = pcall(require, "online.presence")
    local n = ok and P.trades or nil
    -- con el pulso (servidor 0046) la bandeja llega en el latido cuando cambia: solo queda avisar de los nuevos
    if ok and P.pulse == true then
        if n ~= nil and n ~= lastHB then
            local before = lastHB
            lastHB = n
            if before ~= nil and n > before and app and app.notify then
                pcall(app.notify, app, I.tr("Te han propuesto un trueque."), {1.00, .78, .42})
            end
        end
        return
    end
    if n ~= nil and n ~= lastHB then
        local before = lastHB
        lastHB = n
        if n > 0 or #Tr.open > 0 or not Tr.loaded then
            Tr.refresh(function(okR)
                -- aviso de trueque nuevo (no al arrancar)
                if okR and before ~= nil and n > before and app and app.notify then
                    pcall(app.notify, app, I.tr("Te han propuesto un trueque."), {1.00, .78, .42})
                end
            end)
        end
    elseif acc >= Tr.POLL and Tr.loaded then
        Tr.refresh()
    end
end

function Tr.reset()
    Tr.open, Tr.history, Tr.loaded, Tr.loading = {}, nil, false, false
    acc, lastHB, colls = 0, nil, {}
    Tr.sig = nil
end

-- Bandeja del pulso (presence.lua, servidor 0046): llega sola cuando cambia.
do
    local okP, P = pcall(require, "online.presence")
    if okP and P.provide then
        P.provide("trades", {
            sig = function() return Tr.sig or "" end,
            apply = function(list, sig)
                Tr.sig = sig
                Tr.open = asList(list)
                Tr.loaded = true
                acc = 0
                emit("open", Tr.open)
            end,
            same = function(sig) Tr.sig = sig end,
        })
    end
end

Auth.on(function(ev) if ev == "logout" or ev == "expired" or ev == "login" then Tr.reset() end end)

return Tr
