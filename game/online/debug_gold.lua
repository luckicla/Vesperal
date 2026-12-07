-- Oro del modo depuración con sesión online (cuentas de desarrollo).
--
-- Sin sesión, el modo depuración (10 toques en la gema de Opciones > Perfil) pone el oro local a 999999 cada fotograma
-- (main.lua), como siempre. Con sesión el oro es del servidor (wallets.gold): falsearlo en local solo hacía que las compras
-- fallaran con «No tienes oro suficiente». Así que con sesión main.lua ya no lo toca y este módulo le pide al servidor que lo
-- rellene (RPC debug_refill_gold, migración 0030 de vesperal-online). El servidor solo lo hace para las cuentas de desarrollo;
-- a las demás les responde not_allowed y se avisa una vez.
--
--   DG.active(app)          ¿modo depuración con sesión?
--   DG.refill(app, why)     pide el relleno (why = "toggle" | "boot" | "shop" | "buy"); el número que se ve es el del servidor
--   DG.afterPurchase(app)   tras una compra: rellena si el oro ha bajado de DG.LOW
--   DG.update(app, dt)      (online/init.lua) un relleno al terminar la primera sincronización de la sesión
local Auth = require("online.auth")
local Api = require("online.api")

local DG = {}
DG.TOP = 999999
DG.LOW = 990000          -- umbral: por debajo de esto, la siguiente compra pide otro relleno
DG.GAP = 2               -- segundos mínimos entre dos peticiones (salvo al activar el modo)

local busy, denied, warned, bootDone, lastAt = false, false, false, false, nil

local function clock() return (love and love.timer and love.timer.getTime and love.timer.getTime()) or os.clock() end

function DG.active(app)
    app = app or DG.app
    return app ~= nil and app.data ~= nil and app.data.debug == true and Auth.loggedIn()
end

-- ¿La cuenta no es de desarrollo? (ya respondió not_allowed en esta sesión)
function DG.denied() return denied end

local function isNotAllowed(err)
    local s = ((err and err.code or "") .. " " .. (err and err.message or "")):lower()
    return s:find("not_allowed", 1, true) ~= nil
end

function DG.refill(app, why)
    app = app or DG.app
    DG.app = app
    if not DG.active(app) or denied or busy then return false end
    if not Api.available() then return false end
    local now = clock()
    if why ~= "toggle" and lastAt and now - lastAt < DG.GAP then return false end
    busy, lastAt = true, now
    Api.debug_refill_gold(function(ok, data, err)
        busy = false
        if ok then
            if type(data) == "table" and data.gold == nil and type(data[1]) == "table" then data = data[1] end
            local g = type(data) == "table" and tonumber(data.gold) or nil
            if g and g == g and app.data then
                app.data.oro = math.max(0, math.floor(g))
                pcall(function() app:save() end)
            end
            return
        end
        if isNotAllowed(err) then
            denied = true
            if not warned then
                warned = true
                pcall(function() app:notify("El oro infinito solo funciona en cuentas de desarrollo", require("ui.theme").red) end)
            end
        end
        -- otros errores (sin conexión...): se reintenta en la próxima ocasión (tienda, compra, activar)
    end)
    return true
end

function DG.afterPurchase(app)
    app = app or DG.app
    if DG.active(app) and (tonumber(app.data.oro) or 0) < DG.LOW then DG.refill(app, "buy") end
end

function DG.update(app, dt)
    if bootDone or not DG.active(app) then return end
    local okS, Sync = pcall(require, "online.sync")
    if okS and Sync.synced then bootDone = true; DG.refill(app, "boot") end
end

-- Al cambiar de sesión se vuelve a preguntar (otra cuenta puede ser de desarrollo).
Auth.on(function(ev)
    if ev == "login" or ev == "logout" or ev == "expired" then
        denied, warned, bootDone, busy, lastAt = false, false, false, false, nil
    end
end)

return DG
