-- Oro infinito del modo depuración con sesión online (servidor: migración 0054 de vesperal-online).
--
-- El modo depuración (10 toques en la gema de Opciones > Perfil) hace que el oro sea infinito (ui/oro.lua): se ve «∞» y comprar
-- no gasta. Con sesión, el oro es del servidor (wallets.gold), así que el servidor lleva el mismo interruptor:
--   debug_gold_set(true)   guarda el saldo de ahora y, mientras esté activo, las compras no restan (ni suman las repetidas)
--   debug_gold_set(false)  el saldo vuelve a ser el guardado (nunca más); la respuesta trae el oro definitivo
-- El cliente solo pide activar o desactivar: nunca manda un saldo. La marca app.data.debugSrv = {[id de cuenta] = true} («ese
-- servidor lo tiene activo») se guarda en el perfil para acordarse de desactivarlo allí aunque se desactive sin conexión o se
-- cierre el juego (cada cuenta con su marca).
-- Si el servidor responde not_allowed (activar se limita a las cuentas permitidas, 0030/0031), el modo se apaga y se vuelve al oro
-- de antes, sin dejar un «∞» que el servidor no respeta.
--
--   DG.active(app)          ¿modo depuración con sesión?
--   DG.toggle(app, on)      lo llama Opciones al activar/desactivar (con sesión)
--   DG.refill(app, why)     asegura el modo activo en el servidor (why = "toggle" | "boot" | "shop" | "buy"); no sube ningún saldo
--   DG.afterPurchase(app)   tras una compra: reintenta lo pendiente
--   DG.update(app, dt)      (online/init.lua) alinea el servidor con el perfil al terminar la primera sincronización y reintenta
local Auth = require("online.auth")
local Api = require("online.api")

local DG = {}
DG.GAP = 2               -- segundos mínimos entre dos peticiones (salvo al activar/desactivar)
DG.RETRY = 15            -- segundos entre reintentos de lo pendiente

local busy, denied, warned, confirmedOn, synced, lastAt = false, false, false, false, false, nil

local function clock() return (love and love.timer and love.timer.getTime and love.timer.getTime()) or os.clock() end

function DG.active(app)
    app = app or DG.app
    return app ~= nil and app.data ~= nil and app.data.debug == true and Auth.loggedIn()
end

-- ¿La cuenta no puede usar el modo? (ya respondió not_allowed en esta sesión)
function DG.denied() return denied end

local function isNotAllowed(err)
    local s = ((err and err.code or "") .. " " .. (err and err.message or "")):lower()
    return s:find("not_allowed", 1, true) ~= nil
end

local function marked(app, uid)
    local m = app.data and app.data.debugSrv
    return type(m) == "table" and uid ~= nil and m[uid] == true
end

local function mark(app, uid, on)
    if not uid or not app.data then return end
    local m = type(app.data.debugSrv) == "table" and app.data.debugSrv or {}
    m[uid] = on and true or nil
    app.data.debugSrv = next(m) ~= nil and m or nil
end

local function result(data)
    if type(data) == "table" and data.gold == nil and type(data[1]) == "table" then data = data[1] end
    return type(data) == "table" and data or nil
end

-- Pide al servidor activar (on = true) o desactivar el modo. El oro solo lo decide el servidor.
local function request(app, on, force)
    DG.app = app
    if busy or not app or not app.data or not Auth.loggedIn() or not Api.available() then return false end
    if on and denied then return false end
    local now = clock()
    if not force and lastAt and now - lastAt < DG.GAP then return false end
    local uid = Auth.userId()
    busy, lastAt = true, now
    Api.debug_gold_set(on, function(ok, data, err)
        busy = false
        if not app.data then return end
        local same = Auth.loggedIn() and Auth.userId() == uid     -- la sesión no cambió mientras tanto
        if ok then
            local r = result(data)
            if on then
                if same then confirmedOn = true end
                if not marked(app, uid) then mark(app, uid, true); pcall(function() app:save() end) end
            else
                if same then confirmedOn = false end
                mark(app, uid, false)
                -- el oro de verdad (el servidor lo calcula); si el modo se volvió a activar entretanto, no se toca
                local g = r and tonumber(r.gold) or nil
                if same and g and g == g and not app.data.debug then app.data.oro = math.max(0, math.floor(g)) end
                pcall(function() app:save() end)
            end
            return
        end
        if not same then return end
        if on and isNotAllowed(err) then
            denied = true
            -- sin permiso en el servidor: se apaga el modo y se vuelve al oro de antes (el del servidor llega con la lectura)
            if app.data.debug then
                app.data.debug = false
                pcall(function() require("ui.oro").leave(app.data) end)
                pcall(function() app:save() end)
                local okS, Sync = pcall(require, "online.sync")
                if okS and Sync.pullSoon then pcall(Sync.pullSoon, .3) end
            end
            if not warned then
                warned = true
                pcall(function() app:notify("El oro infinito no está disponible para esta cuenta", require("ui.theme").red) end)
            end
        end
        -- otros errores (sin conexión...): se reintenta desde DG.update
    end)
    return true
end

function DG.toggle(app, on)
    if on then return request(app, true, true) end
    -- al desactivar: si el servidor lo tenía activo (o no sabemos), se le pide que lo desactive
    return request(app, false, true)
end

function DG.refill(app, why)
    app = app or DG.app
    if not DG.active(app) then return false end
    if confirmedOn and why ~= "toggle" and why ~= "buy" then return false end   -- ya está activo en el servidor
    return request(app, true, why == "toggle" or why == "buy")
end

function DG.afterPurchase(app)
    app = app or DG.app
    if app and app.data and Auth.loggedIn() and not app.data.debug and marked(app, Auth.userId()) then request(app, false, false) end
end

function DG.update(app, dt)
    if not app or not app.data or not Auth.loggedIn() or busy then return end
    if not synced then
        local okS, Sync = pcall(require, "online.sync")
        if not (okS and Sync.synced) then return end
        synced = true
    end
    local now = clock()
    if lastAt and now - lastAt < DG.RETRY then return end
    if app.data.debug then
        if not confirmedOn and not denied then request(app, true, true) end
    elseif marked(app, Auth.userId()) then
        request(app, false, true)
    end
end

-- Al cambiar de sesión se vuelve a alinear (otra cuenta tiene su propio estado en el servidor).
Auth.on(function(ev)
    if ev == "login" or ev == "logout" or ev == "expired" then
        denied, warned, confirmedOn, synced, busy, lastAt = false, false, false, false, false, nil
    end
end)

return DG
