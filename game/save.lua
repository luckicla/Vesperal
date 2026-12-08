-- Guardado del perfil (oro, álbum, barajas, opciones y expedición en curso).
local S = {}

local function encode(value)
    local kind = type(value)
    if kind == "boolean" then return value and "T" or "F" end
    if kind == "number" or kind == "string" then
        local raw = kind == "number" and string.format("%.17g", value) or value
        return (kind == "number" and "N" or "S") .. #raw .. ":" .. raw
    end
    if kind ~= "table" then return "F" end
    local items = {}
    for key, entry in pairs(value) do
        local tk = type(key)
        local te = type(entry)
        if (tk == "string" or tk == "number") and te ~= "function" and te ~= "userdata" and te ~= "thread" then
            items[#items+1] = encode(key) .. encode(entry)
        end
    end
    return "{" .. table.concat(items) .. "}"
end

local function decode(raw)
    local pos = 1
    local function read(depth)
        assert(depth < 40 and pos <= #raw)
        local tag = raw:sub(pos, pos)
        pos = pos + 1
        if tag == "T" then return true end
        if tag == "F" then return false end
        if tag == "{" then
            local result = {}
            while raw:sub(pos, pos) ~= "}" do
                local key = read(depth + 1)
                result[key] = read(depth + 1)
            end
            pos = pos + 1
            return result
        end
        assert(tag == "N" or tag == "S")
        local split = assert(raw:find(":", pos, true))
        local size = assert(tonumber(raw:sub(pos, split - 1)))
        assert(size >= 0 and size % 1 == 0 and split + size <= #raw)
        pos = split + size + 1
        local field = raw:sub(split + 1, pos - 1)
        return tag == "N" and assert(tonumber(field)) or field
    end
    local result = read(0)
    assert(pos == #raw + 1 and type(result) == "table")
    return result
end

local function defaults()
    return {version=2, oro=150, collection={}, foils={}, foilStyles={}, fullarts={}, decks={starter=true}, pokerDecks={clasica=true}, mods={}, runs=0, wins=0, best=0, bestEndless=0, stats={},
        options={language="en", master=100, display="Ventana", fps=false, motion=true, particles=true, window="1280 × 720", fullscreen=false, vsync=true,
            music=60, effects=75, difficulty="Normal", speed="Normal", hints=true, bg="Animado"}}
end

local function migrate(data)
    local d = defaults()
    if data.version == 1 then
        d.oro = math.max(150, math.floor(data.gold or 0))
        d.collection = data.collection or {}
        for k, v in pairs(data.decks or {}) do d.decks[k] = v end
        d.wins = data.wins or 0
        d.runs = 1
        for k, v in pairs(data.options or {}) do
            if d.options[k] ~= nil and type(v) == type(d.options[k]) then d.options[k] = v end
        end
        return d
    end
    for k, v in pairs(d) do if data[k] == nil then data[k] = v end end
    for k, v in pairs(d.options) do if data.options[k] == nil then data.options[k] = v end end
    -- expedición guardada antes de las semillas: recibe una (su mapa ya estaba hecho: seedLegacy)
    local run = data.run
    if type(run) == "table" and (type(run.seed) ~= "string" or run.seed == "") then
        run.seed = require("logic.seed").random()
        run.seedLegacy = run.map ~= nil or nil
    end
    return data
end

-- Lee un perfil guardado (perfil.dat, una copia de seguridad...) sin migrarlo; nil si no se puede leer.
function S.decodeRaw(raw)
    if type(raw) ~= "string" then return nil end
    local ok, data = pcall(decode, raw)
    if ok and type(data) == "table" then return data end
end

function S.load()
    for _, name in ipairs({"perfil.dat", "perfil.bak"}) do
        local raw = love.filesystem.read(name)
        if raw then
            local ok, data = pcall(decode, raw)
            if ok and (data.version == 1 or data.version == 2) then return migrate(data) end
        end
    end
    return defaults()
end

function S.write(data)
    local old = love.filesystem.read("perfil.dat")
    if old and pcall(decode, old) then love.filesystem.write("perfil.bak", old) end
    local ok, raw = pcall(encode, data)
    if not ok then return false end
    local written = love.filesystem.write("perfil.dat", raw)
    -- Vesperal Online: avisa a la sincronización (solo si ya está cargada; sin sesión no hace nada)
    local sync = package.loaded["online.sync"]
    if written and sync and sync.onSave then pcall(sync.onSave, data) end
    return written
end

-- Estadísticas del perfil: se crean al vuelo (los perfiles viejos no las tienen).
-- Campos: losses, streak, bestStreak, duels, elites, bosses, goldTotal, packs, time (segundos), fixedSeeds, cardPlays {id=veces},
-- bossKills {id de jefe=veces vencido} (perfiles viejos: vacío).
function S.stats(data)
    local st = data.stats
    if type(st) ~= "table" then st = {}; data.stats = st end
    if type(st.cardPlays) ~= "table" then st.cardPlays = {} end
    if type(st.bossKills) ~= "table" then st.bossKills = {} end
    if st.losses == nil then
        -- perfil anterior: se estima con las expediciones empezadas que ya no están en curso
        local running = (data.run and not data.run.paid) and 1 or 0
        st.losses = math.max(0, (data.runs or 0) - (data.wins or 0) - running)
    end
    -- fixedSeeds: expediciones terminadas con una semilla elegida a mano
    for _, k in ipairs({"streak", "bestStreak", "duels", "elites", "bosses", "goldTotal", "packs", "time", "fixedSeeds"}) do
        if type(st[k]) ~= "number" then st[k] = 0 end
    end
    return st
end

function S.bump(data, key, n)
    local st = S.stats(data)
    st[key] = (st[key] or 0) + (n or 1)
end

S.encode, S.decode = encode, decode
return S
