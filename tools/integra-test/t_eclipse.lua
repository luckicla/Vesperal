-- Pruebas de la gran ampliación de la Casa de Eclipse («cartas sombrías», s4_51 ... s4_101).
--   1) cada carta nueva se juega en varios tableros (vacíos, llenos, con Acecho/Égida/fichas, mazo vacío, mano llena)
--      sobre cada objetivo posible, para los dos lados, y después se juega un turno completo de cada uno (Al desvelarse,
--      cada turno, al morir...). Se comprueban invariantes del estado: sin errores, sin uids repetidos, mano <= 7...
--   2) la IA (F.scorePlay) tiene que jugar cada carta en algún tablero razonable.
--   3) partidas IA contra IA con mazos que llevan todas las cartas nuevas (reglas del duelo online: dos lados simétricos,
--      ventana de instantáneos antes del ataque rival).
--   4) equilibrio: tasa de victoria de mazos de Eclipse (el de siempre y uno nuevo) contra las demás barajas, y de cada carta
--      nueva metida en el mazo de Eclipse de siempre (dos copias), comparada con el mazo sin ella.
-- Uso (desde tools/integra-test):  texlua t_eclipse.lua [partidas_equilibrio=60] [partidas_por_carta=40]
--   (también vale luajit, más rápido; GAME=<carpeta game/> para otro checkout)
local ROOT = (os.getenv("GAME") or "../../game"):gsub("/*$", "") .. "/"
package.path = ROOT .. "?.lua;" .. package.path
local C = require("data.cards")
local P = require("data.poker")
local K = require("data.content")
local F = require("logic.fight")

local NBAL = tonumber(arg and arg[1] or "") or 60
local NCARD = tonumber(arg and arg[2] or "") or 40
math.randomseed(20261207)

