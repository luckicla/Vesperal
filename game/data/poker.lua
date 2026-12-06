-- Póker de apoyo: 5 cartas, la mejor combinación da potencia y los palos
-- de las cartas que puntúan deciden el efecto.
local P = {}

P.rankName = {[7]="7",[8]="8",[9]="9",[10]="10",[11]="J",[12]="Q",[13]="K",[14]="A"}

P.hands = {
    {key="high",     name="Carta alta",        power=1},
    {key="pair",     name="Pareja",            power=2},
    {key="twopair",  name="Doble pareja",      power=3},
    {key="three",    name="Trío",              power=4},
    {key="straight", name="Escalera",          power=5},
    {key="full",     name="Full",              power=6},
    {key="flush",    name="Color",             power=7},
    {key="four",     name="Póker",             power=8},
    {key="sflush",   name="Escalera de color", power=10},
    {key="five",     name="Repóker",           power=12},
}
P.byKey = {}
for i, h in ipairs(P.hands) do h.order = i; P.byKey[h.key] = h end

-- Barajas de póker (se compran en el Bazar y se eligen al empezar la expedición).
P.decks = {
    {id="clasica", short="Clásica", name="Baraja clásica", price=0, color={.85,.78,.65}, dark={.30,.20,.12}, suit=2,
        style="La de siempre", perk="32 cartas, del 7 al As. Sin sorpresas.",
        build=function() return P.plainDeck(7) end},
    {id="dorada", short="Dorada", name="Baraja dorada", price=150, color={1,.80,.35}, dark={.36,.24,.06}, suit=1,
        style="Potencia extra", perk="Los 4 Ases y los 4 Reyes son dorados: cada carta dorada que puntúa da +1 de potencia.",
        build=function() return P.withMods(P.plainDeck(7), {{14,"gold"},{13,"gold"}}) end},
    {id="bufon", short="Bufón", name="Baraja del bufón", price=180, color={.82,.55,1}, dark={.22,.08,.32}, suit=4,
        style="Comodines", perk="Incluye 2 comodines que valen como la carta que mejor te venga. Escaleras y colores salen solos.",
        build=function() local d = P.plainDeck(7); d[#d+1] = {r=14, s=4, mod="wild"}; d[#d+1] = {r=14, s=1, mod="wild"}; return d end},
    {id="cristal", short="Cristal", name="Baraja de cristal", price=200, color={.55,.88,1}, dark={.06,.20,.32}, suit=2,
        style="Todo o nada", perk="Las Reinas y las Jotas son de cristal: +2 de potencia al puntuar, pero pueden romperse para siempre.",
        build=function() return P.withMods(P.plainDeck(7), {{12,"glass"},{11,"glass"}}) end},
    {id="hierro", short="Hierro", name="Baraja de hierro", price=160, color={.75,.80,.86}, dark={.16,.18,.22}, suit=3,
        style="Defensa", perk="Los Dieces y los Nueves son de acero: si están en tu baza y no puntúan, cada uno te da 1 de escudo.",
        build=function() return P.withMods(P.plainDeck(7), {{10,"steel"},{9,"steel"}}) end},
    {id="sangre", short="Sangre", name="Baraja de sangre", price=240, color={1,.38,.45}, dark={.30,.04,.08}, suit=1,
        style="Multiplicador", perk="Los 4 Reyes son de rubí: si puntúan, multiplican toda la baza x1,5. Dos Reyes en la misma baza: x2,25.",
        build=function() return P.withMods(P.plainDeck(7), {{13,"ruby"}}) end},
    {id="arcanos", short="Arcana", name="Baraja arcana", price=260, color={1,.6,.45}, dark={.30,.08,.10}, suit=1,
        style="Corta y peligrosa", perk="Solo del 9 al As, más 1 comodín (25 cartas): parejas, tríos y escaleras salen mucho más. Dos de sus cartas son doradas.",
        build=function()
            local d = P.plainDeck(9)
            d[#d+1] = {r=14, s=3, mod="wild"}
            d[1].mod = "gold"; d[7].mod = "gold"
            return d
        end},
}
table.sort(P.decks, function(a, b) return a.price < b.price end)
-- Barajas de los rivales (no se compran).
P.enemyDecks = {
    vulgar   = {name="Baraja gastada", text="Una baraja normal y corriente.", build=function() return P.plainDeck(7) end},
    tramposa = {name="Baraja tramposa", text="Lleva 2 comodines: le salen colores y escaleras con facilidad.",
        build=function() local d = P.plainDeck(7); d[#d+1] = {r=14, s=1, mod="wild"}; d[#d+1] = {r=14, s=3, mod="wild"}; return d end},
    rubi     = {name="Baraja de rubíes", text="Sus Reyes son de rubí: si le puntúan, multiplica su baza x1,5.",
        build=function() return P.withMods(P.plainDeck(7), {{13,"ruby"}}) end},
    dorada   = {name="Baraja dorada", text="Ases y Reyes dorados: +1 de potencia cada uno que le puntúe.",
        build=function() return P.withMods(P.plainDeck(7), {{14,"gold"},{13,"gold"}}) end},
    embrujada = {name="Baraja embrujada", text="Sus Jotas están hechizadas: si le puntúan, meten una carta Maldita en tu baraja.",
        build=function() return P.withMods(P.plainDeck(7), {{11,"hex"}}) end},
    maldita  = {name="Baraja maldita", text="Sus Jotas y Reinas están hechizadas: si le puntúan, meten una carta Maldita en tu baraja. Cámbialas cuanto antes.",
        build=function() return P.withMods(P.plainDeck(7), {{11,"hex"},{12,"hex"}}) end},
}
P.deckById = {}
for _, d in ipairs(P.decks) do
    P.deckById[d.id] = d
    local raw = d.build
    d.build = function(...)
        local cards = raw(...)
        for _, c in ipairs(cards) do c.st = c.st or d.id end
        return cards
    end
end

function P.plainDeck(from)
    local deck = {}
    for suit = 1, 4 do
        for rank = from, 14 do deck[#deck+1] = {r=rank, s=suit} end
    end
    return deck
end

function P.withMods(deck, list)
    for _, c in ipairs(deck) do
        for _, m in ipairs(list) do if c.r == m[1] then c.mod = m[2] end end
    end
    return deck
end

function P.baseDeck()
    local deck = {}
    for suit = 1, 4 do
        for rank = 7, 14 do deck[#deck+1] = {r=rank, s=suit} end
    end
    return deck
end

P.mods = {
    gold  = {name="Dorada",  color={1,.82,.35}, text="Si puntúa, +1 de potencia."},
    glass = {name="Cristal", color={.6,.9,1},   text="Si puntúa, +2 de potencia. Puede romperse al usarla (1 de cada 4)."},
    wild  = {name="Comodín", color={.85,.6,1},  text="Vale como la carta (número y palo) que mejor te venga."},
    steel = {name="Acero",   color={.75,.8,.86}, text="Si está en tu baza y no puntúa, te da 1 de escudo."},
    ruby  = {name="Rubí",    color={1,.32,.42},  text="Si puntúa, multiplica toda la baza x1,5."},
    hex   = {name="Hechizo", color={.62,.9,.4},  text="Carta del rival: si le puntúa, mete una carta Maldita en tu baraja."},
    curse = {name="Maldita", color={.55,.35,.65}, text="La metió el rival. Nunca puntúa, rompe colores y escaleras y resta 1 de potencia. Cámbiala."},
}

-- cards: lista de {r,s}. Devuelve la combinación y los índices que puntúan.
local evaluateRaw
function P.evaluate(cards)
    local hasCurse = false
    for _, c in ipairs(cards) do if c.mod == "curse" then hasCurse = true end end
    if hasCurse then
        local clean = {}
        for i, c in ipairs(cards) do
            clean[i] = c.mod == "curse" and {r=-i, s=0} or c
        end
        local r = P.evaluate(clean)
        if r then
            local sc = {}
            for _, i in ipairs(r.scoring) do if cards[i].mod ~= "curse" then sc[#sc+1] = i end end
            if #sc == 0 then
                for i, c in ipairs(cards) do if c.mod ~= "curse" then sc = {i}; break end end
            end
            r.scoring = sc
            local out = {}
            for i, c in ipairs(r.cards or clean) do out[i] = cards[i].mod == "curse" and cards[i] or c end
            r.cards = out
        end
        return r
    end
    local wilds = {}
    for i, c in ipairs(cards) do if c.mod == "wild" then wilds[#wilds+1] = i end end
    if #wilds == 0 then
        local r = evaluateRaw(cards)
        if r then r.cards = cards end
        return r
    end
    -- Prueba cada sustitución de los comodines y se queda con la mejor jugada.
    local best
    local trial = {}
    for i, c in ipairs(cards) do trial[i] = c end
    local function rec(k)
        if k > #wilds then
            local r = evaluateRaw(trial)
            if r and (not best or r.power > best.power or (r.power == best.power and #r.scoring > #best.scoring)) then
                best = r
                best.cards = {}
                for i, c in ipairs(trial) do best.cards[i] = c end
            end
            return
        end
        local i = wilds[k]
        for rank = 7, 14 do
            for suit = 1, 4 do
                trial[i] = {r=rank, s=suit, mod="wild"}
                rec(k + 1)
            end
        end
    end
    rec(1)
    return best
end

evaluateRaw = function(cards)
    local n = #cards
    if n == 0 then return nil end
    local byRank, bySuit = {}, {}
    for i, c in ipairs(cards) do
        byRank[c.r] = byRank[c.r] or {}
        table.insert(byRank[c.r], i)
        bySuit[c.s] = (bySuit[c.s] or 0) + 1
    end
    local groups = {}
    for r, idx in pairs(byRank) do groups[#groups+1] = {r=r, idx=idx} end
    table.sort(groups, function(a, b)
        if #a.idx ~= #b.idx then return #a.idx > #b.idx end
        return a.r > b.r
    end)
    local flush = false
    for _, k in pairs(bySuit) do if k >= 5 then flush = true end end
    local straight = false
    if n == 5 and #groups == 5 then
        local hi, lo = 0, 99
        for _, gr in ipairs(groups) do hi = math.max(hi, gr.r); lo = math.min(lo, gr.r) end
        straight = hi - lo == 4
    end
    local all = {}
    for i = 1, n do all[i] = i end
    local key, scoring
    local a, b = groups[1], groups[2]
    if #a.idx == 5 then key, scoring = "five", all
    elseif straight and flush then key, scoring = "sflush", all
    elseif #a.idx == 4 then key, scoring = "four", a.idx
    elseif #a.idx == 3 and b and #b.idx >= 2 then key, scoring = "full", all
    elseif flush then key, scoring = "flush", all
    elseif straight then key, scoring = "straight", all
    elseif #a.idx == 3 then key, scoring = "three", a.idx
    elseif #a.idx == 2 and b and #b.idx == 2 then
        key = "twopair"; scoring = {a.idx[1], a.idx[2], b.idx[1], b.idx[2]}
    elseif #a.idx == 2 then key, scoring = "pair", a.idx
    else key, scoring = "high", {a.idx[1]} end
    local hand = P.byKey[key]
    local sorted = {}
    for _, i in ipairs(scoring) do sorted[#sorted+1] = i end
    table.sort(sorted)
    return {key=key, name=hand.name, order=hand.order, power=hand.power, scoring=sorted}
end

-- Reparte la potencia total entre los palos de las cartas que puntúan.
function P.split(cards, scoring, total)
    local count = {0,0,0,0}
    local n = 0
    for _, i in ipairs(scoring) do
        local s = cards[i].s
        if count[s] then count[s] = count[s] + 1; n = n + 1 end
    end
    if n == 0 then return {0,0,0,0} end
    local out, rest = {0,0,0,0}, {}
    local given = 0
    for s = 1, 4 do
        local exact = total * count[s] / n
        out[s] = math.floor(exact)
        given = given + out[s]
        rest[#rest+1] = {s=s, frac=exact - out[s], count=count[s]}
    end
    table.sort(rest, function(x, y)
        if x.frac ~= y.frac then return x.frac > y.frac end
        if x.count ~= y.count then return x.count > y.count end
        return x.s < y.s
    end)
    local i = 1
    while given < total do
        out[rest[i].s] = out[rest[i].s] + 1
        given = given + 1
        i = i % 4 + 1
    end
    return out
end

-- Qué cartas conviene cambiar (heurística para el rival y para "Sugerir").
function P.suggestSwap(cards, wantSuit)
    local res = P.evaluate(cards)
    local keep = {}
    if res.order >= 5 then return {} end
    if res.order >= 2 then
        for _, i in ipairs(res.scoring) do keep[i] = true end
    else
        -- Sin pareja: conserva el palo más repetido si hay 3 o más, o las dos más altas.
        local bySuit = {}
        for i, c in ipairs(cards) do bySuit[c.s] = (bySuit[c.s] or 0) + 1 end
        local best, bestN = nil, 0
        for s, k in pairs(bySuit) do
            if k > bestN or (k == bestN and s == wantSuit) then best, bestN = s, k end
        end
        if bestN >= 3 then
            for i, c in ipairs(cards) do if c.s == best then keep[i] = true end end
        else
            local order = {}
            for i = 1, #cards do order[i] = i end
            table.sort(order, function(x, y) return cards[x].r > cards[y].r end)
            keep[order[1]] = true
        end
    end
    local swap = {}
    for i = 1, #cards do
        if cards[i].mod == "wild" or cards[i].mod == "gold" or cards[i].mod == "ruby" then keep[i] = true end
        if cards[i].mod == "curse" then keep[i] = false end
        if not keep[i] then swap[#swap+1] = i end
    end
    return swap
end

return P
