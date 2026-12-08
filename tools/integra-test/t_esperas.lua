-- Arnés de escenas de la integración: menú online -> sala -> duelo -> resultado, cooperativo, todos contra todos,
-- tienda, amigos/perfil/clasificación y el panel de amigos superpuesto (Shift derecho) sobre combate, mapa, bazar y
-- menú, con el servidor falso (fakeserver.lua: motores Lua reales del servidor). Falla si alguna escena da error.
-- Uso: SRV=<repo del servidor> texlua t_scenes.lua [shots]
dofile("./lovestub.lua")
dofile("./rec.lua")
math.randomseed(5)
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
Api.get_shop = function(cb) cb(true, dofile("./shopdata.lua")) end
Api.get_cosmetics = function(ids, cb) cb(true, {[ME] = {frame = "frame:brasas"}}) end

local On = require("online")
app.scenes = {}
On.registerScenes(app.scenes)
for _, e in ipairs(On.errors) do print("error al registrar escena: " .. e) end
assert(#On.errors == 0, "escenas online sin cargar")
local shots = arg[1] == "shots"
local errors = {}
local SCN = {}
local function scene(name)
    if not SCN[name] then SCN[name] = require(name) end
    return SCN[name]
end
local cur, curName
app.went = nil
function app:go(name, args) self.went = {name, args} end
local function enter(modname, args, sceneName)
    cur, curName = scene(modname), sceneName or modname
    app.sceneName = sceneName or modname:match("[^.]+$")
    app.scene = cur
    app.went = nil
    local ok, err = pcall(cur.enter, app, args)
    if not ok then errors[#errors + 1] = curName .. ".enter: " .. tostring(err) end
end
local Ov = require("online.overlay")
Ov.install(app)
local function frames(n, mx, my)
    for _ = 1, n do
        app.t = app.t + 1/30; CLOCK = app.t; app.dt = 1/30
        app.mx, app.my = mx or app.mx or 640, my or app.my or 360
        FS.now = FS.now + 1/30
        for _, m in pairs(FS.matches) do FS.bots(m) end
        if cur.update then local ok, err = pcall(cur.update, app, 1/30); if not ok then errors[#errors + 1] = curName .. ".update: " .. tostring(err) end end
        pcall(Ov.update, app, 1/30)
        REC.reset(); app.hits = {}; app.blockHover = Ov.blocks()
        local ok, err = xpcall(cur.draw, debug.traceback, app)
        if not ok then errors[#errors + 1] = curName .. ".draw: " .. tostring(err) end
        local ok2, err2 = pcall(app.onlineDraw, app)
        if not ok2 then errors[#errors + 1] = "overlay.draw: " .. tostring(err2) end
        if app.modal then pcall(app.modal.draw, app) end
    end
end

local function shot(name)
    if not shots then return end
    REC.reset(); app.hits = {}; app.blockHover = Ov.blocks()
    pcall(cur.draw, app); pcall(app.onlineDraw, app)
    if app.modal then pcall(app.modal.draw, app) end
    REC.dump("./" .. name .. ".log")
    os.execute("GAME=../../game python3 ./render.py ./" .. name .. ".log /tmp/" .. name .. ".png")
    print("captura /tmp/" .. name .. ".png")
end
local function hits() return app.hits end
local function click(label)
    for i = #app.hits, 1, -1 do local h = app.hits[i]; if h.id == label or h.label == label then h.fn(); return true end end
    return false
end

-- Pantallas de espera (waitscreen): capturas de todas.
local function drawOnly(n)
    for _ = 1, n do
        app.t = app.t + 1/30; CLOCK = app.t
        REC.reset(); app.hits = {}; app.blockHover = Ov.blocks()
        local ok, err = xpcall(cur.draw, debug.traceback, app)
        if not ok then errors[#errors + 1] = curName .. ".draw: " .. tostring(err) end
    end
end
local W = require("online.waitscreen")
FS.WIRE = true
-- «Cancelar» común (W.block onCancel): está en pantalla con su id; Escape lo pulsa; si ya hay partida, pide confirmación
-- («Seguir esperando» no sale, «Abandonar» sí) y si no, sale directamente.
local function hasHit(id) for _, h in ipairs(app.hits) do if h.id == id then return h end end end
local function modalHits()
    app.hits = {}
    if app.modal then app.modal.draw(app) end
end
local function checkCancel(id, confirm, what)
    local h = hasHit(id)
    if not h then errors[#errors + 1] = what .. ": sin botón Cancelar (" .. id .. ")"; return end
    if h.w < 200 or h.h < 50 then errors[#errors + 1] = what .. ": el Cancelar es pequeño" end
    app.went, app.modal = nil, nil
    cur.keypressed(app, "escape")
    if confirm then
        if not app.modal then errors[#errors + 1] = what .. ": Escape no pide confirmación"; return end
        modalHits()
        click("ws_conf_no")
        if app.modal or app.went then errors[#errors + 1] = what .. ": «Seguir esperando» no se queda" end
        drawOnly(2)
        click(id)
        if not app.modal then errors[#errors + 1] = what .. ": Cancelar no pide confirmación"; return end
        modalHits()
        click("ws_conf_yes")
        for _ = 1, 150 do if app.went then break end; app.t = app.t + 1/30; pcall(cur.update, app, 1/30) end
    end
    if not app.went then errors[#errors + 1] = what .. ": Cancelar no sale de la espera" end
    app.went, app.modal = nil, nil
end
-- 1/2. cola
for _, m in ipairs({"ranked", "duel"}) do
    enter("online.scenes.ranked_queue", {mode = m, back = "menu"})
    scene("online.scenes.ranked_queue")._state().phase = "waiting"
    drawOnly(95); shot("espera-cola-" .. m)
    local calls0 = #FS.calls
    checkCancel("rq_cancel", false, "cola " .. m)
end
-- 3. duelo: preparando
FS.newMatch("m-duel", "duel", {ME, "u-b"}, {best_of = 1})
enter("online.scenes.match_duel", {match_id = "m-duel", room_id = "room-1", mode = "duel", back = "menu"}, "match_duel")
scene("online.scenes.match_duel")._state().ready = false
drawOnly(100); shot("espera-duelo")
checkCancel("md_cancel", true, "duelo")
-- 4. cooperativo
FS.newMatch("m-coop", "coop", {ME, "u-b"}, {acts = 1, difficulty = "Normal", turn_seconds = 90})
enter("online.scenes.coop_game", {match_id = "m-coop", room_id = "room-c", members = {FS.member(ME, 1), FS.member("u-b", 2)}, back = "menu"}, "coop_game")
scene("online.scenes.coop_game").view = nil
drawOnly(100); shot("espera-coop")
checkCancel("cp_leave", true, "cooperativo")
-- 5. ffa
FS.newMatch("m-ffa", "ffa", {ME, "u-b", "u-c"}, {guard_pct = 40, bounty = true, target = "free"})
enter("online.scenes.ffa", {match_id = "m-ffa", room_id = "room-f", members = {FS.member(ME, 1), FS.member("u-b", 2), FS.member("u-c", 3)}, back = "menu"}, "ffa")
drawOnly(100); shot("espera-ffa")
checkCancel("ffa_cancel", true, "todos contra todos")
-- 6. relevos
enter("online.scenes.relay", {client = {match_id = "m-rel", version = 1, viewSeq = 0, events = {}, fails = 0}, members = {FS.member(ME, 1), FS.member("u-b", 2)}, room = {id = "r", bet = 0}, match_id = "m-rel", room_id = "r", back = "menu"}, "relay")
drawOnly(100); shot("espera-relevos")
checkCancel("rl_cancel", true, "relevos")
-- 7. salas: anfitrión esperando listos / invitado esperando al anfitrión
for _, c in ipairs({{"duel", true}, {"coop", false}}) do
    local mem2 = FS.member("u-b", 2); mem2.ready = not c[2]
    local memMe = FS.member(ME, 1); memMe.ready = not c[2]
    FS.room = {room = {id = "room-1", code = "QWERTY", mode = c[1], host = c[2] and ME or "u-b", rules = {best_of = 3, turn_seconds = 90}, bet = 0, status = "lobby", max_players = 2},
        members = {memMe, mem2}, escrow_total = 0}
    if not c[2] then memMe.ready = true; memMe.is_host = false; mem2.is_host = true; mem2.ready = true end
    if c[2] then memMe.is_host = true; mem2.is_host = false; mem2.ready = false end
    enter("online.scenes.lobby", {state = FS.room, back = "menu"})
    drawOnly(95); shot("espera-sala-" .. (c[2] and "anfitrion" or "invitado"))
    local h = hasHit("lb_leave")
    if not h then errors[#errors + 1] = "sala: sin botón de salir" end
end
-- confirmación común (para la captura)
enter("online.scenes.match_duel", {match_id = "m-duel", room_id = "room-1", mode = "duel", back = "menu"}, "match_duel")
scene("online.scenes.match_duel")._state().ready = false
drawOnly(10)
click("md_cancel")
drawOnly(5); shot("espera-confirmar")
app.modal = nil
print("esperas: errores=" .. #errors)
for _, e in ipairs(errors) do print(e) end
print(#errors == 0 and "ESPERAS OK" or "ESPERAS FALLO")
