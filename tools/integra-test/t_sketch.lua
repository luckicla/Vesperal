-- Sketch (BlackCard, Impresión): copia la criatura de enfrente con todo (mejoras, palabras clave, Refuerzos como copias de papel),
-- con 1 de vida y Prisa, y ataca en el acto; al morir sale su Refuerzo copiado (también de papel, 1 de vida); en blanco no ataca;
-- no copia a otro Sketch; espera en blanco hasta que algo se ponga delante.
local ROOT = (os.getenv("GAME") or "../../game"):gsub("/*$", "") .. "/"
package.path = ROOT .. "?.lua;" .. package.path
local C = require("data.cards")
local P = require("data.poker")
local F = require("logic.fight")
local events = {}
F.setEnv({emit = function(kind, d) events[#events + 1] = {kind = kind, d = d} end, wait = function() end})
local function evCount(kind) local n = 0; for _, e in ipairs(events) do if e.kind == kind then n = n + 1 end end; return n end
local fails, n = 0, 0
local function check(c, m) n = n + 1; if not c then fails = fails + 1; print("FALLO: " .. m) end end
local function side(key)
    return {key=key, hp=30, max=30, shield=0, mana=20, cap=20, turns=1, deck={}, hand={}, discard={}, lanes={}, artifacts={},
        poker={deck=P.baseDeck(), hand={}, discard={}, swapsLeft=0, used=false, bonus=0, played=0},
        mods=F.playerMods({deck="none", relics={}}), rule={}, spellsThisTurn=0, playsThisTurn=0, capBonus=0, rs={}}
end
local function fight()
    local f = {uid=100, round=1, active="p", noUndo=true, deaths=0, difficulty="Normal"}
    f.p, f.e = side("p"), side("e")
    for i = 1, 30 do f.p.deck[i] = {uid=i, id="s1_1", up=false}; f.e.deck[i] = {uid=50 + i, id="s2_1", up=false} end
    return f
end
local uidc = 1000
local function play(f, s, id, target)
    uidc = uidc + 1
    s.hand[#s.hand + 1] = {uid=uidc, id=id, up=false}
    s.mana = 50
    local ok, why = F.play(f, s, #s.hand, target)
    check(ok, "se juega " .. id .. " (" .. tostring(why) .. ")")
end

check(C.byId.s4_sketch and C.byId.s4_sketch.black and C.byId.s4_sketch.offlineOnly and C.byId.s4_sketch.cost == 3, "Sketch: BlackCard de 3, solo offline")

-- 1. Copia con todo y ataca en el acto
local f = fight()
play(f, f.e, "s1_115", {lane=1})                       -- Hermandad de la arena 3/5, Formación 3
play(f, f.e, "s1_25", {side="e", lane=1})              -- con un Refuerzo detrás
local src = f.e.lanes[1]; src.atk = src.atk + 7; src.sick = false; src.hp, src.max = 40, 40   -- +7 de mejora (y aguanta el golpe)
local atkSrc = F.attackOf(f, f.e, 1)
events = {}
f.active = "p"
play(f, f.p, "s4_sketch", {lane=1})
local sk = f.p.lanes[1]
check(sk and sk.id == "s1_115" and sk.sketch, "Sketch se convierte en la carta de enfrente")
check(sk.hp == 1 and sk.max == 1, "con 1 de vida")
check(sk.kw.haste, "y gana Prisa")
check(sk.atk == src.atk, "copia las mejoras (+7): " .. tostring(sk.atk) .. " / " .. tostring(src.atk))
local bl = F.backupList(sk)
check(#bl == 1 and bl[1].id == "s1_25" and bl[1].sketch, "copia los Refuerzos como copias de papel")
check(evCount("sketch_copy") == 1, "aviso a la pantalla (sketch_copy)")
check(f.e.lanes[1] == src and src.hp == 40 - atkSrc, "ataca al momento (" .. atkSrc .. " de daño): " .. tostring(src.hp))
check(not src.sketch, "la de enfrente no cambia")
-- 1b. Si la mata, sale el Refuerzo del rival y contraataca: Sketch (1 de vida) cae y sale SU Refuerzo de papel
local f2 = fight()
play(f2, f2.e, "s1_115", {lane=1}); play(f2, f2.e, "s1_25", {side="e", lane=1})
f2.e.lanes[1].atk = f2.e.lanes[1].atk + 7
f2.active = "p"; play(f2, f2.p, "s4_sketch", {lane=1})
check(f2.e.lanes[1] and f2.e.lanes[1].id == "s1_25" and not f2.e.lanes[1].sketch, "la mata y sale el Refuerzo del rival (normal)")
check(f2.p.lanes[1] and f2.p.lanes[1].id == "s1_25" and f2.p.lanes[1].sketch and f2.p.lanes[1].hp == 1, "el contraataque tumba a Sketch y sale su Refuerzo de papel")

-- 2. Al morir, sale su Refuerzo copiado (de papel, 1 de vida)
f.e.lanes[1].sick = false
f.active = "e"
F.attackPhase(f, f.e)
local nb = f.p.lanes[1]
check(nb and nb.id == "s1_25" and nb.sketch and nb.hp == 1, "muere y se transforma en su Refuerzo copiado (1 de vida)")

-- 3. En blanco espera, no ataca, y copia lo primero que se ponga delante (aunque no sea su turno)
local g = fight()
g.active = "p"
play(g, g.p, "s4_sketch", {lane=2})
local b = g.p.lanes[2]
check(b.id == "s4_sketch" and not b.sketch, "sin nada enfrente se queda en blanco")
b.sick = false
local hp0 = g.e.hp
F.attackPhase(g, g.p)
check(g.e.hp == hp0, "en blanco no ataca")
g.active = "e"
play(g, g.e, "s3_1", {lane=2})
check(g.p.lanes[2] and g.p.lanes[2].sketch and g.p.lanes[2].id == "s3_1", "copia lo que se pone delante en el turno del rival")

-- 4. No copia a otro Sketch
local h = fight()
h.active = "p"; play(h, h.p, "s4_sketch", {lane=3})
h.active = "e"; play(h, h.e, "s4_sketch", {lane=3})
check(h.p.lanes[3].id == "s4_sketch" and h.e.lanes[3].id == "s4_sketch", "dos Sketch frente a frente no se copian")

print(fails == 0 and ("SKETCH OK (" .. n .. " comprobaciones)") or ("FALLOS: " .. fails))
