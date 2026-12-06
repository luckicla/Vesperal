-- Estado de una expedición: mapa, mazo, vida, fichas, reliquias y recompensas.
local C = require("data.cards")
local P = require("data.poker")
local K = require("data.content")
local F = require("logic.fight")
local R = {}

local function rnd(...) return F.random(...) end
local function shuffle(t) F.shuffle(t); return t end
local function pick(t) return t[rnd(#t)] end

R.COLS = 7 -- 6 pasos + guardián
-- En el modo infinito cada tramo es corto: 2 combates, descanso o mercader, y un jefe.
function R.cols(run) return run and run.cols or R.COLS end
local CUR = R.COLS
-- Cada partida baraja qué grupo de rivales sale en cada acto (los jefes también cambian).
function R.enemyAct(run)
    local i = ((run.act - 1) % 3) + 1
    return run.actOrder and run.actOrder[i] or i
end

-- Mapa ------------------------------------------------------------------
local function rollType(col, act)
    if col == 1 then return "duel" end
    if col == CUR - 1 then return rnd() < .55 and "rest" or "shop" end
    if CUR <= 4 then
        if col == 2 then local x = rnd(); return x < .55 and "duel" or x < .75 and "elite" or x < .9 and "event" or "treasure" end
    end
    local x = rnd()
    if col >= 3 and x < .14 then return "elite" end
    if x < .52 then return "duel" end
    if x < .70 then return "event" end
    if x < .82 then return "shop" end
    if x < .93 then return "rest" end
    return "treasure"
end

function R.genMap(run)
    CUR = R.cols(run)
    local COLS = CUR
    local cols = {}
    for c = 1, COLS - 1 do
        local rows
        local x = rnd()
        if c == 1 then rows = {1, 2, 3}
        elseif x < .45 then rows = {1, 2, 3}
        elseif x < .65 then rows = {1, 3}
        elseif x < .82 then rows = {1, 2}
        else rows = {2, 3} end
        local col = {}
        for _, r in ipairs(rows) do col[r] = {col=c, row=r, type=rollType(c, run.act), next={}} end
        cols[c] = col
    end
    cols[COLS] = {[2] = {col=COLS, row=2, type="boss", next={}}}
    -- Garantiza al menos una hoguera o mercader a mitad del acto.
    local mid = cols[math.min(4, COLS - 1)]
    local hasRest = false
    for _, n in pairs(mid) do if n.type == "rest" or n.type == "shop" then hasRest = true end end
    if not hasRest then
        for _, n in pairs(mid) do n.type = "rest"; break end
    end
    -- Conexiones.
    for c = 1, COLS - 1 do
        local nextCol = cols[c+1]
        for r, n in pairs(cols[c]) do
            if c + 1 == COLS then n.next = {2}
            else
                local cands = {}
                for r2 in pairs(nextCol) do if math.abs(r2 - r) <= 1 then cands[#cands+1] = r2 end end
                table.sort(cands)
                if #cands == 0 then
                    local best
                    for r2 in pairs(nextCol) do
                        if not best or math.abs(r2 - r) < math.abs(best - r) then best = r2 end
                    end
                    cands = {best}
                end
                if #cands == 3 then table.remove(cands, rnd(3)) end
                n.next = cands
            end
        end
        if c + 1 < COLS then
            for r2 in pairs(nextCol) do
                local fed = false
                for _, n in pairs(cols[c]) do
                    for _, x in ipairs(n.next) do if x == r2 then fed = true end end
                end
                if not fed then
                    local best
                    for r in pairs(cols[c]) do
                        if not best or math.abs(r - r2) < math.abs(best - r2) then best = r end
                    end
                    table.insert(cols[c][best].next, r2)
                    table.sort(cols[c][best].next)
                end
            end
        end
    end
    -- Asigna rivales a duelos y élites (sin repetir seguidos).
    local duels, elites = {}, {}
    for _, e in ipairs(K.enemies) do
        local ea = R.enemyAct(run)
        if e.act == ea and e.kind == "duel" then duels[#duels+1] = e.id end
        if e.act == ea and e.kind == "elite" then elites[#elites+1] = e.id end
        if e.act == ea and e.kind == "boss" then cols[COLS][2].enemy = e.id end
    end
    shuffle(duels)
    local di = 0
    for c = 1, COLS - 1 do
        for _, n in pairs(cols[c]) do
            if n.type == "duel" then di = di % #duels + 1; n.enemy = duels[di]
            elseif n.type == "elite" then n.enemy = pick(elites)
            elseif n.type == "event" then n.event = pick(K.events).id end
        end
    end
    run.map = cols
    run.pos = nil
    run.visited = {}
end

function R.node(run, col, row)
    return run.map[col] and run.map[col][row]
end

function R.reachable(run)
    local out = {}
    if not run.pos then
        for r, n in pairs(run.map[1]) do out[#out+1] = n end
    else
        local cur = R.node(run, run.pos.col, run.pos.row)
        for _, r in ipairs(cur.next) do
            local n = R.node(run, run.pos.col + 1, r)
            if n then out[#out+1] = n end
        end
    end
    table.sort(out, function(a, b) return a.row < b.row end)
    return out
end

function R.isReachable(run, node)
    for _, n in ipairs(R.reachable(run)) do if n == node then return true end end
    return false
end

-- Nueva expedición -------------------------------------------------------
function R.new(profile, deckId, difficulty, pokerDeckId, mode)
    if difficulty == "Experto" and profile and (profile.wins or 0) == 0 then difficulty = "Normal" end
    local deck = K.deckById[deckId]
    local cards = {}
    -- se juega con tu mazo (álbum > Mazo); si no está completo, con las cartas de la mesa
    local Mz = require("logic.mazo")
    local list = (profile and Mz.valid(profile)) and profile.mazo or deck.cards
    for _, id in ipairs(list) do cards[#cards+1] = {id=id, up=false} end
    local pdeck = P.deckById[pokerDeckId or "clasica"] or P.deckById.clasica
    local poker = pdeck.build()
    if deck.suit then
        for _, r in ipairs({8, 10, 12, 14}) do poker[#poker+1] = {r=r, s=deck.suit} end
    end
    for i, c in ipairs(poker) do c.pid = i end
    local run = {deck=deckId, pokerDeck=pdeck.id, nextPid=#poker + 1, difficulty=difficulty, cards=cards, hp=deck.hp, max=deck.hp,
        fichas=40, relics={}, poker=poker, act=1, screen="map",
        stats={duels=0, elites=0, bosses=0, found={}, floors=0},
        tutorial=(profile.runs or 0) == 0 or profile.tutorialAgain == true}
    profile.tutorialAgain = nil
    if mode == "infinito" then run.mode = "infinito"; run.cols = 4; run.tutorial = false end
    run.actOrder = shuffle({1, 2, 3})
    if run.tutorial then run.actOrder = {1, 2, 3} end
    R.genMap(run)
    return run
end

function R.hasRelic(run, id)
    for _, r in ipairs(run.relics) do if r == id then return true end end
    return false
end

-- Pools de cartas ---------------------------------------------------------
function R.owned(profile, id)
    local c = C.byId[id]
    return (c.rarity == 1 and not c.set) or (profile.collection[id] or 0) > 0
end

-- minR/maxR: rango de rareza. unknown: permite cartas no descubiertas.
function R.pool(profile, minR, maxR, unknown)
    local out = {}
    for _, c in ipairs(C.list) do
        -- las cartas de colecciones especiales solo salen en la expedición si ya las tienes
        local setOk = not c.set or (profile.collection[c.id] or 0) > 0
        if setOk and c.rarity >= minR and c.rarity <= maxR and (unknown or R.owned(profile, c.id)) then
            out[#out+1] = c.id
        end
    end
    return out
end

local function rollRarity(weights)
    local x, acc = rnd(), 0
    for i, w in ipairs(weights) do
        acc = acc + w
        if x <= acc then return i end
    end
    return 1
end

function R.cardChoices(run, profile, kind)
    local weights = kind == "boss" and {0, .35, .4, .25}
        or kind == "elite" and {.25, .5, .17, .08}
        or {.6 - run.act * .08, .32, .06 + run.act * .04, .02 + run.act * .04}
    local chosen, seen = {}, {}
    local tries = 0
    while #chosen < 3 and tries < 60 do
        tries = tries + 1
        local rar = rollRarity(weights)
        local unknown = kind ~= "duel" or rnd() < .25
        local pool = R.pool(profile, rar, rar, unknown)
        if #pool == 0 then pool = R.pool(profile, 1, 4, false) end
        local id = pick(pool)
        if not seen[id] then
            seen[id] = true
            chosen[#chosen+1] = {id=id, up=run.act >= 3 and C.canUpgrade(id) and rnd() < .25}
        end
    end
    return chosen
end

function R.relicChoices(run, n)
    local pool = {}
    for _, r in ipairs(K.relics) do if not R.hasRelic(run, r.id) then pool[#pool+1] = r.id end end
    shuffle(pool)
    local out = {}
    for i = 1, math.min(n, #pool) do out[i] = pool[i] end
    return out
end

function R.addRelic(run, id)
    if id and not R.hasRelic(run, id) then run.relics[#run.relics+1] = id end
end

function R.gainFichas(run, n)
    if R.hasRelic(run, "moneda") then n = math.floor(n * 1.4 + .5) end
    run.fichas = run.fichas + n
    return n
end

-- Añade una carta al mazo y, si es nueva, al álbum.
function R.addCard(run, profile, card)
    run.cards[#run.cards+1] = {id=card.id, up=card.up or false}
    local isNew = not R.owned(profile, card.id)
    profile.collection[card.id] = (profile.collection[card.id] or 0) + (isNew and 1 or 0)
    if isNew then run.stats.found[#run.stats.found+1] = card.id end
    return isNew
end

-- Combate ---------------------------------------------------------------
-- Efectos de los jefes del modo infinito (se eligen al azar y se acumulan con los ciclos).
R.BOSS_EFFECTS = {
    {name="Coraza de sal",     text="Empieza cada turno con 4 de escudo.",   rule={turnShield=4}},
    {name="Llama eterna",      text="Sus bazas hacen +3 de daño.",          rule={pokerDamage=3}},
    {name="Ejército templado", text="Sus criaturas tienen +1/+1.",          rule={unitBuff=1}},
    {name="Raíces profundas",  text="Sus criaturas tienen +3 de salud.",    rule={unitHp=3}},
    {name="Sangre antigua",    text="Recupera 4 de vida cada turno.",       rule={turnHeal=4}},
    {name="Mano del tahúr",    text="Sus bazas tienen +2 de potencia.",     rule={pokerBonus=2}},
    {name="Ruleta maldita",    text="Sus bazas se multiplican x1,5.",       rule={pokerMult=1.5}},
    {name="Vela negra",        text="Juega con la baraja maldita.",         poker="maldita"},
    {name="Tahúr de rubíes",   text="Juega con la baraja de rubíes.",       poker="rubi"},
}

-- Rival del modo infinito: más vida con cada ciclo; los jefes llevan efectos al azar.
local function endlessEnemy(run, base, kind)
    local cyc = run.act
    local e = {}
    for k, v in pairs(base) do e[k] = v end
    e.face = base.face or base.id
    e.rule = {}
    for k, v in pairs(base.rule or {}) do e.rule[k] = v end
    local scale = 1 + .14 * (cyc - 1) + (kind == "boss" and .25 or 0)
    e.hp = math.floor(base.hp * scale + .5)
    e.act = math.min(3, 1 + math.floor((cyc - 1) / 2))
    if kind == "boss" then
        local n = cyc >= 6 and 3 or cyc >= 3 and 2 or 1
        local pool = {}
        for i = 1, #R.BOSS_EFFECTS do pool[i] = i end
        shuffle(pool)
        local names, texts = {}, {}
        for i = 1, n do
            local fx = R.BOSS_EFFECTS[pool[i]]
            for k, v in pairs(fx.rule or {}) do e.rule[k] = (e.rule[k] or 0) + v end
            if fx.poker then e.poker = fx.poker end
            names[#names+1] = fx.name
            texts[#texts+1] = fx.text
        end
        e.name = base.name .. " · Ciclo " .. cyc
        e.title = table.concat(names, " · ")
        e.passive = table.concat(texts, " ")
    end
    e.id = "endless_" .. kind
    K.enemyById[e.id] = e
    return e
end

function R.startFight(run, node)
    local enemy = K.enemyById[node.enemy]
    if run.mode == "infinito" then enemy = endlessEnemy(run, enemy, node.type)
    elseif (enemy.act or 1) ~= run.act then
        -- rival de otro acto: se ajusta su vida a la etapa en la que aparece
        local e = {}
        for k, v in pairs(enemy) do e[k] = v end
        e.face = enemy.face or enemy.id
        e.hp = math.max(10, math.floor(enemy.hp * (1 + .22 * (run.act - (enemy.act or 1))) + .5))
        e.act = run.act
        e.id = "scaled_" .. node.type
        K.enemyById[e.id] = e
        enemy = e
    end
    run.fightKind = node.type
    run.enemy = enemy.id
    -- los rivales creados al vuelo (infinito, reescalados) se guardan para poder continuar tras cerrar el juego
    run.enemyData = K.enemyById[enemy.id] ~= nil and not (K.baseEnemy and K.baseEnemy[enemy.id]) and enemy or nil
    run.fight = F.new(run, enemy, run.difficulty)
    run.fight.tutorial = run.tutorial and run.stats.floors <= 1 and node.type == "duel"
    return run.fight
end

-- Al cargar una partida guardada: vuelve a registrar el rival creado al vuelo.
function R.restoreEnemy(run)
    if run and run.enemyData and run.enemyData.id and not K.enemyById[run.enemyData.id] then
        K.enemyById[run.enemyData.id] = run.enemyData
    end
    -- partidas guardadas con una versión anterior: se reconstruye a partir del nodo
    local f = run and run.fight
    if f and f.enemyId and not K.enemyById[f.enemyId] and run.pos then
        local node = R.node(run, run.pos.col, run.pos.row)
        local base = node and node.enemy and K.enemyById[node.enemy]
        if base then
            local e = {}
            for k, v in pairs(base) do e[k] = v end
            e.face = base.face or base.id
            e.id = f.enemyId
            e.hp = f.e and f.e.max or base.hp
            K.enemyById[e.id] = e
            run.enemyData = e
        end
    end
end

function R.fightOver(run, profile)
    local f = run.fight
    run.hp = math.max(0, f.p.hp)
    if f.brokenPoker then
        for i = #run.poker, 1, -1 do
            if run.poker[i].pid and f.brokenPoker[run.poker[i].pid] then table.remove(run.poker, i) end
        end
    end
    if f.phoenixUsed then run.phoenixUsed = true end
    if f.outcome == "win" then
        local kind = run.fightKind
        if kind == "duel" then run.stats.duels = run.stats.duels + 1
        elseif kind == "elite" then run.stats.elites = run.stats.elites + 1
        else run.stats.bosses = run.stats.bosses + 1 end
        if R.hasRelic(run, "caliz") then run.hp = math.min(run.max, run.hp + 6) end
        local base = kind == "boss" and 80 or kind == "elite" and 45 or 18 + rnd(0, 8)
        local reward = {fichas=R.gainFichas(run, base), cards=R.cardChoices(run, profile, kind), kind=kind}
        if kind == "elite" or kind == "boss" then reward.relics = R.relicChoices(run, kind == "boss" and 3 or 2) end
        run.reward = reward
        run.screen = "reward"
    else
        run.screen = "summary"
        run.result = "lose"
    end
    run.fight = nil
end

-- Tras elegir recompensa: avanza o cambia de acto.
function R.afterNode(run)
    local node = run.pos and R.node(run, run.pos.col, run.pos.row)
    if node and node.type == "boss" and (run.mode == "infinito" or run.act >= 3) then
        -- tras el último guardián (y tras cada jefe del infinito): retirarse o seguir
        run.won = true
        run.screen = "cashout"
        return
    end
    if node and node.type == "boss" then
        run.act = run.act + 1
        run.hp = run.max
        R.genMap(run)
    end
    run.screen = "map"
end

-- Retirarse: cobras el bote y termina la expedición como victoria.
function R.retire(run)
    run.won = true
    run.result = "win"
    run.screen = "summary"
end

-- Seguir: el oro ganado hasta ahora se multiplica x1,2 y entras en el infinito.
R.CONTINUE_MULT = 1.2
function R.continueEndless(run)
    run.won = true
    run.bank = math.floor(R.goldEarned(run) * R.CONTINUE_MULT + .5)
    local s = run.stats
    run.bankAt = {duels=s.duels, elites=s.elites, bosses=s.bosses}
    run.banked = true
    run.continues = (run.continues or 0) + 1
    run.mode = "infinito"
    run.cols = 4
    run.act = run.act + 1
    run.hp = math.min(run.max, run.hp + math.floor(run.max * .5))
    s.cycles = (s.cycles or 0) + 1
    R.genMap(run)
    run.screen = "map"
end

function R.enter(run, node, profile)
    run.pos = {col=node.col, row=node.row}
    run.visited[node.col] = node.row
    run.stats.floors = run.stats.floors + 1
    if node.type == "duel" or node.type == "elite" or node.type == "boss" then
        R.startFight(run, node)
        run.screen = "fight"
    elseif node.type == "shop" then
        run.shop = R.shopStock(run, profile)
        run.screen = "shop"
    elseif node.type == "rest" then run.screen = "rest"
    elseif node.type == "event" then run.event = node.event; run.screen = "event"
    elseif node.type == "treasure" then
        run.reward = {fichas=R.gainFichas(run, 20 + rnd(0, 10)), relics=R.relicChoices(run, 3), kind="treasure"}
        run.screen = "reward"
    end
end

-- Mercader ----------------------------------------------------------------
R.prices = {45, 75, 120, 160}
function R.shopStock(run, profile)
    local stock = {cards={}, relics={}, removePrice=50 + 10 * (run.removals or 0), heal=true}
    local seen = {}
    local rar = {1, 1, 2, 2, 3}
    if run.act >= 2 then rar[5] = rnd() < .5 and 4 or 3 end
    for _, r in ipairs(rar) do
        local pool = R.pool(profile, r, r, true)
        for _ = 1, 10 do
            local id = pick(pool)
            if not seen[id] then
                seen[id] = true
                local price = R.prices[r] + rnd(-5, 5)
                stock.cards[#stock.cards+1] = {id=id, up=false, price=price}
                break
            end
        end
    end
    for _, id in ipairs(R.relicChoices(run, 2)) do
        stock.relics[#stock.relics+1] = {id=id, price=130 + rnd(0, 40)}
    end
    -- cartas de póker especiales
    stock.poker = {}
    local mods = {{"gold", 55}, {"glass", 65}, {"steel", 50}, {"wild", 110}, {"ruby", 95}}
    for _ = 1, 3 do
        local m = mods[rnd(#mods)]
        stock.poker[#stock.poker+1] = {r=rnd(9, 14), s=rnd(4), mod=m[1], price=m[2] + rnd(-5, 5)}
    end
    return stock
end

function R.addPoker(run, card)
    run.nextPid = (run.nextPid or 100) + 1
    run.poker[#run.poker+1] = {r=card.r, s=card.s, mod=card.mod, pid=run.nextPid, st=run.pokerDeck}
end

function R.removeCard(run, index)
    table.remove(run.cards, index)
end

-- Hoguera ---------------------------------------------------------------
function R.restHeal(run)
    local n = math.floor(run.max * .35 + .5)
    local v = math.min(n, run.max - run.hp)
    run.hp = run.hp + v
    return v
end

function R.upgradeable(run)
    local out = {}
    for i, c in ipairs(run.cards) do if not c.up and C.canUpgrade(c.id) then out[#out+1] = i end end
    return out
end

-- Sucesos ----------------------------------------------------------------
-- Devuelve un texto con el resultado y, si procede, un sub-estado (elegir carta, quitar carta,
-- duplicar carta), el id de la carta ganada y el tipo de reparto (kind) de las cartas a elegir.
-- idx: índice de la carta del mazo elegida, para los efectos que se resuelven tras el visor de mazo.
function R.resolveEvent(run, profile, opt, idx)
    if opt == "leave" then return "Sigues tu camino." end
    if opt == "blood_card" then
        run.hp = math.max(1, run.hp - 7)
        local pool = R.pool(profile, 2, 4, true)
        local id = pick(pool)
        local isNew = R.addCard(run, profile, {id=id})
        return "Pierdes 7 de vida. El croupier te entrega «" .. C.byId[id].name .. "»" .. (isNew and " (nueva en tu álbum)." or "."), nil, id
    elseif opt == "heal_full" then
        local v = run.max - run.hp
        run.hp = run.max
        return "Recuperas " .. v .. " de vida."
    elseif opt == "upgrade2" then
        local list = shuffle(R.upgradeable(run))
        local names = {}
        for i = 1, math.min(2, #list) do
            run.cards[list[i]].up = true
            names[#names+1] = C.byId[run.cards[list[i]].id].name
        end
        if #names == 0 then return "Todas tus cartas ya estaban mejoradas." end
        return "Mejoradas: " .. table.concat(names, " y ") .. "."
    elseif opt == "remove" then
        return nil, "remove"
    elseif opt == "gold_hp" then
        run.hp = math.max(1, run.hp - 5)
        local n = R.gainFichas(run, 60)
        return "Pierdes 5 de vida y ganas " .. n .. " fichas."
    elseif opt == "bet" then
        if run.fichas < 25 then return "No tienes fichas suficientes." end
        run.fichas = run.fichas - 25
        local deck = shuffle(P.baseDeck())
        local hand = {deck[1], deck[2], deck[3], deck[4], deck[5]}
        local res = P.evaluate(hand)
        run.betHand = hand
        if res.order >= 2 then
            run.fichas = run.fichas + 70
            return "Sacas " .. res.name .. ". Ganas 70 fichas."
        end
        return "Solo carta alta. Pierdes la apuesta."
    elseif opt == "free_card" then
        return nil, "pick"
    elseif opt == "thorn_relic" then
        run.hp = math.max(1, run.hp - 8)
        local r = R.relicChoices(run, 1)[1]
        R.addRelic(run, r)
        return "Las zarzas te arañan (−8 de vida). Consigues: " .. (r and K.relicById[r].name or "nada") .. "."
    elseif opt == "pay_heal" then
        if run.fichas < 25 then return "No tienes fichas suficientes." end
        run.fichas = run.fichas - 25
        local v = math.min(15, run.max - run.hp)
        run.hp = run.hp + v
        return "Dejas 25 fichas de aceite. Recuperas " .. v .. " de vida."
    elseif opt == "relic_farol" then
        run.hp = math.max(1, run.hp - 6)
        R.addRelic(run, "farol")
        return "La llama te quema las palmas (−6 de vida). Consigues: Farol de bronce."
    elseif opt == "loan" then
        run.max = math.max(10, run.max - 5)
        run.hp = math.min(run.hp, run.max)
        run.fichas = run.fichas + 90
        return "Firmas el adelanto. Ganas 90 fichas y pierdes 5 de vida máxima."
    elseif opt == "relic_pay" then
        if run.fichas < 90 then return "No tienes fichas suficientes." end
        local r = R.relicChoices(run, 1)[1]
        if not r then return "El mercader no tiene nada nuevo que venderte." end
        run.fichas = run.fichas - 90
        R.addRelic(run, r)
        return "Pagas 90 fichas. Consigues: " .. K.relicById[r].name .. "."
    elseif opt == "forget" or opt == "trade" or opt == "dup" then
        -- eligen carta en el visor de mazo; el coste se cobra después (ver *_pay)
        return nil, opt == "dup" and "dup" or "remove"
    elseif opt == "forget_pay" then
        local name = C.byId[run.cards[idx].id].name
        run.fichas = math.max(0, run.fichas - 45)
        R.removeCard(run, idx)
        return "Pagas 45 fichas. El mercader apunta «" .. name .. "» en su libro y tu mazo se aligera."
    elseif opt == "trade_pay" then
        local name = C.byId[run.cards[idx].id].name
        run.fichas = math.max(0, run.fichas - 20)
        R.removeCard(run, idx)
        local id = pick(R.pool(profile, 2, 4, true))
        local isNew = R.addCard(run, profile, {id=id})
        return "Dejas «" .. name .. "» y 20 fichas sobre el fieltro. Recibes «" .. C.byId[id].name .. "»" .. (isNew and " (nueva en tu álbum)." or "."), nil, id
    elseif opt == "dup_pay" then
        local c = run.cards[idx]
        run.hp = math.max(1, run.hp - 6)
        R.addCard(run, profile, {id=c.id, up=c.up})
        return "El cristal te cobra 6 de vida. Ahora tienes dos «" .. C.byId[c.id].name .. "».", nil, c.id
    elseif opt == "offer_card" then
        local name = C.byId[run.cards[idx].id].name
        R.removeCard(run, idx)
        return "El altar devora «" .. name .. "». Tu mazo es un poco más ligero."
    elseif opt == "shards" then
        run.hp = math.max(1, run.hp - 4)
        local n = R.gainFichas(run, 40)
        return "Los cristales te cortan (−4 de vida). Recoges " .. n .. " fichas de entre los fragmentos."
    elseif opt == "max_up" then
        run.max = run.max + 5
        run.hp = run.hp + 5
        return "Ganas 5 de vida máxima."
    elseif opt == "upgrade1" then
        local list = shuffle(R.upgradeable(run))
        if #list == 0 then return "Todas tus cartas ya estaban mejoradas." end
        run.cards[list[1]].up = true
        return "Mejorada: " .. C.byId[run.cards[list[1]].id].name .. "."
    elseif opt == "hp_pick8" or opt == "hp_pick10" then
        local n = opt == "hp_pick8" and 8 or 10
        run.hp = math.max(1, run.hp - n)
        return "Pierdes " .. n .. " de vida.", "pick", nil, "boss"
    elseif opt == "poker_free" then
        local mods = {"gold", "glass", "steel", "wild", "ruby"}
        local m, r, s = pick(mods), rnd(10, 14), rnd(4)
        R.addPoker(run, {r=r, s=s, mod=m})
        return "Una carta de póker " .. P.mods[m].name .. " (" .. P.rankName[r] .. ") se suma a tu baraja."
    elseif opt == "thorn_oath" then
        if run.fichas < 30 then return "No tienes fichas suficientes." end
        run.fichas = run.fichas - 30
        run.hp = math.max(1, run.hp - 4)
        local r = R.relicChoices(run, 1)[1]
        R.addRelic(run, r)
        return "Dejas 30 fichas en la silla y una gota de sangre (−4 de vida). Consigues: " .. (r and K.relicById[r].name or "nada") .. "."
    end
    return ""
end

-- Oro al terminar la expedición: bote guardado (ya multiplicado al seguir) + lo ganado después.
function R.goldEarned(run)
    local s = run.stats
    local b = run.bankAt or {duels=0, elites=0, bosses=0}
    local g = (s.duels - b.duels) * 10 + (s.elites - b.elites) * 25 + (s.bosses - b.bosses) * 60
    if (run.won or run.result == "win") and not run.banked then g = g + 120 end
    if run.difficulty == "Experto" then g = math.floor(g * 1.3) end
    return (run.bank or 0) + g
end

return R
