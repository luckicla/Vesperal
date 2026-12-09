-- Tu mazo: las 17 cartas con las que empiezas cada expedición, elegidas de tu colección.
local C = require("data.cards")
local K = require("data.content")
local M = {}

M.SIZE = 17       -- máximo (lo que cabe bonito en la planificación)
M.MIN = 10        -- mínimo para poder jugar
M.MAXCOPY = 3

-- Las 26 cartas con las que empieza todo jugador: el mazo inicial y nueve más para ir variando.
M.GIFT = {}
for _, id in ipairs(K.deckById.starter.cards) do M.GIFT[#M.GIFT + 1] = id end
for _, id in ipairs({"s1_4", "s2_3", "s2_4", "s3_4", "s3_5", "s4_2", "s4_5", "s1_23", "s3_24"}) do M.GIFT[#M.GIFT + 1] = id end

local function countList(list)
    local n = {}
    for _, id in ipairs(list) do n[id] = (n[id] or 0) + 1 end
    return n
end

-- Copias que puedes meter en el mazo: las que tienes de verdad en tu colección
-- (empiezas con 26; los sobres te dan más).
function M.available(profile, id)
    if not C.byId[id] then return 0 end
    -- el servidor solo conoce las cartas del juego: en el mazo online no entran las de los mods
    if C.byId[id].mod and M.isOnline(profile) then return 0 end
    local n = profile.collection[id] or 0
    -- las comunes de serie son de todo el mundo desde el principio (como en el Álbum, logic/run.lua R.owned, y en el
    -- servidor, 0044): se pueden meter en el mazo aunque nunca te hayan salido en un sobre
    if C.byId[id].rarity == 1 and not C.byId[id].set then n = math.max(n, M.MAXCOPY) end
    return math.min(M.MAXCOPY, n)
end

-- Primera vez: regalo de 26 cartas y mazo por defecto.
-- Devuelve cuántas cartas del mazo se han quitado por no tenerlas (colección que cambió).
function M.ensure(profile)
    profile.collection = profile.collection or {}
    if not profile.mazoInit then
        profile.mazoInit = true
        local need = countList(M.GIFT)
        for id, n in pairs(need) do
            profile.collection[id] = math.max(profile.collection[id] or 0, n)
        end
        profile.mazo = {}
        for _, id in ipairs(K.deckById.starter.cards) do profile.mazo[#profile.mazo + 1] = id end
    end
    profile.mazo = profile.mazo or {}
    -- quita lo que ya no se pueda usar (por si cambió la colección)
    -- las cartas de mods que no están (mod desactivado o desinstalado) se apartan en mazoOff
    -- y vuelven al mazo si el mod vuelve (nunca se borran de la partida)
    profile.mazoOff = type(profile.mazoOff) == "table" and profile.mazoOff or {}
    local used, clean, removed = {}, {}, 0
    for _, id in ipairs(profile.mazo) do
        used[id] = (used[id] or 0) + 1
        if C.byId[id] then
            if used[id] <= M.available(profile, id) then clean[#clean + 1] = id else removed = removed + 1 end
        elseif type(id) == "string" and id:find(":", 1, true) and #profile.mazoOff < 60 then
            profile.mazoOff[#profile.mazoOff + 1] = id
        end
    end
    for i = #profile.mazoOff, 1, -1 do
        local id = profile.mazoOff[i]
        if C.byId[id] then
            used[id] = (used[id] or 0) + 1
            if #clean < M.SIZE and used[id] <= M.available(profile, id) then clean[#clean + 1] = id end
            table.remove(profile.mazoOff, i)
        end
    end
    profile.mazo = clean
    return removed
end

-- Mazo propio de Vesperal Online ------------------------------------------------------------------
-- Vesperal y Vesperal Online son dos juegos: la colección, el oro, los ajustes, la foto y las barajas compradas son
-- de la cuenta (compartidos), pero el MAZO de 17 cartas y la baraja elegida para jugar online son propios.
-- Se guardan en profile.online = {mazo, mazoOff, deck, poker}; la primera vez son una copia de los del juego normal y
-- a partir de ahí son independientes (se suben al servidor aparte: online/sync.lua, save_online_decks).
-- El resto del código no distingue: pide el juego de datos con Mz.data(app) y usa las mismas funciones de siempre
-- (Mz.add, Mz.remove, Mz.auto, Mz.ensure...). El juego de datos online hereda (por metatabla) lo demás del perfil
-- (colección, foils...) para que la colección compartida se lea igual en los dos.
local function attach(d, o)
    local mt = getmetatable(o)
    if not mt or mt.__d ~= d then setmetatable(o, {__index = d, __d = d}) end
    return o
end

-- ¿Es este perfil el juego de datos online (y no el del juego normal)?
function M.isOnline(profile)
    local mt = getmetatable(profile)
    return mt ~= nil and mt.__d ~= nil
end

-- El juego de datos online de un perfil. La primera vez se crea como copia del mazo actual del jugador (sin cartas de
-- mods, que el servidor no conoce); devuelve también true si acaba de crearse.
function M.online(d)
    local o = rawget(d, "online")
    local created = false
    if type(o) ~= "table" then
        o = {mazo = {}, mazoOff = {}, mazoInit = true, deck = "starter", poker = "clasica"}
        for _, id in ipairs(d.mazo or {}) do
            if C.byId[id] and not C.byId[id].mod then o.mazo[#o.mazo + 1] = id end
        end
        d.online = o
        created = true
    end
    attach(d, o)
    -- campos propios (nunca heredados del normal)
    if type(rawget(o, "mazo")) ~= "table" then o.mazo = {} end
    if type(rawget(o, "mazoOff")) ~= "table" then o.mazoOff = {} end
    o.mazoInit = true
    -- la baraja de héroe y la de póker elegidas deben ser tuyas (compradas: de la cuenta)
    if type(o.deck) ~= "string" or not (o.deck == "starter" or (d.decks or {})[o.deck]) then o.deck = "starter" end
    if type(o.poker) ~= "string" or not (o.poker == "clasica" or (d.pokerDecks or {})[o.poker]) then o.poker = "clasica" end
    return o, created
end

-- Datos del mazo que toca en este modo: en Vesperal Online, los propios del online; en el juego normal, el perfil de
-- siempre (sin cambios). Es el único acceso: no hay «if online» repartidos por las escenas.
function M.data(app)
    local d = app.data
    if app.mode ~= "online" then return d end
    local o, created = M.online(d)
    if created and app.save then pcall(app.save, app) end   -- sube la copia al servidor (online/sync.lua lo ve al guardar)
    return o
end

-- Mazo online de un perfil limpio de cartas que ya no tienes (colección compartida). Devuelve cuántas quitó.
function M.ensureOnline(d)
    return M.ensure((M.online(d)))
end

function M.count(profile, id)
    local n = 0
    for _, x in ipairs(profile.mazo or {}) do if x == id then n = n + 1 end end
    return n
end

function M.valid(profile)
    return profile.mazo and #profile.mazo >= M.MIN and #profile.mazo <= M.SIZE
end

function M.canAdd(profile, id)
    return #profile.mazo < M.SIZE and M.count(profile, id) < M.available(profile, id)
end

function M.add(profile, id)
    if not M.canAdd(profile, id) then return false end
    profile.mazo[#profile.mazo + 1] = id
    return true
end

function M.remove(profile, id)
    for i = #profile.mazo, 1, -1 do
        if profile.mazo[i] == id then table.remove(profile.mazo, i); return true end
    end
    return false
end

-- Cartas usables de la colección (con sus copias disponibles).
function M.pool(profile)
    local out = {}
    for _, c in ipairs(C.list) do
        if M.available(profile, c.id) > 0 then out[#out + 1] = c end
    end
    return out
end

-- Valor aproximado de una carta para el mazo automático.
local function score(c)
    local s = c.rarity * 2.2
    if c.type == "unit" or c.type == "reinforce" then
        s = s + ((c.atk or 0) + (c.hp or 0)) / (c.cost + 1.5) * 2
        if c.kw then
            for k in pairs(c.kw) do s = s + .6 end
        end
        if c.enter then s = s + .8 end
    else
        s = s + 1.6
    end
    if c.cost >= 7 then s = s - 1.5 end
    return s
end

-- Mazo automático: dos palos principales, buena curva de maná y suficientes criaturas.
function M.auto(profile)
    local pool = M.pool(profile)
    -- palos con más fuerza en tu colección
    local suitScore = {0, 0, 0, 0}
    for _, c in ipairs(pool) do
        suitScore[c.suit] = suitScore[c.suit] + score(c) * M.available(profile, c.id)
    end
    local order = {1, 2, 3, 4}
    table.sort(order, function(a, b) return suitScore[a] > suitScore[b] end)
    local main = {[order[1]] = 1, [order[2]] = .85, [order[3]] = .45, [order[4]] = .45}
    -- candidatos: cada copia por separado; la segunda y tercera copia valen algo menos
    local cand = {}
    for _, c in ipairs(pool) do
        local base = score(c) * main[c.suit]
        for k = 1, M.available(profile, c.id) do
            cand[#cand + 1] = {c=c, v=base - (k - 1) * 1.1}
        end
    end
    table.sort(cand, function(a, b) return a.v > b.v end)
    -- huecos de la curva: coste 0-1, 2, 3, 4, 5+
    local function bucket(c) return c.cost <= 1 and 1 or c.cost == 2 and 2 or c.cost == 3 and 3 or c.cost == 4 and 4 or 5 end
    local cap = {4, 5, 4, 3, 2}
    local have = {0, 0, 0, 0, 0}
    local units, spells = 0, 0
    local deck = {}
    local taken = {}
    for _, e in ipairs(cand) do
        if #deck >= M.SIZE then break end
        local c = e.c
        local b = bucket(c)
        local isUnit = c.type == "unit" or c.type == "reinforce"
        if have[b] < cap[b] and (isUnit or spells < 6) then
            deck[#deck + 1] = c.id; taken[e] = true
            have[b] = have[b] + 1
            if isUnit then units = units + 1 else spells = spells + 1 end
        end
    end
    -- si faltan, se rellena con lo mejor que quede
    for _, e in ipairs(cand) do
        if #deck >= M.SIZE then break end
        if not taken[e] then deck[#deck + 1] = e.c.id; taken[e] = true end
    end
    table.sort(deck, function(a, b)
        local ca, cb = C.byId[a], C.byId[b]
        if ca.cost ~= cb.cost then return ca.cost < cb.cost end
        return ca.name < cb.name
    end)
    profile.mazo = deck
end

return M
