-- JSON para la capa online: decodificador (el de game/mods.lua si existe; si no, uno
-- propio equivalente) y codificador.
local J = {}

local okM, Mods = pcall(require, "mods")
local base = okM and type(Mods) == "table" and type(Mods.json) == "table"
    and type(Mods.json.decode) == "function" and Mods.json or nil

J.null = base and base.null or setmetatable({}, {__tostring = function() return "null" end})
local null = J.null

-- Marca una tabla vacía (o cualquiera) para que se codifique como lista: json.array({}).
local ARRAY = {}
function J.array(t) return setmetatable(t or {}, ARRAY) end

-- Decodificador de reserva (mismo comportamiento: los null de un objeto se omiten y en una
-- lista quedan como json.null). Lanza error con un mensaje si el texto está mal formado.
local function fallbackDecode(str)
    if type(str) ~= "string" then error("JSON: no es un texto", 0) end
    local pos, len = 1, #str
    if str:sub(1, 3) == "\239\187\191" then pos = 4 end
    local function fail(msg) error("JSON: " .. msg .. " (posición " .. pos .. ")", 0) end
    local function skip() pos = str:find("[^ \t\r\n]", pos) or len + 1 end
    local ESC = {['"']='"', ['\\']='\\', ['/']='/', b='\b', f='\f', n='\n', r='\r', t='\t'}
    local function u8(cp)
        if cp < 0x80 then return string.char(cp)
        elseif cp < 0x800 then return string.char(0xC0 + math.floor(cp / 64), 0x80 + cp % 64)
        elseif cp < 0x10000 then return string.char(0xE0 + math.floor(cp / 4096), 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64) end
        return string.char(0xF0 + math.floor(cp / 262144), 0x80 + math.floor(cp / 4096) % 64, 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
    end
    local parseValue
    local function parseString()
        pos = pos + 1
        local parts, start = {}, pos
        while true do
            local q = str:find('["\\]', pos)
            if not q then pos = len + 1; fail("cadena sin cerrar") end
            parts[#parts+1] = str:sub(start, q - 1)
            if str:byte(q) == 34 then pos = q + 1; break end
            local e = str:sub(q + 1, q + 1)
            if e == "u" then
                local hex = str:match("^%x%x%x%x", q + 2)
                if not hex then pos = q; fail("escape \\u inválido") end
                local cp, adv = tonumber(hex, 16), 6
                if cp >= 0xD800 and cp <= 0xDBFF then
                    local lo = str:match("^\\u(%x%x%x%x)", q + 6)
                    lo = lo and tonumber(lo, 16)
                    if lo and lo >= 0xDC00 and lo <= 0xDFFF then cp = 0x10000 + (cp - 0xD800) * 0x400 + (lo - 0xDC00); adv = 12
                    else cp = 0xFFFD end
                elseif cp >= 0xDC00 and cp <= 0xDFFF then cp = 0xFFFD end
                parts[#parts+1] = u8(cp)
                pos = q + adv
            else
                local r = ESC[e]
                if not r then pos = q; fail("escape inválido") end
                parts[#parts+1] = r
                pos = q + 2
            end
            start = pos
        end
        return table.concat(parts)
    end
    function parseValue(depth)
        if depth > 40 then fail("demasiado anidado") end
        skip()
        local c = str:sub(pos, pos)
        if c == "{" then
            pos = pos + 1
            local obj = {}
            skip()
            if str:sub(pos, pos) == "}" then pos = pos + 1; return obj end
            while true do
                skip()
                if str:sub(pos, pos) ~= '"' then fail("se esperaba un nombre de campo") end
                local key = parseString()
                skip()
                if str:sub(pos, pos) ~= ":" then fail("se esperaba «:»") end
                pos = pos + 1
                local v = parseValue(depth + 1)
                if v ~= null then obj[key] = v end
                skip()
                local d = str:sub(pos, pos)
                pos = pos + 1
                if d == "}" then return obj end
                if d ~= "," then pos = pos - 1; fail("se esperaba «,» o «}»") end
            end
        elseif c == "[" then
            pos = pos + 1
            local arr = {}
            skip()
            if str:sub(pos, pos) == "]" then pos = pos + 1; return arr end
            while true do
                arr[#arr+1] = parseValue(depth + 1)
                skip()
                local d = str:sub(pos, pos)
                pos = pos + 1
                if d == "]" then return arr end
                if d ~= "," then pos = pos - 1; fail("se esperaba «,» o «]»") end
            end
        elseif c == '"' then return parseString()
        elseif c == "-" or c:match("%d") then
            local m = str:match("^-?%d+%.?%d*[eE]?[+-]?%d*", pos)
            local n = m and tonumber(m)
            if not n then fail("número inválido") end
            pos = pos + #m
            return n
        elseif str:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
        elseif str:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
        elseif str:sub(pos, pos + 3) == "null" then pos = pos + 4; return null end
        fail(c == "" and "fin inesperado" or "carácter inesperado")
    end
    local v = parseValue(0)
    skip()
    if pos <= len then fail("texto sobrante") end
    return v
end

J.decode = base and base.decode or fallbackDecode
J.fallbackDecode = fallbackDecode   -- (pruebas)

-- Decodifica sin lanzar error: devuelve valor, o nil y el mensaje.
function J.try(str)
    local ok, v = pcall(J.decode, str)
    if ok then return v end
    return nil, tostring(v)
end

-- Codificador ---------------------------------------------------------------
local ESCAPES = {['"']='\\"', ['\\']='\\\\', ['\b']='\\b', ['\f']='\\f', ['\n']='\\n', ['\r']='\\r', ['\t']='\\t'}
local function escapeStr(s)
    return '"' .. s:gsub('[%c"\\]', function(c)
        return ESCAPES[c] or string.format("\\u%04x", c:byte())
    end) .. '"'
end

local function isList(t)
    if getmetatable(t) == ARRAY then return true end
    local n = #t
    if n == 0 then return false end
    local cnt = 0
    for _ in pairs(t) do cnt = cnt + 1 end
    return cnt == n
end

local function enc(v, out, depth)
    local t = type(v)
    if v == nil or v == null then out[#out+1] = "null"
    elseif t == "boolean" then out[#out+1] = v and "true" or "false"
    elseif t == "number" then
        if v ~= v or v == math.huge or v == -math.huge then out[#out+1] = "null"
        elseif v == math.floor(v) and math.abs(v) < 2 ^ 53 then out[#out+1] = string.format("%d", v)
        else out[#out+1] = string.format("%.14g", v) end
    elseif t == "string" then out[#out+1] = escapeStr(v)
    elseif t == "table" then
        if depth > 32 then error("JSON: demasiado anidado", 0) end
        if isList(v) then
            out[#out+1] = "["
            for i = 1, #v do
                if i > 1 then out[#out+1] = "," end
                enc(v[i], out, depth + 1)
            end
            out[#out+1] = "]"
        else
            local keys = {}
            for k, val in pairs(v) do
                local tk, tv = type(k), type(val)
                if (tk == "string" or tk == "number") and tv ~= "function" and tv ~= "userdata" and tv ~= "thread" then
                    keys[#keys+1] = tostring(k)
                end
            end
            table.sort(keys)
            out[#out+1] = "{"
            for i, k in ipairs(keys) do
                if i > 1 then out[#out+1] = "," end
                out[#out+1] = escapeStr(k) .. ":"
                local val = v[k]
                if val == nil then val = v[tonumber(k)] end
                enc(val, out, depth + 1)
            end
            out[#out+1] = "}"
        end
    else out[#out+1] = "null" end
end

-- Codifica un valor de Lua a texto JSON (claves ordenadas: salida estable).
function J.encode(v)
    local out = {}
    enc(v, out, 0)
    return table.concat(out)
end

return J
