-- Resumen al terminar una expedición.
local T = require("ui.theme")
local V = require("ui.cardview")
local B = require("ui.backdrop")
local X = require("ui.fx")
local K = require("data.content")
local C = require("data.cards")
local R = require("logic.run")
local g = love.graphics
local S = {}

function S.enter(app)
    S.t0 = app.t
    S.fx = X.new(app)
    local run = app.data.run
    if run and not run.paid then
        run.paid = true
        run.gold = R.goldEarned(run)
        app.data.oro = app.data.oro + run.gold
        if run.result == "win" or run.won then app.data.wins = (app.data.wins or 0) + 1 end
        app.data.best = math.max(app.data.best or 0, run.stats.floors + (run.act - 1) * 7)
        if run.mode == "infinito" then
            run.newRecord = (run.act - 3) > (app.data.bestEndless or 0)
            app.data.bestEndless = math.max(app.data.bestEndless or 0, run.act - 3)
        end
        app:save()
    end
end

function S.update(app, dt)
    X.update(S.fx, dt)
    local run = app.data.run
    if false then   -- sin confeti en la victoria
        X.burst(S.fx, 200 + love.math.random() * 880, 120 + love.math.random() * 200,
            ({T.gold, T.red, T.blue, T.green, T.violet})[love.math.random(5)], 30, 260, 1.2, 6)
    end
end

function S.draw(app)
    local run = app.data.run
    B.draw(app, "summary", .3)
    if not run then return end
    local win = run.result == "win" or run.won
    local k = math.min(1, (app.t - S.t0) / .6)
    T.shadowText(win and (run.custom and "Expedición completada" or "La última mesa es tuya") or "Fin de la expedición", 0, 70 - (1 - k) * 20, "display", 52, win and T.gold or T.paper, T.W, "center", k)
    local sub = win and "Has vencido a los tres guardianes." or ("Llegaste al acto " .. run.act .. ": " .. (R.actName(run) or "") .. ".")
    if win and run.custom then sub = "Has completado «" .. (run.custom.name or "") .. "»." end
    if run.mode == "infinito" then
        sub = "Infinito: llegaste al tramo " .. (run.act - 3) .. (run.newRecord and " · ¡Nuevo récord!" or (" · récord " .. (app.data.bestEndless or 0)))
    end
    T.text(sub, 0, 140, "ui", 20, run.newRecord and T.gold or T.muted, T.W, "center", k)
    local s = run.stats
    local b = run.bankAt or {duels=0, elites=0, bosses=0}
    local rows = {}
    if run.bank then rows[#rows+1] = {"Bote guardado (x1,2 por seguir)", run.continues or 1, run.bank} end
    rows[#rows+1] = {"Duelos ganados", s.duels - b.duels, (s.duels - b.duels) * 10}
    rows[#rows+1] = {"Élites derrotadas", s.elites - b.elites, (s.elites - b.elites) * 25}
    rows[#rows+1] = {"Guardianes derrotados", s.bosses - b.bosses, (s.bosses - b.bosses) * 60}
    if win and not run.banked then rows[#rows+1] = {"Expedición completada", 1, 120} end
    T.panel(340, 196, 600, 60 + #rows * 40 + 70, {gold=true})
    for i, r in ipairs(rows) do
        local y = 220 + (i - 1) * 40
        T.text(r[1], 370, y, "ui", 19, T.paper)
        T.text(tostring(r[2]), 700, y, "bold", 19, T.paper, 60, "right")
        T.text("+" .. r[3] .. " oro", 780, y, "bold", 19, T.gold, 130, "right")
    end
    local ty = 220 + #rows * 40 + 10
    T.divider(370, ty, 540, T.goldDk)
    T.text("Total", 370, ty + 16, "display", 26, T.paper)
    if run.difficulty == "Experto" then T.text("(Experto +30%)", 470, ty + 24, "ui", 14, T.muted) end
    local shown = math.floor((run.gold or 0) * math.min(1, (app.t - S.t0) / 1.2))
    T.icon("coin", 790, ty + 34, 12, T.gold)
    T.text(shown .. " oro", 780, ty + 16, "display", 28, T.gold, 130, "right")
    -- cartas descubiertas
    local found = s.found or {}
    if #found > 0 then
        T.text("Cartas nuevas para tu álbum", 0, 470, "ui", 17, T.muted, T.W, "center")
        local n = math.min(#found, 7)
        for i = 1, n do
            V.card(found[i], false, T.W/2 + (i - (n + 1) / 2) * 120, 590, 110, {})
        end
    else
        T.text("El oro sirve en el Bazar para comprar sobres (más cartas posibles) y barajas nuevas.", 0, 500, "ui", 17, T.muted, T.W, "center")
    end
    T.button(app, "su_go", "Volver", T.W/2 - 130, 664, 260, 46, function()
        app.data.run = nil
        app:save()
        app:go("menu")
    end, {style="gold", size=18})
    X.draw(S.fx)
end

return S
