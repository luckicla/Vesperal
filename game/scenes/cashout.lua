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
    local first = R.firstContinue(run)
    local next = R.bankIfContinue(run)
    local normal = run.mode ~= "infinito"
    T.shadowText(normal and first and "La última mesa es tuya" or "Jefe vencido", 0, 92 - (1 - k) * 20, "display", 48, T.gold, T.W, "center", k)
    T.text(normal and first and "Puedes retirarte ahora con tu oro, o seguir jugando en el camino infinito."
        or "Cada tramo del infinito acaba en un jefe más duro. ¿Te retiras o sigues?", 0, 156, "ui", 19, T.muted, T.W, "center", k)

    -- dos tarjetas: retirarse / seguir
    local cw, ch, gap = 400, 360, 40
    local x1, y = T.W / 2 - cw - gap / 2, 215
    local x2 = T.W / 2 + gap / 2
    local function card(x, title, gold, lines, col)
        T.panel(x, y, cw, ch, {gold=true, fill={.07,.05,.10}})
        T.text(title, x, y + 20, "display", 28, col, cw, "center")
        T.icon("coin", x + cw / 2 - 70, y + 94, 16, T.gold)
        T.text(gold .. " oro", x + cw / 2 - 48, y + 76, "display", 36, T.gold, 200)
        local ly = y + 126
        for _, l in ipairs(lines) do
            T.text(l, x + 24, ly, "body", 15, T.paper, cw - 48, "center")
            local n, lh = T.lines(l, "body", 15, cw - 48)
            ly = ly + n * lh + 6
        end
    end
    card(x1, "Retirarse", now, {
        "Cobras este oro ahora mismo.",
        "La expedición cuenta como victoria y termina aquí.",
    }, T.paper)
    local mult = tostring(R.CONTINUE_MULT):gsub("%.", ",")
    if first then
        card(x2, "Seguir", next, {
            "Tu oro de ahora se guarda como bote con un único bonus de x" .. mult .. ".",
            "A partir de ahí, sin multiplicador: el oro que ganes se suma tal cual.",
            "Si caes, conservas el bote. Cada jefe te volverá a dejar elegir.",
        }, T.gold)
    else
        card(x2, "Seguir", next, {
            "Conservas tu bote de " .. now .. " oro, sin multiplicador.",
            "El oro que ganes a partir de ahora se suma tal cual.",
            "Si caes, conservas el bote. Cada jefe te volverá a dejar elegir.",
        }, T.gold)
    end
    T.button(app, "co_retire", "Retirarme", x1 + 60, y + ch - 62, cw - 120, 50, function()
        R.retire(run); app:save(); app:play("confirm"); app:go("summary")
    end, {size=19})
    T.button(app, "co_go", "Seguir jugando", x2 + 60, y + ch - 62, cw - 120, 50, function()
        R.continueEndless(run); app:save(); app:play("rare"); app:go("map")
    end, {style="gold", size=19, pulse=true})
    X.draw(S.fx)
end

return S
