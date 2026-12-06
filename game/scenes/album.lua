-- Álbum: colección de cartas descubiertas.
local T = require("ui.theme")
local V = require("ui.cardview")
local B = require("ui.backdrop")
local U = require("ui.common")
local C = require("data.cards")
local R = require("logic.run")
local PK = require("data.poker")
local Lang = require("idioma")
local g = love.graphics
local S = {}

function S.enter(app)
    S.suit = S.suit or 1
    S.sel = nil
    S.vs = {y=0, target=0}
end

-- desplazamiento vertical de la rejilla: rueda o arrastrar
local GRID_Y0, GRID_Y1 = 196, 716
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
    B.draw(app, "album", .3)
    local owned, total = 0, #C.list
    for _, c in ipairs(C.list) do if R.owned(app.data, c.id) then owned = owned + 1 end end
    U.header(app, "Álbum", owned .. " de " .. total .. " cartas descubiertas. Las comunes las tienes desde el principio.")
    T.bar(58, 120, 400, 8, owned, total, T.gold)
    -- pestañas: los cuatro palos y la colección Ecos del Abismo
    local tabs = {}
    for s = 1, 4 do tabs[#tabs+1] = {id=s, name=C.suits[s].name, match=function(c) return c.suit == s and not c.set end} end
    tabs[#tabs+1] = {id=5, name="Abismo", match=function(c) return c.set == "abismo" end}
    for i, tb in ipairs(tabs) do
        local have, n = 0, 0
        for _, c in ipairs(C.list) do
            if tb.match(c) then n = n + 1; if R.owned(app.data, c.id) then have = have + 1 end end
        end
        local label = tb.decks and Lang.tr(tb.name) or (Lang.tr(tb.name) .. "  " .. have .. "/" .. n)
        if S.mode ~= "decks" then T.button(app, "al_s" .. tb.id, label, 56 + (i - 1) * 166, 140, 158, 44, function()
            S.suit = tb.id; S.sel = nil; S.vs.target = 0; S.vs.y = 0
        end, {selected=S.suit == tb.id, style=S.suit == tb.id and "normal" or "ghost", size=15}) end
    end
    -- dos secciones del álbum: cartas y barajas
    S.mode = S.mode or "cards"
    T.button(app, "al_m_cards", "Cartas", 520, 40, 140, 48, function() S.mode = "cards" end,
        {selected=S.mode == "cards", style=S.mode == "cards" and "normal" or "ghost", size=18})
    T.button(app, "al_m_decks", "Barajas", 670, 40, 160, 48, function() S.mode = "decks" end,
        {selected=S.mode == "decks", style=S.mode == "decks" and "normal" or "ghost", size=18})
    local cur = tabs[S.suit] or tabs[1]
    if S.mode == "decks" then
        S.drawDecks(app)
        T.button(app, "al_bazaar", "Bazar", 950, 38, 150, 42, function() app:go("bazaar") end, {icon="bag", size=16, style="ghost"})
        return
    end
    local list = {}
    for _, c in ipairs(C.list) do if cur.match(c) then list[#list+1] = c end end
    -- scroll
    local rows = math.ceil(#list / 7)
    local contentH = rows * 160 + 20
    local maxS = math.max(0, contentH - (GRID_Y1 - GRID_Y0))
    S.vs.max = maxS
    if S.vs.drag and love.mouse.isDown(1) then
        local dy = app.my - S.vs.drag.y
        if math.abs(dy) > 8 then S.vs.drag.moved = true end
        if S.vs.drag.moved then S.vs.target = S.vs.drag.start - dy; S.vs.y = S.vs.target end
    end
    S.vs.target = math.max(0, math.min(maxS, S.vs.target))
    S.vs.y = S.vs.y + (S.vs.target - S.vs.y) * math.min(1, app.dt * 12)
    local scrollY = S.vs.y
    U.scissorVirtual(40, GRID_Y0, 850, GRID_Y1 - GRID_Y0)
    local hovered
    for i, c in ipairs(list) do
        local col = (i - 1) % 7
        local row = math.floor((i - 1) / 7)
        local w = 104
        local x = 56 + col * 118 + w/2
        local y = 202 + row * 160 + w * .7 - scrollY
        local have = R.owned(app.data, c.id)
        local over = T.inside(x - w/2, y - w * .7, w, w * 1.4, app.mx, app.my)
        if have then
            V.card(c.id, false, x, y - (over and 6 or 0), w, {glow=(over or S.sel == c.id) and C.rarities[c.rarity].color or nil})
            local n = app.data.collection[c.id] or 0
            if n > 1 then
                T.rrect(x + w/2 - 30, y - w * .7 - 8, 36, 20, 10, {.05,.03,.07}, .95)
                T.text("×" .. n, x + w/2 - 30, y - w * .7 - 6, "bold", 13, T.gold, 36, "center")
            end
            -- versiones especiales: conseguidas o por conseguir
            local tags = {}
            if C.isFoil[c.id] then tags[#tags+1] = {"FOIL", (app.data.foils or {})[c.id]} end
            if C.isFull[c.id] then tags[#tags+1] = {"FULL ART", (app.data.fullarts or {})[c.id]} end
            for k, tg in ipairs(tags) do
                local ty = y + w * .7 - 4 + (k - 1) * 16
                T.rrect(x - 40, ty, 80, 16, 8, tg[2] and {.35,.22,.5} or {.05,.03,.07}, .95)
                T.text(tg[1], x - 40, ty + 1, "ui", 11, tg[2] and T.gold or T.faint, 80, "center")
            end
        else
            V.back(x, y, w, {alpha=.55})
            T.rrect(x - 50, y - 14, 100, 28, 14, {.04,.03,.06}, .9)
            T.text(C.rarities[c.rarity].name, x - 50, y - 10, "ui", 14, C.rarities[c.rarity].color, 100, "center")
        end
        local visible = y + w * .7 > GRID_Y0 and y - w * .7 < GRID_Y1
        over = over and visible and app.my > GRID_Y0 and app.my < GRID_Y1
        if over then hovered = c end
        if visible and y - w * .7 < GRID_Y1 then
            T.hit(app, x - w/2, math.max(GRID_Y0, y - w * .7), w, math.min(GRID_Y1, y + w * .7) - math.max(GRID_Y0, y - w * .7), function() S.sel = c.id end)
        end
    end
    g.setScissor()
    -- barra de desplazamiento pixel
    if maxS > 0 then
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
    -- panel de detalle
    local show = hovered or (S.sel and C.byId[S.sel]) or list[1]
    T.panel(900, 130, 340, 570, {fill={.06,.045,.085}})
    if R.owned(app.data, show.id) then
        U.preview(app, show.id, false, 930, 146, 280)
    else
        V.back(1070, 342, 280, {})
        T.text("Sin descubrir", 920, 560, "display", 26, T.paper, 300, "center")
        T.text(show.set and "Solo sale en el Sobre del Abismo del Bazar." or "Consíguela en los sobres del Bazar o como recompensa de élites y guardianes.", 930, 600, "body", 16, T.muted, 280, "center")
    end
    T.button(app, "al_bazaar", "Bazar", 950, 38, 150, 42, function() app:go("bazaar") end, {icon="bag", size=16, style="ghost"})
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

return S
