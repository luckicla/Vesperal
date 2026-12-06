-- Pruebas de comportamiento de scenes/tournament.lua con la réplica de LÖVE y un servidor de mentira.
-- Uso (desde la raíz del repositorio):  texlua tools/torneos-test/test_scene.lua
package.path = "game/?.lua;tools/torneos-test/?.lua;" .. package.path
local H = dofile("tools/torneos-test/harness.lua")
local app, script, ME = H.app, H.script, H.ME
local S = H.scene()
local Model = require("online.tourney_model")
local D = require("online.tourney_draw")

local fails, count = 0, 0
local function ok(cond, msg) count = count + 1; if not cond then fails = fails + 1; print("FALLA: " .. msg) end end
local function eq(a, b, msg) ok(a == b, msg .. " (esperado " .. tostring(b) .. ", obtenido " .. tostring(a) .. ")") end

local function roomState(extra)
    local ms = {}
    for i = 1, 5 do ms[i] = {user_id = H.uuid(i), username = "u" .. i, display_name = H.NAMES[i], seat = i, ready = i ~= 4, is_host = i == 1} end
    local r = {room = {id = "r1", code = "ABCDEF", mode = "tournament", host = H.uuid(1), rules = {format = "swiss", seeding = "random", best_of = 1},
        bet = 50, status = "lobby", max_players = 8}, members = ms, escrow_total = 0,
        config = {title = "Prueba", public = true, show_seconds = 120, max_forfeits = 2, payout = "winner"}}
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
end

