-- Servidor falso para el arnés de escenas: hace lo que la Edge Function `match` (poll/act con versión, eventos por
-- usuario con seq, vista por jugador, contexto) con los MOTORES REALES del servidor (headless.lua, coop_headless.lua,
-- ffa_headless.lua) y responde a las RPC de sala, amigos, perfil, tienda y torneos con datos de ejemplo.
-- Lo usan los clientes reales del juego (match_client, coop_client, ffa_client) sin tocarlos.
local SRV = os.getenv("SRV") or "../../../srv-integra"
package.path = package.path .. ";" .. SRV .. "/supabase/functions/_shared/lua/?.lua"
local J = require("json")
local K = require("data.content")
local FS = {matches = {}, ME = "u-me", now = 1765000000, calls = {}}

local ENGINES = {duel = "headless", ranked = "headless", coop = "coop_headless", ffa = "ffa_headless"}
local NAMES = {["u-me"] = "Aria", ["u-b"] = "Selene", ["u-c"] = "Brisa", ["u-d"] = "Corvo"}
local DECKS = {"starter", "ember", "tide", "thorn"}

function FS.member(uid, seat, team)
    return {user_id = uid, username = (NAMES[uid] or uid):lower(), display_name = NAMES[uid] or uid, avatar_path = nil,
        frame_item = nil, title_item = nil, emblem_item = nil, card_back_item = nil, background_item = nil, cosmetics = {},
        team = team or 1, seat = seat, ready = true, is_host = seat == 1, presence = {where = "lobby"}}
end

local function iso(t) return os.date("!%Y-%m-%dT%H:%M:%S.000Z", math.floor(t)) end

