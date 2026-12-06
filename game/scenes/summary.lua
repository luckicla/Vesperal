-- Resumen al terminar una expedición.
local T = require("ui.theme")
local V = require("ui.cardview")
local B = require("ui.backdrop")
local X = require("ui.fx")
local U = require("ui.common")
local K = require("data.content")
local C = require("data.cards")
local R = require("logic.run")
local Sv = require("save")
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
        local won = run.result == "win" or run.won
        if won then app.data.wins = (app.data.wins or 0) + 1 end
        -- estadísticas del perfil
        local st = Sv.stats(app.data)
        st.goldTotal = st.goldTotal + (run.gold or 0)
        if won then st.streak = st.streak + 1; st.bestStreak = math.max(st.bestStreak, st.streak)
        else st.losses = st.losses + 1; st.streak = 0 end
        -- con una semilla elegida a mano (se puede repetir una expedición ya conocida) no hay récords
        local fixed = run.seedFixed
        if fixed then st.fixedSeeds = st.fixedSeeds + 1
        else app.data.best = math.max(app.data.best or 0, run.stats.floors + (run.act - 1) * 7) end
        if run.mode == "infinito" and not fixed then
            run.newRecord = (run.act - 3) > (app.data.bestEndless or 0)
            app.data.bestEndless = math.max(app.data.bestEndless or 0, run.act - 3)
        end
        app:save()
        -- Vesperal Online: con sesión, el servidor decide cuánto se acepta de esta expedición
        local okS, Sync = pcall(require, "online.sync")
        if okS and Sync.onRunPaid then pcall(Sync.onRunPaid, app, run) end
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
    if run.seedFixed then T.text("Semilla fijada: esta expedición no cuenta para los récords.", 0, 166, "ui", 14, T.faint, T.W, "center", k) end
    U.seedChip(app, 1256, 18, run, "su_seed")
    local s = run.stats
    local b = run.bankAt or {duels=0, elites=0, bosses=0}
    local rows = {}
    if run.bank then rows[#rows+1] = {"Bote guardado", run.continues or 1, run.bank} end
    rows[#rows+1] = {"Duelos ganados", s.duels - b.duels, (s.duels - b.duels) * 10}
    rows[#rows+1] = {"Élites derrotadas", s.elites - b.elites, (s.elites - b.elites) * 25}
    rows[#rows+1] = {"Guardianes derrotados", s.bosses - b.bosses, (s.bosses - b.bosses) * 60}
    if win and not run.banked then rows[#rows+1] = {"Expedición completada", 1, 120} end
    -- composición vertical: panel de oro, rótulo, cartas nuevas y botón, sin solaparse con 0-8+ cartas
    local RH = 34
    local py = 188
    local ph = 22 + #rows * RH + 6 + 56
    T.panel(340, py, 600, ph, {gold=true})
    for i, r in ipairs(rows) do
        local y = py + 22 + (i - 1) * RH
        T.text(r[1], 370, y, "ui", 19, T.paper)
        T.text(tostring(r[2]), 700, y, "bold", 19, T.paper, 60, "right")
        T.text("+" .. r[3] .. " oro", 780, y, "bold", 19, T.gold, 130, "right")
    end
    local ty = py + 22 + #rows * RH + 4
    T.divider(370, ty, 540, T.goldDk)
    T.text("Total", 370, ty + 12, "display", 26, T.paper)
    if run.difficulty == "Experto" then T.text("(Experto +30%)", 470, ty + 20, "ui", 14, T.muted) end
    local shown = math.floor((run.gold or 0) * math.min(1, (app.t - S.t0) / 1.2))
    T.icon("coin", 790, ty + 30, 12, T.gold)
    T.text(shown .. " oro", 780, ty + 12, "display", 28, T.gold, 130, "right")
    -- cartas descubiertas
    local panelBottom = py + ph + 6                 -- la sombra del panel baja 6 px
    local BTN_Y = 668
    local found = s.found or {}
    if #found > 0 then
        local ly = panelBottom + 14
        T.text("Cartas nuevas para tu álbum", 0, ly, "ui", 17, T.muted, T.W, "center")
        local top = ly + 30                         -- parte alta de las cartas
        local avail = BTN_Y - 14 - top              -- altura libre hasta el botón
        local n = #found
        local rowsN, per, cw
        if n <= 12 then
            rowsN, per = 1, n
            cw = math.min(124, math.floor(avail / 1.4 - 8), math.floor(1180 / n) - 12)
        else
            -- muchas cartas: dos filas solapadas (se ve el nombre y la ilustración de cada una)
            n = math.min(n, 24)
            rowsN, per = 2, math.ceil(n / 2)
            cw = math.min(math.floor(avail / 1.62 / 1.4 - 6), math.floor(1180 / per) - 12)
        end
        local chh = cw * 1.4
        local step = cw + 12
        for i = 1, n do
            local row = rowsN == 1 and 0 or math.floor((i - 1) / per)
            local col = rowsN == 1 and (i - 1) or (i - 1) % per
            local inRow = rowsN == 1 and n or math.min(per, n - row * per)
            V.card(found[i], false, T.W/2 + (col - (inRow - 1) / 2) * step, top + chh / 2 + 4 + row * chh * .62, cw, {})
        end
        if #found > n then
            T.text("+" .. (#found - n) .. " más en tu álbum", 0, BTN_Y - 30, "ui", 15, T.muted, T.W, "center")
        end
    else
        T.text("El oro sirve en el Bazar para comprar sobres (más cartas posibles) y barajas nuevas.", 0, panelBottom + 40, "ui", 17, T.muted, T.W, "center")
    end
    T.button(app, "su_go", "Volver", T.W/2 - 130, BTN_Y, 260, 46, function()
        app.data.run = nil
        app:save()
        app:go("menu")
    end, {style="gold", size=18})
    X.draw(S.fx)
end

return S
