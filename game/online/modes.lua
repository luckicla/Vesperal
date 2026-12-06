-- Registro de modos online (VERSIÓN MÍNIMA de la rama o2-torneos: solo trae el modo «tournament»).
-- NOTA PARA LA FUSIÓN: la parte del menú tiene su propio online/modes.lua, completo (duelo, ranked, cooperativo, relevos, todos
-- contra todos y torneos), con la misma interfaz (defs, define, get, list, field, hasScene, sceneName, available, open,
-- defaultRules, maxPlayers). Al fusionar hay que QUEDARSE CON EL DEL MENÚ: la escena de torneos ya completa su entrada
-- sola al cargarse (scenes/tournament.lua llama a define("tournament", ...)), así que no hay que copiar nada de aquí.
--
-- Entrada de torneos: reglas formato, sembrado, plazas (max_players 4 a 32), cuota (apuesta) y mejor de.
local M = {}

M.MAX_BET = 1000
M.order = {"tournament"}
M.defs = {}

-- Normas editables (misma forma que en el registro del menú): options = {{valor, "texto"}, ...}; kind = "bet" para la cuota.
M.FIELDS = {
    format  = {label = "Formato", options = {{"single_elim", "Eliminación directa"}, {"double_elim", "Doble eliminación"},
                {"round_robin", "Todos contra todos"}, {"swiss", "Suizo"}, {"groups_then_elim", "Grupos y eliminatoria"}}, default = "single_elim"},
    seeding = {label = "Sembrado", options = {{"random", "Al azar"}, {"rating", "Por puntuación"}}, default = "random"},
    best_of = {label = "Mejor de", options = {{1, "1 duelo"}, {3, "3 duelos"}, {5, "5 duelos"}}, default = 1},
    bet     = {label = "Cuota de inscripción", kind = "bet", default = 0},
}

M.defs.tournament = {
    id = "tournament", label = "Torneos", icon = "crown", min = 4, max = 32,
    desc = "De 4 a 32 jugadores con cuadro animado. Eliminación, liguilla, suizo o grupos; sembrado al azar o por puntuación.",
    players = {min = 4, max = 32, default = 8},        -- plazas
    entries = {"create", "join"}, scene = {"tournament", "online_tournament"},
    hub = "tournament",                                  -- la escena trae su propia lista, creación e inscripción
    rules = {format = "single_elim", seeding = "random", best_of = 1},
    fields = {"format", "seeding", "best_of", "bet"},
}

local function copy(t)
    local r = {}
    for k, v in pairs(t) do r[k] = type(v) == "table" and copy(v) or v end
    return r
end
M.copy = copy

function M.field(key, def) M.FIELDS[key] = def end

function M.define(id, patch)
    local d = M.defs[id]
    if not d then
        d = {id = id, label = id, icon = "question", min = 2, max = 2, entries = {"create", "join"}, rules = {}, fields = {},
            players = {min = 2, max = 2, default = 2}, desc = ""}
        M.defs[id] = d
        M.order[#M.order + 1] = id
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

local function hasScene(name)
    local ok, On = pcall(require, "online")
    if not ok or type(On) ~= "table" then return false end
    return On.hasScene and On.hasScene(name) or false
end
M.hasScene = hasScene

-- Nombre de la escena registrada para el modo (o nil).
function M.sceneName(def)
    if type(def) == "string" then def = M.defs[def] end
    if not def or def.soon then return nil end
    local s = def.scene
    if type(s) == "string" then return hasScene(s) and s or nil end
    if type(s) == "table" then for _, n in ipairs(s) do if hasScene(n) then return n end end end
    return nil
end

function M.available(def) return M.sceneName(def) ~= nil end

-- Abre la escena del modo con el estado de la sala (lo que devuelve room_state / room_start).
function M.open(app, state, back)
    state = state or {}
    local room = state.room or {}
    local name = M.sceneName(room.mode)
    if not name then return false end
    app:go(name, {mode = room.mode, room = room, members = state.members, state = state, match_id = state.match_id,
        tournament_id = state.tournament_id, my_match_id = state.my_match_id, room_id = room.id, back = back or "online_menu"})
    return true
end

function M.defaultRules(id)
    local d = M.defs[id]
    return d and copy(d.rules or {}) or {}
end

function M.maxPlayers(id, n)
    local d = M.defs[id]
    local p = d and d.players or {min = 2, max = 2, default = 2}
    n = n or p.default or p.max
    return math.max(p.min, math.min(p.max, n))
end

return M
