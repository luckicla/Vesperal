-- Fotos del combate (nuevo diseño de carta de tablero, arrastre, HUD, cajitas, coop, FFA y «Rival encontrado»).
-- Guarda PNG en /tmp/fotos/ con el grabador REC + render.py (los shaders no se renderizan, es normal).
-- Uso: SRV=<repo del servidor> texlua t_fotos.lua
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
Api.get_cosmetics = function(ids, cb) local o = {}; for _, id in ipairs(ids or {}) do o[id] = {} end; cb(true, o) end

os.execute("mkdir -p /tmp/fotos")
local errors = {}
local made = {}
local cur, curName = nil, "?"
local Ov = require("online.overlay")
Ov.install(app)
app.go = function(self, name, args) self.went = {name, args} end

local function step(n, mx, my)
    for _ = 1, n do
        app.t = app.t + 1/30; CLOCK = app.t; app.dt = 1/30
        app.mx, app.my = mx or app.mx or 640, my or app.my or 360
        FS.now = FS.now + 1/30
        for _, m in pairs(FS.matches) do FS.bots(m) end
        if cur.update then local ok, err = pcall(cur.update, app, 1/30); if not ok then errors[#errors + 1] = curName .. ".update: " .. tostring(err) end end
        REC.reset(); app.hits = {}
        local ok, err = xpcall(cur.draw, debug.traceback, app)
        if not ok then errors[#errors + 1] = curName .. ".draw: " .. tostring(err) end
    end
end
-- foto del fotograma actual (sin avanzar el tiempo); crop = {x, y, w, h, escala} recorta y amplía una zona
local function foto(name, crop, drawfn)
    REC.reset(); app.hits = {}
    local ok, err = xpcall(drawfn or cur.draw, debug.traceback, app)
    if not ok then errors[#errors + 1] = name .. ": " .. tostring(err) end
    REC.dump("./" .. name .. ".log")
    local png = "/tmp/fotos/" .. name .. ".png"
    os.execute("GAME=../../game python3 ./render.py ./" .. name .. ".log " .. png .. " >/dev/null")
    if crop then
        os.execute(string.format("python3 -c \"from PIL import Image; im=Image.open('%s'); x,y,w,h,s=%d,%d,%d,%d,%d; im=im.crop((x,y,x+w,y+h)); im=im.resize((w*s,h*s),Image.LANCZOS); im.save('%s')\"",
            png, crop[1], crop[2], crop[3], crop[4], crop[5] or 2, png))
    end
    made[#made + 1] = png
    os.remove("./" .. name .. ".log")
end

------------------------------------------------------------------------------------------------------------
-- 1. Combate offline con criaturas en AMBOS lados
------------------------------------------------------------------------------------------------------------
local K = require("data.content")
local R = require("logic.run")
local F = require("logic.fight")
local C = require("data.cards")
local Combat = require("scenes.combat")
local V = require("ui.cardview")
local units, arts = {}, {}
for id, c in pairs(C.byId) do
    if c.type == "unit" and not c.token and c.cost and c.cost <= 3 then units[#units + 1] = id end
    if c.type == "artifact" then arts[#arts + 1] = id end
end
table.sort(units); table.sort(arts)
assert(#units >= 8, "faltan criaturas")
local uidN = 9000
local function mk(id, hurt)
    local a, h = C.stats(id, false)
    local kw = {}
    for k, v in pairs(C.byId[id].kw or {}) do kw[k] = v end
    uidN = uidN + 1
    return {uid = uidN, id = id, up = false, atk = a, hp = math.max(1, h - (hurt or 0)), max = h, kw = kw, sick = false, stun = false, aegis = false}
end

local run = R.new(app.data, "starter", "Normal", "clasica", nil, "seed1", false)
local eids = {}
for id, e in pairs(K.enemyById) do if (e.act or 1) == 1 and e.kind == "duel" then eids[#eids + 1] = id end end
table.sort(eids)
R.startFight(run, {enemy = eids[1], type = "duel", col = 1, row = 1})
app.data.run = run
app.sceneName = "combat"; app.scene = Combat
cur, curName = Combat, "combat"
Combat.enter(app)
local f = run.fight
step(30, 640, 640)
-- criaturas directamente en el estado de la lucha
f.p.lanes[1], f.p.lanes[2], f.p.lanes[3], f.p.lanes[4] = mk(units[1]), mk(units[2], 1), mk(units[3]), mk(units[4])
f.e.lanes[1], f.e.lanes[2], f.e.lanes[3], f.e.lanes[4] = mk(units[5]), mk(units[6]), mk(units[7], 1), mk(units[8])
f.p.artifacts = {{uid = 8001, id = arts[1], up = false}}
f.e.artifacts = {{uid = 8002, id = arts[2] or arts[1], up = false}}
f.p.mana, f.p.cap = 4, 5
f.p.hp, f.p.max = 31, 40
step(20, 640, 650)
foto("1_combate_offline_tablero")

-- una carta del tablero con el ratón encima
step(30, 500, 399)
foto("2_carta_tablero_hover")

-- HUD de maná y vida (tu panel, abajo a la izquierda) y del rival (arriba)
step(20, 640, 650)
foto("3_hud_mana_vida", {128, 536, 280, 180, 3})
foto("3b_hud_rival", {280, 0, 440, 110, 3})
-- cajitas del HUD (artefactos y huecos vacíos junto a los retratos), tuyo y del rival
foto("4_hud_cajitas_tuyas", {128, 496, 200, 60, 5})
foto("4b_hud_cajitas_rival", {320, 86, 200, 46, 5})

-- arrastrando una criatura de la mano: carriles válidos encendidos, el resto apagados
f.p.lanes[3], f.p.lanes[4] = nil, nil
local view = Combat._view()
local inst = {uid = 9500, id = units[9] or units[1], up = false}
f.p.hand[1] = inst
f.p.mana, f.p.cap = 5, 5
step(10, 640, 650)
view.drag = {hi = 1}
step(2, 560, 520)
step(3, 640, 470)
step(2, 700, 420)   -- movimiento rápido: la carta se inclina con la velocidad
foto("5_arrastre_carriles_validos")
step(30, 664, 399)
foto("5b_arrastre_sobre_carril")
view.drag = nil
step(6, 664, 450)   -- cancelar: la carta vuelve a la mano
foto("5c_cancelar_vuelve")

------------------------------------------------------------------------------------------------------------
-- 2. Cooperativo y FFA con criaturas
------------------------------------------------------------------------------------------------------------
local On = require("online")
app.scenes = {}
On.registerScenes(app.scenes)
local function enter(modname, args, sceneName)
    cur, curName = require(modname), sceneName or modname
    app.sceneName = sceneName or modname:match("[^.]+$")
    app.scene = cur
    app.went = nil
    local ok, err = pcall(cur.enter, app, args)
    if not ok then errors[#errors + 1] = curName .. ".enter: " .. tostring(err) end
end
FS.WIRE = true
FS.newMatch("m-coop", "coop", {ME, "u-b"}, {acts = 1, difficulty = "Normal", turn_seconds = 90})
enter("online.scenes.coop_game", {match_id = "m-coop", room_id = "room-c", members = {FS.member(ME, 1), FS.member("u-b", 2)}, back = "menu"}, "coop_game")
local CG = cur
local function view_() return CG.client and CG.client.view end
step(60)
local guard = 0
while guard < 400 and not (view_() and view_().phase == "fight") do
    step(5); guard = guard + 5
    local v = view_()
    if v and v.phase == "map" and v.map and v.map.reachable then CG.client:act({type = "vote", row = v.map.reachable[1]}) end
end
if view_() and view_().phase == "fight" then
    step(60)
    local tb = view_().fight.tables[view_().you]
    for l = 1, 4 do
        tb.p.lanes[l] = mk(units[l], l == 2 and 1 or 0)
        tb.e.lanes[l] = mk(units[4 + l], l == 3 and 1 or 0)
    end
    -- sin actualizar la vista (el servidor falso no pisa lo inyectado): se dibuja varios fotogramas seguidos
    for _ = 1, 8 do
        app.t = app.t + 1/30; CLOCK = app.t; app.dt = 1/30
        REC.reset(); app.hits = {}
        pcall(cur.draw, app)
    end
    foto("6_coop_tablero")
else
    errors[#errors + 1] = "coop: no se llegó al combate"
end
FS.WIRE = false

FS.newMatch("m-ffa", "ffa", {ME, "u-b", "u-c"}, {guard_pct = 40, bounty = true, target = "free"})
enter("online.scenes.ffa", {match_id = "m-ffa", room_id = "room-f", members = {FS.member(ME, 1), FS.member("u-b", 2), FS.member("u-c", 3)}, back = "menu"}, "ffa")
step(120)
do
    local view2 = cur._state().client.view
    assert(view2 and view2.sides, "ffa: no se encontró la vista")
    local n = 0
    for uid, s in pairs(view2.sides) do
        n = n + 1
        s.lanes, s.laneList = {}, {}
        for l = 1, 4 do
            local u = mk(units[((n * 3 + l) % #units) + 1], l == 2 and 1 or 0)
            u.lane = l
            s.lanes[l] = u; s.laneList[#s.laneList + 1] = u
        end
    end
    for _ = 1, 8 do
        app.t = app.t + 1/30; CLOCK = app.t; app.dt = 1/30
        REC.reset(); app.hits = {}
        pcall(cur.draw, app)
    end
    foto("7_ffa_tablero")
end

------------------------------------------------------------------------------------------------------------
-- 3. «¡Rival encontrado!» a mitad de la animación
------------------------------------------------------------------------------------------------------------
do
    local FA = require("online.found_anim")
    local members = {FS.member(ME, 1), FS.member("u-b", 2)}
    local scn = {draw = function(a) FA.draw(a) end, update = function(a, dt) FA.update(a, dt) end}
    cur, curName = scn, "found_anim"
    FA.start(app, {kind = "rival", me = ME, onDone = function() end})
    FA.setPeople(members)
    step(16)   -- ~0.5 s
    foto("8_rival_encontrado_a_mitad")
end

for _, e in ipairs(errors) do print("ERROR " .. e) end
for _, p in ipairs(made) do print("foto " .. p) end
assert(#errors == 0, "errores en las escenas")
print("FOTOS OK")
