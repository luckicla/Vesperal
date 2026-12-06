-- Álbum: colección de cartas descubiertas.
local T = require("ui.theme")
local V = require("ui.cardview")
local B = require("ui.backdrop")
local U = require("ui.common")
local C = require("data.cards")
local R = require("logic.run")
local PK = require("data.poker")
local Lang = require("idioma")
local Mz = require("logic.mazo")
local Gd = require("ui.guide")
local FX = require("ui.cardfx")
local Mods = require("mods")
local g = love.graphics
local S = {}

function S.enter(app, args)
    S.suit = S.suit or 1
    S.sel = nil
    S.vs = {y=0, target=0}
    S.hv, S.cells, S.tip = {}, {}, {}    -- reacción de las cartas al ratón, celdas reutilizadas y tooltip
    S.mode = (args and args.mode) or S.mode or "mazo"
    S.mf = S.mf or 0          -- filtro del constructor de mazo (0 = todas)
    Mz.ensure(app.data)
end

-- desplazamiento vertical de la rejilla: rueda o arrastrar
-- El recorte llega justo bajo los botones de pestañas/filtros (terminan en y=184). Las filas arrancan
-- ROW_Y0 - GRID_Y0 = 32 px por debajo del borde: ahí caben la elevación al pasar el ratón (8 px de
-- subida + 10 px de crecimiento), el resplandor, el contorno y la insignia ×N, de modo que en reposo
-- y con el ratón encima la fila de arriba nunca toca el borde del recorte.
local GRID_Y0, GRID_Y1 = 190, 716
local ROW_Y0 = 222
local EDGE_PAD = 12                              -- una carta ampliada se desliza hasta quedar a esta distancia del borde
local EDGE_COL = {.02, .03, .07}                 -- color al que se funde la carta junto al borde del scroll
local GRID_ZONE = {40, GRID_Y0, 890, GRID_Y1}   -- las celdas que no tocan la rejilla no se dibujan

-- hay scroll en marcha (arrastre o rueda aún moviéndose): sin hover ni flotación en las cartas
function S.scrolling()
    local v = S.vs
    return (v.drag and v.drag.moved) or math.abs(v.target - v.y) > 1.5
end

-- tabla de opciones reutilizada para V.card (sin crear una por carta y fotograma)
local OPT = {}
local function copt(rot, alpha, dim, glow, pulse, outline, oa, prio)
    OPT.rot, OPT.alpha, OPT.dim, OPT.glow, OPT.glowPulse, OPT.outline, OPT.outlineAlpha = rot, alpha, dim, glow, pulse, outline, oa
    OPT.back, OPT.foil, OPT.full, OPT.prio = nil, nil, nil, prio
    return OPT
end
-- Versiones de una carta (Normal / Foil / Full art) para la vista previa del panel de detalle y la
-- vista grande. Se puede previsualizar cualquier versión que exista aunque no se tenga (con el
-- rótulo «Sin conseguir»); al principio se muestra lo que el jugador tiene. Una elección por carta.
local function variantInfo(app, id)
    local c = C.byId[id]
    local d = app.data
    local ownF = ((d.foils or {})[id] or 0) > 0
    local ownU = ((d.fullarts or {})[id] or 0) > 0
    local hasF = C.isFoil[id] == true or ownF
    local hasU = (C.isFull[id] == true or ownU) and not c.fullOnly
    S.pvs = S.pvs or {}
    local pv = S.pvs[id]
    if not pv then pv = {foil=ownF and hasF, full=ownU and hasU}; S.pvs[id] = pv end
    return pv, hasF, hasU, ownF, ownU
end

-- Opciones de V.card para la versión elegida (false fuerza «sin foil / sin full art»).
local function variantOpts(app, id, o)
    local pv, hasF, hasU = variantInfo(app, id)
    o = o or {}
    o.foil = (hasF and pv.foil) and true or false
    if hasU then o.full = pv.full and true or false else o.full = nil end
    return o
end

