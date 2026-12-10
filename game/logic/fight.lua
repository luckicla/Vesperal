-- Reglas del duelo. Las funciones avisan a la interfaz con E.emit(...) y
-- esperan con E.wait(segundos) para que cada golpe se vea. Sin interfaz, no esperan.
local C = require("data.cards")
local P = require("data.poker")
local F = {}

local quiet = {emit=function() end, wait=function() end}
local E = quiet
function F.setEnv(env) E = env or quiet end

local random = (love and love.math and love.math.random) or math.random
-- Azar del duelo: con la semilla de la expedición el duelo tiene su propio generador (semilla + nodo),
-- cuyo estado se guarda en f.rngState. Sin él (partidas viejas, pruebas) se usa el azar de siempre.
local fightRng, fightGen
F.rngCount = 0     -- cuántas veces se ha usado el azar (deshacer: una jugada que tira dados no se puede devolver)
F.random = function(...)
    F.rngCount = F.rngCount + 1
    if fightGen then
        local v = fightGen:random(...)
        fightRng.rngState = fightGen:getState()
        return v
    end
    return random(...)
end
-- Enlaza el generador del duelo f (a partir de f.rngState); sin duelo o sin estado, lo suelta.
function F.bindRng(f)
    fightRng, fightGen = nil, nil
    if f and type(f.rngState) == "string" and love and love.math and love.math.newRandomGenerator then
        local gen = love.math.newRandomGenerator()
        if pcall(gen.setState, gen, f.rngState) then fightRng, fightGen = f, gen end
    end
end

local function shuffle(t)
    for i = #t, 2, -1 do
        local j = F.random(i)
        t[i], t[j] = t[j], t[i]
    end
end
F.shuffle = shuffle

local function other(f, side) return side.key == "p" and f.e or f.p end
F.other = other
F.HAND = 7
F.LANES = 4
F.ARTIFACTS = 3

local function newUid(f) f.uid = f.uid + 1; return f.uid end

-- Modificadores del jugador a partir de la baraja y las reliquias.
function F.playerMods(run)
    local m = {suit={0,0,0,0}, pokerBonus=0, swaps=1, startShield=0, startCap=0, unitAtk=0, unitHp=0,
        thorns=false, firstPoker=0, spellDiscount=false, extraDraw=0, lowBonus=false, phoenix=false,
        -- reliquias nuevas
        relay=0, prism=false, cup=false, jester=false, bloodSeal=false, manaCarry=false, sentinel=false,
        faceDown=false, twoHands=0, fourChairs=false, charge=false}
    local deck = run.deck
    if deck == "ember" then m.suit[1] = m.suit[1] + 1
    elseif deck == "tide" then m.startShield = m.startShield + 8
    elseif deck == "thorn" then m.unitHp = m.unitHp + 1
    elseif deck == "eclipse" then m.swaps = m.swaps + 1; m.startCap = m.startCap + 1 end
    local has = {}
    for _, id in ipairs(run.relics or {}) do has[id] = true end
    if has.brasa then m.suit[1] = m.suit[1] + 1 end
    if has.sal then m.suit[2] = m.suit[2] + 1 end
    if has.semilla then m.suit[3] = m.suit[3] + 1 end
    if has.aguja then m.suit[4] = m.suit[4] + 1 end
    if has.dado then m.swaps = m.swaps + 1 end
    if has.marcada then m.firstPoker = 3 end
    if has.reloj then m.startCap = m.startCap + 1 end
    if has.corona then m.thorns = true end
    if has.farol then m.startShield = m.startShield + 6 end
    if has.lente then m.spellDiscount = true end
    if has.estandarte then m.unitAtk = m.unitAtk + 1 end
    if has.grimorio then m.extraDraw = 1 end
    if has.comodin then m.lowBonus = true end
    if has.pluma and not run.phoenixUsed then m.phoenix = true end
    -- reliquias nuevas
    if has.hucha then m.startShield = m.startShield + math.min(8, math.floor((run.fichas or 0) / 25)) end
    if has.testigo then m.relay = 2 end
    if has.vidriera then m.prism = true end
    if has.cubilete then m.cup = true end
    if has.cascabel then m.jester = true end
    if has.sello then m.bloodSeal = true end
    if has.frasco then m.manaCarry = true end
    if has.centinela then m.sentinel = true end
    if has.boca_abajo then m.faceDown = true end
    if has.venda then m.twoHands = 3 end
    if has.cuatro_sillas then m.fourChairs = true end
    if has.cuerno then m.charge = true end
    return m
end

-- Aviso visual de una reliquia (la interfaz lo pinta como banner o texto flotante). Solo para el jugador.
-- d: {msg=texto, sub=subtítulo (banner), lane=carril, hero=true, poker=true}
local function relicFx(side, id, d)
    if side.key ~= "p" then return end
    d.id = id
    d.side = side.key
    E.emit("relic", d)
end
local function rsOf(side)
    side.rs = side.rs or {}
    return side.rs
end