local NEW = {}
for _, c in ipairs(C.list) do
    if c.suit == 4 and c.index >= 51 and c.index <= 120 and not c.mod then NEW[#NEW + 1] = c.id end
end
assert(#NEW >= 40, "faltan cartas nuevas: " .. #NEW)

local fails = {}
local function fail(msg) fails[#fails + 1] = msg end

-- Datos de cada carta ----------------------------------------------------------------------------
local TERMS_OK = {}
for k in pairs(C.terms or {}) do TERMS_OK[k] = true end
local Lang = require("idioma")
Lang.set("en")
for _, id in ipairs(NEW) do
    local c = C.byId[id]
    if not c.artOf or not C.byId[c.artOf] or C.byId[c.artOf].suit ~= 4 then fail(id .. ": sin ilustración provisional de Eclipse (artOf)") end
    if c.type ~= "unit" and c.type ~= "reinforce" and c.text == "" then fail(id .. ": sin texto") end
    for _, t in ipairs(c.terms or {}) do if not TERMS_OK[t] then fail(id .. ": término desconocido " .. t) end end
    -- traducción: nombre, texto y ambientación tienen que estar en el diccionario inglés
    for _, k in ipairs({"name", "text", "flavor"}) do
        local s = c[k]
        if s and s ~= "" and Lang.tr(s) == s then fail(id .. ": sin traducir (" .. k .. "): " .. s) end
    end
    if c.type == "spell" and c.v and not c.uv then fail(id .. ": falta uv") end
end
for k, t in pairs(C.terms) do
    if Lang.tr(t.name) == t.name and t.name ~= "Combo" then fail("término sin traducir: " .. t.name) end
    if Lang.tr(t.text) == t.text then fail("término sin traducir: " .. t.text) end
end
Lang.set("es")

-- Duelo simétrico (como el del servidor: game/online y supabase/functions/_shared/lua/headless.lua) ---------------
local PVP_ENEMY = {id = "pvp", act = 1, kind = "duel", name = "pvp", hp = 1, deck = {}, rule = {}}
local function buildSide(deckId, mazo, hp)
    local hero = K.deckById[deckId] or K.deckById.starter
    local cards = {}
    for _, id in ipairs(mazo) do cards[#cards + 1] = {id = id, up = false} end
    local poker = P.deckById.clasica.build()
    if hero.suit then for _, r in ipairs({8, 10, 12, 14}) do poker[#poker + 1] = {r = r, s = hero.suit} end end
    for i, c in ipairs(poker) do c.pid = i end
    hp = hp or hero.hp
    local run = {deck = hero.id, pokerDeck = "clasica", cards = cards, hp = hp, max = hp, relics = {}, poker = poker, mode = "pvp"}
    local f = F.new(run, PVP_ENEMY, "Normal", nil)
    return f.p
end

local function newFight(deckA, mazoA, deckB, mazoB, first, hp)
    local fp, fe = buildSide(deckA, mazoA, hp), buildSide(deckB, mazoB, hp)
    fp.key, fe.key = "p", "e"
    local shift = 10000
    for _, list in ipairs({fe.deck, fe.hand, fe.discard}) do
        for _, inst in ipairs(list) do inst.uid = inst.uid + shift end
    end
    local f = {uid = shift * 3, round = 1, active = first or "p", enemyId = "pvp", first = first or "p", difficulty = "Normal"}
    f.p, f.e = fp, fe
    F.draw(f, (first or "p") == "p" and fe or fp, true)
    return f
end

local function deepcopy(v, seen)
    if type(v) ~= "table" then return v end
    seen = seen or {}
    if seen[v] then return seen[v] end
    local o = {}
    seen[v] = o
    for k, x in pairs(v) do o[deepcopy(k, seen)] = deepcopy(x, seen) end
    return o
end

-- Invariantes del estado
local function check(f, where)
    local uids = {}
    local function seenUid(u, what)
        if u == nil then fail(where .. ": " .. what .. " sin uid"); return end
        if uids[u] then fail(where .. ": uid repetido " .. tostring(u) .. " (" .. what .. " y " .. uids[u] .. ")") end
        uids[u] = what
    end
    for _, key in ipairs({"p", "e"}) do
        local s = f[key]
        if type(s.hp) ~= "number" or s.hp ~= s.hp then fail(where .. ": vida rara") end
        if #s.hand > F.HAND then fail(where .. ": mano de " .. #s.hand) end
        if s.mana < 0 then fail(where .. ": maná negativo") end
        for _, zone in ipairs({"hand", "deck", "discard"}) do
            for _, inst in ipairs(s[zone]) do
                if not C.byId[inst.id] then fail(where .. ": carta desconocida " .. tostring(inst.id)) end
                if C.byId[inst.id] and C.byId[inst.id].token == true then fail(where .. ": ficha en " .. zone) end
                seenUid(inst.uid, key .. "." .. zone)
            end
        end
        for l = 1, F.LANES do
            local u = s.lanes[l]
            if u then
                if u.hp <= 0 then fail(where .. ": criatura con " .. u.hp .. " de vida en el carril " .. l) end
                if u.atk < 0 then fail(where .. ": ataque negativo") end
                if not C.byId[u.id] then fail(where .. ": criatura desconocida") end
                seenUid(u.uid, key .. ".lane" .. l)
            end
        end
        if #s.artifacts > F.ARTIFACTS then fail(where .. ": demasiados artefactos") end
    end
end

-- Pone una criatura en un carril (como makeUnit, sin «al entrar»)
local function put(f, side, id, lane, opts)
    local c = C.byId[id]
    f.uid = f.uid + 1
    local kw = {}
    for k, v in pairs(c.kw) do kw[k] = v end
    local u = {uid = f.uid, id = id, up = false, atk = c.atk, hp = c.hp, max = c.hp, kw = kw, sick = false, stun = false,
        aegis = kw.aegis or false}
    for k, v in pairs(opts or {}) do u[k] = v end
    side.lanes[lane] = u
    return u
end
local function inst(f, id, up)
    f.uid = f.uid + 1
    return {uid = f.uid, id = id, up = up or false}
end

-- IA genérica (la de F.ai, para cualquier lado) ------------------------------------------------------
local function aiCards(f, side, limit, onlyInstant, minScore)
    local played = {}
    for _ = 1, limit or 6 do
        local best, bi, bt
        for i, it in ipairs(side.hand) do
            if (not onlyInstant or F.isInstant(it)) and F.costOf(f, side, it) <= side.mana then
                for _, t in ipairs(F.targets(f, side, i)) do
                    local s = F.scorePlay(f, side, it, t)
                    if not best or s > best then best, bi, bt = s, i, (not t.none) and t or nil end
                end
            end
        end
        if not bi or best < (minScore or .8) then break end
        local id = side.hand[bi].id
        local ok = F.play(f, side, bi, bt)
        if not ok then break end
        played[#played + 1] = id
        if f.outcome then break end
    end
    return played
end

local function aiTurn(f, side, stats)
    local p = side.poker
    local res = P.evaluate(p.hand)
    if res and res.order <= 2 and p.swapsLeft > 0 then
        local swap = P.suggestSwap(p.hand, nil)
        if #swap > 0 then F.pokerSwap(f, side, swap) end
    end
    F.pokerPlay(f, side)
    if f.outcome then return end
    local played = aiCards(f, side, 6)
    if stats then for _, id in ipairs(played) do stats[id] = (stats[id] or 0) + 1 end end
end

-- Partida IA contra IA. Devuelve "p", "e" o "draw".
local function game(deckA, mazoA, deckB, mazoB, first, stats)
    local f = newFight(deckA, mazoA, deckB, mazoB, first)
    local order = first == "p" and {f.p, f.e} or {f.e, f.p}
    for _ = 1, 40 do
        for _, s in ipairs(order) do
            F.startTurn(f, s)
            if f.outcome then break end
            aiTurn(f, s, stats)
            if f.outcome then break end
            -- ventana de instantáneos del otro lado antes del ataque
            local o = F.other(f, s)
            if F.hasInstant(f, o) then
                local played = aiCards(f, o, 2, true, 1.2)
                if stats then for _, id in ipairs(played) do stats[id] = (stats[id] or 0) + 1 end end
                if f.outcome then break end
            end
            F.attackPhase(f, s)
            if f.outcome then break end
        end
        if f.outcome then break end
        f.round = f.round + 1
    end
    check(f, "partida " .. deckA .. "/" .. deckB)
    if f.outcome == "win" then return "p" elseif f.outcome == "lose" then return "e" end
    return "draw"
end

-- 1) y 2): cada carta en varios tableros ---------------------------------------------------------------
local FILLER = {"s4_1", "s4_4", "s4_2", "s4_12", "s1_1", "s2_2", "s3_2", "s4_7", "s4_14", "s1_5"}
local scenarios = {
    {name = "vacío"},
    {name = "lleno", p = {"s4_7", "s3_4", "t_sombra"}, e = {"s1_4", "s2_2", "s4_31", "s3_6"}, ekw = {[3] = {stealth = true}}},
    {name = "uno contra tres", p = {"s4_1"}, e = {"s1_8", "s3_8", "s4_6"}},
    {name = "Égida y fichas", p = {"t_sombra", "s2_2", "s4_41", "s4_7"}, e = {"s2_11", "t_chispa", "s3_1"}},
    {name = "mazo vacío", p = {"s3_2"}, e = {"s1_2"}, emptyDeck = true},
    {name = "mano llena", p = {"s4_4", "s1_3"}, e = {"s2_4", "s1_23"}, fullHand = true},
    {name = "descarte con criaturas", p = {"s4_12"}, e = {"s4_13"}, discard = {"s4_10", "s1_4", "s4_2", "s3_10"}},
    {name = "poco maná", p = {"t_sombra", "s4_1", "s3_2"}, e = {"s1_4"}, mana = 2, extra = {"s4_6", "s4_10"}},
    {name = "enjambre rival", p = {"s4_6"}, e = {"t_chispa", "s1_1", "s3_1", "t_brote"}},
}

local aiPlayed = {}
local function setupScenario(sc, id, holder)
    local f = newFight("eclipse", FILLER, "starter", FILLER, holder)
    f.active = holder
    local me, foe = f[holder], f[holder == "p" and "e" or "p"]
    for i, cid in ipairs(sc.p or {}) do put(f, me, cid, i) end
    for i, cid in ipairs(sc.e or {}) do put(f, foe, cid, i, sc.ekw and sc.ekw[i] and {kw = sc.ekw[i]} or nil) end
    if sc.ekw then for l, kw in pairs(sc.ekw) do if foe.lanes[l] then for k, v in pairs(kw) do foe.lanes[l].kw[k] = v end end end end
    -- algún herido para Ejecución y similares
    if foe.lanes[1] then foe.lanes[1].hp = math.max(1, foe.lanes[1].hp - 1) end
    if sc.emptyDeck then me.deck, me.discard, foe.deck, foe.discard = {}, {}, {}, {} end
    for _, cid in ipairs(sc.discard or {}) do me.discard[#me.discard + 1] = inst(f, cid) end
    me.hand = {inst(f, id)}
    local extra = sc.fullHand and 6 or 2
    for i = 1, extra do me.hand[#me.hand + 1] = inst(f, FILLER[i]) end
    for _, cid in ipairs(sc.extra or {}) do me.hand[#me.hand + 1] = inst(f, cid) end
    me.mana, me.cap, me.turns = sc.mana or 9, 8, 6
    foe.turns = 6
    f.round = 6
    return f, me, foe
end

local plays = 0
for _, id in ipairs(NEW) do
    for _, sc in ipairs(scenarios) do
        for _, holder in ipairs({"p", "e"}) do
            local f0, me0 = setupScenario(sc, id, holder)
            local hi = 1
            local targets = F.costOf(f0, me0, me0.hand[hi]) <= me0.mana and F.targets(f0, me0, hi) or {}
            for ti, t in ipairs(targets) do
                local f = deepcopy(f0)
                local me = f[holder]
                local where = id .. " · " .. sc.name .. " · " .. holder .. " · objetivo " .. ti
                local ok, err = pcall(function()
                    local tt = (not t.none) and t or nil
                    local played, why = F.play(f, me, hi, tt)
                    if not played then fail(where .. ": no se pudo jugar (" .. tostring(why) .. ")") end
                    check(f, where .. " (tras jugar)")
                    plays = plays + 1
                    -- un turno completo de cada lado: ataques (Al desvelarse), cada turno, al morir...
                    local foe = F.other(f, me)
                    if not f.outcome then F.attackPhase(f, me) end
                    if not f.outcome then F.startTurn(f, foe) end
                    if not f.outcome then f.active = foe.key; aiTurn(f, foe) end
                    if not f.outcome then F.attackPhase(f, foe) end
                    if not f.outcome then F.startTurn(f, me) end
                    if not f.outcome then f.active = me.key; aiTurn(f, me) end
                    if not f.outcome then F.attackPhase(f, me) end
                    check(f, where .. " (tras dos turnos)")
                end)
                if not ok then fail(where .. ": ERROR " .. tostring(err)) end
            end
            -- ¿la IA la juega en este tablero?
            local f = deepcopy(f0)
            local ok, err = pcall(function()
                local played = aiCards(f, f[holder], 6)
                for _, pid in ipairs(played) do if pid == id then aiPlayed[id] = (aiPlayed[id] or 0) + 1 end end
                check(f, id .. " · IA · " .. sc.name)
                -- instantáneos: también en la ventana del turno rival (antes de que ataquen sus criaturas)
                if C.byId[id].instant then
                    local g = deepcopy(f0)
                    g.active = holder == "p" and "e" or "p"
                    local rp = aiCards(g, g[holder], 2, true, 1.2)
                    for _, pid in ipairs(rp) do if pid == id then aiPlayed[id] = (aiPlayed[id] or 0) + 1 end end
                    check(g, id .. " · IA (turno rival) · " .. sc.name)
                end
            end)
            if not ok then fail(id .. " · IA · " .. sc.name .. ": ERROR " .. tostring(err)) end
        end
    end
end
local never = {}
for _, id in ipairs(NEW) do if not aiPlayed[id] then never[#never + 1] = id .. " (" .. C.byId[id].name .. ")" end end
if #never > 0 then fail("la IA nunca juega: " .. table.concat(never, ", ")) end
print(string.format("1-2) %d cartas nuevas, %d jugadas en tableros de prueba; la IA juega %d de %d", #NEW, plays, #NEW - #never, #NEW))

-- Motor: comprobaciones concretas de los efectos nuevos ------------------------------------------------
do
    -- Augurio: roba la de más coste de las n primeras y el resto va al fondo
    local f = newFight("eclipse", FILLER, "starter", FILLER, "p")
    local p = f.p
    p.hand = {}
    p.deck = {inst(f, "s4_1"), inst(f, "s4_2"), inst(f, "s4_10"), inst(f, "s4_1"), inst(f, "s4_6")}
    -- arriba (el final): s4_6 (7), s4_1 (1), s4_10 (6)
    F.foresee(f, p, 3)
    assert(p.hand[1].id == "s4_6", "Augurio no robó la más cara")
    assert(#p.deck == 4 and p.deck[#p.deck].id == "s4_2", "Augurio no bajó las demás al fondo")
    -- Silencio: sin efecto al morir
    local u = put(f, f.e, "s4_7", 1)
    local hand0 = #f.e.hand
    p.hand = {inst(f, "s4_60")}
    p.mana = 5; f.active = "p"
    assert(F.play(f, p, 1, {side = "e", lane = 1}))
    assert(u.mute and next(u.kw) == nil, "Silencio no quitó las habilidades")
    F.kill(f, f.e, 1)
    assert(#f.e.hand == hand0, "El Loco silenciado robó al morir")
    -- Combo
    p.hand = {inst(f, "s4_2"), inst(f, "s4_66")}
    p.mana = 9
    p.playsThisTurn = 0
    assert(F.play(f, p, 1))
    assert(F.play(f, p, 1, {lane = 2}))
    assert(p.lanes[2].atk == 4 and p.lanes[2].hp == 4, "Combo no dio +2/+2")
    -- Copia fugaz: no vuelve al descarte
    p.hand = {inst(f, "s4_74"), inst(f, "s4_14")}
    p.mana = 9
    local target = p.hand[2].uid
    assert(F.play(f, p, 1, {handUid = target}))
    assert(#p.hand == 2 and p.hand[2].ghost, "Eco del vacío no creó la copia fugaz")
    local disc = #p.discard
    assert(F.play(f, p, 2))
    assert(#p.discard == disc, "La copia fugaz volvió al descarte")
    -- Luna creciente: +1 de maná máximo el resto del duelo
    p.hand = {inst(f, "s4_73")}
    p.mana = 9
    local cap0 = p.capBonus
    assert(F.play(f, p, 1))
    assert(p.capBonus == cap0 + 1)
    F.startTurn(f, p)
    assert(p.cap == math.min(8, p.turns + 1) + p.mods.startCap + p.capBonus, "Luna creciente no subió el maná máximo")
    -- Al desvelarse (La Sombra del Tahúr): se queda la criatura de enfrente y golpea al rival
    local g = newFight("eclipse", FILLER, "starter", FILLER, "p")
    g.p.lanes, g.e.lanes = {}, {}
    put(g, g.p, "s4_101", 1)
    put(g, g.e, "s3_4", 1)
    local hp0 = g.e.hp
    F.attackPhase(g, g.p)
    assert(not g.e.lanes[1] and g.p.lanes[2] and g.p.lanes[2].id == "s3_4", "La Sombra del Tahúr no robó la criatura")
    assert(g.e.hp == hp0 - 4, "La Sombra del Tahúr no golpeó al rival")
    print("   comprobaciones del motor: ok")
end

-- 3) partidas IA contra IA con todas las cartas nuevas ---------------------------------------------------
local playedStats = {}
local errors = 0
local pool = {}
for _, id in ipairs(NEW) do pool[#pool + 1] = id end
for g = 1, 120 do
    local mazo = {}
    for i = 1, 16 do mazo[i] = pool[((g * 7 + i * 13) % #pool) + 1] end
    for i = 1, 4 do mazo[#mazo + 1] = FILLER[i] end
    local opp = ({"starter", "ember", "tide", "thorn", "eclipse"})[g % 5 + 1]
    local ok, err = pcall(game, "eclipse", mazo, opp, K.deckById[opp].cards, g % 2 == 0 and "p" or "e", playedStats)
    if not ok then errors = errors + 1; fail("partida " .. g .. ": ERROR " .. tostring(err)) end
end
local unplayed = {}
for _, id in ipairs(NEW) do if not playedStats[id] then unplayed[#unplayed + 1] = id end end
print(string.format("3) 120 partidas IA contra IA con las cartas nuevas: %d errores; cartas nunca jugadas: %s", errors,
    #unplayed == 0 and "ninguna" or table.concat(unplayed, ", ")))

-- 4) equilibrio ---------------------------------------------------------------------------------------
local OPP = {"starter", "ember", "tide", "thorn"}
local function winrate(deckId, mazo, n)
    local w, total = 0, 0
    local per = {}
    for _, opp in ipairs(OPP) do
        local ww = 0
        for i = 1, n do
            local first = i % 2 == 0 and "p" or "e"
            local r = game(deckId, mazo, opp, K.deckById[opp].cards, first)
            if r == "p" then ww = ww + 1 elseif r == "draw" then ww = ww + .5 end
        end
        per[opp] = ww / n
        w, total = w + ww, total + n
    end
    return w / total, per
end
local function fmt(per)
    local t = {}
    for _, o in ipairs(OPP) do t[#t + 1] = string.format("%s %2.0f%%", o, per[o] * 100) end
    return table.concat(t, " · ")
end

local base = K.deckById.eclipse.cards
local NUEVO = {"s4_51", "s4_51", "s4_53", "s4_54", "s4_52", "s4_59", "s4_58", "s4_60", "s4_65", "s4_66", "s4_68", "s4_80",
    "s4_70", "s4_78", "s4_61", "s4_89", "s4_87"}
print("4) equilibrio (" .. NBAL .. " partidas contra cada baraja, empezando la mitad cada uno):")
local results = {}
for _, d in ipairs({{"Eclipse de siempre", "eclipse", base}, {"Eclipse con cartas sombrías", "eclipse", NUEVO},
                    {"Mesa lunar", "starter", K.deckById.starter.cards}, {"Corte de brasas", "ember", K.deckById.ember.cards}}) do
    local wr, per = winrate(d[2], d[3], NBAL)
    results[d[1]] = wr
    print(string.format("   %-28s %5.1f%%   (%s)", d[1], wr * 100, fmt(per)))
end
local wrNew = results["Eclipse con cartas sombrías"]
if wrNew > .72 or wrNew < .28 then fail(string.format("mazo de cartas sombrías desequilibrado: %.0f%%", wrNew * 100)) end

-- cada carta nueva x2 en el mazo de Eclipse de siempre (sustituye dos cartas de otras Casas)
if NCARD > 0 then
    local baseWr = winrate("eclipse", base, NCARD * 2)
    print(string.format("   cada carta nueva x2 en «Velo del eclipse» (base %.1f%%, %d partidas por carta):", baseWr * 100, NCARD * 4))
    local rows = {}
    -- referencias: cartas que ya existían, para comparar cada rareza y coste
    local REF = {"s4_12", "s2_5", "s4_5", "s4_10", "s4_6", "s4_9", "s4_13", "s4_20", "s2_6", "s1_10", "s3_7", "s4_16", "s4_25", "s2_15"}
    local list = {}
    for _, id in ipairs(NEW) do list[#list + 1] = id end
    for _, id in ipairs(REF) do list[#list + 1] = id end
    local isRef = {}
    for _, id in ipairs(REF) do isRef[id] = true end
    for _, id in ipairs(list) do
        local mazo = {}
        local replaced = 0
        for _, cid in ipairs(base) do
            if replaced < 2 and C.byId[cid].suit ~= 4 then replaced = replaced + 1; mazo[#mazo + 1] = id
            else mazo[#mazo + 1] = cid end
        end
        local wr = winrate("eclipse", mazo, NCARD)
        rows[#rows + 1] = {id = id, wr = wr, ref = isRef[id]}
    end
    table.sort(rows, function(a, b) return a.wr > b.wr end)
    for _, r in ipairs(rows) do
        local c = C.byId[r.id]
        local d = (r.wr - baseWr) * 100
        local flag = r.ref and "  (referencia: carta que ya existía)" or ""
        print(string.format("     %-7s %-30s R%d c%d  %5.1f%%  (%+5.1f)%s", r.id, c.name, c.rarity, c.cost, r.wr * 100, d, flag))
    end
end

if #fails > 0 then
    print("FALLOS (" .. #fails .. "):")
    for i = 1, math.min(#fails, 60) do print("  " .. fails[i]) end
    os.exit(1)
end
print("t_eclipse: todo bien")
