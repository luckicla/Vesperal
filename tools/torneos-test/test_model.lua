-- Pruebas de online/tourney_model.lua y online/tourney_layout.lua (Lua puro, sin LÖVE).
-- Uso (desde la raíz del repositorio):  texlua tools/torneos-test/test_model.lua       (o luajit / lua5.1)
-- Usa los cuadros de tools/torneos-test/fixtures (los genera gen_fixtures.mts con el motor del servidor).
package.path = "game/?.lua;" .. package.path
local J = require("online.json")
local Model = require("online.tourney_model")
local Lay = require("online.tourney_layout")

local fails, count = 0, 0
local function ok(cond, msg)
    count = count + 1
    if not cond then fails = fails + 1; print("FALLA: " .. msg) end
end
local function eq(a, b, msg) ok(a == b, msg .. " (esperado " .. tostring(b) .. ", obtenido " .. tostring(a) .. ")") end

local function readAll(path)
    local f = assert(io.open(path, "rb")); local s = f:read("*a"); f:close(); return s
end

local formats = {"single_elim", "double_elim", "round_robin", "swiss", "groups_then_elim"}
local sizes = {6, 8, 11, 32}
local stagesOf = {single_elim = {{"main"}}, double_elim = {{"w", "l", "f"}}, groups_then_elim = {{"ko"}}}

local function countMatches(b, set)
    local n = 0
    for _, r in ipairs(b.rounds) do if set[r.stage] then n = n + #r.matches end end
    return n
end

