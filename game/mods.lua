-- Soporte de mods (formato 1, ver MODS.md en la raíz del repositorio).
-- Un mod es una carpeta o un .vesmod (ZIP) dentro de «mods/» de la carpeta de guardado.
-- Todo lo que toca el disco o el contenido del mod va con pcall: un mod roto se marca con
-- su error y el resto del juego sigue igual.
local M = {}

M.DIR = "mods"           -- carpeta de mods dentro de la partida guardada
M.MOUNT = "modsmnt"      -- punto de montaje propio (los ':' de los ids no valen en rutas)
M.FORMAT = 1
M.EXAMPLE_SRC = "mods_ejemplo/ejemplo_luna"
M.list = {}              -- entradas escaneadas (válidas, con error o desactivadas)
M.byId = {}              -- id del mod -> entrada válida
M.active = {}            -- id del mod -> true si su contenido está registrado
M.runs = {}              -- expediciones de mods activos (barajas «virtuales», ver registerRuns)
M.dirty = false          -- hay cambios pendientes de aplicar (se aplican al volver al menú)
M.fatal = nil            -- error general al recargar (si lo hubo)

local MAX_JSON = 2 * 1024 * 1024
local MAX_IMAGE = 16 * 1024 * 1024
local mounted = {}       -- rutas de archivos/carpetas montados
local assetPaths = {}    -- imágenes de mods que hay que olvidar al recargar

-- ============================================================================
-- JSON pequeño (UTF-8, escapes \uXXXX) --------------------------------------
-- ============================================================================
local json = {}
M.json = json
json.null = setmetatable({}, {__tostring = function() return "null" end})

