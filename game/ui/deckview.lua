-- Visor de mazo de solo consulta (combate: mazo por robar y cartas usadas). Misma interfaz que la sección Mazo del Álbum
-- (scenes/album.lua S.drawMazo): rejilla de 7 columnas, realce con U.cardAnim/U.cardRaise/U.drawRaisedLast, foil de V.card,
-- tooltip de palabras clave y panel a la derecha. No añade ni quita cartas.
-- Un clic fija la carta en el panel; doble clic abre la vista grande (S.openCardView, en modo consulta).
-- Solo se cierra con «Cerrar», Escape/Atrás o un clic fuera del panel.
local T = require("ui.theme")
local V = require("ui.cardview")
local U = require("ui.common")
local C = require("data.cards")
local O = require("ui.ordenar")
local g = love.graphics
local D = {}

local PANEL = {28, 20, 1224, 696}

function D.open(app, opts)
    local A = require("scenes.album")
    local cards = opts.cards or {}
    local GY0, GY1, GZONE = A.GRID_Y0, A.GRID_Y1, A.GRID_ZONE
    local st = {y=0, target=0, hv={}, cells={}, tip={}, filter=0, pin=nil, last=nil, t0=app.t}
    local groups
    local function build()
        groups = {}
        local by = {}
        for _, c in ipairs(cards) do
            local def = C.byId[c.id]
            if def and (st.filter == 0 or def.suit == st.filter) then
                local key = c.id .. (c.up and "+" or "")
                local gr = by[key]
                if not gr then gr = {key=key, id=c.id, up=c.up, n=0}; by[key] = gr; groups[#groups+1] = gr end
                gr.n = gr.n + 1
            end
        end
        -- solo se ordena la VISTA (los grupos); el mazo real (cards) no se toca, así que el orden de robo sigue siendo secreto
        O.sort(groups, app, "sort_view", {default = "cost", def = function(gr) return C.byId[gr.id] end,
            up = function(gr) return gr.up end, qty = function(gr) return gr.n end})
    end
    build()
    local function countOf(id)
        local n = 0
        for _, c in ipairs(cards) do if c.id == id then n = n + 1 end end
        return n
    end
    local function click(gr, gx, gy, gw)
        local lc = st.last
        if lc and lc.key == gr.key and app.t - lc.t <= .4 then
            st.last = nil
            A.openCardView(app, gr.id, gx, gy, gw, true)
        else
            st.last = {key=gr.key, t=app.t}
            st.pin = gr
            app:play("tap")
        end
    end
    local function inPanel() return T.inside(PANEL[1], PANEL[2], PANEL[3], PANEL[4], app.mx, app.my) end
    app.modal = {
        music = "inventario",
        outside = function() if not inPanel() then app.modal = nil end end,   -- clic dentro del panel: no cierra
        wheel = function(_, dy) st.target = st.target - dy * 90 end,
        draw = function()
            T.fill({.025,.015,.04}, .93)
            T.panel(PANEL[1], PANEL[2], PANEL[3], PANEL[4], {fill={.045,.03,.07}})
            T.text(opts.title or "Mazo", 56, 36, "display", 34, T.gold)
            T.text(opts.subtitle or (#cards .. " cartas"), 58, 80, "ui", 16, T.muted)
            T.button(app, "deck_close", "Cerrar", 1100, 38, 130, 42, function() app.modal = nil end, {style="ghost"})
            -- filtros por palo (como en el Álbum)
            local filters = {{0, "Todas"}}
            for s = 1, 4 do filters[#filters + 1] = {s, C.suits[s].name} end
            for i, f in ipairs(filters) do
                local sel = st.filter == f[1]
                T.button(app, "dv_f" .. f[1], f[2], 56 + (i - 1) * 140, 140, 132, 44, function()
                    st.filter = f[1]; st.target = 0; st.y = 0; build()
                end, {selected=sel, style=sel and "normal" or "ghost", size=15})
            end
            O.button(app, "sort_view", 752, 140, 138, 44, {default = "cost", qty = true,
                onChange = function() build(); st.target = 0; st.y = 0 end})
            local rows = math.ceil(#groups / 7)
            local maxS = math.max(0, rows * 166 + 20 - (GY1 - GY0))
            st.target = math.max(0, math.min(maxS, st.target))
            st.y = st.y + (st.target - st.y) * math.min(1, math.min(app.dt, .05) * 12)
            if math.abs(st.target - st.y) < .25 then st.y = st.target end
            local scrollY = st.y
            local still = math.abs(st.target - st.y) > 1.5
            U.scissorVirtual(40, GY0, 850, GY1 - GY0)
            local hovered, hx, hy, hw
            local cells, nc = st.cells, 0
            for i, gr in ipairs(groups) do
                local col, row = (i - 1) % 7, math.floor((i - 1) / 7)
                local w = 104
                local x = 56 + col * 118 + w / 2
                local y = 202 + row * 166 + w * .7 - scrollY
                if y + w * .7 > GY0 and y - w * .7 < GY1 then
                    local over = not still and app.my > GY0 and app.my < GY1 and T.inside(x - w / 2, y - w * .7, w, w * 1.4, app.mx, app.my)
                    local s, dy, rot = U.cardAnim(app, st.hv, gr.key, over, still)
                    nc = nc + 1
                    local cell = cells[nc]
                    if not cell then cell = {}; cells[nc] = cell end
                    cell.gr, cell.s, cell.rot = gr, s, rot
                    cell.gx, cell.gy, cell.gw = U.cardRaise(x, y + dy, w, s, .20, 8, 44, GY0 + 2, 870, GY1 - 2)
                    if over then hovered, hx, hy, hw = gr.id, cell.gx, cell.gy, cell.gw end
                    local gx, gy, gw0 = cell.gx, cell.gy, w
                    local top, bot = math.max(GY0, y - w * .7), math.min(GY1, y + w * .7)
                    T.hit(app, x - w / 2, top, w, bot - top, function() click(gr, x, y, gw0) end)
                end
            end
            U.drawRaisedLast(cells, nc, function(cell)
                local gr, gx, gy, gw, s = cell.gr, cell.gx, cell.gy, cell.gw, cell.s
                local pinned = st.pin and st.pin.key == gr.key
                local o = A.copt(cell.rot, nil, false, s > .02 and C.rarities[C.byId[gr.id].rarity].color or nil, s,
                    (s > .02 or pinned) and T.gold or nil, (pinned and math.max(.7, s) or .5 * s), true)
                o.cos = opts.cos   -- foils de otro jugador (su mazo/usadas); nil = los tuyos
                V.card(gr.id, gr.up, gx, gy, gw, o)
                local tx, ty = gx - 26, gy + gw * .7 - 4
                T.color({.03,.02,.05}, .95); V.chamfer(tx, ty, 52, 18, 1, 3)
                T.text("×" .. gr.n, tx, ty + 1, "bold", 13, T.gold, 52, "center")
            end, GZONE)
            g.setScissor()
            A.pixelScrollbar(scrollY, maxS)
            if #groups == 0 then T.text("No hay cartas de este palo.", 56, 300, "ui", 18, T.muted, 820, "center") end

            -- panel derecho: resumen del mazo y la carta fijada
            local px, py, pw, ph = 900, 130, 340, 570
            T.panel(px, py, pw, ph, {fill={.06,.045,.085}})
            T.text(opts.title or "Mazo", px + 20, py + 14, "display", 26, T.gold)
            T.text(tostring(#cards), px + pw - 120, py + 18, "bold", 22, T.gold, 100, "right")
            if not st.curve or st.curveN ~= #cards then   -- curva de coste: una vez (no recorrer el mazo entero en cada fotograma)
                local cv = {0, 0, 0, 0, 0, 0, 0}
                for _, c in ipairs(cards) do
                    local k = math.min(7, C.cost(c.id, c.up) + 1); cv[k] = cv[k] + 1
                end
                local mx = 1
                for _, v in ipairs(cv) do mx = math.max(mx, v) end
                st.curve, st.curveN, st.maxC = cv, #cards, mx
            end
            local curve, maxC = st.curve, st.maxC
            for i, v in ipairs(curve) do
                local bx = px + 24 + (i - 1) * 42
                local bh = math.floor(v / maxC * 48 / 3) * 3
                T.color({.12,.09,.16}); g.rectangle("fill", bx, py + 54, 30, 48)
                T.color(T.violet); g.rectangle("fill", bx, py + 102 - bh, 30, bh)
                T.text(i == 7 and "6+" or tostring(i - 1), bx, py + 106, "ui", 12, T.muted, 30, "center")
            end
            local pin = st.pin
            if pin and C.byId[pin.id] then
                local cw = 150
                local cy = py + 138 + cw * .7
                local po = A.copt(0, nil, false, C.rarities[C.byId[pin.id].rarity].color, .6, T.gold, .5, true)
                po.cos = opts.cos
                V.card(pin.id, pin.up, px + pw / 2, cy, cw, po)
                local def = C.byId[pin.id]
                local ty = py + 138 + cw * 1.4 + 8
                T.text(def.name .. "  ×" .. countOf(pin.id), px + 16, ty, "bold", 16, T.paper, pw - 32, "center")
                T.text(C.typeName(pin.id) .. (def.black and "" or (" · " .. C.rarities[def.rarity].name)), px + 16, ty + 22, "ui", 13, T.muted, pw - 32, "center")
                local endY = V.keywordHelp(pin.id, px + 16, ty + 46, pw - 32, nil, py + ph - 6)
                if endY == ty + 46 and def.flavor and def.flavor ~= "" then
                    T.text(def.flavor, px + 16, ty + 50, "italic", 14, T.muted, pw - 32, "center")
                end
                T.text("Doble clic: verla en grande", px + 16, py + ph - 22, "ui", 12, T.faint, pw - 32, "center")
            else
                T.text("Pulsa una carta para fijarla aquí. Doble clic para verla en grande.", px + 20, py + 200, "body", 16, T.muted, pw - 40, "center")
            end
            if hovered then U.cardTip(app, st.tip, hovered, hx, hy, hw, hw * 1.4, 890, nil, GY0 + 2)
            else U.cardTip(app, st.tip, nil) end
            O.flush(app)
        end,
    }
end

return D
