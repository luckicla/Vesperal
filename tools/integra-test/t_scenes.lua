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

-- 1. Menú de Vesperal Online (el del juego con su columna online)
app.mode = "online"
enter("scenes.menu", {}, "menu")
frames(40)
shot("integra-menu")
-- JUGAR despliega el selector; torneos y ranked van a sus escenas
local MP = require("online.modepanel")
MP.toggle(app); frames(20)
assert(click("mm_tournament"), "botón de torneos en el selector")
assert(app.went and app.went[1] == "tournament", "torneos: el menú debe ir a la escena tournament (" .. tostring(app.went and app.went[1]) .. ")")
app.went = nil
assert(click("mm_ranked"), "botón de ranked en el selector"); frames(20)
assert(click("mp_queue"), "ranked: botón Buscar rival")
assert(app.went and app.went[1] == "ranked_queue", "ranked: debe ir a ranked_queue (" .. tostring(app.went and app.went[1]) .. ")")
MP.reset(app)

-- 2. Sala previa (duelo, dos jugadores)
FS.room = {room = {id = "room-1", code = "QWERTY", mode = "duel", host = ME, rules = {best_of = 3, turn_seconds = 90}, bet = 50, status = "lobby", max_players = 2},
    members = {FS.member(ME, 1), FS.member("u-b", 2)}, escrow_total = 0}
enter("online.scenes.lobby", {state = FS.room, back = "menu"})
frames(40)
shot("integra-sala")

-- 3. Duelo online (match_duel = combat.lua con conductor) contra el motor real
local mD = FS.newMatch("m-duel", "duel", {ME, "u-b"}, {best_of = 1})
enter("online.scenes.match_duel", {match_id = "m-duel", room_id = "room-1", mode = "duel", back = "menu"}, "match_duel")
frames(150)
local MD = scene("online.scenes.match_duel")
for step = 1, 40 do
    if mD.finished then break end
    local v = MD._state().mc and MD._state().mc.view
    if mD.turn == ME and MD.idle() and not MD._state().acting then
        local o = v and v.options or {}
        local played = false
        if o.react then MD._driver.pass(); played = true end
        for _, h in ipairs(o.hand or {}) do
            if not played and h.playable and h.targets[1] and step % 4 ~= 0 then
                local t = h.targets[1]
                MD._driver.play(h.index, (not t.none) and t or nil); played = true
            end
        end
        if not played then MD._driver.endTurn() end
    end
    frames(45)
    if step == 6 then shot("integra-duelo") end
end
frames(30)
if shots then
    -- combate offline y duelo online lado a lado (mismo dibujado: scenes/combat.lua)
    os.execute("python3 -c \"from PIL import Image; a=Image.open('/tmp/integra-offline.png'); b=Image.open('/tmp/integra-duelo.png'); " ..
        "c=Image.new('RGB',(2560+20,720),(0,0,0)); c.paste(a,(0,0)); c.paste(b,(1300,0)); c.save('/tmp/integra-offline-vs-duelo.png')\" 2>/dev/null")
end
-- abandono del duelo: el rival se rinde -> resultado
local J = require("json")
local r = J.decode(mD.H.act(J.encode(mD.state), "u-b", J.encode({type = "surrender"})))
FS.commit(mD, r)
frames(200)
local went = app.went
assert(went and went[1] == "match_result", "el duelo debe terminar en match_result (" .. tostring(went and went[1]) .. ")")
enter("online.scenes.match_result", went[2])
frames(120)
shot("integra-resultado")

-- 4. Cooperativo de 2 (motor real): mapa y combate. Las respuestas viajan como TEXTO JSON del motor (FS.WIRE): claves
-- "#n" en carriles con huecos, [] vacías... igual que con el servidor real.
FS.WIRE = true
local mC = FS.newMatch("m-coop", "coop", {ME, "u-b"}, {acts = 1, difficulty = "Normal", turn_seconds = 90})
enter("online.scenes.coop_game", {match_id = "m-coop", room_id = "room-c", members = {FS.member(ME, 1), FS.member("u-b", 2)}, back = "menu"}, "coop_game")
frames(60)
shot("integra-coop-mapa")
local CG = scene("online.scenes.coop_game")
local cv = CG.client and CG.client.view
if cv and cv.map and cv.map.reachable then
    CG.client:act({type = "vote", row = cv.map.reachable[1]})
