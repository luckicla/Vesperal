-- Registro de modos online: UNA tabla modo -> definición. El selector de modos del menú (online/modepanel.lua), la sala
-- previa y la cola leen de aquí.
--
-- Para enganchar un modo (ver README.md, «Modos»):
--   1. Crea tu escena de partida en scenes/<nombre>.lua y añade <nombre> a Online.SCENES (init.lua).
--   2. Si el nombre es el de la lista de abajo (duel, coop, relay, ffa, tournament) no hay que hacer nada más:
--      el modo es jugable en cuanto la escena se carga (si no se carga, el error queda en Online.errors y en
--      online_errores.log, y su botón sale desactivado). Si usas otro nombre:
--          require("online.modes").define("coop", {scene = "mi_escena_coop"})      -- una línea
--   3. Para añadir normas propias del modo a la sala previa:
--          local M = require("online.modes")
--          M.field("mi_norma", {label = "Mi norma", options = {{1, "Uno"}, {2, "Dos"}}, default = 1})
--          M.define("relay", {fields = {"win", "rounds", "mi_norma"}})   -- (la lista sustituye a la anterior)
--   La sala previa abre tu escena con app:go(scene, args); args = {mode, room, members, state, match_id,
--   tournament_id, my_match_id, back = "menu"} (state = lo que devuelve room_state; «menu» es el menú de Vesperal Online).
require("online.i18n")
local M = {}

M.MAX_BET = 1000        -- tope de apuesta del servidor por defecto (server_config.max_bet); el servidor manda
M.order = {"duel", "ranked", "coop", "relay", "ffa", "tournament"}
M.defs = {}

