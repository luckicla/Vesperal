-- Orden de las listas y rejillas de cartas: un módulo común para el Álbum, el editor de mazos, el visor de mazo, trueques...
-- Opciones: Coste, Nombre, Rareza, Casa, Tipo, Ataque, Vida y, en la colección, Cantidad y «Álbum» (el orden de siempre).
-- (No hay dato de cuándo se consiguió cada carta, así que no existe «Nuevas primero».)
-- Cada opción se puede ordenar ascendente o descendente: pulsar otra vez la opción elegida invierte el sentido.
-- El orden elegido se guarda por sitio en app.data.options[clave] como «opción:asc» / «opción:desc».
--
-- Uso:
--   local O = require("ui.ordenar")
--   O.sort(lista, app, "sort_album", {def = function(it) return carta end, qty = function(it) return n end, up = ..., default = "cost"})
--   O.button(app, "sort_album", x, y, w, h, {default = "cost", qty = true, onChange = function() ... end})   -- el selector
--   O.flush(app)    -- al FINAL del dibujo de la pantalla: pinta el menú desplegable encima de todo
local T = require("ui.theme")
local C = require("data.cards")
local Lang = require("idioma")
local g = love.graphics
local O = {}

-- id, nombre, sentido por defecto (desc = true: lo más alto primero)
O.OPTS = {
    {id = "cost",   name = "Coste",    desc = false},
    {id = "name",   name = "Nombre",   desc = false},
    {id = "rarity", name = "Rareza",   desc = true},
    {id = "suit",   name = "Casa",     desc = false},
    {id = "type",   name = "Tipo",     desc = false},
    {id = "atk",    name = "Ataque",   desc = true},
    {id = "hp",     name = "Vida",     desc = true},
    {id = "qty",    name = "Cantidad", desc = true,  only = "qty"},
    {id = "album",  name = "Álbum",    desc = false, only = "album"},
}
local BY = {}
for _, o in ipairs(O.OPTS) do BY[o.id] = o end

local TYPE_RANK = {unit = 1, reinforce = 2, spell = 3, artifact = 4, equip = 5}

-- Nombre traducido, en minúsculas y sin tildes (para que «Égida» no acabe detrás de la Z).
local FOLD = {["á"]="a",["é"]="e",["í"]="i",["ó"]="o",["ú"]="u",["ü"]="u",["ñ"]="n",["Á"]="a",["É"]="e",["Í"]="i",["Ó"]="o",["Ú"]="u",["Ñ"]="n"}
local nameCache = {}
local function nameKey(def)
    local lang = Lang.lang or "es"
    local nc = nameCache[lang]
    if not nc then nc = {}; nameCache[lang] = nc end
    local k = nc[def.id]
    if not k then
        k = Lang.tr(def.name or def.id or ""):gsub("[\195][\128-\191]", function(ch) return FOLD[ch] end):lower()
        nc[def.id] = k
    end
    return k
end

-- Rareza para ordenar: las cartas «black» (el Jester) cuentan como Mítica (su rareza no se muestra).
local function rarityOf(def) return def.black and 3 or def.rarity or 1 end

-- Estado -------------------------------------------------------------------------------------------------------------
-- Lee el orden guardado de un sitio: devuelve id de opción y si es descendente.
function O.get(app, key, default)
    local dflt = BY[default or "cost"] and (default or "cost") or "cost"
    local v = app and app.data and app.data.options and app.data.options[key]
    if type(v) == "string" then
        local id, dir = v:match("^(%w+):(%a+)$")
        if id and BY[id] then return id, dir == "desc" end
    end
    return dflt, BY[dflt].desc
end

function O.set(app, key, id, desc)
    if not (app and app.data and app.data.options) then return end
    app.data.options[key] = id .. ":" .. (desc and "desc" or "asc")
    if app.save then pcall(app.save, app) end
end

-- Comparador ---------------------------------------------------------------------------------------------------------
-- acc.def(it) -> carta (obligatorio); acc.up(it) -> mejorada; acc.qty(it) -> copias; acc.extra(a, b) -> -1/0/1 (desempate propio).
-- Las cartas sin valor (p. ej. un hechizo en Ataque) van siempre al final, en cualquier sentido.
local function value(by, it, i, acc)
    local d = acc.def(it)
    if by == "cost" then return C.cost(d.id, acc.up and acc.up(it) or false) end
    if by == "name" then return nameKey(d) end
    if by == "rarity" then return rarityOf(d) end
    if by == "suit" then return d.suit or 0 end
    if by == "type" then return TYPE_RANK[d.type] or 9 end
    if by == "atk" or by == "hp" then
        local a, h = C.stats(d.id, acc.up and acc.up(it) or false)
        if by == "atk" then return a else return h end
    end
    if by == "qty" then return acc.qty and acc.qty(it) or 0 end
    if by == "album" then return i end
    return 0
end

