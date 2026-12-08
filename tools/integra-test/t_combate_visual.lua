-- Combate visual en línea: dorsos y marcos de perfil equipados (los tuyos y los de los rivales) en el duelo, el
-- cooperativo y el todos contra todos, con el servidor falso (fakeserver.lua). Falla si alguna escena da error o si los
-- dorsos/marcos equipados no se dibujan.
-- Uso: SRV=<repo del servidor> texlua t_combate_visual.lua [shots]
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
-- cosméticos equipados: los tuyos y los de los rivales (get_cosmetics los trae todos, también el dorso de póker)
local EQ = {[ME] = {frame = "frame:brasas", card_back = "card_back:zarza", poker_back = "poker_back:sangre"},
    ["u-b"] = {frame = "frame:laurel", card_back = "card_back:marea", poker_back = "poker_back:dorada"},
    ["u-c"] = {frame = "frame:escarcha", card_back = "card_back:fenix"}}
Api.get_cosmetics = function(ids, cb)
    local out = {}
    for _, id in ipairs(ids or {}) do out[id] = EQ[id] or {} end
    cb(true, out)
end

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


local Shop = require("online.shop")
Shop.refreshMine()
assert(Shop.mine().card_back == "card_back:zarza", "mis cosméticos equipados")
local V = require("ui.cardview")
-- ¿se ha dibujado esta imagen en el último fotograma?
local function drew(path)
    for _, e in ipairs(REC.log) do if (e.path == path or e.tex == path) then return true end end
    return false
end
local function lastFrame()
    REC.reset(); app.hits = {}
    pcall(cur.draw, app)
end

-- 1. Duelo: tu marco (brasas) y el del rival (laurel); el dorso del rival (marea) en su mano; el tuyo (zarza) en tu mazo
local mD = FS.newMatch("m-duel", "duel", {ME, "u-b"}, {best_of = 1})
enter("online.scenes.match_duel", {match_id = "m-duel", room_id = "room-1", mode = "duel", back = "menu"}, "match_duel")
frames(200)
lastFrame()
assert(drew("art/cosmeticos/marcos/brasas.png"), "duelo: tu marco de perfil")
assert(drew("art/cosmeticos/marcos/laurel.png"), "duelo: el marco de perfil del rival")
assert(drew("art/cosmeticos/dorsos/marea.png"), "duelo: el dorso del rival en su mano")
assert(drew("art/cosmeticos/dorsos/zarza.png"), "duelo: tu dorso en tu mazo")
shot("cv-online-duelo")
-- clic derecho en el retrato del rival: su ficha de perfil encima de la partida
local Combat = require("scenes.combat")
Combat.mousepressed(app, 582, 58, 2)
assert(app.modal, "duelo: clic derecho en el retrato del rival abre su ficha")
frames(20)
shot("cv-online-duelo-ficha")
app.modal = nil

-- 2. Cooperativo: el marco del compañero en su mesa
FS.WIRE = true
local mC = FS.newMatch("m-coop", "coop", {ME, "u-b"}, {acts = 1, difficulty = "Normal", turn_seconds = 90})
enter("online.scenes.coop_game", {match_id = "m-coop", room_id = "room-c", members = {FS.member(ME, 1), FS.member("u-b", 2)}, back = "menu"}, "coop_game")
frames(60)
local CG = scene("online.scenes.coop_game")
local cv = CG.client and CG.client.view
if cv and cv.map and cv.map.reachable then CG.client:act({type = "vote", row = cv.map.reachable[1]}) end
frames(150)
lastFrame()
assert(drew("art/cosmeticos/marcos/brasas.png"), "coop: tu marco de perfil")
assert(drew("art/cosmeticos/dorsos/zarza.png"), "coop: tu dorso en tu mazo")
shot("cv-online-coop")
CG.focus = "u-b"; frames(20)
lastFrame()
assert(drew("art/cosmeticos/marcos/laurel.png"), "coop: el marco del compañero en su mesa")
shot("cv-online-coop-companero")
CG.focus = ME
FS.WIRE = false

-- 3. Todos contra todos: marcos de todos
local mF = FS.newMatch("m-ffa", "ffa", {ME, "u-b", "u-c"}, {guard_pct = 40, bounty = true, target = "free"})
enter("online.scenes.ffa", {match_id = "m-ffa", room_id = "room-f", members = {FS.member(ME, 1), FS.member("u-b", 2), FS.member("u-c", 3)}, back = "menu"}, "ffa")
frames(120)
lastFrame()
assert(drew("art/cosmeticos/marcos/brasas.png"), "ffa: tu marco de perfil")
assert(drew("art/cosmeticos/marcos/laurel.png") and drew("art/cosmeticos/marcos/escarcha.png"), "ffa: los marcos de los rivales")
shot("cv-online-ffa")

for _, e in ipairs(errors) do print("ERROR " .. e) end
assert(#errors == 0, "errores en las escenas")
print("COMBATE VISUAL OK")
