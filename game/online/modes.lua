-- Registro mínimo de modos online (versión de la rama o2-coop).
--
-- NOTA PARA LA FUSIÓN: el agente del menú online tiene su propio online/modes.lua, completo (duelo, ranked, cooperativo,
-- relevos, todos contra todos y torneos, con la sala previa y las normas editables). Al fusionar hay que QUEDARSE CON EL
-- SUYO: este archivo solo existe para que el modo cooperativo tenga su entrada registrada en esta rama, y ofrece el mismo
-- subconjunto de API (M.field, M.define, M.get, M.list, M.defaultRules, M.maxPlayers, M.FIELDS, M.defs).
-- Con el modes.lua del menú no hace falta tocar nada: busca la escena "coop" y online/scenes/coop.lua es un alias de
-- online/scenes/coop_game.lua (la escena de partida del cooperativo).
--
-- Una norma editable (M.field) es una fila de la sala previa: label, options = {{valor, "texto"}, ...}, default.
-- Un modo (M.define) trae: label, desc, icon (un icono que YA existe en art/iconos), players = {min, max, default},
-- entries (create/join/quick), scene (nombre de la escena de partida), rules (normas por defecto que se envían al
-- crear la sala) y fields (normas que muestra la sala previa, en ese orden).
local M = {}

M.order = {"coop"}
M.defs = {}

M.FIELDS = {
    turn_seconds = {label = "Tiempo por turno", options = {{30, "30 s"}, {45, "45 s"}, {60, "60 s"}, {90, "90 s"},
                    {120, "120 s"}, {180, "180 s"}, {300, "300 s"}}, default = 90},
    deck_rule    = {label = "Mazo", options = {{"own", "El mío"}, {"random", "Aleatorio"}}, default = "own"},
    difficulty   = {label = "Dificultad", options = {{"Aprendiz", "Aprendiz"}, {"Normal", "Normal"}, {"Experto", "Experto"}}, default = "Normal"},
    acts         = {label = "Actos", options = {{1, "1 acto"}, {2, "2 actos"}, {3, "3 actos"}}, default = 1},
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

M.define("coop", {
    label = "Cooperativo", icon = "shield",
    desc = "De 2 a 4 jugadores contra una expedición con jefes más duros: doble línea de carriles, más maná y varias fases.",
    players = {min = 2, max = 4, default = 4},
    entries = {"create", "join"}, scene = "coop_game",
    rules = {difficulty = "Normal", acts = 1, deck_rule = "own", turn_seconds = 90},
    fields = {"difficulty", "acts", "turn_seconds", "deck_rule"},
})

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