-- Ordena `list` en el sitio (estable: el último desempate es la posición de partida).
function O.sortBy(list, by, desc, acc)
    if not BY[by] then by = "cost" end
    local rows = {}
    for i, it in ipairs(list) do
        local d = acc.def(it)
        rows[i] = {it = it, i = i, d = d, v = value(by, it, i, acc),
            cost = C.cost(d.id, acc.up and acc.up(it) or false), name = nameKey(d), suit = d.suit or 0, up = acc.up and acc.up(it) and 1 or 0}
    end
    -- acc.hidden(it): cartas que el jugador aún no ha descubierto. Van siempre al final en su orden de partida, para que
    -- ordenar por coste, rareza... no dé pistas de cómo son
    if acc.hidden and by ~= "album" then for _, r in ipairs(rows) do r.hid = acc.hidden(r.it) and true or false end end   -- (el orden del álbum de siempre no cambia)
    table.sort(rows, function(a, b)
        if a.hid ~= b.hid then return not a.hid end
        if a.hid then return a.i < b.i end
        if a.v ~= b.v then
            if a.v == nil then return false end
            if b.v == nil then return true end
            if desc then return a.v > b.v end
            return a.v < b.v
        end
        if a.cost ~= b.cost then return a.cost < b.cost end
        if a.suit ~= b.suit then return a.suit < b.suit end
        if a.name ~= b.name then return a.name < b.name end
        if acc.extra then
            local r = acc.extra(a.it, b.it)
            if r and r ~= 0 then return r < 0 end
        end
        if a.up ~= b.up then return a.up < b.up end
        return a.i < b.i
    end)
    for i, r in ipairs(rows) do list[i] = r.it end
    return list
end

-- Ordena según lo guardado en app.data.options[key]. acc.default: opción por defecto del sitio.
function O.sort(list, app, key, acc)
    local by, desc = O.get(app, key, acc.default)
    return O.sortBy(list, by, desc, acc)
end

-- Selector -----------------------------------------------------------------------------------------------------------
O.open = nil        -- clave del selector desplegado
O.pending = nil     -- selector de este fotograma (lo pinta O.flush)

local function arrow(cx, cy, up, col)
    T.color(col or T.gold)
    local s = 4
    if up then g.polygon("fill", cx - s, cy + s * .6, cx + s, cy + s * .6, cx, cy - s * .8)
    else g.polygon("fill", cx - s, cy - s * .6, cx + s, cy - s * .6, cx, cy + s * .8) end
end

local function choices(ctx)
    local out = {}
    for _, o in ipairs(O.OPTS) do
        if not o.only or ctx[o.only] then out[#out + 1] = o end
    end
    return out
end

-- Botón «Ordenar: <opción> ↑/↓». ctx: default, qty (ofrece «Cantidad»), album (ofrece «Álbum»), onChange().
-- Al pulsarlo se despliega la lista de opciones (O.flush); elegir otra la aplica, volver a elegir la actual invierte el sentido.
function O.button(app, key, x, y, w, h, ctx)
    ctx = ctx or {}
    local by, desc = O.get(app, key, ctx.default)
    if not BY[by] or (BY[by].only and not ctx[BY[by].only]) then by, desc = ctx.default or "cost", BY[ctx.default or "cost"].desc end
    O.seen = O.seen or {}
    if O.open == key and O.seen[key] and (app.t or 0) - O.seen[key] > .5 then O.open = nil end   -- se salió de la pantalla con el menú abierto
    O.seen[key] = app.t or 0
    local opened = O.open == key
    local full = Lang.tr("Ordenar:") .. " " .. Lang.tr(BY[by].name)
    local short = Lang.tr(BY[by].name)
    T.button(app, "ord_btn_" .. key, "", x, y, w, h, function() O.open = (not opened) and key or nil end, {
        style = opened and "normal" or "ghost", selected = opened, size = 14,
        content = function(cx, cy, cw, ch, col)
            -- el texto se encoge (o pierde «Ordenar:») hasta caber a la izquierda de la flecha
            local room = cw - 26
            local label, size = full, 15
            while size > 11 and T.width(label, "ui", size) > room do size = size - 1 end
            if T.width(label, "ui", size) > room then
                label, size = short, 14
                while size > 11 and T.width(label, "ui", size) > room do size = size - 1 end
            end
            T.shadowText(label, cx + 2, cy + (ch - T.font("ui", size):getHeight()) / 2, "ui", size, col)
            arrow(cx + cw - 9, cy + ch / 2, not desc, col)
        end})
    O.pending = {key = key, x = x, y = y, w = w, h = h, ctx = ctx}
end

-- Menú desplegable (llamar al final del dibujo: queda encima y sus zonas de clic ganan a las de debajo).
function O.flush(app)
    local p = O.pending
    O.pending = nil
    if not p then O.open = nil; return end
    if O.open ~= p.key then return end
    local ctx, key = p.ctx, p.key
    local opts = choices(ctx)
    local by, desc = O.get(app, key, ctx.default)
    local rh, pad = 34, 8
    local pw = math.max(p.w, 190)
    local ph = #opts * rh + pad * 2
    local px = math.max(8, math.min(T.W - pw - 8, p.x + p.w - pw))
    local py = p.y + p.h + 4
    if py + ph > T.H - 6 then py = math.max(6, p.y - ph - 4) end
    -- un clic fuera cierra el menú (y no hace nada más); se registra antes que las opciones para que estas manden
    T.hit(app, -2000, -2000, 5000, 5000, function() O.open = nil end, "ord_out")
    T.panel(px, py, pw, ph, {fill = {.06, .045, .085}})
    for i, o in ipairs(opts) do
        local sel = o.id == by
        local oy = py + pad + (i - 1) * rh
        T.button(app, "ord_" .. key .. "_" .. o.id, "", px + pad, oy, pw - pad * 2, rh - 2, function()
            local nd
            if sel then nd = not desc else nd = o.desc end
            O.set(app, key, o.id, nd)
            if ctx.onChange then ctx.onChange(o.id, nd) end
        end, {style = sel and "normal" or "ghost", selected = sel, size = 14,
            content = function(cx, cy, cw, ch, col)
                T.shadowText(o.name, cx + 4, cy + (ch - T.font("ui", 14):getHeight()) / 2, "ui", 14, col)
                if sel then arrow(cx + cw - 10, cy + ch / 2, not desc, col) end
            end})
    end
end

return O
