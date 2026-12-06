-- Semillas de expedición: texto corto legible y generadores de azar derivados de él.
-- Todo lo que decide la expedición (mapa, rivales, recompensas, tiendas, sucesos, hoguera) sale de
-- generadores propios, separados del azar visual (love.math.random) y del azar del combate.
local Sd = {}

-- Sin 0, O, 1, I ni L: se leen y se dictan sin dudas.
Sd.ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
Sd.LEN = 8
Sd.MAXLEN = 12

local function hasRng()
    return love and love.math and love.math.newRandomGenerator ~= nil
end

-- Texto escrito o pegado -> semilla: mayúsculas, solo letras y números, O=0, I=L=1, hasta MAXLEN.
-- Devuelve "" si no queda nada (se generará una al azar).
function Sd.normalize(text)
    local s = tostring(text or ""):upper():gsub("[^A-Z0-9]", "")
    s = s:gsub("O", "0")
    s = s:gsub("[IL]", "1")
    return s:sub(1, Sd.MAXLEN)
end

-- Semilla nueva al azar (8 caracteres del alfabeto sin ambiguos).
function Sd.random()
    local rand = (love and love.math and love.math.random) or math.random
    local out = {}
    local n = #Sd.ALPHABET
    for i = 1, Sd.LEN do
        local k = rand(n)
        out[i] = Sd.ALPHABET:sub(k, k)
    end
    return table.concat(out)
end

-- Para mostrarla: ABCD-EFGH.
function Sd.format(seed)
    seed = seed or ""
    if #seed == Sd.LEN then return seed:sub(1, 4) .. "-" .. seed:sub(5) end
    return seed
end

-- Hash de texto a dos enteros de 32 bits (solo con multiplicaciones y módulos exactos en doble precisión).
local function hash2(str)
    local h1, h2 = 5381, 52711
    for i = 1, #str do
        local b = str:byte(i)
        h1 = (h1 * 33 + b) % 4294967296
        h2 = (h2 * 131 + b + i) % 4294967291
    end
    for _ = 1, 3 do
        h1 = (h1 * 1000003 + h2 + 12345) % 4294967296
        h2 = (h2 * 999983 + h1 + 54321) % 4294967291
    end
    return h1, h2
end
Sd.hash = hash2

local function key(seed, ...)
    local parts = {tostring(seed)}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    return table.concat(parts, "|")
end

-- Generador nuevo derivado de la semilla y de una etiqueta (p. ej. "map", 2). nil si no hay love.math.
function Sd.gen(seed, ...)
    if not hasRng() then return nil end
    local lo, hi = hash2(key(seed, ...))
    return love.math.newRandomGenerator(lo, hi)
end

-- Estado inicial (texto guardable) del generador derivado.
function Sd.state(seed, ...)
    local g = Sd.gen(seed, ...)
    return g and g:getState() or nil
end

-- Generador recuperado de un estado guardado.
function Sd.restore(state)
    if not hasRng() or type(state) ~= "string" then return nil end
    local g = love.math.newRandomGenerator()
    if not pcall(g.setState, g, state) then return nil end
    return g
end

return Sd