function FS.newMatch(id, mode, uids, rules, bot)
    local H = require(ENGINES[mode])
    local specs = {}
    for i, u in ipairs(uids) do
        local d = DECKS[(i - 1) % #DECKS + 1]
        specs[i] = {user_id = u, seat = i, team = mode == "relay" and ((i - 1) % 2 + 1) or 1, deck = d, poker = "clasica", mazo = K.deckById[d].cards}
        -- acabados del rival / los compañeros (0049: spec.cos): las cartas de su mazo con foil de distintos estilos
        if u ~= FS.ME then
            local cos, styles = {}, {"gold", "eclipse", "holo"}
            for k, id in ipairs(K.deckById[d].cards) do if k <= 6 then cos[id] = {foil = styles[k % 3 + 1], full = k % 2 == 0 or nil} end end
            specs[i].cos = cos
        end
        -- bot (0027): la spec que crea _queue_match_bot (el motor elige baraja y mazo)
        if bot and u == bot.user_id then specs[i] = {user_id = u, seat = i, team = i, bot = true, level = bot.level or 2, deck = "auto", poker = "auto", mazo = {}} end
    end
    local r = J.decode(H.new_match(J.encode({specs = specs, rules = rules or {}, seed = 21})))
    assert(r.ok, "new_match " .. mode .. ": " .. tostring(r.error) .. " " .. tostring(r.message))
    local m = {id = id, mode = mode, H = H, state = r.state, version = 1, events = {}, seq = 0, uids = uids, rules = rules or {},
        turn = r.turn_user, finished = false, result = nil, bot = bot}
    FS.matches[id] = m
    FS.commit(m, r)
    return m
end

function FS.commit(m, r)
    m.state = r.state or m.state
    for _, ev in ipairs(r.events or {}) do
        local target = ev.for_user
        if ev.for_side and m.state.players and m.state.players[ev.for_side] then target = m.state.players[ev.for_side].user_id end
        m.seq = m.seq + 1
        m.events[#m.events + 1] = {seq = m.seq, for_user = target, kind = ev.kind, data = ev.data or {}, s = ev.s}
    end
    m.turn = (not r.finished) and r.turn_user or nil
    m.version = m.version + 1
    if r.finished then
        m.finished = true
        m.result = {reason = (r.result and r.result.reason) or r.reason or "normal", winners = r.winners or (r.winner_user and {r.winner_user}) or (r.result and r.result.winners) or {},
            losers = r.losers or (r.loser_user and {r.loser_user}) or (r.result and r.result.losers) or {}, mode = m.mode, bet = 0,
            vs_bot = m.bot and true or nil}
    end
end

local function meta(m)
    return {id = m.id, version = m.version, turn_user = m.turn, deadline = (not m.finished) and iso(FS.now + 60) or nil,
        server_time = iso(FS.now), finished = m.finished, result = m.result, mode = m.mode}
end

local function eventsFor(m, uid, since)
    local out = {}
    for _, ev in ipairs(m.events) do
        if ev.seq > since and (ev.for_user == nil or ev.for_user == uid) then
            out[#out + 1] = {seq = ev.seq, kind = ev.kind, data = ev.data, s = ev.s}
        end
    end
    return out
end

local function view(m, uid)
    local r = J.decode(m.H.view(J.encode(m.state), uid))
    return r.view
end

function FS.context(m)
    local players = {}
    for i, u in ipairs(m.uids) do
        local p = FS.member(u, i)
        p.rating, p.wins, p.losses, p.league = 1200 + i * 37, 5, 3, "Plata"
        -- rival automático (m.bot = personaje): como lo presenta la función `match` del servidor (0027)
        if m.bot and u == m.bot.user_id then
            p.username, p.display_name, p.avatar_path, p.avatar_art = m.bot.username, m.bot.name, nil, m.bot.avatar
            p.rating, p.wins, p.losses, p.league = m.bot.rating, m.bot.wins, m.bot.losses, "Plata"
        end
        players[i] = p
    end
    return {room = {id = "room-" .. m.id, code = "ABCDEF", mode = m.mode, rules = m.rules, bet = 0}, players = players}
end

-- Edge Function `match`. Con FS.WIRE = true la respuesta viaja como en el servidor real: el motor la codifica con su
-- json.lua (claves "#n" en tablas con huecos, [] para tablas vacías) y el cliente la lee con online/json.lua.
local edge
function FS.edge(name, args)
    local ok, out, err = edge(name, args)
    if FS.WIRE and type(out) == "table" then out = require("online.json").decode(J.encode(out)) end
    return ok, out, err
end
function edge(name, args)
    if name ~= "match" then return true, {ok = true, tournament = FS.tournament} end
    local m = FS.matches[args.match_id]
    if not m then return false, nil, {status = 404, code = "match_not_found"} end
    local uid = FS.ME
    if args.op == "poll" then
        local since = args.since or 0
        local evs = since == -1 and {} or eventsFor(m, uid, since)
        local out = {ok = true, match = meta(m), events = evs, last_seq = m.seq, view = view(m, uid)}
        if since <= 0 then out.context = FS.context(m) end
        return true, out
    elseif args.op == "act" then
        if m.finished then return false, {ok = false, error = "match_finished", match = meta(m), view = view(m, uid), events = {}}, {status = 409, code = "match_finished"} end
        if args.version ~= m.version then
            return false, {ok = false, error = "version_mismatch", match = meta(m), view = view(m, uid), events = eventsFor(m, uid, args.since or 0), last_seq = m.seq},
                {status = 409, code = "version_mismatch"}
        end
        local before = m.seq
        local r = J.decode(m.H.act(J.encode(m.state), uid, J.encode(args.action)))
        if not r.ok then
            return false, {ok = false, error = r.error, match = meta(m), view = view(m, uid), events = {}, last_seq = m.seq}, {status = 400, code = r.error}
        end
        FS.commit(m, r)
        local from = args.since and math.min(args.since, before) or before
        return true, {ok = true, match = meta(m), events = eventsFor(m, uid, from), last_seq = m.seq, view = view(m, uid)}
    end
end

-- Los demás jugadores juegan rápido (fin de turno, «no responder», votos y pasos de fase) para que la partida avance.
function FS.bots(m)
    if m.finished then return end
    for _ = 1, 6 do
        local u = m.turn
        if not u or u == FS.ME then return end
        if m.bot and u == m.bot.user_id and m.H.bot_act then
            -- el bot juega de verdad (headless.lua: H.bot_act), una acción por fotograma
            local r = J.decode(m.H.bot_act(J.encode(m.state), u))
            if not r.ok then return end
            FS.commit(m, r)
            return
        end
        local v = view(m, u) or {}
        local a = {type = "end_turn"}
        if v.react or (v.options and v.options.react) then a = {type = "react_pass"} end
        if m.mode == "coop" then
            if v.phase == "map" and v.map and v.map.reachable then a = {type = "vote", row = v.map.reachable[1]}
            elseif v.phase == "loot" then a = {type = "loot_card", index = 0}
            elseif v.phase == "rest" then a = {type = "rest_do", option = v.rest and v.rest.opts and v.rest.opts[1] or "rest"}
            elseif v.phase == "shop" then a = {type = "shop_done"}
            elseif v.phase == "event" then
                a = (v.event and v.event.stage ~= "vote") and {type = "event_continue"} or {type = "event_vote", index = 1}
            end
        end
        if m.mode == "ffa" and v.options then a = {type = "end_turn", foe = v.options.focus} end
        local r = J.decode(m.H.act(J.encode(m.state), u, J.encode(a)))
        if not r.ok then return end
        FS.commit(m, r)
    end
end

-- API falsa (online/api.lua) ---------------------------------------------------------------------------------------
function FS.api()
    local friends = {
        {user_id = "u-b", username = "selene", display_name = "Selene", status = "accepted", direction = "friend", presence = {where = "lobby", room_id = "room-x"}, joinable = true, cosmetics = {}},
        {user_id = "u-c", username = "brisa", display_name = "Brisa", status = "accepted", direction = "friend", presence = {where = "match"}, cosmetics = {}},
        {user_id = "u-d", username = "corvo", display_name = "Corvo", status = "accepted", direction = "friend", presence = {where = "game"}, cosmetics = {}},
        {user_id = "u-e", username = "nerea", display_name = "Nerea", status = "pending", direction = "incoming", presence = {where = "offline"}, cosmetics = {}},
    }
    local A = {}
    local function cb(...) local n = select("#", ...); return select(n, ...) end
    A.available = function() return true end
    A.edge = function(name, args, c) local ok, d, e = FS.edge(name, args); if c then c(ok, d, e) end end
    A.match_poll = function(id, since, c) A.edge("match", {op = "poll", match_id = id, since = since}, c) end
    A.match_act = function(id, version, action, c) A.edge("match", {op = "act", match_id = id, version = version, action = action}, c) end
    A.friends_list = function(c) c(true, friends) end
    A.get_profile = function(uid, c) c(true, {id = uid, username = "aria", display_name = "Aria", stats = {rating = 1290, wins = 12, losses = 7, league = "Plata"}, presence = {where = "online"}, friendship = "self", cosmetics = {}}) end
    A.leaderboard = function(...) cb(...)(true, {{rank = 1, id = "u-b", username = "selene", display_name = "Selene", rating = 1640, wins = 40, losses = 12, league = "Oro"},
        {rank = 2, id = "u-me", username = "aria", display_name = "Aria", rating = 1290, wins = 12, losses = 7, league = "Plata"}}) end
    A.heartbeat = function(...) local c = cb(...); if type(c) == "function" then c(true, {invites = {}}) end end
    A.avatar_download = function(p, c) c(false) end
    A.room_state = function(id, c) c(true, FS.room) end
    A.room_set_ready = function(id, r, c) c(true, FS.room) end
    A.my_active_match = function(c) c(true, nil) end
    A.get_my_state = function(c) c(true, {}) end
    return setmetatable(A, {__index = function(_, k)
        return function(...)
            local c = cb(...)
            FS.calls[#FS.calls + 1] = k
            if type(c) == "function" then c(false, nil, {status = 0, code = "offline_test"}) end
        end
    end})
end

return FS
