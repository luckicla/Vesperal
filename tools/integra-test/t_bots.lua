-- Arnés del rival automático de la cola (bots, migración 0027 del servidor): la cola empareja con un bot, el duelo lo
-- muestra como a un rival normal (nombre y retrato del juego que manda el servidor en `avatar_art`), el bot juega de
-- verdad con el motor del servidor (headless.lua: H.bot_act) y el resultado avisa de que no cambia la puntuación.
-- También: un `avatar_art` que no es un retrato del juego se ignora (retrato por defecto).
-- Uso: SRV=<repo del servidor> texlua t_bots.lua [shots]
dofile("./lovestub.lua")
dofile("./rec.lua")
math.randomseed(11)
local app = dofile("./appstub.lua")
REC.patch()
local FS = dofile("./fakeserver.lua")
local ME = FS.ME
local Lang = require("idioma")
pcall(Lang.set, "es")
app.data.options.language = "es"
package.loaded["online.auth"] = {userId = function() return ME end, loggedIn = function() return true end, username = function() return "aria" end,
    on = function() end, setProfile = function() end, verifying = function() return false end, profile = function() return {username = "aria"} end,
    email = function() return "aria@correo.es" end, noEmail = function() return false end, source = function() return "launcher" end, signOut = function() end}
package.loaded["online.net"] = {reachable = true, available = function() return true end, update = function() end}
package.loaded["online.config"] = {ok = function() return true end}
package.loaded["online.sync"] = {state = "ok", synced = true, pullSoon = function() end, update = function() end}
package.loaded["online.api"] = FS.api()
local Api = package.loaded["online.api"]
local On = require("online")
app.scenes = {}
On.registerScenes(app.scenes)
assert(#On.errors == 0, "escenas online sin cargar")
local shots = arg[1] == "shots"
local errors = {}
local cur, curName
function app:go(name, args) self.went = {name, args} end
local function enter(modname, args, sceneName)
    cur, curName = require(modname), sceneName or modname
    app.sceneName = sceneName or modname:match("[^.]+$")
    app.scene = cur
    app.went = nil
    local ok, err = pcall(cur.enter, app, args)
    if not ok then errors[#errors + 1] = curName .. ".enter: " .. tostring(err) end
end
local function frames(n)
    for _ = 1, n do
        app.t = app.t + 1/30; CLOCK = app.t; app.dt = 1/30
        app.mx, app.my = 640, 360
        FS.now = FS.now + 1/30
        for _, m in pairs(FS.matches) do FS.bots(m) end
        if cur.update then local ok, err = pcall(cur.update, app, 1/30); if not ok then errors[#errors + 1] = curName .. ".update: " .. tostring(err) end end
        REC.reset(); app.hits = {}
        local ok, err = xpcall(cur.draw, debug.traceback, app)
        if not ok then errors[#errors + 1] = curName .. ".draw: " .. tostring(err) end
        if app.modal then pcall(app.modal.draw, app) end
    end
end
local function shot(name)
    if not shots then return end
    REC.reset(); app.hits = {}
    pcall(cur.draw, app)
    REC.dump("./" .. name .. ".log")
    os.execute("GAME=../../game python3 ./render.py ./" .. name .. ".log /tmp/" .. name .. ".png")
    print("captura /tmp/" .. name .. ".png")
end
local function drew(text)
    for _, op in ipairs(REC.log or {}) do
        for _, v in pairs(op) do if type(v) == "string" and v:find(text, 1, true) then return true end end
    end
    return false
end

local MU = require("online.match_ui")
-- retratos: solo los del juego
assert(MU.artAvatar("art/retratos/hada.png") == "art/retratos/hada.png", "retrato del juego")
assert(MU.artAvatar("art/retratos/no_existe.png") == nil, "retrato inexistente")
assert(MU.artAvatar("../perfil.png") == nil and MU.artAvatar("art/ui/logo_online.png") == nil and MU.artAvatar(5) == nil, "rutas ajenas")
assert(MU.avatarPath("u-x", nil, "art/retratos/fenix.png") == "art/retratos/fenix.png", "avatarPath con retrato")
assert(MU.avatarPath("u-x", nil, "art/retratos/zzz.png") == nil, "avatarPath con retrato inválido: sin foto")

-- 1. la cola encuentra «rival» (el servidor emparejó con un bot: para el cliente es igual que con una persona)
local BOT = {user_id = "u-bot", name = "Aldara_93", username = "aldara_93", avatar = "art/retratos/hada.png", rating = 1234,
    level = 3, wins = 40, losses = 31}
local polls = 0
Api.queue_join = function(mode, rating, cb) cb(true, {status = "waiting", mode = mode, rating = 1210, waited_s = 0, window = 100}) end
Api.queue_poll = function(cb)
    polls = polls + 1
    if polls < 3 then cb(true, {status = "waiting", mode = "ranked", rating = 1210, waited_s = polls * 10, window = 300})
    else cb(true, {status = "matched", mode = "ranked", room_id = "room-bot", match_id = "m-bot"}) end
end
Api.queue_leave = function(cb) cb(true, {status = "idle"}) end
local mB = FS.newMatch("m-bot", "ranked", {ME, "u-bot"}, {turn_seconds = 60, best_of = 1}, BOT)
assert(mB.state.specs.e.bot and mB.state.specs.e.deck ~= "auto", "baraja del bot resuelta por el motor")
enter("online.scenes.ranked_queue", {mode = "ranked", back = "menu"})
frames(30 * 12)
shot("bots-cola")
assert(app.went and (app.went[1] == "match_duel" or app.went[1] == "duel"), "la cola abre el duelo (" .. tostring(app.went and app.went[1]) .. ")")
local qargs = app.went[2]
assert(qargs.match_id == "m-bot", "con la partida del bot")

-- 2. duelo contra el bot: nombre y retrato del personaje; el bot juega
enter("online.scenes.match_duel", {match_id = "m-bot", room_id = "room-bot", mode = "ranked", back = "menu"}, "match_duel")
frames(120)
local MD = require("online.scenes.match_duel")
local stt = MD._state()
assert(stt.foe and stt.foe.name == "Aldara_93", "nombre del bot en la mesa (" .. tostring(stt.foe and stt.foe.name) .. ")")
assert(stt.foe.portrait == "art/retratos/hada.png", "retrato del bot (" .. tostring(stt.foe.portrait) .. ")")
assert(stt.foe.title:find("1234"), "puntuación del personaje (" .. tostring(stt.foe.title) .. ")")
shot("bots-duelo")
local botPlays, seen = 0, {}
for step = 1, 60 do
    if mB.finished then break end
    local v = stt.mc and stt.mc.view
    if mB.turn == ME and MD.idle() and not stt.acting then
        local o = v and v.options or {}
        local played = false
        if o.react then MD._driver.pass(); played = true end
        for _, h in ipairs(o.hand or {}) do
            if not played and h.playable and h.targets[1] and step % 3 ~= 0 then
                local t = h.targets[1]
                MD._driver.play(h.index, (not t.none) and t or nil); played = true
            end
        end
        if not played then MD._driver.endTurn() end
    end
    frames(45)
end
for _, ev in ipairs(mB.events) do
    if ev.kind == "card_play" or ev.kind == "play" or ev.kind == "summon" or ev.kind == "poker_play" then
        if (ev.data and (ev.data.side == "e")) then botPlays = botPlays + 1 end
    end
    seen[ev.kind] = true
end
assert(botPlays > 0, "el bot ha jugado cartas o bazas")
-- si aún no ha terminado, el jugador se rinde
if not mB.finished then
    local J = require("json")
    FS.commit(mB, J.decode(mB.H.act(J.encode(mB.state), ME, J.encode({type = "surrender"}))))
end
frames(240)
assert(app.went and app.went[1] == "match_result", "termina en match_result (" .. tostring(app.went and app.went[1]) .. ")")
assert(app.went[2].result and app.went[2].result.vs_bot == true, "resultado con vs_bot")

-- 3. resultado: el rival con su nombre y retrato, y el aviso de que no cambia la puntuación
enter("online.scenes.match_result", app.went[2])
frames(150)
assert(drew("Rival automático"), "aviso de rival automático en el resultado")
assert(drew("Aldara_93"), "nombre del bot en el resultado")
shot("bots-resultado")

print(string.format("bots: jugadas del bot %d, errores=%d", botPlays, #errors))
local s = {}
for _, e in ipairs(errors) do if not s[e] then s[e] = true; print("  " .. e) end end
assert(#errors == 0, "hay errores en las escenas")
print("BOTS OK")
