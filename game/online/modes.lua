-- Registro mínimo de modos online (versión de la rama o2-relevos).
--
-- NOTA PARA LA FUSIÓN: el agente del menú online tiene su propio online/modes.lua, completo (duelo, ranked, cooperativo,
-- relevos, todos contra todos y torneos, con la sala previa y las normas editables). Al fusionar hay que QUEDARSE CON EL
-- SUYO: este archivo solo existe para que el modo relevos tenga su entrada registrada en esta rama, y ofrece el mismo
-- subconjunto de API (M.field, M.define, M.get, M.list, M.defaultRules, M.maxPlayers, M.FIELDS, M.defs). Lo propio de
-- relevos vive en online/modes_relay.lua, que funciona con cualquiera de los dos y se carga desde init.lua.
--
-- Una norma editable (M.field) es una fila de la sala previa: label, options = {{valor, "texto"}, ...} (valor false =
-- «sin definir», la norma no se envía), default, when(rules) para mostrarla solo a veces y kind = "switch" para sí/no.
-- Un modo (M.define) trae: label, desc, icon (un icono que YA existe en art/iconos), players = {min, max, default, step,
-- perTeam}, entries (create/join/quick), scene (nombre de la escena de partida), rules (normas por defecto que se envían
-- al crear la sala) y fields (normas que muestra la sala previa, en ese orden).
local M = {}

M.order = {"relay"}
M.defs = {}

local function range(lo, hi, step)
    local t = {}
    for v = lo, hi, step or 1 do t[#t + 1] = {v, tostring(v)} end
    return t
end

M.FIELDS = {
    turn_seconds = {label = "Tiempo por turno", options = {{30, "30 s"}, {45, "45 s"}, {60, "60 s"}, {90, "90 s"},
                    {120, "120 s"}, {180, "180 s"}, {300, "300 s"}}, default = 90},
    deck_rule    = {label = "Mazo", options = {{"own", "El mío"}, {"random", "Aleatorio"}}, default = "own"},
    poker_deck   = {label = "Baraja de póker", options = {{"own", "La mía"}, {"clasica", "Clásica"}}, default = "own"},
    max_rarity   = {label = "Rareza máxima", options = {{1, "Común"}, {2, "Rara"}, {3, "Mítica"}, {4, "Arcano"}}, default = 4},
    allow_mods   = {label = "Permitir mods", kind = "switch", default = true},
    bet          = {label = "Apuesta de oro", kind = "bet", default = 0},
    win          = {label = "Victoria", options = {{"team_hp", "Vida de equipo"}, {"rounds", "Por rondas"}, {"last_table", "Última mesa"}}, default = "team_hp"},
    rounds       = {label = "Rondas", options = range(1, 20, 1), default = 5, when = function(r) return r.win == "rounds" end},
    team_hp      = {label = "Vida del equipo", options = range(20, 400, 20), default = 80, when = function(r) return (r.win or "team_hp") == "team_hp" end},
}

function M.field(key, def) M.FIELDS[key] = def end

local function copy(t)
    local r = {}
    for k, v in pairs(t) do r[k] = type(v) == "table" and copy(v) or v end
    return r
end
M.copy = copy

function M.define(id, patch)
    local d = M.defs[id]
    if not d then
        d = {id = id, label = id, icon = "question", entries = {"create", "join"}, rules = {}, fields = {},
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

return M
