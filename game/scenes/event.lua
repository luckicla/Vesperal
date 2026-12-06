-- Encuentros de misterio.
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
    S.fx = X.new(app)
    S.result = app.data.run and app.data.run.stopResult
    S.pick = nil
    S.cardId = nil
end
function S.update(app, dt) X.update(S.fx, dt) end

local function leave(app)
    local run = app.data.run
    run.stopResult = nil
    run.event = nil
    run.betHand = nil
    run.screen = "map"; app:save(); app:go("map")
end

function S.draw(app)
    local run = app.data.run
    local ev = K.eventById[run.event]
    B.draw(app, "event", .3)
    U.runBar(app)
    if not ev then return end
    -- ilustración
    T.color({0,0,0}, .5); g.rectangle("fill", 66, 106, 420, 540, 16, 16)
    local pic = T.image("art/eventos/" .. ev.id .. ".png")
    if pic then
        local iw, ih = pic:getDimensions()
        local sc = math.max(420 / iw, 540 / ih)
        local q = love.graphics.newQuad((iw - 420 / sc) / 2, (ih - 540 / sc) / 2, 420 / sc, 540 / sc, iw, ih)
        T.color({1,1,1})
        love.graphics.draw(pic, q, 60, 96, 0, sc, sc)
    else
        V.art(ev.art, 60, 96, 420, 540, .4)
    end
    T.vgrad(60, 456, 420, 180, {0,0,0}, .8, true)
    T.rrect(60.5, 96.5, 419, 539, 14, T.gold, .6, "line")
    T.shadowText(ev.title, 520, 100, "display", 40, T.gold)
    T.text(ev.text, 522, 160, "body", 19, T.paper, 690)
    if S.pick then
        T.text("Elige una carta:", 522, 250, "ui", 17, T.muted)
        local hovered
        for i, c in ipairs(S.pick) do
            local x = 620 + (i - 1) * 220
            local over = T.inside(x - 95, 400 - 133, 190, 266, app.mx, app.my)
            V.card(c.id, c.up, x, 400 - (over and 8 or 0), 190, {glow=over and T.gold or nil})
            if over then hovered = c end
            T.hit(app, x - 95, 400 - 133, 190, 266, function()
                local isNew = R.addCard(run, app.data, c)
                S.pick = nil
                S.result = "Guardas «" .. C.byId[c.id].name .. "» en tu mazo." .. (isNew and " Es nueva en tu álbum." or "")
                app.data.run.stopResult = S.result
                app:play("confirm"); app:save()
            end)
        end
        return
    end
    if S.result then
        T.panel(520, 260, 700, 120, {fill={.08,.06,.11}, border=T.goldDk})
        T.text(S.result, 544, 284, "body", 19, T.paper, 650)
        if S.cardId then V.card(S.cardId, false, 1110, 520, 160, {}) end
        if run.betHand then
            for i, c in ipairs(run.betHand) do V.poker(c, 580 + (i - 1) * 70, 470, 60) end
        end
        T.button(app, "ev_go", "Seguir camino", 520, 600, 240, 50, function() leave(app) end, {style="gold", size=19})
        X.draw(S.fx)
        return
    end
    local y = 300
    for i, opt in ipairs(ev.options) do
        local enabled = true
        if opt.id == "bet" and run.fichas < 25 then enabled = false end
        if opt.id == "remove" and #run.cards <= 5 then enabled = false end
        T.button(app, "ev_opt" .. i, opt.label, 520, y, 330, 52, enabled and function()
            local txt, sub, cardId = R.resolveEvent(run, app.data, opt.id)
            if sub == "remove" then
                U.openDeck(app, {title="Ofrenda", subtitle="Elige la carta que entregas al altar.", forced=true,
                    cancel=function() end, onPick=function(idx)
                        local name = C.byId[run.cards[idx].id].name
                        R.removeCard(run, idx)
                        S.result = "El altar devora «" .. name .. "». Tu mazo es un poco más ligero."
                        app.data.run.stopResult = S.result
                        app:save()
                    end})
            elseif sub == "pick" then
                S.pick = R.cardChoices(run, app.data, "elite")
            else
                S.result = txt
                app.data.run.stopResult = S.result
                S.cardId = cardId
                X.burst(S.fx, 685, 326, T.gold, 30, 200, .8, 6)
                app:play("confirm")
                app:save()
            end
        end or nil, {size=18})
        if opt.hint ~= "" then T.text(opt.hint, 868, y + 15, "ui", 16, T.muted, 360) end
        y = y + 70
    end
    X.draw(S.fx)
end

return S
