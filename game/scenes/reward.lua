-- Botín tras un duelo o un cofre.
local T = require("ui.theme")
local V = require("ui.cardview")
local B = require("ui.backdrop")
local U = require("ui.common")
local X = require("ui.fx")
local CP = require("ui.cardpick")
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
            local rar = K.relicRar(r)
            T.relicIcon(r.icon, T.W/2 - 140, y + 30, 24, nil, r.id)
            T.text("Has elegido: " .. r.name, T.W/2 - 104, y + 18, "ui", 18, rar.key == "common" and T.gold or rar.color)
        else
            T.text("Elige una reliquia", 0, y - 6, "ui", 16, T.muted, T.W, "center")
            local n = #rw.relics
            for i, id in ipairs(rw.relics) do
                local r = K.relicById[id]
                local rar = K.relicRar(r)
                local special = rar.key ~= "common"
                local x = T.W/2 + (i - (n + 1) / 2) * 320 - 150
                local over = T.inside(x, y + 20, 300, 92, app.mx, app.my)
                T.panel(x, y + 20, 300, 92, {r=12, fill=over and {.20,.14,.22} or {.09,.07,.12},
                    border=over and T.gold or (special and rar.color or T.goldDk)})
                if rar.key == "legendary" then T.glow(x + 150, y + 66, 170, rar.color, .08 + .04 * math.sin(app.t * 2.4)) end
                T.relicIcon(r.icon, x + 40, y + 66, 24, nil, r.id)
                T.text(r.name, x + 74, y + 27, "ui", 17, special and rar.color or T.gold, 216)
                T.text(rar.name, x + 74, y + 47, "ui", 12, rar.color, 216)
                T.text(r.text, x + 74, y + 63, "body", 13, T.paper, 216)
                T.hit(app, x, y + 20, 300, 92, function()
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
    -- cartas (la animación de elegir carta es compartida con los sucesos: ui/cardpick.lua)
    if rw.cards and #rw.cards > 0 then
        CP.draw(app, S, {cards=rw.cards, y=y, taken=rw.cardTaken, skipped=rw.cardSkipped, fx=S.fx,
            helpX=1066, helpY=y + 60,
            take=function(i, c)
                local wasNew = R.addCard(run, app.data, c)
                rw.cardTaken = i
                return wasNew
            end,
            skip=function() rw.cardSkipped = true end})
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
