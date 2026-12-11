-- Idiomas: el juego está escrito en español y se traduce al pintar el texto.
-- L.tr busca la frase entera; si no está (texto con números o nombres dentro), traduce
-- por trozos de una sola pasada, del trozo más largo al más corto y respetando palabras.
local L = {lang = "en"}
local dict = {en = require("lang_en")}
-- Traducciones extra por zona (así cada parte del juego puede tener su archivo sin pisarse).
-- Las frases de Vesperal Online (lang_en_online) no pisan las del juego normal: en Vesperal se traduce exactamente
-- igual que antes del online; solo en Vesperal Online sustituyen a las que coinciden (p. ej. «Faltan »).
local okMode, Mode = pcall(require, "appmode")
local onlineMode = okMode and Mode.detect() == "online"
for _, extra in ipairs({"lang_en_rest", "lang_en_events", "lang_en_bazaar", "lang_en_mods", "lang_en_extra", "lang_en_eclipse", "lang_en_cartas_nuevas", "lang_en_foil", "lang_en_tutorial", "lang_en_cursor", "lang_en_novedades", "lang_en_ordenar", "lang_en_online"}) do
    local ok, t = pcall(require, extra)
    if ok and type(t) == "table" then
        local keep = extra == "lang_en_online" and not onlineMode
        for k, v in pairs(t) do if not (keep and dict.en[k] ~= nil) then dict.en[k] = v end end
    end
end
local index, outputs, cache = {}, {}, {}
local build   -- se define más abajo
-- Los mods pueden añadir frases con L.add("en", {["frase"]="phrase"}).
function L.add(lang, t)
    dict[lang] = dict[lang] or {}
    for k, v in pairs(t) do dict[lang][k] = v end
    -- si ya estaba construido el índice de ese idioma, se rehace con las frases nuevas
    if index[lang] and build then build(lang) end
end

local function isLetter(b) return b and (b >= 128 or (b >= 48 and b <= 57) or (b >= 65 and b <= 90) or (b >= 97 and b <= 122)) end

function build(lang)
    local d = dict[lang]
    local idx, outs = {}, {}
    for es, tr in pairs(d) do
        outs[tr] = true
        -- palabras cortas sueltas solo se traducen si son el texto entero
        if not (not es:find(" ") and #es <= 5) then
            local b = es:byte(1)
            idx[b] = idx[b] or {}
            table.insert(idx[b], es)
        end
    end
    for _, list in pairs(idx) do table.sort(list, function(a, b) return #a > #b end) end
    index[lang], outputs[lang], cache[lang] = idx, outs, {}
end

function L.set(lang)
    L.lang = (lang == "es") and "es" or "en"
    if L.lang ~= "es" and not index[L.lang] then build(L.lang) end
end

function L.tr(s)
    if L.lang == "es" or type(s) ~= "string" or s == "" then return s end
    local c = cache[L.lang]
    local hit = c[s]
    if hit then return hit end
    local d = dict[L.lang]
    local r = d[s]
    if not r then
        if outputs[L.lang][s] then r = s
        else
            local idx = index[L.lang]
            local parts, i, n = {}, 1, #s
            while i <= n do
                local b = s:byte(i)
                local list = idx[b]
                local done = false
                if list and (i == 1 or not isLetter(s:byte(i - 1)) or not isLetter(b)) then
                    for _, key in ipairs(list) do
                        local kl = #key
                        if s:sub(i, i + kl - 1) == key then
                            local last = key:byte(kl)
                            local nextb = s:byte(i + kl)
                            if not (isLetter(last) and isLetter(nextb)) then
                                parts[#parts+1] = d[key]
                                i = i + kl
                                done = true
                                break
                            end
                        end
                    end
                end
                if not done then parts[#parts+1] = s:sub(i, i); i = i + 1 end
            end
            r = table.concat(parts)
        end
    end
    -- la caché no crece sin límite (textos con números que cambian)
    if (c.__n or 0) > 4000 then c = {}; cache[L.lang] = c end
    c[s] = r
    c.__n = (c.__n or 0) + 1
    return r
end

L.set("en")
return L