end
frames(150)
shot("integra-coop")
do
    -- la mano propia se dibuja en coordenadas visibles
    local Fight = require("online.coop_fight")
    local v = CG.view
    assert(v and v.phase == "fight" and CG.f, "el cooperativo debe llegar al combate (" .. tostring(v and v.phase) .. ")")
    local hand = v.fight.tables[ME].p.hand
    assert(#hand > 0, "coop: la mano propia llega del servidor")
    for _, inst in ipairs(hand) do
        local hv = CG.f.hv[inst.uid]
        assert(hv and hv.x > 200 and hv.x < 960 and hv.y > 500 and hv.y < 700 and hv.s > .8, "coop: carta de la mano fuera de la pantalla")
    end
    -- también mirando la mesa de un compañero
    CG.focus = "u-b"; frames(10)
    for _, inst in ipairs(hand) do assert(CG.f.hv[inst.uid] and CG.f.hv[inst.uid].y < 700, "coop: la mano propia se ve mirando a un compañero") end
    CG.focus = ME; frames(5)
    -- el mazo y las usadas se pueden abrir (cartas por robar sin revelar el orden)
    local tb = CG.view.fight.tables[ME]
    assert(type(tb.p.deck) == "table" and #tb.p.deck == tb.p.deckCount, "coop: la vista trae tu mazo")
    assert(click("pile_deck") and app.modal, "coop: el mazo se abre al pulsarlo"); app.modal = nil
    -- arrastrar una criatura de la mano a un carril libre la juega
    local o = CG.view.fight.options
    local pick
    for _, h in ipairs(o.hand) do
        for _, t in ipairs(h.targets) do if not pick and t.lane and not t.side then pick = {h = h, t = t} end end
    end
    assert(pick, "coop: hay una criatura jugable para arrastrar")
    local lay = CG.f.hv[pick.h.uid]
    local L = ({336, 500, 664, 828})[pick.t.lane]
    love.mouse.isDown = function() return true end
    frames(2, lay.x, lay.y)
    assert(Fight.mousepressed(CG, app, lay.x, lay.y, 1), "coop: pulsar una carta de la mano")
    frames(4, (lay.x + L) / 2, 470)
    assert(CG.f.drag, "coop: mover con el botón pulsado arrastra la carta")
    frames(4, L, 399)
    love.mouse.isDown = function() return false end
    assert(Fight.mousereleased(CG, app, L, 399, 1), "coop: soltar la carta")
    frames(60)
    local u = CG.view.fight.tables[ME].p.lanes[pick.t.lane]
    assert(u and u.uid, "coop: soltar sobre un carril libre juega la criatura (carril " .. pick.t.lane .. ")")
    -- soltar fuera de un objetivo la devuelve a la mano
    local o2 = CG.view.fight.options
    local h2 = o2 and o2.hand[1]
    if h2 then
        local n0 = #CG.view.fight.tables[ME].p.hand
        local hv2 = CG.f.hv[h2.uid]
        love.mouse.isDown = function() return true end
        Fight.mousepressed(CG, app, hv2.x, hv2.y, 1)
        frames(4, 700, 90)
        love.mouse.isDown = function() return false end
        Fight.mousereleased(CG, app, 700, 90, 1)
        frames(20)
        assert(#CG.view.fight.tables[ME].p.hand == n0 and not CG.f.drag, "coop: soltar fuera devuelve la carta a la mano")
    end
    shot("integra-coop-arrastre")
end
FS.WIRE = false

-- 5. Todos contra todos de 3
local mF = FS.newMatch("m-ffa", "ffa", {ME, "u-b", "u-c"}, {guard_pct = 40, bounty = true, target = "free"})
enter("online.scenes.ffa", {match_id = "m-ffa", room_id = "room-f", members = {FS.member(ME, 1), FS.member("u-b", 2), FS.member("u-c", 3)}, back = "menu"}, "ffa")
frames(120)
shot("integra-ffa")

-- 6. Tienda, amigos, perfil y clasificación
enter("online.scenes.shop", {back = "menu"}, "online_shop")
frames(60)
shot("integra-tienda")
enter("online.scenes.friends", {back = "menu"})
frames(30)
shot("integra-amigos")
enter("online.scenes.profile", {back = "menu"})
frames(30)
shot("integra-perfil")
enter("online.scenes.leaderboard", {back = "menu"})
frames(30)
shot("integra-clasificacion")
enter("online.scenes.ranked_queue", {mode = "ranked", back = "menu"})
frames(30)
shot("integra-cola")

-- 7. Panel de amigos superpuesto (Shift derecho) sobre el juego normal
local K = require("data.content")
local R = require("logic.run")
local run = R.new(app.data, "starter", "Normal", "clasica", nil, "seedov", false)
app.data.run = run
local function overlayOn(modname, sname, args)
    enter(modname, args, sname)
    frames(20)
    assert(app.onlineKey(app, "rshift") == true and Ov.isOpen(), "Shift derecho abre el panel en " .. sname)
    frames(20, 1100, 300)
    shot("integra-panel-amigos-" .. sname)
    assert(app.onlineKey(app, "escape") == true, "Esc lo cierra")
    frames(12)
    assert(not Ov.isOpen(), "el panel se cierra en " .. sname)
end
local ids = {}
for id, e in pairs(K.enemyById) do if (e.act or 1) == 1 and e.kind == "duel" then ids[#ids + 1] = id end end
table.sort(ids)
R.startFight(run, {enemy = ids[1], type = "duel", col = 1, row = 1})
overlayOn("scenes.combat", "combat")
if shots then
    -- combate offline (para la comparación con el duelo online)
    enter("scenes.combat", nil, "combat"); frames(150); shot("integra-offline")
    os.execute("python3 -c \"from PIL import Image; a=Image.open('/tmp/integra-offline.png'); b=Image.open('/tmp/integra-duelo.png'); " ..
        "c=Image.new('RGB',(2580,720),(0,0,0)); c.paste(a,(0,0)); c.paste(b,(1300,0)); c.save('/tmp/integra-offline-vs-duelo.png')\"")
    print("captura /tmp/integra-offline-vs-duelo.png")
end
run.fight = nil
overlayOn("scenes.map", "map")
overlayOn("scenes.bazaar", "bazaar", {})
overlayOn("scenes.menu", "menu")

print(string.format("escenas: errores=%d", #errors))
local seen = {}
for _, e in ipairs(errors) do if not seen[e] then seen[e] = true; print("  " .. e) end end
assert(#errors == 0, "hay errores en las escenas")
print("ESCENAS OK")
