-- Inventario de Vesperal Online (escena «online_inventory»; el archivo se llama inventory.lua). Es el botón «Inventario» del
-- menú principal online (antes «Mi cuenta», que ahora se abre desde tu retrato de arriba a la izquierda).
--
-- Enseña TODO lo que has conseguido en la Tienda (get_shop: owned) por categorías: marcos, títulos, placas, emblemas, fondos,
-- frases, dorsos de carta y de póker, efectos de entrada y de victoria, mazos de duelo y barajas de póker. (Los estilos de foil
-- ya no están: cada copia foil tiene el suyo y se ve en el álbum.)
--   * izquierda: las categorías con cuántos tienes de cada una;
--   * centro: tus objetos de esa categoría (miniaturas de la Tienda), con el que llevas puesto marcado;
--   * derecha: la vista previa (tu tarjeta de perfil con el objeto puesto, el dorso en grande, el efecto en
--     marcha, la caja del mazo) y Equipar / Quitar.
-- Equipar es lo mismo que en la Tienda: Shop.equip (RPC equip_cosmetic); el mazo y la baraja de póker de Vesperal Online son
-- los del juego de datos online (logic/mazo.lua: Mz.online, se suben con save_online_decks). Nada se dibuja por código: solo
-- las piezas que ya usa la Tienda (online/cosmetics.lua, online/cosfx.lua, miniaturas de online/scenes/shop.lua).
require("online.i18n")
local T = require("ui.theme")
local B = require("ui.backdrop")
local X = require("ui.fx")
local Auth = require("online.auth")
local UI = require("online.ui")
local I = require("online.i18n")
local Shop = require("online.shop")
local Cos = require("online.cosmetics")
local Cosfx = require("online.cosfx")
local Lang = require("idioma")
local g = love.graphics
local S = {}

pcall(function() require("online.presence").registerScene("online_inventory", "online", "Mirando su inventario") end)

