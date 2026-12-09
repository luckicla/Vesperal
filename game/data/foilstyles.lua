-- Estilos de foil: cada copia foil de una carta tiene SU estilo, sorteado al conseguirla (sobres del Bazar y, en
-- Vesperal Online, en el servidor: supabase/migrations/0040_foil_por_carta.sql con los MISMOS pesos).
-- Cuanto más bonito el estilo, más raro (y más espectacular la animación al conseguirlo: ui/foilfx.lua).
--
--   FS.LIST                      los 8 estilos, de más común a más raro: {id, idx (uStyle del shader), name, tier, weight, color, text}
--   FS.byId[id]                  estilo por id ("foil", "gold", "holo", "frost", "poly", "aurora", "glass", "eclipse")
--   FS.TIERS[t]                  rareza del estilo: {name, color} (1 Común .. 5 Legendario)
--   FS.roll(rnd)                 sortea un estilo (rnd() en [0, 1); por defecto love.math.random o math.random)
--   FS.reconcile(d, rnd)         deja d.foilStyles[id] (lista, una entrada por copia foil) cuadrado con d.foils[id]
--   FS.add(d, id, style)         apunta una copia foil nueva con su estilo
--   FS.shown(d, id)              estilo con el que se ve la carta: el elegido en el álbum (d.foilShow[id]) o el más raro que tengas
--   FS.copies(d, id)             {{style, count}, ...} de más raro a más común
-- Sin dependencias de LÖVE (lo usan también las pruebas y el arnés).
local FS = {}

FS.TIERS = {
    {name = "Común",      color = {.78, .80, .86}},
    {name = "Poco común", color = {.45, .86, .62}},
    {name = "Raro",       color = {.42, .66, 1.0}},
    {name = "Épico",      color = {.80, .50, 1.0}},
    {name = "Legendario", color = {1.0, .78, .36}},
}

-- idx: número del efecto en ui/cardfx.lua (uStyle). Los 4 primeros conservan su número de siempre.
-- weight: probabilidad en tantos por mil (suman 1000). ¡Igual que en el servidor (0040)!
FS.LIST = {
    {id = "foil",    idx = 0, name = "Foil",         tier = 1, weight = 340, color = {.62, .84, 1.0},
     text = "Lámina plateada y azul con bandas de reflejo."},
    {id = "gold",    idx = 4, name = "Pan de oro",   tier = 1, weight = 220, color = {1.0, .80, .36},
     text = "Oro batido a martillo: cada golpe atrapa la luz."},
    {id = "holo",    idx = 1, name = "Holográfico",  tier = 2, weight = 160, color = {.96, .46, .82},
     text = "Película rojo-violeta con rejilla de rombos y chispas."},
    {id = "frost",   idx = 5, name = "Escarcha",     tier = 2, weight = 110, color = {.64, .94, 1.0},
     text = "Facetas de hielo que refractan y copos que titilan."},
    {id = "poly",    idx = 2, name = "Polícromo",    tier = 3, weight = 80,  color = {.62, 1.0, .52},
     text = "Arcoíris saturado que fluye por toda la carta."},
    {id = "aurora",  idx = 6, name = "Aurora",       tier = 3, weight = 50,  color = {.36, 1.0, .72},
     text = "Cortinas de aurora boreal bajo un cielo de estrellas."},
    {id = "glass",   idx = 7, name = "Vidriera",     tier = 4, weight = 30,  color = {.98, .40, .46},
     text = "Vidriera de colores con plomo: la luz la atraviesa."},
    {id = "eclipse", idx = 3, name = "Eclipse",      tier = 5, weight = 10,  color = {.80, .56, 1.0},
     text = "Negativo de noche con corona dorada y polvo de estrellas."},
}
FS.byId, FS.byIdx, FS.order = {}, {}, {}
local total = 0
for i, s in ipairs(FS.LIST) do
    s.rank = i                 -- 1 el más común .. 8 el más raro
    FS.byId[s.id] = s
    FS.byIdx[s.idx] = s
    total = total + s.weight
end
FS.TOTAL = total
assert(total == 1000, "los pesos de los foils tienen que sumar 1000")

-- Probabilidad (0..1) y texto «1 de cada N».
function FS.chance(id) local s = FS.byId[id]; return s and s.weight / FS.TOTAL or 0 end
function FS.chanceText(id)
    local p = FS.chance(id)
    if p <= 0 then return "" end
    if p >= .1 then return string.format("%d %%", math.floor(p * 100 + .5)) end
    return "1 de cada " .. math.floor(1 / p + .5)
end

local function defaultRnd()
    if love and love.math and love.math.random then return love.math.random() end
    return math.random()
end

function FS.roll(rnd)
    local x = (rnd or defaultRnd)() * FS.TOTAL
    local acc = 0
    for _, s in ipairs(FS.LIST) do
        acc = acc + s.weight
        if x < acc then return s.id end
    end
    return FS.LIST[1].id
end

function FS.valid(id) return type(id) == "string" and FS.byId[id] ~= nil end

