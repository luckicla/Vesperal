-- Mecánicas de los refuerzos que actúan detrás, las parejas y los equipos nuevos, en el motor del juego (sin interfaz):
--   detrás (+ataque, palabra clave, al empezar el turno, al atacar), que se va al salir o al silenciar, la pareja
--   (bonificación juntos y efecto al caer), Eco combinado, equipos que pasan al Refuerzo, efectos nuevos (self_hurt,
--   rummage, pilfer) y que un Refuerzo viejo sigue igual. También pasa el estado por JSON (como el servidor).
-- Uso (desde tools/integra-test): texlua t_refuerzos.lua
local GAME = (os.getenv("GAME") or "../../game"):gsub("/*$", "")
package.path = GAME .. "/?.lua;" .. package.path
local F = require("logic.fight")
local C = require("data.cards")
local P = require("data.poker")
F.setEnv(nil)
local n = 0
local function check(c, m) n = n + 1; if not c then error("FALLA: " .. m, 2) end end

local function side(key)
    return {key=key, hp=30, max=30, shield=0, mana=20, cap=20, turns=1, deck={}, hand={}, discard={}, lanes={}, artifacts={},
        poker={deck=P.baseDeck(), hand={}, discard={}, swapsLeft=0, used=false, bonus=0, played=0},
        mods=F.playerMods({deck="none", relics={}}), rule={}, spellsThisTurn=0, playsThisTurn=0, capBonus=0, rs={}}
end
local function fight()
    math.randomseed(7)
    local f = {uid=100, round=1, active="p", noUndo=true}
    f.p, f.e = side("p"), side("e")
    for i = 1, 10 do f.p.deck[i] = {uid=i, id="s1_1", up=false}; f.e.deck[i] = {uid=50 + i, id="s2_1", up=false} end
    return f
end
local uidc = 1000
local function give(f, s, id, up) uidc = uidc + 1; s.hand[#s.hand+1] = {uid=uidc, id=id, up=up or false}; return #s.hand end
local function play(f, s, id, target, up)
    local hi = give(f, s, id, up)
    s.mana = 50
    local ok, why = F.play(f, s, hi, target)
    check(ok, "no se pudo jugar " .. id .. ": " .. tostring(why))
end
local function unit(f, s, id, lane) play(f, s, id, {lane=lane}); return s.lanes[lane] end
local function behindOf(f, s, id, lane) play(f, s, id, {side=s.key, lane=lane}) end
-- ida y vuelta por JSON (la Edge Function guarda el estado así entre acciones)
local J
do
    local srv = os.getenv("SRV")
    if srv then
        package.path = srv .. "/supabase/functions/_shared/lua/?.lua;" .. package.path
        local ok, m = pcall(require, "json")
        if ok then J = m end
    end
end
local function roundtrip(f)
    if not J then return f end
    return J.decode(J.encode(f))
end

-- 1) detrás: +1 de ataque mientras está detrás, y se va cuando el Refuerzo pasa delante
do
    local f = fight()
    local u = unit(f, f.p, "s1_44", 1)                 -- Herrero de ascuas 2/4
    check(F.attackOf(f, f.p, 1) == 2, "Herrero solo: 2")
    behindOf(f, f.p, "s1_48", 1)                       -- Aprendiz de fragua: detrás +1 de ataque
    check(F.attackOf(f, f.p, 1) == 3, "con Aprendiz detrás: 3")
    F.kill(f, f.p, 1)
    local nb = f.p.lanes[1]
    check(nb and nb.id == "s1_48" and F.attackOf(f, f.p, 1) == 1, "el Aprendiz ocupa el carril con su ataque, sin aura")
end
-- 2) Refuerzo viejo: nada cambia
do
    local f = fight()
    unit(f, f.p, "s1_44", 2)
    behindOf(f, f.p, "s1_25", 2)
    check(F.attackOf(f, f.p, 2) == 2 and not f.p.lanes[2].kw.haste, "Escudero de ceniza no da nada detrás")