local function tr(s) return Lang.tr(s) end
local function ease(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end
local function clamp(v, a, b) return math.max(a, math.min(b, v)) end

-- Categorías, en orden. icon: iconos del juego (art/iconos). cell: forma de las miniaturas.
local CATS = {
    {kind = "frame",      icon = "crown",  cell = "tall"},
    {kind = "title",      icon = "star",   cell = "wide"},
    {kind = "nameplate",  icon = "book",   cell = "wide"},
    {kind = "emblem",     icon = "shield", cell = "small"},
    {kind = "background", icon = "luna",   cell = "wide"},
    {kind = "phrase",     icon = "heart",  cell = "wide"},
    {kind = "card_back",  icon = "card",   cell = "tall"},
    {kind = "poker_back", icon = "chip",   cell = "tall"},
    {kind = "entry_fx",   icon = "fire",   cell = "tall"},
    {kind = "win_fx",     icon = "swords", cell = "tall"},
    {kind = "deck",       icon = "deck",   cell = "tall", label = "Mazos de duelo", one = "Mazo"},
    {kind = "poker_deck", icon = "coin",   cell = "tall", label = "Barajas de póker", one = "Baraja de póker"},
}
local CAT_BY = {}
for i, c in ipairs(CATS) do CAT_BY[c.kind] = i end
local function catLabel(c) return c.label or Cos.LABEL[c.kind] end
local function oneLabel(kind) local c = CATS[CAT_BY[kind] or 0]; return (c and c.one) or Cos.LABEL1[kind] or "" end

-- Medidas (1280 x 720)
local TOP = 116
local LEFT = {x = 40, y = TOP, w = 236, h = 720 - TOP - 24}
local MID = {x = 290, y = TOP, w = 560, h = 720 - TOP - 24}
local RIGHT = {x = 864, y = TOP, w = 376, h = 720 - TOP - 24}
local CELL = {tall = {w = 125, h = 176, cols = 4}, wide = {w = 256, h = 124, cols = 2}, small = {w = 98, h = 118, cols = 5}}

S.back = "menu"
S.cat = 1
S.sel = nil
S.scroll, S.scrollT = 0, 0
S.t0 = 0
S.hovered = nil
S.flash = {}

-- ---------------------------------------------------------------------------------------------
-- Datos: lo que tienes de cada tipo
-- ---------------------------------------------------------------------------------------------
-- Mazo y baraja de póker que vienen con la cuenta (no se compran: siempre son tuyos).
local function defaultsOf(kind)
    if kind == "deck" then
        local K = require("data.content")
        local d = K.deckById and K.deckById.starter
        return {{id = "deck:starter", kind = "deck", owned = true, default = true,
            data = {name = d and d.name or "Mazo inicial", text = d and d.summary or "", style = d and d.style, passive = d and d.passive, suit = d and d.suit}}}
    elseif kind == "poker_deck" then
        local P = require("data.poker")
        local d = P.deckById and P.deckById.clasica
        return {{id = "poker_deck:clasica", kind = "poker_deck", owned = true, default = true,
            data = {name = d and d.name or "Baraja clásica", text = d and d.text or "La baraja de siempre.", suit = d and d.suit}}}
    end
    return {}
end

local function ownedOf(kind)
    local out = {}
    local seen = {}
    for _, it in ipairs(defaultsOf(kind)) do
        if not Shop.item(it.id) then out[#out + 1] = it; seen[it.id] = true end
    end
    for _, it in ipairs(Shop.list(kind, true)) do
        if (it.owned or (Shop.item(it.id) and Shop.item(it.id).owned)) and not seen[it.id] then out[#out + 1] = it; seen[it.id] = true end
    end
    -- del más raro al más común y por nombre
    table.sort(out, function(a, b)
        if (a.default and 1 or 0) ~= (b.default and 1 or 0) then return a.default == true end
        local ra, rb = tonumber(a.data and a.data.rarity) or 0, tonumber(b.data and b.data.rarity) or 0
        if ra ~= rb then return ra > rb end
        return tostring(a.data and a.data.name or a.id) < tostring(b.data and b.data.name or b.id)
    end)
    return out
end

local function totalOf(kind)
    local n = #Shop.list(kind, true)
    for _, it in ipairs(defaultsOf(kind)) do if not Shop.item(it.id) then n = n + 1 end end
    return n
end

local function itemById(id)
    local it = Shop.item(id)
    if it then return it end
    local kind = Cos.kindOf(id)
    for _, d in ipairs(defaultsOf(kind)) do if d.id == id then return d end end
end

local function onlineDecks(app)
    local Mz = require("logic.mazo")
    return Mz.online(app.data)
end

-- ¿Lo llevas puesto ahora?
local function equippedId(app, kind)
    if kind == "deck" then local ok, o = pcall(onlineDecks, app); return "deck:" .. ((ok and o.deck) or "starter") end
    if kind == "poker_deck" then local ok, o = pcall(onlineDecks, app); return "poker_deck:" .. ((ok and o.poker) or "clasica") end
    return Shop.mine()[kind]
end
local function isEquipped(app, it) return it and equippedId(app, it.kind) == it.id end

local function itemName(it) return it and it.data and it.data.name or (it and Cos.short(it.id)) or "" end

-- ---------------------------------------------------------------------------------------------
-- Equipar
-- ---------------------------------------------------------------------------------------------
local function equip(app, it, on)
    if not it then return end
    local kind = it.kind
    if kind == "deck" or kind == "poker_deck" then
        local o = onlineDecks(app)
        local key = Cos.short(it.id)
        local d = app.data
        -- el servidor dice que es tuyo (get_shop): se apunta también en el perfil local para que Mz.online lo acepte
        if kind == "deck" then
            if key ~= "starter" then d.decks = d.decks or {}; d.decks[key] = true end
            o.deck = key
        else
            if key ~= "clasica" then d.pokerDecks = d.pokerDecks or {}; d.pokerDecks[key] = true end
            o.poker = key
        end
        pcall(function() app:save() end)
        app:play("chord")
        app:notify(I.tr("Equipado:") .. " " .. tr(itemName(it)), T.gold)
        S.flash[it.id] = app.t
        return
    end
    Shop.equip(app, kind, on and it.id or nil, function(ok, err)
        if ok then
            app:play("chord")
            if on then app:notify(I.tr("Equipado:") .. " " .. tr(itemName(it)), T.gold) else app:notify(I.tr("Quitado."), T.gold) end
            S.flash[it.id] = app.t
            pcall(function() require("online.profileview").forget(Auth.userId()) end)
        else
            app:notify((Shop.errorText(err)), T.red)
            app:play("error")
        end
    end)
end

-- ---------------------------------------------------------------------------------------------
-- Dibujo
-- ---------------------------------------------------------------------------------------------
local hv = {}
local function hover(app, key, on)
    local v = hv[key] or 0
    v = v + ((on and 1 or 0) - v) * math.min(1, app.dt * 14)
    hv[key] = v
    return v
end

local function chip(x, y, label, col, a)
    local sz = 12
    local lw = T.width(label, "bold", sz) + 14
    T.rrect(x - lw, y, lw, 18, 5, {.05,.03,.09}, .9 * a)
    T.rrect(x - lw + .5, y + .5, lw - 1, 17, 5, col, .85 * a, "line")
    T.text(label, x - lw, y + 2, "bold", sz, col, lw, "center", a)
end

local function drawCategories(app)
    local p = LEFT
    T.panel(p.x, p.y, p.w, p.h, {gold = true})
    T.text("Categorías", p.x + 18, p.y + 14, "display", 22, T.gold, p.w - 36)
    local rowH = 36
    local y0 = p.y + 52
    for i, c in ipairs(CATS) do
        local y = y0 + (i - 1) * rowH
        local over = T.inside(p.x + 8, y, p.w - 16, rowH - 4, app.mx, app.my) and not app.blockHover and not app.modal
        local h = hover(app, "cat" .. i, over or S.cat == i)
        local sel = S.cat == i
        if sel then
            T.rrect(p.x + 8, y, p.w - 16, rowH - 4, 7, {.30,.18,.40}, .9)
            g.setLineWidth(2)
            T.rrect(p.x + 8, y, p.w - 16, rowH - 4, 7, T.gold, .9, "line")
            g.setLineWidth(1)
        elseif h > .02 then
            T.rrect(p.x + 8, y, p.w - 16, rowH - 4, 7, {.22,.15,.30}, .7 * h)
        end
        local n, total = #ownedOf(c.kind), totalOf(c.kind)
        T.icon(c.icon, p.x + 28, y + (rowH - 4) / 2, 10, nil, n > 0 and 1 or .45)
        local lb = tr(catLabel(c))
        local lsz = 15
        while lsz > 12 and T.width(lb, "ui", lsz) > p.w - 116 do lsz = lsz - 1 end
        T.text(lb, p.x + 46, y + 7 + (15 - lsz) / 2, "ui", lsz, sel and T.gold or (n > 0 and T.paper or T.faint), p.w - 110)
        local cnt = n .. "/" .. total
        T.text(cnt, p.x + p.w - 72, y + 8, "bold", 13, n > 0 and (n == total and T.green or T.muted) or T.faint, 54, "right")
        T.hit(app, p.x + 8, y, p.w - 16, rowH - 4, function()
            if S.cat ~= i then S.cat, S.sel, S.scroll, S.scrollT = i, nil, 0, 0; app:play("tap") end
        end, "inv_cat_" .. c.kind)
    end
    -- total
    local have, all = 0, 0
    for _, c in ipairs(CATS) do have, all = have + #ownedOf(c.kind), all + totalOf(c.kind) end
    local by = p.y + p.h - 46
    T.rrect(p.x + 14, by, p.w - 28, 1, 0, T.line, .8)
    T.text(I.f("%d de %d objetos", have, all), p.x + 18, by + 14, "ui", 14, T.muted, p.w - 36, "center")
end

local function drawCell(app, it, x, y, w, h, cy0, cy1)
    local Shp = require("online.scenes.shop")
    local over = T.inside(x, y, w, h, app.mx, app.my) and app.my >= cy0 and app.my <= cy1 and not app.blockHover and not app.modal
    local hk = hover(app, "c_" .. it.id, over)
    if over then S.hovered = it.id end
    local sel = S.sel == it.id
    local lift = -3 * hk
    local yy = y + lift
    local nameH = 22
    Shp.Thumb(app, it, x, yy, w, h - nameH, 1)
    -- nombre
    local nm = tr(itemName(it))
    local sz = 13
    while sz > 10 and UI.userWidth(nm, "ui", sz) > w - 8 do sz = sz - 1 end
    if UI.userWidth(nm, "ui", sz) > w - 8 then
        while #nm > 1 and UI.userWidth(nm .. "...", "ui", sz) > w - 8 do nm = nm:sub(1, -2):gsub("[\128-\191]+$", ""):gsub("[\192-\255]$", "") end
        nm = nm .. "..."
    end
    UI.userText(nm, x + 4, yy + h - nameH + 4, "ui", sz, sel and T.gold or T.paper, w - 8, "center")   -- ya traducido
    if isEquipped(app, it) then chip(x + w - 5, yy + 5, tr("Equipado"), T.green, 1) end
    if sel then
        g.setLineWidth(3)
        T.rrect(x - 3, yy - 3, w + 6, h - nameH + 6, 10, T.gold, .95, "line")
        g.setLineWidth(1)
    elseif hk > .02 then
        g.setLineWidth(2)
        T.rrect(x - 2, yy - 2, w + 4, h - nameH + 4, 9, T.gold, .55 * hk, "line")
        g.setLineWidth(1)
    end
    local f = S.flash[it.id]
    if f and app.t - f < .8 then
        local k = 1 - (app.t - f) / .8
        T.glow(x + w / 2, yy + (h - nameH) / 2, math.max(w, h) * .7, T.gold, .45 * k)
    end
    -- solo se pulsa la parte visible
    local hy0, hy1 = math.max(y, cy0), math.min(y + h, cy1)
    if hy1 > hy0 then
        T.hit(app, x, hy0, w, hy1 - hy0, function()
            if S.sel == it.id then
                -- doble pulsación: equipar / quitar
                if not isEquipped(app, it) then equip(app, it, true) end
            else S.sel = it.id; S.stageId = nil end
        end, "inv_item_" .. it.id)
    end
end

local function drawGrid(app)
    local p = MID
    local c = CATS[S.cat]
    T.panel(p.x, p.y, p.w, p.h, {gold = true})
    local list = ownedOf(c.kind)
    local total = totalOf(c.kind)
    T.text(catLabel(c), p.x + 20, p.y + 12, "display", 26, T.gold, p.w - 200)
    T.text(I.f("Tienes %d de %d", #list, total), p.x + p.w - 200, p.y + 20, "ui", 15, T.muted, 180, "right")
    local cy0, cy1 = p.y + 54, p.y + p.h - 12
    if #list == 0 then
        T.icon(c.icon, p.x + p.w / 2, p.y + 220, 30, nil, .35)
        T.text("Aún no tienes ninguno.", p.x + 30, p.y + 270, "display", 24, T.paper, p.w - 60, "center")
        T.text("Se compran con oro en la Tienda y aparecen aquí para equiparlos.", p.x + 40, p.y + 310, "ui", 15, T.muted, p.w - 80, "center")
        T.button(app, "inv_toshop", "Ver en la Tienda", p.x + p.w / 2 - 120, p.y + 360, 240, 48, function()
            app:go("online_shop", {back = "online_inventory", tab = c.kind})
        end, {style = "gold", size = 17, icon = "chest"})
        return
    end
    local cell = CELL[c.cell]
    local cols = cell.cols
    local gapX = (p.w - 40 - cols * cell.w) / math.max(1, cols - 1)
    local gapY = 16
    local rows = math.ceil(#list / cols)
    local contentH = rows * cell.h + (rows - 1) * gapY + 8
    local maxS = math.max(0, contentH - (cy1 - cy0))
    S.maxScroll = maxS
    S.scrollT = clamp(S.scrollT, 0, maxS)
    local o1, o2, o3, o4 = Cos.clip(p.x + 4, cy0, p.w - 8, cy1 - cy0)
    S.hovered = nil
    for i, it in ipairs(list) do
        local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
        local x = p.x + 20 + col * (cell.w + gapX)
        local y = cy0 + 6 + row * (cell.h + gapY) - S.scroll
        if y + cell.h >= cy0 - 4 and y <= cy1 + 4 then drawCell(app, it, x, y, cell.w, cell.h, cy0, cy1) end
    end
    Cos.unclip(o1, o2, o3, o4)
    -- lo que aún te falta de esta categoría: un aviso discreto al pie que lleva a la Tienda
    if total > #list and contentH < (cy1 - cy0) - 70 then
        local fy = cy1 - 52
        T.rrect(p.x + 20, fy - 10, p.w - 40, 1, 0, T.line, .7)
        T.text(I.f("Te faltan %d en la Tienda", total - #list), p.x + 22, fy + 10, "ui", 15, T.muted, p.w - 250)
        T.button(app, "inv_more", "Ver en la Tienda", p.x + p.w - 220, fy, 200, 40, function()
            app:go("online_shop", {back = "online_inventory", tab = c.kind})
        end, {style = "normal", size = 15, icon = "chest"})
    end
    -- barra de desplazamiento
    if maxS > 0 then
        local th = (cy1 - cy0) * (cy1 - cy0) / contentH
        local ty = cy0 + (cy1 - cy0 - th) * (S.scroll / maxS)
        T.rrect(p.x + p.w - 10, cy0, 4, cy1 - cy0, 2, {.10,.07,.15}, .9)
        T.rrect(p.x + p.w - 10, ty, 4, th, 2, T.goldDk, .9)
    end
end

-- Cosméticos equipados con el objeto puesto (vista previa).
local function previewEq(it)
    local eq = {}
    for k, v in pairs(Shop.mine()) do eq[k] = v end
    if it and Cos.isCosmetic(it.kind) then eq[it.kind] = it.id end
    return eq
end

local function drawStage(app, it, x, y, w, h)
    local k = it.kind
    if k == "card_back" or k == "poker_back" then
        T.rrect(x, y, w, h, 8, {.045,.03,.075}, 1)
        T.rrect(x + .5, y + .5, w - 1, h - 1, 8, Cos.rarityColor(it), .5, "line")
        local cx, cy = x + w / 2, y + h / 2
        local big = h - 24
        T.glow(cx, cy, big * .62, Cos.rarityColor(it), .25)
        local wob = app.data.options.motion ~= false and math.sin(app.t * 1.4) * 2 or 0
        if k == "card_back" then Cos.cardBack(it.id, cx, cy + wob, big * 5 / 7)
        else Cos.pokerBack(it.id, cx, cy + wob, big * 7 / 10) end
        if Cos.missing(it.id) then Cos.pendingChip(cx, cy + big / 2 - 26, w * .6, 1) end
    elseif k == "entry_fx" or k == "win_fx" then
        T.rrect(x - 2, y - 2, w + 4, h + 4, 8, {.30,.24,.38}, 1)
        T.rrect(x, y, w, h, 0, {.05,.03,.08}, 1)
        T.vgrad(x, y + h * .4, w, h * .6, {.20,.12,.30}, .55)
        local o1, o2, o3, o4 = Cos.clip(x, y, w, h)
        if k == "win_fx" then T.text("¡Victoria!", x, y + 26, "display", 32, T.gold, w, "center")
        else T.text("Tu sitio en la mesa", x, y + 12, "ui", 14, T.muted, w, "center") end
        Cos.avatar(app, x + w / 2 - 34, y + h - 92, 68, Shop.mine().frame, 1)
        Cosfx.draw(S.cfx)
        Cos.unclip(o1, o2, o3, o4)
        T.button(app, "inv_replay", "Repetir", x + w - 92, y + 8, 84, 28, function() S.stageT0 = nil end, {style = "ghost", size = 13})
    elseif k == "deck" or k == "poker_deck" then
        T.rrect(x, y, w, h, 8, {.045,.03,.075}, 1)
        T.rrect(x + .5, y + .5, w - 1, h - 1, 8, T.line, .8, "line")
        require("online.scenes.shop").Thumb(app, it, x + 8, y + 8, w - 16, h - 16, 1, true)
    else
        Cos.profileCard(app, x, y, w, h, previewEq(it), Auth.username(), Shop.item, 1)
        if k ~= "background" and Cos.missing(it.id) then Cos.pendingChip(x + w - 10, y + 10, w * .6, 1, "right") end
    end
end

local function wrapText(s, kind, size, w, maxLines)
    s = tr(tostring(s or ""))
    if T.lines(s, kind, size, w) <= maxLines then return s end
    while #s > 1 and T.lines(s .. "...", kind, size, w) > maxLines do s = s:sub(1, -2):gsub("[\128-\191]+$", "") end
    return s .. "..."
end

local function drawPreview(app)
    local p = RIGHT
    T.panel(p.x, p.y, p.w, p.h, {gold = true})
    local list = ownedOf(CATS[S.cat].kind)
    local it = S.sel and itemById(S.sel)
    if not it then
        T.text("Tu perfil ahora", p.x + 18, p.y + 14, "display", 22, T.gold, p.w - 36)
        Cos.profileCard(app, p.x + 16, p.y + 52, p.w - 32, 176, Shop.mine(), Auth.username(), Shop.item, 1)
        T.text(#list > 0 and "Pulsa un objeto para verlo puesto y equiparlo." or "Elige una categoría con objetos.",
            p.x + 24, p.y + 250, "ui", 16, T.muted, p.w - 48, "center")
        return
    end
    -- efectos: se lanzan al elegirlos y se repiten
    if it.kind == "entry_fx" or it.kind == "win_fx" then
        local rect = {x = p.x + 16, y = p.y + 16, w = p.w - 32, h = 210}
        if S.stageId ~= it.id or not S.stageT0 then
            S.stageId, S.stageT0, S.stageEnd = it.id, app.t, nil
            S.cfx.q, S.cfx.fx = {}, X.new(app)
            Cosfx.play(S.cfx, it.id, rect, true)
        elseif not Cosfx.busy(S.cfx) then
            if not S.stageEnd then S.stageEnd = app.t
            elseif app.t - S.stageEnd > .7 then Cosfx.play(S.cfx, it.id, rect, true); S.stageEnd = nil end
        end
    end
    drawStage(app, it, p.x + 16, p.y + 16, p.w - 32, 210)
    local y = p.y + 242
    local nm = tr(itemName(it))
    local sz = 24
    while sz > 16 and UI.userWidth(nm, "display", sz) > p.w - 36 do sz = sz - 1 end
    UI.userText(nm, p.x + 18, y, "display", sz, T.gold, p.w - 36)
    y = y + 34
    local sub = tr(oneLabel(it.kind))
    T.text(sub, p.x + 18, y, "ui", 14, T.muted, 200)
    if it.data and it.data.rarity then
        local col, rname = Cos.rarityColor(it)
        T.text(rname, p.x + 18 + T.width(sub, "ui", 14) + 12, y, "ui", 14, col, 150)
    elseif it.data and it.data.style then
        T.text(it.data.style, p.x + 18 + T.width(sub, "ui", 14) + 12, y, "ui", 14, Cos.suitColor(it) or T.muted, 200)
    end
    y = y + 26
    local body = it.data and (it.data.text or it.data.summary) or ""
    if body ~= "" then
        local bt = wrapText(body, "ui", 14, p.w - 36, 3)
        T.text(bt, p.x + 18, y, "ui", 14, T.paper, p.w - 36)
        y = y + T.lines(bt, "ui", 14, p.w - 36) * 18 + 6
    end
    if it.kind == "deck" and it.data and it.data.passive then
        T.text(wrapText(it.data.passive, "ui", 13, p.w - 36, 2), p.x + 18, y, "ui", 13, T.muted, p.w - 36)
    end
    -- lo que llevas ahora de este tipo
    local cur = equippedId(app, it.kind)
    local ly = p.y + p.h - 124
    T.text(I.tr("Equipado ahora"), p.x + 18, ly, "ui", 12, T.gold, p.w - 36)
    local curIt = cur and itemById(cur)
    local cn = cur and (curIt and itemName(curIt) or Cos.short(cur)) or nil
    T.text(cn and wrapText(cn, "ui", 14, p.w - 36, 1) or I.tr("Nada"), p.x + 18, ly + 16, "ui", 14, cn and T.paper or T.faint, p.w - 36)
    -- acción
    local on = isEquipped(app, it)
    local label, fn, style
    if it.kind == "deck" or it.kind == "poker_deck" then
        if on then label, fn, style = "En uso en Vesperial Online", nil, "ghost"
        else label, fn, style = "Usar en Vesperial Online", function() equip(app, it, true) end, "gold" end
    elseif on then label, fn, style = "Quitar", function() equip(app, it, false) end, "ghost"
    else label, fn, style = "Equipar", function() equip(app, it, true) end, "gold" end
    T.button(app, "inv_act", label, p.x + 18, p.y + p.h - 74, p.w - 36, 54, fn,
        {style = style, size = 19, pulse = fn ~= nil and style == "gold", disabled = Shop.busy()})
end

local function drawGate(app)
    local w, h = 560, 220
    local px, py = (T.W - w) / 2, 250
    T.panel(px, py, w, h, {gold = true})
    if not Auth.loggedIn() then
        T.text("Inicia sesión para ver tu inventario.", px + 30, py + 40, "display", 26, T.gold, w - 60, "center")
        T.text("Lo que compras en la Tienda se guarda en tu cuenta.", px + 30, py + 110, "ui", 17, T.muted, w - 60, "center")
        T.button(app, "inv_login", "Iniciar sesión", px + 150, py + 150, w - 300, 48,
            function() app:go("login", {back = "online_inventory"}) end, {style = "gold", size = 18})
    elseif Shop.state == "error" and not Shop.data then
        T.text("No se pudo abrir el inventario.", px + 30, py + 40, "display", 28, T.gold, w - 60, "center")
        T.text((Shop.errorText(Shop.err)), px + 30, py + 100, "ui", 17, T.muted, w - 60, "center")
        T.button(app, "inv_retry", "Reintentar", px + 150, py + 150, w - 300, 48, function() Shop.load(true) end, {style = "gold", size = 18})
    else
        local dots = string.rep(".", 1 + math.floor(app.t * 2.5) % 3)
        T.text("Abriendo el inventario" .. dots, px + 30, py + 84, "display", 28, T.gold, w - 60, "center")
    end
end

-- ---------------------------------------------------------------------------------------------
-- Escena
-- ---------------------------------------------------------------------------------------------
function S.enter(app, args)
    args = args or {}
    -- la colección que vale para el mazo online es la del servidor: se relee al entrar (una sola petición)
    pcall(function() require("online.sync").pullSoon(.3) end)
    S.back = args.back or "menu"
    if S.back == "online_inventory" then S.back = "menu" end
    S.t0 = app.t
    S.cat = CAT_BY[args.kind or ""] or S.cat or 1
    S.sel = args.select
    S.scroll, S.scrollT = 0, 0
    S.flash, S.hovered = {}, nil
    S.cfx = Cosfx.new(app)
    S.stageId, S.stageT0, S.stageEnd = nil, nil, nil
    Shop.load(true)
end

local function leave(app) app:go(S.back or "menu") end

function S.update(app, dt)
    if S.cfx then Cosfx.update(S.cfx, dt) end
    S.scroll = S.scroll + (S.scrollT - S.scroll) * math.min(1, dt * 14)
end

function S.draw(app)
    B.draw(app, "album", .35)
    local k = app.data.options.motion ~= false and ease((app.t - S.t0) / .35) or 1
    local old = T.gAlpha
    T.gAlpha = old * k
    T.text("Inventario", 56, 28, "display", 42, T.gold)
    T.text("Todo lo que has conseguido. Pulsa un objeto para verlo puesto y equiparlo.", 58, 80, "ui", 17, T.muted)
    T.button(app, "inv_back", "Volver", 1110, 34, 130, 42, function() leave(app) end, {style = "ghost", size = 17})
    T.button(app, "inv_shop", "Tienda", 966, 34, 132, 42, function() app:go("online_shop", {back = "online_inventory"}) end,
        {style = "normal", size = 16, icon = "chest", disabled = not Auth.loggedIn()})
    if not Auth.loggedIn() or not Shop.data then
        drawGate(app)
        T.gAlpha = old
        return
    end
    -- elección por defecto: lo que llevas puesto de esa categoría (o el primero)
    local c = CATS[S.cat]
    if S.sel and Cos.kindOf(S.sel) ~= c.kind then S.sel = nil end
    if not S.sel then
        local list = ownedOf(c.kind)
        local cur = equippedId(app, c.kind)
        for _, it in ipairs(list) do if it.id == cur then S.sel = it.id end end
        S.sel = S.sel or (list[1] and list[1].id)
    end
    drawCategories(app)
    drawGrid(app)
    drawPreview(app)
    T.gAlpha = old
end

local function moveSel(app, d)
    local list = ownedOf(CATS[S.cat].kind)
    if #list == 0 then return end
    local idx = 1
    for i, it in ipairs(list) do if it.id == S.sel then idx = i end end
    idx = clamp(idx + d, 1, #list)
    S.sel = list[idx].id
    -- que se vea
    local cell = CELL[CATS[S.cat].cell]
    local row = math.floor((idx - 1) / cell.cols)
    local top = row * (cell.h + 16)
    local viewH = MID.h - 66
    if top < S.scrollT then S.scrollT = top elseif top + cell.h > S.scrollT + viewH then S.scrollT = top + cell.h - viewH end
end

function S.keypressed(app, key)
    if key == "escape" or key == "backspace" then leave(app); return true end
    if key == "up" or key == "w" then S.cat = (S.cat - 2) % #CATS + 1; S.sel, S.scrollT = nil, 0; return true end
    if key == "down" or key == "s" then S.cat = S.cat % #CATS + 1; S.sel, S.scrollT = nil, 0; return true end
    if key == "left" or key == "a" then moveSel(app, -1); return true end
    if key == "right" or key == "d" then moveSel(app, 1); return true end
    if key == "return" or key == "kpenter" or key == "space" then
        local it = S.sel and itemById(S.sel)
        if it then
            local on = isEquipped(app, it)
            if not on then equip(app, it, true) elseif it.kind ~= "deck" and it.kind ~= "poker_deck" then equip(app, it, false) end
        end
        return true
    end
end

function S.wheelmoved(app, dx, dy)
    if T.inside(MID.x, MID.y, MID.w, MID.h, app.mx, app.my) then
        S.scrollT = clamp(S.scrollT - dy * 60, 0, S.maxScroll or 0)
        return true
    end
end

-- Para las pruebas
S._cats = CATS
S._owned = ownedOf
S._equipped = equippedId

return S