-- Selector Normal / Foil / Full art (solo las versiones que existen). Se dibuja en fila (bw x bh por
-- botón, hueco gap) desde (x, y), o en columna si vertical. Devuelve true si la versión elegida
-- no está conseguida.
local function variantBar(app, id, x, y, bw, bh, gap, vertical)
    local pv, hasF, hasU, ownF, ownU = variantInfo(app, id)
    local list = {{"Normal", not pv.foil and not pv.full, function() pv.foil, pv.full = false, false end}}
    if hasF then list[#list+1] = {"Foil", pv.foil, function() pv.foil = not pv.foil end} end
    if hasU then list[#list+1] = {"Full art", pv.full, function() pv.full = not pv.full end} end
    if #list > 1 then
        local n = #list
        local total = n * (vertical and bh or bw) + (n - 1) * gap
        for i, b in ipairs(list) do
            local off = (i - 1) * ((vertical and bh or bw) + gap)
            local bx, by = vertical and x or x + off, vertical and y + off or y
            T.button(app, "al_v_" .. b[1], b[1], bx, by, bw, bh, function() b[3](); app:play("tap") end,
                {selected=b[2], style=b[2] and "normal" or "ghost", size=14})
        end
    end
    return (pv.foil and hasF and not ownF) or (pv.full and hasU and not ownU) or false
end

-- Scroll vertical de la rejilla (rueda o arrastre), el mismo en Cartas y Mazo. Devuelve y, max.
-- El destino y la posición se mantienen siempre dentro de [0, max] (sin rebotes al arrastrar más
-- allá del final) y el arrastre suelta si el botón ya no está pulsado (p. ej. lo tragó un aviso).
local function scrollUpdate(app, contentH)
    local v = S.vs
    local maxS = math.max(0, contentH - (GRID_Y1 - GRID_Y0))
    v.max = maxS
    if v.drag and v.drag.moved and not love.mouse.isDown(1) then v.drag = nil end
    if v.drag then
        local dy = app.my - v.drag.y
        if math.abs(dy) > 8 then v.drag.moved = true end
        if v.drag.moved then v.target = math.max(0, math.min(maxS, v.drag.start - dy)); v.y = v.target end
    end
    v.target = math.max(0, math.min(maxS, v.target))
    v.y = v.y + (v.target - v.y) * math.min(1, math.min(app.dt, .05) * 12)
    if math.abs(v.target - v.y) < .25 then v.y = v.target end
    v.y = math.max(0, math.min(maxS, v.y))
    return v.y, maxS
end

local function pixelScrollbar(scrollY, maxS)
    if maxS <= 0 then return end
    local P = 3
    local bx, by, bh = 876, GRID_Y0 + 6, GRID_Y1 - GRID_Y0 - 12
    T.color({.04,.02,.05}); g.rectangle("fill", bx, by, 3 * P, bh)
    T.color({.16,.12,.22}); g.rectangle("fill", bx + P, by + P, P, bh - 2 * P)
    local kh = math.max(12 * P, math.floor(bh * bh / (bh + maxS) / P) * P)
    local ky = by + math.floor((bh - kh) * (scrollY / maxS) / P) * P
    T.color({.04,.02,.05}); g.rectangle("fill", bx - P, ky, 5 * P, kh)
    T.color(T.gold); g.rectangle("fill", bx, ky + P, 3 * P, kh - 2 * P)
    T.color({1,.95,.7}); g.rectangle("fill", bx, ky + P, P, kh - 2 * P)
end

function S.wheelmoved(app, dx, dy)
    S.vs.target = S.vs.target - dy * 90
    return true
end
function S.mousepressed(app, x, y, b)
    if b == 1 and x < 880 and y > GRID_Y0 and (S.vs.max or 0) > 0 then
        S.vs.drag = {y=y, start=S.vs.target, moved=false}
        return true
    end
end
function S.mousereleased(app, x, y, b)
    local d = S.vs.drag
    S.vs.drag = nil
    if b == 1 and d and not d.moved then app.clickHits(x, y) end
end

function S.draw(app)
    S.hv, S.cells, S.tip = S.hv or {}, S.cells or {}, S.tip or {}
    B.draw(app, "album", .3)
    -- el progreso del álbum cuenta solo las cartas del juego base (las de mods van en su pestaña)
    local owned, total = 0, 0
    for _, c in ipairs(C.list) do
        if not c.mod then
            total = total + 1
            if R.owned(app.data, c.id) then owned = owned + 1 end
        end
    end
    U.header(app, "Álbum", owned .. " de " .. total .. " cartas descubiertas. Las comunes las tienes desde el principio.")
    T.bar(58, 120, 400, 8, owned, total, T.gold)
    -- pestañas: los cuatro palos y la colección Ecos del Abismo
    local tabs = {}
    for s = 1, 4 do tabs[#tabs+1] = {id=s, name=C.suits[s].name, match=function(c) return c.suit == s and not c.set end} end
    tabs[#tabs+1] = {id=5, name="Abismo", match=function(c) return c.set == "abismo" end}
    -- pestaña de mods: las cartas de un mod (con flechas para cambiar de mod si hay varios)
    local modList = Mods.cardMods()
    if #modList > 0 then
        S.modSel = math.max(1, math.min(S.modSel or 1, #modList))
        local selMod = modList[S.modSel]
        tabs[#tabs+1] = {id=6, name="Mods", mods=true, match=function(c) return c.mod == selMod.id end}
    end
    if S.suit > #tabs then S.suit = 1 end
    local tabStep, tabW = #tabs > 5 and 140 or 166, #tabs > 5 and 134 or 158
    for i, tb in ipairs(tabs) do
        local have, n = 0, 0
        for _, c in ipairs(C.list) do
            if tb.match(c) then n = n + 1; if R.owned(app.data, c.id) then have = have + 1 end end
        end
        local label = tb.decks and Lang.tr(tb.name) or (Lang.tr(tb.name) .. "  " .. have .. "/" .. n)
        if S.mode == "cards" then T.button(app, "al_s" .. tb.id, label, 56 + (i - 1) * tabStep, 140, tabW, 44, function()
            S.suit = tb.id; S.sel = nil; S.vs.target = 0; S.vs.y = 0
        end, {selected=S.suit == tb.id, style=S.suit == tb.id and "normal" or "ghost", size=15}) end
    end
    -- tres secciones del álbum: tu mazo, las cartas y las barajas de póker
    S.mode = S.mode or "mazo"
    local function modeBtn(id, label, x, w)
        T.button(app, "al_m_" .. id, label, x, 40, w, 48, function()
            if S.mode ~= id then S.mode = id; S.vs.target = 0; S.vs.y = 0 end
        end, {selected=S.mode == id, style=S.mode == id and "normal" or "ghost", size=18})
    end
    modeBtn("mazo", "Mazo", 500, 124)
    modeBtn("cards", "Cartas", 634, 130)
    modeBtn("decks", "Barajas", 774, 150)
    if S.mode == "mazo" then
        S.drawMazo(app)
        T.button(app, "al_bazaar", "Bazar", 950, 38, 150, 42, function() app:go("bazaar") end, {icon="bag", size=16, style="ghost"})
        return
    end
    local cur = tabs[S.suit] or tabs[1]
    if S.mode == "cards" and cur.mods then
        -- selector de mod: «‹ Nombre ›»
        local selMod = modList[S.modSel]
        local nm = selMod.name or selMod.id
        T.text(nm, 520, 108, "ui", 17, T.gold, 330, "center")
        if #modList > 1 then
            T.button(app, "al_mprev", "<", 480, 104, 36, 28, function()
                S.modSel = (S.modSel - 2) % #modList + 1; S.sel = nil; S.vs.target = 0; S.vs.y = 0
            end, {style="ghost", size=15})
            T.button(app, "al_mnext", ">", 856, 104, 36, 28, function()
                S.modSel = S.modSel % #modList + 1; S.sel = nil; S.vs.target = 0; S.vs.y = 0
            end, {style="ghost", size=15})
        end
    end
    if S.mode == "decks" then
        S.drawDecks(app)
        T.button(app, "al_bazaar", "Bazar", 950, 38, 150, 42, function() app:go("bazaar") end, {icon="bag", size=16, style="ghost"})
        return
    end
    local list = {}
    for _, c in ipairs(C.list) do if cur.match(c) then list[#list+1] = c end end
    -- scroll
    local rows = math.ceil(#list / 7)
    local contentH = rows * 160 + 20 + (ROW_Y0 - 202)
    local scrollY, maxS = scrollUpdate(app, contentH)
    U.scissorVirtual(40, GRID_Y0, 850, GRID_Y1 - GRID_Y0)
    local hovered
    local cells, nc = S.cells, 0
    local still = S.scrolling()
    for i, c in ipairs(list) do
        local col = (i - 1) % 7
        local row = math.floor((i - 1) / 7)
        local w = 104
        local x = 56 + col * 118 + w/2
        local y = ROW_Y0 + row * 160 + w * .7 - scrollY
        if y + w * .7 > GRID_Y0 and y - w * .7 < GRID_Y1 then   -- solo lo visible
            local over = not still and not app.modal and app.my > GRID_Y0 and app.my < GRID_Y1
                and T.inside(x - w/2, y - w * .7, w, w * 1.4, app.mx, app.my)
            local s, dy, rot = U.cardAnim(app, S.hv, c.id, over, still)
            nc = nc + 1
            local cell = cells[nc]
            if not cell then cell = {}; cells[nc] = cell end
            cell.c, cell.s, cell.rot = c, s, rot
            cell.gx, cell.gy, cell.gw = U.cardRaise(x, y + dy, w, s, .14, 8, 44, GRID_Y0 + EDGE_PAD, 870, GRID_Y1 - EDGE_PAD)
            if over then hovered = c end
            T.hit(app, x - w/2, math.max(GRID_Y0, y - w * .7), w, math.min(GRID_Y1, y + w * .7) - math.max(GRID_Y0, y - w * .7), function() S.sel = c.id end)
        end
    end
    -- la carta bajo el ratón se dibuja la última: queda por encima de sus vecinas (todo, con el
    -- recorte de la rejilla aún activo; las celdas que no tocan la rejilla ni se dibujan)
    U.drawRaisedLast(cells, nc, function(cell)
        local c, gx, gy, gw, s = cell.c, cell.gx, cell.gy, cell.gw, cell.s
        local glowOn = s > .02 or S.sel == c.id
        -- el resplandor y el contorno se apagan si la carta toca el borde del recorte (nunca cortados en seco)
        local room = U.edgeRoom(gy, gw, GRID_Y0, GRID_Y1)
        local ring = math.min(1, room * 8)
        if R.owned(app.data, c.id) then
            V.card(c.id, false, gx, gy, gw, copt(cell.rot, nil, false,
                glowOn and C.rarities[c.rarity].color or nil, math.max(s, S.sel == c.id and .8 or 0) * room,
                s > .02 and T.gold or nil, .5 * s * ring, s > .02))
            U.fadeCard(gx, gy, gw, GRID_Y0, GRID_Y1, 10, EDGE_COL)
            local n = app.data.collection[c.id] or 0
            if n > 1 then
                T.rrect(gx + gw/2 - 30, gy - gw * .7 - 8, 36, 20, 10, {.05,.03,.07}, .95)
                T.text("×" .. n, gx + gw/2 - 30, gy - gw * .7 - 6, "bold", 13, T.gold, 36, "center")
            end
            -- versiones especiales: conseguidas o por conseguir
            local tags = {}
            if C.isFoil[c.id] then tags[#tags+1] = {"FOIL", (app.data.foils or {})[c.id]} end
            if C.isFull[c.id] then tags[#tags+1] = {"FULL ART", (app.data.fullarts or {})[c.id]} end
            for k, tg in ipairs(tags) do
                local ty = gy + gw * .7 - 4 + (k - 1) * 16
                T.rrect(gx - 40, ty, 80, 16, 8, tg[2] and {.35,.22,.5} or {.05,.03,.07}, .95)
                T.text(tg[1], gx - 40, ty + 1, "ui", 11, tg[2] and T.gold or T.faint, 80, "center")
            end
        else
            V.back(gx, gy, gw, copt(cell.rot, .55, false, nil, 1, s > .02 and T.gold or nil, .5 * s * ring))
            U.fadeCard(gx, gy, gw, GRID_Y0, GRID_Y1, 10, EDGE_COL)
            T.rrect(gx - 50, gy - 14, 100, 28, 14, {.04,.03,.06}, .9)
            T.text(C.rarities[c.rarity].name, gx - 50, gy - 10, "ui", 14, C.rarities[c.rarity].color, 100, "center")
        end
    end, GRID_ZONE)
    g.setScissor()
    -- barra de desplazamiento pixel
    pixelScrollbar(scrollY, maxS)
    -- panel de detalle (mientras se hace scroll se queda con la última carta, sin saltos)
    if hovered then S.lastHover = hovered
    elseif still and S.lastHover then hovered = S.lastHover
    else S.lastHover = nil end
    local show = hovered or (S.sel and C.byId[S.sel]) or list[1]
    T.panel(900, 130, 340, 570, {fill={.06,.045,.085}})
    if R.owned(app.data, show.id) then
        -- vista previa con la versión elegida (Normal / Foil / Full art) y el selector debajo del todo
        local missing = variantBar(app, show.id, 916, 662, 96, 30, 10)
        local pvw = S.pvs[show.id]
        local note
        if missing then note = {"Sin conseguir", T.red}
        elseif pvw and pvw.foil then note = {Lang.tr("Efecto") .. ": " .. Lang.tr(FX.STYLE_NAMES[V.foilStyle(show.id)] or "Foil"), T.muted} end
        U.preview(app, show.id, false, 935, 138, 270, nil, note and 636 or 650, variantOpts(app, show.id))
        if note then T.text(note[1], 916, 640, "ui", 14, note[2], 308, "center") end
    else
        V.back(1070, 342, 280, {})
        T.text("Sin descubrir", 920, 560, "display", 26, T.paper, 300, "center")
        T.text(show.mod and "Consíguela en los sobres de este mod, en el Bazar." or show.set and "Solo sale en el Sobre del Abismo del Bazar." or "Consíguela en los sobres del Bazar o como recompensa de élites y guardianes.", 930, 600, "body", 16, T.muted, 280, "center")
    end
    T.button(app, "al_bazaar", "Bazar", 950, 38, 150, 42, function() app:go("bazaar") end, {icon="bag", size=16, style="ghost"})
end


-- Constructor de mazo: eliges tus 17 cartas para las expediciones ---------------
function S.drawMazo(app)
    local d = app.data
    Mz.ensure(d)
    if not d.seenMazo then
        d.seenMazo = true
        app:save()
        Gd.say(app, {"¡Tu mazo! Aquí eliges las cartas con las que empiezas cada expedición: hasta 17.",
            "Empiezas con 26 cartas. Pulsa una carta de la izquierda para meterla en el mazo y pulsa una de la lista para sacarla.",
            "¿Con prisa? El botón «Automático» monta un mazo equilibrado con lo mejor que tengas. Las cartas nuevas de los sobres también valen aquí."}, {side="right"})
    end
    -- filtros por palo
    local filters = {{0, "Todas"}}
    for s = 1, 4 do filters[#filters + 1] = {s, C.suits[s].name} end
    for i, f in ipairs(filters) do
        local sel = S.mf == f[1]
        T.button(app, "mz_f" .. f[1], f[2], 56 + (i - 1) * 140, 140, 132, 44, function()
            S.mf = f[1]; S.vs.target = 0; S.vs.y = 0
        end, {selected=sel, style=sel and "normal" or "ghost", size=15})
    end
    local list = {}
    for _, c in ipairs(Mz.pool(d)) do
        if S.mf == 0 or c.suit == S.mf then list[#list + 1] = c end
    end
    table.sort(list, function(a, b)
        if a.cost ~= b.cost then return a.cost < b.cost end
        if a.suit ~= b.suit then return a.suit < b.suit end
        return a.name < b.name
    end)
    local rows = math.ceil(#list / 7)
    local scrollY, maxS = scrollUpdate(app, rows * 166 + 20 + (ROW_Y0 - 202))
    U.scissorVirtual(40, GRID_Y0, 850, GRID_Y1 - GRID_Y0)
    local hovered, hx, hy, hw
    local cells, nc = S.cells, 0
    local still = S.scrolling()
    for i, c in ipairs(list) do
        local col = (i - 1) % 7
        local row = math.floor((i - 1) / 7)
        local w = 104
        local x = 56 + col * 118 + w/2
        local y = ROW_Y0 + row * 166 + w * .7 - scrollY
        local visible = y + w * .7 > GRID_Y0 and y - w * .7 < GRID_Y1
        if visible then
            local over = not still and not app.modal and app.my > GRID_Y0 and app.my < GRID_Y1
                and T.inside(x - w/2, y - w * .7, w, w * 1.4, app.mx, app.my)
            local s, dy, rot = U.cardAnim(app, S.hv, c.id, over, still)
            nc = nc + 1
            local cell = cells[nc]
            if not cell then cell = {}; cells[nc] = cell end
            cell.c, cell.s, cell.rot = c, s, rot
            -- aquí la carta crece un poco más (~20%): es la forma de leerla, sin vista previa aparte
            cell.gx, cell.gy, cell.gw = U.cardRaise(x, y + dy, w, s, .20, 8, 44, GRID_Y0 + EDGE_PAD, 870, GRID_Y1 - EDGE_PAD)
            if over then hovered, hx, hy, hw = c.id, cell.gx, cell.gy, cell.gw end
            local ox, oy, ow = x, y, w
            T.hit(app, x - w/2, math.max(GRID_Y0, y - w * .7), w, math.min(GRID_Y1, y + w * .7) - math.max(GRID_Y0, y - w * .7), function()
                S.openCardView(app, c.id, ox, oy, ow)
            end)
        end
    end
    U.drawRaisedLast(cells, nc, function(cell)
        local c, gx, gy, gw, s = cell.c, cell.gx, cell.gy, cell.gw, cell.s
        -- copias en el mazo / copias que tienes
        local avail, used = Mz.available(d, c.id), Mz.count(d, c.id)
        local room = U.edgeRoom(gy, gw, GRID_Y0, GRID_Y1)   -- resplandor y contorno apagados junto al borde del recorte
        V.card(c.id, false, gx, gy, gw, copt(cell.rot, nil, used >= avail,
            s > .02 and C.rarities[c.rarity].color or nil, s * room, s > .02 and T.gold or nil, .5 * s * math.min(1, room * 8), s > .02))
        U.fadeCard(gx, gy, gw, GRID_Y0, GRID_Y1, 10, EDGE_COL)
        local tx, ty = gx - 26, gy + gw * .7 - 4
        T.color({.03,.02,.05}, .95); V.chamfer(tx, ty, 52, 18, 1, 3)
        T.text(used .. "/" .. avail, tx, ty + 1, "bold", 13, used > 0 and T.gold or T.muted, 52, "center")
    end, GRID_ZONE)
    g.setScissor()
    pixelScrollbar(scrollY, maxS)
    if #list == 0 then T.text("No tienes cartas de este palo todavía.", 56, 300, "ui", 18, T.muted, 820, "center") end

    -- panel derecho: el mazo
    local px, py, pw, ph = 900, 130, 340, 570
    T.panel(px, py, pw, ph, {fill={.06,.045,.085}})
    local n = #d.mazo
    T.text("Tu mazo", px + 20, py + 14, "display", 26, T.gold)
    T.text(n .. " / " .. Mz.SIZE, px + pw - 120, py + 18, "bold", 22, n == Mz.SIZE and T.green or n >= Mz.MIN and T.gold or T.red, 100, "right")
    -- curva de maná en píxeles
    local curve = {0, 0, 0, 0, 0, 0, 0}
    for _, id in ipairs(d.mazo) do local k = math.min(7, C.byId[id].cost + 1); curve[k] = curve[k] + 1 end
    local maxC = 1
    for _, v in ipairs(curve) do maxC = math.max(maxC, v) end
    for i, v in ipairs(curve) do
        local bx = px + 24 + (i - 1) * 42
        local bh = math.floor(v / maxC * 48 / 3) * 3
        T.color({.12,.09,.16}); g.rectangle("fill", bx, py + 54, 30, 48)
        T.color(T.blue); g.rectangle("fill", bx, py + 102 - bh, 30, bh)
        T.text(i == 7 and "6+" or tostring(i - 1), bx, py + 106, "ui", 12, T.muted, 30, "center")
    end
    -- lista agrupada (pulsa para sacar)
    local counts, order = {}, {}
    for _, id in ipairs(d.mazo) do
        if not counts[id] then counts[id] = 0; order[#order + 1] = id end
        counts[id] = counts[id] + 1
    end
    table.sort(order, function(a, b)
        local ca, cb = C.byId[a], C.byId[b]
        if ca.cost ~= cb.cost then return ca.cost < cb.cost end
        return ca.name < cb.name
    end)
    local ly = py + 128
    local rowH = math.min(26, math.floor(360 / math.max(1, #order)))
    local listHover, listY
    for _, id in ipairs(order) do
        local c = C.byId[id]
        local over = T.inside(px + 16, ly, pw - 32, rowH - 3, app.mx, app.my)
        local pop = S.pop and S.pop.id == id and math.max(0, 1 - (app.t - S.pop.t) * 3) or 0
        T.color(over and {.30,.12,.14} or T.mix({.11,.08,.14}, T.gold, pop * .5), .95)
        V.chamfer(px + 16, ly, pw - 32, rowH - 3, 1, 3)
        T.color(C.suits[c.suit].color); g.rectangle("fill", px + 16, ly + 3, 3, rowH - 9)
        V.costGem(px + 34, ly + (rowH - 3) / 2, math.min(9, rowH * .35), c.cost)
        local fs = rowH >= 24 and 15 or 13
        T.text(c.name, px + 50, ly + (rowH - 3 - T.font("ui", fs):getHeight()) / 2, "ui", fs, over and T.red or T.paper, pw - 120)
        T.text("×" .. counts[id], px + pw - 70, ly + (rowH - 3 - T.font("bold", fs):getHeight()) / 2, "bold", fs, T.gold, 40, "right")
        if over then listHover = id; listY = ly + (rowH - 3) / 2 end
        T.hit(app, px + 16, ly, pw - 32, rowH - 3, function()
            Mz.remove(d, id); app:play("tap"); app:save()
        end)
        ly = ly + rowH
    end
    if n == 0 then T.text("Pulsa una carta de la izquierda para verla en grande y meterla en el mazo.", px + 20, py + 200, "body", 16, T.muted, pw - 40, "center") end
    -- botones
    T.button(app, "mz_auto", "Automático", px + 16, py + ph - 62, 170, 46, function()
        Mz.auto(d); app:save(); app:play("chord")
        app:notify("Mazo automático listo: " .. #d.mazo .. " cartas.", T.gold)
    end, {style="gold", size=17})
    T.button(app, "mz_clear", "Vaciar", px + 196, py + ph - 62, 128, 46, function()
        d.mazo = {}; app:save(); app:play("tap")
    end, {style="ghost", size=16})
    if n < Mz.MIN then
        T.text("Faltan " .. (Mz.MIN - n) .. " cartas para poder jugar con él.", px + 16, py + ph - 86, "ui", 13, T.red, pw - 32, "center")
    elseif n < Mz.SIZE then
        T.text("Caben hasta 17 cartas.", px + 16, py + ph - 86, "ui", 13, T.muted, pw - 32, "center")
    end
    -- carta bajo el ratón en la rejilla: ya se ha ampliado en su sitio; aquí solo su tooltip de
    -- palabras clave, al lado y con fundido. Al pasar por la lista, una carta pequeña junto al panel.
    local tip = S.tip
    if listHover then
        local rw = 168
        local rx = px - 12 - rw / 2
        -- nunca por encima de la rejilla: ni sobre los botones de filtro ni sobre la cabecera
        local ry = math.max(py + rw * .7, GRID_Y0 + 2 + rw * .7, math.min(py + ph - rw * .7, GRID_Y1 - 2 - rw * .7, listY))
        U.cardTip(app, tip, listHover, rx, ry, rw, rw * 1.4, 890, nil, GRID_Y0 + 2)
        if tip.id == listHover and (tip.a or 0) > .01 then
            local e = tip.a * tip.a * (3 - 2 * tip.a)
            V.card(listHover, false, rx, ry + (1 - e) * 6, rw, copt(0, e, false, nil, 1, nil, 0))
        end
    elseif hovered then
        U.cardTip(app, tip, hovered, hx, hy, hw, hw * 1.4, 890, nil, GRID_Y0 + 2)
    else
        U.cardTip(app, tip, nil)
    end
end

-- Sección de barajas: tus barajas de póker, al detalle (caja, ventaja y todas sus cartas).
function S.drawDecks(app)
    local owned = {}
    for _, d in ipairs(PK.decks) do if app.data.pokerDecks[d.id] then owned[#owned+1] = d end end
    S.deck = S.deck or (owned[1] and owned[1].id)
    -- cajas
    for i, d in ipairs(owned) do
        local x, y, w, h = 56 + (i - 1) * 130, 150, 120, 180
        local sel = S.deck == d.id
        local over = T.inside(x, y, w, h, app.mx, app.my)
        local img = T.image("art/barajas/" .. d.id .. "_frente.png")
        T.rrect(x - 3, y - 3 - (over and 4 or 0), w + 6, h + 6, 8, sel and T.gold or {.04,.02,.05})
        if img then T.drawCover(img, x, y - (over and 4 or 0), w, h)
        else T.rrect(x, y, w, h, 6, d.dark); T.text(d.short or d.name, x, y + h / 2 - 10, "display", 16, d.color, w, "center") end
        T.hit(app, x, y, w, h, function() S.deck = d.id; app:play("tap") end)
    end
    local d = PK.deckById[S.deck]
    if not d then return end
    -- todas sus cartas
    local cards = d.build()
    table.sort(cards, function(a, b) if a.s ~= b.s then return (a.s or 0) < (b.s or 0) end return (a.r or 0) < (b.r or 0) end)
    T.text(Lang.tr("Cartas de la baraja") .. " (" .. #cards .. ")", 58, 352, "ui", 16, T.muted)
    local V2 = require("ui.cardview")
    local prev = V2.pokerStyle
    V2.pokerStyle = d.id
    local cw = 52
    for i, c in ipairs(cards) do
        local col = (i - 1) % 14
        local row = math.floor((i - 1) / 14)
        local x = 58 + cw / 2 + col * 58
        local y = 380 + cw * .72 + row * 82
        V2.poker(c, x, y, cw, {})
    end
    V2.pokerStyle = prev
    -- panel de la derecha: la caja en grande y su ventaja
    T.panel(900, 130, 340, 570, {fill={.06,.045,.085}})
    local img = T.image("art/barajas/" .. d.id .. "_frente.png")
    if img then T.drawCover(img, 960, 150, 220, 330) end
    T.text(d.name, 916, 492, "display", 24, T.gold, 308, "center")
    T.text(d.style, 916, 526, "ui", 16, d.color, 308, "center")
    T.text(d.perk, 924, 556, "body", 15, T.paper, 292, "center")
end


-- Vista grande de una carta del Mazo: la carta crece desde su sitio hasta el centro, con su
-- explicación debajo y el botón para meterla en el mazo.
function S.openCardView(app, id, ox, oy, ow)
    local d = app.data
    local t0 = app.t
    local closing
    local function close() if not closing then closing = app.t; app:play("tap") end end
    local function add()
        if #d.mazo >= Mz.SIZE then app:notify("Tu mazo ya tiene 17 cartas. Saca una antes de meter otra."); app:play("error")
        elseif not Mz.add(d, id) then app:notify("No tienes más copias de esta carta."); app:play("error")
        else app:play("slide"); S.pop = {id=id, t=app.t}; app:save() end
    end
    app:play("tap")
    app.modal = {
        outside = close,
        draw = function()
            local k = math.min(1, (app.t - t0) / .22)
            if closing then k = math.max(0, 1 - (app.t - closing) / .18) end
            if closing and k <= 0 then app.modal = nil; return end
            local e = k * k * (3 - 2 * k)
            T.fill({.02,.01,.04}, .82 * e)
            local CW, CX, CY = 250, T.W / 2, 232
            local w = ow + (CW - ow) * e
            local x = ox + (CX - ox) * e
            local y = oy + (CY - oy) * e
            local oa = T.gAlpha
            V.card(id, false, x, y, w, variantOpts(app, id, {shadow=true, glow=T.gold, glowPulse=.4, prio=true}))
            T.gAlpha = oa * e
            local card = C.byId[id]
            local avail, used = Mz.available(d, id), Mz.count(d, id)
            local ty = CY + CW * .7 + 14
            T.text(C.typeName(id) .. " · " .. C.rarities[card.rarity].name .. " · En tu mazo " .. used .. " de " .. avail,
                0, ty, "ui", 16, T.muted, T.W, "center")
            local endY = V.keywordHelp(id, CX - 270, ty + 30, 540, nil, 628)
            if endY == ty + 30 and card.flavor and card.flavor ~= "" then
                T.text(card.flavor, CX - 270, ty + 34, "italic", 16, T.muted, 540, "center")
            end
            -- selector de versión, a la derecha de la carta (columna) cuando la vista ya está abierta
            if k >= 1 and not closing then
                local missing = variantBar(app, id, CX + CW / 2 + 28, CY - CW * .7 + 8, 112, 34, 8, true)
                if missing then T.text("Sin conseguir", CX + CW / 2 + 28, CY - CW * .7 + 130, "ui", 14, T.red, 112, "center") end
            end
            T.button(app, "cv_add", "Meter en el mazo", CX - 230, 648, 220, 50, add, {style="gold", size=17})
            T.button(app, "cv_close", "Cerrar", CX + 10, 648, 220, 50, close, {style="ghost", size=17})
            T.gAlpha = oa
        end,
    }
end

return S
