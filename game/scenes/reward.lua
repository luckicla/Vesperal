-- Botín tras un duelo o un cofre.
local T = require("ui.theme")
local V = require("ui.cardview")
local B = require("ui.backdrop")
local U = require("ui.common")
local X = require("ui.fx")
local K = require("data.content")
local C = require("data.cards")
local R = require("logic.run")
local g = love.graphics
local S = {}

function S.enter(app)
    S.t0 = app.t
    S.fx = X.new(app)
    S.hover = nil
end

function S.update(app, dt) X.update(S.fx, dt) end

local function done(app)
    local run = app.data.run
    run.reward = nil
    R.afterNode(run)
    app:save()
    if run.screen == "summary" then app:go("summary")
    elseif run.screen == "cashout" then app:go("cashout")
    else app:go("map") end
end

function S.draw(app)
    local run = app.data.run
    local rw = run.reward
    B.draw(app, "reward", .3)
    U.runBar(app)
    if not rw then return end
    local k = math.min(1, (app.t - S.t0) / .5)
    local title = rw.kind == "treasure" and "Un cofre olvidado" or rw.kind == "boss" and "El guardián ha caído" or "Victoria"
    T.shadowText(title, 0, 76 - (1 - k) * 20, "display", 44, T.gold, T.W, "center", k)
    local fichas = math.floor(rw.fichas * math.min(1, (app.t - S.t0) / .8))
    T.icon("chip", T.W/2 - 64, 148, 12, T.gold)
    T.text("+" .. fichas .. " fichas", T.W/2 - 46, 136, "bold", 22, T.gold)
    local y = 190
    -- reliquias
    if rw.relics and #rw.relics > 0 then
        if rw.relicTaken then
            local r = K.relicById[rw.relicTaken]
            T.relicIcon(r.icon, T.W/2 - 140, y + 30, 24, nil, r.id)
            T.text("Has elegido: " .. r.name, T.W/2 - 104, y + 18, "ui", 18, T.gold)
        else
            T.text("Elige una reliquia", 0, y - 6, "ui", 16, T.muted, T.W, "center")
            local n = #rw.relics
            for i, id in ipairs(rw.relics) do
                local r = K.relicById[id]
                local x = T.W/2 + (i - (n + 1) / 2) * 290 - 130
                local over = T.inside(x, y + 20, 260, 84, app.mx, app.my)
                T.panel(x, y + 20, 260, 84, {r=12, fill=over and {.20,.14,.22} or {.09,.07,.12}, border=over and T.gold or T.goldDk})
                T.relicIcon(r.icon, x + 40, y + 62, 24, nil, r.id)
                T.text(r.name, x + 74, y + 30, "ui", 17, T.gold, 176)
                T.text(r.text, x + 74, y + 52, "body", 13, T.paper, 178)
                T.hit(app, x, y + 20, 260, 84, function()
                    R.addRelic(run, id)
                    rw.relicTaken = id
                    X.burst(S.fx, x + 40, y + 62, T.gold, 30, 220, .8, 6)
                    app:play("rare")
                    app:save()
                end)
            end
        end
        y = y + 130
    end
    -- cartas
    if rw.cards and #rw.cards > 0 then
        if rw.cardTaken then
            local c = rw.cards[rw.cardTaken]
            T.text("Añadida a tu mazo", 0, y + 4, "ui", 16, T.muted, T.W, "center")
            V.card(c.id, c.up, T.W/2, y + 190, 230, {glow=T.gold})
        elseif rw.cardSkipped then
            T.text("Has dejado pasar las cartas.", 0, y + 120, "ui", 18, T.muted, T.W, "center")
        else
            T.text("Elige una carta para tu mazo", 0, y + 4, "ui", 16, T.muted, T.W, "center")
            local hovered
            for i, c in ipairs(rw.cards) do
                local x = T.W/2 + (i - 2) * 270
                local appear = math.max(0, math.min(1, (app.t - S.t0 - .15 - i * .1) / .35))
                local cy = y + 190 + (1 - appear) * 60
                local w = 214
                local over = T.inside(x - w/2, cy - w * .7, w, w * 1.4, app.mx, app.my)
                local isNew = not R.owned(app.data, c.id)
                local card = C.byId[c.id]
                V.card(c.id, c.up, x, cy - (over and 10 or 0), w * (over and 1.06 or 1),
                    {alpha=appear, flip=appear * 2 - 1, glow=over and C.rarities[card.rarity].color or nil})
                if isNew and appear >= 1 then
                    -- la cinta se mueve y crece con la carta
                    local ww = w * (over and 1.06 or 1)
                    T.newTag(x, cy - (over and 10 or 0) - ww * .7 - 18)
                end
                if over then hovered = c end
                T.hit(app, x - w/2, cy - w * .7, w, w * 1.4, function()
                    local wasNew = R.addCard(run, app.data, c)
                    rw.cardTaken = i
                    app:play(card.rarity >= 3 and "rare" or "confirm")
                    X.burst(S.fx, x, cy, C.suits[card.suit].color, 40, 260, .9, 6)
                    if wasNew then app:notify("Nueva carta en tu álbum: " .. card.name, T.gold) end
                    app:save()
                end)
            end
            if hovered then V.keywordHelp(hovered.id, 1066, y + 60, 200) end
            T.button(app, "rw_skip", "No coger ninguna", T.W/2 - 110, 668, 220, 40, function()
                rw.cardSkipped = true
            end, {style="ghost", size=15})
        end
    end
    local cardsDone = not rw.cards or #rw.cards == 0 or rw.cardTaken or rw.cardSkipped
    local relicsDone = not rw.relics or #rw.relics == 0 or rw.relicTaken
    if cardsDone and relicsDone then
        T.button(app, "rw_go", "Continuar", T.W - 270, 650, 230, 52, function() done(app) end, {style="gold", size=20, pulse=true})
    elseif cardsDone and not relicsDone then
        T.text("Elige una reliquia para continuar", T.W - 420, 666, "ui", 15, T.muted, 380, "right")
    end
    X.draw(S.fx)
end

return S