for _, f in ipairs(formats) do
    for _, n in ipairs(sizes) do
        local path = string.format("tools/torneos-test/fixtures/%s_%d.json", f, n)
        local fh = io.open(path, "rb")
        if fh then fh:close() end
        local fx = fh and J.decode(readAll(path)) or {timeline = {}, players = {}}
        local tl = fx.timeline
        if not fh then goto continue end
        ok(#tl >= 2, f .. n .. ": al menos dos instantáneas")
        for si, b in ipairs(tl) do
            local tag = string.format("%s n=%d #%d", f, n, si)
            -- diseño
            for _, stages in ipairs(stagesOf[f] or {}) do
                local set = {}
                for _, s in ipairs(stages) do set[s] = true end
                local lay = Lay.bracket(b, stages)
                local cnt = 0
                for _ in pairs(lay.nodes) do cnt = cnt + 1 end
                eq(cnt, countMatches(b, set), tag .. ": un nodo por partida")
                local ids = {}
                for _, id in ipairs(lay.order) do ids[#ids + 1] = lay.nodes[id] end
                local overlap = false
                for i = 1, #ids do
                    for j = i + 1, #ids do
                        if Lay.overlap(ids[i], ids[j]) then overlap = true; print("  solape: " .. ids[i].id .. " y " .. ids[j].id) end
                    end
                end
                ok(not overlap, tag .. ": ningún nodo se solapa")
                for _, e in ipairs(lay.edges) do
                    ok(lay.nodes[e.from] and lay.nodes[e.to], tag .. ": línea con extremos válidos " .. e.key)
                    local p1, pn = e.pts[1], e.pts[#e.pts]
                    local fr, to = lay.nodes[e.from], lay.nodes[e.to]
                    ok(math.abs(p1[1] - (fr.x + fr.w)) < .01 and p1[2] >= fr.y and p1[2] <= fr.y + fr.h, tag .. ": línea sale del nodo " .. e.key)
                    ok(math.abs(pn[1] - to.x) < .01 and pn[2] >= to.y and pn[2] <= to.y + to.h, tag .. ": línea llega al nodo " .. e.key)
                    for k = 2, #e.pts do
                        ok(e.pts[k][1] >= e.pts[k - 1][1] - .01, tag .. ": la línea no vuelve atrás " .. e.key)
                    end
                end
                ok(lay.w > 0 and lay.h > 0, tag .. ": lienzo con tamaño")
                for _, nd in pairs(lay.nodes) do
                    ok(nd.x >= 0 and nd.y >= 0 and nd.x + nd.w <= lay.w and nd.y + nd.h <= lay.h, tag .. ": nodo dentro del lienzo " .. nd.id)
                end
                local fitz = Lay.fit(lay, 1232, 520)
                ok(fitz > 0, tag .. ": zoom de encaje")
            end
            -- modelo
            local idx = Model.index(b)
            for _, r in ipairs(b.rounds) do
                local lbl = Model.roundLabel(b, r)
                ok(type(lbl) == "string" and lbl ~= "", tag .. ": nombre de ronda " .. tostring(r.id))
            end
            for _, uid in ipairs(fx.players) do
                local st = Model.playerState(b, uid)
                ok(({champion = 1, playing = 1, waiting = 1, out = 1, idle = 1})[st] ~= nil, tag .. ": estado válido " .. tostring(st))
                local path = Model.pathOf(b, uid)
                for mid in pairs(path.matches) do ok(idx[mid], tag .. ": camino con partida existente") end
            end
            local ts = Model.tables(b)
            if f == "round_robin" or f == "swiss" then eq(#ts, 1, tag .. ": una tabla") end
            if f == "groups_then_elim" then ok(#ts >= 2, tag .. ": varios grupos") end
        end
        -- diferencias entre instantáneas consecutivas
        for si = 2, #tl do
            local ev = Model.diff(tl[si - 1], tl[si])
            local tag = string.format("%s n=%d diff %d->%d", f, n, si - 1, si)
            local seenDone = {}
            for _, e in ipairs(ev) do
                if e.kind == "done" then
                    ok(not seenDone[e.id], tag .. ": 'done' repetido " .. e.id)
                    seenDone[e.id] = true
                    ok(e.winner ~= nil, tag .. ": 'done' con ganador")
                end
            end
            -- cada partida que pasó a terminada tiene su 'done'
            local oidx, nidx = Model.index(tl[si - 1]), Model.index(tl[si])
            for id, e in pairs(nidx) do
                local o = oidx[id]
                if o and not Model.finished(o.m) and (e.m.status == "done" or e.m.status == "bye") and e.m.winner then
                    ok(seenDone[id], tag .. ": falta 'done' de " .. id)
                end
            end
        end
        do
        local last = tl[#tl]
        ok(last.champion ~= nil, string.format("%s n=%d: acaba con campeón", f, n))
        if last.champion then
            eq(Model.playerState(last, last.champion), "champion", f .. n .. ": estado del campeón")
            for _, uid in ipairs(fx.players) do
                if uid ~= last.champion then eq(Model.playerState(last, uid), "out", f .. n .. ": los demás quedan fuera") end
            end
            local pays = Model.payout(last.placements, "podium", 1000)
            local sum = 0
            for _, p in ipairs(pays) do sum = sum + p.gold end
            eq(sum, 1000, f .. n .. ": el reparto del podio suma el bote")
            local win = Model.payout(last.placements, "winner", 777)
            eq(#win, 1, f .. n .. ": un solo premiado")
            eq(win[1].gold, 777, f .. n .. ": todo el bote al campeón")
        end
        end
        ::continue::
    end
end

-- Estimaciones
for _, f in ipairs(formats) do
    for n = 4, 32 do
        local e = Model.estimate(f, n)
        ok(e.rounds >= 1 and e.matches >= 1, string.format("estimate %s %d", f, n))
    end
end
eq(Model.estimate("single_elim", 8).matches, 7, "estimación: 8 jugadores, 7 partidas")
eq(Model.estimate("round_robin", 8).matches, 28, "estimación: liguilla de 8, 28 partidas")
eq(Model.estimate("double_elim", 8).rounds, 9, "estimación: doble eliminación de 8, 9 rondas (con revancha)")

-- Tiempos
local t0 = Model.parseTime("1970-01-02T00:00:00.000Z")
eq(t0, 86400, "parseTime: un día")
eq(Model.parseTime("2030-01-01T00:03:00Z") - Model.parseTime("2030-01-01T00:00:00Z"), 180, "parseTime: tres minutos")
eq(Model.parseTime("nada"), nil, "parseTime: texto raro")

print(string.format("Pruebas de modelo y diseño: %d comprobaciones, %d fallos", count, fails))
os.exit(fails == 0 and 0 or 1)
