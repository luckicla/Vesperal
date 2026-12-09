-- Arnés de la partida rápida de los modos de grupo (servidor 0049): cooperativo, relevos y todos contra todos tienen su botón en el
-- menú Jugar (dentro del modo), usan la cola (scenes/ranked_queue.lua) con el contador de jugadores y, al emparejar, abren la escena del
-- modo con el estado de la sala. Cancelar sale de la cola; un fallo al abrir la sala enseña el error.
-- Uso: SRV=<repo del servidor> texlua t_partida_rapida.lua [shots]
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

local Modes = require("online.modes")
local MP = require("online.modepanel")
local function check(c, m) if not c then error("FALLO: " .. m, 2) end end

-- 1. el registro: los tres modos de grupo tienen partida rápida con la escena de cola; la fila de arriba sigue con duelo y ranked
for _, id in ipairs({"coop", "relay", "ffa"}) do
    local d = Modes.get(id)
    local has = false
    for _, e in ipairs(d.entries) do if e == "quick" then has = true end end
    check(has and d.queue == id and d.queueScene == "ranked_queue" and d.quickLabel and d.quickDesc, id .. ": entrada quick")
    check(Modes.hasScene("ranked_queue"), "escena de cola registrada")
end
local top = {}
for _, d in ipairs(MP.quickList()) do top[#top + 1] = d.id end
check(table.concat(top, ",") == "duel,ranked", "fila de arriba: " .. table.concat(top, ","))

-- 2. cada modo de grupo: cola -> contador -> emparejado -> escena del modo
local joins, polls, leaves, states = {}, 0, 0, 0
Api.queue_join = function(mode, rating, cb) joins[#joins + 1] = mode; cb(true, {status = "waiting", mode = mode, rating = 1000, waited_s = 0, window = 100, group = true, players = 1, min = 2, fill = 4}) end
Api.queue_leave = function(cb) leaves = leaves + 1; cb(true, {status = "idle"}) end
local MODE_SCENE = {coop = "coop", relay = "relay", ffa = "ffa"}
for _, id in ipairs({"coop", "relay", "ffa"}) do
    polls = 0
    Api.queue_poll = function(cb)
        polls = polls + 1
        if polls < 3 then cb(true, {status = "waiting", mode = id, group = true, players = 1 + polls, min = 2, fill = 4, waited_s = polls * 3})
        else cb(true, {status = "matched", mode = id, room_id = "room-" .. id, match_id = "match-" .. id}) end
    end
    Api.room_state = function(rid, cb)
        states = states + 1
        cb(true, {room = {id = rid, mode = id, status = "playing", code = "ABCDEF", rules = {}}, members = {}, match_id = "match-" .. id})
    end
    enter("online.scenes.ranked_queue", {mode = id, back = "menu"})
    frames(10)
    check(joins[#joins] == id, id .. ": queue_join con su modo")
    check(drew("Buscando jugadores"), id .. ": texto de la cola de grupo")
    for _ = 1, 12 do frames(30) if app.went then break end end
    check(app.went, id .. ": no abrió nada (errores: " .. table.concat(errors, "; ") .. ")")
    local name, args = app.went[1], app.went[2]
    check(name == Modes.sceneName(id), id .. ": escena " .. tostring(name) .. " (esperaba " .. tostring(Modes.sceneName(id)) .. ")")
    check(args.mode == id and args.match_id == "match-" .. id and args.room_id == "room-" .. id and args.room and args.room.id == "room-" .. id,
        id .. ": argumentos de la escena")
    shot("rq-grupo-" .. id)
end
check(states == 3, "una petición de sala por modo")

-- 3. cancelar: sale de la cola y vuelve al menú
polls = 0
Api.queue_poll = function(cb) cb(true, {status = "waiting", mode = "ffa", group = true, players = 2, min = 3, fill = 4, waited_s = 2}) end
enter("online.scenes.ranked_queue", {mode = "ffa", back = "menu"})
frames(20)
check(drew("En la cola: 1 de 4") or drew("En la cola: 2 de 4"), "contador de la cola")
local before = leaves
cur.keypressed(app, "escape")
frames(2)
check(leaves == before + 1 and app.went and app.went[1] == "menu", "cancelar sale de la cola")

-- 4. el servidor empareja pero la sala no se puede abrir: error visible y se puede volver
Api.queue_poll = function(cb) cb(true, {status = "matched", mode = "coop", room_id = "room-x", match_id = "match-x"}) end
Api.room_state = function(rid, cb) cb(false, nil, {code = "error", status = 500}) end
enter("online.scenes.ranked_queue", {mode = "coop", back = "menu"})
for _ = 1, 8 do frames(30) end
check(cur._state().phase == "error", "fallo al abrir la sala: error (fase " .. tostring(cur._state().phase) .. ")")
check(not app.went, "sin salto de escena tras el fallo")

-- 5. el duelo sigue como siempre: vuelve a abrir match_duel
Api.queue_join = function(mode, rating, cb) cb(true, {status = "matched", mode = mode, room_id = "r-d", match_id = "m-d"}) end
enter("online.scenes.ranked_queue", {mode = "duel", back = "menu"})
for _ = 1, 8 do frames(30) if app.went then break end end
check(app.went and app.went[1] == "match_duel" and app.went[2].match_id == "m-d", "duelo: abre match_duel")

assert(#errors == 0, table.concat(errors, "\n"))
print("OK t_partida_rapida")
