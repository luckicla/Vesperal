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
F.HAND = 7          -- mano máxima BASE: la real la da F.handMax(side) (suben los artefactos, el Cangrejo cargado...)
F.OVERFLOW = 8      -- Desborde: 8 cartas o más en la mano
F.SCARCE = 4        -- Penuria: 4 cartas o menos en la mano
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
    local f = {uid=0, round=1, active="p", enemyId=enemy.id, outcome=nil, tutorial=run.tutorial, rngState=rngState, deaths=0}
    F.bindRng(f)
    F.bindRun(f, run)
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
    if #side.hand >= F.handMax(side) then return false end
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
    p.dbl = nil
end

-- Estado ----------------------------------------------------------------
function F.check(f)
    if f.outcome then return f.outcome end
    if f.e.hp <= 0 then f.outcome = "win"
    elseif f.p.hp <= 0 then f.outcome = "lose" end
    if f.outcome then E.emit("outcome", {result=f.outcome}) end
    return f.outcome
end

-- Refuerzos detrás de una criatura (Formación N): u.backup es siempre el PRIMERO; cuando hay dos o más, la lista entera
-- (u.backups, con u.backups[1] == u.backup) manda. F.backupList(u) devuelve siempre la lista (puede estar vacía).
function F.backupList(u)
    return u.backups or (u.backup and {u.backup} or {})
end
local function setBackups(u, list)
    if #list == 0 then u.backup, u.backups = nil, nil
    elseif #list == 1 then u.backup, u.backups = list[1], nil
    else u.backup, u.backups = list[1], list end
end
-- Cuántos Refuerzos admite la criatura (Formación N de la carta, de un Equipo o de un hechizo). Silenciada: 1.
function F.formationOf(u)
    if u.mute then return 1 end
    return math.max(C.byId[u.id].formation or 1, u.formation or 1)