end
-- 3) palabra clave detrás (Prisa) y pareja: bonificación juntos solo con su principal
do
    local f = fight()
    local u = unit(f, f.p, "s1_3", 1)                  -- Pájaro de ceniza
    behindOf(f, f.p, "s1_49", 1)                       -- Corneta de brasas: Prisa
    check(u.kw.haste, "Corneta da Prisa")
    local h = unit(f, f.p, "s1_44", 2)
    behindOf(f, f.p, "s1_45", 2)                       -- Hija del herrero detrás de su padre: +1 y Prisa
    check(F.attackOf(f, f.p, 2) == 3 and h.kw.haste, "pareja: +1 de ataque y Prisa")
    local o = unit(f, f.p, "s1_1", 3)
    behindOf(f, f.p, "s1_45", 3)                       -- la Hija detrás de otra: nada
    check(F.attackOf(f, f.p, 3) == 2, "Hija detrás de otra criatura: sin bonificación")
    -- al caer el padre: hereda sus palabras clave (Ira y la Prisa de la pareja) y gana +1/+1
    F.kill(f, f.p, 2)
    local nb = f.p.lanes[2]
    check(nb.id == "s1_45" and nb.kw.fury and nb.atk == 2 and nb.hp == 3, "Hija hereda Ira y gana +1/+1")
    -- la que no está con su pareja no dispara nada
    F.kill(f, f.p, 3)
    check(f.p.lanes[3].id == "s1_45" and not f.p.lanes[3].kw.fury and f.p.lanes[3].atk == 1, "sin pareja no hay herencia")
end
-- 4) Guardia de la Reina: al caer la Reina, 3 de daño a la criatura de enfrente (antes del contraataque)
do
    local f = fight()
    unit(f, f.p, "s1_46", 1)
    behindOf(f, f.p, "s1_47", 1)
    check(F.attackOf(f, f.p, 1) == 6, "Reina 5 + 1 de la pareja")
    unit(f, f.e, "s3_4", 1)                            -- Ciervo de espinas 3/6 enfrente
    local before = f.e.lanes[1].hp
    F.kill(f, f.p, 1)
    check(f.e.lanes[1].hp == before - 3, "3 de daño al de enfrente al caer la Reina")