local function newSide(f, key, hp, max, cards, pokerDeck, mods, rule)
    local deck = {}
    for _, c in ipairs(cards) do
        deck[#deck+1] = {uid=newUid(f), id=c.id, up=c.up or false}
    end
    shuffle(deck)
    local pd = {}
    for _, c in ipairs(pokerDeck) do pd[#pd+1] = {r=c.r, s=c.s, mod=c.mod, pid=c.pid, st=c.st} end
    shuffle(pd)
    return {key=key, hp=hp, max=max, shield=0, mana=0, cap=0, turns=0,
        deck=deck, hand={}, discard={}, lanes={}, artifacts={},
        poker={deck=pd, hand={}, discard={}, swapsLeft=0, used=false, bonus=0, played=0},
        mods=mods, rule=rule or {}, spellsThisTurn=0, playsThisTurn=0, capBonus=0, rs={}}
end

-- run: estado de la expedición; enemy: definición del rival.
function F.new(run, enemy, difficulty, rngState)
    local f = {uid=0, round=1, active="p", enemyId=enemy.id, outcome=nil, tutorial=run.tutorial, rngState=rngState}
    F.bindRng(f)
    local pcards = {}
    for _, c in ipairs(run.cards) do pcards[#pcards+1] = c end
    local ecards = {}
    local upgrade = (enemy.act or 1) >= 3
    for _, id in ipairs(enemy.deck) do ecards[#ecards+1] = {id=id, up=upgrade and F.random() < .3} end
    local scale = difficulty == "Aprendiz" and .75 or difficulty == "Experto" and 1.2 or .95
    if (enemy.act or 1) == 1 and run.mode ~= "infinito" then scale = scale * (enemy.kind == "boss" and .9 or .85) end
    local ehp = math.floor(enemy.hp * scale + .5)
    local emods = F.playerMods({deck="none", relics={}})
    f.p = newSide(f, "p", run.hp, run.max, pcards, run.poker, F.playerMods(run), {})
    -- Cascabel de bufón: un Comodín extra (solo en este duelo) mezclado en la baraja de póker
    if f.p.mods.jester then
        local pd = f.p.poker.deck
        table.insert(pd, F.random(1, #pd + 1), {r=14, s=4, mod="wild", st=run.pokerDeck})
    end
    -- cada rival tiene su propia baraja de póker
    local act = enemy.act or 1
    local epd = enemy.poker or (enemy.kind == "boss" and (act == 1 and "embrujada" or "maldita"))
        or (enemy.kind == "elite" and (act == 1 and "tramposa" or act == 2 and "dorada" or "rubi"))
        or ((enemy.act or 1) == 2 and "dorada") or ((enemy.act or 1) >= 3 and "tramposa") or "vulgar"
    local edeck = (P.enemyDecks[epd] or P.enemyDecks.vulgar).build()
    -- el primer acto es una rampa suave: sus bazas pegan menos
    local erule = {}
    for k, v in pairs(enemy.rule or {}) do erule[k] = v end
    if act == 1 and run.mode ~= "infinito" then
        erule.pokerMult = (erule.pokerMult or 1) * (enemy.kind == "boss" and .85 or .7)
    end
    f.e = newSide(f, "e", ehp, ehp, ecards, edeck, emods, erule)
    f.e.pokerDeckId = epd
    f.difficulty = difficulty
    -- Mano inicial: 4 cartas, garantizando una criatura barata.
    local function opening(side, n)
        for i, inst in ipairs(side.deck) do
            local c = C.byId[inst.id]
            if c.type == "unit" and c.cost <= 2 then
                table.remove(side.deck, i)
                side.deck[#side.deck+1] = inst
                break
            end
        end
        for _ = 1, n do F.draw(f, side, true) end
    end
    opening(f.p, 4 + f.p.mods.extraDraw)
    opening(f.e, 4)
    f.p.shield = f.p.mods.startShield
    return f
end

-- Robo ------------------------------------------------------------------
function F.draw(f, side, silent)
    if #side.hand >= F.HAND then return false end
    if #side.deck == 0 then
        if #side.discard == 0 then return false end
        side.deck, side.discard = side.discard, {}
        shuffle(side.deck)
        if not silent then E.emit("reshuffle", {side=side.key}) end
    end
    local inst = table.remove(side.deck)
    side.hand[#side.hand+1] = inst
    if not silent then E.emit("draw", {side=side.key, inst=inst}); E.wait(.12) end
    return true
end

local function pokerTake(side)
    local p = side.poker
    if #p.deck == 0 then
        p.deck, p.discard = p.discard, {}
        shuffle(p.deck)
    end
    return table.remove(p.deck)
end

local function pokerDeal(side)
    local p = side.poker
    for _, c in ipairs(p.hand) do p.discard[#p.discard+1] = c end
    p.hand = {}
    for i = 1, 5 do p.hand[i] = pokerTake(side) end
    -- la baraja tiende a apoyar a quien la usa: si sale solo carta alta, a veces reparte otra vez
    local res = P.evaluate(p.hand)
    if res and res.order <= 1 and F.random() < .5 then
        for _, c in ipairs(p.hand) do p.discard[#p.discard+1] = c end
        p.hand = {}
        for i = 1, 5 do p.hand[i] = pokerTake(side) end
    end
    -- Venda del croupier: se reparten manos de más (mods.twoHands = cuántas en total) y te quedas con la mejor
    if side.mods.twoHands and side.mods.twoHands > 1 then
        local r1 = P.evaluate(p.hand)
        local improved = false
        for _ = 2, side.mods.twoHands do
            local alt = {}
            for i = 1, 5 do alt[i] = pokerTake(side) end
            local r2 = P.evaluate(alt)
            if r1 and r2 and (r2.power > r1.power or (r2.power == r1.power and #r2.scoring > #r1.scoring)) then
                for _, c in ipairs(p.hand) do p.discard[#p.discard+1] = c end
                p.hand, r1, improved = alt, r2, true
            else
                for _, c in ipairs(alt) do p.discard[#p.discard+1] = c end
            end
        end
        if improved then relicFx(side, "venda", {msg="Otra mano es mejor", poker=true}) end
    end
    p.prevHand = nil
    p.canRevert = false
    p.nextMult = nil
end

-- Estado ----------------------------------------------------------------
function F.check(f)
    if f.outcome then return f.outcome end
    if f.e.hp <= 0 then f.outcome = "win"
    elseif f.p.hp <= 0 then f.outcome = "lose" end
    if f.outcome then E.emit("outcome", {result=f.outcome}) end
    return f.outcome
end

function F.attackOf(f, side, lane)
    local u = side.lanes[lane]
    if not u then return 0 end
    local a = u.atk
    for l = 1, F.LANES do
        local o = side.lanes[l]
        if o and l ~= lane and not o.mute and C.byId[o.id].aura and C.byId[o.id].aura.atk then
            a = a + C.byId[o.id].aura.atk
        end
    end
    for _, ar in ipairs(side.artifacts or {}) do
        local au = C.byId[ar.id].aura
        if au and au.atk then a = a + au.atk end
    end
    -- Refuerzo detrás (campo behind.atk) y su bonificación de pareja (pairBonus.atk): solo mientras siga detrás
    if u.backup and not u.mute then a = a + F.behindAtk(u) end
    -- Ira: +2 de ataque mientras está herida
    if u.kw.fury and u.hp < u.max then a = a + 2 end
    return math.max(0, a)
end

-- Ataque extra que da el Refuerzo de detrás a su criatura: behind.atk, y pairBonus.atk si está detrás de su pareja.
-- Las cartas sin esos campos dan 0 (todo sigue igual que antes).
function F.behindAtk(u)
    local b = u.backup and C.byId[u.backup.id]
    if not b then return 0 end
    local n = b.behind and b.behind.atk or 0
    if b.pair and b.pair == u.id and b.pairBonus and b.pairBonus.atk then n = n + b.pairBonus.atk end
    return n
end

local function auraSum(side, key)
    local n = 0
    for l = 1, F.LANES do
        local u = side.lanes[l]
        if u and not u.mute then
            local a = C.byId[u.id].aura
            if a and a[key] then n = n + a[key] end
        end
    end
    for _, ar in ipairs(side.artifacts or {}) do
        local a = C.byId[ar.id].aura
        if a and a[key] then n = n + a[key] end
    end
    return n
end

function F.hasThorns(side, u)
    return u.kw.thorns or side.mods.thorns
end

local function heal(f, side, n)
    if n <= 0 then return 0 end
    local v = math.min(n, side.max - side.hp)
    side.hp = side.hp + v
    if v > 0 then E.emit("heal", {side=side.key, n=v}) end
    return v
end
F.heal = heal

local function addShield(f, side, n)
    if n <= 0 then return end
    side.shield = side.shield + n
    E.emit("shield", {side=side.key, n=n})
end

-- La carta boca abajo: la primera vez por duelo que tu vida baja a un tercio (o menos), la carta se gira.
local function checkFaceDown(f, side)
    if side.key ~= "p" or not side.mods.faceDown or f.outcome then return end
    local r = rsOf(side)
    if r.flipped or side.hp <= 0 or side.hp > side.max / 3 then return end
    r.flipped = true
    r.flipMult = 3
    relicFx(side, "boca_abajo", {msg="La carta se gira", sub="Tu próxima baza se multiplica x3", banner=true})
end

local function hitHero(f, side, n, from)
    if n <= 0 or f.outcome then return 0 end
    local soak = math.min(side.shield, n)
    side.shield = side.shield - soak
    local rest = n - soak
    side.hp = side.hp - rest
    if side.key == "p" and side.hp <= 0 and side.mods.phoenix then
        side.mods.phoenix = false
        f.phoenixUsed = true
        side.hp = 12
        E.emit("hero_damage", {side=side.key, n=rest, soak=soak})
        E.emit("phoenix", {side=side.key})
        checkFaceDown(f, side)
        return rest
    end
    E.emit("hero_damage", {side=side.key, n=rest, soak=soak})
    F.check(f)
    checkFaceDown(f, side)
    return rest
end
F.hitHero = hitHero

local trigger

local attackCtx   -- ataque en curso (para Refuerzo y Brutal)
local makeUnit, damageUnit
local function kill(f, side, lane, reason)
    local u = side.lanes[lane]
    if not u then return end
    side.lanes[lane] = nil
    if C.byId[u.id].token ~= true and not u.ghost then side.discard[#side.discard+1] = {uid=u.uid, id=u.id, up=u.up} end
    E.emit("death", {side=side.key, lane=lane, unit=u})
    E.wait(.18)
    local d = C.byId[u.id].death
    -- Silenciada: pierde también su efecto al morir
    if d and not u.mute then trigger(f, side, lane, d, u) end
    -- Eco: la primera vez que muere vuelve a la mano de su dueño
    if u.kw.echo and not u.echoed and reason ~= "vengeance_skip" then
        if #side.discard > 0 and side.discard[#side.discard].uid == u.uid then table.remove(side.discard) end
        side.hand[#side.hand+1] = {uid=newUid(f), id=u.id, up=u.up, echoed=true, ghost=u.ghost}
        E.emit("echo", {side=side.key, lane=lane, unit=u})
        E.wait(.2)
    end
    -- REFUERZO: la carta de detrás ocupa el carril
    local b = u.backup
    if b and not side.lanes[lane] and not f.outcome then
        u.backup = nil
        E.wait(.15)
        local nb = makeUnit(f, side, {id=b.id, up=b.up, ghost=b.ghost}, lane, true)
        nb.sick = false
        -- Testigo del relevo: el Refuerzo entra más fuerte
        if side.mods.relay and side.mods.relay > 0 then
            nb.atk = nb.atk + side.mods.relay
            nb.hp = nb.hp + side.mods.relay
            nb.max = nb.max + side.mods.relay
            relicFx(side, "testigo", {msg="Relevo +" .. side.mods.relay .. "/+" .. side.mods.relay, lane=lane})
        end
        E.emit("reinforce_in", {side=side.key, lane=lane, unit=nb})
        E.wait(.25)
        -- Pareja y equipos que se pasan (solo cartas con pair/onPairFall o equip.transfer)
        if u.carry or C.byId[nb.id].onPairFall then
            local saved = attackCtx
            attackCtx = nil
            F.pairFall(f, side, lane, u, nb)
            attackCtx = saved
        end
        local ctx = attackCtx
        if ctx and ctx.foe == side and ctx.lane == lane then
            local ex = ctx.atk - ctx.before
            ctx.excess = 0   -- el refuerzo frena lo que sobraba...
            if ctx.u.kw.brutal and ex > 0 then
                -- ...salvo con Daño brutal: lo que sobra golpea también al refuerzo
                E.emit("brutal", {side=side.key, lane=lane, n=ex})
                E.wait(.15)
                attackCtx = nil
                damageUnit(f, side, lane, ex, ctx.u.kw.deadly)
                attackCtx = ctx
            end
            -- contraataque inmediato contra quien mató a la anterior
            local atkSide = ctx.side
            if side.lanes[lane] == nb and atkSide.lanes[ctx.lane] == ctx.u and not f.outcome then
                local dmg = F.attackOf(f, side, lane)
                if dmg > 0 then
                    E.emit("attack", {side=side.key, lane=lane, to={side=atkSide.key, lane=ctx.lane}})
                    E.wait(.2)
                    attackCtx = nil
                    damageUnit(f, atkSide, ctx.lane, dmg, nb.kw.deadly)
                    attackCtx = ctx
                end
            end
        end
    end
end
F.kill = kill

function damageUnit(f, side, lane, n, deadly)
    local u = side.lanes[lane]
    if not u or n <= 0 then return 0 end
    if u.aegis then
        u.aegis = false
        E.emit("aegis", {side=side.key, lane=lane})
        return 0
    end
    u.hp = u.hp - n
    if deadly then u.hp = math.min(u.hp, 0) end
    E.emit("damage", {side=side.key, lane=lane, n=n, unit=u})
    if u.hp <= 0 then kill(f, side, lane) end
    return n
end
F.damageUnit = damageUnit

local function buff(f, side, lane, a, h)
    local u = side.lanes[lane]
    if not u then return end
    u.atk = u.atk + a
    u.hp = u.hp + h
    u.max = u.max + h
    E.emit("buff", {side=side.key, lane=lane, a=a, h=h})
end

-- Ha caído la criatura «u» y su Refuerzo «nb» ya ocupa el carril:
--   * los equipos con equip.transfer que llevaba pasan a nb (con sus estadísticas y su palabra clave);
--   * si nb es su pareja (pair = id de u), dispara onPairFall: {inherit=true} copia las palabras clave de u y los efectos
--     de la lista (formato de trigger) se lanzan desde el carril de nb.
function F.pairFall(f, side, lane, u, nb)
    for _, e in ipairs(u.carry or {}) do
        if side.lanes[lane] ~= nb or f.outcome then return end
        local a, h, kw = C.equipOf(e.id, e.up)
        buff(f, side, lane, a, h)
        if kw then nb.kw[kw] = true; if kw == "aegis" then nb.aegis = true end end
        nb.equips = nb.equips or {}
        nb.equips[#nb.equips+1] = e.id
        nb.carry = nb.carry or {}
        nb.carry[#nb.carry+1] = {id=e.id, up=e.up}
        E.emit("equip", {side=side.key, lane=lane, inst={uid=newUid(f), id=e.id, up=e.up}})
        E.wait(.2)
    end
    local bc = C.byId[nb.id]
    local pf = bc.onPairFall
    if not pf or bc.pair ~= u.id or side.lanes[lane] ~= nb or f.outcome then return end
    E.emit("tag", {side=side.key, lane=lane, text="Pareja"})
    if pf.inherit then
        for k, v in pairs(u.kw) do nb.kw[k] = v end
        if u.kw.aegis then nb.aegis = true end
        E.emit("buff", {side=side.key, lane=lane, a=0, h=0})
    end
    if pf[1] then trigger(f, side, lane, pf, nb) end
end

local function bounce(f, side, lane)
    local u = side.lanes[lane]
    if u and u.backup then
        if C.byId[u.backup.id].token ~= true and not u.backup.ghost then side.discard[#side.discard+1] = {uid=newUid(f), id=u.backup.id, up=u.backup.up} end
        u.backup = nil
    end
    if not u then return end
    side.lanes[lane] = nil
    local inst = {uid=u.uid, id=u.id, up=u.up, ghost=u.ghost}
    E.emit("bounce", {side=side.key, lane=lane, unit=u})
    if C.byId[u.id].token == true then return end
    if #side.hand < F.HAND then side.hand[#side.hand+1] = inst
    else side.discard[#side.discard+1] = inst end
end

function makeUnit(f, side, inst, lane, fresh)
    local c = C.byId[inst.id]
    local a, h = C.stats(inst.id, inst.up)
    a = a + side.mods.unitAtk + (side.rule.unitBuff or 0)
    h = h + side.mods.unitHp + (side.rule.unitBuff or 0) + (side.rule.unitHp or 0)
    local kw = {}
    for k, v in pairs(c.kw) do kw[k] = v end
    local u = {uid=fresh and newUid(f) or inst.uid, id=inst.id, up=inst.up, atk=a, hp=h, max=h,
        kw=kw, sick=true, stun=false, aegis=kw.aegis or false, echoed=inst.echoed, ghost=inst.ghost}
    side.lanes[lane] = u
    E.emit("summon", {side=side.key, lane=lane, unit=u})
    E.wait(.22)
    return u
end

-- Crea n fichas en los carriles libres.
-- Las fichas invocadas por una criatura entran como Refuerzo detrás de tus criaturas
-- (primero la que las invoca, luego las más cercanas). Si no hay sitio detrás de
-- ninguna, ocupan un carril libre.
function F.summonTokens(f, side, tokenId, n, fromLane)
    for _ = 1, n or 1 do
        local host
        if fromLane then
            for d = 0, F.LANES do
                for _, l in ipairs({fromLane - d, fromLane + d}) do
                    local u = l >= 1 and l <= F.LANES and side.lanes[l]
                    if not host and u and not u.backup and C.byId[u.id].type == "unit" then host = l end
                end
                if host then break end
            end
        end
        if host then
            side.lanes[host].backup = {id=tokenId, up=false}
            E.emit("reinforce", {side=side.key, lane=host, inst={uid=newUid(f), id=tokenId, up=false}})
            E.wait(.3)
        else
            local free
            for l = 1, F.LANES do if not side.lanes[l] then free = l; break end end
            if not free then return end
            makeUnit(f, side, {id=tokenId, up=false}, free, true)
        end
    end
end

-- Efectos al entrar, al morir y al empezar el turno.
trigger = function(f, side, lane, t, unit)
    if f.outcome then return end
    -- varios efectos seguidos: {{"foresee",2},{"draw",1}}
    if type(t[1]) == "table" then
        for _, sub in ipairs(t) do trigger(f, side, lane, sub, unit) end
        return
    end
    local kind, n = t[1], t[2]
    local foe = other(f, side)
    if kind == "hero_damage" then
        E.emit("bolt", {from=lane and {side=side.key, lane=lane} or {hand=side.key}, to={hero=foe.key}, suit=1}); E.wait(.28)
        hitHero(f, foe, n)
    elseif kind == "damage_front" then
        if foe.lanes[lane] then
            E.emit("bolt", {from={side=side.key, lane=lane}, to={side=foe.key, lane=lane}, suit=1}); E.wait(.25)
            damageUnit(f, foe, lane, n)
        end
    elseif kind == "damage_enemy_units" then
        E.emit("wave", {side=foe.key, suit=1}); E.wait(.25)
        for l = 1, F.LANES do damageUnit(f, foe, l, n) end
    elseif kind == "shield" then addShield(f, side, n)
    elseif kind == "heal" then heal(f, side, n)
    elseif kind == "draw" then for _ = 1, n do F.draw(f, side) end
    elseif kind == "stun_enemy_units" then
        E.emit("wave", {side=foe.key, suit=2}); E.wait(.2)
        for l = 1, F.LANES do
            if foe.lanes[l] then foe.lanes[l].stun = true; E.emit("stun", {side=foe.key, lane=l}) end
        end
    elseif kind == "buff_random_ally" then
        local opts = {}
        for l = 1, F.LANES do if l ~= lane and side.lanes[l] then opts[#opts+1] = l end end
        if #opts > 0 then buff(f, side, opts[F.random(#opts)], n, n) end
    elseif kind == "bounce_front" then
        if foe.lanes[lane] then bounce(f, foe, lane) end
    elseif kind == "buff_others" then
        for l = 1, F.LANES do if l ~= lane and side.lanes[l] then buff(f, side, l, n, n) end end
    elseif kind == "summon" then
        F.summonTokens(f, side, t[3], n, lane and side.lanes[lane] and lane or nil)
    elseif kind == "mana" then
        side.mana = side.mana + n
        E.emit("mana", {side=side.key, n=n})
    elseif kind == "damage_random_enemy" then
        local opts = {}
        for l = 1, F.LANES do if foe.lanes[l] then opts[#opts+1] = l end end
        if #opts > 0 then
            local l = opts[F.random(#opts)]
            E.emit("bolt", {from=lane and {side=side.key, lane=lane} or {hand=side.key}, to={side=foe.key, lane=l}, suit=1}); E.wait(.25)
            damageUnit(f, foe, l, n)
        end
    elseif kind == "stun_front" then
        if lane and foe.lanes[lane] then foe.lanes[lane].stun = true; E.emit("stun", {side=foe.key, lane=lane}) end
    elseif kind == "tsunami" then
        -- Dama de la Gran Ola: devuelve a la mano todas las criaturas enemigas; n de escudo por cada una
        E.emit("wave", {side=foe.key, suit=2}); E.wait(.3)
        local k = 0
        for l = 1, F.LANES do
            if foe.lanes[l] then bounce(f, foe, l); k = k + 1 end
        end
        if k > 0 then addShield(f, side, n * k) end
    elseif kind == "aegis_others" then
        -- Unicornio de la última luz: Égida para tus otras criaturas
        for l = 1, F.LANES do
            local u = side.lanes[l]
            if u and l ~= lane then u.aegis = true; E.emit("buff", {side=side.key, lane=l, a=0, h=0}) end
        end
    elseif kind == "drain_hero" then
        -- Catador de ultratumba: n de daño al rival y n de vida para ti
        E.emit("bolt", {from=lane and {side=side.key, lane=lane} or {hand=side.key}, to={hero=foe.key}, suit=4}); E.wait(.28)
        hitHero(f, foe, n)
        if not f.outcome then heal(f, side, n) end
    elseif kind == "destroy_strongest" then
        local best, bl = -1, nil
        for l = 1, F.LANES do
            local u = foe.lanes[l]
            if u and F.attackOf(f, foe, l) > best then best, bl = F.attackOf(f, foe, l), l end
        end
        if bl then
            E.emit("bolt", {from={side=side.key, lane=lane}, to={side=foe.key, lane=bl}, suit=4}); E.wait(.25)
            kill(f, foe, bl)
        end
    elseif F.eclipseTrigger(f, side, lane, t, unit) then
        -- efectos de la Casa de Eclipse (más abajo)
    end
    E.wait(.15)
end

-- Objetivos ------------------------------------------------------------
-- Tipos de objetivo: {lane=n} (carril propio para invocar), {side="p"/"e", lane=n}, {hero="p"/"e"}.
-- Refuerzo: su coste + el de la criatura a la que se pone detrás
function F.reinforceCost(f, side, inst, lane)
    local u = side.lanes[lane]
    return C.cost(inst.id, inst.up) + (u and C.cost(u.id, u.up) or 0)
end
function F.costOf(f, side, inst, target)
    local c = C.byId[inst.id]
    if c.type == "reinforce" then
        if target and target.lane then return F.reinforceCost(f, side, inst, target.lane) end
        local best
        for l = 1, F.LANES do
            local u = side.lanes[l]
            if u and not u.backup then
                local k = F.reinforceCost(f, side, inst, l)
                if not best or k < best then best = k end
            end
        end
        return best or C.cost(inst.id, inst.up)
    end
    local cost = C.cost(inst.id, inst.up)
    if c.type == "spell" and c.instant and side.mods.sentinel then cost = math.max(0, cost - 1) end
    if c.type == "spell" and side.mods.spellDiscount and side.spellsThisTurn == 0 then
        cost = math.max(0, cost - 1)
    end
    return cost
end

function F.targets(f, side, hi)
    local inst = side.hand[hi]
    if not inst then return {} end
    local c = C.byId[inst.id]
    local foe = other(f, side)
    local out = {}
    if c.type == "unit" then
        for l = 1, F.LANES do if not side.lanes[l] then out[#out+1] = {lane=l} end end
        return out
    end
    if c.type == "reinforce" then
        for l = 1, F.LANES do
            local u = side.lanes[l]
            if u and not u.backup and F.reinforceCost(f, side, inst, l) <= side.mana then
                out[#out+1] = {side=side.key, lane=l}
            end
        end
        return out
    end
    if c.type == "artifact" and #side.artifacts >= F.ARTIFACTS then return {} end
    if c.effect == "summon" or c.effect == "mirror_ally" then
        local free = false
        for l = 1, F.LANES do if not side.lanes[l] then free = true end end
        if not free then return {} end
    end
    local t = c.target
    if t == "none" then return {{none=true}} end
    -- Acecho: las criaturas enemigas ocultas no se pueden elegir
    local function hidden(u) return u.kw.stealth end
    if t == "enemy_any" then
        out[#out+1] = {hero=foe.key}
        for l = 1, F.LANES do if foe.lanes[l] and not hidden(foe.lanes[l]) then out[#out+1] = {side=foe.key, lane=l} end end
    elseif t == "enemy_unit" then
        for l = 1, F.LANES do
            local u = foe.lanes[l]
            if u and not hidden(u) then
                local ok = true
                if c.effect == "copy" and side.lanes[l] then ok = false end
                if c.effect == "steal" then
                    local free = false
                    for l2 = 1, F.LANES do if not side.lanes[l2] then free = true end end
                    if not free then ok = false end
                end
                if c.effect == "destroy_small" and u.hp > C.value(inst.id, inst.up) then ok = false end
                if c.effect == "execute" and u.hp >= u.max then ok = false end
                if ok then out[#out+1] = {side=foe.key, lane=l} end
            end
        end
    elseif t == "hand" then
        for i, h in ipairs(side.hand) do
            -- Eco del vacío no puede copiar otro Eco (sería un bucle sin fin con las copias)
            if i ~= hi and not (c.effect == "dup_hand" and C.byId[h.id].effect == "dup_hand") then out[#out+1] = {handUid=h.uid} end
        end
    elseif t == "ally_unit" then
        for l = 1, F.LANES do if side.lanes[l] then out[#out+1] = {side=side.key, lane=l} end end
    elseif t == "any_unit" then
        for l = 1, F.LANES do if foe.lanes[l] and not hidden(foe.lanes[l]) then out[#out+1] = {side=foe.key, lane=l} end end
        for l = 1, F.LANES do if side.lanes[l] then out[#out+1] = {side=side.key, lane=l} end end
    end
    return out
end

local function sameTarget(a, b)
    if a.none then return b == nil or b.none end
    if not b then return false end
    if a.hero then return b.hero == a.hero end
    if a.side then return b.side == a.side and b.lane == a.lane end
    if a.handUid then return b.handUid == a.handUid end
    return b.lane == a.lane and not b.side and not b.hero
end

function F.canPlay(f, side, hi, target)
    if f.outcome then return false, "El duelo ha terminado." end
    local inst = side.hand[hi]
    if not inst then return false, "Elige una carta." end
    if F.costOf(f, side, inst) > side.mana then return false, "No tienes maná suficiente." end
    local list = F.targets(f, side, hi)
    if #list == 0 then
        local c = C.byId[inst.id]
        if c.type == "unit" then return false, "Tus carriles están ocupados." end
        if c.type == "artifact" then return false, "Ya tienes " .. F.ARTIFACTS .. " artefactos en juego." end
        if c.type == "reinforce" then return false, "Necesitas una criatura tuya sin refuerzo (y maná para su coste + el de ella)." end
        if c.effect == "execute" then return false, "Necesitas una criatura enemiga herida." end
        return false, "No hay ningún objetivo válido."
    end
    if target == nil and not list[1].none then return true, "needs_target" end
    for _, t in ipairs(list) do if sameTarget(t, target) then return true end end
    return false, "Ese objetivo no es válido."
end

function F.needsTarget(f, side, hi)
    local list = F.targets(f, side, hi)
    return #list > 0 and not list[1].none
end

-- Casa de Eclipse: Augurio, Silencio, Combo, Al desvelarse, Devorar, copias fugaces... ------------
-- Augurio n: mira las n primeras cartas de tu mazo, robas la de más coste y las demás van al fondo.
local function foresee(f, side, n)
    if (n or 0) <= 0 or #side.hand >= F.HAND then return false end
    if #side.deck == 0 then
        if #side.discard == 0 then return false end
        side.deck, side.discard = side.discard, {}
        shuffle(side.deck)
        E.emit("reshuffle", {side=side.key})
    end
    local top = #side.deck
    local k = math.min(n, top)
    local best, bi = -1, top
    for i = top, top - k + 1, -1 do
        local inst = side.deck[i]
        local cost = C.cost(inst.id, inst.up)
        if cost > best then best, bi = cost, i end
    end
    local pick = table.remove(side.deck, bi)
    -- las otras cartas vistas bajan al fondo del mazo (el fondo es el índice 1), en el mismo orden
    local rest = {}
    for _ = 1, k - 1 do rest[#rest+1] = table.remove(side.deck) end
    for i = 1, #rest do table.insert(side.deck, 1, rest[i]) end
    side.hand[#side.hand+1] = pick
    E.emit("tag", {side=side.key, hero=true, text="Augurio " .. k})
    E.emit("draw", {side=side.key, inst=pick}); E.wait(.12)
    return true
end
F.foresee = foresee

-- Silencio: la criatura pierde sus palabras clave, su Égida y sus efectos (al morir, cada turno y aura).
local function silence(f, side, lane)
    local u = side.lanes[lane]
    if not u then return end
    u.mute = true
    u.kw = {}
    u.aegis = false
    E.emit("tag", {side=side.key, lane=lane, text="Silenciada"})
end

-- -n/-n (no es daño: atraviesa la Égida). Si su salud llega a 0, muere.
local function weaken(f, side, lane, n)
    local u = side.lanes[lane]
    if not u or n <= 0 then return end
    u.atk = math.max(0, u.atk - n)
    u.max = math.max(0, u.max - n)
    u.hp = u.hp - n
    E.emit("tag", {side=side.key, lane=lane, text="-" .. n .. "/-" .. n})
    if u.hp <= 0 then kill(f, side, lane) end
end

local function freeLane(side, near)
    if near then
        for d = 1, F.LANES do
            for _, l in ipairs({near - d, near + d}) do
                if l >= 1 and l <= F.LANES and not side.lanes[l] then return l end
            end
        end
    end
    for l = 1, F.LANES do if not side.lanes[l] then return l end end
    return nil
end
F.freeLane = freeLane

-- Copia sin mejoras ni equipos de una criatura, en el carril libre más cercano (no repite su «al entrar»).
local function mirrorUnit(f, side, id, near)
    local l = freeLane(side, near)
    if not l then return nil end
    return makeUnit(f, side, {id=id, up=false}, l, true)
end

-- Tu otra criatura más débil (primero las fichas), para Devorar.
local function weakestAlly(f, side, lane)
    local best, bl
    for l = 1, F.LANES do
        local u = side.lanes[l]
        if u and l ~= lane then
            local v = F.attackOf(f, side, l) * 1.2 + u.hp * .6 + C.byId[u.id].cost * .5 + (C.byId[u.id].token == true and -3 or 0)
            if not best or v < best then best, bl = v, l end
        end
    end
    return bl
end
F.weakestAlly = weakestAlly

-- Las n últimas criaturas de tu descarte vuelven a tu mano.
local function recall(f, side, n)
    local got = 0
    for i = #side.discard, 1, -1 do
        if got >= n or #side.hand >= F.HAND then break end
        local inst = side.discard[i]
        local c = C.byId[inst.id]
        if c and c.type == "unit" then
            table.remove(side.discard, i)
            side.hand[#side.hand+1] = {uid=inst.uid, id=inst.id, up=inst.up}
            E.emit("draw", {side=side.key, inst=side.hand[#side.hand]}); E.wait(.12)
            got = got + 1
        end
    end
    if got > 0 then E.emit("tag", {side=side.key, hero=true, text="Recuerdo"}) end
    return got
end

-- Robas la primera carta del mazo del rival (si tu mano está llena, va a tu descarte).
local function pilfer(f, side, n)
    local foe = other(f, side)
    for _ = 1, n do
        if #foe.deck == 0 then
            if #foe.discard == 0 then return end
            foe.deck, foe.discard = foe.discard, {}
            shuffle(foe.deck)
            E.emit("reshuffle", {side=foe.key})
        end
        local inst = table.remove(foe.deck)
        local mine = {uid=inst.uid, id=inst.id, up=inst.up, ghost=inst.ghost}
        E.emit("bolt", {from={hero=foe.key}, to={hero=side.key}, suit=4}); E.wait(.2)
        if #side.hand < F.HAND then
            side.hand[#side.hand+1] = mine
            E.emit("draw", {side=side.key, inst=mine}); E.wait(.12)
        elseif not mine.ghost then side.discard[#side.discard+1] = mine end
        E.emit("tag", {side=side.key, hero=true, text="¡Robada!"})
    end
end

-- El rival descarta n cartas al azar de su mano.
local function discardEnemy(f, side, n)
    local foe = other(f, side)
    for _ = 1, n do
        if #foe.hand == 0 then return end
        local i = F.random(#foe.hand)
        local inst = table.remove(foe.hand, i)
        if not inst.ghost then foe.discard[#foe.discard+1] = inst end
        E.emit("bolt", {from={hand=side.key}, to={hero=foe.key}, suit=4}); E.wait(.2)
        E.emit("tag", {side=foe.key, hero=true, text="Descarta"})
    end
end

-- Te quedas la criatura del carril «from» del rival, tal cual, en tu carril «dest».
local function takeUnit(f, side, from, dest)
    local foe = other(f, side)
    local u = foe.lanes[from]
    if not u or not dest or side.lanes[dest] then return false end
    foe.lanes[from] = nil
    E.emit("bounce", {side=foe.key, lane=from, unit=u, silent=true})
    E.wait(.2)
    u.sick = true
    u.stun = false
    side.lanes[dest] = u
    E.emit("summon", {side=side.key, lane=dest, unit=u})
    E.wait(.3)
    return true
end

-- Al fondo del mazo de su dueño (las fichas y copias fugaces desaparecen; el Refuerzo va al descarte).
local function tuck(f, side, lane)
    local u = side.lanes[lane]
    if not u then return end
    if u.backup then
        if C.byId[u.backup.id].token ~= true and not u.backup.ghost then side.discard[#side.discard+1] = {uid=newUid(f), id=u.backup.id, up=u.backup.up} end
        u.backup = nil
    end
    side.lanes[lane] = nil
    E.emit("bounce", {side=side.key, lane=lane, unit=u})
    E.emit("tag", {side=side.key, lane=lane, text="Al fondo del mazo"})
    if C.byId[u.id].token == true or u.ghost then return end
    table.insert(side.deck, 1, {uid=u.uid, id=u.id, up=u.up})
end

local function stunUnit(f, side, lane)
    local u = side.lanes[lane]
    if u then u.stun = true; E.emit("stun", {side=side.key, lane=lane}) end
end

-- Efectos de criatura y artefacto (al entrar, al morir, cada turno, combo, al desvelarse) de la Casa de Eclipse.
-- Devuelve true si conoce el efecto.
function F.eclipseTrigger(f, side, lane, t, unit)
    local kind, n = t[1], t[2] or 0
    local foe = other(f, side)
    local from = lane and {side=side.key, lane=lane} or {hand=side.key}
    if kind == "foresee" then foresee(f, side, n)
    elseif kind == "silence_front" then
        if lane and foe.lanes[lane] then
            E.emit("bolt", {from=from, to={side=foe.key, lane=lane}, suit=4}); E.wait(.25)
            silence(f, foe, lane)
        end
    elseif kind == "silence_enemy_units" then
        E.emit("wave", {side=foe.key, suit=4}); E.wait(.25)
        for l = 1, F.LANES do silence(f, foe, l) end
    elseif kind == "weaken_front" then
        if lane and foe.lanes[lane] then
            E.emit("bolt", {from=from, to={side=foe.key, lane=lane}, suit=4}); E.wait(.25)
            weaken(f, foe, lane, n)
        end
    elseif kind == "devour" then
        local me = lane and side.lanes[lane]
        local vl = me and weakestAlly(f, side, lane)
        if vl then
            local v = side.lanes[vl]
            local a, h = math.max(0, v.atk), math.max(0, v.hp)
            E.emit("bolt", {from={side=side.key, lane=vl}, to={side=side.key, lane=lane}, suit=4}); E.wait(.25)
            E.emit("tag", {side=side.key, lane=lane, text="Devora"})
            kill(f, side, vl, "devour")
            if side.lanes[lane] == me then buff(f, side, lane, a, h) end
        end
    elseif kind == "recall" then recall(f, side, n)
    elseif kind == "pilfer" then pilfer(f, side, n)
    elseif kind == "discard_enemy" then discardEnemy(f, side, n)
    elseif kind == "draw_to" then
        while #side.hand < n and F.draw(f, side) do end
    elseif kind == "buff_self" then
        if lane and side.lanes[lane] then buff(f, side, lane, n, n) end
    elseif kind == "buff_per_ally" then
        if lane and side.lanes[lane] then
            local k = 0
            for l = 1, F.LANES do if l ~= lane and side.lanes[l] then k = k + 1 end end
            if k > 0 then buff(f, side, lane, n * k, n * k) end
        end
    elseif kind == "mirror_self" then
        if unit then mirrorUnit(f, side, unit.id, lane) end
    elseif kind == "stun_strongest" then
        local best, bl = -1, nil
        for l = 1, F.LANES do
            local u = foe.lanes[l]
            if u and not u.stun and F.attackOf(f, foe, l) > best then best, bl = F.attackOf(f, foe, l), l end
        end
        if bl then
            E.emit("bolt", {from=from, to={side=foe.key, lane=bl}, suit=4}); E.wait(.25)
            stunUnit(f, foe, bl)
        end
    elseif kind == "stealth_allies" then
        for l = 1, F.LANES do
            local u = side.lanes[l]
            if u and not u.kw.stealth then u.kw.stealth = true; E.emit("tag", {side=side.key, lane=l, text="Acecho"}) end
        end
    elseif kind == "steal_front" then
        if lane and foe.lanes[lane] then
            local dest = freeLane(side, lane)
            if dest then
                E.emit("bolt", {from=from, to={side=foe.key, lane=lane}, suit=4}); E.wait(.25)
                takeUnit(f, side, lane, dest)
            end
        end
    elseif kind == "ramp" then
        side.capBonus = (side.capBonus or 0) + n
        side.cap = side.cap + n
        E.emit("tag", {side=side.key, hero=true, text="+" .. n .. " maná máximo"})
    elseif kind == "self_hurt" then
        -- pierdes n de vida (no es daño: no lo para el escudo; nunca te deja por debajo de 1)
        local lost = math.min(n, math.max(0, side.hp - 1))
        if lost > 0 then
            side.hp = side.hp - lost
            E.emit("hero_damage", {side=side.key, n=lost, soak=0}); E.wait(.2)
            checkFaceDown(f, side)
        end
    else
        return false
    end
    return true
end

-- Hechizos de la Casa de Eclipse.
function F.eclipseSpell(f, side, inst, target)
    local c = C.byId[inst.id]
    local v = C.value(inst.id, inst.up) or 0
    local foe = other(f, side)
    local e = c.effect
    local tside = target and target.side and (target.side == "p" and f.p or f.e)
    local function boltTo() E.emit("bolt", {from={hand=side.key}, to={side=target.side, lane=target.lane}, suit=4}); E.wait(.3) end
    if e == "foresee" then foresee(f, side, v)
    elseif e == "weaken" then boltTo(); weaken(f, tside, target.lane, v)
    elseif e == "silence" then boltTo(); silence(f, tside, target.lane)
    elseif e == "silence_stun" then
        boltTo(); silence(f, tside, target.lane); stunUnit(f, tside, target.lane)
    elseif e == "veil" then
        local u = tside.lanes[target.lane]
        if u then
            u.aegis = true
            u.kw.stealth = true
            E.emit("tag", {side=target.side, lane=target.lane, text="Égida · Acecho"})
        end
    elseif e == "recall" then recall(f, side, v)
    elseif e == "sacrifice_draw" then
        if tside.lanes[target.lane] then
            boltTo()
            kill(f, tside, target.lane)
            for _ = 1, v do F.draw(f, side) end
        end
    elseif e == "discard_enemy" then discardEnemy(f, side, v)
    elseif e == "tuck" then boltTo(); tuck(f, tside, target.lane)
    elseif e == "mirror_ally" then
        local u = side.lanes[target.lane]
        if u then
            E.emit("bolt", {from={hand=side.key}, to={side=side.key, lane=target.lane}, suit=4}); E.wait(.3)
            mirrorUnit(f, side, u.id, target.lane)
        end
    elseif e == "ramp" then F.eclipseTrigger(f, side, nil, {"ramp", 1})
    elseif e == "dup_hand" then
        local src
        for _, h in ipairs(side.hand) do if h.uid == target.handUid then src = h end end
        if src and #side.hand < F.HAND then
            local copy = {uid=newUid(f), id=src.id, up=src.up, ghost=true}
            side.hand[#side.hand+1] = copy
            E.emit("tag", {side=side.key, hero=true, text="Copia fugaz"})
            E.emit("draw", {side=side.key, inst=copy}); E.wait(.12)
        end
    elseif e == "vanish" then
        if tside.lanes[target.lane] then
            bounce(f, tside, target.lane)
            F.draw(f, side)
        end
    elseif e == "shadow_mana" then
        local k = 0
        for l = 1, F.LANES do if side.lanes[l] then k = k + 1 end end
        if k > 0 then side.mana = side.mana + k; E.emit("mana", {side=side.key, n=k}) end
    elseif e == "life_draw" then
        -- el pacto con el Fiador nunca te mata
        local lost = math.min(3, math.max(0, side.hp - 1))
        if lost > 0 then
            side.hp = side.hp - lost
            E.emit("hero_damage", {side=side.key, n=lost, soak=0}); E.wait(.2)
            checkFaceDown(f, side)
        end
        for _ = 1, v do F.draw(f, side) end
    elseif e == "eclipse_small" then
        E.emit("wave", {side="all", suit=4}); E.wait(.35)
        for _, s2 in ipairs({foe, side}) do
            for l = 1, F.LANES do
                if s2.lanes[l] and F.attackOf(f, s2, l) <= v then kill(f, s2, l) end
            end
        end
    elseif e == "stun_all" then
        E.emit("wave", {side=foe.key, suit=4}); E.wait(.25)
        for l = 1, F.LANES do stunUnit(f, foe, l) end
    elseif e == "hand_damage" then
        local n = #side.hand
        E.emit("bolt", {from={hand=side.key}, to={hero=foe.key}, suit=4, big=n >= 5}); E.wait(.3)
        hitHero(f, foe, n)
    elseif e == "rummage" then
        -- descarta la carta elegida de tu mano y roba v
        local idx
        for i, h in ipairs(side.hand) do if h.uid == target.handUid then idx = i end end
        if idx then
            local gone = table.remove(side.hand, idx)
            if not gone.ghost then side.discard[#side.discard+1] = gone end
            E.emit("tag", {side=side.key, hero=true, text="Descarta"}); E.wait(.2)
            for _ = 1, v do F.draw(f, side) end
        end
    elseif e == "pilfer" then pilfer(f, side, v)
    elseif e == "eclipse_total" then
        E.emit("wave", {side=foe.key, suit=4}); E.wait(.4)
        for l = 1, F.LANES do kill(f, foe, l) end
        for l = 1, F.LANES do stunUnit(f, side, l) end
    end
end

-- Jugar cartas -----------------------------------------------------------
local function spell(f, side, inst, target)
    local c = C.byId[inst.id]
    local v = C.value(inst.id, inst.up)
    local foe = other(f, side)
    local e = c.effect
    local tside = target and target.side and (target.side == "p" and f.p or f.e)
    if e == "damage" then
        local to = target.hero and {hero=target.hero} or {side=target.side, lane=target.lane}
        E.emit("bolt", {from={hand=side.key}, to=to, suit=c.suit}); E.wait(.3)
        if target.hero then hitHero(f, foe, v) else damageUnit(f, tside, target.lane, v) end
    elseif e == "damage_all_enemy" then
        E.emit("wave", {side=foe.key, suit=1}); E.wait(.3)
        for l = 1, F.LANES do damageUnit(f, foe, l, v) end
        hitHero(f, foe, v)
    elseif e == "destroy_all" then
        E.emit("wave", {side="all", suit=1}); E.wait(.35)
        for l = 1, F.LANES do kill(f, foe, l) end
        for l = 1, F.LANES do kill(f, side, l) end
    elseif e == "bounce" then
        bounce(f, tside, target.lane)
    elseif e == "draw_shield" then
        F.draw(f, side); F.draw(f, side)
        addShield(f, side, v)
    elseif e == "heal_shield" then
        heal(f, side, v); addShield(f, side, v)
    elseif e == "bounce_all_enemy" then
        E.emit("wave", {side=foe.key, suit=2}); E.wait(.3)
        for l = 1, F.LANES do bounce(f, foe, l) end
    elseif e == "buff_thorns" then
        buff(f, side, target.lane, v, v)
        local u = side.lanes[target.lane]
        if u then u.kw.thorns = true end
    elseif e == "heal_buff" then
        heal(f, side, v)
        for l = 1, F.LANES do buff(f, side, l, 1, 1) end
    elseif e == "mana" then
        side.mana = side.mana + v
        E.emit("mana", {side=side.key, n=v})
    elseif e == "copy" then
        local src = foe.lanes[target.lane]
        if src and not side.lanes[target.lane] then
            -- el espejo es ciego: copia solo la carta, sin mejoras, equipos ni daño recibido
            makeUnit(f, side, {id=src.id, up=false}, target.lane, true)
        end
    elseif e == "steal" then
        -- roba la criatura tal cual: estadísticas, habilidades, Égida y equipos
        local u = foe.lanes[target.lane]
        local dest = not side.lanes[target.lane] and target.lane or nil
        if not dest then for l = 1, F.LANES do if not side.lanes[l] then dest = l; break end end end
        if u and dest then
            E.emit("bolt", {from={hand=side.key}, to={side=foe.key, lane=target.lane}, suit=4}); E.wait(.3)
            foe.lanes[target.lane] = nil
            E.emit("bounce", {side=foe.key, lane=target.lane, unit=u, silent=true})
            E.wait(.2)
            u.sick = true
            u.stun = false
            side.lanes[dest] = u
            E.emit("summon", {side=side.key, lane=dest, unit=u})
            E.wait(.3)
        end
    elseif e == "destroy_small" then
        E.emit("bolt", {from={hand=side.key}, to={side=target.side, lane=target.lane}, suit=4}); E.wait(.3)
        kill(f, tside, target.lane)
    elseif e == "wheel" then
        pokerDeal(side)
        side.poker.used = false
        side.poker.bonus = side.poker.bonus + v
        E.emit("poker_new", {side=side.key})
    elseif e == "swap_top" then
        local idx
        for i, h in ipairs(side.hand) do if h.uid == target.handUid then idx = i end end
        if idx then
            if #side.deck == 0 and #side.discard > 0 then
                side.deck, side.discard = side.discard, {}
                shuffle(side.deck)
                E.emit("reshuffle", {side=side.key})
            end
            if #side.deck > 0 then
                local top = side.deck[#side.deck]
                side.deck[#side.deck] = side.hand[idx]
                side.hand[idx] = top
                E.emit("hand_swap", {side=side.key, index=idx, inst=top})
                E.wait(.35)
            end
        end
    elseif e == "damage_split" then
        for _ = 1, v do
            local opts = {{hero=foe.key}}
            for l = 1, F.LANES do if foe.lanes[l] then opts[#opts+1] = {side=foe.key, lane=l} end end
            local t = opts[F.random(#opts)]
            E.emit("bolt", {from={hand=side.key}, to=t, suit=1}); E.wait(.12)
            if t.hero then hitHero(f, foe, 1) else damageUnit(f, foe, t.lane, 1) end
            if f.outcome then return end
        end
    elseif e == "poker_mult" then
        side.poker.nextMult = (side.poker.nextMult or 1) * v
        E.emit("poker_charged", {side=side.key, n=v})
    elseif e == "aegis_all" then
        for l = 1, F.LANES do
            local u = side.lanes[l]
            if u then u.aegis = true; E.emit("buff", {side=side.key, lane=l, a=0, h=0}) end
        end
    elseif e == "draw" then
        for _ = 1, v do F.draw(f, side) end
    elseif e == "buff_all" then
        for l = 1, F.LANES do buff(f, side, l, v, v) end
    elseif e == "summon" then
        F.summonTokens(f, side, c.token, v)
    elseif e == "drain_hero" then
        E.emit("bolt", {from={hand=side.key}, to={hero=foe.key}, suit=4}); E.wait(.3)
        hitHero(f, foe, v)
        heal(f, side, v)
    elseif e == "execute" then
        E.emit("bolt", {from={hand=side.key}, to={side=target.side, lane=target.lane}, suit=4}); E.wait(.3)
        kill(f, tside, target.lane)
    elseif e == "stare" then
        -- Mirada fija: aturde a una criatura enemiga y robas una carta
        local u = tside.lanes[target.lane]
        if u then
            E.emit("bolt", {from={hand=side.key}, to={side=target.side, lane=target.lane}, suit=c.suit}); E.wait(.3)
            u.stun = true
            E.emit("stun", {side=target.side, lane=target.lane})
        end
        F.draw(f, side)
    elseif e == "offering" then
        -- Ramo de despedida: destruye una criatura tuya, te curas con su salud y robas una carta
        local u = tside.lanes[target.lane]
        if u then
            local hp = math.max(0, u.hp)
            E.emit("bolt", {from={hand=side.key}, to={side=target.side, lane=target.lane}, suit=c.suit}); E.wait(.3)
            kill(f, tside, target.lane)
            heal(f, side, hp)
            F.draw(f, side)
        end
    elseif e == "reap" then
        local u = tside.lanes[target.lane]
        if u then
            local hp = math.max(0, u.hp)
            E.emit("bolt", {from={hand=side.key}, to={side=target.side, lane=target.lane}, suit=4}); E.wait(.3)
            kill(f, tside, target.lane)
            heal(f, side, hp)
        end
    else
        F.eclipseSpell(f, side, inst, target)
    end
end

function F.play(f, side, hi, target)
    local ok, why = F.canPlay(f, side, hi, target)
    if not ok or why == "needs_target" then return false, ok and "Elige un objetivo." or why end
    local inst = side.hand[hi]
    local cost = F.costOf(f, side, inst, target)
    if cost > side.mana then return false, "No tienes maná suficiente." end
    local undoPre = F.undoBefore(f, side, hi, target)
    F.playRaw(f, side, hi, target, inst, cost)
    F.undoAfter(f, side, undoPre)
    return true
end

function F.playRaw(f, side, hi, target, inst, cost)
    table.remove(side.hand, hi)
    local c = C.byId[inst.id]
    -- Combo: ya has jugado otra carta en este turno (solo en tu turno)
    local combo = c.combo and f.active == side.key and (side.playsThisTurn or 0) > 0
    side.mana = side.mana - cost
    if c.type == "spell" then side.spellsThisTurn = side.spellsThisTurn + 1 end
    if side.key == "p" then f.played = f.played or {}; f.played[inst.id] = (f.played[inst.id] or 0) + 1 end   -- estadísticas
    E.emit("play", {side=side.key, inst=inst, target=target})
    if c.type == "unit" then
        E.wait(.18)
        local u = makeUnit(f, side, inst, target.lane)
        if c.enter then trigger(f, side, target.lane, c.enter, u) end
        if combo and not f.outcome then
            E.emit("tag", {side=side.key, lane=target.lane, text="¡Combo!"})
            trigger(f, side, side.lanes[target.lane] == u and target.lane or nil, c.combo, u)
        end
    elseif c.type == "reinforce" then
        E.wait(.3)
        local u = side.lanes[target.lane]
        if u then
            u.backup = {id=inst.id, up=inst.up, ghost=inst.ghost}
            E.emit("reinforce", {side=side.key, lane=target.lane, inst=inst})
            E.wait(.3)
            -- palabra clave que da detrás (behind.kw) y la de pareja (pairBonus.kw); el Refuerzo solo deja de estar
            -- detrás cuando la criatura se va o muere, o si la silencian (que le quita las palabras clave)
            if (c.behind or c.pair) and not u.mute then
                local got = false
                for _, kw in ipairs({c.behind and c.behind.kw or false, c.pair == u.id and c.pairBonus and c.pairBonus.kw or false}) do
                    if kw then u.kw[kw] = true; if kw == "aegis" then u.aegis = true end; got = true end
                end
                if got or c.pair == u.id then
                    E.emit("tag", {side=side.key, lane=target.lane, text=c.pair == u.id and "Pareja" or "Detrás"})
                    E.emit("buff", {side=side.key, lane=target.lane, a=0, h=0})
                end
            end
        end
    elseif c.type == "artifact" then
        E.wait(.3)
        side.artifacts[#side.artifacts+1] = {uid=inst.uid, id=inst.id, up=inst.up}
        E.emit("artifact", {side=side.key, inst=inst, slot=#side.artifacts})
        E.wait(.3)
    elseif c.type == "equip" then
        E.wait(.3)
        -- al descarte antes del aviso: así el contador del descarte de la vista online coincide con el evento
        if not inst.ghost then side.discard[#side.discard+1] = inst end
        local u = side.lanes[target.lane]
        if u then
            local a, h, kw = C.equipOf(inst.id, inst.up)
            buff(f, side, target.lane, a, h)
            if kw then u.kw[kw] = true; if kw == "aegis" then u.aegis = true end end
            u.equips = u.equips or {}
            u.equips[#u.equips+1] = inst.id
            -- equipo que pasa al Refuerzo que ocupe su carril si la criatura muere
            if c.equip.transfer then u.carry = u.carry or {}; u.carry[#u.carry+1] = {id=inst.id, up=inst.up} end
            E.emit("equip", {side=side.key, lane=target.lane, inst=inst})
        end
    else
        E.wait(.45)
        spell(f, side, inst, target)
        if combo and not f.outcome then
            E.emit("tag", {side=side.key, hero=true, text="¡Combo!"})
            trigger(f, side, nil, c.combo, nil)
        end
        -- las copias fugaces (Eco del vacío) se desvanecen igual que las de un solo uso
        if c.once or inst.ghost then
            E.emit("burn", {side=side.key, inst=inst})
            E.wait(1.2)
        else
            side.discard[#side.discard+1] = inst
        end
        E.emit("spell_done", {side=side.key, inst=inst})
        -- Pedernal centinela: un instantáneo lanzado en el turno rival roba una carta
        if side.mods.sentinel and c.instant and f.active ~= side.key and not f.outcome then
            if F.draw(f, side) then relicFx(side, "centinela", {msg="Robas 1 carta", hero=true}) end
        end
    end
    side.playsThisTurn = (side.playsThisTurn or 0) + 1
    F.check(f)
    return true
end

-- Deshacer una carta jugada en el mismo turno ------------------------------------------------------------------------
-- Regla (la misma en el juego normal y en el servidor de Vesperal Online, que ejecuta este archivo):
--   * Se pueden devolver a la mano criaturas, refuerzos, artefactos y equipos (no hechizos ni instantáneos: ya se han
--     resuelto delante de todos).
--   * Justo antes de jugarla se guarda una instantánea de TU lado. Al acabar la jugada se comprueba que fue «limpia»:
--     no ha tirado dados (F.rngCount), no ha tocado NADA del rival (ni vida, ni criaturas, ni mano, ni póker), no has
--     robado ni mirado cartas (mazo y mano igual, salvo la carta jugada), no ha muerto ni se ha ido ninguna criatura tuya,
--     tu baza de póker no ha cambiado y el duelo no ha terminado. Si no fue limpia, no se puede deshacer (y tampoco las
--     anteriores: la pila se vacía).
--   * Se guarda también la huella (texto determinista) de los dos lados justo después. Solo se puede deshacer la ÚLTIMA
--     jugada de la pila, en tu turno, en la misma ronda, y SOLO si la huella sigue siendo idéntica: cualquier cosa que
--     haya pasado después (cambiar o jugar la baza, un ataque, un instantáneo del rival, otra carta, el fin del turno...)
--     cambia la huella y bloquea el deshacer. Tras deshacer una, la anterior vuelve a quedar arriba (pila de hasta 6).
--   * Deshacer devuelve tu lado exactamente a la instantánea: la carta vuelve a la mano, recuperas el maná (y todo lo
--     que la carta hizo en tu lado: mejoras, escudo, Combo...). El rival ve la carta volver a tu mano (evento "undo").
--   * La IA y los bots nunca deshacen. f.noUndo = true desactiva el registro (duelos de prueba, simulaciones).
F.UNDO_MAX = 6
local UNDO_KINDS = {unit=true, reinforce=true, artifact=true, equip=true}

local function ucopy(v, skip)
    if type(v) ~= "table" then return v end
    local o = {}
    for k, x in pairs(v) do
        if not (skip and skip[k]) and not (type(k) == "string" and k:sub(1, 1) == "_") and type(x) ~= "function" then
            o[k] = ucopy(x)
        end
    end
    return o
end

-- Huella determinista (la misma en LuaJIT y en Lua 5.4, y tras pasar por JSON): claves ordenadas como texto,
-- números enteros sin decimales.
local function fpNum(n)
    if n == math.floor(n) and math.abs(n) < 2^53 then return string.format("%d", n) end
    return string.format("%.10g", n)
end
local function fpOf(v, skip, out)
    local t = type(v)
    if t == "table" then
        local keys = {}
        for k, x in pairs(v) do
            if not (skip and skip[k]) and not (type(k) == "string" and k:sub(1, 1) == "_") and type(x) ~= "function" then
                keys[#keys + 1] = k
            end
        end
        local sk = {}
        for i, k in ipairs(keys) do sk[i] = {s = type(k) == "number" and fpNum(k) or tostring(k), k = k} end
        table.sort(sk, function(a, b) return a.s < b.s end)
        out[#out + 1] = "{"
        for _, e in ipairs(sk) do
            out[#out + 1] = e.s; out[#out + 1] = "="
            fpOf(v[e.k], nil, out)
            out[#out + 1] = ","
        end
        out[#out + 1] = "}"
    elseif t == "number" then out[#out + 1] = fpNum(v)
    elseif t == "string" then out[#out + 1] = "'" .. v .. "'"
    elseif t == "boolean" then out[#out + 1] = v and "T" or "F"
    else out[#out + 1] = "~" end
end
local function fp(v, skip)
    local out = {}
    fpOf(v, skip, out)
    return table.concat(out)
end
F.fingerprint = fp
local SIDE_SKIP = {undo=true, key=true}
local SNAP_SKIP = {undo=true, deck=true, poker=true}
local FOE_SKIP_HP = {undo=true, key=true, hp=true, max=true}

-- Huella de la mesa vista desde `side` (f.sharedHp: cooperativo, la vida del enemigo es común y la mueven los demás)
local function tableFp(f, side)
    local foe = other(f, side)
    return fp(side, SIDE_SKIP) .. "|" .. fp(foe, f.sharedHp and FOE_SKIP_HP or SIDE_SKIP) .. "|" .. fpNum(f.uid or 0)
        .. "|" .. tostring(f.active) .. "|" .. fpNum(f.round or 0)
end

-- Antes de jugar: instantánea (solo si el tipo de carta se puede devolver)
function F.undoBefore(f, side, hi, target)
    if f.noUndo then return nil end
    local inst = side.hand[hi]
    local c = inst and C.byId[inst.id]
    if not c or not UNDO_KINDS[c.type] or f.active ~= side.key then return {clear=true} end
    -- el mazo y la baza no se guardan (no pueden cambiar en una jugada limpia): solo su huella
    return {inst=ucopy(inst), hi=hi, kind=c.type, lane=target and target.lane, snap=ucopy(side, SNAP_SKIP),
        deckFp=fp(side.deck), pokerFp=fp(side.poker),
        foe=fp(other(f, side), SIDE_SKIP), rng=F.rngCount, fuid=f.uid, played=ucopy(f.played), round=f.round,
        turns=side.turns}
end

local function lanesKept(before, after)
    for l = 1, F.LANES do
        local u = before.lanes[l]
        if u and not (after.lanes[l] and after.lanes[l].uid == u.uid) then return false end
    end
    for _, a in ipairs(before.artifacts or {}) do
        local found = false
        for _, b in ipairs(after.artifacts or {}) do if b.uid == a.uid then found = true end end
        if not found then return false end
    end
    return true
end

-- Después de jugar: ¿fue una jugada limpia? Si sí, se apila; si no, se vacía la pila.
function F.undoAfter(f, side, pre)
    if not pre then return end
    if pre.clear then side.undo = nil; return end
    local snap = pre.snap
    local clean = not f.outcome and F.rngCount == pre.rng and fp(other(f, side), SIDE_SKIP) == pre.foe
        and fp(side.deck) == pre.deckFp and fp(side.poker) == pre.pokerFp and lanesKept(snap, side)
    if clean then
        local hand = {}
        for i, h in ipairs(snap.hand) do if i ~= pre.hi then hand[#hand + 1] = h end end
        clean = fp(side.hand) == fp(hand)
    end
    if clean then
        local disc = {}
        for i, d in ipairs(snap.discard) do disc[i] = d end
        if pre.kind == "equip" and not pre.inst.ghost then disc[#disc + 1] = pre.inst end
        clean = fp(side.discard) == fp(disc)
    end
    if not clean then side.undo = nil; return end
    side.undo = side.undo or {}
    local st = side.undo
    st[#st + 1] = {uid=pre.inst.uid, inst=pre.inst, kind=pre.kind, lane=pre.lane, snap=snap, fuid=pre.fuid,
        played=pre.played, round=pre.round, turns=pre.turns, mana=snap.mana - side.mana, fp=tableFp(f, side)}
    while #st > F.UNDO_MAX do table.remove(st, 1) end
end

-- La jugada que se puede devolver ahora (o nil, motivo)
function F.undoTop(f, side)
    local st = side.undo
    local e = st and st[#st]
    if not e then return nil, "No hay ninguna carta que devolver." end
    if f.outcome then return nil, "El duelo ha terminado." end
    if f.active ~= side.key then return nil, "Solo en tu turno." end
    if e.round ~= f.round or e.turns ~= side.turns then return nil, "Esa carta es de otro turno." end
    if tableFp(f, side) ~= e.fp then return nil, "Ya ha pasado algo en la mesa: esa carta no se puede devolver." end
    return e
end

-- uid de la carta de la mesa que se puede devolver (para que tiemble), o nil
function F.undoUid(f, side)
    local e = F.undoTop(f, side)
    return e and e.uid or nil
end

-- Devuelve a la mano la última carta jugada (uid opcional: tiene que ser esa)
function F.undo(f, side, uid)
    local e, why = F.undoTop(f, side)
    if not e then return false, why end
    if uid ~= nil and uid ~= e.uid then return false, "Solo puedes devolver la última carta que jugaste." end
    local st = side.undo
    st[#st] = nil
    -- tu lado vuelve a la instantánea (las tablas que no cambiaron se conservan tal cual)
    local snap = e.snap
    for k in pairs(side) do
        if not SNAP_SKIP[k] and k ~= "key" and snap[k] == nil then side[k] = nil end
    end
    for k, v in pairs(snap) do
        if k ~= "key" and fp(side[k]) ~= fp(v) then side[k] = ucopy(v) end
    end
    if #st == 0 then side.undo = nil end
    f.uid = e.fuid
    f.played = ucopy(e.played)
    E.emit("undo", {side=side.key, inst=ucopy(e.inst), kind=e.kind, lane=e.lane, mana=e.mana})
    E.wait(.35)
    return true
end

-- Cualquier otra cosa que pase en tu turno (póker, fin de turno) vacía la pila: además de la huella, así no crece.
function F.undoClear(side) if side then side.undo = nil end end

-- Póker -----------------------------------------------------------------
function F.pokerResult(f, side)
    local p = side.poker
    if #p.hand == 0 then return nil end
    local sig = {}
    for _, c in ipairs(p.hand) do sig[#sig+1] = c.r .. (c.s) .. (c.mod or "") end
    sig = table.concat(sig, ",")
    local base
    if p._sig == sig and p._res then base = p._res
    else base = P.evaluate(p.hand); p._sig = sig; p._res = base end
    local res = {key=base.key, name=base.name, order=base.order, power=base.power, scoring=base.scoring, cards=base.cards}
    local bonus = auraSum(side, "poker") + (side.rule.pokerBonus or 0) + p.bonus
    if p.played == 0 and side.mods.firstPoker > 0 then bonus = bonus + side.mods.firstPoker end
    if side.mods.lowBonus and res.order <= 2 then bonus = bonus + 1 end
    if side.mods.bloodSeal then bonus = bonus + 3 end
    -- cartas especiales que puntúan
    local scoringSet = {}
    for _, i in ipairs(res.scoring) do
        scoringSet[i] = true
        local m = p.hand[i].mod
        if m == "gold" then bonus = bonus + 1 elseif m == "glass" then bonus = bonus + 2 end
    end
    local steel, curses = 0, 0
    for i, c in ipairs(p.hand) do
        if c.mod == "steel" and not scoringSet[i] then steel = steel + 1 end
        if c.mod == "curse" then curses = curses + 1 end
    end
    bonus = bonus - curses
    local total = math.max(0, res.power + bonus)
    local split = P.split(res.cards or p.hand, res.scoring, total)
    for s = 1, 4 do if split[s] > 0 then split[s] = split[s] + side.mods.suit[s] end end
    if side.rule.pokerDamage then split[1] = split[1] + side.rule.pokerDamage end
    -- Vidriera de las Casas: si puntúan los cuatro palos, +1 a cada efecto
    res.prism = false
    if side.mods.prism then
        local seen, n = {}, 0
        local sc = res.cards or p.hand
        for _, i in ipairs(res.scoring) do
            local suit = sc[i] and sc[i].s
            if suit and suit >= 1 and suit <= 4 and not seen[suit] then seen[suit] = true; n = n + 1 end
        end
        if n >= 4 then
            for s = 1, 4 do split[s] = split[s] + 1 end
            res.prism = true
        end
    end
    -- multiplicador: racha de bazas buenas, rubíes y resonancia con tus criaturas
    local mult, parts = 1, {}
    local streak = p.streak or 0
    if streak > 0 and res.order >= 2 then
        local x = 1 + math.min(1, .25 * streak)
        mult = mult * x; parts[#parts+1] = {"Racha", x}
    end
    local cnt, dom, domN = {0,0,0,0}, nil, 0
    local cards = res.cards or p.hand
    for _, i in ipairs(res.scoring) do
        local c = cards[i]
        if c.mod == "ruby" then mult = mult * 1.5; parts[#parts+1] = {"Rubí", 1.5} end
        if cnt[c.s] then cnt[c.s] = cnt[c.s] + 1; if cnt[c.s] > domN then dom, domN = c.s, cnt[c.s] end end
    end
    if dom and res.order >= 2 then
        local n = 0
        for l = 1, F.LANES do
            local u = side.lanes[l]
            if u and C.byId[u.id].suit == dom then n = n + 1 end
        end
        if n > 0 then local x = 1 + .25 * n; mult = mult * x; parts[#parts+1] = {"Resonancia", x} end
    end
    if (p.nextMult or 1) > 1 then mult = mult * p.nextMult; parts[#parts+1] = {"Furia", p.nextMult} end
    if side.rs and side.rs.flipMult then mult = mult * side.rs.flipMult; parts[#parts+1] = {"Carta girada", side.rs.flipMult} end
    if side.rule.pokerMult then mult = mult * side.rule.pokerMult; parts[#parts+1] = {side.rule.pokerMult < 1 and "Novato" or "Jefe", side.rule.pokerMult} end
    if mult > 1.001 then
        for s = 1, 4 do if split[s] > 0 then split[s] = math.floor(split[s] * mult + .5) end end
    end
    split[2] = split[2] + steel
    res.steel = steel
    res.curses = curses
    res.total = total
    res.bonus = bonus
    res.mult = mult
    res.multParts = parts
    res.split = split
    return res
end

function F.pokerSwap(f, side, idx)
    local p = side.poker
    F.undoClear(side)
    if f.outcome then return false, "El duelo ha terminado." end
    if p.used then return false, "Ya has usado la baza este turno." end
    if p.swapsLeft <= 0 then return false, "No te quedan cambios este turno." end
    if #idx == 0 then return false, "Marca las cartas de póker que quieras cambiar." end
    local before = P.evaluate(p.hand)
    p.prevHand = {}
    for i, c in ipairs(p.hand) do p.prevHand[i] = c end
    p.prevDiscardN = #p.discard
    for _, i in ipairs(idx) do
        p.discard[#p.discard+1] = p.hand[i]
        p.hand[i] = pokerTake(side)
    end
    p.swapsLeft = p.swapsLeft - 1
    local after = P.evaluate(p.hand)
    -- Cubilete de hueso: el primer cambio de cada turno que mejora la mano es gratis
    if side.mods.cup and not p.cupUsed and after and before and after.power > before.power then
        p.cupUsed = true
        p.swapsLeft = p.swapsLeft + 1
        relicFx(side, "cubilete", {msg="Cambio gratis", poker=true})
    end
    if after and before and (after.power < before.power) then
        -- mala suerte: compensa con un cambio extra el próximo turno, o puedes volver atrás
        p.luckNext = (p.luckNext or 0) + 1
        p.canRevert = true
        E.emit("bad_luck", {side=side.key})
    else
        p.canRevert = false
    end
    E.emit("poker_swap", {side=side.key, idx=idx})
    E.wait(.35)
    return true
end

-- Volver a la mano anterior tras un mal cambio: os cura a los dos.
F.REVERT_HEAL = 3
function F.pokerRevert(f, side)
    local p = side.poker
    F.undoClear(side)
    if f.outcome or p.used or not p.canRevert or not p.prevHand then return false, "No puedes volver atrás ahora." end
    local foe = other(f, side)
    for _, c in ipairs(p.hand) do
        local keep = false
        for _, o in ipairs(p.prevHand) do if o == c then keep = true end end
        if not keep then p.deck[#p.deck+1] = c end
    end
    -- las cartas descartadas en el cambio vuelven a la mano
    for i = #p.discard, (p.prevDiscardN or #p.discard) + 1, -1 do table.remove(p.discard, i) end
    p.hand = p.prevHand
    p.prevHand = nil
    p.canRevert = false
    p.luckNext = math.max(0, (p.luckNext or 0) - 1)
    E.emit("poker_revert", {side=side.key})
    E.wait(.3)
    heal(f, side, F.REVERT_HEAL)
    heal(f, foe, F.REVERT_HEAL)
    E.wait(.2)
    return true
end

function F.pokerPlay(f, side)
    local p = side.poker
    F.undoClear(side)
    if f.outcome then return false, "El duelo ha terminado." end
    if p.used then return false, "Ya has usado la baza este turno." end
    local res = F.pokerResult(f, side)
    if not res then return false, "No tienes cartas de póker." end
    p.used = true
    p.played = p.played + 1
    local foe = other(f, side)
    E.emit("poker_play", {side=side.key, res=res})
    E.wait(.85)
    local s = res.split
    if s[4] > 0 then side.mana = side.mana + s[4]; E.emit("mana", {side=side.key, n=s[4]}); E.wait(.15) end
    if s[3] > 0 then
        local healed = heal(f, side, s[3])
        if s[3] - healed > 0 then addShield(f, side, s[3] - healed) end
        E.wait(.15)
    end
    if s[2] > 0 then addShield(f, side, s[2]); E.wait(.15) end
    if s[1] > 0 then
        E.emit("bolt", {from={poker=side.key}, to={hero=foe.key}, suit=1, big=s[1] >= 5}); E.wait(.32)
        hitHero(f, foe, s[1])
    end
    -- Sello de sangre: cada baza cuesta 2 de vida (nunca mata)
    if side.mods.bloodSeal and not f.outcome then
        local lost = math.min(2, math.max(0, side.hp - 1))
        if lost > 0 then
            side.hp = side.hp - lost
            E.emit("hero_damage", {side=side.key, n=lost, soak=0})
            relicFx(side, "sello", {msg="Sello de sangre", hero=true})
            E.wait(.2)
            checkFaceDown(f, side)
        end
    end
    -- mala baza: el rival lo aprovecha y tu racha se corta
    if res.order <= 1 then
        p.streak = 0
        addShield(f, foe, 2)
        E.emit("bad_hand", {side=side.key, n=2}); E.wait(.3)
    else
        p.streak = (p.streak or 0) + 1
    end
    -- cartas hechizadas del rival: meten una Maldita en tu baraja
    for _, i in ipairs(res.scoring) do
        local c = (res.cards or p.hand)[i]
        if c.mod == "hex" then
            local fp = foe.poker
            table.insert(fp.deck, F.random(1, #fp.deck + 1), {r=0, s=4, mod="curse"})
            E.emit("curse_add", {side=foe.key}); E.wait(.3)
        end
    end
    -- el cristal puede romperse
    local scoringSet = {}
    for _, i in ipairs(res.scoring) do scoringSet[i] = true end
    for i, c in ipairs(p.hand) do
        if c.mod == "glass" and scoringSet[i] and F.random() < .25 then
            c.broken = true
            f.brokenPoker = f.brokenPoker or {}
            if c.pid then f.brokenPoker[c.pid] = true end
            E.emit("glass_break", {side=side.key, index=i, card=c})
            E.wait(.25)
        end
    end
    for _, c in ipairs(p.hand) do if not c.broken then p.discard[#p.discard+1] = c end end
    p.hand = {}
    p.bonus = 0
    p.nextMult = nil
    p.canRevert = false
    if side.rs then side.rs.flipMult = nil end
    E.emit("poker_done", {side=side.key})
    E.wait(.2)
    F.check(f)
    -- Cuerno de la Vigilia: con Trío o mejor, tus criaturas atacan ya (y otra vez al acabar el turno)
    if side.mods.charge and res.order >= 4 and not f.outcome then
        relicFx(side, "cuerno", {msg="¡A la carga!", sub="Tus criaturas atacan al instante", banner=true})
        E.wait(.5)
        F.attackPhase(f, side)
    end
    return true
end

-- Turnos ----------------------------------------------------------------
function F.startTurn(f, side)
    F.undoClear(side); F.undoClear(other(f, side))
    side.turns = side.turns + 1
    f.active = side.key
    side.shield = 0
    side.spellsThisTurn = 0
    side.playsThisTurn = 0
    side.cap = math.min(8, side.turns + 1) + side.mods.startCap + (side.capBonus or 0)
    side.mana = side.cap
    -- Frasco de Vesper: el maná guardado del turno anterior
    local carry = side.rs and side.rs.carry or 0
    if carry > 0 then side.mana = side.mana + carry; side.rs.carry = 0 end
    E.emit("turn", {side=side.key})
    E.wait(.75)
    -- el escudo inicial del duelo (mazo Cámara de sal, Farol de bronce, Hucha del Fiador): antes se perdía
    -- al poner el escudo a 0 en el primer turno
    if side.turns == 1 and (side.mods.startShield or 0) > 0 then addShield(f, side, side.mods.startShield) end
    if carry > 0 then relicFx(side, "frasco", {msg="Maná guardado +" .. carry, hero=true}) end
    checkFaceDown(f, side)
    if side.rule.turnShield then addShield(f, side, side.rule.turnShield) end
    if side.rule.turnHeal then heal(f, side, side.rule.turnHeal) end
    if f.round >= 12 then
        local n = f.round - 11
        E.emit("fatigue", {side=side.key, n=n})
        hitHero(f, side, n)
        if f.outcome then return end
    end
    if side.turns > 1 then F.draw(f, side) end
    for l = 1, F.LANES do
        local u = side.lanes[l]
        if u then
            u.sick = false
            if u.kw.grow then buff(f, side, l, 1, 1); E.wait(.1) end
        end
    end
    -- Las cuatro sillas: mesa completa
    if side.mods.fourChairs then
        local full = true
        for l = 1, F.LANES do if not side.lanes[l] then full = false end end
        if full then
            relicFx(side, "cuatro_sillas", {msg="Mesa completa", sub="+1/+1 a tus criaturas y +1 de maná", banner=true})
            E.wait(.3)
            for l = 1, F.LANES do buff(f, side, l, 1, 1) end
            side.mana = side.mana + 1
            E.emit("mana", {side=side.key, n=1})
            E.wait(.2)
        end
    end
    for l = 1, F.LANES do
        local u = side.lanes[l]
        if u and not u.mute and C.byId[u.id].turn then trigger(f, side, l, C.byId[u.id].turn, u) end
    end
    -- Refuerzos detrás con behind.turn (behind.hurt: solo si la criatura de delante está herida)
    for l = 1, F.LANES do
        local u = side.lanes[l]
        local bh = u and u.backup and not u.mute and C.byId[u.backup.id].behind
        if bh and bh.turn and not f.outcome and (not bh.hurt or u.hp < u.max) then trigger(f, side, l, bh.turn, u) end
    end
    for _, ar in ipairs(side.artifacts) do
        local tr = C.byId[ar.id].turn
        if tr and not f.outcome then
            E.emit("artifact_pulse", {side=side.key, id=ar.id})
            trigger(f, side, nil, tr, nil)
        end
    end
    if f.outcome then return end
    local p = side.poker
    pokerDeal(side)
    p.used = false
    p.cupUsed = false
    p.swapsLeft = side.mods.swaps + auraSum(side, "swap") + (p.luckNext or 0)
    if (p.luckNext or 0) > 0 then E.emit("luck_bonus", {side=side.key, n=p.luckNext}) end
    p.luckNext = 0
    E.emit("poker_new", {side=side.key})
end

local function attack(f, side, lane)
    local u = side.lanes[lane]
    if not u or f.outcome then return end
    if u.stun then
        u.stun = false
        E.emit("stun_end", {side=side.key, lane=lane})
        return
    end
    if u.sick and not u.kw.haste then return end
    local atk = F.attackOf(f, side, lane)
    if atk <= 0 then return end
    if u.kw.stealth then
        u.kw.stealth = nil
        E.emit("reveal", {side=side.key, lane=lane})
        -- Al desvelarse: efecto de la carta al salir del Acecho
        local uv = C.byId[u.id].unveil
        if uv and not u.mute then
            E.emit("tag", {side=side.key, lane=lane, text="Se desvela"})
            trigger(f, side, lane, uv, u)
            if f.outcome or side.lanes[lane] ~= u then return end
            atk = F.attackOf(f, side, lane)
            if atk <= 0 then return end
        end
    end
    -- Al atacar: efecto del Refuerzo de detrás (behind.attack) y de sus equipos (equip.attack; equip.fresh: solo el
    -- turno en que entró). Solo cartas que tienen esos campos.
    local fx = F.attackFx(u)
    if fx then
        for _, t in ipairs(fx) do
            trigger(f, side, lane, t, u)
            if f.outcome or side.lanes[lane] ~= u then return end
        end
        atk = F.attackOf(f, side, lane)
        if atk <= 0 then return end
    end
    local foe = other(f, side)
    local def = foe.lanes[lane]
    if u.kw.flying or not def then
        E.emit("attack", {side=side.key, lane=lane, to={hero=foe.key}})
        E.wait(.2)
        local dealt = hitHero(f, foe, atk)
        if u.kw.drain then heal(f, side, dealt) end
    else
        E.emit("attack", {side=side.key, lane=lane, to={side=foe.key, lane=lane}})
        E.wait(.2)
        local thorns = F.hasThorns(foe, def)
        local before = def.aegis and atk or def.hp
        local ctx = {side=side, foe=foe, lane=lane, u=u, atk=atk, before=before}
        attackCtx = ctx
        local dealt = damageUnit(f, foe, lane, atk, u.kw.deadly)
        attackCtx = nil
        local excess = ctx.excess or ((not foe.lanes[lane]) and atk - before or 0)
        if excess > 0 then
            E.wait(.1)
            E.emit("overflow", {side=side.key, lane=lane, to={hero=foe.key}, n=excess})
            dealt = dealt + hitHero(f, foe, excess)
        end
        if u.kw.drain then heal(f, side, dealt) end
        -- Venganza: si el defensor muere, se lleva al atacante con él
        if def.kw.vengeance and foe.lanes[lane] ~= def and side.lanes[lane] == u then
            E.wait(.15)
            E.emit("vengeance", {side=side.key, lane=lane})
            kill(f, side, lane, "vengeance")
        end
        if thorns and side.lanes[lane] == u then
            E.wait(.12)
            damageUnit(f, side, lane, 2)
        end
    end
    E.wait(.3)
end

-- Efectos «al atacar» de una criatura (nil si no tiene ninguno). Silenciada: ninguno.
function F.attackFx(u)
    if u.mute then return nil end
    local out
    local bh = u.backup and C.byId[u.backup.id] and C.byId[u.backup.id].behind
    if bh and bh.attack then out = {bh.attack} end
    for _, id in ipairs(u.equips or {}) do
        local eq = C.byId[id] and C.byId[id].equip
        if eq and eq.attack and (not eq.fresh or u.sick) then
            out = out or {}
            out[#out+1] = eq.attack
        end
    end
    return out
end

-- Termina el turno del lado activo: sus criaturas atacan.
function F.attackPhase(f, side)
    F.undoClear(side)
    for l = 1, F.LANES do
        attack(f, side, l)
        if f.outcome then return end
    end
end

-- Turno completo del jugador -> rival -> jugador.
function F.endTurn(f)
    if f.outcome or f.active ~= "p" then return false end
    -- baza sin usar: el rival gana potencia para su próxima baza
    local pp = f.p.poker
    if not pp.used and #pp.hand > 0 then
        f.e.poker.bonus = f.e.poker.bonus + 2
        pp.streak = 0
        E.emit("idle_baza", {n=2}); E.wait(.4)
    end
    -- Frasco de Vesper: guarda hasta 3 de maná sin gastar
    if f.p.mods.manaCarry then
        f.p.rs = f.p.rs or {}
        f.p.rs.carry = math.min(3, math.max(0, f.p.mana))
    end
    F.attackPhase(f, f.p)
    if f.outcome then return true end
    F.startTurn(f, f.e)
    if f.outcome then return true end
    F.ai(f)
    if f.outcome then return true end
    -- instantáneos: antes de que ataquen sus criaturas puedes responder
    if E.react and F.hasInstant(f, f.p) then
        E.react(f)
        if f.outcome then return true end
    end
    F.attackPhase(f, f.e)
    if f.outcome then return true end
    f.round = f.round + 1
    F.startTurn(f, f.p)
    return true
end

-- ¿Tiene el lado alguna carta instantánea que pueda lanzar ahora mismo?
function F.isInstant(inst) return inst and C.byId[inst.id].instant == true end
function F.hasInstant(f, side)
    for i, inst in ipairs(side.hand) do
        if F.isInstant(inst) and F.canPlay(f, side, i) then return true end
    end
    return false
end

function F.begin(f)
    F.startTurn(f, f.p)
end

-- Inteligencia del rival ------------------------------------------------
local function unitValue(f, side, l)
    local u = side.lanes[l]
    if not u then return 0 end
    return F.attackOf(f, side, l) * 1.2 + u.hp * .6 + C.byId[u.id].cost * .5
end

-- IA para la Casa de Eclipse ---------------------------------------------------------
-- Valor de quitarle las habilidades a una criatura (Silencio).
local function silenceValue(f, side, l)
    local u = side.lanes[l]
    if not u or u.mute then return 0 end
    local c = C.byId[u.id]
    local s = u.aegis and 1.2 or 0
    for k in pairs(u.kw) do s = s + (k == "deadly" and 1.6 or k == "drain" and 1 or k == "flying" and 1 or .7) end
    if c.turn then s = s + 2 end
    if c.aura then s = s + 1.8 end
    if c.death then s = s + 1.2 end
    return s
end
F.silenceValue = silenceValue

local LEGACY = {hero_damage=true, damage_front=true, damage_enemy_units=true, shield=true, heal=true, draw=true,
    stun_enemy_units=true, buff_random_ally=true, bounce_front=true, buff_others=true, summon=true, mana=true,
    damage_random_enemy=true, stun_front=true, tsunami=true, aegis_others=true, drain_hero=true, destroy_strongest=true}

-- Valor de un efecto de criatura (lane = carril donde quedará la criatura). all=false: ignora los efectos
-- antiguos (la IA ya los valoraba a su manera y así no cambia cómo juega las cartas de siempre).
local function trigValue(f, side, t, lane, all, selfA, selfH)
    if not t then return 0 end
    if type(t[1]) == "table" then
        local s = 0
        for _, sub in ipairs(t) do s = s + trigValue(f, side, sub, lane, true, selfA, selfH) end
        return s
    end
    local kind, n = t[1], t[2] or 0
    if LEGACY[kind] and not all then return 0 end
    local foe = other(f, side)
    local room = F.HAND - (#side.hand - 1)
    local others = 0
    for l = 1, F.LANES do if side.lanes[l] and l ~= lane then others = others + 1 end end
    if kind == "foresee" then return room > 0 and 1.3 + n * .15 or 0
    elseif kind == "draw" then return math.min(n, room) * 1.2
    elseif kind == "draw_to" then return math.max(0, math.min(n - (#side.hand - 1), room)) * 1.2
    elseif kind == "pilfer" then return (#foe.deck + #foe.discard > 0) and math.min(n, room + 1) * 1.3 or 0
    elseif kind == "discard_enemy" then return math.min(n, #foe.hand) * 1.2
    elseif kind == "recall" then
        local k = 0
        for _, inst in ipairs(side.discard) do if C.byId[inst.id].type == "unit" then k = k + 1 end end
        return math.min(n, k, room) * 1.5
    elseif kind == "silence_front" then return lane and silenceValue(f, foe, lane) or 0
    elseif kind == "silence_enemy_units" then
        local s = 0
        for l = 1, F.LANES do s = s + silenceValue(f, foe, l) end
        return s
    elseif kind == "weaken_front" then
        local u = lane and foe.lanes[lane]
        if not u then return 0 end
        if u.hp <= n then return 2 + unitValue(f, foe, lane) end
        return n * .9
    elseif kind == "devour" then
        local vl = weakestAlly(f, side, lane)
        if not vl then return 0 end
        local v = side.lanes[vl]
        return (math.max(0, v.atk) + math.max(0, v.hp)) * .55 - unitValue(f, side, vl) * .6 + (C.byId[v.id].death and 1.5 or 0)
    elseif kind == "buff_self" then return n * 1.6
    elseif kind == "buff_per_ally" then return others * n * 1.6
    elseif kind == "mirror_self" then
        local free = 0
        for l = 1, F.LANES do if not side.lanes[l] and l ~= lane then free = free + 1 end end
        return free > 0 and ((selfA or 0) + (selfH or 0) * .6 + 1) or 0
    elseif kind == "summon" then
        local free = 0
        for l = 1, F.LANES do if not side.lanes[l] and l ~= lane then free = free + 1 end end
        return (free > 0 or others > 0 or lane) and n * 1.5 or 0
    elseif kind == "stun_enemy_units" then
        local s = 0
        for l = 1, F.LANES do if foe.lanes[l] then s = s + F.attackOf(f, foe, l) * .6 end end
        return s
    elseif kind == "stun_strongest" then return 2
    elseif kind == "stealth_allies" then return others * .8 + .5
    elseif kind == "steal_front" then return 3
    elseif kind == "ramp" then return math.max(.5, 4 - side.turns * .4)
    elseif kind == "mana" then return n * .5
    elseif kind == "heal" then return math.min(n, side.max - side.hp) * .5
    elseif kind == "self_hurt" then return side.hp > 12 and -n * .3 or -n * 1.2
    end
    return 0
end
F.trigValue = trigValue

-- Puntos extra de una criatura de Eclipse por sus efectos nuevos (al entrar, combo, al desvelarse, al morir, cada turno).
local function eclipseUnitBonus(f, side, inst, t, c)
    local a, h = C.stats(inst.id, inst.up)
    local s = trigValue(f, side, c.enter, t.lane, false, a, h)
    if c.combo and f.active == side.key and (side.playsThisTurn or 0) > 0 then
        s = s + trigValue(f, side, c.combo, t.lane, true, a, h)
    elseif c.combo then
        s = s + .3
    end
    if c.unveil and c.kw.stealth then s = s + trigValue(f, side, c.unveil, t.lane, true, a, h) * .6 + .4 end
    if c.death then s = s + trigValue(f, side, c.death, t.lane, false, a, h) * .5 end
    if c.turn then s = s + trigValue(f, side, c.turn, t.lane, false, a, h) * 1.5 end
    return s
end

-- Puntuación de los hechizos nuevos de Eclipse (nil si no es uno de ellos).
local function eclipseSpellScore(f, side, inst, t, c, v, cost)
    local e = c.effect
    local foe = other(f, side)
    local tside = t.side and (t.side == "p" and f.p or f.e)
    local u = tside and tside.lanes[t.lane]
    local room = F.HAND - (#side.hand - 1)
    local s
    if e == "foresee" then s = room > 0 and 1.1 + v * .2 or -1
    elseif e == "weaken" then
        if u.hp <= v then s = 2 + unitValue(f, tside, t.lane)
        else s = v * .8 + math.min(v, u.atk) * .3 end
    elseif e == "silence" then s = silenceValue(f, tside, t.lane) - .6
    elseif e == "silence_stun" then
        s = silenceValue(f, tside, t.lane) + (u.stun and 0 or F.attackOf(f, tside, t.lane) * .5) - .3
    elseif e == "veil" then
        if u.aegis and u.kw.stealth then return -1 end
        local threat = foe.lanes[t.lane] and F.attackOf(f, foe, t.lane) or 0
        s = .6 + unitValue(f, side, t.lane) * .2 + (threat >= u.hp and not u.aegis and 1.5 or 0)
        if f.active ~= side.key and threat >= u.hp and not u.aegis then s = s + unitValue(f, side, t.lane) * .4 end
    elseif e == "recall" then
        local k = 0
        for _, inst2 in ipairs(side.discard) do if C.byId[inst2.id].type == "unit" then k = k + 1 end end
        k = math.min(k, v, room)
        s = k > 0 and k * 1.6 or -2
    elseif e == "sacrifice_draw" then
        local c2 = C.byId[u.id]
        s = math.min(v, room) * 1.2 + (c2.death and not u.mute and 2 or 0) + (u.backup and 1 or 0) - unitValue(f, side, t.lane) * .6
        if c2.token == true then s = s + 1 end
    elseif e == "discard_enemy" then
        s = #foe.hand > 0 and math.min(v, #foe.hand) * 1.3 or -1
    elseif e == "tuck" then s = 2.5 + unitValue(f, tside, t.lane) * 1.1
    elseif e == "mirror_ally" then s = unitValue(f, side, t.lane) * .8 - .5
    elseif e == "ramp" then s = math.max(.5, 4.5 - side.turns * .45)
    elseif e == "dup_hand" then
        local src
        for _, h in ipairs(side.hand) do if h.uid == t.handUid then src = h end end
        if not src or C.byId[src.id].effect == "dup_hand" or room <= 0 then return -2 end
        local k = C.cost(src.id, src.up)
        -- vale más si la copia se puede jugar pronto
        s = .5 + k * .4 - (k > side.mana - cost + 2 and 1 or 0)
    elseif e == "vanish" then
        local threat = foe.lanes[t.lane] and F.attackOf(f, foe, t.lane) or 0
        if f.active ~= side.key and threat >= u.hp and not u.aegis then s = 1.2 + unitValue(f, side, t.lane) * .5
        else s = -1 end
    elseif e == "shadow_mana" then
        local k = 0
        for l = 1, F.LANES do if side.lanes[l] then k = k + 1 end end
        s = -1
        for _, other2 in ipairs(side.hand) do
            if other2 ~= inst and k > 0 then
                local oc = F.costOf(f, side, other2)
                if oc > side.mana - cost and oc <= side.mana - cost + k then s = 2.5 end
            end
        end
    elseif e == "life_draw" then s = side.hp > 12 and math.min(v, room) * 1.2 - 1 or -2
    elseif e == "eclipse_small" then
        s = -1.5
        for l = 1, F.LANES do
            if foe.lanes[l] and F.attackOf(f, foe, l) <= v then s = s + 1.5 + unitValue(f, foe, l) * .6 end
            if side.lanes[l] and F.attackOf(f, side, l) <= v then s = s - unitValue(f, side, l) * .9 end
        end
    elseif e == "stun_all" then
        s = -1
        for l = 1, F.LANES do
            local fu = foe.lanes[l]
            if fu and not fu.stun then s = s + F.attackOf(f, foe, l) * .6 end
        end
    elseif e == "hand_damage" then
        local n = #side.hand - 1
        if n >= foe.hp + foe.shield then return 100 end
        s = n * .7 - .5
    elseif e == "rummage" then
        -- descarta la carta más barata (que no sea esta) y roba
        local src
        for _, h in ipairs(side.hand) do if h.uid == t.handUid then src = h end end
        if not src then return -2 end
        local k = C.cost(src.id, src.up)
        local cheapest = true
        for _, h in ipairs(side.hand) do if h ~= inst and h ~= src and C.cost(h.id, h.up) < k then cheapest = false end end
        s = math.min(v, room + 1) * 1.1 - 1 - k * .25 - (cheapest and 0 or 1.5)
    elseif e == "pilfer" then
        s = (#foe.deck + #foe.discard > 0) and math.min(v, room) * 1.3 or -1
    elseif e == "eclipse_total" then
        s = -3
        for l = 1, F.LANES do
            s = s + unitValue(f, foe, l) * .9
            if side.lanes[l] then s = s - F.attackOf(f, side, l) * .3 end
        end
    end
    if s and c.combo and f.active == side.key and (side.playsThisTurn or 0) > 0 then s = s + trigValue(f, side, c.combo, nil, true) end
    return s
end

local function scorePlay(f, side, inst, t)
    local c = C.byId[inst.id]
    local foe = other(f, side)
    local v = C.value(inst.id, inst.up)
    local cost = F.costOf(f, side, inst, t)
    if c.type == "artifact" then return 3 + cost * .6 end
    if c.type == "reinforce" then
        local a, h = C.stats(inst.id, inst.up)
        local front = side.lanes[t.lane]
        local threat = foe.lanes[t.lane] and F.attackOf(f, foe, t.lane) or 0
        local s = .5 + a * .8 + h * .4 + (front and threat >= front.hp and 1.5 or 0) - cost * .15
        -- Refuerzos nuevos (behind / pareja): valen más detrás de la criatura adecuada; sobre todo, detrás de su pareja
        if front and (c.behind or c.pair) then
            local bh = c.behind or {}
            s = s + (bh.atk or 0) * .9 + (bh.turn and 1.5 or 0) + (bh.attack and 1.2 or 0)
            if bh.kw then s = s + ((bh.kw == "haste" and front.sick and not front.kw.haste) and 2.5 or (front.kw[bh.kw] and 0 or .8)) end
            if c.pair and c.pair == front.id then
                local pb = c.pairBonus or {}
                s = s + 3 + (pb.atk or 0) * .9 + (pb.kw and not front.kw[pb.kw] and ((pb.kw == "haste" and front.sick) and 2.5 or .8) or 0)
            end
        end
        return s
    end
    if c.type == "equip" then
        local a, h = C.equipOf(inst.id, inst.up)
        local s = 1.5 + a * .9 + h * .5 + (side.lanes[t.lane] and unitValue(f, side, t.lane) * .2 or 0)
        -- equipos nuevos: efecto al atacar (mejor en una criatura que pueda atacar ya) y los que pasan al Refuerzo
        local eq, u = c.equip, side.lanes[t.lane]
        if u and eq.attack and (not eq.fresh or (u.sick and u.kw.haste) or (u.sick and eq.kw == "haste")) then
            s = s + ((u.sick and not u.kw.haste and eq.kw ~= "haste") and .3 or 1.2)
        end
        if u and eq.transfer then s = s + (u.backup and 1 or .3) end
        return s
    end
    if c.type == "unit" then
        local a, h = C.stats(inst.id, inst.up)
        local s = a * 1.0 + h * .6 + cost * .45 + 1.5
        local opp = foe.lanes[t.lane]
        if opp then
            local oa = F.attackOf(f, foe, t.lane)
            s = s + oa * .7                         -- bloquea un atacante
            if a >= opp.hp and not opp.aegis then s = s + 2.5 end
            if oa >= h then s = s - 1.5 end
        else
            s = s + (c.kw.flying and 0 or 1.2)
        end
        if c.enter and c.enter[1] == "damage_front" and opp then s = s + 2 end
        if c.enter and c.enter[1] == "bounce_front" and opp then s = s + 2.5 end
        if c.enter and c.enter[1] == "tsunami" then
            for l = 1, F.LANES do
                if foe.lanes[l] then s = s + 1.2 + unitValue(f, foe, l) * .25 end
            end
        end
        if c.enter and c.enter[1] == "aegis_others" then
            for l = 1, F.LANES do if side.lanes[l] then s = s + 1.2 end end
        end
        if c.enter and c.enter[1] == "stun_front" and opp then s = s + 1.5 end
        if c.death and c.death[1] == "damage_enemy_units" then s = s + 1 end
        if c.turn and c.turn[1] == "damage_enemy_units" then s = s + 2 end
        s = s + eclipseUnitBonus(f, side, inst, t, c)
        return s
    end
    local e = c.effect
    local tside = t.side and (t.side == "p" and f.p or f.e)
    if e == "damage" then
        if t.hero then
            if v >= foe.hp + foe.shield then return 100 end
            return v * .7
        end
        local u = tside.lanes[t.lane]
        if u.aegis then return .5 end
        if v >= u.hp then return 3 + unitValue(f, tside, t.lane) end
        return v * .4
    elseif e == "damage_all_enemy" then
        local s = v * .7
        for l = 1, F.LANES do
            local u = foe.lanes[l]
            if u then s = s + (u.hp <= v and 2 + unitValue(f, foe, l) * .6 or v * .4) end
        end
        if v >= foe.hp + foe.shield then s = 100 end
        return s
    elseif e == "destroy_all" then
        local s = 0
        for l = 1, F.LANES do s = s + unitValue(f, foe, l) - unitValue(f, side, l) end
        return s - 3
    elseif e == "bounce" then
        if t.side == side.key then return -5 end
        return unitValue(f, tside, t.lane) * .6 - 1
    elseif e == "draw_shield" then return 3 + (7 - #side.hand) * .3
    elseif e == "heal_shield" then return math.min(v, side.max - side.hp) * .6 + v * .3
    elseif e == "bounce_all_enemy" then
        local s = -2
        for l = 1, F.LANES do s = s + unitValue(f, foe, l) * .6 end
        return s
    elseif e == "buff_thorns" then return 2 + v
    elseif e == "heal_buff" then
        local s = math.min(v, side.max - side.hp) * .5
        for l = 1, F.LANES do if side.lanes[l] then s = s + 1.5 end end
        return s
    elseif e == "mana" then
        -- Útil si permite jugar algo más caro.
        for i, other in ipairs(side.hand) do
            if other ~= inst then
                local oc = F.costOf(f, side, other)
                if oc > side.mana - cost and oc <= side.mana - cost + v then return 2.5 end
            end
        end
        return -1
    elseif e == "copy" then return unitValue(f, tside, t.lane) * .9
    elseif e == "destroy_small" then return 2 + unitValue(f, tside, t.lane)
    elseif e == "steal" then return 3 + unitValue(f, tside, t.lane) * 1.8
    elseif e == "wheel" then return side.poker.used and -1 or 2
    elseif e == "stare" then
        local u = tside.lanes[t.lane]
        if u.stun then return -1 end
        return 1.2 + unitValue(f, tside, t.lane) * .45
    elseif e == "offering" then
        -- solo compensa con criaturas casi inútiles (o que dejan algo al morir)
        local u = tside.lanes[t.lane]
        local c2 = C.byId[u.id]
        local gain = 1.8 + math.min(math.max(0, u.hp), side.max - side.hp) * .35
            + (c2.death and 2 or 0) + (u.backup and 1 or 0)
        return gain - unitValue(f, side, t.lane) * .55
    elseif e == "reap" then
        if t.side == side.key then return -5 end
        return 2 + unitValue(f, tside, t.lane) + math.min(tside.lanes[t.lane].hp, side.max - side.hp) * .3
    elseif e == "execute" then return 2 + unitValue(f, tside, t.lane)
    elseif e == "damage_split" then return v * .6
    elseif e == "drain_hero" then return v * .8
    elseif e == "draw" then return 1.5 + v * .5
    elseif e == "summon" then return 2 + v
    elseif e == "aegis_all" or e == "buff_all" then
        local n = 0
        for l = 1, F.LANES do if side.lanes[l] then n = n + 1 end end
        return n * 1.5 - .5
    elseif e == "poker_mult" then return side.poker.used and -2 or 2.5
    end
    local es = eclipseSpellScore(f, side, inst, t, c, v or 0, cost)
    if es then return es end
    return 0
end
F.scorePlay = scorePlay

function F.ai(f)
    local side = f.e
    local diff = f.difficulty
    local p = side.poker
    -- 1) Póker: cambiar si la mano es floja y luego jugarla.
    if diff ~= "Aprendiz" then
        local res = P.evaluate(p.hand)
        if res.order <= 2 and p.swapsLeft > 0 then
            local swap = P.suggestSwap(p.hand, side.rule.suit)
            if #swap > 0 then F.pokerSwap(f, side, swap) end
        end
    end
    F.pokerPlay(f, side)
    if f.outcome then return end
    -- 2) Cartas, de mayor a menor valor.
    local limit = diff == "Aprendiz" and 2 or 6
    for _ = 1, limit do
        local best, bi, bt
        for i, inst in ipairs(side.hand) do
            if F.costOf(f, side, inst) <= side.mana then
                for _, t in ipairs(F.targets(f, side, i)) do
                    local tt = (not t.none) and t or nil
                    local s = scorePlay(f, side, inst, t)
                    if diff == "Aprendiz" then s = s + F.random() * 2 end
                    if not best or s > best then best, bi, bt = s, i, tt end
                end
            end
        end
        if not bi or best < .8 then break end
        F.play(f, side, bi, bt)
        E.wait(.25)
        if f.outcome then return end
    end
end

-- Para la interfaz: ¿queda algo útil por hacer?
function F.hasMoves(f)
    local side = f.p
    if not side.poker.used and #side.poker.hand > 0 then return true end
    for i, inst in ipairs(side.hand) do
        if F.costOf(f, side, inst) <= side.mana and #F.targets(f, side, i) > 0 then return true end
    end
    return false
end

return F
