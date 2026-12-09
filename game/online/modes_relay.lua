-- Entrada del modo RELEVOS en el registro de modos (online/modes.lua) y sus normas editables.
--
-- Funciona igual con el registro mínimo de esta rama y con el completo del menú online (usa solo M.field y M.define).
-- init.lua lo carga al registrar las escenas; si prefieres, llámalo a mano: require("online.modes_relay").
--
-- Normas editables de la sala (todas las valida y limpia el servidor, supabase/migrations/0004 y 0012):
--   win          «Victoria»: team_hp (vida total del equipo), rounds (rondas ganadas) o last_table (última mesa en pie).
--   team_hp      «Vida del equipo» (20-400): se reparte a partes iguales entre los héroes del equipo (solo con team_hp).
--   rounds       «Rondas» (1-20): tope de rondas; con win = rounds gana quien más rondas lleve.
--   rotate_seconds «Relevo» (0 o 15-90 s, por defecto 25): cada cuánto gira el servidor a todos a la vez, aunque estén
--                a mitad de turno (relevo por reloj). 0 = relevo clásico: se gira cuando todas las mesas acaban sus turnos.
--                Con el reloj, una ronda son 3 relevos (para puntuar y para el tope de rondas).
--   round_turns  «Turnos por ronda» (1-4): turnos que juega cada silla antes de girar (solo en el relevo clásico).
--   rotation     «Rotación»: auto (cíclica con 2 mesas, al azar con más), fixed (cada equipo gira un puesto, en sentido
--                contrario) o random (saltos al azar sin repetir pareja).
--   turn_seconds «Tiempo por turno» (15-300 s; el servidor recorta lo que no cabe).
--   bet          «Apuesta de oro»: cada jugador bloquea la suya y el equipo ganador se reparte el bote.
-- Tamaño de los equipos: al crear la sala max_players = 2 x jugadores por equipo (de 2 a 6; mínimo 4 jugadores en total),
-- por eso el registro marca players.perTeam y step = 2. Los equipos se eligen en la sala (room_set_team) y deben quedar
-- iguales para empezar (el servidor devuelve invalid_teams si no).
local M = require("online.modes")

M.field("rotate_seconds", {label = "Relevo", default = 25,
    options = {{0, "Al acabar los turnos"}, {15, "15 s"}, {20, "20 s"}, {25, "25 s"}, {30, "30 s"},
                    {45, "45 s"}, {60, "60 s"}, {90, "90 s"}}})
M.field("round_turns", {label = "Turnos por ronda", default = 2,
    options = {{1, "1 turno"}, {2, "2 turnos"}, {3, "3 turnos"}, {4, "4 turnos"}},
    when = function(r) return (r.rotate_seconds or 25) == 0 end})
M.field("rotation", {label = "Rotación", default = "auto",
    options = {{"auto", "Automática"}, {"fixed", "Giro fijo"}, {"random", "Al azar"}}})

M.define("relay", {
    label = "Relevos", icon = "swap", min = 4, max = 12,
    desc = "Dos equipos, varias mesas de duelo. Cada pocos segundos, ¡relevo!: todos giran a la vez y sigues la partida de tu compañero.",
    players = {min = 4, max = 12, default = 4, step = 2, perTeam = true},
    entries = {"create", "join", "quick"}, scene = {"relay", "online_relay"},
    queue = "relay", queueScene = "ranked_queue", quickTop = false,
    quickLabel = "Relevos rápidos", quickSub = "Con jugadores o bots",
    quickDesc = "Entras en la cola de relevos: te juntamos con otros jugadores y, si no hay, los bots completan los dos equipos.",
    rules = {win = "team_hp", rounds = 5, team_hp = 80, rotate_seconds = 25, round_turns = 2, rotation = "auto", turn_seconds = 90},
    fields = {"win", "rounds", "team_hp", "rotate_seconds", "round_turns", "rotation", "turn_seconds", "deck_rule", "poker_deck", "max_rarity",
              "allow_mods", "bet"},
})

return M
