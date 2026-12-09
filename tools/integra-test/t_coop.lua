-- Cooperativo online: partida simulada con el motor real (coop_headless) y el servidor falso. Comprueba que ninguna
-- unidad visible desaparece sin fantasma de muerte (la vista del servidor llega ya con el estado final y las
-- animaciones van con retraso), que toda unidad no pendiente se dibuja y que las entradas nacen y terminan en pantalla.
-- Uso: SRV=<repo del servidor> texlua t_coop.lua [shots]
dofile("./lovestub.lua")
dofile("./rec.lua")
math.randomseed(7)
local app = dofile("./appstub.lua")
REC.patch()
local FS = dofile("./fakeserver.lua")
local ME = FS.ME
local Lang = require("idioma"); pcall(Lang.set, "es"); app.data.options.language = "es"
package.loaded["online.auth"] = {userId = function() return ME end, loggedIn = function() return true end, username = function() return "aria" end,
    on = function() end, setProfile = function() end, verifying = function() return false end, profile = function() return {username = "aria"} end,
    email = function() return "a@b.es" end, noEmail = function() return false end, source = function() return "launcher" end, signOut = function() end}
package.loaded["online.net"] = {reachable = true, available = function() return true end, update = function() end}
package.loaded["online.config"] = {ok = function() return true end}
package.loaded["online.sync"] = {state = "ok", synced = true, pullSoon = function() end, update = function() end}
package.loaded["online.api"] = FS.api()
local Api = package.loaded["online.api"]
Api.get_cosmetics = function(ids, cb) local o = {}; for _, id in ipairs(ids or {}) do o[id] = {} end; cb(true, o) end
local On = require("online")
app.scenes = {}
On.registerScenes(app.scenes)
local shots = arg[1] == "shots"
local errors = {}
local V = require("ui.cardview")
-- registro de unidades dibujadas en el fotograma
local drawn, alphas = {}, {}
local orig = V.unitCard
V.unitCard = function(u, atk, x, y, w, o) drawn[u.uid] = true; alphas[u.uid] = (o and o.alpha) or 1; return orig(u, atk, x, y, w, o) end
local CG = require("online.scenes.coop_game")
local cur = CG
app.sceneName = "coop_game"; app.scene = CG; app.went = nil
function app:go(name, args) self.went = {name, args} end
FS.WIRE = true
FS.newMatch("m-coop", "coop", {ME, "u-b"}, {acts = 1, difficulty = "Normal", turn_seconds = 90})
local ok, err = pcall(CG.enter, app, {match_id = "m-coop", room_id = "room-c", members = {FS.member(ME, 1), FS.member("u-b", 2)}, back = "menu"})
assert(ok, tostring(err))
local Ov = require("online.overlay"); Ov.install(app)
local function shot(name)
    if not shots then return end
    REC.reset(); app.hits = {}
    pcall(CG.draw, app)
    REC.dump("./" .. name .. ".log")
    os.execute("GAME=../../game python3 ./render.py ./" .. name .. ".log /tmp/" .. name .. ".png")
    print("captura /tmp/" .. name .. ".png")
