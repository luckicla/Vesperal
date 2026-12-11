-- Velocidad de batalla offline: un duelo completo a x1 y a x3 (menos fotogramas, mismo desenlace posible), el ciclo del
-- botón, que app.t/app.dt se restauren y que en línea (conductor D) el multiplicador sea 1 y no salga el botón.
-- Uso: texlua t_velocidad.lua
dofile("./lovestub.lua")
dofile("./rec.lua")
local app = dofile("./appstub.lua")
REC.patch()
local K = require("data.content")
local R = require("logic.run")
local F = require("logic.fight")
local Combat = require("scenes.combat")
local function duel(speed)
    math.randomseed(7)
    local run = R.new(app.data, "starter", "Normal", "clasica", nil, "seed1", false)
    local ids = {}
    for id, e in pairs(K.enemyById) do if (e.act or 1) == 1 and e.kind == "duel" then ids[#ids + 1] = id end end
    table.sort(ids)
    R.startFight(run, {enemy = ids[1], type = "duel", col = 1, row = 1})
    app.data.run = run
    app.data.options.battleSpeed = speed
    app.t = 0
    Combat.enter(app)
    local f, frames, button = run.fight, 0, false
    while frames < 12000 and not f.outcome do
        frames = frames + 1
        app.t = frames / 60; CLOCK = app.t; app.dt = 1/60
        app.mx, app.my = 640, 600
        Combat.update(app, 1/60)
        assert(math.abs(app.t - frames / 60) < 1e-9 and app.dt == 1/60, "app.t/app.dt no restaurados")
        REC.reset(); app.hits = {}
        Combat.draw(app)
        for _, e in ipairs(REC.log) do if e.op == "text" and e.s == "x" .. (speed == 1.5 and "1.5" or tostring(speed)) then button = true end end
        if not Combat._busy() and f.active == "p" and not f.outcome then
            local played = false
            for hi = #f.p.hand, 1, -1 do
                local tg = F.targets(f, f.p, hi)
                if #tg > 0 and F.costOf(f, f.p, f.p.hand[hi]) <= f.p.mana then
                    local t = tg[1]
                    if Combat._play(hi, (not t.none) and t or nil) then played = true; break end
                end
            end
            if not played then
                if not f.p.poker.used and #f.p.poker.hand > 0 then Combat._run(function() F.pokerPlay(f, f.p) end)
                else Combat._run(function() F.endTurn(f) end) end
            end
        end
    end
    return frames, f.outcome, button
end
local f1, o1, b1 = duel(1)
local f3, o3, b3 = duel(3)
local f2, o2 = duel(2)
print("x1", f1, o1, b1, "x2", f2, o2, "x3", f3, o3, b3)
assert(o1 and o2 and o3, "algún duelo no terminó")
assert(f3 < f1 * .6 and f2 < f1 * .8, "no se acelera")
assert(b1 and b3, "falta el botón")
-- en línea: sin botón y multiplicador 1
app.mode = "online"
local f4, o4, b4 = duel(3)
app.mode = nil
print("online-mode", f4, o4, b4)
assert(not b4 and math.abs(f4 - f1) <= 2, "el modo online no debe acelerar ni mostrar el botón")
print("OK t_velocidad")
