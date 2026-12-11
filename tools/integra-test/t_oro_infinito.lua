-- Oro infinito del modo depuración (ui/oro.lua, online/debug_gold.lua) y reset del oro local a 225:
--   * activar guarda el oro de antes; el oro interno queda alto y las pantallas enseñan «∞» (menú, Bazar, estadísticas);
--   * comprar no lo gasta; desactivar vuelve EXACTAMENTE al oro de antes (nunca más), también si el perfil venía de una versión vieja;
--   * reset a 225: una sola vez por perfil (marca oroReset225), también con el modo activo (el oro de «antes» pasa a 225);
--   * con sesión, el cliente solo pide activar/desactivar al servidor (nunca manda un saldo) y usa el oro que éste devuelve;
--     not_allowed apaga el modo y deja el oro de antes.
-- Uso: texlua t_oro_infinito.lua   (desde tools/integra-test)
dofile("./lovestub.lua")
dofile("./rec.lua")
math.randomseed(3)
local app = dofile("./appstub.lua")
REC.patch()
local O = require("ui.oro")
local errors = {}
local function check(cond, what) if not cond then errors[#errors + 1] = what; print("FALLO: " .. what) end end
local d = app.data

-- 1. ciclo básico (sin sesión)
d.oro, d.debug = 640, nil
d.debug = true; O.enter(d)
check(d.oroAntes == 640 and d.oro == O.FORCED, "activar guarda el oro y lo pone alto")
check(O.on() and O.str(d.oro) == "\226\136\158", "con el modo activo se enseña ∞")
d.oro = d.oro - 5000   -- una compra (el fotograma de main.lua lo vuelve a subir)
d.oro = O.FORCED
d.debug = false; O.leave(d)
check(d.oro == 640 and d.oroAntes == nil, "desactivar vuelve exactamente a 640")
check(not O.on() and O.str(640) == "640", "sin el modo se ve el número")
-- activar dos veces seguidas desde el estado real nunca guarda el valor infinito
d.debug = true; O.enter(d); local first = d.oroAntes
d.debug = false; O.leave(d); d.debug = true; O.enter(d)
check(first == 640 and d.oroAntes == 640, "activar de nuevo guarda el real, no el infinito")
d.debug = false; O.leave(d)
-- perfil viejo con el modo activo y sin oro de antes: nunca más de 225
d.debug, d.oro, d.oroAntes = true, O.FORCED, nil
d.debug = false; O.leave(d)
check(d.oro == 225, "sin oro guardado, al desactivar queda 225 como mucho")

-- 2. reset a 225, una sola vez
d.oro, d.debug, d.oroReset225 = 9000, nil, nil
check(O.reset225(d) == true and d.oro == 225 and d.oroReset225 == true, "el reset pone 225")
d.oro = 777
check(O.reset225(d) == false and d.oro == 777, "el reset no se repite")
d.oro, d.oroReset225, d.debug, d.oroAntes = O.FORCED, nil, true, 123456
O.reset225(d)
check(d.oroAntes == 225, "con el modo activo, el oro de antes pasa a 225")
d.debug = false; O.leave(d)
check(d.oro == 225, "... y al desactivar quedan 225, no el oro viejo")

-- 3. pantallas: el oro se ve como ∞ (menú, Bazar, estadísticas)
local function texts()
    local out = {}
    for _, e in ipairs(REC.log) do if e.op == "text" then out[#out + 1] = e.s end end
    return table.concat(out, "\n")
end
local INF = O.SYMBOL
local Lang = require("idioma"); pcall(Lang.set, "es")
local function drawScene(modname)
    local S = require(modname)
    app.sceneName = modname:match("[^.]+$")
    app.scene = S
    app.hits = {}
    REC.reset()
    if S.enter then pcall(S.enter, app, {}) end
    local ok, err = xpcall(S.draw, debug.traceback, app)
    if not ok then errors[#errors + 1] = modname .. ": " .. tostring(err); print(err) end
    return texts()
end
d.oro, d.debug = 640, true; O.enter(d)
for _, m in ipairs({"scenes.menu", "scenes.bazaar", "scenes.stats"}) do
    d.oro = O.FORCED
    local t = drawScene(m)
    check(t:find(INF, 1, true) ~= nil, m .. ": se ve ∞")
    check(not t:find("999999", 1, true), m .. ": no se ve 999999")
end
d.debug = false; O.leave(d)
for _, m in ipairs({"scenes.menu", "scenes.bazaar"}) do
    local t = drawScene(m)
    check(t:find("640 oro", 1, true) ~= nil, m .. ": sin el modo se ve 640 oro")
    check(not t:find(INF, 1, true), m .. ": sin el modo no hay ∞")
end
-- el texto traducido también lleva el ∞
pcall(Lang.set, "en")
check(Lang.tr(INF .. " oro") == INF .. " gold", "en inglés: «∞ gold»")
pcall(Lang.set, "es")

-- 4. con sesión: solo se pide activar/desactivar; el oro definitivo lo manda el servidor
local LOGGED, UID = true, "u-1"
package.loaded["online.auth"] = {userId = function() return UID end, loggedIn = function() return LOGGED end, username = function() return "aria" end,
    on = function() end, setProfile = function() end, verifying = function() return false end, profile = function() return {username = "aria"} end}
package.loaded["online.net"] = {reachable = true, available = function() return true end, update = function() end}
package.loaded["online.config"] = {ok = function() return true end}
local calls, reply = {}, nil
package.loaded["online.api"] = setmetatable({available = function() return true end,
    debug_gold_set = function(on, cb) calls[#calls + 1] = on; cb(reply.ok, reply.data, reply.err) end}, {__index = function() return function() end end})
package.loaded["online.sync"] = {state = "ok", synced = true, pullSoon = function() end}
package.loaded["online.debug_gold"] = nil
local DG = require("online.debug_gold")
local function resetState() package.loaded["online.debug_gold"] = nil; DG = require("online.debug_gold"); calls = {} end

resetState()
d.oro, d.debug, d.debugSrv, d.oroAntes = 400, true, nil, nil; O.enter(d)
reply = {ok = true, data = {active = true, gold = 400}}
DG.toggle(app, true)
check(calls[1] == true and d.debugSrv and d.debugSrv[UID] == true, "activar: pide true y se acuerda (marca por cuenta)")
check(d.oro == O.FORCED, "activar online: el oro interno sigue alto, el saldo no se toca")
-- desactivar: el oro es el que devuelve el servidor
d.debug = false; O.leave(d)
reply = {ok = true, data = {active = false, gold = 380}}
DG.toggle(app, false)
check(calls[2] == false and d.oro == 380 and d.debugSrv == nil, "desactivar: oro = el del servidor (380) y se borra la marca")
-- desactivar sin red: la marca queda y se reintenta (update) hasta que responde
d.debug, d.oro = true, 400; O.enter(d); DG.toggle(app, true)
d.debug = false; O.leave(d)
reply = {ok = false, err = {status = 0}}
DG.toggle(app, false)
check(d.debugSrv and d.debugSrv[UID] == true and d.oro == 400, "sin red: queda pendiente con el oro local de antes")
reply = {ok = true, data = {active = false, gold = 390}}
local now = 100
love.timer.getTime = function() now = now + 20; return now end
DG.update(app, .1)
check(d.debugSrv == nil and d.oro == 390, "reintento: se desactiva y se toma el oro del servidor")
-- not_allowed al activar: el modo se apaga y vuelve el oro de antes
resetState()
d.oro, d.debug, d.debugSrv = 300, true, nil; O.enter(d)
reply = {ok = false, err = {code = "not_allowed", message = "not_allowed"}}
DG.toggle(app, true)
check(d.debug == false and d.oro == 300 and d.oroAntes == nil, "not_allowed: modo apagado y oro de antes")
-- sin cuenta de desarrollo no hay llamadas si el modo está apagado y no hay marca
resetState()
d.debug, d.debugSrv = false, nil
reply = {ok = true, data = {}}
DG.update(app, .1); DG.afterPurchase(app)
check(#calls == 0, "modo apagado y sin marca: ninguna llamada al servidor")

if #errors == 0 then print("ORO INFINITO OK") else print("ORO INFINITO: " .. #errors .. " fallos"); os.exit(1) end