-- Acabados de las cartas de un jugador que viajan con la partida online (spec.cos del servidor -> vistas -> el rival los ve):
--   {card_id = {foil = "<id de estilo>", full = true}}. Limpia lo que llegue: solo ids de carta conocidos (isCard(id), si se
--   da), solo estilos de la lista (FS.valid; foil = true vale "foil"; cualquier otro valor se descarta), nada de otros tipos, como mucho 300 cartas.
--   Devuelve una tabla nueva (vacia si no hay nada). Sin dependencias de LOVE: la usan el servidor y el cliente.
function FS.cleanCos(t, isCard)
    local out, n = {}, 0
    if type(t) ~= "table" then return out end
    for id, v in pairs(t) do
        if n >= 300 then break end
        if type(id) == "string" and #id <= 48 and type(v) == "table" and (not isCard or isCard(id)) then
            local e = {}
            if v.foil == true then e.foil = "foil" elseif FS.valid(v.foil) then e.foil = v.foil end
            if v.full == true then e.full = true end
            if e.foil or e.full then out[id] = e; n = n + 1 end
        end
    end
    return out
end
function FS.rankOf(id) local s = FS.byId[id]; return s and s.rank or 0 end
function FS.tierOf(id) local s = FS.byId[id]; return s and FS.TIERS[s.tier] or FS.TIERS[1], s and s.tier or 1 end

-- Ordena de más raro a más común.
local function rarer(a, b) return (FS.byId[a] and FS.byId[a].rank or 0) > (FS.byId[b] and FS.byId[b].rank or 0) end

-- Cuadra la lista de estilos de cada carta con su número de foils: a las copias sin estilo (perfiles de antes, foils
-- importados) se les sortea uno; si sobran estilos (se perdió una copia), se quitan primero los más comunes.
function FS.reconcile(d, rnd)
    if type(d) ~= "table" then return 0 end
    d.foils = d.foils or {}
    local fs = type(d.foilStyles) == "table" and d.foilStyles or {}
    d.foilStyles = fs
    -- estilo «guardado» de perfiles viejos (app.data.foilStyle[id] = "holo"): pasa a ser el de la primera copia
    local old = type(d.foilStyle) == "table" and d.foilStyle or nil
    local changed = 0
    for id, list in pairs(fs) do
        if type(list) ~= "table" then fs[id] = nil; changed = changed + 1
        else
            local clean = {}
            for i = 1, #list do if FS.valid(list[i]) then clean[#clean + 1] = list[i] end end
            if #clean ~= #list then fs[id] = clean; changed = changed + 1 end
        end
    end
    for id, n in pairs(d.foils) do
        n = math.max(0, math.floor(tonumber(n) or 0))
        local list = fs[id] or {}
        while #list < n do
            local s = (#list == 0 and old and FS.valid(old[id])) and old[id] or FS.roll(rnd)
            list[#list + 1] = s
            changed = changed + 1
        end
        if #list > n then
            table.sort(list, rarer)
            while #list > n do list[#list] = nil; changed = changed + 1 end
        end
        fs[id] = #list > 0 and list or nil
    end
    for id in pairs(fs) do
        if (tonumber(d.foils[id]) or 0) <= 0 then fs[id] = nil; changed = changed + 1 end
    end
    if old then d.foilStyle = nil end
    if type(d.foilShow) == "table" then
        for id, s in pairs(d.foilShow) do
            local ok = false
            for _, x in ipairs(fs[id] or {}) do if x == s then ok = true end end
            if not ok then d.foilShow[id] = nil end
        end
    end
    return changed
end

function FS.add(d, id, style)
    d.foilStyles = type(d.foilStyles) == "table" and d.foilStyles or {}
    local list = d.foilStyles[id] or {}
    list[#list + 1] = FS.valid(style) and style or FS.roll()
    d.foilStyles[id] = list
    return list[#list]
end

-- Estilo con el que se ve una carta foil tuya (nil si no tienes ninguna copia foil con estilo).
function FS.shown(d, id)
    if type(d) ~= "table" then return nil end
    local list = type(d.foilStyles) == "table" and d.foilStyles[id] or nil
    if not list or #list == 0 then return nil end
    local pick = type(d.foilShow) == "table" and d.foilShow[id] or nil
    if pick then for _, s in ipairs(list) do if s == pick then return s end end end
    local best
    for _, s in ipairs(list) do if FS.valid(s) and (not best or rarer(s, best)) then best = s end end
    return best
end

-- Copias foil de una carta agrupadas por estilo, de más raro a más común.
function FS.copies(d, id)
    local out, at = {}, {}
    local list = type(d) == "table" and type(d.foilStyles) == "table" and d.foilStyles[id] or {}
    for _, s in ipairs(list) do
        if FS.valid(s) then
            if not at[s] then at[s] = #out + 1; out[#out + 1] = {style = s, count = 0} end
            out[at[s]].count = out[at[s]].count + 1
        end
    end
    table.sort(out, function(a, b) return rarer(a.style, b.style) end)
    return out
end

return FS