-- Deja solo UTF-8 válido y sin caracteres de control (una fuente con bytes sueltos
-- hace fallar al pintar el texto).
local function cleanUtf8(s)
    if not s:find("[^\32-\126\n]") then return s end
    local out, i, n = {}, 1, #s
    while i <= n do
        local b = s:byte(i)
        if b < 0x80 then
            out[#out+1] = (b >= 32 and b ~= 127 or b == 10) and string.char(b) or " "
            i = i + 1
        else
            local len
            if b >= 0xC2 and b <= 0xDF then len = 2
            elseif b >= 0xE0 and b <= 0xEF then len = 3
            elseif b >= 0xF0 and b <= 0xF4 then len = 4 end
            local ok = len ~= nil and i + len - 1 <= n
            if ok then
                for k = 1, len - 1 do
                    local c = s:byte(i + k)
                    if c < 0x80 or c > 0xBF then ok = false; break end
                end
            end
            if ok and len == 3 then
                local c2 = s:byte(i + 1)
                if (b == 0xE0 and c2 < 0xA0) or (b == 0xED and c2 > 0x9F) then ok = false end
            elseif ok and len == 4 then
                local c2 = s:byte(i + 1)
                if (b == 0xF0 and c2 < 0x90) or (b == 0xF4 and c2 > 0x8F) then ok = false end
            end
            if ok then out[#out+1] = s:sub(i, i + len - 1); i = i + len
            else out[#out+1] = "?"; i = i + 1 end
        end
    end
    return table.concat(out)
end
M.cleanUtf8 = cleanUtf8

local function utf8char(cp)
    if cp < 0x80 then return string.char(cp)
    elseif cp < 0x800 then return string.char(0xC0 + math.floor(cp / 64), 0x80 + cp % 64)
    elseif cp < 0x10000 then
        return string.char(0xE0 + math.floor(cp / 4096), 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
    end
    return string.char(0xF0 + math.floor(cp / 262144), 0x80 + math.floor(cp / 4096) % 64,
        0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
end

local ESC = {['"']='"', ['\\']='\\', ['/']='/', b='\b', f='\f', n='\n', r='\r', t='\t'}

-- Decodifica un texto JSON. Lanza error con línea y columna si está mal formado.
function json.decode(str)
    if type(str) ~= "string" then error("JSON: no es un texto", 0) end
    local pos, len = 1, #str
    if str:sub(1, 3) == "\239\187\191" then pos = 4 end   -- BOM
    local function fail(msg)
        local line, col = 1, 1
        for i = 1, math.min(pos, len) do
            if str:byte(i) == 10 then line = line + 1; col = 1 else col = col + 1 end
        end
        error(string.format("JSON: %s (línea %d, columna %d)", msg, line, col), 0)
    end
    local function skip() pos = str:find("[^ \t\r\n]", pos) or len + 1 end
    local parseValue

    local function parseString()
        pos = pos + 1                                -- comilla de apertura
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
                    if lo and lo >= 0xDC00 and lo <= 0xDFFF then
                        cp = 0x10000 + (cp - 0xD800) * 0x400 + (lo - 0xDC00)
                        adv = 12
                    else cp = 0xFFFD end
                elseif cp >= 0xDC00 and cp <= 0xDFFF then cp = 0xFFFD end
                parts[#parts+1] = utf8char(cp)
                pos = q + adv
            else
                local r = ESC[e]
                if not r then pos = q; fail("escape inválido") end
                parts[#parts+1] = r
                pos = q + 2
            end
            start = pos
        end
        return cleanUtf8(table.concat(parts))
    end

    local function parseNumber()
        local s = pos
        local m = str:match("^-?%d+", pos)
        if not m then fail("número inválido") end
        pos = pos + #m
        local frac = str:match("^%.%d+", pos)
        if frac then pos = pos + #frac end
        local ex = str:match("^[eE][+-]?%d+", pos)
        if ex then pos = pos + #ex end
        local n = tonumber(str:sub(s, pos - 1))
        if not n then pos = s; fail("número inválido") end
        return n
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
                if v ~= json.null then obj[key] = v end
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
        elseif c == "-" or c:match("%d") then return parseNumber()
        elseif str:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
        elseif str:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
        elseif str:sub(pos, pos + 3) == "null" then pos = pos + 4; return json.null
        end
        fail(c == "" and "fin inesperado del archivo" or "carácter inesperado")
    end

    local v = parseValue(0)
    skip()
    if pos <= len then fail("texto sobrante tras el JSON") end
    return v
end

-- ============================================================================
-- Utilidades ---------------------------------------------------------------
-- ============================================================================
local fs = love.filesystem

local function isArray(t) return type(t) == "table" and t ~= json.null end
local function isNum(v) return type(v) == "number" and v == v and v > -1e9 and v < 1e9 end
local function isInt(v) return isNum(v) and v % 1 == 0 end
local function validId(s) return type(s) == "string" and #s >= 1 and #s <= 40 and s:match("^[a-z0-9_]+$") ~= nil end
local function reservedId(s) return s:match("^s%d_%d+$") ~= nil end

-- Ruta relativa segura dentro del mod (sin «..», sin letras de unidad, sin ruta absoluta).
local function cleanRel(p)
    if type(p) ~= "string" or p == "" or #p > 200 then return nil end
    p = p:gsub("\\", "/"):gsub("^/+", "")
    if p == "" or p:find(":", 1, true) or p:find("%.%.") then return nil end
    return p
end

local function setOf(list)
    local s = {}
    for _, v in ipairs(list) do s[v] = true end
    return s
end

local KEYWORDS = setOf({"haste", "flying", "stealth", "aegis", "thorns", "deadly", "drain", "grow", "fury", "echo", "vengeance", "brutal"})
local TYPES = setOf({"unit", "spell", "artifact", "equip", "reinforce"})
local TRIGGERS = setOf({"hero_damage", "damage_front", "damage_enemy_units", "damage_random_enemy", "shield", "heal", "draw", "mana",
    "stun_front", "stun_enemy_units", "buff_random_ally", "buff_others", "bounce_front", "destroy_strongest", "summon"})
local TARGETS = setOf({"none", "enemy_any", "enemy_unit", "ally_unit", "any_unit", "hand"})
local EFFECTS = setOf({"damage", "damage_all_enemy", "damage_split", "destroy_all", "destroy_small", "execute", "steal", "copy", "bounce",
    "bounce_all_enemy", "buff_all", "buff_thorns", "aegis_all", "heal_buff", "heal_shield", "draw", "draw_shield", "drain_hero", "mana",
    "poker_mult", "reap", "summon", "swap_top", "wheel"})
-- hechizos que necesitan el campo v
local NEEDS_V = setOf({"damage", "damage_all_enemy", "damage_split", "destroy_small", "buff_all", "buff_thorns", "heal_buff", "heal_shield",
    "draw", "draw_shield", "drain_hero", "mana", "poker_mult", "summon", "wheel"})
local DEFAULT_TARGET = {damage="enemy_any", destroy_small="enemy_unit", execute="enemy_unit", steal="enemy_unit", copy="enemy_unit",
    bounce="any_unit", reap="any_unit", buff_thorns="ally_unit", swap_top="hand"}
local RULES = setOf({"turnShield", "turnHeal", "unitBuff", "unitHp", "pokerDamage", "pokerBonus", "pokerMult"})
local KINDS = setOf({"duel", "elite", "boss"})

-- ============================================================================
-- Montaje y escaneo --------------------------------------------------------
-- ============================================================================
local function unmountAll()
    for _, p in ipairs(mounted) do pcall(fs.unmount, p) end
    mounted = {}
end

local function tryMount(path, mp)
    pcall(fs.unmount, path)
    local ok, res = pcall(fs.mount, path, mp, true)
    if ok and res then mounted[#mounted+1] = path; return true end
    return false
end

-- Si el .vesmod no se monta por su extensión, se prueba con una copia .zip.
local function mountZipFallback(path, mp, key)
    local data = fs.read(path)
    if not data then return false end
    fs.createDirectory(M.MOUNT .. "_tmp")
    local tmp = M.MOUNT .. "_tmp/" .. key .. ".zip"
    if not fs.write(tmp, data) then return false end
    return tryMount(tmp, mp)
end

-- Carpeta raíz del mod dentro del punto de montaje (admite un ZIP hecho desde la carpeta entera).
local function findRoot(mp)
    if fs.getInfo(mp .. "/mod.json", "file") then return mp end
    local found
    for _, n in ipairs(fs.getDirectoryItems(mp)) do
        if n ~= "__MACOSX" and fs.getInfo(mp .. "/" .. n .. "/mod.json", "file") then
            if found then return nil end
            found = mp .. "/" .. n
        end
    end
    return found
end

local function assetOf(e, rel)
    local r = cleanRel(rel)
    if not r then return nil end
    local path = e.root .. "/" .. r
    local info = fs.getInfo(path, "file")
    if not info or (info.size or 0) > MAX_IMAGE then return nil end
    assetPaths[#assetPaths+1] = path
    return path
end

-- ============================================================================
-- Validación del manifiesto (sin tocar el juego) ---------------------------
-- ============================================================================
-- Devuelve la lista de errores. Un error desactiva el mod entero.
local function validate(m)
    local errs = {}
    local function bad(msg) if #errs < 12 then errs[#errs+1] = msg elseif #errs == 12 then errs[13] = "(y más errores)" end end
    if type(m) ~= "table" or m == json.null then return {"mod.json no es un objeto JSON."} end
    if m.format ~= nil and not isNum(m.format) then bad("«format» tiene que ser un número.")
    elseif (m.format or 1) > M.FORMAT then bad("Formato " .. tostring(m.format) .. " no soportado: este juego entiende el formato " .. M.FORMAT .. ". Actualiza el juego.") end
    if type(m.id) ~= "string" or #m.id < 3 or #m.id > 32 or not m.id:match("^[a-z0-9_]+$") then
        bad("«id» tiene que tener entre 3 y 32 caracteres: solo a-z, 0-9 y _.")
    end
    for _, k in ipairs({"name", "author", "version", "description"}) do
        if m[k] ~= nil and type(m[k]) ~= "string" then bad("«" .. k .. "» tiene que ser un texto.") end
    end
    local seenAll = {}
    -- listas
    for _, k in ipairs({"cards", "packs", "bosses", "runs"}) do
        if m[k] ~= nil and not isArray(m[k]) then bad("«" .. k .. "» tiene que ser una lista.") end
    end
    if #errs > 0 then return errs end
    local cards, packs, bosses, runs = m.cards or {}, m.packs or {}, m.bosses or {}, m.runs or {}
    if #cards > 400 or #packs > 30 or #bosses > 80 or #runs > 30 then bad("Demasiado contenido (máx. 400 cartas, 30 sobres, 80 jefes, 30 expediciones).") end
    local function checkId(kind, tbl, label, seen)
        local id = tbl.id
        if not validId(id) then bad(label .. ": «id» tiene que ser a-z, 0-9 y _ (hasta 40)."); return false end
        if kind == "card" and reservedId(id) then bad(label .. ": los ids con forma sN_M están reservados al juego base."); return false end
        if seen[id] then bad(label .. ": id repetido."); return false end
        seen[id] = true
        return true
    end
    local function checkTrigger(t, label, name)
        if t == nil then return end
        if not isArray(t) or type(t[1]) ~= "string" or not TRIGGERS[t[1]] then
            bad(label .. ": «" .. name .. "» no es válido (efecto desconocido)."); return
        end
        if t[1] ~= "bounce_front" and t[1] ~= "stun_front" and t[1] ~= "destroy_strongest" and t[1] ~= "stun_enemy_units" and not isNum(t[2]) then
            bad(label .. ": «" .. name .. "» necesita un número."); return
        end
        if t[1] == "summon" and type(t[3]) ~= "string" then bad(label .. ": «" .. name .. "» summon necesita el id de la carta.") end
    end
    local seenCards = {}
    for i, c in ipairs(cards) do
        local label = "Carta " .. i
        if type(c) ~= "table" or c == json.null then bad(label .. ": no es un objeto.")
        elseif checkId("card", c, label, seenCards) then
            label = "Carta «" .. c.id .. "»"
            if type(c.name) ~= "string" or c.name == "" or #c.name > 80 then bad(label .. ": falta «name» (hasta 80 caracteres).") end
            if not TYPES[c.type] then bad(label .. ": «type» tiene que ser unit, spell, artifact, equip o reinforce.") end
            if not (isInt(c.suit) and c.suit >= 1 and c.suit <= 4) then bad(label .. ": «suit» tiene que ser 1, 2, 3 o 4.") end
            if c.rarity ~= nil and not (isInt(c.rarity) and c.rarity >= 1 and c.rarity <= 4) then bad(label .. ": «rarity» tiene que ser 1, 2, 3 o 4.") end
            if c.cost ~= nil and not (isInt(c.cost) and c.cost >= 0 and c.cost <= 10) then bad(label .. ": «cost» tiene que estar entre 0 y 10.") end
            if (c.type == "unit" or c.type == "reinforce") then
                if not (isInt(c.atk) and c.atk >= 0 and c.atk <= 99) then bad(label .. ": «atk» tiene que ser un entero de 0 a 99.") end
                if not (isInt(c.hp) and c.hp >= 1 and c.hp <= 99) then bad(label .. ": «hp» tiene que ser un entero de 1 a 99.") end
            end
            if c.kw ~= nil then
                if not isArray(c.kw) then bad(label .. ": «kw» tiene que ser una lista.")
                else
                    for _, k in ipairs(c.kw) do
                        if type(k) ~= "string" or not KEYWORDS[k] then bad(label .. ": palabra clave desconocida «" .. tostring(k) .. "».") end
                    end
                end
            end
            checkTrigger(c.enter, label, "enter")
            checkTrigger(c.death, label, "death")
            checkTrigger(c.turn, label, "turn")
            if c.aura ~= nil and (not isArray(c.aura) or not (isNum(c.aura.atk) or isNum(c.aura.poker) or isNum(c.aura.swap))) then
                bad(label .. ": «aura» tiene que ser {\"atk\": n} o {\"poker\": n}.")
            end
            if c.type == "equip" then
                if not isArray(c.equip) or not (isNum(c.equip.atk) or isNum(c.equip.hp) or c.equip.kw) then bad(label .. ": un equipo necesita «equip».")
                elseif c.equip.kw ~= nil and (type(c.equip.kw) ~= "string" or not KEYWORDS[c.equip.kw]) then bad(label .. ": «equip.kw» no es una palabra clave válida.") end
            end
            if c.type == "spell" then
                if type(c.effect) ~= "string" or not EFFECTS[c.effect] then bad(label .. ": «effect» desconocido o ausente.")
                elseif NEEDS_V[c.effect] and c.effect ~= "summon" and not isNum(c.v) then bad(label .. ": el efecto «" .. c.effect .. "» necesita «v».")
                elseif c.effect == "summon" and not (isNum(c.v) and (type(c.summon) == "string" or type(c.token) == "string")) then
                    bad(label .. ": el efecto «summon» necesita «v» (cuántas) y «summon» (id de la carta).")
                end
            end
            if c.target ~= nil and (type(c.target) ~= "string" or not TARGETS[c.target]) then bad(label .. ": «target» no es válido.") end
            if c.v ~= nil and not isNum(c.v) then bad(label .. ": «v» tiene que ser un número.") end
            if c.uv ~= nil and not isNum(c.uv) then bad(label .. ": «uv» tiene que ser un número.") end
            for _, k in ipairs({"text", "flavor"}) do
                if c[k] ~= nil and type(c[k]) ~= "string" then bad(label .. ": «" .. k .. "» tiene que ser un texto.") end
            end
        end
    end
    local seenPacks = {}
    for i, p in ipairs(packs) do
        local label = "Sobre " .. i
        if type(p) ~= "table" or p == json.null then bad(label .. ": no es un objeto.")
        elseif checkId("pack", p, label, seenPacks) then
            label = "Sobre «" .. p.id .. "»"
            if type(p.name) ~= "string" or p.name == "" then bad(label .. ": falta «name».") end
            if p.price ~= nil and not (isInt(p.price) and p.price >= 0 and p.price <= 99999) then bad(label .. ": «price» no es válido.") end
            if p.count ~= nil and not (isInt(p.count) and p.count >= 1 and p.count <= 10) then bad(label .. ": «count» tiene que estar entre 1 y 10.") end
            if p.odds ~= nil then
                local ok = isArray(p.odds) and #p.odds == 4
                if ok then for k = 1, 4 do if not (isNum(p.odds[k]) and p.odds[k] >= 0) then ok = false end end end
                if ok and p.odds[1] + p.odds[2] + p.odds[3] + p.odds[4] <= 0 then ok = false end
                if not ok then bad(label .. ": «odds» tiene que ser [común, rara, mítica, arcano] con números positivos.") end
            end
            if p.guarantee ~= nil and not (isInt(p.guarantee) and p.guarantee >= 1 and p.guarantee <= 4) then bad(label .. ": «guarantee» tiene que ser de 1 a 4.") end
            for _, k in ipairs({"foil", "full"}) do
                if p[k] ~= nil and not (isNum(p[k]) and p[k] >= 0 and p[k] <= 1) then bad(label .. ": «" .. k .. "» tiene que estar entre 0 y 1.") end
            end
            if p.cards ~= nil and not isArray(p.cards) then bad(label .. ": «cards» tiene que ser una lista.") end
        end
    end
    local seenBosses = {}
    for i, b in ipairs(bosses) do
        local label = "Jefe " .. i
        if type(b) ~= "table" or b == json.null then bad(label .. ": no es un objeto.")
        elseif checkId("boss", b, label, seenBosses) then
            label = "Jefe «" .. b.id .. "»"
            if type(b.name) ~= "string" or b.name == "" then bad(label .. ": falta «name».") end
            if b.kind ~= nil and not (type(b.kind) == "string" and KINDS[b.kind]) then bad(label .. ": «kind» tiene que ser duel, elite o boss.") end
            if b.act ~= nil and not (isInt(b.act) and b.act >= 1 and b.act <= 3) then bad(label .. ": «act» tiene que ser 1, 2 o 3.") end
            if b.hp ~= nil and not (isNum(b.hp) and b.hp >= 1 and b.hp <= 999) then bad(label .. ": «hp» no es válido.") end
            if b.suit ~= nil and not (isInt(b.suit) and b.suit >= 1 and b.suit <= 4) then bad(label .. ": «suit» tiene que ser 1, 2, 3 o 4.") end
            if not isArray(b.deck) or #b.deck == 0 then bad(label .. ": falta «deck» (lista de cartas).") end
            if b.rule ~= nil then
                if not isArray(b.rule) then bad(label .. ": «rule» tiene que ser un objeto.")
                else
                    for k, v in pairs(b.rule) do
                        if not RULES[k] or not isNum(v) then bad(label .. ": regla desconocida o inválida «" .. tostring(k) .. "».") end
                    end
                end
            end
            if b.dialogue ~= nil and not isArray(b.dialogue) then bad(label .. ": «dialogue» tiene que ser un objeto.") end
        end
    end
    local seenRuns = {}
    for i, r in ipairs(runs) do
        local label = "Expedición " .. i
        if type(r) ~= "table" or r == json.null then bad(label .. ": no es un objeto.")
        elseif checkId("run", r, label, seenRuns) then
            label = "Expedición «" .. r.id .. "»"
            if type(r.name) ~= "string" or r.name == "" then bad(label .. ": falta «name».") end
            if not isArray(r.deck) or #r.deck == 0 then bad(label .. ": falta «deck» (lista de cartas).") end
            if r.hp ~= nil and not (isNum(r.hp) and r.hp >= 10 and r.hp <= 999) then bad(label .. ": «hp» tiene que estar entre 10 y 999.") end
            if r.fichas ~= nil and not (isNum(r.fichas) and r.fichas >= 0 and r.fichas <= 9999) then bad(label .. ": «fichas» no es válido.") end
            if not isArray(r.acts) or #r.acts < 1 or #r.acts > 3 then bad(label .. ": «acts» tiene que tener de 1 a 3 actos.")
            else
                for a, act in ipairs(r.acts) do
                    if type(act) ~= "table" or act == json.null then bad(label .. ": el acto " .. a .. " no es un objeto.")
                    else
                        for _, k in ipairs({"enemies", "elites"}) do
                            if act[k] ~= nil and not isArray(act[k]) then bad(label .. ": acto " .. a .. ", «" .. k .. "» tiene que ser una lista.") end
                        end
                        if act.boss ~= nil and type(act.boss) ~= "string" then bad(label .. ": acto " .. a .. ", «boss» tiene que ser un id.") end
                    end
                end
            end
            if r.rules ~= nil and (not isArray(r.rules) or (r.rules.enemyHp ~= nil and not (isNum(r.rules.enemyHp) and r.rules.enemyHp >= .25 and r.rules.enemyHp <= 4))) then
                bad(label .. ": «rules.enemyHp» tiene que estar entre 0,25 y 4.")
            end
        end
    end
    return errs
end

-- ============================================================================
-- Escaneo de la carpeta mods/ ---------------------------------------------
-- ============================================================================
local function warn(e, msg) if #e.warnings < 30 then e.warnings[#e.warnings+1] = msg end end

local function newEntry(name, kind)
    return {file=name, kind=kind, errors={}, warnings={}, status="error", counts={cards=0, packs=0, bosses=0, runs=0}}
end

local function loadManifest(e)
    local key = e.file:gsub("[^%w_]", "_")
    local mp = M.MOUNT .. "/" .. key
    local n = 1
    while M.mountUsed and M.mountUsed[mp] do n = n + 1; mp = M.MOUNT .. "/" .. key .. n end
    M.mountUsed = M.mountUsed or {}
    M.mountUsed[mp] = true
    e.mount = mp
    local src = M.DIR .. "/" .. e.file
    if not tryMount(src, mp) and not (e.kind == "zip" and mountZipFallback(src, mp, key)) then
        e.errors[#e.errors+1] = "No se pudo abrir el mod (¿el ZIP está dañado?)."
        return
    end
    e.root = findRoot(mp)
    if not e.root then
        e.errors[#e.errors+1] = "No se encuentra mod.json en la raíz del mod."
        return
    end
    local info = fs.getInfo(e.root .. "/mod.json", "file")
    if info and (info.size or 0) > MAX_JSON then e.errors[#e.errors+1] = "mod.json es demasiado grande."; return end
    local raw = fs.read(e.root .. "/mod.json")
    if not raw then e.errors[#e.errors+1] = "No se puede leer mod.json."; return end
    local ok, m = pcall(json.decode, raw)
    if not ok then e.errors[#e.errors+1] = tostring(m); return end
    local errs = validate(m)
    if type(m) == "table" and type(m.id) == "string" then e.id = m.id end
    if type(m) == "table" then
        e.name = type(m.name) == "string" and m.name ~= "" and m.name or e.id or e.file
        e.author = type(m.author) == "string" and m.author or nil
        e.version = type(m.version) == "string" and m.version or nil
        e.description = type(m.description) == "string" and m.description or ""
        if type(m.icon) == "string" then e.icon = assetOf(e, m.icon) end
    end
    if #errs > 0 then for _, x in ipairs(errs) do e.errors[#e.errors+1] = x end; return end
    e.manifest = m
    e.status = "ok"
    local okV, errV = pcall(M.readPresentation, e, m)
    if not okV then warn(e, "Presentación del mod: " .. tostring(errV)) end
end

-- Presentación opcional del mod (banner, capturas, etiquetas y web). Todo lo que falta o está mal
-- solo da un aviso: el mod funciona igual.
function M.readPresentation(e, m)
    e.shots, e.tags = {}, {}
    if m.banner ~= nil then
        if type(m.banner) == "string" then
            e.banner = assetOf(e, m.banner)
            if not e.banner then warn(e, "No se encuentra el banner «" .. m.banner .. "».") end
        else warn(e, "«banner» tiene que ser un texto (ruta de la imagen).") end
    end
    if m.screenshots ~= nil then
        if isArray(m.screenshots) then
            for i, rel in ipairs(m.screenshots) do
                if i > 8 then warn(e, "Solo se usan las 8 primeras capturas."); break end
                local p = type(rel) == "string" and assetOf(e, rel) or nil
                if p then e.shots[#e.shots+1] = p else warn(e, "No se encuentra la captura " .. i .. ".") end
            end
        else warn(e, "«screenshots» tiene que ser una lista de imágenes.") end
    end
    if m.tags ~= nil then
        if isArray(m.tags) then
            for _, t in ipairs(m.tags) do
                if type(t) == "string" and t ~= "" and #e.tags < 8 then
                    t = cleanUtf8(t)
                    if #t > 24 then t = t:sub(1, 24) end
                    e.tags[#e.tags+1] = t
                end
            end
        else warn(e, "«tags» tiene que ser una lista de textos.") end
    end
    if m.website ~= nil then
        if type(m.website) == "string" and #m.website <= 200 and (m.website:match("^https?://[%w%-%._~:/%?#%[%]@!$&'()*+,;=%%]+$")) then
            e.website = m.website
        else warn(e, "«website» tiene que ser un enlace http o https.") end
    end
end

function M.scan(profile)
    M.list, M.byId, M.mountUsed = {}, {}, {}
    fs.createDirectory(M.DIR)
    local names = fs.getDirectoryItems(M.DIR)
    table.sort(names, function(a, b) return a:lower() < b:lower() end)
    for _, name in ipairs(names) do
        if name:sub(1, 1) ~= "." then
            local info = fs.getInfo(M.DIR .. "/" .. name)
            local kind
            if info and info.type == "directory" then kind = "dir"
            elseif info and info.type == "file" and (name:lower():match("%.vesmod$") or name:lower():match("%.zip$")) then kind = "zip" end
            if kind then
                local e = newEntry(name, kind)
                local ok, err = pcall(loadManifest, e)
                if not ok then e.status = "error"; e.errors[#e.errors+1] = "Error inesperado: " .. tostring(err) end
                if e.status == "ok" then
                    if M.byId[e.id] then
                        e.status = "error"
                        e.errors[#e.errors+1] = "Ya hay otro mod con el id «" .. e.id .. "» (" .. M.byId[e.id].file .. ")."
                    else M.byId[e.id] = e end
                end
                if e.status == "ok" and profile and profile.mods and profile.mods[e.id] == false then e.status = "off" end
                M.list[#M.list+1] = e
            end
        end
    end
end

-- ¿Está activado por el jugador? (por defecto sí; un mod con error nunca lo está)
function M.isOn(profile, e)
    if e.status == "error" or not e.id then return false end
    return not (profile and profile.mods and profile.mods[e.id] == false)
end

function M.setEnabled(profile, e, on)
    if not e.id or e.status == "error" then return end
    profile.mods = profile.mods or {}
    profile.mods[e.id] = on and true or false
    M.dirty = true
end

-- ============================================================================
-- Registro de contenido ----------------------------------------------------
-- ============================================================================
local function tr(m, field, sub)
    local en = type(m.i18n) == "table" and type(m.i18n.en) == "table" and m.i18n.en
    if not en then return nil end
    local v = en[field]
    if sub and type(v) == "table" then v = v[sub] end
    return type(v) == "string" and v ~= "" and cleanUtf8(v) or nil
end

-- Resuelve una referencia a carta desde el mod `modid`: «lobo» (propia), «s1_5» (base) u «otro:carta».
local function cardRef(modid, ref, localCards)
    local C = require("data.cards")
    if type(ref) ~= "string" then return nil end
    if ref:find(":", 1, true) then return C.byId[ref] and ref or nil end
    if localCards and localCards[ref] then return localCards[ref] end
    if C.byId[ref] and not C.byId[ref].mod then return ref end
    return nil
end

-- Estilo propio de una carta (campo «style», ver MODS.md). Nunca lanza errores: lo que no vale se avisa y se ignora.
local STYLE_IMAGES = {"frame", "textBox", "costGem", "atkBadge", "hpBadge"}
local STYLE_COLORS = {"nameColor", "textColor", "numberColor"}

local function parseColor(v)
    if type(v) ~= "string" then return nil end
    local r, g, b = v:match("^#(%x%x)(%x%x)(%x%x)$")
    if not r then return nil end
    return {tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255}
end

local function parseStyle(e, raw)
    local label = "Carta «" .. tostring(raw.id) .. "»"
    local s = raw.style
    if type(s) ~= "table" or s == json.null or #s > 0 then
        warn(e, label .. ": «style» tiene que ser un objeto.")
        return nil
    end
    local out, any = {}, false
    for _, k in ipairs(STYLE_IMAGES) do
        if s[k] ~= nil then
            local p = type(s[k]) == "string" and assetOf(e, s[k]) or nil
            if p then out[k] = p; any = true
            else warn(e, label .. ": no se encuentra la imagen de «style." .. k .. "».") end
        end
    end
    if s.pixel ~= nil then
        if isInt(s.pixel) and s.pixel >= 0 and s.pixel <= 8 then out.pixel = s.pixel; any = true
        else warn(e, label .. ": «style.pixel» tiene que ser un entero de 0 a 8.") end
    end
    for _, k in ipairs(STYLE_COLORS) do
        if s[k] ~= nil then
            local c = parseColor(s[k])
            if c then out[k] = c; any = true
            else warn(e, label .. ": «style." .. k .. "» tiene que ser un color #rrggbb.") end
        end
    end
    if s.artFit ~= nil then
        local f = s.artFit
        if type(f) == "table" and f ~= json.null and (f.x == nil or isNum(f.x)) and (f.y == nil or isNum(f.y)) and (f.zoom == nil or isNum(f.zoom)) then
            out.artFit = {x=math.max(0, math.min(1, f.x or .5)), y=math.max(0, math.min(1, f.y or .5)),
                zoom=math.max(1, math.min(4, f.zoom or 1))}
            any = true
        else warn(e, label .. ": «style.artFit» tiene que ser {\"x\": 0-1, \"y\": 0-1, \"zoom\": 1 o más}.") end
    end
    return any and out or nil
end

local function registerCards(e, tl)
    local C = require("data.cards")
    local m = e.manifest
    local list = m.cards or {}
    local localCards = {}
    for _, raw in ipairs(list) do localCards[raw.id] = e.id .. ":" .. raw.id end
    e.localCards = localCards
    for _, raw in ipairs(list) do
        local id = e.id .. ":" .. raw.id
        local c = {id=id, mod=e.id, localId=raw.id, set="mod_" .. e.id, index=0,
            name=cleanUtf8(raw.name), type=raw.type, cost=raw.cost or 1, suit=raw.suit, rarity=raw.rarity or 1,
            text=cleanUtf8(raw.text or ""), flavor=raw.flavor and cleanUtf8(raw.flavor) or nil,
            inRuns = raw.inRuns ~= false}
        if raw.type == "unit" or raw.type == "reinforce" then c.atk, c.hp = raw.atk, raw.hp end
        c.kw = {}
        for _, k in ipairs(raw.kw or {}) do c.kw[k] = true end
        if raw.instant == true then c.instant = true end
        if raw.once == true then c.once = true end
        if raw.aura then c.aura = {atk=raw.aura.atk, poker=raw.aura.poker, swap=raw.aura.swap} end
        if raw.equip then c.equip = {atk=raw.equip.atk, hp=raw.equip.hp, kw=raw.equip.kw} end
        for _, k in ipairs({"enter", "death", "turn"}) do
            local t = raw[k]
            if t then c[k] = {t[1], t[2], t[3]}; c["_ref_" .. k] = t[3] end
        end
        if raw.type == "spell" then
            c.effect = raw.effect
            c.v = raw.v
            if c.v ~= nil then c.uv = raw.uv or raw.v end
            if raw.effect == "summon" then c._refToken = raw.summon or raw.token end
        else
            c.v = raw.v
            if c.v ~= nil then c.uv = raw.uv or raw.v end
        end
        if raw.type == "equip" or raw.type == "reinforce" then c.target = raw.target or "ally_unit"
        elseif raw.type == "spell" then c.target = raw.target or DEFAULT_TARGET[raw.effect] or "none"
        elseif raw.type == "artifact" then c.target = raw.target or "none" end
        -- ficha: solo se invoca (no sale en sobres ni recompensas)
        local isToken = raw.token == true
        if isToken then c.token = true; c.rarity = 1 end
        -- imágenes
        if raw.art then
            c.artPath = assetOf(e, raw.art)
            if not c.artPath then warn(e, "Carta «" .. raw.id .. "»: no se encuentra la imagen «" .. tostring(raw.art) .. "».") end
        end
        if raw.fullart then
            c.fullartPath = assetOf(e, raw.fullart)
            if not c.fullartPath then warn(e, "Carta «" .. raw.id .. "»: no se encuentra el full art «" .. tostring(raw.fullart) .. "».") end
        end
        if raw.style ~= nil then c.style = parseStyle(e, raw) end
        if not isToken then
            if raw.foil == true then C.isFoil[id] = true end
            if c.fullartPath then C.isFull[id] = true end
        end
        c.isToken = isToken
        C.byId[id] = c
        if isToken then C.tokens[#C.tokens+1] = c else C.list[#C.list+1] = c end
        e.counts.cards = e.counts.cards + 1
        -- traducciones
        local nm, tx, fl = tr(raw, "name"), tr(raw, "text"), tr(raw, "flavor")
        if nm then tl[c.name] = nm end
        if tx and c.text ~= "" then tl[c.text] = tx end
        if fl and c.flavor then tl[c.flavor] = fl end
    end
end

-- Quita una carta recién registrada (si no se puede usar sin romper el combate).
local function dropCard(e, c, why)
    local C = require("data.cards")
    C.byId[c.id] = nil
    C.isFoil[c.id], C.isFull[c.id] = nil, nil
    for _, lst in ipairs({C.list, C.tokens}) do
        for i = #lst, 1, -1 do if lst[i] == c then table.remove(lst, i) end end
    end
    e.counts.cards = e.counts.cards - 1
    warn(e, "Carta «" .. c.localId .. "» descartada: " .. why)
end

-- Segunda pasada: referencias a cartas dentro de las cartas (invocaciones).
local function fixCardRefs(e)
    local C = require("data.cards")
    local drop = {}
    local all = {}
    for _, c in ipairs(C.list) do all[#all+1] = c end
    for _, c in ipairs(C.tokens) do all[#all+1] = c end
    for _, c in ipairs(all) do
        if c.mod == e.id then
            for _, k in ipairs({"enter", "death", "turn"}) do
                if c[k] and c[k][1] == "summon" then
                    local id = cardRef(e.id, c["_ref_" .. k], e.localCards)
                    local tc = id and C.byId[id]
                    if tc and tc.type == "unit" then c[k][3] = id
                    else
                        warn(e, "Carta «" .. c.localId .. "»: no se puede invocar «" .. tostring(c["_ref_" .. k]) .. "» (no existe o no es una criatura); se ignora el efecto.")
                        c[k] = nil
                    end
                end
            end
            if c.effect == "summon" then
                local id = cardRef(e.id, c._refToken, e.localCards)
                local tc = id and C.byId[id]
                if tc and tc.type == "unit" then c.token = id else drop[#drop+1] = c end
            end
        end
    end
    for _, c in ipairs(drop) do dropCard(e, c, "invoca una carta que no existe o no es una criatura.") end
end

local function registerPacks(e, tl)
    local C, K = require("data.cards"), require("data.content")
    local m = e.manifest
    for _, raw in ipairs(m.packs or {}) do
        local set = {}
        local n = 0
        local first
        if raw.cards then
            -- solo cartas coleccionables (las que están en C.list, no las fichas)
            local inList = {}
            for _, x in ipairs(C.list) do inList[x.id] = true end
            for _, ref in ipairs(raw.cards) do
                local id = cardRef(e.id, ref, e.localCards)
                if id and inList[id] and not set[id] then
                    set[id] = true; n = n + 1; first = first or id
                else
                    warn(e, "Sobre «" .. raw.id .. "»: se ignora la carta «" .. tostring(ref) .. "».")
                end
            end
        else
            for _, c in ipairs(C.list) do
                if c.mod == e.id then set[c.id] = true; n = n + 1; first = first or c.id end
            end
        end
        if n == 0 then
            warn(e, "Sobre «" .. raw.id .. "» descartado: no tiene cartas válidas.")
        else
            local odds = raw.odds or {.60, .28, .10, .02}
            local sum = odds[1] + odds[2] + odds[3] + odds[4]
            local nodds = {odds[1] / sum, odds[2] / sum, odds[3] / sum, odds[4] / sum}
            local suit = C.byId[first].suit
            local p = {id=e.id .. ":" .. raw.id, mod=e.id, localId=raw.id, name=cleanUtf8(raw.name),
                text=cleanUtf8(raw.text or (raw.count or 5) .. " cartas"), price=raw.price or 100, count=raw.count or 5,
                odds=nodds, guarantee=raw.guarantee, foil=raw.foil or .05, full=raw.full or .04,
                art=first, suit=suit, cardSet=set}
            if raw.art then
                p.artFile = assetOf(e, raw.art)
                if not p.artFile then warn(e, "Sobre «" .. raw.id .. "»: no se encuentra la imagen «" .. tostring(raw.art) .. "».") end
            end
            if raw.back then
                p.backFile = assetOf(e, raw.back)
                if not p.backFile then warn(e, "Sobre «" .. raw.id .. "»: no se encuentra el dorso «" .. tostring(raw.back) .. "».") end
            end
            K.packs[#K.packs+1] = p
            e.counts.packs = e.counts.packs + 1
            local nm, tx = tr(raw, "name"), tr(raw, "text")
            if nm then tl[p.name] = nm end
            if tx and raw.text then tl[p.text] = tx end
        end
    end
end

local BOSS_MUSIC = {boss="run_neuro", final="jefefinal"}

-- ¿Existe esa pista en el juego? (si el módulo de audio no se puede leer, se da por buena)
function M.trackExists(track)
    local ok, A = pcall(require, "audio")
    if not ok or type(A) ~= "table" or type(A.TRACKS) ~= "table" then return true end
    for _, t in ipairs(A.TRACKS) do if t == track then return true end end
    return false
end

local function registerBosses(e, tl)
    local C, K = require("data.cards"), require("data.content")
    local P = require("data.poker")
    local m = e.manifest
    for _, raw in ipairs(m.bosses or {}) do
        local deck = {}
        for _, ref in ipairs(raw.deck) do
            local id = cardRef(e.id, ref, e.localCards)
            if id then deck[#deck+1] = id else warn(e, "Jefe «" .. raw.id .. "»: se ignora la carta «" .. tostring(ref) .. "».") end
        end
        if #deck < 3 then
            warn(e, "Jefe «" .. raw.id .. "» descartado: su mazo tiene menos de 3 cartas válidas.")
        else
            local kind = raw.kind or "duel"
            local hpDefault = kind == "boss" and 34 or kind == "elite" and 26 or 20
            local suit = raw.suit
            if not suit then
                local cnt = {0, 0, 0, 0}
                for _, id in ipairs(deck) do local s = C.byId[id].suit; cnt[s] = cnt[s] + 1 end
                suit = 1
                for s = 2, 4 do if cnt[s] > cnt[suit] then suit = s end end
            end
            local en = {id=e.id .. ":" .. raw.id, mod=e.id, localId=raw.id, act=raw.act or 1, kind=kind,
                name=cleanUtf8(raw.name), title=cleanUtf8(raw.title or ""), hp=math.floor(raw.hp or hpDefault), suit=suit, deck=deck,
                inRuns = raw.inRuns == true}
            -- retrato: imagen propia, o la ilustración de una carta
            en.art = "s" .. suit .. "_1"
            if type(raw.portraitCard) == "string" then
                local id = cardRef(e.id, raw.portraitCard, e.localCards)
                if id then en.art = id else warn(e, "Jefe «" .. raw.id .. "»: la carta de retrato «" .. raw.portraitCard .. "» no existe.") end
            end
            if raw.art then
                en.portrait = assetOf(e, raw.art)
                if not en.portrait then warn(e, "Jefe «" .. raw.id .. "»: no se encuentra el retrato «" .. tostring(raw.art) .. "».") end
            end
            -- «portrait»: retrato cuadrado propio para el mapa y el combate (gana a «art»)
            if raw.portrait ~= nil then
                local pp = type(raw.portrait) == "string" and assetOf(e, raw.portrait) or nil
                if pp then en.portrait = pp
                else warn(e, "Jefe «" .. raw.id .. "»: no se encuentra el retrato «" .. tostring(raw.portrait) .. "».") end
            end
            -- «music»: «boss» o «final» (pistas del propio juego)
            if raw.music ~= nil then
                local track = type(raw.music) == "string" and BOSS_MUSIC[raw.music] or nil
                if track and M.trackExists(track) then en.music = track
                else warn(e, "Jefe «" .. raw.id .. "»: la música «" .. tostring(raw.music) .. "» no existe (usa «boss» o «final»).") end
            end
            if type(raw.passive) == "string" and raw.passive ~= "" then en.passive = cleanUtf8(raw.passive) end
            if raw.rule then
                en.rule = {}
                for k, v in pairs(raw.rule) do en.rule[k] = v end
            end
            if raw.poker ~= nil then
                if type(raw.poker) == "string" and P.enemyDecks and P.enemyDecks[raw.poker] then en.poker = raw.poker
                else warn(e, "Jefe «" .. raw.id .. "»: la baraja de póker «" .. tostring(raw.poker) .. "» no existe; se usa la de siempre.") end
            end
            if type(raw.dialogue) == "table" then
                local d = {}
                for _, k in ipairs({"intro", "win", "lose"}) do
                    if type(raw.dialogue[k]) == "string" and raw.dialogue[k] ~= "" then d[k] = cleanUtf8(raw.dialogue[k]) end
                end
                if d.intro or d.win or d.lose then en.dialogue = d end
            end
            K.enemies[#K.enemies+1] = en
            K.enemyById[en.id] = en
            e.counts.bosses = e.counts.bosses + 1
            -- traducciones
            local nm, ti, pa = tr(raw, "name"), tr(raw, "title"), tr(raw, "passive")
            if nm then tl[en.name] = nm end
            if ti and en.title ~= "" then tl[en.title] = ti end
            if pa and en.passive then tl[en.passive] = pa end
            if en.dialogue then
                for _, k in ipairs({"intro", "win", "lose"}) do
                    local t = tr(raw, "dialogue", k)
                    if t and en.dialogue[k] then tl[en.dialogue[k]] = t end
                end
            end
        end
    end
end

-- Resuelve un rival desde un mod: «madre_lobo» (propio), «polilla» (base) u «otro:jefe».
local function enemyRef(modid, ref)
    local K = require("data.content")
    if type(ref) ~= "string" then return nil end
    if ref:find(":", 1, true) then return K.enemyById[ref] and ref or nil end
    if K.enemyById[modid .. ":" .. ref] then return modid .. ":" .. ref end
    if K.baseEnemy[ref] then return ref end
    return nil
end

local function registerRuns(e, tl)
    local C, K = require("data.cards"), require("data.content")
    local P = require("data.poker")
    local m = e.manifest
    for _, raw in ipairs(m.runs or {}) do
        local deck = {}
        for _, ref in ipairs(raw.deck) do
            local id = cardRef(e.id, ref, e.localCards)
            if id then deck[#deck+1] = id else warn(e, "Expedición «" .. raw.id .. "»: se ignora la carta «" .. tostring(ref) .. "».") end
        end
        if #deck < 5 then
            warn(e, "Expedición «" .. raw.id .. "» descartada: su mazo tiene menos de 5 cartas válidas.")
        else
            local acts = {}
            for a, act in ipairs(raw.acts) do
                local ad = {name=cleanUtf8(type(act.name) == "string" and act.name or ("Acto " .. a)), enemies={}, elites={}}
                for _, ref in ipairs(act.enemies or {}) do
                    local id = enemyRef(e.id, ref)
                    if id then ad.enemies[#ad.enemies+1] = id else warn(e, "Expedición «" .. raw.id .. "»: rival «" .. tostring(ref) .. "» desconocido.") end
                end
                for _, ref in ipairs(act.elites or {}) do
                    local id = enemyRef(e.id, ref)
                    if id then ad.elites[#ad.elites+1] = id else warn(e, "Expedición «" .. raw.id .. "»: élite «" .. tostring(ref) .. "» desconocida.") end
                end
                if act.boss then
                    ad.boss = enemyRef(e.id, act.boss)
                    if not ad.boss then warn(e, "Expedición «" .. raw.id .. "»: jefe «" .. tostring(act.boss) .. "» desconocido; se usa el del juego base.") end
                end
                acts[a] = ad
                local nm = tr(act, "name")
                if nm then tl[ad.name] = nm end
            end
            local relics = {}
            for _, rid in ipairs(raw.relics or {}) do
                if type(rid) == "string" and K.relicById[rid] then relics[#relics+1] = rid
                else warn(e, "Expedición «" .. raw.id .. "»: reliquia «" .. tostring(rid) .. "» desconocida.") end
            end
            local rewards = {}
            for _, ref in ipairs(raw.rewards or {}) do
                local id = cardRef(e.id, ref, e.localCards)
                local c = id and C.byId[id]
                if c and not c.isToken then rewards[#rewards+1] = id
                else warn(e, "Expedición «" .. raw.id .. "»: recompensa «" .. tostring(ref) .. "» desconocida.") end
            end
            local poker = "clasica"
            if raw.poker ~= nil then
                if type(raw.poker) == "string" and P.deckById[raw.poker] then poker = raw.poker
                else warn(e, "Expedición «" .. raw.id .. "»: la baraja de póker «" .. tostring(raw.poker) .. "» no existe; se usa la clásica.") end
            end
            local hp = math.floor(raw.hp or 40)
            local id = e.id .. ":" .. raw.id
            local custom = {mod=e.id, id=id, name=cleanUtf8(raw.name), description=cleanUtf8(raw.description or ""),
                fichas=math.floor(raw.fichas or 40), poker=poker, relics=relics, acts=acts, rewards=rewards,
                enemyHp=raw.rules and raw.rules.enemyHp or 1}
            -- «baraja virtual»: así el resto del juego (menú, combate, resumen) la trata como una mesa más
            local d = {id=id, name=custom.name, price=0, suit=nil, art=deck[1], hp=hp, style="Expedición de mod",
                summary=custom.description, passive="", pokerNote="", mod=e.id, custom=custom, cards=deck,
                stats={ataque=3, defensa=3, poker=3, dificultad=3}}
            K.deckById[id] = d
            M.runs[#M.runs+1] = d
            e.counts.runs = e.counts.runs + 1
            local nm, ds = tr(raw, "name"), tr(raw, "description")
            if nm then tl[custom.name] = nm end
            if ds and custom.description ~= "" then tl[custom.description] = ds end
        end
    end
end

-- Quita del juego todo el contenido de mods (cartas, sobres, rivales, expediciones).
function M.unregister()
    local C, K = require("data.cards"), require("data.content")
    for _, lst in ipairs({C.list, C.tokens}) do
        for i = #lst, 1, -1 do
            local c = lst[i]
            if c.mod then
                C.byId[c.id] = nil
                C.isFoil[c.id], C.isFull[c.id] = nil, nil
                table.remove(lst, i)
            end
        end
    end
    for i = #K.packs, 1, -1 do if K.packs[i].mod then table.remove(K.packs, i) end end
    for i = #K.enemies, 1, -1 do
        if K.enemies[i].mod then K.enemyById[K.enemies[i].id] = nil; table.remove(K.enemies, i) end
    end
    for id, d in pairs(K.deckById) do if d.mod then K.deckById[id] = nil end end
    M.runs = {}
    M.active = {}
end

-- Registra todos los mods válidos y activados, en tres pasadas (las referencias entre mods
-- necesitan que las cartas existan antes que los rivales y los rivales antes que las expediciones).
function M.register(profile)
    local K = require("data.content")
    local tl = {}
    local act = {}
    for _, e in ipairs(M.list) do
        if e.status == "ok" and M.isOn(profile, e) then act[#act+1] = e end
        -- el nombre y la descripción del propio mod también se traducen (se ven en la pantalla Mods)
        if e.status == "ok" and e.manifest then
            local nm, ds = tr(e.manifest, "name"), tr(e.manifest, "description")
            if nm and e.name then tl[e.name] = nm end
            if ds and e.description and e.description ~= "" then tl[e.description] = ds end
        end
    end
    local function each(fn, label)
        for _, e in ipairs(act) do
            if not e.failed then
                local ok, err = pcall(fn, e, tl)
                if not ok then
                    e.failed = true
                    e.status = "error"
                    e.errors[#e.errors+1] = "Error al cargar (" .. label .. "): " .. tostring(err)
                end
            end
        end
    end
    each(registerCards, "cartas")
    each(fixCardRefs, "referencias")
    each(registerPacks, "sobres")
    each(registerBosses, "jefes")
    each(registerRuns, "expediciones")
    -- si algún mod falló a medias, se retira todo su contenido
    for _, e in ipairs(act) do
        if e.failed then
            e.counts = {cards=0, packs=0, bosses=0, runs=0}
        else M.active[e.id] = true end
    end
    local failed = false
    for _, e in ipairs(act) do if e.failed then failed = true end end
    if failed then
        M.removeFailed()
    end
    table.sort(K.packs, function(a, b)
        if a.price ~= b.price then return a.price < b.price end
        return a.id < b.id
    end)
    -- traducciones al inglés
    if next(tl) then
        local ok, Lang = pcall(require, "idioma")
        if ok and Lang and Lang.add then pcall(Lang.add, "en", tl) end
    end
end

-- Quita el contenido de los mods que fallaron a medias.
function M.removeFailed()
    local C, K = require("data.cards"), require("data.content")
    local bad = {}
    for _, e in ipairs(M.list) do if e.failed then bad[e.id] = true end end
    for _, lst in ipairs({C.list, C.tokens}) do
        for i = #lst, 1, -1 do
            local c = lst[i]
            if c.mod and bad[c.mod] then C.byId[c.id] = nil; C.isFoil[c.id], C.isFull[c.id] = nil, nil; table.remove(lst, i) end
        end
    end
    for i = #K.packs, 1, -1 do if K.packs[i].mod and bad[K.packs[i].mod] then table.remove(K.packs, i) end end
    for i = #K.enemies, 1, -1 do
        local en = K.enemies[i]
        if en.mod and bad[en.mod] then K.enemyById[en.id] = nil; table.remove(K.enemies, i) end
    end
    for id, d in pairs(K.deckById) do if d.mod and bad[d.mod] then K.deckById[id] = nil end end
    for i = #M.runs, 1, -1 do if bad[M.runs[i].mod] then table.remove(M.runs, i) end end
end

-- ============================================================================
-- Partidas guardadas con cartas de mods que ya no están --------------------
-- ============================================================================
local function known(id) return type(id) == "string" and require("data.cards").byId[id] ~= nil end

local function filterCards(list)
    local out = {}
    for _, c in ipairs(list) do
        if type(c) == "table" and known(c.id) then out[#out+1] = c end
    end
    return out
end

-- ¿Hay algún id de carta o rival de mod desconocido dentro de esta estructura?
local function hasUnknown(t, depth, seen)
    if depth > 8 or type(t) ~= "table" or seen[t] then return false end
    seen[t] = true
    local K = require("data.content")
    for k, v in pairs(t) do
        if type(v) == "string" and (k == "id" or k == "enemyId") and v:find(":", 1, true) then
            if not known(v) and not K.enemyById[v] then return true end
        elseif type(v) == "table" and hasUnknown(v, depth + 1, seen) then return true end
    end
    return false
end

local function fallbackEnemy(run, kind)
    local K = require("data.content")
    local R = require("logic.run")
    local act = R.enemyAct(run)
    local want = kind == "boss" and "boss" or kind == "elite" and "elite" or "duel"
    local pool = {}
    for _, en in ipairs(K.enemies) do
        if K.baseEnemy[en.id] and en.kind == want and en.act == act then pool[#pool+1] = en.id end
    end
    if #pool == 0 then
        for _, en in ipairs(K.enemies) do if K.baseEnemy[en.id] and en.kind == want then pool[#pool+1] = en.id end end
    end
    return pool[math.random(math.max(1, #pool))] or "polilla"
end

function M.sanitizeRun(profile)
    local run = profile.run
    if type(run) ~= "table" then return end
    local K = require("data.content")
    local C = require("data.cards")
    if type(run.cards) == "table" then run.cards = filterCards(run.cards) end
    if type(run.reward) == "table" and type(run.reward.cards) == "table" then
        run.reward.cards = filterCards(run.reward.cards)
        if #run.reward.cards == 0 and not run.reward.picked then
            -- si el botín solo traía cartas de un mod que ya no está, se sustituye por cartas comunes
            local R = require("logic.run")
            local ok, pool = pcall(R.pool, profile, 1, 2, false)
            if ok and #pool > 0 then
                for i = 1, math.min(3, #pool) do run.reward.cards[i] = {id=pool[math.random(#pool)], up=false} end
            end
        end
    end
    if type(run.shop) == "table" and type(run.shop.cards) == "table" then run.shop.cards = filterCards(run.shop.cards) end
    if type(run.stats) == "table" and type(run.stats.found) == "table" then
        local out = {}
        for _, id in ipairs(run.stats.found) do if known(id) then out[#out+1] = id end end
        run.stats.found = out
    end
    -- mesa virtual de una expedición de mod que ya no está
    if run.deck and not K.deckById[run.deck] then run.deck = "starter" end
    if type(run.custom) == "table" then
        local c = run.custom
        local function ids(list, test)
            local out = {}
            for _, id in ipairs(list or {}) do if test(id) then out[#out+1] = id end end
            return out
        end
        local isEnemy = function(id) return type(id) == "string" and K.enemyById[id] ~= nil end
        for _, act in ipairs(c.acts or {}) do
            act.enemies, act.elites = ids(act.enemies, isEnemy), ids(act.elites, isEnemy)
            if act.boss and not isEnemy(act.boss) then act.boss = nil end
        end
        c.rewards = ids(c.rewards, known)
    end
    -- nodos del mapa con rivales de mods que ya no están
    if type(run.map) == "table" then
        for _, col in pairs(run.map) do
            for _, n in pairs(col) do
                if type(n) == "table" and n.enemy and not K.enemyById[n.enemy] then
                    local ok, id = pcall(fallbackEnemy, run, n.type)
                    n.enemy = ok and id or "polilla"
                end
            end
        end
    end
    -- combate en curso con cartas o rival de mods ausentes: se descarta el combate
    local ed = run.enemyData
    local modGone = ed and ed.mod and not M.active[ed.mod]
    if run.fight and (modGone or hasUnknown(run.fight, 0, {})) then
        run.fight = nil
        run.enemyData = nil
        if run.screen == "fight" then run.screen = "map" end
    elseif modGone then
        run.enemyData = nil
    end
end

-- Después de cargar o recargar mods: arregla mazo y expedición guardados.
function M.sanitize(profile)
    if not profile then return end
    profile.mods = profile.mods or {}
    local ok, err = pcall(M.sanitizeRun, profile)
    if not ok then M.fatal = "Partida guardada: " .. tostring(err) end
    pcall(function() require("logic.mazo").ensure(profile) end)
end

-- ============================================================================
-- Carga / recarga ----------------------------------------------------------
-- ============================================================================
function M.reload(app)
    local profile = app and app.data or M.profile
    M.profile = profile
    M.fatal = nil
    local ok, err = pcall(function()
        M.unregister()
        unmountAll()
        -- olvida imágenes y caches de arte de los mods anteriores
        local okT, T = pcall(require, "ui.theme")
        if okT and T.forgetImage then for _, p in ipairs(assetPaths) do T.forgetImage(p) end end
        assetPaths = {}
        local okV, V = pcall(require, "ui.cardview")
        if okV and V.resetArt then V.resetArt() end
        M.scan(profile)
        M.register(profile)
    end)
    if not ok then
        M.fatal = tostring(err)
        pcall(M.unregister)
    end
    M.sanitize(profile)
    M.dirty = false
    return ok
end
M.load = M.reload

-- ============================================================================
-- Sobres: imágenes ---------------------------------------------------------
-- ============================================================================
-- Ruta de la imagen del sobre ("front" o "back"), o nil.
function M.packPath(pack, which)
    if not pack then return nil end
    local p = which == "back" and pack.backFile or pack.artFile
    if p and fs.getInfo(p, "file") then return p end
    return nil
end

-- Imagen del sobre de un mod (cara o dorso), o nil si no tiene.
function M.packImage(pack, which)
    local p = M.packPath(pack, which)
    if not p then return nil end
    local ok, T = pcall(require, "ui.theme")
    if not ok then return nil end
    local img = T.image(p)
    if img then return img, p end
    return nil
end

-- ============================================================================
-- Importar, instalar el ejemplo y quitar -----------------------------------
-- ============================================================================
local function safeName(name)
    name = (name or "mod"):gsub("[^%w%._%-]", "_"):gsub("^%.+", "")
    if name == "" then name = "mod" end
    return name
end

local function uniqueName(name)
    if not fs.getInfo(M.DIR .. "/" .. name) then return name end
    local base, ext = name:match("^(.*)(%.[^%.]+)$")
    if not base then base, ext = name, "" end
    local i = 2
    while fs.getInfo(M.DIR .. "/" .. base .. "_" .. i .. ext) do i = i + 1 end
    return base .. "_" .. i .. ext
end

-- Importa un archivo soltado sobre la ventana (.vesmod o .zip). Devuelve ok, mensaje.
function M.importFile(file)
    local fname = (file.getFilename and file:getFilename()) or "mod.vesmod"
    local base = fname:match("[^/\\]+$") or fname
    local low = base:lower()
    if not (low:match("%.vesmod$") or low:match("%.zip$")) then
        return false, "Solo se pueden importar archivos .vesmod o .zip."
    end
    local ok, data = pcall(function()
        file:open("r")
        local d = file:read("data")
        file:close()
        return d
    end)
    if not ok or not data then return false, "No se pudo leer el archivo." end
    if data:getSize() > 200 * 1024 * 1024 then return false, "El archivo es demasiado grande." end
    fs.createDirectory(M.DIR)
    local name = uniqueName(safeName(base))
    if not fs.write(M.DIR .. "/" .. name, data) then return false, "No se pudo guardar el mod." end
    return true, name
end

-- Copia recursivamente una carpeta (de un montaje) a la carpeta de guardado.
local function copyTree(src, dst, depth)
    if depth > 8 then return end
    fs.createDirectory(dst)
    for _, n in ipairs(fs.getDirectoryItems(src)) do
        local s, d = src .. "/" .. n, dst .. "/" .. n
        local info = fs.getInfo(s)
        if info and info.type == "directory" then copyTree(s, d, depth + 1)
        elseif info and info.type == "file" and (info.size or 0) <= 64 * 1024 * 1024 then
            local data = fs.read("data", s)
            if data then fs.write(d, data) end
        end
    end
end

-- Importa una carpeta soltada sobre la ventana (ruta completa del sistema).
function M.importDir(path)
    local tmp = M.MOUNT .. "_drop"
    pcall(fs.unmount, path)
    local ok, res = pcall(fs.mount, path, tmp, false)
    if not ok or not res then return false, "No se pudo leer la carpeta." end
    local trimmed = path:gsub("[/\\]+$", "")
    local name = uniqueName(safeName(trimmed:match("[^/\\]+$") or "mod"))
    local ok2, err = pcall(copyTree, tmp, M.DIR .. "/" .. name, 0)
    pcall(fs.unmount, path)
    if not ok2 then return false, "No se pudo copiar la carpeta: " .. tostring(err) end
    return true, name
end

-- Instala el mod de ejemplo que viene con el juego (game/mods_ejemplo/ejemplo_luna).
function M.installExample()
    if not fs.getInfo(M.EXAMPLE_SRC, "directory") then return false, "Este juego no incluye el mod de ejemplo." end
    local dst = M.DIR .. "/ejemplo_luna"
    if fs.getInfo(dst) then return false, "El mod de ejemplo ya está instalado." end
    local ok, err = pcall(copyTree, M.EXAMPLE_SRC, dst, 0)
    if not ok then return false, "No se pudo instalar: " .. tostring(err) end
    return true, "ejemplo_luna"
end

local function removeTree(path, depth)
    if depth > 8 then return end
    local info = fs.getInfo(path)
    if not info then return end
    if info.type == "directory" then
        for _, n in ipairs(fs.getDirectoryItems(path)) do removeTree(path .. "/" .. n, depth + 1) end
    end
    fs.remove(path)
end

-- Borra un mod instalado (carpeta o .vesmod).
function M.remove(e)
    if not e or not e.file then return false end
    unmountAll()
    local ok = pcall(removeTree, M.DIR .. "/" .. e.file, 0)
    return ok
end

-- Abre la carpeta de mods en el explorador (escritorio).
function M.openFolder()
    fs.createDirectory(M.DIR)
    local dir = fs.getSaveDirectory():gsub("\\", "/")
    if not dir:find("^/") then dir = "/" .. dir end
    return pcall(love.system.openURL, "file://" .. dir .. "/" .. M.DIR)
end

-- Número de mods instalados (válidos o no) y de mods con el contenido registrado ahora.
function M.installedCount() return #M.list end
function M.activeCount()
    local n = 0
    for _, e in ipairs(M.list) do if e.id and M.active[e.id] then n = n + 1 end end
    return n
end

-- Qué añade un mod, para la ficha de la pantalla Mods. Con el mod activo se usan los objetos ya
-- registrados (cartas con su estilo, jefes con retrato...); con el mod apagado solo lo que dice el manifiesto.
function M.contents(e)
    local C, K = require("data.cards"), require("data.content")
    local out = {cards={}, packs={}, bosses={}, runs={}, loaded=(e.id ~= nil and M.active[e.id] == true)}
    local m = e.manifest
    if not m then return out end
    for _, raw in ipairs(m.cards or {}) do
        local id = e.id .. ":" .. raw.id
        if out.loaded then
            local c = C.byId[id]
            if c then out.cards[#out.cards+1] = {id=id, name=c.name, type=c.type, suit=c.suit, rarity=c.rarity, cost=c.cost,
                atk=c.atk, hp=c.hp, token=c.isToken == true, live=true} end
        else
            out.cards[#out.cards+1] = {id=id, name=cleanUtf8(raw.name), type=raw.type, suit=raw.suit, rarity=raw.rarity or 1,
                cost=raw.cost or 1, atk=raw.atk, hp=raw.hp, token=raw.token == true}
        end
    end
    for _, raw in ipairs(m.packs or {}) do
        local id = e.id .. ":" .. raw.id
        local p
        if out.loaded then for _, x in ipairs(K.packs) do if x.id == id then p = x end end end
        if p then out.packs[#out.packs+1] = {id=id, name=p.name, price=p.price, count=p.count, pack=p}
        elseif not out.loaded then out.packs[#out.packs+1] = {id=id, name=cleanUtf8(raw.name), price=raw.price or 100, count=raw.count or 5} end
    end
    for _, raw in ipairs(m.bosses or {}) do
        local id = e.id .. ":" .. raw.id
        local b = out.loaded and K.enemyById[id] or nil
        if b then out.bosses[#out.bosses+1] = {id=id, name=b.name, title=b.title, hp=b.hp, act=b.act, kind=b.kind, enemy=b}
        elseif not out.loaded then
            out.bosses[#out.bosses+1] = {id=id, name=cleanUtf8(raw.name), title=cleanUtf8(raw.title or ""), hp=raw.hp, act=raw.act or 1, kind=raw.kind or "duel"}
        end
    end
    for _, raw in ipairs(m.runs or {}) do
        local id = e.id .. ":" .. raw.id
        local d = out.loaded and K.deckById[id] or nil
        if d and d.custom then
            out.runs[#out.runs+1] = {id=id, name=d.name, description=d.custom.description, acts=#d.custom.acts, deck=#d.cards, hp=d.hp}
        elseif not out.loaded then
            out.runs[#out.runs+1] = {id=id, name=cleanUtf8(raw.name), description=cleanUtf8(raw.description or ""), acts=#(raw.acts or {}), deck=#(raw.deck or {}), hp=raw.hp or 40}
        end
    end
    return out
end

-- Qué necesita un mod de fuera de sí mismo: otros mods y cartas o jefes que no existen.
-- Devuelve {mods={{id, name, state="ok"|"off"|"missing"}}, missing={{what, ref, why, mod}}}. Solo lee el manifiesto.
function M.requirements(e)
    local res = {mods={}, missing={}}
    local m = e.manifest
    if not m then return res end
    local C, K = require("data.cards"), require("data.content")
    local localCards, localBosses = {}, {}
    for _, c in ipairs(m.cards or {}) do localCards[c.id] = true end
    for _, b in ipairs(m.bosses or {}) do localBosses[b.id] = true end
    local seenMod, seenMiss = {}, {}
    -- cada falta es {what="Carta"|"Rival"|"Reliquia", ref=id, why=motivo, mod=id del mod (si procede)}
    local function miss(what, ref, why, modid)
        local key = what .. ref .. why .. (modid or "")
        if not seenMiss[key] and #res.missing < 40 then
            seenMiss[key] = true
            res.missing[#res.missing+1] = {what=what, ref=ref, why=why, mod=modid}
        end
    end
    local function modState(id)
        local o = M.byId[id]
        local st = not o and "missing" or (M.active[id] and "ok" or "off")
        if not seenMod[id] then seenMod[id] = true; res.mods[#res.mods+1] = {id=id, name=o and o.name or id, state=st} end
        return st
    end
    local function card(ref)
        if type(ref) ~= "string" then return end
        local idm, rest = ref:match("^([a-z0-9_]+):(.+)$")
        if idm and idm ~= e.id then
            if modState(idm) == "ok" and not C.byId[ref] then miss("Carta", ref, "no existe en el mod", idm) end
        elseif idm then
            if not localCards[rest] then miss("Carta", ref, "no existe") end
        elseif localCards[ref] then
        elseif ref:match("^s%d_%d+$") then
            if not C.byId[ref] then miss("Carta", ref, "no existe en esta versión del juego") end
        else miss("Carta", ref, "no existe") end
    end
    local function enemy(ref)
        if type(ref) ~= "string" then return end
        local idm, rest = ref:match("^([a-z0-9_]+):(.+)$")
        if idm and idm ~= e.id then
            if modState(idm) == "ok" and not K.enemyById[ref] then miss("Rival", ref, "no existe en el mod", idm) end
        elseif idm then
            if not localBosses[rest] then miss("Rival", ref, "no existe") end
        elseif localBosses[ref] or K.baseEnemy[ref] then
        else miss("Rival", ref, "no existe") end
    end
    for _, c in ipairs(m.cards or {}) do
        for _, k in ipairs({"enter", "death", "turn"}) do
            if type(c[k]) == "table" and c[k][1] == "summon" then card(c[k][3]) end
        end
        if type(c.summon) == "string" then card(c.summon) end
        if type(c.token) == "string" then card(c.token) end
    end
    for _, p in ipairs(m.packs or {}) do for _, ref in ipairs(p.cards or {}) do card(ref) end end
    for _, b in ipairs(m.bosses or {}) do
        for _, ref in ipairs(b.deck or {}) do card(ref) end
        if b.portraitCard then card(b.portraitCard) end
    end
    for _, r in ipairs(m.runs or {}) do
        for _, ref in ipairs(r.deck or {}) do card(ref) end
        for _, ref in ipairs(r.rewards or {}) do card(ref) end
        for _, act in ipairs(r.acts or {}) do
            if type(act) == "table" then
                for _, ref in ipairs(act.enemies or {}) do enemy(ref) end
                for _, ref in ipairs(act.elites or {}) do enemy(ref) end
                if act.boss then enemy(act.boss) end
            end
        end
        for _, rid in ipairs(r.relics or {}) do
            if type(rid) == "string" and not K.relicById[rid] then miss("Reliquia", rid, "no existe en esta versión del juego") end
        end
    end
    return res
end

-- Resumen de contenido de un mod para la pantalla Mods.
function M.summary(e)
    local c = e.counts
    local n = {c.cards, c.packs, c.bosses, c.runs}
    if n[1] + n[2] + n[3] + n[4] == 0 and e.manifest then
        -- aún sin cargar: cuenta lo que dice el manifiesto
        local m = e.manifest
        n = {#(m.cards or {}), #(m.packs or {}), #(m.bosses or {}), #(m.runs or {})}
    end
    local names = {"Cartas", "Sobres", "Rivales", "Expediciones"}
    local parts = {}
    for i = 1, 4 do if n[i] > 0 then parts[#parts+1] = names[i] .. ": " .. n[i] end end
    return table.concat(parts, " · ")
end

-- Mods activos que traen cartas coleccionables (para la pestaña del álbum).
function M.cardMods()
    local C = require("data.cards")
    local out, seen = {}, {}
    for _, c in ipairs(C.list) do
        if c.mod and not seen[c.mod] then
            seen[c.mod] = true
            out[#out+1] = M.byId[c.mod] or {id=c.mod, name=c.mod}
        end
    end
    return out
end

return M