end
-- 5) silencio: apaga el ataque de detrás, sus palabras clave y su efecto de turno
do
    local f = fight()
    unit(f, f.p, "s1_44", 1)
    behindOf(f, f.p, "s1_45", 1)
    f.p.lanes[1].hp = 2                                -- herida
    F.eclipseTrigger(f, f.e, 1, {"silence_front"})
    check(F.attackOf(f, f.p, 1) == 2 and not f.p.lanes[1].kw.haste, "silenciada: sin +1 ni Prisa")
    unit(f, f.p, "s3_44", 2)
    behindOf(f, f.p, "s3_48", 2)                       -- Raíz vigilante: roba si la de delante está herida
    f.p.lanes[2].hp = 1
    F.eclipseTrigger(f, f.e, 2, {"silence_front"})
    local hand = #f.p.hand
    F.startTurn(f, f.p)
    check(#f.p.hand == hand + 1, "solo el robo normal del turno (la Raíz silenciada no roba)")
end
-- 6) al empezar el turno: Raíz vigilante (si está herida) y Escudera (pierde 1 y roba 1, sin bajar de 1)
do
    local f = fight()
    unit(f, f.p, "s3_44", 1)
    behindOf(f, f.p, "s3_48", 1)
    local hand = #f.p.hand
    F.startTurn(f, f.p)
    check(#f.p.hand == hand + 1, "sin herida: solo el robo del turno")
    f.p.lanes[1].hp = f.p.lanes[1].hp - 1
    hand = #f.p.hand
    F.startTurn(f, f.p)
    check(#f.p.hand == hand + 2, "herida: robo del turno + 1")
    unit(f, f.p, "s1_44", 2)
    behindOf(f, f.p, "s1_51", 2)
    f.p.hp = 1
    hand = #f.p.hand
    F.startTurn(f, f.p)
    check(f.p.hp == 1, "self_hurt no baja de 1")
end
-- 7) al atacar: Atizador (1 al rival) y Antorcha del mensajero (roba solo el turno en que entra)
do
    local f = fight()
    f.e.hp = 30
    local u = unit(f, f.p, "s1_44", 1)
    behindOf(f, f.p, "s1_50", 1)
    play(f, f.p, "s1_54", {side="p", lane=1})          -- Antorcha: +1 y Prisa, roba al atacar el turno en que entró
    local hand = #f.p.hand
    F.attackPhase(f, f.p)
    -- ataque: 2 + 1 (Antorcha) = 3; + 1 del Atizador
    check(f.e.hp == 30 - 3 - 1, "Atizador + ataque: " .. f.e.hp)
    check(#f.p.hand == hand + 1, "Antorcha roba el turno en que entró")
    u.sick = false
    hand = #f.p.hand
    F.attackPhase(f, f.p)
    check(#f.p.hand == hand, "Antorcha ya no roba después")
end
-- 8) equipo que pasa al Refuerzo que ocupa el carril
do
    local f = fight()
    unit(f, f.p, "s3_44", 1)
    play(f, f.p, "s1_56", {side="p", lane=1})          -- Guantes de herrero +1/+1 (pasa)
    behindOf(f, f.p, "s1_25", 1)                       -- Escudero de ceniza 1/1
    F.kill(f, f.p, 1)
    local nb = f.p.lanes[1]
    check(nb.id == "s1_25" and nb.atk == 2 and nb.hp == 2 and nb.equips[1] == "s1_56", "los Guantes pasan al Escudero")
    unit(f, f.p, "s3_44", 2)
    play(f, f.p, "s1_56", {side="p", lane=2})
    F.kill(f, f.p, 2)
    check(f.p.lanes[2] == nil, "sin Refuerzo detrás no pasa a nadie")
end
-- 9) Eco + pareja: el principal vuelve a la mano una vez; la pareja hereda el Eco y vuelve una sola vez
do
    local f = fight()
    local h = unit(f, f.p, "s1_44", 1)
    h.kw.echo = true
    behindOf(f, f.p, "s1_45", 1)
    local hand = #f.p.hand
    F.kill(f, f.p, 1)
    check(#f.p.hand == hand + 1 and f.p.hand[#f.p.hand].id == "s1_44", "el Herrero vuelve a la mano por Eco")
    check(f.p.lanes[1].kw.echo, "la Hija hereda el Eco")
    hand = #f.p.hand
    F.kill(f, f.p, 1)
    check(#f.p.hand == hand + 1 and f.p.lanes[1] == nil, "la Hija vuelve a la mano una vez")
    local hi = #f.p.hand
    F.play(f, f.p, hi, {side="p", lane=1})             -- sin criatura delante: no se puede
    unit(f, f.p, "s1_1", 1)
    behindOf(f, f.p, "s1_45", 1)
    F.kill(f, f.p, 1)
    hand = #f.p.hand
    F.kill(f, f.p, 1)
    check(#f.p.hand == hand, "la copia que volvió por Eco ya no vuelve")
end
-- 10) hechizos nuevos: rummage (descarta la elegida y roba) y pilfer
do
    local f = fight()
    local keep = give(f, f.p, "s2_1")
    local target = f.p.hand[keep].uid
    local hi = give(f, f.p, "s1_62")                   -- Quemar las naves: descarta otra y roba 2
    local hand = #f.p.hand
    f.p.mana = 50
    check(F.play(f, f.p, hi, {handUid=target}), "Quemar las naves")
    check(#f.p.hand == hand - 2 + 2 and f.p.discard[#f.p.discard - 1].uid == target, "descarta la elegida y roba 2")
    local deck = #f.e.deck
    play(f, f.p, "s4_107", nil)
    check(#f.e.deck == deck - 1, "Hurto a la luz de la luna roba 1 del mazo rival")
end
-- 11) la IA prefiere poner el Refuerzo detrás de su pareja
do
    local f = fight()
    unit(f, f.e, "s1_1", 1)
    unit(f, f.e, "s1_44", 3)
    local hi = give(f, f.e, "s1_45")
    local best, bt
    for _, t in ipairs(F.targets(f, f.e, hi)) do
        local s = F.scorePlay(f, f.e, f.e.hand[hi], t)
        if not best or s > best then best, bt = s, t end
    end
    check(bt and bt.lane == 3, "la IA elige el carril del Herrero")
end
-- 12) JSON: el estado con Refuerzo, pareja y equipos que pasan sobrevive a la ida y vuelta y sigue funcionando
do
    local f = fight()
    unit(f, f.p, "s3_44", 1)
    play(f, f.p, "s3_58", {side="p", lane=1})          -- Coraza de corteza (pasa)
    behindOf(f, f.p, "s3_45", 1)                       -- Cría de loba, pareja
    f = roundtrip(f)
    check(F.attackOf(f, f.p, 1) == 3 + 2 + 1, "ataque con Coraza y pareja tras JSON")
    F.kill(f, f.p, 1)
    local nb = f.p.lanes[1]
    -- Cría 1/1 Crece: +2/+2 de la pareja, +2/+4 de la Coraza, hereda Espinas
    check(nb.id == "s3_45" and nb.atk == 5 and nb.hp == 7 and nb.kw.thorns and nb.kw.grow, "Cría tras JSON: " .. nb.atk .. "/" .. nb.hp)
end
print("REFUERZOS OK (" .. n .. " comprobaciones" .. (J and ", con JSON" or ", sin JSON: falta SRV") .. ")")