-- Normas editables --------------------------------------------------------------------------------
-- options = {{valor, "texto"}, ...}; valor false = «sin definir» (la norma no se envía). kind = "switch" para sí/no.
-- when(rules) decide si la fila se muestra. Los textos se traducen en lang_en_online_menu.lua.
local function range(lo, hi, step, fmt)
    local t = {}
    for v = lo, hi, step or 1 do t[#t + 1] = {v, fmt and string.format(fmt, v) or tostring(v)} end
    return t
end

M.FIELDS = {
    best_of      = {label = "Mejor de", options = {{1, "1 duelo"}, {3, "3 duelos"}, {5, "5 duelos"}}, default = 1},
    hp           = {label = "Vida inicial", options = {{false, "Normal"}, {20, "20"}, {30, "30"}, {40, "40"}, {60, "60"},
                    {80, "80"}, {100, "100"}, {150, "150"}}, default = false},
    turn_seconds = {label = "Tiempo por turno", options = {{30, "30 s"}, {45, "45 s"}, {60, "60 s"}, {90, "90 s"},
                    {120, "120 s"}, {180, "180 s"}, {300, "300 s"}}, default = 90},
    -- «draft» existe en el contrato pero el servidor aún lo rechaza (deck_rule_not_supported): no se ofrece
    -- «own»: cada jugador elige el suyo en la sala (online/loadout.lua); cualquier otro valor lo fija para todos
    deck_rule    = {label = "Mazo", options = {{"own", "Cada uno el suyo"}, {"random", "Aleatorio"}}, default = "own"},
    poker_deck   = {label = "Baraja de póker", options = {{"own", "Cada uno la suya"}, {"clasica", "Clásica"}}, default = "own"},
    max_rarity   = {label = "Rareza máxima", options = {{1, "Común"}, {2, "Rara"}, {3, "Mítica"}, {4, "Arcano"}}, default = 4},
    allow_mods   = {label = "Permitir mods", kind = "switch", default = true},
    bet          = {label = "Apuesta de oro", kind = "bet", default = 0},
    -- cooperativo
    difficulty   = {label = "Dificultad", options = {{"Aprendiz", "Aprendiz"}, {"Normal", "Normal"}, {"Experto", "Experto"}}, default = "Normal"},
    acts         = {label = "Actos", options = {{1, "1 acto"}, {2, "2 actos"}, {3, "3 actos"}}, default = 1},
    -- relevos
    win          = {label = "Victoria", options = {{"team_hp", "Vida de equipo"}, {"rounds", "Por rondas"}, {"last_table", "Última mesa"}}, default = "team_hp"},
    rounds       = {label = "Rondas", options = range(1, 20, 1), default = 5, when = function(r) return r.win == "rounds" end},
    team_hp      = {label = "Vida del equipo", options = range(20, 400, 20), default = 80, when = function(r) return (r.win or "team_hp") == "team_hp" end},
    -- torneos
    format       = {label = "Formato", options = {{"single_elim", "Eliminación directa"}, {"double_elim", "Doble eliminación"},
                    {"round_robin", "Todos contra todos"}, {"swiss", "Suizo"}, {"groups_then_elim", "Grupos y eliminatoria"}}, default = "single_elim"},
    seeding      = {label = "Sembrado", options = {{"random", "Al azar"}, {"rating", "Por puntuación"}}, default = "random"},
    -- relevos (servidor: 0020_relay.sql y 0029_relevos_reloj.sql). rotate_seconds: cada cuánto giran todos a la vez
    -- (0 = el relevo clásico: cuando todas las mesas acaban sus turnos); round_turns solo cuenta en el clásico.
    rotate_seconds = {label = "Relevo", options = {{0, "Al acabar los turnos"}, {15, "15 s"}, {20, "20 s"}, {25, "25 s"}, {30, "30 s"},
                    {45, "45 s"}, {60, "60 s"}, {90, "90 s"}}, default = 25},
    round_turns  = {label = "Turnos por ronda", options = {{1, "1 turno"}, {2, "2 turnos"}, {3, "3 turnos"}, {4, "4 turnos"}}, default = 2,
                    when = function(r) return (r.rotate_seconds or 25) == 0 end},
    rotation     = {label = "Rotación", options = {{"auto", "Automática"}, {"fixed", "Giro fijo"}, {"random", "Al azar"}}, default = "auto"},
    -- todos contra todos (servidor: 0021_ffa.sql; reglas en logic/ffa.lua)
    guard_pct    = {label = "Guardia", options = range(20, 100, 10, "%d %%"), default = 40},
    bounty       = {label = "Botín al eliminar", kind = "switch", default = true},
    target       = {label = "Objetivo", options = {{"free", "Libre"}, {"ring", "Siguiente jugador"}}, default = "free"},
    sudden_round = {label = "Muerte súbita desde la ronda", options = (function()
                        local t = {{false, "Automática"}}
                        for v = 4, 30 do t[#t + 1] = {v, tostring(v)} end
                        return t
                    end)(), default = false},
}

-- Añade o cambia una norma editable (para modos nuevos).
function M.field(key, def) M.FIELDS[key] = def end

-- Definiciones ------------------------------------------------------------------------------------
-- label/desc: textos del menú. icon: nombre de un icono que YA existe en art/iconos. players: límites del servidor
-- (step: de cuánto en cuánto sube; perTeam: se muestra también el tamaño de cada equipo). entries: qué abre el modo.
-- queue: modo de cola para la partida rápida (quickTop = false: no sale en la fila de arriba del menú Jugar, solo dentro del modo). rules: normas que se envían al crear. fields: normas de la sala previa.
-- scene: nombre de la escena de partida (o lista de candidatas; vale la primera que exista).
local BASE = {"hp", "turn_seconds", "deck_rule", "poker_deck", "max_rarity", "allow_mods", "bet"}
local function with(first, extra)
    local t = {}
    for _, k in ipairs(first or {}) do t[#t + 1] = k end
    for _, k in ipairs(BASE) do t[#t + 1] = k end
    for _, k in ipairs(extra or {}) do t[#t + 1] = k end
    return t
end

local DEFAULTS = {
    duel = {
        label = "Duelo", icon = "swords", min = 2, max = 2,
        desc = "Un contra uno con tu mazo. Crea una sala con tus normas, entra con un código o busca rival al instante.",
        players = {min = 2, max = 2, default = 2},
        entries = {"create", "join", "quick"}, queue = "duel", queueScene = "ranked_queue", scene = {"duel", "online_duel"},
        quickLabel = "Duelo rápido", quickSub = "Rival al instante",
        quickDesc = "Entras ya en la cola y te emparejamos con otro jugador al instante, con tu mazo online.",
        rules = {best_of = 1, turn_seconds = 90, deck_rule = "own", poker_deck = "own", max_rarity = 4, allow_mods = true},
        fields = with({"best_of"}),
    },
    ranked = {
        label = "Ranked", icon = "star", min = 2, max = 2, fixed = true,
        desc = "Duelo clasificatorio con puntuación Elo y ligas de Bronce a Eclipse. Normas fijas, sin apuesta ni mods.",
        players = {min = 2, max = 2, default = 2},
        entries = {"quick"}, queue = "ranked", queueScene = "ranked_queue", scene = {"duel", "online_duel"},
        quickLabel = "Clasificatoria", quickSub = "Elo y ligas",
        quickDesc = "Rival de tu nivel al instante. Puntuación Elo y ligas de Bronce a Eclipse; normas fijas, sin apuesta.",
        rules = {},
        fields = {"best_of", "turn_seconds", "deck_rule", "poker_deck", "max_rarity", "allow_mods", "bet"},
    },
    coop = {
        label = "Cooperativo", icon = "shield", min = 2, max = 4,
        desc = "De 2 a 4 jugadores contra una expedición con jefes más duros: doble línea de carriles, más maná y varias fases.",
        players = {min = 2, max = 4, default = 4},
        entries = {"create", "join", "quick"}, scene = {"coop", "online_coop"},
        queue = "coop", queueScene = "ranked_queue", quickTop = false,
        quickLabel = "Expedición rápida", quickSub = "Con jugadores o bots",
        quickDesc = "Entras en la cola del cooperativo: te juntamos con otros jugadores y, si no hay, te acompañan bots hasta completar la partida.",
        rules = {difficulty = "Normal", acts = 1, deck_rule = "own", turn_seconds = 90},
        fields = with({"difficulty", "acts"}),
    },
    relay = {
        label = "Relevos", icon = "swap", min = 4, max = 12,
        desc = "Dos equipos, varias mesas de duelo. Cada pocos segundos, ¡relevo!: todos giran a la vez y sigues la partida de tu compañero.",
        players = {min = 4, max = 12, default = 4, step = 2, perTeam = true},
        entries = {"create", "join", "quick"}, scene = {"relay", "online_relay"},
        queue = "relay", queueScene = "ranked_queue", quickTop = false,
        quickLabel = "Relevos rápidos", quickSub = "Con jugadores o bots",
        quickDesc = "Entras en la cola de relevos: te juntamos con otros jugadores y, si no hay, los bots completan los dos equipos.",
        rules = {win = "team_hp", rounds = 5, team_hp = 80, rotate_seconds = 25, round_turns = 2, rotation = "auto", turn_seconds = 90},
        fields = with({"win", "rounds", "team_hp", "rotate_seconds", "round_turns", "rotation"}),
    },
    ffa = {
        label = "Todos contra todos", icon = "skull", min = 3, max = 8,
        desc = "De 3 a 8 jugadores, cada uno con su mesa. Cada turno eliges a quién atacas. Gana el último en pie.",
        players = {min = 3, max = 8, default = 4},
        entries = {"create", "join", "quick"}, scene = {"ffa", "online_ffa"},
        queue = "ffa", queueScene = "ranked_queue", quickTop = false,
        quickLabel = "Todos contra todos rápido", quickSub = "Con jugadores o bots",
        quickDesc = "Entras en la cola de todos contra todos: te juntamos con otros jugadores y, si no hay, los bots completan la mesa.",
        rules = {guard_pct = 40, bounty = true, target = "free"},
        fields = with({"guard_pct", "bounty", "target", "sudden_round"}),
    },
    tournament = {
        label = "Torneos", icon = "crown", min = 4, max = 32,
        desc = "De 4 a 32 jugadores con cuadro animado. Eliminación, liguilla, suizo o grupos; sembrado al azar o por puntuación.",
        players = {min = 4, max = 32, default = 8},
        entries = {"create", "join"}, scene = {"tournament", "online_tournament"},
        hub = "tournament",          -- la escena trae su propia lista, creación, inscripción y cuadro: el menú la abre directa
        rules = {format = "single_elim", seeding = "random", best_of = 1},
        fields = with({"format", "seeding", "best_of"}),
    },
}

local function copy(t)
    local r = {}
    for k, v in pairs(t) do r[k] = type(v) == "table" and copy(v) or v end
    return r
end

for id, d in pairs(DEFAULTS) do M.defs[id] = d; d.id = id end

-- Crea o actualiza un modo. Los campos que pases sustituyen a los actuales (las listas se reemplazan enteras).
function M.define(id, patch)
    local d = M.defs[id]
    if not d then
        d = {id = id, label = id, icon = "question", min = 2, max = 2, entries = {"create", "join"}, rules = {}, fields = BASE,
            players = {min = 2, max = 2, default = 2}, desc = ""}
        M.defs[id] = d
        local known = false
        for _, k in ipairs(M.order) do if k == id then known = true end end
        if not known then M.order[#M.order + 1] = id end
    end
    for k, v in pairs(patch or {}) do d[k] = v end
    d.id = id
    return d
end

function M.get(id) return M.defs[id] end

function M.list()
    local out = {}
    for _, id in ipairs(M.order) do if M.defs[id] then out[#out + 1] = M.defs[id] end end
    return out
end

-- Escenas ------------------------------------------------------------------------------------------
local function hasScene(name)
    local ok, On = pcall(require, "online")
    if not ok or type(On) ~= "table" then return false end
    return On.hasScene and On.hasScene(name) or false
end
M.hasScene = hasScene

-- Nombre de la escena de partida registrada para el modo (o nil).
function M.sceneName(def)
    if type(def) == "string" then def = M.defs[def] end
    if not def then return nil end
    local s = def.scene
    if type(s) == "string" then return hasScene(s) and s or nil end
    if type(s) == "table" then for _, n in ipairs(s) do if hasScene(n) then return n end end end
    return nil
end

-- ¿Se puede jugar (su escena de partida se ha cargado y está registrada)?
function M.available(def)
    return M.sceneName(def) ~= nil
end

-- Abre la escena del modo con el estado de la sala (lo que devuelve room_state / room_start).
function M.open(app, state, back)
    state = state or {}
    local room = state.room or {}
    local mode = room.mode
    local name = M.sceneName(mode)
    if not name then return false end
    app:go(name, {mode = mode, room = room, members = state.members, state = state, match_id = state.match_id,
        tournament_id = state.tournament_id, my_match_id = state.my_match_id, room_id = room.id, back = back or "menu"})
    return true
end

-- Normas por defecto de un modo para crear sala (copia).
function M.defaultRules(id)
    local d = M.defs[id]
    return d and copy(d.rules or {}) or {}
end

-- Jugadores máximos al crear la sala (limitados a lo que admite el modo).
function M.maxPlayers(id, n)
    local d = M.defs[id]
    local p = d and d.players or {min = 2, max = 2, default = 2}
    n = n or p.default or p.max
    return math.max(p.min, math.min(p.max, n))
end

M.copy = copy

return M