end
function F.backupRoom(u) return F.formationOf(u) - #F.backupList(u) end
local function addBackup(u, b)
    local nl = {}
    for i, x in ipairs(F.backupList(u)) do nl[i] = x end
    nl[#nl+1] = b
    setBackups(u, nl)
end

-- Auras de la mesa: suma de un campo numérico (aura = {atk=1, ...}) de tus criaturas y artefactos. Una criatura Enamorada
-- (el Jester de enfrente) no da su aura.
local function auraSum(side, key)
    local n = 0
    for l = 1, F.LANES do
        local u = side.lanes[l]
        if u and not u.mute and not u.enamored then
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
-- Auras de mano (Desborde, Penuria...) que se activan con un campo verdadero.
local function auraFlag(side, key)
    for l = 1, F.LANES do
        local u = side.lanes[l]
        if u and not u.mute and not u.enamored then
            local a = C.byId[u.id].aura
            if a and a[key] then return true end
        end
    end
    for _, ar in ipairs(side.artifacts or {}) do
        local a = C.byId[ar.id].aura
        if a and a[key] then return true end
    end
    return false
end
-- Multiplicador de un campo (handMult = 2): se multiplican entre sí, sin tope.
local function auraMult(side, key)
    local m = 1
    for l = 1, F.LANES do
        local u = side.lanes[l]
        if u and not u.mute and not u.enamored then
            local a = C.byId[u.id].aura
            if a and a[key] then m = m * a[key] end
        end
    end
    for _, ar in ipairs(side.artifacts or {}) do
        local a = C.byId[ar.id].aura
        if a and a[key] then m = m * a[key] end
    end
    return m
end

-- Mano máxima: (7 + lo que sube «al morir: mano máxima +N» en este duelo + auras handMax) x cada aura handMult. Sin tope: los x2 se acumulan.
function F.handMax(side)
    local n = F.HAND + (side.handBonus or 0) + auraSum(side, "handMax")
    return math.max(1, math.floor(n * auraMult(side, "handMult") + .0001))
end

-- Fichas de la expedición (0 fuera de ella o para el rival). Solo las usa el lado del jugador.
function F.fichas(f, side)
    local r = f.run
    if side and side.key ~= "p" then return 0 end
    return r and type(r.fichas) == "number" and r.fichas or 0
end
-- f.run: acceso a la expedición SIN referencia circular (la expedición guarda el duelo y se serializa).
function F.bindRun(f, run)
    if not f then return end
    if run and type(run.fichas) == "number" then f.run = setmetatable({}, {__index = run, __newindex = run})
    else f.run = nil end
end

-- ¿Tiene la criatura la palabra clave k ahora mismo? Las suyas, más las que dan un Desborde/Penuria o un aura de mano.
-- Cartas en la mano de un lado. En las vistas online del rival (o del todos contra todos) la mano puede no estar: allí solo
-- se sabe cuántas tiene (handCount).
local function handN(side)
    if type(side.hand) == "table" then return #side.hand end
    return tonumber(side.handCount) or 0
end
F.handN = handN

function F.has(f, side, u, k)
    if u.kw[k] then return true end
    if k == "haste" and u.tempHaste then return true end
    if u.mute then return false end
    local c = C.byId[u.id]
    local n = handN(side)
    if k == "flying" and c.overflow and c.overflow.kw == "flying" and n >= F.OVERFLOW then return true end
    if k == "haste" and n >= F.OVERFLOW and auraFlag(side, "overflowHaste") then return true end
    if k == "fury" and n <= F.SCARCE and auraFlag(side, "scarceFury") then return true end
    if k == "grow" and u.kw.pot and auraFlag(side, "potGrow") then return true end
    return false
end

-- Bonos «en vivo» de una criatura (no tocan u.atk ni u.hp): Atesorar, Bote, Tahúr, Sanguinario, Templado, Desborde y
-- Penuria de la propia carta y el ataque temporal de este turno. Devuelve ataque extra y vida extra.
local function liveBonus(f, side, u)
    local a, h = 0, 0
    local k = u.kw
    local c = C.byId[u.id]
    if k.hoard then local n = handN(side); a = a + n; h = h + n end
    if k.pot then local n = math.min(5, math.floor(F.fichas(f, side) / 20)); a = a + n; h = h + n end
    if k.gambler then a = a + math.min(6, side.poker and side.poker.played or 0) + auraSum(side, "gamblerAtk") end
    if k.bloodthirst then local n = u.kills or 0; a = a + n; h = h + n end
    if k.tempered then
        local n = #(u.equips or {}) * (c.temperX or 1)
        a = a + n; h = h + n
    end
    if not u.mute then
        if c.scarce and handN(side) <= F.SCARCE then a = a + (c.scarce.atk or 0); h = h + (c.scarce.hp or 0) end
        if c.overflow and handN(side) >= F.OVERFLOW then a = a + (c.overflow.atk or 0); h = h + (c.overflow.hp or 0) end
    end
    return a + (u.tempAtk or 0), h
end
-- Vida real (la que cuenta para morir) y máxima real de una criatura de la mesa.
function F.hpOf(f, side, u)
    local _, h = liveBonus(f, side, u)
    return u.hp + h
end

function F.attackOf(f, side, lane)
    local u = side.lanes[lane]
    if not u then return 0 end
    local a = u.atk
    for l = 1, F.LANES do
        local o = side.lanes[l]
        if o and l ~= lane and not o.mute and not o.enamored and C.byId[o.id].aura and C.byId[o.id].aura.atk then
            a = a + C.byId[o.id].aura.atk
        end
    end
    for _, ar in ipairs(side.artifacts or {}) do
        local au = C.byId[ar.id].aura
        if au and au.atk then a = a + au.atk end
    end
    -- Refuerzos detrás (campo behind.atk) y su bonificación de pareja (pairBonus.atk): solo mientras sigan detrás
    if u.backup and not u.mute then a = a + F.behindAtk(u) end
    -- Atesorar, Bote, Tahúr, Sanguinario, Templado...
    a = a + (liveBonus(f, side, u))
    -- Ira: +2 de ataque mientras está herida
    if F.has(f, side, u, "fury") and u.hp < u.max then a = a + 2 end
    return math.max(0, a)
end

-- Ataque extra que dan los Refuerzos de detrás a su criatura: behind.atk, y pairBonus.atk si está detrás de su pareja.
-- Las cartas sin esos campos dan 0 (todo sigue igual que antes).
function F.behindAtk(u)
    local n = 0
    for _, bk in ipairs(F.backupList(u)) do
        local b = C.byId[bk.id]
        if b then
            n = n + (b.behind and b.behind.atk or 0)
            if b.pair and b.pair == u.id and b.pairBonus and b.pairBonus.atk then n = n + b.pairBonus.atk end
        end
    end
    return n
end

-- Números reales de una criatura para pintarla: ataque (con auras y todo), vida y vida máxima.
--   * criatura de la mesa (inst = la tabla de side.lanes): ataque = F.attackOf, vida y máxima con los bonos en vivo.
--   * carta de la mano (inst = {uid, id, up}): lo que tendría ahora mismo al entrar (sin auras ni equipos).
function F.liveStats(f, side, inst)
    if inst.kw and inst.atk ~= nil then
        local lane
        for l = 1, F.LANES do if side.lanes[l] == inst then lane = l end end
        local ba, bh = liveBonus(f, side, inst)
        local atk = lane and F.attackOf(f, side, lane) or math.max(0, inst.atk + ba)
        return atk, inst.hp + bh, inst.max + bh
    end
    local c = C.byId[inst.id]
    local a, h = C.stats(inst.id, inst.up)
    if not a then return nil end
    local kw = {}
    for k, v in pairs(c.kw or {}) do kw[k] = v end
    local fake = {id=inst.id, kw=kw, atk=a, hp=h, max=h, kills=inst.kills, equips=nil}
    local ba, bh = liveBonus(f, side, fake)
    return math.max(0, a + ba), h + bh, h + bh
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
local makeUnit, damageUnit, attack, buff
-- Quién causa las muertes que ocurren ahora mismo (Sanguinario y «Al matar»): {side=, lane=, u=} una criatura, o
-- {side=, group=true} (Baño de sangre: cuenta para todas tus criaturas con Sanguinario). nil: nadie (hechizos, artefactos).
local killer

-- Enamorada: una criatura que tiene enfrente a un Jester (Seducir) no ataca, no hace sus efectos de cada turno ni da auras.
-- No se guarda como estado propio: depende de quién tenga enfrente ahora mismo.
function F.isEnamored(f, side, lane)
    if not side.lanes[lane] then return false end
    local j = other(f, side).lanes[lane]
    return j ~= nil and j.kw.seduce == true
end
-- Pone u.enamored al día en las dos mesas y avisa a la interfaz: seduce / enamored_end {side=bando del Jester, lane, to=bando de la
-- criatura enamorada}.
local function refreshSeduce(f)
    for _, s2 in ipairs({f.p, f.e}) do
        local foe = other(f, s2)
        for l = 1, F.LANES do
            local u = s2.lanes[l]
            if u then
                local now = F.isEnamored(f, s2, l)
                if (u.enamored or false) ~= now then
                    u.enamored = now or nil
                    E.emit(now and "seduce" or "enamored_end", {side=foe.key, lane=l, to=s2.key})
                end
            end
        end
    end
end
F.refreshSeduce = refreshSeduce

local function creditKill(f, k, victim)
    local ks = k.side
    if k.group then
        for l = 1, F.LANES do
            local a = ks.lanes[l]
            if a and a.kw.bloodthirst then
                a.kills = (a.kills or 0) + 1
                E.emit("tag", {side=ks.key, lane=l, text="+1/+1"})
            end
        end
        return
    end
    local u = k.u
    if u.kw.bloodthirst then
        u.kills = (u.kills or 0) + 1
        E.emit("tag", {side=ks.key, lane=k.lane, text="+1/+1"})
    end
    -- «Al matar» de la criatura, y los artefactos de «cuando una criatura tuya mata»
    local ok = C.byId[u.id].onKill
    if ok and not u.mute and ks.lanes[k.lane] == u and not f.outcome then trigger(f, ks, k.lane, ok, u) end
    for _, ar in ipairs(ks.artifacts or {}) do
        local ak = C.byId[ar.id].onKill
        if ak and not f.outcome then trigger(f, ks, nil, ak, nil) end
    end
end

local function kill(f, side, lane, reason)
    local u = side.lanes[lane]
    if not u then return end
    side.lanes[lane] = nil
    if C.byId[u.id].token ~= true and not u.ghost then side.discard[#side.discard+1] = {uid=u.uid, id=u.id, up=u.up, kills=u.kills} end
    if C.byId[u.id].token ~= true then f.deaths = (f.deaths or 0) + 1 end
    refreshSeduce(f)
    E.emit("death", {side=side.key, lane=lane, unit=u})
    E.wait(.18)
    if killer and (killer.group or killer.side ~= side) then creditKill(f, killer, u) end
    local d = C.byId[u.id].death
    -- Silenciada: pierde también su efecto al morir
    if d and not u.mute then trigger(f, side, lane, d, u) end
    -- Eco: la primera vez que muere vuelve a la mano de su dueño
    if u.kw.echo and not u.echoed and reason ~= "vengeance_skip" then
        if #side.discard > 0 and side.discard[#side.discard].uid == u.uid then table.remove(side.discard) end
        side.hand[#side.hand+1] = {uid=newUid(f), id=u.id, up=u.up, echoed=true, ghost=u.ghost, kills=u.kills}
        E.emit("echo", {side=side.key, lane=lane, unit=u})
        E.wait(.2)
    end
    -- REFUERZO: la carta de detrás ocupa el carril (con Formación, sale el primero y los demás siguen detrás de él)
    local list = F.backupList(u)
    local b = list[1]
    if b and not side.lanes[lane] and not f.outcome then
        local rest = {}
        for i = 2, #list do rest[#rest+1] = list[i] end
        u.backup, u.backups = nil, nil
        E.wait(.15)
        local nb = makeUnit(f, side, {id=b.id, up=b.up, ghost=b.ghost, sketch=b.sketch}, lane, true)   -- (sketch: Refuerzo copiado por Sketch)
        nb.sick = false
        if #rest > 0 then
            setBackups(nb, rest)
            for _, rb in ipairs(rest) do
                local bh = C.byId[rb.id].behind
                if bh and bh.kw then nb.kw[bh.kw] = true; if bh.kw == "aegis" then nb.aegis = true end end
            end
        end
        -- Almirante de la flota: sus Refuerzos salen con +1/+1 (y se lo pasan a los que siguen detrás)
        local rbuff = C.byId[u.id].reinforceBuff or u.rbuff
        if rbuff then
            buff(f, side, lane, rbuff.atk or 0, rbuff.hp or 0)
            if #rest > 0 then nb.rbuff = rbuff end
        end
        -- Cachorro leal: ocupa el carril con más ataque
        local rp = C.byId[nb.id].replaceBuff
        if rp then buff(f, side, lane, rp.atk or 0, rp.hp or 0) end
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
                local savedK = killer
                killer = {side=ctx.side, lane=ctx.lane, u=ctx.u}
                damageUnit(f, side, lane, ex, ctx.u.kw.deadly)
                killer = savedK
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
                    local savedK = killer
                    killer = {side=side, lane=lane, u=nb}
                    damageUnit(f, atkSide, ctx.lane, dmg, nb.kw.deadly)
                    killer = savedK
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
    -- el Jester se ofende si le atacan o le dañan (la pantalla le pone cara de enfado)
    if u.kw.seduce then E.emit("jester_hit", {side=side.key, lane=lane}) end
    if u.aegis then
        u.aegis = false
        E.emit("aegis", {side=side.key, lane=lane})
        return 0
    end
    u.hp = u.hp - n
    if deadly then u.hp = math.min(u.hp, -(select(2, liveBonus(f, side, u)))) end
    E.emit("damage", {side=side.key, lane=lane, n=n, unit=u})
    if F.hpOf(f, side, u) <= 0 then kill(f, side, lane) end
    return n
end
F.damageUnit = damageUnit

function buff(f, side, lane, a, h)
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
        for _, bk in ipairs(F.backupList(u)) do
            if C.byId[bk.id].token ~= true and not bk.ghost then side.discard[#side.discard+1] = {uid=newUid(f), id=bk.id, up=bk.up} end
        end
        u.backup, u.backups = nil, nil
    end
    if not u then return end
    side.lanes[lane] = nil
    refreshSeduce(f)
    local inst = {uid=u.uid, id=u.id, up=u.up, ghost=u.ghost, kills=u.kills}
    E.emit("bounce", {side=side.key, lane=lane, unit=u})
    if C.byId[u.id].token == true then return end
    if #side.hand < F.handMax(side) then side.hand[#side.hand+1] = inst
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
        kw=kw, sick=true, stun=false, aegis=kw.aegis or false, echoed=inst.echoed, ghost=inst.ghost, kills=inst.kills}
    -- Refuerzo dibujado por Sketch que sale a la mesa: sigue siendo una copia de papel (1 de vida)
    if inst.sketch then u.sketch = true; u.hp, u.max = 1, 1 end
    side.lanes[lane] = u
    E.emit("summon", {side=side.key, lane=lane, unit=u})
    refreshSeduce(f)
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
                    if not host and u and F.backupRoom(u) > 0 and C.byId[u.id].type == "unit" then host = l end
                end
                if host then break end
            end
        end
        if host then
            addBackup(side.lanes[host], {id=tokenId, up=false})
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
local triggerRaw
trigger = function(f, side, lane, t, unit)
    if f.outcome then return end
    -- las muertes que cause el efecto de una criatura cuentan para ella (Sanguinario, «Al matar»); las de un artefacto o un hechizo, no
    local saved = killer
    killer = (unit and lane) and {side=side, lane=lane, u=unit} or nil
    triggerRaw(f, side, lane, t, unit)
    killer = saved
end
triggerRaw = function(f, side, lane, t, unit)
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
    -- Grumete: detrás de una criatura con Formación solo cuesta lo suyo (formationCost)
    local fc = C.byId[inst.id].formationCost
    if fc and u and F.formationOf(u) > 1 then return fc end
    return C.cost(inst.id, inst.up) + (u and C.cost(u.id, u.up) or 0)
end

-- Coloso: cuántos puntos se abarata la carta ahora mismo (colossus.per: equips, deaths, hand, reinforces, allies, pokers).
local function colossusDrop(f, side, inst, per)
    local n = 0
    if per == "equips" then
        for l = 1, F.LANES do local u = side.lanes[l]; if u then n = n + #(u.equips or {}) end end
    elseif per == "deaths" then n = f.deaths or 0
    elseif per == "hand" then
        n = handN(side)
        for _, h in ipairs(type(side.hand) == "table" and side.hand or {}) do if h == inst then n = n - 1; break end end   -- no cuenta a sí misma
    elseif per == "reinforces" or per == "allies" then
        for l = 1, F.LANES do
            local u = side.lanes[l]
            if u then
                n = n + #F.backupList(u)
                if per == "allies" then n = n + 1 end
            end
        end
    elseif per == "pokers" then n = side.poker and side.poker.played or 0 end
    return n
end

-- Coste real de una carta ahora mismo (Coloso, descuentos de Equipos, Desborde, reliquias...). target: {lane=} / {side=, lane=}.
function F.costOf(f, side, inst, target)
    local c = C.byId[inst.id]
    if c.type == "reinforce" then
        if target and target.lane then return F.reinforceCost(f, side, inst, target.lane) end
        local best
        for l = 1, F.LANES do
            local u = side.lanes[l]
            if u and F.backupRoom(u) > 0 then
                local k = F.reinforceCost(f, side, inst, l)
                if not best or k < best then best = k end
            end
        end
        return best or C.cost(inst.id, inst.up)
    end
    local cost = C.cost(inst.id, inst.up)
    if c.colossus then
        cost = math.max(c.colossus.min or 4, cost - colossusDrop(f, side, inst, c.colossus.per))
    end
    if c.type == "equip" then
        -- Fragua sin fin (aura equipDiscount, mínimo 1) y Escudero forjado (el próximo Equipo de este turno, 1 menos)
        local d = auraSum(side, "equipDiscount")
        if d > 0 and cost >= 1 then cost = math.max(1, cost - d) end
        if (side.equipDiscount or 0) > 0 then cost = math.max(0, cost - side.equipDiscount) end
        -- Grebas del yunque: gratis en una criatura con la palabra clave equipFree (Templado)
        if c.equipFree then
            if target and target.lane then
                local u = side.lanes[target.lane]
                if u and u.kw[c.equipFree] then cost = 0 end
            else
                for l = 1, F.LANES do
                    local u = side.lanes[l]
                    if u and u.kw[c.equipFree] then cost = 0 end
                end
            end
        end
    end
    -- Contracorriente de memoria: con Desborde cuesta 0
    if c.overflowFree and handN(side) >= F.OVERFLOW then cost = 0 end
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
            if u and F.backupRoom(u) > 0 and F.reinforceCost(f, side, inst, l) <= side.mana then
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
                if c.effect == "destroy_small" and F.hpOf(f, foe, u) > C.value(inst.id, inst.up) then ok = false end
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
        for l = 1, F.LANES do
            local u = side.lanes[l]
            -- Banco de peces: solo criaturas con Formación y sitio detrás
            if u and (c.effect ~= "fill_formation" or (F.formationOf(u) > 1 and F.backupRoom(u) > 0)) then
                out[#out+1] = {side=side.key, lane=l}
            end
        end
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
    if (n or 0) <= 0 or #side.hand >= F.handMax(side) then return false end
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
    E.emit("tag", {side=side.key, hero=true, text="Adivina " .. k})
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
    refreshSeduce(f)
end

-- -n/-n (no es daño: atraviesa la Égida). Si su salud llega a 0, muere.
local function weaken(f, side, lane, n)
    local u = side.lanes[lane]
    if not u or n <= 0 then return end
    u.atk = math.max(0, u.atk - n)
    u.max = math.max(0, u.max - n)
    u.hp = u.hp - n
    E.emit("tag", {side=side.key, lane=lane, text="-" .. n .. "/-" .. n})
    if F.hpOf(f, side, u) <= 0 then kill(f, side, lane) end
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
        if got >= n or #side.hand >= F.handMax(side) then break end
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
        if #side.hand < F.handMax(side) then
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
    refreshSeduce(f)
    E.wait(.3)
    return true
end

-- Al fondo del mazo de su dueño (las fichas y copias fugaces desaparecen; el Refuerzo va al descarte).
local function tuck(f, side, lane)
    local u = side.lanes[lane]
    if not u then return end
    if u.backup then
        for _, bk in ipairs(F.backupList(u)) do
            if C.byId[bk.id].token ~= true and not bk.ghost then side.discard[#side.discard+1] = {uid=newUid(f), id=bk.id, up=bk.up} end
        end
        u.backup, u.backups = nil, nil
    end
    side.lanes[lane] = nil
    refreshSeduce(f)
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
            if u and not u.kw.stealth then u.kw.stealth = true; E.emit("tag", {side=side.key, lane=l, text="Sigilo"}) end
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
        -- efectos de las cartas nuevas (Sanguinario, Formación, Casino...): más abajo
        return F.cardTrigger(f, side, lane, t, unit)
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
            E.emit("tag", {side=target.side, lane=target.lane, text="Protección · Sigilo"})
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
        if src and #side.hand < F.handMax(side) then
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
    else
        F.cardSpell(f, side, inst, target)
    end
end

-- Cartas nuevas: Sanguinario, Formación, Atesorar, Tahúr, Bote, Templado, Apuesta, Apostar fichas, mano máxima, Casino ---------
-- Cambia las fichas de la expedición (solo el lado del jugador y solo si hay expedición). cap/key: tope por duelo de una fuente.
local function fichasChange(f, side, n, cap, key)
    local run = f.run
    if side.key ~= "p" or not run or type(run.fichas) ~= "number" then return 0 end
    if n < 0 then
        local lose = math.min(-n, run.fichas)
        run.fichas = run.fichas - lose
        if lose > 0 then E.emit("tag", {side=side.key, hero=true, text="-" .. lose .. " fichas"}) end
        return -lose
    end
    if cap then
        side.rs = side.rs or {}
        side.rs.fich = side.rs.fich or {}
        local got = side.rs.fich[key or "x"] or 0
        n = math.max(0, math.min(n, cap - got))
        side.rs.fich[key or "x"] = got + n
    end
    run.fichas = run.fichas + n
    if n > 0 then
        E.emit("tag", {side=side.key, hero=true, text="+" .. n .. " fichas"})
        E.emit("fichas", {side=side.key, n=n})
    end
    return n
end

-- Apostar N fichas: ¿puede pagarlas este lado? (solo el jugador, solo en una expedición con fichas suficientes)
function F.canStake(f, side, n)
    local run = f.run
    return side.key == "p" and run ~= nil and type(run.fichas) == "number" and run.fichas >= (n or 0)
end
local function payStake(f, side, n)
    if not F.canStake(f, side, n) then return false end
    f.run.fichas = f.run.fichas - n
    E.emit("tag", {side=side.key, hero=true, text="Apuestas " .. n .. " fichas"})
    E.emit("stake", {side=side.key, n=n})
    E.wait(.3)
    return true
end
-- stake = {n=fichas, fx=efecto, chance=prob, win=efecto, lose=efecto, dice={{max=2, fx=...}, ...}}
local function runStake(f, side, lane, st, unit)
    if not payStake(f, side, st.n) then return false end
    if st.fx then trigger(f, side, lane, st.fx, unit) end
    if st.chance and not f.outcome then
        local fx = F.random() < st.chance and st.win or st.lose
        if fx then trigger(f, side, lane, fx, unit) end
    end
    if st.dice and not f.outcome then
        local d = F.random(6)
        E.emit("tag", {side=side.key, hero=true, text="Dado: " .. d}); E.wait(.3)
        for _, e in ipairs(st.dice) do
            if d <= e.max then
                if e.fx then trigger(f, side, lane, e.fx, unit) end
                break
            end
        end
    end
    return true
end

-- Apuesta (baza): efectos extra según la baza de póker que tienes AHORA (esa o mejor). bet = {{rank=clave, fx=efecto}, ...}
local function runBet(f, side, lane, bet, unit)
    local res = F.pokerResult(f, side)
    if not res then return end
    local tagged = false
    for _, b in ipairs(bet) do
        local pr = P.byKey[b.rank]
        if pr and res.order >= pr.order and not f.outcome and (not unit or not lane or side.lanes[lane] == unit) then
            if not tagged then
                tagged = true
                E.emit("tag", {side=side.key, lane=lane, hero=(lane == nil) or nil, text="Apuesta"})
            end
            trigger(f, side, lane, b.fx, unit)
        end
    end
end
F.runBet = runBet

-- Robas el primer Equipo de tu mazo (mirando desde arriba).
local function drawFirstEquip(f, side)
    if #side.hand >= F.handMax(side) then return false end
    for i = #side.deck, 1, -1 do
        if C.byId[side.deck[i].id].type == "equip" then
            local inst = table.remove(side.deck, i)
            side.hand[#side.hand+1] = inst
            E.emit("draw", {side=side.key, inst=inst}); E.wait(.12)
            return true
        end
    end
    return false
end

-- Mata a quien tenga menos vida real que n (Señor del all-in).
local function sweepDead(f)
    for _, s2 in ipairs({f.p, f.e}) do
        for l = 1, F.LANES do
            local u = s2.lanes[l]
            if u and F.hpOf(f, s2, u) <= 0 then kill(f, s2, l) end
            if f.outcome then return end
        end
    end
end
F.sweepDead = sweepDead

-- Efectos al entrar, al morir, cada turno y al matar de las cartas nuevas. Devuelve true si conoce el efecto.
function F.cardTrigger(f, side, lane, t, unit)
    local kind, n = t[1], t[2] or 0
    local foe = other(f, side)
    local from = lane and {side=side.key, lane=lane} or {hand=side.key}
    if kind == "hand_max" then
        side.handBonus = (side.handBonus or 0) + n
        E.emit("tag", {side=side.key, hero=true, text="Mano máxima +" .. n})
    elseif kind == "draw_equip" then drawFirstEquip(f, side)
    elseif kind == "equip_discount" then
        side.equipDiscount = (side.equipDiscount or 0) + n
        E.emit("tag", {side=side.key, hero=true, text="Próximo Equipo -" .. n})
    elseif kind == "destroy_front" then
        if lane and foe.lanes[lane] then
            E.emit("bolt", {from=from, to={side=foe.key, lane=lane}, suit=4}); E.wait(.25)
            kill(f, foe, lane)
        end
    elseif kind == "destroy_small_enemies" then
        E.emit("wave", {side=foe.key, suit=4}); E.wait(.25)
        for l = 1, F.LANES do
            local u = foe.lanes[l]
            if u and F.hpOf(f, foe, u) <= n then kill(f, foe, l) end
        end
    elseif kind == "temp_atk" then
        local u = lane and side.lanes[lane]
        if u then
            u.tempAtk = (u.tempAtk or 0) + n
            E.emit("buff", {side=side.key, lane=lane, a=n, h=0})
        end
    elseif kind == "temp_haste" then
        local u = lane and side.lanes[lane]
        if u then
            u.tempHaste = true
            E.emit("tag", {side=side.key, lane=lane, text="Prisa"})
        end
    elseif kind == "buff_team" then
        for l = 1, F.LANES do if side.lanes[l] then buff(f, side, l, n, n) end end
    elseif kind == "self_damage" then
        hitHero(f, side, n)
    elseif kind == "poker_mult" then
        side.poker.nextMult = (side.poker.nextMult or 1) * n
        E.emit("poker_charged", {side=side.key, n=n})
    elseif kind == "poker_if" then
        local res = F.pokerResult(f, side)
        local pr = P.byKey[t[2]]
        if res and pr and res.order >= pr.order then trigger(f, side, lane, t[3], unit) end
    elseif kind == "if_scarce" then
        if #side.hand <= F.SCARCE then trigger(f, side, lane, t[2], unit) end
    elseif kind == "if_full" then
        if #side.hand >= F.handMax(side) then trigger(f, side, lane, t[2], unit) end
    elseif kind == "if_played" then
        if (side.poker.played or 0) >= t[2] then trigger(f, side, lane, t[3], unit) end
    elseif kind == "shield_hand" then
        local k = math.min(t[3] or 99, math.floor(#side.hand / math.max(1, n)))
        if k > 0 then addShield(f, side, k) end
    elseif kind == "heal_over" then
        heal(f, side, math.max(0, #side.hand - n))
    elseif kind == "shield_backups" then
        local k = 0
        for l = 1, F.LANES do
            local u = side.lanes[l]
            if u then
                for _, b in ipairs(F.backupList(u)) do
                    local _, h = C.stats(b.id, b.up)
                    k = k + (h or 0)
                end
            end
        end
        if k > 0 then addShield(f, side, k) end
    elseif kind == "fichas" then fichasChange(f, side, n, t[3], t[4])
    elseif kind == "fichas_damage" then
        local k = math.min(t[3] or 6, math.floor(F.fichas(f, side) / math.max(1, n)))
        if k > 0 then
            E.emit("bolt", {from=from, to={hero=foe.key}, suit=1}); E.wait(.28)
            hitHero(f, foe, k)
        end
    elseif kind == "summon_self" then
        local u = lane and side.lanes[lane]
        for _ = 1, n do
            if u and F.backupRoom(u) > 0 then
                addBackup(u, {id=t[3], up=false})
                E.emit("reinforce", {side=side.key, lane=lane, inst={uid=newUid(f), id=t[3], up=false}})
                E.wait(.3)
            end
        end
    else
        return false
    end
    return true
end

-- Hechizos de las cartas nuevas.
function F.cardSpell(f, side, inst, target)
    local c = C.byId[inst.id]
    local v = C.value(inst.id, inst.up) or 0
    local foe = other(f, side)
    local e = c.effect
    local tside = target and target.side and (target.side == "p" and f.p or f.e)
    local function boltTo(suit)
        if target and target.hero then E.emit("bolt", {from={hand=side.key}, to={hero=target.hero}, suit=suit or 1})
        elseif target and target.lane then E.emit("bolt", {from={hand=side.key}, to={side=target.side, lane=target.lane}, suit=suit or 1}) end
        E.wait(.3)
    end
    if e == "power_damage" then
        -- Tirada caliente: tanto daño como la potencia de tu baza actual (máximo v)
        local res = F.pokerResult(f, side)
        local dmg = math.min(v, res and res.total or 0)
        if dmg > 0 then
            E.emit("bolt", {from={hand=side.key}, to=target.hero and {hero=target.hero} or {side=target.side, lane=target.lane}, suit=1, big=dmg >= 5}); E.wait(.3)
            if target.hero then hitHero(f, foe, dmg) else damageUnit(f, tside, target.lane, dmg) end
        end
    elseif e == "double_nothing" then
        side.poker.nextMult = (side.poker.nextMult or 1) * 2
        side.poker.dbl = true
        E.emit("poker_charged", {side=side.key, n=2})
    elseif e == "grant_kw" then
        local u = tside and tside.lanes[target.lane]
        if u then
            boltTo(c.suit)
            if v > 0 then buff(f, side, target.lane, v, 0) end
            u.kw[c.grantKw] = true
            E.emit("tag", {side=side.key, lane=target.lane, text=C.keywords[c.grantKw] and C.keywords[c.grantKw].name or c.grantKw})
        end
    elseif e == "draw_equip" then drawFirstEquip(f, side)
    elseif e == "bloodbath" then
        E.emit("wave", {side="all", suit=1}); E.wait(.35)
        local saved = killer
        killer = {side=side, group=true}
        for _, s2 in ipairs({foe, side}) do
            for l = 1, F.LANES do damageUnit(f, s2, l, v) end
        end
        killer = saved
    elseif e == "gain_fichas" then fichasChange(f, side, v)
    elseif e == "draw_to" then
        while #side.hand < v and F.draw(f, side) do end
    elseif e == "paper_tsunami" then
        local n = math.min(12, #side.hand)
        if n > 0 then
            E.emit("bolt", {from={hand=side.key}, to={hero=foe.key}, suit=2, big=n >= 5}); E.wait(.3)
            hitHero(f, foe, n)
        end
        for _ = 1, 2 do
            if f.outcome or #side.hand == 0 then break end
            local inst2 = table.remove(side.hand, F.random(#side.hand))
            if not inst2.ghost then side.discard[#side.discard+1] = inst2 end
            E.emit("tag", {side=side.key, hero=true, text="Descarta"}); E.wait(.2)
        end
    elseif e == "fill_formation" then
        local u = tside and tside.lanes[target.lane]
        if u then
            for _ = 1, v do
                if F.backupRoom(u) > 0 then
                    addBackup(u, {id=c.token, up=false})
                    E.emit("reinforce", {side=side.key, lane=target.lane, inst={uid=newUid(f), id=c.token, up=false}})
                    E.wait(.25)
                end
            end
        end
    elseif e == "bank_shield" then
        local res = F.pokerResult(f, side)
        if res and res.total > 0 then addShield(f, side, res.total * 2) end
    elseif e == "equip_buff" then
        local u = tside and tside.lanes[target.lane]
        local k = u and #(u.equips or {}) or 0
        if k > 0 then buff(f, side, target.lane, k, k) end
    elseif e == "harvest" then
        local units, backs = 0, 0
        for l = 1, F.LANES do
            local u = side.lanes[l]
            if u then units = units + 1; backs = backs + #F.backupList(u) end
        end
        heal(f, side, v * units)
        for _ = 1, math.min(3, backs) do F.draw(f, side) end
    elseif e == "grant_formation" then
        local u = tside and tside.lanes[target.lane]
        if u then
            u.formation = math.max(u.formation or 1, 2)
            E.emit("tag", {side=side.key, lane=target.lane, text="Fila 2"})
        end
    elseif e == "stampede" then
        E.emit("wave", {side=side.key, suit=3}); E.wait(.3)
        local out = {}
        for l = 1, F.LANES do
            local u = side.lanes[l]
            while u and #F.backupList(u) > 0 do
                local dest = freeLane(side, l)
                if not dest then break end
                local list = F.backupList(u)
                local b = table.remove(list, 1)
                local rest = {}
                for i, x in ipairs(list) do rest[i] = x end
                setBackups(u, rest)
                local nb = makeUnit(f, side, {id=b.id, up=b.up, ghost=b.ghost}, dest, true)
                nb.sick = false
                out[#out+1] = dest
            end
        end
        for _, l in ipairs(out) do
            if f.outcome then break end
            attack(f, side, l)
        end
    elseif e == "forest_roulette" then runStake(f, side, nil, c.stake, nil)
    elseif e == "seed_rain" then
        for l = 1, F.LANES do
            local u = side.lanes[l]
            if u and F.backupRoom(u) > 0 then
                addBackup(u, {id="t_brote", up=false})
                E.emit("reinforce", {side=side.key, lane=l, inst={uid=newUid(f), id="t_brote", up=false}})
                E.wait(.2)
            end
        end
    elseif e == "russian_roulette" then
        if payStake(f, side, c.stake.n) and tside and tside.lanes[target.lane] then
            boltTo(4)
            kill(f, tside, target.lane)
            if not f.outcome and F.random(6) == 1 then
                local opts = {}
                for l = 1, F.LANES do if side.lanes[l] then opts[#opts+1] = l end end
                E.emit("tag", {side=side.key, hero=true, text="¡Bang!"}); E.wait(.3)
                if #opts > 0 then kill(f, side, opts[F.random(#opts)]) end
            end
        end
    elseif e == "snake_eyes" then
        local res = F.pokerResult(f, side)
        if res then
            if res.order <= 1 then
                side.poker.swapsLeft = side.poker.swapsLeft + 2
                E.emit("tag", {side=side.key, hero=true, text="+2 cambios de póker"})
            else
                side.poker.bonus = side.poker.bonus + 2
                E.emit("tag", {side=side.key, hero=true, text="+2 de potencia"})
            end
            E.emit("poker_new", {side=side.key})
        end
    elseif e == "hands_night" then
        for _ = 1, math.min(5, side.poker.played or 0) do F.draw(f, side) end
    end
end

-- Jugar cartas -----------------------------------------------------------
local spellRaw
local function spell(f, side, inst, target)
    local saved = killer
    killer = nil
    spellRaw(f, side, inst, target)
    killer = saved
end
spellRaw = function(f, side, inst, target)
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
            refreshSeduce(f)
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

-- Sketch (Impresión): una criatura en blanco con Impresión copia al momento la criatura que tenga enfrente: se convierte en ella
-- (misma carta, ataque con sus mejoras, palabras clave, equipos y Refuerzos, que pasan a ser copias de papel), con 1 de vida y
-- Prisa, y ataca en ese instante aunque no sea su turno. No copia a otro Sketch (ni en blanco ni ya copiado). La pantalla recibe
-- «sketch_copy» {side, lane, from = carta copiada, full = si es full art} para su animación. Se llama tras cada jugada, al empezar el
-- turno, tras los ataques y al caer criaturas.
local SKIP_COPY = {uid = true, hp = true, max = true, stun = false, mute = true, sick = true, kills = true, sketch = true, echoed = true, ghost = true}
local function cloneVal(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = (type(x) == "table") and cloneVal(x) or x end
    return t
end
function F.isSketch(u) return u ~= nil and (u.id == "s4_sketch" or u.sketch == true) end
function F.sketchScan(f)
    if f.outcome or f.sketching then return end
    f.sketching = true
    local again = true
    local guard = 0
    while again and guard < 12 and not f.outcome do
        again, guard = false, guard + 1
        for _, side in ipairs({f.p, f.e}) do
            local foe = other(f, side)
            for lane = 1, F.LANES do
                local u = side.lanes[lane]
                local src = foe.lanes[lane]
                if u and u.id == "s4_sketch" and not u.sketch and u.kw.print and not u.mute and src and not F.isSketch(src) and not f.outcome then
                    -- copia
                    for k, v in pairs(src) do
                        if not SKIP_COPY[k] and k ~= "stun" then u[k] = cloneVal(v) end
                    end
                    for _, b in ipairs(F.backupList(u)) do b.sketch = true end
                    u.sketch = true
                    u.hp, u.max = 1, 1
                    u.kw.haste = true
                    u.stun = false
                    E.emit("sketch_copy", {side=side.key, lane=lane, from=src.id, up=src.up, full=C.isFull and C.isFull[src.id] or nil})
                    E.wait(1.1)
                    refreshSeduce(f)
                    -- ataca en el acto (aunque no sea su turno)
                    if side.lanes[lane] == u then attack(f, side, lane) end
                    sweepDead(f)
                    F.check(f)
                    again = true
                end
            end
        end
    end
    f.sketching = nil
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
        -- Apuesta (según tu baza de ahora) y Apostar fichas: al entrar
        if c.bet and not f.outcome then runBet(f, side, target.lane, c.bet, u) end
        if c.stake and not f.outcome and side.lanes[target.lane] == u then runStake(f, side, target.lane, c.stake, u) end
        if combo and not f.outcome then
            E.emit("tag", {side=side.key, lane=target.lane, text="¡Combo!"})
            trigger(f, side, side.lanes[target.lane] == u and target.lane or nil, c.combo, u)
        end
    elseif c.type == "reinforce" then
        E.wait(.3)
        local u = side.lanes[target.lane]
        if u then
            addBackup(u, {id=inst.id, up=inst.up, ghost=inst.ghost})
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
            -- Refuerzos con «al entrar» (Cuervo mensajero): el efecto ocurre al ponerlo detrás
            if c.enter and not f.outcome then trigger(f, side, nil, c.enter, nil) end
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
            -- Equipos nuevos: segunda palabra clave, Formación y efecto «al equiparlo»
            if c.equip.kw2 then u.kw[c.equip.kw2] = true end
            if c.equip.formation then u.formation = math.max(u.formation or 1, c.equip.formation) end
            E.emit("equip", {side=side.key, lane=target.lane, inst=inst})
            if c.equip.onEquip then trigger(f, side, target.lane, c.equip.onEquip, u) end
        end
        side.equipDiscount = nil   -- el descuento del Escudero forjado vale para un solo Equipo
    else
        E.wait(.45)
        -- Desdén del Jester: la primera Instantánea o carta de Un solo uso que le apunte no le afecta y vuelve a la mano de quien la lanzó
        local back = F.disdained(f, side, inst, target)
        if not back then
            spell(f, side, inst, target)
            if c.bet and not f.outcome then runBet(f, side, nil, c.bet, nil) end
            if c.stake and c.effect == "stake_only" and not f.outcome then runStake(f, side, nil, c.stake, nil) end
        end
        if combo and not f.outcome and not back then
            E.emit("tag", {side=side.key, hero=true, text="¡Combo!"})
            trigger(f, side, nil, c.combo, nil)
        end
        -- las copias fugaces (Eco del vacío) se desvanecen igual que las de un solo uso
        if back then
            side.hand[#side.hand+1] = inst
            E.wait(.5)
        elseif c.once or inst.ghost then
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
    -- una carta de la mano que sale cambia el Atesorar de tus criaturas: si alguna se queda sin vida real, cae
    sweepDead(f)
    refreshSeduce(f)
    F.check(f)
    F.sketchScan(f)   -- Sketch: ¿alguna criatura nueva enfrente (o un Sketch recién jugado)?
    return true
end

-- Desdén (Jester): ¿la criatura a la que apunta este hechizo se lo quita de encima? Solo Instantáneas y Un solo uso del rival, y solo
-- la primera vez. Avisa a la pantalla (disdain {side=bando del Jester, lane, card=carta devuelta}); la carta vuelve a la mano.
function F.disdained(f, side, inst, target)
    local c = C.byId[inst.id]
    if not target or not target.side or target.side == side.key or not target.lane then return false end
    if not (c.instant or c.once) then return false end
    local ts = target.side == "p" and f.p or f.e
    local j = ts.lanes[target.lane]
    if not (j and j.kw.disdain and not j.disdained) then return false end
    j.disdained = true
    E.emit("disdain", {side=ts.key, lane=target.lane, card=inst})
    E.wait(.6)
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
        turns=side.turns, fichas=F.fichas(f, side), deaths=f.deaths}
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
        -- una jugada que cambia las fichas de la expedición (o las muertes del duelo) no se puede deshacer:
        -- deshacerla no las devuelve y se podían sacar fichas sin límite (Prestamista, Ficha ardiente, apuestas)
        and F.fichas(f, side) == pre.fichas and f.deaths == pre.deaths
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
    -- Trébol de cuatro hojas: las bazas Pareja o mejor tienen +1 de potencia
    if res.order >= 2 then bonus = bonus + auraSum(side, "pokerPair") end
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
    -- Doble o nada: con Carta alta o Pareja pierdes 4 de vida (el escudo no la para)
    if p.dbl then
        p.dbl = nil
        if res.order <= 2 and not f.outcome then
            local sh = side.shield
            side.shield = 0
            E.emit("tag", {side=side.key, hero=true, text="¡Nada!"})
            hitHero(f, side, 4)
            side.shield = sh
        end
    end
    -- artefactos con efecto al jugar la baza (Mesa de blackjack, Trébol de cuatro hojas)
    for _, ar in ipairs(side.artifacts) do
        local op = C.byId[ar.id].onPoker
        local pr = op and P.byKey[op.rank]
        if pr and res.order >= pr.order and not f.outcome then
            E.emit("artifact_pulse", {side=side.key, id=ar.id})
            trigger(f, side, nil, op.fx, nil)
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
    side.equipDiscount = nil
    refreshSeduce(f)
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
            -- Enamorada: sin efectos de cada turno (tampoco Crece)
            if F.has(f, side, u, "grow") and not F.isEnamored(f, side, l) then buff(f, side, l, 1, 1); E.wait(.1) end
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
        if u and not u.mute and C.byId[u.id].turn and not F.isEnamored(f, side, l) then trigger(f, side, l, C.byId[u.id].turn, u) end
    end
    -- Refuerzos detrás con behind.turn (behind.hurt: solo si la criatura de delante está herida)
    -- (todos los Refuerzos de la fila, no solo el primero: con Formación puede haber varios)
    for l = 1, F.LANES do
        local u = side.lanes[l]
        if u and not u.mute then
            for _, b in ipairs(F.backupList(u)) do
                local bh = C.byId[b.id] and C.byId[b.id].behind
                if f.outcome or side.lanes[l] ~= u then break end
                if bh and bh.turn and (not bh.hurt or u.hp < u.max) then trigger(f, side, l, bh.turn, u) end
            end
        end
    end
    -- los efectos que miran tu baza de póker (poker_if) esperan a que se reparta la nueva
    local late
    for _, ar in ipairs(side.artifacts) do
        local tr = C.byId[ar.id].turn
        if tr and tr[1] == "poker_if" then
            late = late or {}
            late[#late+1] = ar
        elseif tr and not f.outcome then
            E.emit("artifact_pulse", {side=side.key, id=ar.id})
            trigger(f, side, nil, tr, nil)
        end
    end
    sweepDead(f)
    if f.outcome then return end
    local p = side.poker
    pokerDeal(side)
    p.used = false
    p.cupUsed = false
    p.swapsLeft = side.mods.swaps + auraSum(side, "swap") + (p.luckNext or 0)
    if (p.luckNext or 0) > 0 then E.emit("luck_bonus", {side=side.key, n=p.luckNext}) end
    p.luckNext = 0
    E.emit("poker_new", {side=side.key})
    for _, ar in ipairs(late or {}) do
        if f.outcome then break end
        E.emit("artifact_pulse", {side=side.key, id=ar.id})
        trigger(f, side, nil, C.byId[ar.id].turn, nil)
    end
end

function attack(f, side, lane)
    local u = side.lanes[lane]
    if not u or f.outcome then return end
    -- Enamorada (el Jester de enfrente): no ataca
    if F.isEnamored(f, side, lane) then return end
    if u.stun then
        u.stun = false
        E.emit("stun_end", {side=side.key, lane=lane})
        return
    end
    if u.sick and not F.has(f, side, u, "haste") then return end
    local atk = F.attackOf(f, side, lane)
    if atk <= 0 then return end
    if u.kw.stealth then
        u.kw.stealth = nil
        E.emit("reveal", {side=side.key, lane=lane})
        -- Al desvelarse: efecto de la carta al salir del Acecho
        local uv = C.byId[u.id].unveil
        if uv and not u.mute then
            E.emit("tag", {side=side.key, lane=lane, text="Sale del sigilo"})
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
    if F.has(f, side, u, "flying") or not def then
        E.emit("attack", {side=side.key, lane=lane, to={hero=foe.key}})
        E.wait(.2)
        local dealt = hitHero(f, foe, atk)
        if u.kw.drain then heal(f, side, dealt) end
        -- Tiburón de casino: al golpear al rival
        local oh = C.byId[u.id].onHit
        if oh and not u.mute and not f.outcome and side.lanes[lane] == u then trigger(f, side, lane, oh, u) end
    else
        E.emit("attack", {side=side.key, lane=lane, to={side=foe.key, lane=lane}})
        E.wait(.2)
        local thorns = F.hasThorns(foe, def)
        local before = def.aegis and atk or F.hpOf(f, foe, def)
        local ctx = {side=side, foe=foe, lane=lane, u=u, atk=atk, before=before}
        attackCtx = ctx
        local savedK = killer
        killer = {side=side, lane=lane, u=u}      -- las muertes de este golpe cuentan para el atacante (Sanguinario)
        local dealt = damageUnit(f, foe, lane, atk, u.kw.deadly)
        killer = savedK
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
            local savedV = killer
            killer = {side=foe, lane=lane, u=def}
            kill(f, side, lane, "vengeance")
            killer = savedV
        end
        if thorns and side.lanes[lane] == u then
            E.wait(.12)
            local savedT = killer
            killer = {side=foe, lane=lane, u=def}
            damageUnit(f, side, lane, 2)
            killer = savedT
        end
    end
    E.wait(.3)
end

-- Efectos «al atacar» de una criatura (nil si no tiene ninguno). Silenciada: ninguno.
function F.attackFx(u)
    if u.mute then return nil end
    local out
    for _, b in ipairs(F.backupList(u)) do   -- todos los Refuerzos de la fila
        local bh = C.byId[b.id] and C.byId[b.id].behind
        if bh and bh.attack then out = out or {}; out[#out + 1] = bh.attack end
    end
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
    refreshSeduce(f)
    for l = 1, F.LANES do
        attack(f, side, l)
        sweepDead(f)
        if f.outcome then return end
        F.sketchScan(f)   -- un Refuerzo que sale a la mesa delante de un Sketch
        if f.outcome then return end
    end
    -- lo de «este turno» (+ataque y Prisa temporales) termina con la fase de ataque
    for l = 1, F.LANES do
        local u = side.lanes[l]
        if u then u.tempAtk, u.tempHaste = nil, nil end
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
    F.sketchScan(f)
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
    if not f.outcome then F.sketchScan(f) end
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
    F.sketchScan(f)
end

-- Inteligencia del rival ------------------------------------------------
local function unitValue(f, side, l)
    local u = side.lanes[l]
    if not u then return 0 end
    return F.attackOf(f, side, l) * 1.2 + F.hpOf(f, side, u) * .6 + C.byId[u.id].cost * .5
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
    local room = F.handMax(side) - (#side.hand - 1)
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
    return F.cardTrigValue(f, side, t, lane, n)
end
F.trigValue = trigValue

-- Valor aproximado de los efectos nuevos (cartas del Casino, Formación, mano máxima...) para la IA.
function F.cardTrigValue(f, side, t, lane, n)
    local kind = t[1]
    local foe = other(f, side)
    local room = F.handMax(side) - (#side.hand - 1)
    if kind == "hero_damage" then return n * .7
    elseif kind == "temp_atk" then return n * .9
    elseif kind == "temp_haste" then return 1
    elseif kind == "buff_team" then
        local k = 0
        for l = 1, F.LANES do if side.lanes[l] then k = k + 1 end end
        return (k + 1) * n * 1.4
    elseif kind == "destroy_small_enemies" then
        local sc = 0
        for l = 1, F.LANES do
            local u = foe.lanes[l]
            if u and F.hpOf(f, foe, u) <= n then sc = sc + 2 + unitValue(f, foe, l) * .8 end
        end
        return sc
    elseif kind == "destroy_front" then
        return lane and foe.lanes[lane] and 2 + unitValue(f, foe, lane) or 0
    elseif kind == "draw_equip" then
        for _, inst in ipairs(side.deck) do if C.byId[inst.id].type == "equip" then return room > 0 and 1.6 or 0 end end
        return 0
    elseif kind == "hand_max" then return .8 * n
    elseif kind == "equip_discount" then return .5
    elseif kind == "poker_mult" then return side.poker.used and 0 or n * 1.2
    elseif kind == "if_scarce" then return #side.hand - 1 <= F.SCARCE and trigValue(f, side, t[2], lane, true) or 0
    elseif kind == "if_full" then return 0
    elseif kind == "if_played" then return (side.poker.played or 0) >= t[2] and trigValue(f, side, t[3], lane, true) or 0
    elseif kind == "shield_hand" then return math.min(t[3] or 99, math.floor(#side.hand / math.max(1, n))) * .5
    elseif kind == "shield_backups" then return 1.5
    elseif kind == "fichas_damage" then return math.min(t[3] or 6, math.floor(F.fichas(f, side) / math.max(1, n))) * .7
    elseif kind == "summon_self" then return n * 1.3
    elseif kind == "fichas" then return 0
    end
    return 0
end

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
    local room = F.handMax(side) - (#side.hand - 1)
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

-- Valor del «Apuesta» de una criatura al entrar con la baza de ahora.
local function betScore(f, side, c, lane)
    local res = F.pokerResult(f, side)
    if not res then return 0 end
    local s = 0
    for _, b in ipairs(c.bet) do
        local pr = P.byKey[b.rank]
        if pr and res.order >= pr.order then s = s + 1 + trigValue(f, side, b.fx, lane, true) end
    end
    return s
end

-- Puntuación de los hechizos de las cartas nuevas (nil si no es uno de ellos).
local function cardSpellScore(f, side, inst, t, c, v, cost)
    local e = c.effect
    local foe = other(f, side)
    local tside = t.side and (t.side == "p" and f.p or f.e)
    local u = tside and t.lane and tside.lanes[t.lane]
    local room = F.handMax(side) - (#side.hand - 1)
    local res = F.pokerResult(f, side)
    if e == "power_damage" then
        local dmg = math.min(v, res and res.total or 0)
        if dmg <= 0 then return -3 end
        if t.hero then
            if dmg >= foe.hp + foe.shield then return 100 end
            return dmg * .7
        end
        if u.aegis then return .5 end
        if dmg >= F.hpOf(f, tside, u) then return 3 + unitValue(f, tside, t.lane) end
        return dmg * .4
    elseif e == "double_nothing" then
        if side.poker.used or not res then return -3 end
        return res.order >= 3 and 3.5 or -3
    elseif e == "grant_kw" then
        if not u then return nil end
        return (u.kw[c.grantKw] and 0 or 1.5) + v * .8 + unitValue(f, side, t.lane) * .15
    elseif e == "draw_equip" then
        for _, inst2 in ipairs(side.deck) do
            if C.byId[inst2.id].type == "equip" then return room > 0 and 1.8 or -2 end
        end
        return -2
    elseif e == "bloodbath" then
        local sc = -2
        for l = 1, F.LANES do
            local fu, mu = foe.lanes[l], side.lanes[l]
            if fu then sc = sc + (F.hpOf(f, foe, fu) <= v and 2 + unitValue(f, foe, l) * .6 or v * .3) end
            if mu then
                sc = sc - (F.hpOf(f, side, mu) <= v and unitValue(f, side, l) * .9 or v * .3)
                if mu.kw.bloodthirst then sc = sc + 1 end
            end
        end
        return sc
    elseif e == "gain_fichas" then return F.canStake(f, side, 0) and 1.2 or -5
    elseif e == "draw_to" then
        local k = math.max(0, math.min(v, F.handMax(side)) - (#side.hand - 1))
        return k > 0 and k * 1.2 - 1 or -2
    elseif e == "paper_tsunami" then
        local n = math.min(12, #side.hand - 1)
        if n >= foe.hp + foe.shield then return 100 end
        return n >= 3 and n * .7 - 2 or -2
    elseif e == "fill_formation" then
        return u and math.min(v, F.backupRoom(u)) * 1.3 or -2
    elseif e == "bank_shield" then
        return res and res.total * 2 * .3 or -2
    elseif e == "equip_buff" then
        local k = u and #(u.equips or {}) or 0
        return k > 0 and 1 + k * 1.6 or -2
    elseif e == "harvest" then
        local units, backs = 0, 0
        for l = 1, F.LANES do
            local mu = side.lanes[l]
            if mu then units = units + 1; backs = backs + #F.backupList(mu) end
        end
        return math.min(v * units, side.max - side.hp) * .5 + math.min(3, backs, math.max(0, room)) * 1.2 - 1
    elseif e == "grant_formation" then
        if not u or F.formationOf(u) >= 2 then return -2 end
        return .8 + (#F.backupList(u) >= 1 and 1.5 or 0)
    elseif e == "stampede" then
        local n = 0
        for l = 1, F.LANES do
            local mu = side.lanes[l]
            if mu then n = n + #F.backupList(mu) end
        end
        local free = 0
        for l = 1, F.LANES do if not side.lanes[l] then free = free + 1 end end
        return math.min(n, free) * 2.2 - 1
    elseif e == "forest_roulette" then return -9
    elseif e == "seed_rain" then
        local n = 0
        for l = 1, F.LANES do
            local mu = side.lanes[l]
            if mu and F.backupRoom(mu) > 0 then n = n + 1 end
        end
        return n * 1.1 - .5
    elseif e == "russian_roulette" then
        if not F.canStake(f, side, c.stake.n) then return -9 end
        return 2 + unitValue(f, tside, t.lane) - 1.5
    elseif e == "snake_eyes" then
        if not res or side.poker.used then return -2 end
        return res.order <= 1 and 1.6 or 1.2
    elseif e == "hands_night" then
        local k = math.min(5, side.poker.played or 0, math.max(0, room))
        return k * 1.2 - 1
    end
    return nil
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
        local a, h = F.liveStats(f, side, inst)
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
        -- Casino: Apuesta (según la baza de ahora) y Apostar fichas (solo el jugador puede pagarlas)
        if c.bet then s = s + betScore(f, side, c, t.lane) end
        if c.stake and not F.canStake(f, side, c.stake.n) then s = s - 6 end
        -- Jester: una criatura frente a él queda Enamorada (no ataca, sin efectos de turno ni auras)
        if opp and opp.kw.seduce then s = s - (a * .8 + 1.5 + ((c.turn or c.aura) and 2 or 0)) end
        if c.kw.seduce then
            if opp then s = s + 1 + unitValue(f, foe, t.lane) * .9 else s = s - 1 end
        end
        return s
    end
    local e = c.effect
    local tside = t.side and (t.side == "p" and f.p or f.e)
    -- Desdén: el Jester devuelve a la mano la primera Instantánea o Un solo uso que le apunte
    if tside and t.lane and t.side ~= side.key and (c.instant or c.once) then
        local tj = tside.lanes[t.lane]
        if tj and tj.kw.disdain and not tj.disdained then return -5 end
    end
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
    elseif e == "draw_shield" then return 3 + (F.handMax(side) - #side.hand) * .3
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
    local cs = cardSpellScore(f, side, inst, t, c, v or 0, cost)
    if cs then return cs end
    return 0
end
F.scorePlay = scorePlay

function F.ai(f, who)
    local side = who or f.e     -- who: otro lado (duelos de prueba bot contra bot)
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
    local limit = diff == "Aprendiz" and 2 or 6
    -- Las cartas que miran tu baza (Apuesta, Tirada caliente, Doble o nada...) se juegan ANTES de jugarla
    local function needsPoker(c)
        return c.bet ~= nil or c.effect == "power_damage" or c.effect == "double_nothing" or c.effect == "bank_shield"
            or c.effect == "snake_eyes" or (c.enter ~= nil and c.enter[1] == "poker_mult")
    end
    -- el tope de jugadas es por turno: lo jugado antes de la baza cuenta (si no, podía hacer el doble)
    local left = limit
    if not p.used then
        local pre = false
        for _, inst in ipairs(side.hand) do if needsPoker(C.byId[inst.id]) then pre = true end end
        if pre then
            left = left - (F.aiCards(f, side, limit, needsPoker) or 0)
            if f.outcome then return end
        end
    end
    F.pokerPlay(f, side)
    if f.outcome then return end
    -- 2) Cartas, de mayor a menor valor.
    if left > 0 then F.aiCards(f, side, left) end
end

-- Juega hasta `limit` cartas, de mayor a menor valor (only: filtro opcional de cartas).
function F.aiCards(f, side, limit, only)
    local diff = f.difficulty
    local played = 0
    for _ = 1, limit do
        local best, bi, bt
        for i, inst in ipairs(side.hand) do
            if (not only or only(C.byId[inst.id])) and F.costOf(f, side, inst) <= side.mana then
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
        played = played + 1
        E.wait(.25)
        if f.outcome then return played end
    end
    return played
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
