-- Registro de modos online (MÍNIMO: lo amplía la parte del menú; ver README.md).
--
-- Cada modo se describe con una tabla y se registra con `Modes.register(def)`; la sala y el menú leen de aquí el nombre, el
-- icono, cuántos jugadores admite, qué escena abre la partida y qué reglas puede editar el anfitrión. Los modos que añada
-- otra parte solo tienen que llamar a `Modes.register` (el id debe coincidir con `rooms.mode` del servidor).
--
--   def = {
--     id = "ffa", name = "Todos contra todos", desc = "...", icon = "swords" (un PNG de art/iconos),
--     min_players = 3, max_players = 8, bet = true (admite apuesta), scene = "ffa" (escena que lleva la partida),
--     rules = { {key, label, kind = "stepper"|"toggle"|"choice", min, max, step, default, suffix, options, help}, ... },
--   }
--
-- La partida se abre con `Modes.open(app, id, {match_id = ..., room_id = ..., members = ...})`.
local Modes = {}

local list, byId = {}, {}

function Modes.register(def)
    assert(type(def) == "table" and type(def.id) == "string", "modo sin id")
    def.name = def.name or def.id
    def.rules = def.rules or {}
    if byId[def.id] then
        for i, d in ipairs(list) do if d.id == def.id then list[i] = def end end
    else
        list[#list + 1] = def
    end
    byId[def.id] = def
    return def
end

function Modes.get(id) return byId[id] end
function Modes.list() return list end
function Modes.has(id) return byId[id] ~= nil end

-- Reglas por defecto de un modo (solo las que tienen valor fijo; las «automáticas» se omiten y las decide el servidor)
function Modes.defaultRules(id)
    local out = {}
    local def = byId[id]
    if not def then return out end
    for _, r in ipairs(def.rules) do
        if r.default ~= nil then out[r.key] = r.default end
    end
    return out
end

-- Ajusta unas reglas a los límites del modo (el servidor vuelve a limpiarlas: esto es solo para la interfaz)
function Modes.cleanRules(id, rules)
    local out = {}
    local def = byId[id]
    rules = rules or {}
    if not def then return out end
    for _, r in ipairs(def.rules) do
        local v = rules[r.key]
        if v == nil then v = r.default end
        if r.kind == "stepper" and type(v) == "number" then
            v = math.max(r.min or v, math.min(r.max or v, v))
        elseif r.kind == "toggle" then
            if v ~= nil then v = v and true or false end
        elseif r.kind == "choice" then
            local ok = false
            for _, o in ipairs(r.options or {}) do if o[1] == v then ok = true end end
            if not ok then v = r.default end
        end
        if v ~= nil then out[r.key] = v end
    end
    return out
end

-- Abre la escena de la partida de un modo.
function Modes.open(app, id, params)
    local def = byId[id]
    if not def or not def.scene then return false end
    app:go(def.scene, params or {})
    return true
end

-- Modos ------------------------------------------------------------------------------------------------------------
Modes.register({
    id = "ffa",
    name = "Todos contra todos",
    desc = "De 3 a 8 jugadores, cada uno con su mesa. Cada turno eliges a quién atacas. Gana el último en pie.",
    icon = "swords",
    min_players = 3,
    max_players = 8,
    bet = true,
    scene = "ffa",
    rules = {
        {key = "guard_pct", label = "Guardia", kind = "stepper", min = 20, max = 100, step = 10, default = 40, suffix = "%",
            help = "Entre dos turnos de un jugador, los rivales no pueden quitarle más de este porcentaje de su vida máxima con golpes al héroe. Evita que todos ataquen al mismo."},
        {key = "bounty", label = "Botín al eliminar", kind = "toggle", default = true,
            help = "Quien elimina a un rival se cura un poco y roba 2 cartas."},
        {key = "target", label = "Objetivo", kind = "choice", default = "free",
            options = {{"free", "Libre"}, {"ring", "Siguiente jugador"}},
            help = "Libre: cada turno eliges a quién apuntas. Siguiente jugador: siempre atacas al que juega después de ti."},
        {key = "sudden_round", label = "Muerte súbita desde la ronda", kind = "stepper", min = 4, max = 30, step = 1, auto = true,
            help = "Pasada esa ronda, todos pierden vida a la vez y cada ronda más. Sin valor: automática según los jugadores."},
    },
})

return Modes
