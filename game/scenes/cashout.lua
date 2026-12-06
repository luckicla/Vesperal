-- Tras vencer al último guardián (y tras cada jefe del infinito): retirarse con el oro o seguir.
local T = require("ui.theme")
local B = require("ui.backdrop")
local U = require("ui.common")
local X = require("ui.fx")
local R = require("logic.run")
local g = love.graphics
local S = {}

function S.enter(app) S.t0 = app.t; S.fx = X.new(app) end
function S.update(app, dt)
    X.update(S.fx, dt)
    if false then
        X.burst(S.fx, 300 + love.math.random() * 680, 150 + love.math.random() * 120,
            ({T.gold, {1,.8,.4}})[love.math.random(2)], 18, 200, 1, 5)
    end
end

function S.draw(app)
    local run = app.data.run
    B.draw(app, "summary", .3)
    U.runBar(app)
    local k = math.min(1, (app.t - S.t0) / .5)
    local now = R.goldEarned(run)
    local next = math.floor(now * R.CONTINUE_MULT + .5)
    local first = run.mode ~= "infinito"
    T.shadowText(first and "La última mesa es tuya" or "Jefe vencido", 0, 92 - (1 - k) * 20, "display", 48, T.gold, T.W, "center", k)
    T.text(first and "Puedes retirarte ahora con tu oro, o seguir jugando en el camino infinito."
        or "Cada tramo del infinito acaba en un jefe más duro. ¿Te retiras o sigues?", 0, 156, "ui", 19, T.muted, T.W, "center", k)

    -- dos tarjetas: retirarse / seguir
    local cw, ch, gap = 400, 340, 40
    local x1, y = T.W / 2 - cw - gap / 2, 220
    local x2 = T.W / 2 + gap / 2
    local function card(x, title, gold, lines, col)
        T.panel(x, y, cw, ch, {gold=true, fill={.07,.05,.10}})
        T.text(title, x, y + 22, "display", 28, col, cw, "center")
        T.icon("coin", x + cw / 2 - 70, y + 98, 16, T.gold)
        T.text(gold .. " oro", x + cw / 2 - 48, y + 80, "display", 36, T.gold, 200)
        local ly = y + 136
        for _, l in ipairs(lines) do
            T.text(l, x + 24, ly, "body", 15, T.paper, cw - 48, "center")
            local n, lh = T.lines(l, "body", 15, cw - 48)
            ly = ly + n * lh + 6
        end
    end
    card(x1, "Retirarse", now, {
        "Te llevas este oro ahora mismo.",
        "La expedición cuenta como victoria.",
    }, T.paper)
    card(x2, "Seguir", next, {
        "El oro ganado hasta ahora pasa a valer x" .. tostring(R.CONTINUE_MULT):gsub("%.", ",") .. ".",
        "Entras en el infinito: 2 duelos, una parada y un jefe con efectos al azar.",
        "Si caes, conservas el bote; lo que no ganes, no suma.",
    }, T.gold)
    T.button(app, "co_retire", "Retirarme", x1 + 60, y + ch - 66, cw - 120, 50, function()
        R.retire(run); app:save(); app:play("confirm"); app:go("summary")
    end, {size=19})
    T.button(app, "co_go", "Seguir jugando", x2 + 60, y + ch - 66, cw - 120, 50, function()
        R.continueEndless(run); app:save(); app:play("rare"); app:go("map")
    end, {style="gold", size=19, pulse=true})
    X.draw(S.fx)
end

return S
