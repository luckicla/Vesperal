-- Imágenes de la escena de torneos con la réplica de LÖVE (love_stub.lua) y un servidor de mentira.
-- Uso: texlua tools/torneos-test/shot_scene.lua <escenario> [salida.html]      (luego render.py → PNG)
-- Escenarios: hub, hub_mine, hub_empty, create, create_pot, room, room_host, de_mid, se_mid, se_final, league, swiss, groups, groups_ko,
--             rounds, champion, big32, anim:<formato>:<n>:<paso>:<t en centésimas>
package.path = "game/?.lua;tools/torneos-test/?.lua;" .. package.path
local H = dofile("tools/torneos-test/harness.lua")
local app, script, S, frames = H.app, H.script, H.scene(), H.frames
local NAMES, uuid, ME, tournamentData = H.NAMES, H.uuid, H.ME, H.tournamentData
local scenario = arg[1] or "hub"
local out = arg[2] or ("/tmp/o2-torneos-" .. scenario:gsub("[:]", "_") .. ".html")
local out0 = out
local function snap()
    H.draw()
    H.save(out0)
end

local function hubData()
    local open = {}
    for i = 1, 6 do
        open[i] = {room_id = "o" .. i, title = i % 3 == 0 and "" or ("Copa " .. NAMES[i]), format = ({"single_elim", "double_elim", "round_robin", "swiss", "groups_then_elim", "single_elim"})[i],
            seeding = i % 2 == 0 and "rating" or "random", best_of = ({1, 3, 1, 1, 3, 5})[i], bet = ({0, 50, 100, 0, 250, 1000})[i], max_players = ({8, 16, 8, 12, 32, 16})[i],
            players = ({3, 16, 5, 11, 20, 2})[i], pot = ({0, 800, 500, 0, 5000, 2000})[i], payout = i % 2 == 0 and "podium" or "winner", show_seconds = 180,
            joined = i == 2, host = {user_id = uuid(i), username = NAMES[i]:lower(), display_name = NAMES[i]}}
    end
    return open
end

local scen = {}
function scen.hub()
    script.tournament_list_open = hubData()
    script.tournament_mine = {{room_id = "m1", status = "lobby", title = "Copa de Vesper", format = "swiss", players = 5, max_players = 8},
        {room_id = "m2", status = "playing", title = "Liga del taller", format = "double_elim", tournament_id = "t2", players = 8, max_players = 8}}
    S.enter(app, {}); frames(8)
end
function scen.hub_mine() scen.hub(); S.tab = "mine"; frames(3) end
function scen.hub_empty() script.tournament_list_open = {}; script.tournament_mine = {}; S.enter(app, {}); frames(8) end
function scen.create() script.tournament_list_open = {}; script.tournament_mine = {}; S.enter(app, {}); frames(2); S.view = "create"; S.form.title.text = "Copa de Vesper" end
function scen.create_pot() scen.create(); S.form.format = "groups_then_elim"; S.form.players = 16; S.form.bet = 100; S.form.payout = "podium"; S.form.best_of = 3; S.form.public = false; S.form.title.focus = true end
local function roomData(host)
    local ms = {}
    for i = 1, 9 do ms[i] = {user_id = uuid(i), username = NAMES[i]:lower(), display_name = NAMES[i], team = 0, seat = i, ready = i % 3 ~= 0, is_host = i == 1} end
    return {room = {id = "r1", code = "K7QXMD", mode = "tournament", host = host and ME or uuid(1), rules = {format = "double_elim", seeding = "rating", best_of = 3},
        bet = 100, status = "lobby", max_players = 16}, members = ms, escrow_total = 0,
        config = {title = "Copa de Vesper", public = true, show_seconds = 180, max_forfeits = 2, payout = "podium"}}
end
function scen.room() script.room_state = roomData(false); S.enter(app, {room_id = "r1"}); frames(4) end
function scen.room_host()
    local d = roomData(true); d.members[3].is_host = true; d.members[1].is_host = false
    script.room_state = d; S.enter(app, {room_id = "r1"}); frames(4); S.msg = nil
end
local function play(fmt, n, idx, sub)
    script.tournament_get = tournamentData(fmt, n, idx)
    S.enter(app, {tournament_id = "t1", room_id = "r1"}); frames(30)
    if sub then S.sub = sub; frames(2) end
end
function scen.se_mid() play("single_elim", 8, 3) end
function scen.se_final() play("single_elim", 8, nil) ; app.modal = nil; frames(3) end
function scen.de_mid() play("double_elim", 11, 5) end
function scen.league() play("round_robin", 8, 4) end
function scen.swiss() play("swiss", 11, 4) end
function scen.groups() play("groups_then_elim", 11, 4) end
function scen.groups_ko() play("groups_then_elim", 11, nil, "ko"); app.modal = nil; frames(3) end
function scen.rounds() play("swiss", 11, 4, "rounds") end
function scen.champion() play("double_elim", 8, nil); frames(40) end
function scen.big32() play("double_elim", 32, 1) end
function scen.big32se() play("single_elim", 32, 1) end

local name, a, b, c, d = scenario:match("^(%w+):?([%w_]*):?(%d*):?(%d*):?(%d*)")
if scenario:sub(1, 5) == "anim:" then
    -- anim:<formato>:<n>:<paso>:<tiempo en centésimas> → carga el paso-1 y anima hasta el paso con el tiempo dado
    local fmt, n, step, tcs = scenario:match("^anim:([%w_]+):(%d+):(%d+):(%d+)")
    n, step, tcs = tonumber(n), tonumber(step), tonumber(tcs)
    script.tournament_get = tournamentData(fmt, n, step - 1)
    S.enter(app, {tournament_id = "t1", room_id = "r1"}); frames(30)
    script.tournament_get = tournamentData(fmt, n, step)
    S.pollT = 0; frames(1)
    frames(tcs, .01)
else
    assert(scen[scenario], "escenario desconocido: " .. scenario)
    scen[scenario]()
end
snap()
print("escrito " .. out)
