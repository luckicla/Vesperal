-- Oro infinito del modo depuración (10 toques en la gema de Opciones > Perfil, app.data.debug).
--
-- Mientras está activo: el oro que se enseña es siempre «∞» (O.str), y el oro interno se mantiene en O.FORCED en cada fotograma
-- (main.lua) para que las comprobaciones de «¿me llega?» del cliente pasen y comprar no lo gaste. El oro verdadero de antes de
-- activarlo se guarda en app.data.oroAntes (sin sesión) y, con sesión, el servidor guarda el suyo (debug_gold_set, migración 0054;
-- online/debug_gold.lua). Al desactivar se vuelve exactamente a ese oro.
--
--   O.on()            ¿modo infinito activo?
--   O.str(n)          «∞» con el modo activo; si no, el número tal cual (texto)
--   O.enter(data)     guarda el oro de ahora y lo pone en O.FORCED
--   O.leave(data)     vuelve al oro de antes (nunca más que el guardado) y olvida el guardado
--   O.reset225(data)  una sola vez por perfil: el oro local pasa a 225 (marca data.oroReset225)
--
-- El símbolo es el carácter ∞ (U+221E): lo traen todas las fuentes del juego (fonts/*.ttf).
local O = {}
O.SYMBOL = "\226\136\158"   -- ∞
O.FORCED = 999999
O.RESET = 225

function O.on(app)
    app = app or _G.VESPERAL
    return app ~= nil and type(app.data) == "table" and app.data.debug == true
end

function O.str(n)
    if O.on() then return O.SYMBOL end
    return tostring(n)
end

function O.enter(data)
    data.oroAntes = math.max(0, math.floor(tonumber(data.oro) or 0))
    data.oro = O.FORCED
end

function O.leave(data)
    local antes = tonumber(data.oroAntes)
    if not antes then antes = O.RESET end          -- perfil con el modo activado por una versión vieja: nunca más que el reset
    data.oro = math.max(0, math.floor(antes))
    data.oroAntes = nil
end

function O.reset225(data)
    if type(data) ~= "table" or data.oroReset225 then return false end
    data.oroReset225 = true
    data.oro = O.RESET
    -- con el modo activo, «el oro de antes de activarlo» también pasa a 225 (si no, al desactivar volvería el oro viejo)
    if data.debug then data.oroAntes = O.RESET end
    return true
end

return O
