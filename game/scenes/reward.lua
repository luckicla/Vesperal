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
    S.anim = {}          -- estado suave de cada carta (elevación, inclinación, escala)
    S.picked = nil       -- carta elegida: vuela al centro
    S.skipT = nil
end

local function easeOutBack(k) local c = 1.7; k = k - 1; return 1 + k * k * ((c + 1) * k + c) end
local function easeOut(k) return 1 - (1 - k) ^ 3 end
local function lerp(a, b, k) return a + (b - a) * k end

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
        local baseY = y + 190
        local dt = math.min(.05, app.dt or .016)
        if rw.cardTaken and not S.picked then
            -- al volver a la escena con la carta ya cogida: directamente en el centro
            S.picked = {i=rw.cardTaken, t=-99, x=T.W/2, y=baseY}
        end
        if S.picked then
            local P = S.picked
            local c = rw.cards[P.i]
            local k = math.min(1, (app.t - P.t) / .55)
            local e = easeOutBack(k)
            -- las demás caen y se apagan
            for i, oc in ipairs(rw.cards) do
                if i ~= P.i and app.t - P.t < .7 then
                    local fk = math.min(1, (app.t - P.t) / .6)
                    local ox = T.W/2 + (i - 2) * 270
                    V.card(oc.id, oc.up, ox + (i < P.i and -1 or 1) * fk * 80, baseY + fk * fk * 260, 214 * (1 - fk * .25),
                        {alpha=1 - fk, rot=(i < P.i and -1 or 1) * fk * .5})
                end
            end
            local cx, cy = lerp(P.x, T.W/2, e), lerp(P.y, baseY, e)
            local w = lerp(214, 230, e) * (1 + .12 * math.sin(math.min(1, k) * math.pi))
            local rot = (1 - k) * .25 * (P.x < T.W/2 and -1 or P.x > T.W/2 and 1 or 0)
            if k >= 1 then
                -- respira suavemente una vez colocada
                cy = cy + math.sin(app.t * 1.6) * 3
                T.text("Añadida a tu mazo", 0, y + 4, "ui", 16, T.muted, T.W, "center")
            end
            V.card(c.id, c.up, cx, cy, w, {glow=T.gold, glowPulse=.7 + .3 * math.sin(app.t * 3), rot=rot})
        elseif rw.cardSkipped then
            local fk = S.skipT and math.min(1, (app.t - S.skipT) / .6) or 1
            if fk < 1 then
                for i, oc in ipairs(rw.cards) do
                    local ox = T.W/2 + (i - 2) * 270
                    V.card(oc.id, oc.up, ox, baseY + fk * fk * 300, 214, {alpha=1 - fk, rot=(i - 2) * fk * .3})
                end
            end
            T.text("Has dejado pasar las cartas.", 0, y + 120, "ui", 18, T.muted, T.W, "center", fk)
        else
            T.text("Elige una carta para tu mazo", 0, y + 4, "ui", 16, T.muted, T.W, "center")
            local hovered
            for i, c in ipairs(rw.cards) do
                local tx = T.W/2 + (i - 2) * 270
                local an = S.anim[i] or {h=0, rot=0, tilt=0}
                S.anim[i] = an
                -- reparto: salen del mazo del centro en abanico, giran y se dan la vuelta
                local ak = math.max(0, math.min(1, (app.t - S.t0 - .2 - i * .14) / .5))
                local e = easeOutBack(ak)
                local x = lerp(T.W/2, tx, e)
                local w = 214
                local cyBase = lerp(baseY + 220, baseY, easeOut(ak))
                local over = ak >= 1 and T.inside(tx - w/2, baseY - w * .7, w, w * 1.4, app.mx, app.my)
                local isNew = not R.owned(app.data, c.id)
                local card = C.byId[c.id]
                -- estado suave: elevación e inclinación hacia el ratón
                local kk = math.min(1, dt * 12)
                an.h = lerp(an.h, over and 1 or 0, kk)
                local targetTilt = over and math.max(-1, math.min(1, (app.mx - tx) / (w / 2))) * .06 or 0
                an.tilt = lerp(an.tilt, targetTilt, kk)
                local idle = math.sin(app.t * 1.4 + i * 1.7) * 3 * (1 - an.h)
                local cy = cyBase - an.h * 16 + idle
                local ww = w * (1 + an.h * .07)
                local rot = (1 - ak) * (i - 2) * .6 + an.tilt
                local flip = math.min(1, ak * 1.6) * 2 - 1
                V.card(c.id, c.up, x, cy, ww,
                    {alpha=math.min(1, ak * 2.5), flip=flip, rot=rot,
                     glow=an.h > .05 and C.rarities[card.rarity].color or nil, glowPulse=an.h})
                if ak > .3 and ak < .6 and not an.dealt then
                    an.dealt = true; app:play("slide")
                end
                if isNew and ak >= 1 then
                    T.newTag(x, cy - ww * .7 - 18)
                end
                if over then hovered = c end
                if ak >= 1 then
                    T.hit(app, tx - w/2, baseY - w * .7, w, w * 1.4, function()
                        local wasNew = R.addCard(run, app.data, c)
                        rw.cardTaken = i
                        S.picked = {i=i, t=app.t, x=x, y=cy}
                        app:play(card.rarity >= 3 and "rare" or "confirm")
                        local col = C.suits[card.suit].color
                        X.burst(S.fx, x, cy, col, 46, 280, .9, 6)
                        X.ring(S.fx, T.W/2, baseY, 170, col, .8)
                        X.ring(S.fx, T.W/2, baseY, 120, T.gold, .6)
                        if wasNew then app:notify("Nueva carta en tu álbum: " .. card.name, T.gold) end
                        app:save()
                    end)
                end
            end
            if hovered then V.keywordHelp(hovered.id, 1066, y + 60, 200) end
            T.button(app, "rw_skip", "No coger ninguna", T.W/2 - 110, 668, 220, 40, function()
                rw.cardSkipped = true
                S.skipT = app.t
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