-- 1. Lista y entrada -----------------------------------------------------------------------------------------------------
H.reset()
script.tournament_list_open = H.script.tournament_list_open or {
    {room_id = "o1", title = "Copa", format = "single_elim", seeding = "random", best_of = 1, bet = 50, max_players = 8, players = 3, pot = 150,
     payout = "winner", show_seconds = 180, joined = false, host = {user_id = H.uuid(2), username = "ana", display_name = "Ana"}},
    {room_id = "o2", title = "", format = "swiss", seeding = "rating", best_of = 3, bet = 0, max_players = 8, players = 8, pot = 0,
     payout = "podium", show_seconds = 180, joined = false, host = {user_id = H.uuid(3), username = "bea", display_name = "Bea"}},
}
script.tournament_mine = {}
S.enter(app, {})
H.frames(3)
eq(S.view, "hub", "empieza en la lista")
eq(#H.callsOf("tournament_list_open"), 1, "pide los torneos abiertos")
eq(#H.callsOf("tournament_mine"), 1, "pide mis torneos")
ok(H.hasButton("tw_join1"), "hay botón de inscripción")
ok(not H.hasButton("tw_join2"), "torneo completo: sin botón activo") -- «Completo» es un botón desactivado: no registra zona

-- inscribirse
script.tournament_join = roomState()
ok(H.press("tw_join1"), "pulsar Inscribirme")
local j = H.callsOf("tournament_join")[1]
eq(j and j.room_id, "o1", "tournament_join con la sala")
eq(S.view, "room", "tras inscribirse, la sala")

-- error al inscribirse
H.reset()
script.tournament_list_open = {{room_id = "o9", title = "X", format = "single_elim", seeding = "random", best_of = 1, bet = 0, max_players = 8, players = 1,
    pot = 0, payout = "winner", show_seconds = 180, joined = false, host = {user_id = H.uuid(2), username = "ana", display_name = "Ana"}}}
script.tournament_mine = {}
S.enter(app, {}); H.frames(3)
script.tournament_join = {__error = "room_full"}
H.press("tw_join1")
eq(S.view, "hub", "con error se queda en la lista")
ok(app.lastNotice and app.lastNotice:find("completo"), "avisa de que está completo")

-- 2. Crear ----------------------------------------------------------------------------------------------------------------
H.reset()
script.tournament_list_open = {}; script.tournament_mine = {}
S.enter(app, {}); H.frames(3)
ok(H.press("tw_new"), "pulsar Crear torneo")
eq(S.view, "create", "formulario")
S.form.title.text = "Copa de prueba"
ok(H.press("tw_f4"), "elegir Suizo")
ok(H.press("tw_s2"), "sembrado por puntuación")
ok(H.press("tw_b2"), "mejor de 3")
ok(H.press("tw_pl_p"), "una plaza más")
ok(H.press("tw_bet_p"), "subir la cuota")
ok(H.press("tw_po2"), "reparto podio")
ok(H.press("tw_pub"), "privado")
ok(H.press("tw_sh_p"), "más plazo")
ok(H.press("tw_fo_p"), "más faltas")
script.tournament_create = function(args) return roomState() end
ok(H.press("tw_create"), "pulsar Crear")
local c = H.callsOf("tournament_create")[1]
ok(c ~= nil, "se llama a tournament_create")
eq(c.rules.format, "swiss", "formato enviado")
eq(c.rules.seeding, "rating", "sembrado enviado")
eq(c.rules.best_of, 3, "mejor de enviado")
eq(c.max_players, 9, "plazas enviadas")
eq(c.bet, 10, "cuota enviada")
eq(c.config.title, "Copa de prueba", "nombre enviado")
eq(c.config.payout, "podium", "reparto enviado")
eq(c.config.public, false, "privado enviado")
eq(c.config.show_seconds, 300, "plazo enviado")
eq(c.config.max_forfeits, 3, "faltas enviadas")
eq(S.view, "room", "tras crear, la sala")

-- error al crear
H.reset()
script.tournament_list_open = {}; script.tournament_mine = {}
S.enter(app, {}); H.frames(3); H.press("tw_new")
script.tournament_create = {__error = "insufficient_gold"}
H.press("tw_create")
eq(S.view, "create", "con error se queda en el formulario")
ok(S.msg and S.msg:find("oro"), "dice que falta oro")

-- 3. Sala ----------------------------------------------------------------------------------------------------------------
H.reset()
script.room_state = roomState()
S.enter(app, {room_id = "r1"}); H.frames(3)
eq(S.view, "room", "abre la sala por room_id")
ok(not H.hasButton("tw_start"), "un invitado no ve «Empezar»")
script.room_set_ready = {ok = true}
ok(H.press("tw_ready"), "pulsar Estoy listo")
eq(H.callsOf("room_set_ready")[1].ready, false, "room_set_ready: yo ya estaba listo, se quita")
-- como anfitrión
H.reset()
local st = roomState(); st.room.host = ME
script.room_state = st
S.enter(app, {room_id = "r1"}); H.frames(3)
ok(H.hasButton("tw_start"), "el anfitrión ve «Empezar»")
H.press("tw_kick")
local tdata = H.tournamentData("single_elim", 8, 2)
script.tournament_start = {room = st.room, members = st.members, tournament_id = "t1", removed = {{user_id = "x", reason = "not_ready"}}}
script.tournament_get = tdata
ok(H.press("tw_start"), "pulsar Empezar")
local ts = H.callsOf("tournament_start")[1]
eq(ts.room_id, "r1", "tournament_start con la sala")
eq(ts.kick_unready, true, "quitar a los no listos")
eq(S.view, "play", "tras empezar, el cuadro")
ok(#H.callsOf("tournament_get") >= 1, "pide el cuadro")
ok(app.lastNotice and app.lastNotice:find("1"), "avisa de los que se quitaron")

-- 4. Cuadro y mi partida -------------------------------------------------------------------------------------------------
H.reset()
local function playAt(fmt, n, idx)
    script.tournament_get = H.tournamentData(fmt, n, idx)
    S.enter(app, {tournament_id = "t1", room_id = "r1"}); H.frames(10)
end
playAt("single_elim", 8, 2)       -- primera ronda en juego (yo juego: hay «my»)
eq(S.view, "play", "abre el torneo")
ok(S.t and S.t.my ~= nil, "tengo partida")
ok(H.hasButton("tw_enter"), "botón para entrar a mi partida")
script.tournament_checkin = {ok = true}
ok(H.press("tw_enter"), "pulsar Entrar a mi partida")
local ck = H.callsOf("tournament_checkin")[1]
eq(ck and ck.match_id, S.t.my.match_id, "se presenta con la partida")
ok(app.wentTo ~= nil, "se abre la escena de duelo")
eq(app.wentTo and app.wentTo[1], "duel", "escena de duelo")
local a = app.wentTo and app.wentTo[2] or {}
eq(a.match_id, S.t.my.match_id, "match_id al duelo")
eq(a.tournament, true, "marca de torneo")
eq(a.back, "tournament", "vuelve al torneo")
eq(a.back_args and a.back_args.tournament_id, "t1", "datos para reanudar")
eq(a.opponent, S.t.my.opponent, "rival")

-- sin escena de duelo en la rama: no se presenta y avisa
H.reset()
package.loaded["online"].SCENES = {"login", "online_menu", "tournament"}
playAt("single_elim", 8, 2)
script.tournament_checkin = {ok = true}
H.press("tw_enter")
eq(#H.callsOf("tournament_checkin"), 0, "sin duelo no hay checkin")
ok(app.lastNotice and app.lastNotice:find("duelo"), "avisa de que no hay pantalla de duelo")
package.loaded["online"].SCENES = {"login", "online_menu", "tournament", "duel"}

-- 5. Avance automático y animación -------------------------------------------------------------------------------------------
for _, case in ipairs({{"single_elim", 8}, {"double_elim", 8}, {"double_elim", 11}, {"groups_then_elim", 8}, {"swiss", 8}, {"round_robin", 6}}) do
    local fmt, n = case[1], case[2]
    H.reset()
    local fx = H.fixture(fmt, n)
    local tl = fx.timeline
    script.tournament_get = H.tournamentData(fmt, n, 1)
    S.enter(app, {tournament_id = "t1", room_id = "r1"}); H.frames(10)
    for i = 2, #tl do
        script.tournament_get = H.tournamentData(fmt, n, i)
        S.pollT = 0
        H.frames(1)
        -- se anima hasta terminar; se dibuja cada 6 fotogramas para comprobar que no falla
        local guard = 0
        while D.busy(S.dv) and guard < 4000 do
            H.frames(1, 1 / 60)
            if guard % 6 == 0 then H.draw() end
            guard = guard + 1
        end
        ok(guard < 4000, string.format("%s n=%d paso %d: la animación termina", fmt, n, i))
        H.frames(3)
        -- el cuadro enseñado coincide con el del servidor
        local want, got = tl[i], S.dv.display
        local same = got ~= nil
        if same then
            local idx = Model.index(got)
            for _, r in ipairs(want.rounds) do
                for _, m in ipairs(r.matches) do
                    local g = idx[m.id] and idx[m.id].m
                    if not g or g.status ~= m.status or g.winner ~= m.winner or g.a ~= m.a or g.b ~= m.b then
                        same = false
                        print(string.format("   diferencia en %s: %s/%s vs %s/%s", m.id, tostring(g and g.status), tostring(g and g.winner), m.status, tostring(m.winner)))
                    end
                end
            end
        end
        ok(same, string.format("%s n=%d paso %d: el cuadro enseñado coincide con el del servidor", fmt, n, i))
    end
    ok(app.modal ~= nil, string.format("%s n=%d: sale la pantalla de campeón", fmt, n))
    if app.modal then H.draw() end
end

-- 6. Servidor dice «stale»: se empuja el avance ------------------------------------------------------------------------------
H.reset()
local d = H.tournamentData("single_elim", 8, 1)
d.stale = true
script.tournament_get = d
S.enter(app, {tournament_id = "t1", room_id = "r1"}); H.frames(5)
ok(#H.callsOf("advance") >= 1, "con stale se llama a advance")

-- 7. Abrir un torneo terminado enseña al campeón ---------------------------------------------------------------------------
H.reset()
playAt("double_elim", 8, nil)
ok(app.modal ~= nil, "torneo terminado: pantalla de campeón")
H.draw()

print(string.format("Pruebas de la escena: %d comprobaciones, %d fallos", count, fails))
os.exit(fails == 0 and 0 or 1)
