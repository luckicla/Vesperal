-- Pruebas de las reglas y las 120 cartas nuevas («Propuesta cartas nuevas»), en el motor del juego (sin interfaz):
--   mano máxima (x2 acumulados, +1, +2, al morir), Coloso (mínimo 4), Sanguinario, Formación (3 Refuerzos), Atesorar en vivo,
--   Templado, Tahúr, Bote, Apuesta, Apostar fichas (sin fichas no hace nada), Desborde / Penuria, artefactos de póker,
--   Seducir + Enamorada + Desdén del Jester (eventos para la pantalla), «Al matar», efectos nuevos de turno y de hechizo,
--   y duelos bot contra bot con mazos de cartas nuevas (sin errores, estado sano).
-- Uso (desde tools/integra-test):  texlua t_cartas_nuevas.lua [duelos_por_mazo=12]
--   (GAME=<carpeta game/> para otro checkout)
local ROOT = (os.getenv("GAME") or "../../game"):gsub("/*$", "") .. "/"
package.path = ROOT .. "?.lua;" .. package.path
local C = require("data.cards")
local P = require("data.poker")
local K = require("data.content")
local F = require("logic.fight")

local NDUELS = tonumber(arg and arg[1] or "") or 12
math.randomseed(20261211)

-- Eventos de la interfaz (para comprobar los avisos del Jester) -----------------------------------------------------------
local events = {}
F.setEnv({emit = function(kind, d) events[#events + 1] = {kind = kind, d = d} end, wait = function() end})
local function evCount(kind)
    local n = 0
    for _, e in ipairs(events) do if e.kind == kind then n = n + 1 end end
    return n
end
local function lastEv(kind)
    for i = #events, 1, -1 do if events[i].kind == kind then return events[i].d end end
end

local nchecks = 0
local function check(c, m) nchecks = nchecks + 1; if not c then error("FALLA: " .. m, 2) end end
-- Cada bloque se ejecuta aparte: un fallo se anota y se sigue con el siguiente (se ven todos de una vez).
local failures = {}
local function section(name, fn)
    local ok, err = xpcall(fn, function(e) return tostring(e) .. "\n" .. debug.traceback("", 2):gsub("\n%s+%[C%].*", "") end)
    if not ok then failures[#failures + 1] = name .. ": " .. tostring(err):match("^[^\n]*") end
end

-- Fixtures (como t_refuerzos.lua) ------------------------------------------------------------------------------------------
local function side(key)
    return {key=key, hp=30, max=30, shield=0, mana=20, cap=20, turns=1, deck={}, hand={}, discard={}, lanes={}, artifacts={},
        poker={deck=P.baseDeck(), hand={}, discard={}, swapsLeft=0, used=false, bonus=0, played=0},
        mods=F.playerMods({deck="none", relics={}}), rule={}, spellsThisTurn=0, playsThisTurn=0, capBonus=0, rs={}}
end
local function fight(withRun)
    math.randomseed(7)
    local f = {uid=100, round=1, active="p", noUndo=true, deaths=0, difficulty="Normal"}
    f.p, f.e = side("p"), side("e")
    for i = 1, 30 do f.p.deck[i] = {uid=i, id="s1_1", up=false}; f.e.deck[i] = {uid=50 + i, id="s2_1", up=false} end
    if withRun then F.bindRun(f, withRun) end
    return f
end
local uidc = 1000
local function give(f, s, id, up)
    uidc = uidc + 1
    s.hand[#s.hand + 1] = {uid=uidc, id=id, up=up or false}
    return #s.hand
end
local function play(f, s, id, target, up)
    local hi = give(f, s, id, up)
    s.mana = 50
    local ok, why = F.play(f, s, hi, target)
    check(ok, "no se pudo jugar " .. id .. ": " .. tostring(why))
end
local function unit(f, s, id, lane) play(f, s, id, {lane=lane}); local u = s.lanes[lane]; u.sick = false; return u end
local function behindOf(f, s, id, lane) play(f, s, id, {side=s.key, lane=lane}) end
local function artifact(f, s, id) play(f, s, id, nil) end
local function fill(s, n) s.hand = {}; for i = 1, n do uidc = uidc + 1; s.hand[i] = {uid=uidc, id="s1_1", up=false} end end

-- Bazas de póker fijas
local HANDS = {
    high = {{r=2,s=1},{r=5,s=2},{r=7,s=3},{r=9,s=4},{r=12,s=1}},
    pair = {{r=10,s=1},{r=10,s=2},{r=2,s=3},{r=5,s=4},{r=7,s=1}},
    twopair = {{r=10,s=1},{r=10,s=2},{r=5,s=3},{r=5,s=4},{r=7,s=1}},
    three = {{r=10,s=1},{r=10,s=2},{r=10,s=3},{r=5,s=4},{r=7,s=1}},
    straight = {{r=5,s=1},{r=6,s=2},{r=7,s=3},{r=8,s=4},{r=9,s=1}},
    four = {{r=10,s=1},{r=10,s=2},{r=10,s=3},{r=10,s=4},{r=7,s=1}},
}
local function setHand(s, kind)
    local h = {}
    for i, c in ipairs(HANDS[kind]) do h[i] = {r=c.r, s=c.s} end
    s.poker.hand = h
    s.poker.used = false
    s.poker._sig = nil
end

local function withRandom(v, fn)
    local old = F.random
    F.random = function(a, b)
        if a and b then return math.min(b, math.max(a, a + math.floor(v * (b - a + 1)))) end
        if a then return math.min(a, math.max(1, math.ceil(v * a))) end
        return v
    end
    local ok, err = pcall(fn)
    F.random = old
    if not ok then error(err, 0) end
end

-- Datos: cartas ---------------------------------------------------------------------------------------------------------------
local function isNew(c)
    return (c.suit < 4 and c.index >= 101 and c.index <= 134) or (c.suit == 4 and c.index >= 201 and c.index <= 218) or c.id == "s4_jester"
end

section("datos de las cartas nuevas", function()
    local n, per, off = 0, {0, 0, 0, 0}, 0
    local names = {}
    for _, c in ipairs(C.list) do
        check(not names[c.name], "nombre repetido: " .. c.name); names[c.name] = true
        if isNew(c) then
            n = n + 1; per[c.suit] = per[c.suit] + 1
            if c.offlineOnly then off = off + 1 end
            check(C.byId[c.artOf], c.id .. ": sin ilustración provisional (artOf)")
            check(c.type == "unit" or c.type == "reinforce" or c.text ~= "", c.id .. ": sin texto")
            check(c.flavor and c.flavor ~= "", c.id .. ": sin ambientación")
            check(c.rar and c.rar >= 1 and c.rar <= 4, c.id .. ": rareza")
            for _, t in ipairs(c.terms or {}) do check(C.terms[t], c.id .. ": término desconocido " .. t) end
            for k in pairs(c.kw) do check(C.keywords[k], c.id .. ": palabra clave desconocida " .. k) end
            if c.type == "spell" and c.v then check(c.uv, c.id .. ": falta uv") end
            check(c.text:find("%$") == nil or c.v, c.id .. ": $ sin valor")
            if c.colossus then check(c.cost >= 8 and c.cost <= 10 and c.colossus.min >= 4, c.id .. ": Coloso fuera de rango") end
            for _, b in ipairs(c.bet or {}) do check(P.byKey[b.rank], c.id .. ": baza desconocida " .. b.rank) end
        end
    end
    check(n == 120, "120 cartas nuevas, hay " .. n)
    check(per[1] == 33 and per[2] == 34 and per[3] == 34 and per[4] == 19, "reparto por casa (Eclipse con el Jester)")
    check(off == 16, "16 cartas solo offline, hay " .. off)
    local j = C.byId.s4_jester
    check(j and j.black and j.rar == 3 and j.cost == 3 and j.atk == 1 and j.hp == 1 and j.kw.seduce and j.kw.haste and j.kw.disdain, "Jester")
    check(C.byId.t_hormiga and C.byId.t_hidra and C.byId.t_hidra.kw.bloodthirst, "fichas nuevas")
    -- las BlackCard no entran en los sorteos normales de expedición
    local R = require("logic.run")
    local prof = {collection = {}}
    for _, c in ipairs(C.list) do prof.collection[c.id] = 1 end
    for r = 1, 4 do for _, id in ipairs(R.pool(prof, r, r, true)) do check(not C.byId[id].black, "BlackCard en el sorteo: " .. id) end end
end)

-- 1) Mano máxima --------------------------------------------------------------------------------------------------------------
section("mano máxima", function()
    local f = fight()
    local s = f.p
    check(F.handMax(s) == 7 and F.HAND == 7, "base 7")
    artifact(f, s, "s2_122")                                   -- Mochila de náufrago: +1
    check(F.handMax(s) == 8, "Mochila: 8 (hay " .. F.handMax(s) .. ")")
    unit(f, s, "s2_106", 1)                                    -- Pulpo de los mil bolsillos: +2
    check(F.handMax(s) == 10, "Pulpo: 10")
    artifact(f, s, "s2_124")                                   -- Bolsillo del abismo: x2
    check(F.handMax(s) == 20, "(7+1+2) x2 = 20 (hay " .. F.handMax(s) .. ")")
    F.kill(f, s, 1)                                            -- el Pulpo cae: (7+1) x2
    check(F.handMax(s) == 16, "sin el Pulpo: 16")
    -- los x2 se acumulan sin tope: 7 -> 14 -> 28 -> 56
    for n, want in ipairs({14, 28, 56}) do
        local g = fight()
        for i = 1, n do g.p.artifacts[i] = {uid = 900 + i, id = "s2_124", up = false} end
        check(F.handMax(g.p) == want, n .. " x2 -> " .. want .. " (hay " .. F.handMax(g.p) .. ")")
    end
    -- se roba hasta el máximo y no más
    local g = fight()
    for i = 1, 2 do g.p.artifacts[i] = {uid = 900 + i, id = "s2_124", up = false} end
    local n = 0
    while F.draw(g, g.p, true) do n = n + 1; check(n <= 60, "robo sin fin") end
    check(#g.p.hand == 28 and n == 28, "se roba hasta 28 con dos x2 (robó " .. n .. ")")
    local g1 = fight()
    n = 0
    while F.draw(g1, g1.p, true) do n = n + 1 end
    check(n == 7, "sin nada: 7")
    -- Cangrejo cargado: al morir, mano máxima +1 en el duelo
    local h = fight()
    unit(h, h.p, "s2_105", 2)
    F.kill(h, h.p, 2)
    check(F.handMax(h.p) == 8, "Cangrejo: 8 (hay " .. F.handMax(h.p) .. ")")
    -- Cofre del fondo +2 y Jardín +1 suben el máximo
    local c = fight(); artifact(c, c.p, "s2_123"); check(F.handMax(c.p) == 9, "Cofre: 9")
    local j = fight(); artifact(j, j.p, "s3_125"); check(F.handMax(j.p) == 8, "Jardín: 8")
    -- una criatura Enamorada no da su aura de mano
    local k = fight()
    unit(k, k.p, "s2_106", 1)
    unit(k, k.e, "s4_jester", 1)
    check(k.p.lanes[1].enamored and F.handMax(k.p) == 7, "el Pulpo enamorado no da su aura")
end)

-- 2) Coloso: se abarata y nunca baja de 4 -----------------------------------------------------------------------------------
section("coloso", function()
    local f = fight()
    local s = f.p
    s.hand = {{uid = 1, id = "s2_104", up = false}}
    check(F.costOf(f, s, s.hand[1]) == 10, "Ballena sola: 10")
    for i = 1, 3 do s.hand[#s.hand + 1] = {uid = 10 + i, id = "s1_1", up = false} end
    check(F.costOf(f, s, s.hand[1]) == 7, "Ballena con 3 más: 7")
    for i = 1, 9 do s.hand[#s.hand + 1] = {uid = 20 + i, id = "s1_1", up = false} end
    check(F.costOf(f, s, s.hand[1]) == 4, "Ballena con 12 más: mínimo 4")
    -- Dragón de chatarra (Equipos que llevan tus criaturas)
    local g = fight()
    local d = give(g, g.p, "s1_109")
    check(F.costOf(g, g.p, g.p.hand[d]) == 10, "Dragón: 10")
    local u1 = unit(g, g.p, "s1_1", 1)
    u1.equips = {"s1_122", "s1_123", "s1_124"}
    check(F.costOf(g, g.p, g.p.hand[d]) == 7, "Dragón con 3 equipos: 7")
    u1.equips = {1, 2, 3, 4, 5, 6, 7, 8, 9}
    check(F.costOf(g, g.p, g.p.hand[d]) == 4, "Dragón con 9 equipos: 4")
    -- Titán del foso (muertes del duelo, sin contar fichas)
    local t = give(g, g.p, "s1_110")
    check(F.costOf(g, g.p, g.p.hand[t]) == 9, "Titán: 9")
    g.deaths = 3; check(F.costOf(g, g.p, g.p.hand[t]) == 6, "Titán con 3 muertes: 6")
    g.deaths = 40; check(F.costOf(g, g.p, g.p.hand[t]) == 4, "Titán con 40 muertes: 4")
    -- Croupier sin rostro (bazas jugadas)
    local c = give(g, g.p, "s4_215")
    check(F.costOf(g, g.p, g.p.hand[c]) == 9, "Croupier: 9")
    g.p.poker.played = 2; check(F.costOf(g, g.p, g.p.hand[c]) == 7, "Croupier con 2 bazas: 7")
    g.p.poker.played = 12; check(F.costOf(g, g.p, g.p.hand[c]) == 4, "Croupier con 12 bazas: 4")
    -- Arrecife (Refuerzos) y Ent (criaturas + Refuerzos)
    local h = fight()
    local ar = give(h, h.p, "s2_111"); local ent = give(h, h.p, "s3_116")
    check(F.costOf(h, h.p, h.p.hand[ar]) == 9 and F.costOf(h, h.p, h.p.hand[ent]) == 10, "Arrecife 9 y Ent 10")
    unit(h, h.p, "s3_101", 1); behindOf(h, h.p, "s3_131", 1); unit(h, h.p, "s3_101", 2)
    check(F.costOf(h, h.p, h.p.hand[ent]) == 7, "Ent con 3 aliados (2 criaturas + 1 Refuerzo): 7 (" .. F.costOf(h, h.p, h.p.hand[ent]) .. ")")
    check(F.costOf(h, h.p, h.p.hand[ar]) == 8, "Arrecife con 1 Refuerzo: 8")
    -- se juega por su coste real
    local m = fight()
    m.deaths = 40
    local mm = give(m, m.p, "s1_110"); m.p.mana = 4
    unit(m, m.e, "s1_4", 1)
    local ok = F.play(m, m.p, mm, {lane = 1})
    check(ok and m.p.mana == 0 and m.p.lanes[1] and m.e.lanes[1] == nil, "Titán por 4 de maná destruye la criatura de enfrente")
end)

-- 3) Sanguinario y «Al matar» --------------------------------------------------------------------------------------------------
section("sanguinario", function()
    local f = fight()
    local rata = unit(f, f.p, "s1_101", 1)                     -- 1/1 Sanguinario
    local v = unit(f, f.e, "s1_1", 1); v.atk = 0; v.hp = 1; v.max = 1
    F.attackPhase(f, f.p)
    check(f.e.lanes[1] == nil and rata.kills == 1, "la Rata mata y cuenta una muerte (" .. tostring(rata.kills) .. ")")
    local a, h, m = F.liveStats(f, f.p, rata)
    check(a == 2 and h == 2 and m == 2, "Rata 2/2 tras una muerte (" .. a .. "/" .. h .. ")")
    -- un hechizo no cuenta
    unit(f, f.e, "s1_1", 2)
    play(f, f.p, "s1_5", {side = "e", lane = 2})
    check(f.e.lanes[2] == nil and rata.kills == 1, "las muertes de un hechizo no cuentan")
    -- Baño de sangre: cada muerte cuenta para tus Sanguinarias
    local g = fight()
    local bestia = unit(g, g.p, "s1_104", 1)                   -- Bestia del coliseo 3/4
    unit(g, g.e, "s1_1", 1); unit(g, g.e, "s1_1", 2)
    play(g, g.p, "s1_120", nil)                                -- 3 de daño a cada criatura
    check(g.e.lanes[1] == nil and g.e.lanes[2] == nil, "el baño mata a las enemigas")
    check(bestia.kills == 2 and g.p.lanes[1] == bestia, "la Bestia sobrevive y cuenta 2 muertes (" .. tostring(bestia.kills) .. ")")
    -- defendiendo: el Lobo alfa (Espinas) mata al atacante
    local d = fight()
    local lobo = unit(d, d.p, "s3_109", 1)
    unit(d, d.e, "s1_1", 1)                                    -- Fósforo 2/1
    F.attackPhase(d, d.e)
    check(d.e.lanes[1] == nil and lobo.kills == 1, "el Lobo mata con las Espinas y cuenta la muerte (" .. tostring(lobo.kills) .. ")")
    -- Al matar: Carnicero del foso hace 1 de daño al rival
    local e = fight()
    unit(e, e.p, "s1_103", 1)
    unit(e, e.e, "s3_2", 1)                                    -- Seta de rocío 1/3: muere justo con 3 de daño
    local hp0 = e.e.hp
    F.attackPhase(e, e.p)
    check(e.e.lanes[1] == nil and e.e.hp == hp0 - 1, "Al matar: 1 de daño al rival (" .. (hp0 - e.e.hp) .. ")")
    -- Verdugo carmesí roba 1; Planta carnívora y Pozo curan 2 cada uno
    local r = fight()
    unit(r, r.p, "s1_105", 1)
    unit(r, r.e, "s3_2", 1)
    local hand0 = #r.p.hand
    F.attackPhase(r, r.p)
    check(#r.p.hand == hand0 + 1, "Verdugo roba 1 al matar")
    local pz = fight()
    unit(pz, pz.p, "s3_110", 1)
    artifact(pz, pz.p, "s1_127")
    unit(pz, pz.e, "s3_2", 1).hp = 1
    pz.p.hp = 10
    F.attackPhase(pz, pz.p)
    check(pz.p.hp == 14, "Planta (2) + Pozo (2) curan al matar (" .. pz.p.hp .. ")")
    -- el contador viaja con la carta si vuelve a la mano (Eco)
    local ec = fight()
    local u = unit(ec, ec.p, "s1_101", 1); u.kills = 3; u.kw.echo = true
    F.kill(ec, ec.p, 1)
    check(ec.p.hand[#ec.p.hand] and ec.p.hand[#ec.p.hand].kills == 3, "el contador sigue en la carta que vuelve a la mano")
    -- Aprendiz de verdugo (Refuerzo Sanguinario)
    local ap = fight()
    unit(ap, ap.p, "s1_1", 1); behindOf(ap, ap.p, "s1_130", 1)
    F.kill(ap, ap.p, 1)
    check(ap.p.lanes[1] and ap.p.lanes[1].id == "s1_130" and ap.p.lanes[1].kw.bloodthirst, "el Aprendiz de verdugo sale con Sanguinario")
    -- Titán del foso: la muerte que causa al entrar le cuenta
    local ti = fight()
    unit(ti, ti.e, "s1_4", 1)
    local tt = unit(ti, ti.p, "s1_110", 1)
    check(ti.e.lanes[1] == nil and tt.kills == 1, "Titán: destruye la de enfrente y cuenta la muerte (" .. tostring(tt.kills) .. ")")
end)

-- 4) Formación -----------------------------------------------------------------------------------------------------------------
section("formacion", function()
    local f = fight()
    local s = f.p
    local h = unit(f, s, "s1_115", 1)                          -- Hermandad de la arena: Formación 3
    check(F.formationOf(h) == 3 and F.backupRoom(h) == 3, "Formación 3")
    check(F.costOf(f, s, {uid = 1, id = "s1_25", up = false}, {lane = 1}) == C.cost("s1_25") + C.cost("s1_115"), "cada Refuerzo cuesta lo suyo + la criatura")
    behindOf(f, s, "s1_25", 1); behindOf(f, s, "s1_48", 1); behindOf(f, s, "s1_49", 1)
    check(#F.backupList(h) == 3 and h.backup == h.backups[1] and h.backup.id == "s1_25", "3 Refuerzos, u.backup es el primero")
    local ok = F.canPlay(f, s, give(f, s, "s1_25"), {side = "p", lane = 1})
    check(not ok, "no cabe un cuarto Refuerzo")
    F.kill(f, s, 1)
    local n1 = s.lanes[1]
    check(n1 and n1.id == "s1_25" and #F.backupList(n1) == 2 and n1.backup.id == "s1_48", "sale el primero y los demás siguen detrás")
    F.kill(f, s, 1)
    local n2 = s.lanes[1]
    check(n2.id == "s1_48" and #F.backupList(n2) == 1 and n2.backup.id == "s1_49" and n2.backups == nil, "después sale el segundo")
    F.kill(f, s, 1)
    check(s.lanes[1].id == "s1_49" and not s.lanes[1].backup, "y el tercero")
    -- volver a la mano manda todos los Refuerzos al descarte
    local g = fight()
    unit(g, g.p, "s2_109", 1)                                  -- Muralla de coral: Formación 2
    behindOf(g, g.p, "s2_25", 1); behindOf(g, g.p, "s2_25", 1)
    g.p.discard = {}
    play(g, g.e, "s2_3", {side = "p", lane = 1})               -- Mar de vidrio
    check(g.p.lanes[1] == nil and #g.p.discard == 2, "los dos Refuerzos van al descarte (" .. #g.p.discard .. ")")
    -- Formación por Equipo (Tridente) y por hechizo (Raíces entrelazadas)
    local t = fight()
    local u = unit(t, t.p, "s1_1", 1)
    check(F.formationOf(u) == 1, "sin Formación: 1")
    play(t, t.p, "s2_130", {side = "p", lane = 1})
    check(F.formationOf(u) == 2 and u.atk == 4, "Tridente: Formación 2 y +2/+2")
    local u3 = unit(t, t.p, "s1_2", 2)
    play(t, t.p, "s3_120", {side = "p", lane = 2})
    check(F.formationOf(u3) == 2, "Raíces entrelazadas: Formación 2")
    -- Banco de peces: Gotas como Refuerzos (las que quepan)
    local b = fight()
    local hh = unit(b, b.p, "s1_115", 1)
    play(b, b.p, "s2_119", {side = "p", lane = 1})
    check(#F.backupList(hh) == 3 and hh.backup.id == "t_gota", "Banco de peces: 3 Gotas detrás")
    local mu = unit(b, b.p, "s2_109", 2)
    play(b, b.p, "s2_119", {side = "p", lane = 2})
    check(#F.backupList(mu) == 2, "solo las que caben (Formación 2)")
    unit(b, b.p, "s1_1", 3)
    check(not F.canPlay(b, b.p, give(b, b.p, "s2_119"), {side = "p", lane = 3}), "Banco de peces solo apunta a criaturas con Formación")
    -- Grumete: detrás de una criatura con Formación cuesta 1 en total
    local gm = fight()
    unit(gm, gm.p, "s2_109", 1); unit(gm, gm.p, "s1_1", 2)
    check(F.costOf(gm, gm.p, {uid = 2, id = "s2_133", up = false}, {lane = 1}) == 1, "Grumete con Formación: 1")
    check(F.costOf(gm, gm.p, {uid = 3, id = "s2_133", up = false}, {lane = 2}) == 2, "Grumete sin Formación: lo suyo + la criatura")
    -- Gran Matriarca: dos Brotes detrás de ella
    local m = fight()
    local mat = unit(m, m.p, "s3_104", 1)
    check(#F.backupList(mat) == 2 and mat.backup.id == "t_brote", "la Matriarca crea 2 Brotes detrás de ella")
    -- Reina del hormiguero: una Hormiga por turno hasta llenar la Formación 4
    local q = fight()
    local reina = unit(q, q.p, "s3_102", 1)
    F.startTurn(q, q.p); F.startTurn(q, q.p)
    check(#F.backupList(reina) == 2 and reina.backup.id == "t_hormiga", "la Reina crea una Hormiga por turno (" .. #F.backupList(reina) .. ")")
    for _ = 1, 5 do F.startTurn(q, q.p) end
    check(#F.backupList(reina) == 4, "y se queda en 4 (Formación 4)")
    -- Almirante: su primer Refuerzo sale con +1/+1
    local al = fight()
    unit(al, al.p, "s2_110", 1)
    for _ = 1, 3 do behindOf(al, al.p, "s2_25", 1) end
    F.kill(al, al.p, 1)
    local r1 = al.p.lanes[1]
    check(r1 and r1.atk == 1 and r1.hp == 4, "primer Refuerzo del Almirante +1/+1 (" .. tostring(r1 and r1.atk) .. "/" .. tostring(r1 and r1.hp) .. ")")
    check(#F.backupList(r1) == 2, "y los otros dos siguen detrás")
    -- Arrecife fortaleza: escudo = vida total de tus Refuerzos
    local ar = fight()
    unit(ar, ar.p, "s1_1", 2)
    behindOf(ar, ar.p, "s2_25", 2)
    ar.p.shield = 0
    unit(ar, ar.p, "s2_111", 1)
    check(ar.p.shield == 3, "Arrecife: 3 de escudo por el Refuerzo (" .. ar.p.shield .. ")")
    -- Estampida: los Refuerzos salen delante en los carriles libres y atacan
    local st = fight()
    unit(st, st.p, "s1_115", 1)
    for _ = 1, 3 do behindOf(st, st.p, "s1_133", 1) end        -- 3 Brasas de reserva 2/1
    local hpe = st.e.hp
    play(st, st.p, "s3_121", nil)
    local out = 0
    for l = 1, F.LANES do if st.p.lanes[l] then out = out + 1 end end
    check(out == 4 and #F.backupList(st.p.lanes[1]) == 0, "los 3 Refuerzos salen a los carriles libres (" .. out .. ")")
    check(st.e.hp == hpe - 6, "y atacan (3 x 2 de daño: " .. (hpe - st.e.hp) .. ")")
    -- Cachorro leal: ocupa el carril con +2/+0
    local c = fight()
    unit(c, c.p, "s1_1", 1); behindOf(c, c.p, "s3_134", 1)
    F.kill(c, c.p, 1)
    check(c.p.lanes[1] and c.p.lanes[1].atk == 3 and c.p.lanes[1].hp == 2, "Cachorro leal sale con +2/+0")
    -- Lluvia de semillas: un Brote detrás de cada criatura
    local ll = fight()
    unit(ll, ll.p, "s1_1", 1); unit(ll, ll.p, "s1_2", 2)
    play(ll, ll.p, "s3_123", nil)
    check(ll.p.lanes[1].backup and ll.p.lanes[1].backup.id == "t_brote" and ll.p.lanes[2].backup and ll.p.lanes[2].backup.id == "t_brote", "Lluvia de semillas")
    -- Hidra del pantano: al morir crea 2 Hidras menores
    local hi = fight()
    unit(hi, hi.p, "s3_117", 1)
    F.kill(hi, hi.p, 1)
    local hy = 0
    for l = 1, F.LANES do if hi.p.lanes[l] and hi.p.lanes[l].id == "t_hidra" then hy = hy + 1 end end
    check(hy == 2, "Hidra: 2 Hidras menores (" .. hy .. ")")
    -- Guardianes de detrás: dan su palabra clave a la de delante
    local gd = fight()
    unit(gd, gd.p, "s1_1", 1); behindOf(gd, gd.p, "s2_132", 1)
    check(F.has(gd, gd.p, gd.p.lanes[1], "hoard"), "Guardián del archivo: Atesorar")
    local dp = fight()
    unit(dp, dp.p, "s1_1", 1); behindOf(dp, dp.p, "s4_202", 1)
    check(F.has(dp, dp.p, dp.p.lanes[1], "stealth"), "Doble de la penumbra: Acecho")
    -- Dríada madre: +1/+1 a la de delante cada turno
    local dr = fight()
    unit(dr, dr.p, "s1_1", 1); behindOf(dr, dr.p, "s3_133", 1)
    F.startTurn(dr, dr.p)
    check(dr.p.lanes[1].atk == 3 and dr.p.lanes[1].hp == 2, "Dríada madre: +1/+1 al empezar el turno (" .. dr.p.lanes[1].atk .. "/" .. dr.p.lanes[1].hp .. ")")
end)

-- 5) Atesorar en vivo ----------------------------------------------------------------------------------------------------------
section("atesorar", function()
    local f = fight()
    local s = f.p
    local u = unit(f, s, "s2_101", 1)                          -- Coleccionista de conchas 0/1
    fill(s, 3)
    local a, h = F.liveStats(f, s, u)
    check(a == 3 and h == 4, "Atesorar con 3 cartas: 3/4 (" .. a .. "/" .. h .. ")")
    F.draw(f, s, true)
    a, h = F.liveStats(f, s, u)
    check(a == 4 and h == 5 and F.attackOf(f, s, 1) == 4, "robar sube +1/+1 en vivo")
    local ha, hh = F.liveStats(f, s, {uid = 1, id = "s2_101", up = false})
    check(ha == 4 and hh == 5, "carta en la mano: 4/5 (" .. tostring(ha) .. "/" .. tostring(hh) .. ")")
    -- daño sobre la vida real; al bajar la mano baja la vida y puede morir
    fill(s, 3)
    F.damageUnit(f, s, 1, 3)
    check(s.lanes[1] == u and F.hpOf(f, s, u) == 1, "3 de daño: queda con 1 de vida real (" .. F.hpOf(f, s, u) .. ")")
    s.hand = {}
    F.sweepDead(f)
    check(s.lanes[1] == nil, "al vaciar la mano se queda sin vida y cae")
    -- Bibliotecario roba al entrar; Archivero roba cada turno
    local g = fight()
    unit(g, g.p, "s2_102", 1)
    check(#g.p.hand == 1, "Bibliotecario roba 1")
    unit(g, g.p, "s2_103", 2)
    local n0 = #g.p.hand
    F.startTurn(g, g.p)
    check(#g.p.hand == n0 + 2, "Archivero roba 1 más cada turno (" .. (#g.p.hand - n0) .. ")")
    -- Anillo de las mil manos (Equipo): Atesorar
    local e = fight()
    unit(e, e.p, "s1_1", 1)
    play(e, e.p, "s4_208", {side = "p", lane = 1})
    check(F.has(e, e.p, e.p.lanes[1], "hoard"), "Anillo: Atesorar")
end)

-- 6) Templado, Tahúr y Bote ----------------------------------------------------------------------------------------------------
section("templado, tahur, bote", function()
    local f = fight()
    local s = f.p
    local u = unit(f, s, "s1_108", 1)                          -- Campeón del yunque 2/2, Templado doble
    play(f, s, "s1_122", {side = "p", lane = 1})               -- Hacha melladora +2/+0 y Sanguinario
    play(f, s, "s1_123", {side = "p", lane = 1})               -- Yelmo de toro +1/+3 e Ira
    local a, h, m = F.liveStats(f, s, u)
    check(a == 9 and h == 9 and m == 9, "Campeón: 2 + 3 + 4 = 9/9 (" .. a .. "/" .. h .. "/" .. m .. ")")
    check(u.kw.bloodthirst and u.kw.fury, "los equipos dan Sanguinario e Ira")
    local g = fight()
    local gl = unit(g, g.p, "s1_102", 1)                       -- Gladiadora novata 2/1 Templado
    play(g, g.p, "s1_125", {side = "p", lane = 1})             -- Martillo del coloso +5/+5
    a, h = F.liveStats(g, g.p, gl)
    check(a == 8 and h == 7, "Gladiadora con un equipo: 8/7 (" .. a .. "/" .. h .. ")")
    -- Grebas del yunque: 0 en una criatura con Templado
    local hi = give(g, g.p, "s1_124")
    unit(g, g.p, "s1_1", 2)
    check(F.costOf(g, g.p, g.p.hand[hi], {side = "p", lane = 1}) == 0, "Grebas gratis en Templado")
    check(F.costOf(g, g.p, g.p.hand[hi], {side = "p", lane = 2}) == 1, "Grebas cuestan 1 en otra")
    -- Fragua sin fin: Equipos -1 (mínimo 1)
    artifact(g, g.p, "s1_128")
    local mh = give(g, g.p, "s1_125")
    check(F.costOf(g, g.p, g.p.hand[mh], {side = "p", lane = 2}) == 4, "Martillo 5 -> 4")
    local hx = give(g, g.p, "s1_122")
    check(F.costOf(g, g.p, g.p.hand[hx], {side = "p", lane = 2}) == 1, "Hacha 2 -> 1")
    check(F.costOf(g, g.p, g.p.hand[hi], {side = "p", lane = 2}) == 1, "Grebas 1 se queda en 1 (mínimo 1)")
    -- Escudero forjado: el próximo Equipo de este turno cuesta 1 menos, solo uno
    local h2 = fight()
    unit(h2, h2.p, "s1_1", 1)
    unit(h2, h2.p, "s1_107", 2)
    local e1 = give(h2, h2.p, "s1_125")
    check(F.costOf(h2, h2.p, h2.p.hand[e1], {side = "p", lane = 1}) == 4, "Escudero: Equipo -1")
    h2.p.mana = 50
    F.play(h2, h2.p, e1, {side = "p", lane = 1})
    local e2 = give(h2, h2.p, "s1_125")
    check(F.costOf(h2, h2.p, h2.p.hand[e2], {side = "p", lane = 1}) == 5, "solo el próximo Equipo")
    -- Tahúr: +1 de ataque por baza jugada (máx. +6)
    local t = fight()
    unit(t, t.p, "s1_111", 1)                                  -- Crupier de brasas 2/2
    check(F.attackOf(t, t.p, 1) == 2, "Tahúr sin bazas: 2")
    setHand(t.p, "pair"); F.pokerPlay(t, t.p)
    check(F.attackOf(t, t.p, 1) == 3 and t.p.poker.played == 1, "una baza: +1")
    t.p.poker.played = 20
    check(F.attackOf(t, t.p, 1) == 8, "tope +6")
    artifact(t, t.p, "s4_211")                                 -- Mesa clandestina: +1 a los Tahúr y 1 cambio más
    check(F.attackOf(t, t.p, 1) == 9, "Mesa clandestina: +1/+0 a los Tahúr")
    -- Bote: +1/+1 por cada 20 fichas (máx. +5), solo con expedición
    local b = fight({fichas = 100})
    local gn = unit(b, b.p, "s3_107", 1)                       -- Gnomo apostador 2/2 Bote
    a, h = F.liveStats(b, b.p, gn)
    check(a == 7 and h == 7, "100 fichas: +5/+5 (" .. a .. "/" .. h .. ")")
    b.run.fichas = 59
    a, h = F.liveStats(b, b.p, gn)
    check(a == 4 and h == 4, "59 fichas: +2/+2")
    b.run.fichas = 999
    check((F.liveStats(b, b.p, gn)) == 7, "tope +5")
    local nb = fight()
    local gn2 = unit(nb, nb.p, "s3_107", 1)
    check((F.liveStats(nb, nb.p, gn2)) == 2, "sin expedición no hay Bote")
    local ev = unit(b, b.e, "s3_107", 2)
    check((F.liveStats(b, b.e, ev)) == 2, "el rival no tiene fichas")
end)

-- 7) Apuesta y artefactos de póker -----------------------------------------------------------------------------------------------
section("apuesta y poker", function()
    -- Jugador de dados: Pareja -> +2/+0 y Prisa este turno; Escalera -> además 3 de daño al rival
    local f = fight()
    setHand(f.p, "high")
    local u = unit(f, f.p, "s1_112", 1)
    check((u.tempAtk or 0) == 0, "Carta alta: sin bonus")
    local g = fight()
    setHand(g.p, "pair")
    local hi = give(g, g.p, "s1_112"); g.p.mana = 50
    F.play(g, g.p, hi, {lane = 1})
    local u2 = g.p.lanes[1]
    check(u2.tempAtk == 2 and F.has(g, g.p, u2, "haste") and F.attackOf(g, g.p, 1) == 4, "Pareja: +2/+0 y Prisa")
    local hp0 = g.e.hp
    F.attackPhase(g, g.p)
    check(g.e.hp == hp0 - 4, "ataca el mismo turno con +2 (" .. (hp0 - g.e.hp) .. ")")
    check(not u2.tempAtk and F.attackOf(g, g.p, 1) == 2, "el bonus acaba con el turno")
    local h = fight()
    setHand(h.p, "straight")
    local hpe = h.e.hp
    play(h, h.p, "s1_112", {lane = 1})
    check(h.e.hp == hpe - 3 and h.p.lanes[1].tempAtk == 2, "Escalera: Pareja (+2) y además 3 de daño al rival")
    -- Señor del all-in: con Póker destruye las criaturas enemigas de 4 de vida o menos
    local a = fight()
    setHand(a.p, "four")
    unit(a, a.e, "s1_1", 1); unit(a, a.e, "s3_4", 2)           -- 2/1 y Ciervo 3/6
    play(a, a.p, "s1_114", {lane = 3})
    check(a.e.lanes[1] == nil and a.e.lanes[2] ~= nil, "Póker: cae la de 1 de vida, queda la de 6")
    local a2 = fight()
    setHand(a2.p, "three")
    unit(a2, a2.e, "s1_1", 1)
    play(a2, a2.p, "s1_114", {lane = 3})
    check(a2.e.lanes[1] ~= nil, "con Trío no basta")
    -- Druida (Doble pareja), Toro mecánico (Trío), Ludópata (Pareja)
    local d = fight()
    unit(d, d.p, "s1_1", 1)
    setHand(d.p, "twopair")
    play(d, d.p, "s3_106", {lane = 2})
    check(d.p.lanes[1].atk == 3 and d.p.lanes[2].atk == 2, "Druida: +1/+1 a tus criaturas con Doble pareja")
    local d2 = fight()
    unit(d2, d2.p, "s1_1", 1)
    setHand(d2.p, "pair")
    play(d2, d2.p, "s3_106", {lane = 2})
    check(d2.p.lanes[1].atk == 2, "Druida con Pareja: nada")
    local t = fight()
    setHand(t.p, "three")
    play(t, t.p, "s3_108", {lane = 1})
    check(F.attackOf(t, t.p, 1) == 7, "Toro con Trío: 4+3 (" .. F.attackOf(t, t.p, 1) .. ")")
    local l = fight()
    setHand(l.p, "pair")
    play(l, l.p, "s4_213", {lane = 1})
    check(#l.p.hand == 1, "Ludópata con Pareja roba 1")
    local l2 = fight()
    setHand(l2.p, "high")
    play(l2, l2.p, "s4_213", {lane = 1})
    check(#l2.p.hand == 0, "Ludópata con Carta alta no roba")
    -- Tirada caliente: tanto daño como la potencia de la baza (máx. 8)
    local tc = fight()
    setHand(tc.p, "pair")
    local pot = F.pokerResult(tc, tc.p).total
    local hpt = tc.e.hp
    play(tc, tc.p, "s1_116", {hero = "e"})
    check(tc.e.hp == hpt - math.min(8, pot) and pot >= 2, "Tirada caliente: daño = potencia (" .. pot .. ")")
    local tc2 = fight()
    setHand(tc2.p, "four")
    hpt = tc2.e.hp
    play(tc2, tc2.p, "s1_116", {hero = "e"})
    check(tc2.e.hp == hpt - 8, "máximo 8 (" .. (hpt - tc2.e.hp) .. ")")
    -- La Banca siempre gana: 2 x potencia en escudo, la baza no se gasta
    local bk = fight()
    setHand(bk.p, "pair")
    local pw = F.pokerResult(bk, bk.p).total
    play(bk, bk.p, "s2_120", nil)
    check(bk.p.shield == pw * 2 and #bk.p.poker.hand == 5 and not bk.p.poker.used, "La Banca: escudo x2 y la baza sigue ahí (" .. bk.p.shield .. " vs " .. pw .. ")")
    -- Doble o nada: x2, y con Carta alta o Pareja pierdes 4 de vida
    local dn = fight()
    setHand(dn.p, "pair")
    play(dn, dn.p, "s1_117", nil)
    check(dn.p.poker.nextMult == 2, "x2 preparado")
    F.pokerPlay(dn, dn.p)
    check(dn.p.hp == 26, "Pareja: pierdes 4 de vida (" .. dn.p.hp .. ")")
    local dn2 = fight()
    setHand(dn2.p, "three")
    play(dn2, dn2.p, "s1_117", nil)
    F.pokerPlay(dn2, dn2.p)
    check(dn2.p.hp == 30, "Trío: no pierdes nada")
    -- Ojos de serpiente: Carta alta -> 2 cambios más; mejor -> +2 de potencia
    local ss = fight()
    setHand(ss.p, "high"); ss.p.poker.swapsLeft = 1
    play(ss, ss.p, "s4_217", nil)
    check(ss.p.poker.swapsLeft == 3, "Ojos de serpiente con Carta alta: +2 cambios")
    local ss2 = fight()
    setHand(ss2.p, "pair")
    local before = F.pokerResult(ss2, ss2.p).total
    play(ss2, ss2.p, "s4_217", nil)
    check(F.pokerResult(ss2, ss2.p).total == before + 2, "Ojos de serpiente con Pareja: +2 de potencia")
    -- Mesa de dados (empieza el turno): 1 de daño si la baza es Pareja o mejor
    local md = fight()
    artifact(md, md.p, "s1_129")
    local hpm = md.e.hp
    for _ = 1, 30 do
        md.e.hp = hpm
        F.startTurn(md, md.p)
        local res = F.pokerResult(md, md.p)
        check((res.order >= 2 and md.e.hp == hpm - 1) or (res.order < 2 and md.e.hp == hpm), "Mesa de dados con " .. res.key .. " (" .. (hpm - md.e.hp) .. ")")
    end
    -- Mesa de blackjack: con Escalera o mejor, 3 de escudo más al jugar la baza
    local bj1, bj2 = fight(), fight()
    artifact(bj2, bj2.p, "s2_127")
    setHand(bj1.p, "straight"); setHand(bj2.p, "straight")
    F.pokerPlay(bj1, bj1.p); F.pokerPlay(bj2, bj2.p)
    check(bj2.p.shield == bj1.p.shield + 3, "Mesa de blackjack: +3 de escudo con Escalera (" .. bj1.p.shield .. " vs " .. bj2.p.shield .. ")")
    local bj3, bj4 = fight(), fight()
    artifact(bj4, bj4.p, "s2_127")
    setHand(bj3.p, "pair"); setHand(bj4.p, "pair")
    F.pokerPlay(bj3, bj3.p); F.pokerPlay(bj4, bj4.p)
    check(bj4.p.shield == bj3.p.shield, "con Pareja no hay bonus")
    -- Trébol de cuatro hojas: +1 de potencia con Pareja o mejor y 1 de vida por baza
    local tr = fight()
    setHand(tr.p, "pair")
    local base = F.pokerResult(tr, tr.p).total
    artifact(tr, tr.p, "s3_124")
    check(F.pokerResult(tr, tr.p).total == base + 1, "Trébol: +1 de potencia con Pareja")
    setHand(tr.p, "high")
    local fresh = fight(); setHand(fresh.p, "high")
    check(F.pokerResult(tr, tr.p).total == F.pokerResult(fresh, fresh.p).total, "Carta alta sin bonus")
    tr.p.hp = 10
    setHand(tr.p, "pair"); F.pokerPlay(tr, tr.p)
    check(tr.p.hp == 11, "Trébol cura 1 con cada baza Pareja o mejor (" .. tr.p.hp .. ")")
end)

-- 8) Apostar fichas -----------------------------------------------------------------------------------------------------------
section("apostar fichas", function()
    -- sin expedición o sin fichas suficientes: no pasa nada (ni se gasta nada)
    local f = fight()
    unit(f, f.e, "s3_4", 1)
    local hpp, hpe = f.p.hp, f.e.lanes[1].hp
    play(f, f.p, "s1_113", {lane = 2})                         -- Ruletista loco
    check(f.p.hp == hpp and f.e.lanes[1].hp == hpe, "sin expedición: la apuesta no se hace")
    local g = fight({fichas = 9})
    unit(g, g.e, "s3_4", 1)
    play(g, g.p, "s1_113", {lane = 2})
    check(g.run.fichas == 9 and g.p.hp == g.p.max and g.e.lanes[1].hp == 6, "con 9 fichas (<10): nada")
    -- con fichas: se pagan 10; 50 %: gana (5 de daño a una enemiga) o pierde (te haces 2)
    local w = fight({fichas = 40})
    unit(w, w.e, "s3_4", 1)
    withRandom(.1, function() play(w, w.p, "s1_113", {lane = 2}) end)
    check(w.run.fichas == 30 and w.e.lanes[1] and w.e.lanes[1].hp == 1, "acierta: -10 fichas y 5 de daño (" .. tostring(w.e.lanes[1] and w.e.lanes[1].hp) .. ")")
    local l = fight({fichas = 40})
    unit(l, l.e, "s3_4", 1)
    withRandom(.9, function() play(l, l.p, "s1_113", {lane = 2}) end)
    check(l.run.fichas == 30 and l.p.hp == 28 and l.e.lanes[1].hp == 6, "falla: -10 fichas y te haces 2")
    -- el rival nunca apuesta
    local r = fight({fichas = 99})
    unit(r, r.p, "s3_4", 1)
    play(r, r.e, "s1_113", {lane = 2})
    check(r.run.fichas == 99 and r.p.lanes[1].hp == 6, "el rival no puede apostar")
    -- Ruleta rusa: 20 fichas, destruye una criatura enemiga; con el 1 de 6 destruye también una tuya
    local rr = fight({fichas = 20})
    unit(rr, rr.e, "s3_4", 1); unit(rr, rr.p, "s1_1", 1)
    withRandom(.5, function() play(rr, rr.p, "s4_216", {side = "e", lane = 1}) end)
    check(rr.e.lanes[1] == nil and rr.run.fichas == 0 and rr.p.lanes[1] ~= nil, "Ruleta rusa: destruye la enemiga")
    local rr2 = fight({fichas = 20})
    unit(rr2, rr2.e, "s3_4", 1); unit(rr2, rr2.p, "s1_1", 1)
    withRandom(.1, function() play(rr2, rr2.p, "s4_216", {side = "e", lane = 1}) end)
    check(rr2.e.lanes[1] == nil and rr2.p.lanes[1] == nil, "con el 1 de 6 también cae una tuya")
    local rr3 = fight({fichas = 19})
    unit(rr3, rr3.e, "s3_4", 1)
    play(rr3, rr3.p, "s4_216", {side = "e", lane = 1})
    check(rr3.e.lanes[1] ~= nil and rr3.run.fichas == 19, "Ruleta rusa sin fichas suficientes no hace nada")
    -- Ruleta del bosque: dado 1-2 nada, 3-4 +1/+1, 5-6 +2/+2
    for _, c in ipairs({{.1, 0}, {.5, 1}, {.9, 2}}) do
        local rb = fight({fichas = 25})
        unit(rb, rb.p, "s1_1", 1)
        withRandom(c[1], function() play(rb, rb.p, "s3_122", nil) end)
        check(rb.run.fichas == 15 and rb.p.lanes[1].atk == 2 + c[2], "Ruleta del bosque con " .. c[1] .. ": +" .. c[2] .. " (" .. rb.p.lanes[1].atk .. ")")
    end
    local rn = fight()
    unit(rn, rn.p, "s1_1", 1)
    play(rn, rn.p, "s3_122", nil)
    check(rn.p.lanes[1].atk == 2, "Ruleta del bosque sin fichas: nada")
    -- fichas: Ficha ardiente, Prestamista, Leprechaun, Padrino (tope por duelo), Árbol (tope), Tiburón, Capo
    local fa = fight({fichas = 5})
    play(fa, fa.p, "s1_121", nil)
    check(fa.run.fichas == 20, "Ficha ardiente: +15 (" .. fa.run.fichas .. ")")
    local fa2 = fight()
    play(fa2, fa2.p, "s1_121", nil)                            -- sin expedición: no rompe nada
    local pm = fight({fichas = 30})
    unit(pm, pm.p, "s2_114", 1)
    check(pm.run.fichas == 45, "Prestamista: +15 al entrar")
    F.kill(pm, pm.p, 1)
    check(pm.run.fichas == 25, "Prestamista: -20 al morir")
    pm.run.fichas = 5
    unit(pm, pm.p, "s2_114", 1); pm.run.fichas = 5; F.kill(pm, pm.p, 1)
    check(pm.run.fichas == 0, "las fichas no bajan de 0")
    local lp = fight({fichas = 0})
    unit(lp, lp.p, "s3_105", 1); F.kill(lp, lp.p, 1)
    check(lp.run.fichas == 10, "Leprechaun: +10 al morir")
    local pd = fight({fichas = 0})
    unit(pd, pd.p, "s2_112", 1)
    for _ = 1, 15 do F.startTurn(pd, pd.p) end
    check(pd.run.fichas == 20, "Padrino: 2 por turno, máx. 20 por duelo (" .. pd.run.fichas .. ")")
    local ab = fight({fichas = 0})
    artifact(ab, ab.p, "s3_126")
    local pot = unit(ab, ab.p, "s3_107", 1)
    check(F.has(ab, ab.p, pot, "grow") and not pot.kw.grow, "Árbol de las monedas: las de Bote tienen Crece")
    local plain = unit(ab, ab.p, "s1_1", 2)
    check(not F.has(ab, ab.p, plain, "grow"), "...y las demás no")
    for _ = 1, 15 do F.startTurn(ab, ab.p) end
    check(ab.run.fichas == 30, "Árbol: 3 por turno, máx. 30 (" .. ab.run.fichas .. ")")
    local tb = fight({fichas = 0})
    unit(tb, tb.p, "s2_115", 1)
    F.attackPhase(tb, tb.p)
    check(tb.run.fichas == 5, "Tiburón de casino: +5 al golpear al rival (" .. tb.run.fichas .. ")")
    local cp = fight({fichas = 100})
    local hpc = cp.e.hp
    unit(cp, cp.p, "s4_212", 1)
    check(cp.e.hp == hpc - 5, "El Capo: 1 de daño por cada 20 fichas (" .. (hpc - cp.e.hp) .. ")")
    local cp2 = fight({fichas = 500})
    hpc = cp2.e.hp
    unit(cp2, cp2.p, "s4_212", 1)
    check(cp2.e.hp == hpc - 6, "máx. 6")
    -- el duelo con expedición se puede guardar y cargar sin referencias circulares
    local Save = require("save")
    local run = {fichas = 40}
    local ff = fight(run)
    run.fight = ff
    local raw = Save.encode({run = run})
    check(type(raw) == "string" and #raw > 10, "el duelo se puede guardar con la expedición")
    local back = Save.decode(raw)
    F.bindRun(back.run.fight, back.run)
    back.run.fight.run.fichas = back.run.fight.run.fichas - 5
    check(back.run.fichas == 35, "tras cargar, f.run vuelve a apuntar a la expedición")
end)

-- 9) Desborde, Penuria y las cartas de mano -----------------------------------------------------------------------------------
section("desborde y penuria", function()
    local f = fight()
    local s = f.p
    local si = unit(f, s, "s2_107", 1)                         -- Sirena avara 2/2: Desborde: Vuelo y +2/+0
    fill(s, 5)
    check(not F.has(f, s, si, "flying") and F.attackOf(f, s, 1) == 2, "sin Desborde: normal")
    fill(s, 8)
    check(F.has(f, s, si, "flying") and F.attackOf(f, s, 1) == 4, "con 8 cartas: Vuelo y +2/+0")
    unit(f, f.e, "s3_4", 1)
    local hp0 = f.e.hp
    F.attackPhase(f, s)
    check(f.e.hp == hp0 - 4, "vuela por encima de la de enfrente (daño " .. (hp0 - f.e.hp) .. ", e.hp " .. f.e.hp .. ", enemiga " .. tostring(f.e.lanes[1] and f.e.lanes[1].hp) .. ", mano " .. #s.hand .. ")")
    -- Estandarte desbordante: Prisa con Desborde
    local g = fight()
    artifact(g, g.p, "s2_125")
    local u = unit(g, g.p, "s1_4", 1); u.sick = true
    fill(g.p, 8)
    check(F.has(g, g.p, u, "haste"), "Estandarte: Prisa con 8 cartas")
    fill(g.p, 7)
    check(not F.has(g, g.p, u, "haste"), "con 7 no")
    -- Penuria: Seta +2/+2; Ola de penuria: Ira
    local h = fight()
    local seta = unit(h, h.p, "s3_113", 1)
    fill(h.p, 6)
    check((F.liveStats(h, h.p, seta)) == 1, "Seta con 6 cartas: 1")
    fill(h.p, 4)
    local a, hh = F.liveStats(h, h.p, seta)
    check(a == 3 and hh == 3, "Seta con 4 cartas: 3/3 (" .. a .. "/" .. hh .. ")")
    local j = fight()
    artifact(j, j.p, "s2_126")
    local fu = unit(j, j.p, "s1_4", 1); fu.hp = fu.max - 1
    fill(j.p, 4)
    check(F.has(j, j.p, fu, "fury") and F.attackOf(j, j.p, 1) == 7, "Ola de penuria: Ira (5+2) (" .. F.attackOf(j, j.p, 1) .. ")")
    fill(j.p, 5)
    check(not F.has(j, j.p, fu, "fury"), "con 5 cartas no")
    -- Cantante: con Penuria roba 1 al entrar
    local k = fight()
    play(k, k.p, "s2_108", {lane = 1})
    check(#k.p.hand == 1, "Cantante con Penuria roba 1")
    local k2 = fight()
    fill(k2.p, 6)
    play(k2, k2.p, "s2_108", {lane = 1})
    check(#k2.p.hand == 6, "Cantante sin Penuria no roba")
    -- Contracorriente de memoria: con Desborde cuesta 0
    local m = fight()
    local ci = give(m, m.p, "s2_121")
    check(F.costOf(m, m.p, m.p.hand[ci]) == 2, "Contracorriente: 2")
    fill(m.p, 7); m.p.hand[#m.p.hand + 1] = {uid = 5555, id = "s2_121", up = false}
    check(F.costOf(m, m.p, m.p.hand[#m.p.hand]) == 0, "con 8 cartas (Desborde): 0")
    -- Marea de cartas: hasta 8 sin pasarte del máximo; Bruja del pantano: hasta 6
    local mc = fight()
    play(mc, mc.p, "s2_117", nil)
    check(#mc.p.hand == 7, "Marea de cartas: no pasa del máximo (7) (" .. #mc.p.hand .. ")")
    local mc2 = fight()
    mc2.p.artifacts[1] = {uid = 1, id = "s2_122", up = false}
    play(mc2, mc2.p, "s2_117", nil)
    check(#mc2.p.hand == 8, "Marea de cartas con Mochila: 8")
    local mc3 = fight()
    mc3.p.artifacts[1] = {uid = 1, id = "s2_124", up = false}
    play(mc3, mc3.p, "s2_117", nil)
    check(#mc3.p.hand == 8, "Marea de cartas con x2: roba hasta 8 (lo que dice la carta), no hasta el máximo (" .. #mc3.p.hand .. ")")
    local br = fight()
    play(br, br.p, "s3_115", {lane = 1})
    check(#br.p.hand == 6, "Bruja del pantano: hasta 6 (" .. #br.p.hand .. ")")
    -- Tsunami de papel: daño = cartas en la mano (máx. 12) y descartas 2
    local ts = fight()
    ts.p.artifacts[1] = {uid = 1, id = "s2_124", up = false}
    ts.p.artifacts[2] = {uid = 2, id = "s2_124", up = false}
    fill(ts.p, 9)
    local hpt = ts.e.hp
    play(ts, ts.p, "s2_118", nil)
    check(ts.e.hp == hpt - 9 and #ts.p.hand == 7, "Tsunami: 9 de daño y descartas 2 (" .. (hpt - ts.e.hp) .. "/" .. #ts.p.hand .. ")")
    -- Ostra perlada y Cofre del fondo (empezar el turno), Jardín de la abundancia
    local os = fight()
    artifact(os, os.p, "s2_128")
    fill(os.p, 6)
    F.startTurn(os, os.p)
    check(os.p.shield == math.min(4, math.floor(#os.p.hand / 2)), "Ostra: 1 de escudo por cada 2 cartas (" .. os.p.shield .. " con " .. #os.p.hand .. ")")
    local cf = fight()
    artifact(cf, cf.p, "s2_123")
    fill(cf.p, 9)
    F.startTurn(cf, cf.p)
    check(cf.p.shield == 2, "Cofre: mano llena -> 2 de escudo (" .. cf.p.shield .. ")")
    local ja = fight()
    artifact(ja, ja.p, "s3_125")
    fill(ja.p, 7)
    ja.p.hp = 10
    F.startTurn(ja, ja.p)
    check(ja.p.hp == 10 + math.max(0, #ja.p.hand - 6), "Jardín: 1 de vida por carta por encima de 6 (" .. ja.p.hp .. " con " .. #ja.p.hand .. ")")
end)

-- 10) Jester: Seducir, Enamorada, Desdén y avisos a la pantalla ----------------------------------------------------------------
section("jester", function()
    events = {}
    local f = fight()
    local victim = unit(f, f.e, "s2_4", 2)                     -- Guardia de sal 2/5 enfrente
    local jest = unit(f, f.p, "s4_jester", 2)
    check(victim.enamored == true and F.isEnamored(f, f.e, 2), "la criatura de enfrente queda Enamorada")
    local sd = lastEv("seduce")
    check(sd and sd.side == "p" and sd.lane == 2, "evento seduce {side=Jester, lane}")
    check(F.has(f, f.p, jest, "haste"), "el Jester tiene Prisa")
    -- la enamorada no ataca
    local hp0, jhp = f.p.hp, jest.hp
    F.attackPhase(f, f.e)
    check(f.p.hp == hp0 and jest.hp == jhp, "la enamorada no ataca")
    -- el Jester sí ataca
    F.attackPhase(f, f.p)
    check(victim.hp == 4, "el Jester ataca a la de enfrente (" .. victim.hp .. ")")
    -- su aura y sus efectos de turno no cuentan
    local g = fight()
    unit(g, g.p, "s4_jester", 1)
    unit(g, g.e, "s1_8", 1)                                    -- La Fuerza, enamorada
    unit(g, g.e, "s1_1", 2)
    check(F.attackOf(g, g.e, 2) == 2, "el aura de la enamorada no cuenta (" .. F.attackOf(g, g.e, 2) .. ")")
    local g2 = fight()
    unit(g2, g2.p, "s4_jester", 1)
    local c1 = unit(g2, g2.e, "s3_6", 1); local c2 = unit(g2, g2.e, "s1_1", 2)
    local a0 = c2.atk
    F.startTurn(g2, g2.e)
    check(c2.atk == a0 and c1.atk == 4, "sin efectos de cada turno (Corazón del bosque)")
    -- sus efectos al entrar sí ocurren
    local g3 = fight()
    unit(g3, g3.p, "s4_jester", 1)
    play(g3, g3.e, "s2_4", {lane = 1})
    check(g3.e.shield == 3, "efectos al entrar sí")
    -- se le pasa cuando el Jester se va
    events = {}
    F.kill(f, f.p, 2)
    check(not victim.enamored and evCount("enamored_end") == 1, "se le pasa al irse el Jester (enamored_end)")
    check(lastEv("enamored_end").side == "p", "enamored_end lleva el bando del Jester")
    -- una criatura que se pone delante después también se enamora
    local h = fight()
    unit(h, h.p, "s4_jester", 3)
    events = {}
    local late = unit(h, h.e, "s1_1", 3)
    check(late.enamored and evCount("seduce") == 1, "se enamora al entrar frente al Jester")
    -- silenciar al Jester le quita Seducir
    F.eclipseTrigger(h, h.e, 3, {"silence_front"}, late)
    check(not late.enamored, "Jester silenciado: la criatura se libera")
    -- le dañan: aviso al jugador
    local jh = fight()
    unit(jh, jh.p, "s4_jester", 1)
    events = {}
    play(jh, jh.e, "s1_5", {side = "p", lane = 1})
    check(evCount("jester_hit") >= 1 and jh.p.lanes[1] == nil, "jester_hit al dañar al Jester y cae con 3 de daño")
    -- Desdén: la primera Instantánea del rival que le apunte vuelve a su mano
    local d = fight()
    local j = unit(d, d.p, "s4_jester", 1)
    events = {}
    d.e.mana = 10
    local hi = give(d, d.e, "s1_22")                           -- Rayo súbito (Instantáneo)
    check(F.play(d, d.e, hi, {side = "p", lane = 1}), "se lanza")
    check(j.hp == 1 and d.p.lanes[1] == j and #d.e.hand == 1 and d.e.hand[1].id == "s1_22" and d.e.mana == 8, "el Rayo vuelve a la mano del rival y el maná se gasta (maná " .. d.e.mana .. ")")
    local dz = lastEv("disdain")
    check(dz and dz.side == "p" and dz.lane == 1 and dz.card and dz.card.id == "s1_22", "evento disdain {side, lane, card}")
    check(#d.e.discard == 0, "no va al descarte")
    check(F.play(d, d.e, 1, {side = "p", lane = 1}), "la segunda vez sí le afecta")
    check(d.p.lanes[1] == nil, "el Jester cae a la segunda")
    local u1 = fight()
    local j1 = unit(u1, u1.p, "s4_jester", 1)
    u1.e.mana = 10
    F.play(u1, u1.e, give(u1, u1.e, "s1_21"), {side = "p", lane = 1})   -- Pira final (Un solo uso)
    check(u1.p.lanes[1] == j1 and u1.e.hand[1] and u1.e.hand[1].id == "s1_21", "Un solo uso también vuelve")
    local u2 = fight()
    unit(u2, u2.p, "s4_jester", 1)
    play(u2, u2.e, "s1_5", {side = "p", lane = 1})             -- Pira de cristal (normal)
    check(u2.p.lanes[1] == nil, "un hechizo normal sí lo mata")
    -- la IA sabe que una criatura frente al Jester queda Enamorada...
    local ai = fight()
    ai.difficulty = "Normal"
    local jj = unit(ai, ai.p, "s4_jester", 2)
    local hand = give(ai, ai.e, "s1_4")
    local sFree = F.scorePlay(ai, ai.e, ai.e.hand[hand], {lane = 1})
    local sJ = F.scorePlay(ai, ai.e, ai.e.hand[hand], {lane = 2})
    check(sJ < sFree, "la IA prefiere no ponerla frente al Jester (" .. sJ .. " < " .. sFree .. ")")
    -- ...y no malgasta un Instantáneo contra el Desdén
    local ri = give(ai, ai.e, "s1_22")
    local sd1 = F.scorePlay(ai, ai.e, ai.e.hand[ri], {side = "p", lane = 2})
    jj.disdained = true
    local sd2 = F.scorePlay(ai, ai.e, ai.e.hand[ri], {side = "p", lane = 2})
    check(sd1 < sd2, "la IA no malgasta el Rayo contra el Desdén (" .. sd1 .. " < " .. sd2 .. ")")
end)

-- 11) Otros efectos nuevos -----------------------------------------------------------------------------------------------------
section("otros efectos", function()
    -- Forja exprés / Jardinera de bonsáis: primer Equipo del mazo (mirando desde arriba)
    local f = fight()
    f.p.deck[#f.p.deck - 3] = {uid = 900, id = "s1_122", up = false}
    f.p.deck[#f.p.deck - 1] = {uid = 901, id = "s1_125", up = false}
    play(f, f.p, "s1_119", nil)
    check(#f.p.hand == 1 and f.p.hand[1].id == "s1_125", "Forja exprés roba el primer Equipo desde arriba")
    f.p.hand = {}
    play(f, f.p, "s3_112", {lane = 1})
    check(#f.p.hand == 1 and f.p.hand[1].id == "s1_122", "Jardinera de bonsáis roba el siguiente")
    -- Semilla del gigante
    local g = fight()
    local u = unit(g, g.p, "s1_1", 1)
    play(g, g.p, "s1_122", {side = "p", lane = 1}); play(g, g.p, "s1_124", {side = "p", lane = 1})
    local a0, h0 = u.atk, u.hp
    play(g, g.p, "s3_118", {side = "p", lane = 1})
    check(u.atk == a0 + 2 and u.hp == h0 + 2, "Semilla del gigante: +1/+1 por cada Equipo")
    -- Sed de sangre
    local s = fight()
    local su = unit(s, s.p, "s1_1", 1)
    play(s, s.p, "s1_118", {side = "p", lane = 1})
    check(su.kw.bloodthirst and su.atk == 3, "Sed de sangre: +1/+0 y Sanguinario")
    -- Cosecha
    local c = fight()
    unit(c, c.p, "s1_1", 1); unit(c, c.p, "s1_1", 2)
    behindOf(c, c.p, "s1_25", 1); behindOf(c, c.p, "s1_25", 2)
    c.p.hp = 10
    play(c, c.p, "s3_119", nil)
    check(c.p.hp == 14 and #c.p.hand == 2, "Cosecha: +4 de vida y 2 cartas (" .. c.p.hp .. "/" .. #c.p.hand .. ")")
    -- Noche de las manos
    local n = fight()
    n.p.poker.played = 7
    play(n, n.p, "s4_218", nil)
    check(#n.p.hand == 5, "Noche de las manos: máx. 5 (" .. #n.p.hand .. ")")
    local n2 = fight()
    n2.p.poker.played = 2
    play(n2, n2.p, "s4_218", nil)
    check(#n2.p.hand == 2, "Noche de las manos: 2 bazas, 2 cartas")
    -- Contadora de cartas: Augurio 3 solo con 3 bazas
    local k = fight()
    k.p.poker.played = 3
    play(k, k.p, "s4_214", {lane = 1})
    check(#k.p.hand == 1, "Contadora con 3 bazas: Augurio")
    local k2 = fight()
    play(k2, k2.p, "s4_214", {lane = 1})
    check(#k2.p.hand == 0, "Contadora sin bazas: nada")
    -- Croupier sin rostro: tu próxima baza x3
    local cr = fight()
    cr.p.poker.played = 20
    play(cr, cr.p, "s4_215", {lane = 1})
    check(cr.p.poker.nextMult == 3, "Croupier: baza x3")
    -- Cuervo mensajero (Refuerzo: roba 1 al ponerse), Monóculo (Augurio 2 al equipar)
    local cu = fight()
    unit(cu, cu.p, "s1_1", 1)
    behindOf(cu, cu.p, "s4_205", 1)
    check(#cu.p.hand == 1, "Cuervo mensajero roba al ponerse detrás")
    local mo = fight()
    unit(mo, mo.p, "s1_1", 1)
    play(mo, mo.p, "s4_209", {side = "p", lane = 1})
    check(#mo.p.hand == 1 and mo.p.lanes[1].hp == 2, "Monóculo: +0/+1 y Augurio 2")
    -- Corona de espinas negras: +2/+2, Espinas y Vampírico
    local co = fight()
    unit(co, co.p, "s1_1", 1)
    play(co, co.p, "s3_130", {side = "p", lane = 1})
    local cu1 = co.p.lanes[1]
    check(cu1.kw.thorns and cu1.kw.drain and cu1.atk == 4 and cu1.hp == 3, "Corona: +2/+2, Espinas y Vampírico")
    -- Guante del tahúr: Tahúr
    local gu = fight()
    unit(gu, gu.p, "s1_1", 1)
    play(gu, gu.p, "s4_206", {side = "p", lane = 1})
    check(F.has(gu, gu.p, gu.p.lanes[1], "gambler"), "Guante del tahúr: Tahúr")
    -- La IA juega las cartas de Apuesta ANTES de la baza
    local ia = fight()
    ia.difficulty = "Normal"
    setHand(ia.e, "pair")
    ia.e.hand = {}; ia.e.mana = 10
    give(ia, ia.e, "s1_112")
    F.ai(ia)
    local lane
    for l = 1, 4 do if ia.e.lanes[l] then lane = l end end
    check(lane and ia.e.lanes[lane].id == "s1_112", "la IA juega el Jugador de dados")
    check(lane and ia.e.lanes[lane].tempAtk == 2, "con la baza todavía en la mano (Apuesta Pareja)")
end)

-- 12) Mazos de cartas nuevas: duelos bot contra bot ------------------------------------------------------------------------------
local PVP_ENEMY = {id = "pvp", act = 1, kind = "duel", name = "pvp", hp = 1, deck = {}, rule = {}}
local function buildSide(deckId, mazo, hp, fichas)
    local hero = K.deckById[deckId] or K.deckById.starter
    local cards = {}
    for _, id in ipairs(mazo) do cards[#cards + 1] = {id = id, up = false} end
    local poker = P.deckById.clasica.build()
    if hero.suit then for _, r in ipairs({8, 10, 12, 14}) do poker[#poker + 1] = {r = r, s = hero.suit} end end
    for i, c in ipairs(poker) do c.pid = i end
    local run = {deck = hero.id, pokerDeck = "clasica", cards = cards, hp = hp, max = hp, relics = {}, poker = poker, mode = "pvp", fichas = fichas}
    local f = F.new(run, PVP_ENEMY, "Normal", nil)
    return f.p, f.run
end

local function newDuel(deckA, mazoA, deckB, mazoB, first)
    local fp, runp = buildSide(deckA, mazoA, 40, 40)
    local fe = buildSide(deckB, mazoB, 40)
    fp.key, fe.key = "p", "e"
    local shift = 10000
    for _, list in ipairs({fe.deck, fe.hand, fe.discard}) do
        for _, inst in ipairs(list) do inst.uid = inst.uid + shift end
    end
    local f = {uid = shift * 3, round = 1, active = first or "p", enemyId = "pvp", first = first or "p", difficulty = "Normal", deaths = 0, noUndo = true}
    f.p, f.e = fp, fe
    F.bindRun(f, {fichas = 40})
    F.draw(f, (first or "p") == "p" and fe or fp, true)
    return f
end

local function sane(f, where)
    local uids = {}
    local function seen(u, what)
        if u == nil then error(where .. ": " .. what .. " sin uid", 0) end
        if uids[u] then error(where .. ": uid repetido " .. tostring(u) .. " (" .. what .. " y " .. uids[u] .. ")", 0) end
        uids[u] = what
    end
    for _, key in ipairs({"p", "e"}) do
        local s = f[key]
        if type(s.hp) ~= "number" or s.hp ~= s.hp then error(where .. ": vida rara", 0) end
        if s.mana < 0 then error(where .. ": maná negativo", 0) end
        local mx = F.handMax(s)
        if #s.hand > math.max(mx, 7) + 12 then error(where .. ": mano de " .. #s.hand .. " con máximo " .. mx, 0) end
        for _, zone in ipairs({"hand", "deck", "discard"}) do
            for _, inst in ipairs(s[zone]) do
                if not C.byId[inst.id] then error(where .. ": carta desconocida " .. tostring(inst.id), 0) end
                if C.byId[inst.id].token == true then error(where .. ": ficha en " .. zone, 0) end
                seen(inst.uid, key .. "." .. zone)
            end
        end
        for l = 1, F.LANES do
            local u = s.lanes[l]
            if u then
                if F.hpOf(f, s, u) <= 0 then error(where .. ": criatura con vida real " .. F.hpOf(f, s, u) .. " en el carril " .. l .. " (" .. u.id .. ")", 0) end
                if u.atk < 0 then error(where .. ": ataque negativo", 0) end
                if not C.byId[u.id] then error(where .. ": criatura desconocida", 0) end
                seen(u.uid, key .. ".lane" .. l)
                local list = F.backupList(u)
                -- al salir un Refuerzo, los demás lo siguen detrás aunque su Formación sea menor; el máximo posible es 4
                if #list > 4 then error(where .. ": " .. #list .. " Refuerzos detrás de " .. u.id, 0) end
                if u.backup and u.backup ~= list[1] and (u.backups and u.backups[1] ~= u.backup) then error(where .. ": u.backup no es el primero", 0) end
                if (u.enamored or false) ~= F.isEnamored(f, s, l) then error(where .. ": u.enamored desfasado en " .. u.id, 0) end
            end
        end
        if #s.artifacts > F.ARTIFACTS then error(where .. ": demasiados artefactos", 0) end
    end
end

local function game(deckA, mazoA, deckB, mazoB, first, played)
        local f = newDuel(deckA, mazoA, deckB, mazoB, first)
    local order = first == "p" and {f.p, f.e} or {f.e, f.p}
    local guard = 0
    for _ = 1, 40 do
        for _, s in ipairs(order) do
            F.startTurn(f, s)
            if f.outcome then break end
            local before = {}
            for _, inst in ipairs(s.hand) do before[inst.uid] = inst.id end
            F.ai(f, s)
            if played then
                -- qué cartas se jugaron: las que estaban en la mano y ya no
                local still = {}
                for _, inst in ipairs(s.hand) do still[inst.uid] = true end
                for uid, id in pairs(before) do if not still[uid] then played[id] = (played[id] or 0) + 1 end end
            end
            if f.outcome then break end
            sane(f, "ronda " .. f.round .. " tras la IA de " .. s.key)
            local o = F.other(f, s)
            if F.hasInstant(f, o) then F.aiCards(f, o, 2, function(c) return c.instant end) end
            F.attackPhase(f, s)
            if f.outcome then break end
            sane(f, "ronda " .. f.round .. " tras el ataque de " .. s.key)
        end
        if f.outcome then break end
        f.round = f.round + 1
    end
    local res = f.outcome == "win" and "p" or f.outcome == "lose" and "e" or "tablas"
    return res, f.round
end

section("duelos bot contra bot", function()
    local byHouse = {{}, {}, {}, {}}
    local all = {}
    for _, c in ipairs(C.list) do
        local isNew = (c.suit < 4 and c.index >= 101 and c.index <= 134) or (c.suit == 4 and c.index >= 201 and c.index <= 218) or c.id == "s4_jester"
        if isNew then byHouse[c.suit][#byHouse[c.suit] + 1] = c.id; all[#all + 1] = c.id end
    end
    local basic = {"s1_1", "s1_2", "s1_3", "s2_1", "s2_2", "s2_4", "s3_1", "s3_2", "s3_4", "s4_1", "s4_4", "s4_12", "s1_4", "s3_12"}
    local function pick(list, n)
        local out, copies = {}, {}
        local tries = 0
        while #out < n and tries < 400 do
            tries = tries + 1
            local id = list[math.random(#list)]
            if (copies[id] or 0) < 2 then copies[id] = (copies[id] or 0) + 1; out[#out + 1] = id end
        end
        return out
    end
    local function mazo(house)
        local m = pick(house == 0 and all or byHouse[house], 22)
        for _, id in ipairs(pick(basic, 8)) do m[#m + 1] = id end
        return m
    end
    local heroOf = {"ember", "tide", "thorn", "eclipse", "starter"}
    local wins = {p = 0, e = 0, tablas = 0}
    local played = {}
    local nduels, maxround = 0, 0
    for _, hA in ipairs({0, 1, 2, 3, 4}) do
        for _, hB in ipairs({0, 1, 2, 3, 4}) do
            if hA <= hB then
                for k = 1, math.max(1, math.floor(NDUELS / 4)) do
                    local first = (k % 2 == 0) and "p" or "e"
                    local ok, res, rounds = pcall(game, heroOf[hA == 0 and 5 or hA], mazo(hA), heroOf[hB == 0 and 5 or hB], mazo(hB), first, played)
                    if not ok then error("duelo " .. hA .. " vs " .. hB .. " #" .. k .. ": " .. tostring(res), 0) end
                    wins[res] = (wins[res] or 0) + 1
                    nduels = nduels + 1
                    if rounds > maxround then maxround = rounds end
                end
            end
        end
    end
    local used, total = 0, 0
    for _, id in ipairs(all) do total = total + 1; if played[id] then used = used + 1 end end
    check(nduels >= 15, "se jugaron duelos")
    print(string.format("duelos bot contra bot: %d (gana p %d, e %d, tablas %d), rondas máx. %d; la IA jugó %d de %d cartas nuevas",
        nduels, wins.p, wins.e, wins.tablas, maxround, used, total))
    check(used >= total * .6, "la IA tiene que jugar la mayoría de las cartas nuevas (jugó " .. used .. " de " .. total .. ")")
    -- ningún mazo gana siempre: reparto de victorias razonable entre los dos lados
    check(wins.p > 0 and wins.e > 0, "los dos lados ganan alguna vez")
end)

if #failures > 0 then
    for _, m in ipairs(failures) do print("FALLO " .. m) end
    print(#failures .. " bloques con fallos (" .. nchecks .. " comprobaciones hechas)")
    os.exit(1)
end
print("CARTAS NUEVAS OK (" .. nchecks .. " comprobaciones)")
