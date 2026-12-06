-- Mercader de la expedición (se paga con fichas).
local T = require("ui.theme")
local V = require("ui.cardview")
local B = require("ui.backdrop")
local U = require("ui.common")
local X = require("ui.fx")
local K = require("data.content")
local C = require("data.cards")
local R = require("logic.run")
local P = require("data.poker")
local g = love.graphics
local S = {}

function S.enter(app)
    S.fx = X.new(app)
    S.t0 = app.t
end
function S.update(app, dt) X.update(S.fx, dt) end

local function price(app, x, y, n)
    local run = app.data.run
    local ok = run.fichas >= n
    T.rrect(x - 40, y, 80, 28, 14, {.05,.03,.07}, .95)
    T.rrect(x - 39.5, y + .5, 79, 27, 14, ok and T.gold or T.red, .7, "line")
    T.icon("chip", x - 20, y + 14, 8, T.gold)
    if n <= 0 then T.text("Gratis", x - 14, y + 4, "bold", 15, T.green, 52, "center")
    else T.text(tostring(n), x - 10, y + 4, "bold", 17, ok and T.gold or T.red, 40, "center") end
end

function S.draw(app)
    local run = app.data.run
    local st = run and run.shop
    B.draw(app, "shop", .3)
    if not st then return end
    U.runBar(app)
    local hasPic = T.image("art/retratos/mercader.png")
    local tx = hasPic and 160 or 56
    if hasPic then
        V.portraitImage("art/retratos/mercader.png", 100, 110, 46)
        love.graphics.setLineWidth(3); T.color(T.gold); love.graphics.circle("line", 100, 110, 48, 40); love.graphics.setLineWidth(1)
    end
    T.text("El mercader", tx, 78, "display", 34, T.gold)
    T.text("«Todo tiene precio, viajero. Hasta el olvido.»", tx + 2, 120, "italic", 20, T.muted)
    T.button(app, "sh_leave", "Seguir camino", 1040, 76, 200, 48, function()
        run.shop = nil; run.screen = "map"; app:save(); app:go("map")
    end, {style="gold", size=18})
    -- cartas
    local hovered
    for i, it in ipairs(st.cards) do
        local x = 130 + (i - 1) * 200
        local y = 300
        local w = 170
        if it.sold then
            T.rrect(x - w/2, y - w * .7, w, w * 1.4, 14, {0,0,0}, .3)
            T.text("Vendida", x - w/2, y - 10, "ui", 18, T.faint, w, "center")
        else
            local over = T.inside(x - w/2, y - w * .7, w, w * 1.4, app.mx, app.my)
            local afford = run.fichas >= it.price
            V.card(it.id, it.up, x, y - (over and 8 or 0), w * (over and 1.05 or 1), {glow=over and afford and T.gold or nil, dim=not afford})
            if not R.owned(app.data, it.id) then
                T.newTag(x, y - (over and 8 or 0) - w * (over and 1.05 or 1) * .7 - 16)
            end
            price(app, x, y + w * .7 + 10, it.price)
            if over then hovered = it end
            T.hit(app, x - w/2, y - w * .7, w, w * 1.4, function()
                if run.fichas < it.price then app:notify("No tienes fichas suficientes."); app:play("error"); return end
                app:confirmBuy(C.byId[it.id].name, it.price .. " fichas", function()
                run.fichas = run.fichas - it.price
                it.sold = true
                local isNew = R.addCard(run, app.data, it)
                X.burst(S.fx, x, y, C.suits[C.byId[it.id].suit].color, 36, 240, .8, 6)
                app:play("buy")
                if isNew then app:notify("Nueva carta en tu álbum: " .. C.byId[it.id].name, T.gold) end
                app:save()
                end)
            end)
        end
    end
    -- panel lateral: vista previa / reliquias y servicios
    local px = 1000
    if hovered then
        V.keywordHelp(hovered.id, px + 10, 170, 230)
    end
    T.text("Reliquias", 56, 474, "ui", 16, T.muted)
    for i, it in ipairs(st.relics) do
        local r = K.relicById[it.id]
        local x, y = 56 + (i - 1) * 300, 500
        if it.sold then
            T.panel(x, y, 284, 112, {r=12, fill={.05,.04,.07}})
            T.text("Vendida", x, y + 46, "ui", 17, T.faint, 284, "center")
        else
            local over = T.inside(x, y, 284, 112, app.mx, app.my)
            local rar = K.relicRar(r)
            local special = rar.key ~= "common"
            T.panel(x, y, 284, 112, {r=12, fill=over and {.18,.13,.20} or {.09,.07,.12},
                border=over and T.gold or (special and rar.color or T.goldDk)})
            if rar.key == "legendary" then T.glow(x + 142, y + 56, 150, rar.color, .08 + .04 * math.sin(app.t * 2.4)) end
            T.relicIcon(r.icon, x + 40, y + 56, 24, nil, r.id)
            T.text(r.name, x + 74, y + 8, "ui", 17, special and rar.color or T.gold, 204)
            T.text(r.text, x + 74, y + 30, "body", 13, T.paper, 200)
            T.text(rar.name, x + 74, y + 88, "ui", 12, rar.color, 100)
            price(app, x + 240, y + 80, it.price)
            T.hit(app, x, y, 284, 112, function()
                if run.fichas < it.price then app:notify("No tienes fichas suficientes."); app:play("error"); return end
                app:confirmBuy(r.name, it.price .. " fichas", function()
                run.fichas = run.fichas - it.price
                it.sold = true
                R.addRelic(run, it.id)
                X.burst(S.fx, x + 40, y + 56, T.gold, 30, 200, .8, 6)
                app:play("buy"); app:save()
                end)
            end)
        end
    end
    -- servicios
    T.text("Servicios", 680, 474, "ui", 16, T.muted)
    local canRemove = not st.removed and #run.cards > 5
    T.panel(680, 500, 270, 90, {r=12, fill={.09,.07,.12}, border=T.goldDk})
    T.icon("x", 712, 545, 14, T.red)
    T.text("Quitar una carta", 740, 512, "ui", 17, st.removed and T.faint or T.paper)
    T.text(st.removed and "Ya usado" or "Mazo más pequeño = robas tus mejores cartas más a menudo.", 740, 534, "body", 12, T.muted, 200)
    if not st.removed then price(app, 905, 558, st.removePrice) end
    if canRemove then
        T.hit(app, 680, 500, 270, 90, function()
            if run.fichas < st.removePrice then app:notify("No tienes fichas suficientes."); app:play("error"); return end
            U.openDeck(app, {title="Quitar una carta", subtitle="Elige la carta que quieres sacar de tu mazo para siempre.", forced=true,
                cancel=function() end, pickLabel="Haz clic en la carta que quieras quitar.",
                onPick=function(i)
                    run.fichas = run.fichas - st.removePrice
                    st.removed = true
                    run.removals = (run.removals or 0) + 1
                    local name = C.byId[run.cards[i].id].name
                    R.removeCard(run, i)
                    app:notify(name .. " sale de tu mazo.")
                    app:play("buy"); app:save()
                end})
        end)
    end
    local healCost = R.hasRelic(run, "balanza") and 28 or 35   -- Balanza de latón: -20%
    local canHeal = not st.healed and run.hp < run.max
    T.panel(966, 500, 270, 90, {r=12, fill={.09,.07,.12}, border=T.goldDk})
    T.icon("heart", 998, 545, 14, T.red)
    T.text("Vendas y té", 1026, 512, "ui", 17, canHeal and T.paper or T.faint)
    T.text(st.healed and "Ya usado" or "Recuperas 15 de vida.", 1026, 534, "body", 13, T.muted, 200)
    if not st.healed then price(app, 1190, 558, healCost) end
    if canHeal then
        T.hit(app, 966, 500, 270, 90, function()
            if run.fichas < healCost then app:notify("No tienes fichas suficientes."); app:play("error"); return end
            app:confirmBuy("Vendas y té", healCost .. " fichas", function()
            run.fichas = run.fichas - healCost
            st.healed = true
            run.hp = math.min(run.max, run.hp + 15)
            app:play("heal"); app:save()
            end)
        end)
    end
    -- cartas de póker especiales
    if st.poker then
        T.text("Cartas de póker especiales (se añaden a tu baraja de póker)", 56, 608, "ui", 15, T.muted)
        for i, it in ipairs(st.poker) do
            local x, y = 90 + (i - 1) * 230, 670
            if it.sold then
                T.text("Vendida", x - 30, y - 8, "ui", 15, T.faint)
            else
                local over = T.inside(x - 30, y - 42, 200, 84, app.mx, app.my)
                V.poker(it, x, y - (over and 4 or 0), 50, {glow=over and P.mods[it.mod].color or nil})
                T.text(P.mods[it.mod].name, x + 36, y - 30, "ui", 16, P.mods[it.mod].color)
                price(app, x + 76, y - 4, it.price)
                if over then T.tooltip(app, "Carta " .. P.mods[it.mod].name, P.mods[it.mod].text) end
                T.hit(app, x - 30, y - 42, 200, 84, function()
                    if run.fichas < it.price then app:notify("No tienes fichas suficientes."); app:play("error"); return end
                    app:confirmBuy("Carta " .. P.mods[it.mod].name, it.price .. " fichas", function()
                    run.fichas = run.fichas - it.price
                    it.sold = true
                    R.addPoker(run, it)
                    X.burst(S.fx, x, y, P.mods[it.mod].color, 30, 200, .8, 5)
                    app:play("buy"); app:play("chips"); app:save()
                    end)
                end)
            end
        end
    end
    X.draw(S.fx)
end

return S