end
lastEv = {}
local prev, problems, ghostSeen, stats = {}, {}, {}, {fr = 0, plays = 0, ghosts = 0, summons = 0, minAlphaSeen = {}}
local function view() return CG.client and CG.client.view end
local Fight = require('online.coop_fight')
local oev = Fight.event
Fight.event = function(S, a, ev) lastEv[#lastEv+1] = ev.kind; if #lastEv > 12 then table.remove(lastEv, 1) end return oev(S, a, ev) end
local function frame()
    app.t = app.t + 1/30; CLOCK = app.t; app.dt = 1/30
    FS.now = FS.now + 1/30
    for _, m in pairs(FS.matches) do FS.bots(m) end
    local ok1, e1 = pcall(CG.update, app, 1/30); if not ok1 then errors[#errors + 1] = "update: " .. tostring(e1) end
    pcall(Ov.update, app, 1/30)
    REC.reset(); app.hits = {}; drawn, alphas = {}, {}
    local ok2, e2 = xpcall(CG.draw, debug.traceback, app); if not ok2 then errors[#errors + 1] = "draw: " .. tostring(e2) end
    stats.fr = stats.fr + 1
    local v, F = view(), CG.f
    if v and v.phase == "fight" and F and v.fight and v.fight.tables and not CG.hold then
        local tb = v.fight.tables[CG.focus or v.you]
        if tb then
            for _, side in ipairs({"p", "e"}) do
                for l = 1, 4 do
                    local u = tb[side].lanes[l]
                    if u and u.uid then
                        if not F.pend[u.uid] and not drawn[u.uid] then problems[#problems + 1] = "f" .. stats.fr .. " [" .. tostring(F.pend[u.uid]) .. " t=" .. app.t .. " land=" .. tostring(F.land[u.uid]) .. " side=" .. side .. " l=" .. l .. " focus=" .. tostring(CG.focus) .. "/" .. tostring(CG.view.you) .. "] unidad " .. u.uid .. " en la vista y sin dibujar" end
                        if drawn[u.uid] and not ghostSeen[u.uid] then stats.minAlphaSeen[u.uid] = math.min(stats.minAlphaSeen[u.uid] or 1, alphas[u.uid]) end
                    end
                end
            end
            for _, gh in ipairs(F.ghosts) do ghostSeen[gh.unit.uid] = true end
            for uid in pairs(prev) do
                if not drawn[uid] and not ghostSeen[uid] and prev[uid] == CG.focus then
                    problems[#problems + 1] = "f" .. stats.fr .. ": la unidad " .. uid .. " desaparece sin fantasma de muerte [ev=" .. table.concat(lastEv, ",") .. " fase=" .. tostring(v.phase) .. "]"
                end
            end
            stats.ghosts = math.max(stats.ghosts, #F.ghosts)
        end
    end
    prev = {}
    for uid in pairs(drawn) do prev[uid] = CG.focus end
end
local function frames(n) for _ = 1, n do frame() end end
frames(60)
local cv = view()
if cv and cv.phase == "map" and cv.map and cv.map.reachable then CG.client:act({type = "vote", row = cv.map.reachable[1]}) end
local guard = 0
while guard < 400 and not (view() and view().phase == "fight") do frames(5); guard = guard + 5
    local v = view()
    if v and v.phase == "map" and v.map and v.map.reachable then CG.client:act({type = "vote", row = v.map.reachable[1]}) end
end
assert(view() and view().phase == "fight", "no se llegó al combate (fase " .. tostring(view() and view().phase) .. ")")
frames(60)
shot("coop-inicio")
-- juega varias rondas: baja cartas jugables y termina el turno
local shotPlay, shotKill, shotFly = false, false, false
for turn = 1, 8 do
    local v = view()
    if not v or v.phase ~= "fight" then break end
    for _ = 1, 6 do
        v = view(); local o = v.fight and v.fight.options
        if not o then break end
        local done = false
        for i, h in ipairs(o.hand or {}) do
            if h.playable then
                local hand = v.fight.tables[v.you].p.hand
                local tg = h.targets or {}
                local target = tg.none and {none = true} or (tg.lanes and tg.lanes[1] and {lane = tg.lanes[1]}) or (tg.units and tg.units[1]) or {lane = 1}
                local ok = false
                local before = #hand
                CG.client:act({type = "play", index = i, uid = hand[i].uid, target = target}); frames(2)
                local nv = view()
                if nv and nv.fight and nv.fight.tables[nv.you].p.hand and #nv.fight.tables[nv.you].p.hand < before then
                    ok = true; stats.plays = stats.plays + 1
                    local F = CG.f
                    if F and #F.fly > 0 then
                        stats.flights = (stats.flights or 0) + 1
                        local fl = F.fly[#F.fly]; local n0 = #F.fly
                        frames(CG.hold and 6 or 7)
                        local mid = F.fly[#F.fly]
                        if mid and (mid.x1 - fl.x0 ~= 0) then stats.flyMoved = (stats.flyMoved or 0) + 1 end
                        if not shotFly and not CG.hold then shotFly = true; shot("coop-vuelo") end
                        frames(20)
                        if #F.fly ~= 0 then problems[#problems + 1] = "la carta voladora no termina" end
                    else problems[#problems + 1] = "carta jugada sin vuelo" end
                end
                if ok then done = true; break end
            end
        end
        if not done then break end
        frames(8)
        if not shotPlay then shotPlay = true; shot("coop-jugada") end
    end
    CG.client:act({type = "end_turn"})
    for _ = 1, 10 do frames(6); if CG.f and #CG.f.ghosts > 0 and not shotKill then shotKill = true; shot("coop-muerte") end end
end
frames(60)
print(string.format("frames=%d jugadas=%d maxFantasmas=%d", stats.fr, stats.plays, stats.ghosts))
for _, e in ipairs(errors) do print("ERROR " .. e) end
local seen = {}
for _, p in ipairs(problems) do if not seen[p] then seen[p] = true; print("PROBLEMA " .. p) end end
assert(#errors == 0, "errores de escena")
assert(#problems == 0, "unidades que desaparecen")
assert(stats.plays > 0, "no se jugó ninguna carta")
assert((stats.flights or 0) > 0, "ninguna carta voló")
print("vuelos=" .. stats.flights .. " movidos=" .. tostring(stats.flyMoved))
print("t_coop OK")
