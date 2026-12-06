-- Graba las órdenes de dibujo del combate OFFLINE en varios fotogramas (mismo azar, mismas acciones) para comparar
-- dos versiones del juego: GAME=<juego A> texlua t_offline_rec.lua outA ; GAME=<juego B> ... outB ; diff.
dofile("./lovestub.lua")
dofile("./rec.lua")
math.randomseed(7)
local app = dofile("./appstub.lua")
REC.patch()
local K = require("data.content")
local R = require("logic.run")
local F = require("logic.fight")
local Combat = require("scenes.combat")
local out = arg[1] or "off"
local run = R.new(app.data, "starter", "Normal", "clasica", nil, "seed1", false)
local eid
local ids = {}
for id, e in pairs(K.enemyById) do if (e.act or 1) == 1 and e.kind == "duel" then ids[#ids + 1] = id end end
table.sort(ids); eid = ids[1]
R.startFight(run, {enemy = eid, type = "duel", col = 1, row = 1})
app.data.run = run
Combat.enter(app)
local f = run.fight
local SHOTS = {[5] = true, [60] = true, [240] = true, [600] = true, [1200] = true, [2400] = true}
local frames = 0
local fh = io.open(out .. ".log", "w")
while frames < 2500 and not f.outcome do
    frames = frames + 1
    app.t = frames / 60; CLOCK = app.t; app.dt = 1/60
    app.mx, app.my = 640, 600
    Combat.update(app, 1/60)
    REC.reset(); app.hits = {}
    Combat.draw(app)
    if SHOTS[frames] then
        fh:write("== frame " .. frames .. "\n")
        for _, e in ipairs(REC.log) do
            local parts = {}
            for k, v in pairs(e) do
                if type(v) == "function" then v = "fn"
                elseif type(v) == "table" then local t = {} for i, x in ipairs(v) do t[i] = string.format("%.3f", x) end v = "[" .. table.concat(t, ",") .. "]"
                elseif type(v) == "number" then v = string.format("%.3f", v) end
                parts[#parts + 1] = k .. "=" .. tostring(v)
            end
            table.sort(parts)
            fh:write(table.concat(parts, " "), "\n")
        end
    end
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
fh:close()
print("frames " .. frames .. " outcome " .. tostring(f.outcome))
