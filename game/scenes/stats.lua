-- Estadísticas del perfil: bloque destacado y secciones (expediciones, combate, favoritos, colección y tiempo).
-- Todo sale de lo que ya hay en el juego: iconos, retratos, cartas y paneles del tema.
local T = require("ui.theme")
local B = require("ui.backdrop")
local V = require("ui.cardview")
local C = require("data.cards")
local K = require("data.content")
local R = require("logic.run")
local Sv = require("save")
local g = love.graphics
local S = {}

-- Medidas (lienzo de 1280x720)
local MX, CW = 56, 1168          -- margen izquierdo y ancho útil
local HERO_Y, HERO_H = 126, 120
local ROW1_Y, ROW1_H = 260, 200
local ROW2_Y, ROW2_H = 474, 208
local GAP = 12
local PANEL = {r=10, fill={.07,.05,.10}}

local function gather(app)
    local d = app.data
    local st = Sv.stats(d)
    local v = {d=d, st=st}
    -- álbum (solo el juego base, igual que la pantalla del álbum) y por palos
    v.owned, v.total = 0, 0
    v.suits = {{0, 0}, {0, 0}, {0, 0}, {0, 0}}
    for _, c in ipairs(C.list) do
        if not c.mod then
            local own = R.owned(d, c.id)
            v.total = v.total + 1
            if own then v.owned = v.owned + 1 end
            local s = v.suits[c.suit or 0]
            if s then s[2] = s[2] + 1; if own then s[1] = s[1] + 1 end end
        end
    end
    v.foils, v.foilTotal, v.fulls, v.fullTotal = 0, 0, 0, 0
    for id in pairs(C.isFoil or {}) do
        v.foilTotal = v.foilTotal + 1
        if ((d.foils or {})[id] or 0) > 0 then v.foils = v.foils + 1 end
    end
    for id in pairs(C.isFull or {}) do
        v.fullTotal = v.fullTotal + 1
        if ((d.fullarts or {})[id] or 0) > 0 then v.fulls = v.fulls + 1 end
    end
    -- carta más jugada (desempate por id para que no cambie de un fotograma a otro)
    for id, n in pairs(st.cardPlays) do
        if C.byId[id] and n > 0 and (not v.topCard or n > v.topN or (n == v.topN and id < v.topCard)) then
            v.topCard, v.topN = id, n
        end
    end
    -- jefe más vencido
    for id, n in pairs(st.bossKills) do
        if K.enemyById[id] and n > 0 and (not v.topBoss or n > v.topBossN or (n == v.topBossN and id < v.topBoss)) then
            v.topBoss, v.topBossN = id, n
        end
    end
    v.runs, v.wins = d.runs or 0, d.wins or 0
    v.endless = d.bestEndless or 0
    v.empty = v.runs == 0
    return v
end

function S.enter(app)
    S.t0 = app.t
    S.v = gather(app)
end

-- Animación de entrada: 0..1 con frenada suave; sin movimiento (Ajustes) todo aparece ya completo.
local function prog(app, delay, dur)
    local o = app.data.options
    if o and o.motion == false then return 1 end
    local x = ((app.t - (S.t0 or app.t)) - (delay or 0)) / (dur or .8)
    x = math.max(0, math.min(1, x))
    return 1 - (1 - x) ^ 3
end

local function whole(n, k) return tostring(math.floor(n * k + .5)) end
local function pct(n, total) return total > 0 and math.floor(n * 100 / total + .5) or 0 end

local function clock(sec)
    local m = math.floor((sec or 0) / 60)
    if m < 60 then return m .. " min" end
    return math.floor(m / 60) .. " h " .. (m % 60) .. " min"
end

-- Sección: panel con título en versalitas y su icono. Devuelve la zona interior (x, y, w).
local function begin(app, x, y, w, h, title, icon, delay)
    local k = prog(app, delay, .55)
    local oa = T.gAlpha
    g.push()
    g.translate(0, (1 - k) * 14)
    T.gAlpha = oa * k
    T.panel(x, y, w, h, PANEL)
    T.icon(icon, x + 26, y + 24, 11, T.gold)
    T.spaced(title, x + 46, y + 15, "ui", 15, T.gold, w - 70, nil, .2)
    T.rule(x + 16, y + 42, w - 32, T.goldDk, .7)
    return x + 18, y + 54, w - 36, oa
end
local function finish(oa)
    g.pop()
    T.gAlpha = oa
end

-- Fila de dato: icono, rótulo y cifra a la derecha, con filete debajo.
local function row(x, y, w, icon, label, value, c)
    T.icon(icon, x + 12, y + 13, 11, T.paper)
    T.text(label, x + 34, y + 4, "ui", 16, T.muted, w - 150)
    T.text(value, x + w - 140, y + 1, "bold", 22, c or T.paper, 140, "right")
    T.color(T.line, .45)
    g.rectangle("fill", x, y + 32, w, 1)
end

-- Barra con rótulo, cifra y porcentaje.
local function meter(x, y, w, label, text, percent, frac, c, k)
    T.text(label, x, y, "ui", 16, T.muted, w - 170)
    T.text(text, x + w - 170, y - 2, "bold", 20, T.paper, 118, "right")
    T.text(percent .. "%", x + w - 46, y - 2, "bold", 20, c, 46, "right")
    T.bar(x, y + 26, w, 10, frac * k, 1, c)
end

-- Mensaje de estado vacío centrado en una sección.
local function emptyState(x, y, w, h, icon, line1, line2)
    T.icon(icon, x + w / 2, y + 26, 24, T.faint, .55)
    T.text(line1, x, y + 62, "ui", 18, T.muted, w, "center")
    if line2 then T.text(line2, x, y + 90, "ui", 15, T.faint, w, "center") end
end

-- Bloque destacado: tres cifras grandes con icono.
local function hero(app, v)
    local st = v.st
    local k0 = prog(app, 0, .6)
    local oa = T.gAlpha
    g.push()
    g.translate(0, (1 - k0) * 14)
    T.gAlpha = oa * k0
    T.panel(MX, HERO_Y, CW, HERO_H, {gold=true, r=12, fill={.08,.06,.11}})
    local cw = CW / 3
    local cells = {
        {icon="chest", label="Victorias", n=v.wins, c=T.green,
            sub=v.empty and "Empieza tu primera expedición" or ("Tasa de victoria: " .. pct(v.wins, v.runs) .. "%")},
        {icon="fire", label="Mejor racha de victorias", n=st.bestStreak, c=T.mix(T.gold, T.red, .45),
            sub=st.bestStreak > 0 and ("Racha actual: " .. st.streak) or "Gana dos seguidas para empezarla"},
        {icon="star", label="Mejor ciclo en infinito", n=v.endless, c=T.violet,
            sub=v.endless > 0 and "Tu récord en el modo infinito" or "Aún sin explorar el infinito"},
    }
    for i, c in ipairs(cells) do
        local x = MX + (i - 1) * cw
        local k = prog(app, .15 + .1 * i, 1.0)
        if i > 1 then
            T.color(T.line, .5)
            g.rectangle("fill", x, HERO_Y + 20, 1, HERO_H - 40)
        end
        T.glow(x + 56, HERO_Y + 62, 46, c.c, .22 * k0)
        T.icon(c.icon, x + 56, HERO_Y + 62, 26, c.c)
        T.spaced(c.label, x + 104, HERO_Y + 16, "ui", 13, T.muted, cw - 124, nil, .16)
        T.text(whole(c.n, k), x + 104, HERO_Y + 30, "display", 50, c.c, cw - 124)
        T.text(c.sub, x + 104, HERO_Y + 92, "ui", 15, T.faint, cw - 124)
    end
    g.pop()
    T.gAlpha = oa
end

local function expediciones(app, v, delay)
    local st = v.st
    local x, y, w, h = MX, ROW1_Y, 360, ROW1_H
    local ix, iy, iw, oa = begin(app, x, y, w, h, "Expediciones", "book", delay)
    if v.empty then
        emptyState(ix, iy, iw, h, "book", "Aún no has jugado ninguna expedición.", "Tu primera aparecerá aquí.")
    else
        local k = prog(app, delay + .15, 1.0)
        row(ix, iy, iw, "book", "Expediciones jugadas", whole(v.runs, k))
        row(ix, iy + 32, iw, "chest", "Victorias", whole(v.wins, k), T.green)
        row(ix, iy + 64, iw, "skull", "Derrotas", whole(st.losses, k))
        local p = pct(v.wins, v.runs)
        meter(ix, iy + 104, iw, "Tasa de victoria", whole(v.wins, k) .. " / " .. v.runs, math.floor(p * k + .5), v.wins / v.runs, T.green, k)
    end
    finish(oa)
end

local function combate(app, v, delay)
    local st = v.st
    local x, y, w, h = MX + 360 + GAP, ROW1_Y, 360, ROW1_H
    local ix, iy, iw, oa = begin(app, x, y, w, h, "Combate", "swords", delay)
    if st.duels + st.elites + st.bosses == 0 then
        emptyState(ix, iy, iw, h, "swords", "Aún no has ganado ningún duelo.", "Cada victoria se anotará aquí.")
    else
        local k = prog(app, delay + .15, 1.0)
        row(ix, iy + 4, iw, "swords", "Duelos ganados", whole(st.duels, k))
        row(ix, iy + 46, iw, "shield", "Élites derrotadas", whole(st.elites, k))
        row(ix, iy + 88, iw, "skull", "Jefes derrotados", whole(st.bosses, k), T.gold)
    end
    finish(oa)
end

-- Texto de una línea que se encoge si no cabe.
local function fit(s, kind, size, w, min)
    while size > (min or 13) and T.width(s, kind, size) > w do size = size - 1 end
    return size
end

-- Carta más jugada (carta de verdad) y jefe más vencido (con su retrato).
local function favoritos(app, v, delay)
    local st = v.st
    local x, y, w, h = MX + 720 + 2 * GAP, ROW1_Y, CW - 720 - 2 * GAP, ROW1_H
    local ix, iy, iw, oa = begin(app, x, y, w, h, "Favoritos", "heart", delay)
    local k = prog(app, delay + .15, 1.0)
    local cardW = 96
    local cx, cy = ix + cardW / 2 + 4, iy + 72
    local tx, tw = ix + cardW + 24, iw - cardW - 24
    T.text("Carta más jugada", tx, iy - 2, "ui", 14, T.muted, tw)
    if v.topCard then
        V.card(v.topCard, false, cx, cy, cardW, {alpha=k})
        local name = C.byId[v.topCard].name
        T.text(name, tx, iy + 14, "bold", fit(name, "bold", 19, tw), T.gold, tw)
        local num = "× " .. whole(v.topN, k)
        T.text(num, tx, iy + 40, "bold", 22, T.paper)
        T.text(v.topN == 1 and "uso" or "usos", tx + T.width(num, "bold", 22) + 6, iy + 45, "ui", 16, T.muted)
    else
        V.back(cx, cy, cardW, {alpha=.4 * k})
        T.text("Ninguna aún", tx, iy + 14, "bold", 19, T.faint, tw)
        T.text("Juega un duelo para descubrirla.", tx, iy + 40, "ui", 14, T.faint, tw)
    end
    -- jefe más vencido
    local by = iy + 110
    local bx, bw = tx + 52, tw - 52
    if v.topBoss then
        local e = K.enemyById[v.topBoss]
        local path = e.portrait or (not e.mod and ("art/retratos/" .. (e.face or e.id) .. ".png")) or nil
        V.roundPortrait(tx + 22, by, 17, {.80,.62,.20}, path, e.art, k, "boss")
        T.text("Jefe más vencido", bx, by - 30, "ui", 14, T.muted, bw)
        T.text(e.name, bx, by - 12, "bold", fit(e.name, "bold", 18, bw), T.gold, bw)
        local num = "× " .. whole(v.topBossN, k)
        T.text(num, bx, by + 10, "bold", 17, T.paper)
        T.text(v.topBossN == 1 and "vez" or "veces", bx + T.width(num, "bold", 17) + 6, by + 12, "ui", 15, T.muted)
    else
        T.icon("crown", tx + 22, by, 17, T.faint, .5)
        T.text("Jefe más vencido", bx, by - 30, "ui", 14, T.muted, bw)
        T.text(st.bosses > 0 and "Se anotará desde tu próximo jefe." or "Ningún jefe vencido aún.", bx, by - 10, "ui", 14, T.faint, bw)
    end
    finish(oa)
end

local function coleccion(app, v, delay)
    local x, y, w, h = MX, ROW2_Y, 360 + 360 + GAP, ROW2_H
    local ix, iy, iw, oa = begin(app, x, y, w, h, "Colección", "card", delay)
    local k = prog(app, delay + .15, 1.1)
    local half = (iw - 36) / 2
    -- izquierda: álbum y sus cuatro palos
    local ap = pct(v.owned, v.total)
    T.text("Cartas en el álbum", ix, iy - 2, "ui", 16, T.muted, half - 130)
    T.text(whole(v.owned, k) .. " / " .. v.total, ix, iy + 14, "display", 32, T.paper, half - 70)
    T.text(math.floor(ap * k + .5) .. "%", ix + half - 70, iy + 22, "bold", 24, T.gold, 70, "right")
    T.bar(ix, iy + 58, half, 12, v.owned / math.max(1, v.total) * k, 1, T.gold)
    for s = 1, 4 do
        local cx = ix + ((s - 1) % 2) * (half / 2)
        local cy = iy + 82 + math.floor((s - 1) / 2) * 34
        local n, tot = v.suits[s][1], v.suits[s][2]
        local col = C.suits[s].color
        T.suitIcon(s, cx + 12, cy + 12, 11, col)
        T.text(whole(n, k) .. " / " .. tot, cx + 32, cy + 1, "bold", 17, T.paper, half / 2 - 40)
        T.bar(cx + 32, cy + 24, half / 2 - 24, 6, tot > 0 and n / tot * k or 0, 1, col)
    end
    -- derecha: foils y full arts
    local rx, rw = ix + half + 36, half
    T.color(T.line, .5)
    g.rectangle("fill", rx - 18, iy + 4, 1, h - 74)
    meter(rx, iy + 2, rw, "Cartas foil", whole(v.foils, k) .. " / " .. v.foilTotal,
        math.floor(pct(v.foils, v.foilTotal) * k + .5), v.foilTotal > 0 and v.foils / v.foilTotal or 0, T.blue, k)
    meter(rx, iy + 62, rw, "Cartas full art", whole(v.fulls, k) .. " / " .. v.fullTotal,
        math.floor(pct(v.fulls, v.fullTotal) * k + .5), v.fullTotal > 0 and v.fulls / v.fullTotal or 0, T.violet, k)
    T.icon("bag", rx + 12, iy + 134, 11, T.paper)
    T.text("Sobres abiertos", rx + 34, iy + 125, "ui", 16, T.muted, rw - 150)
    T.text(whole(v.st.packs, k), rx + rw - 140, iy + 122, "bold", 22, T.paper, 140, "right")
    finish(oa)
end

local function tiempo(app, v, delay)
    local st = v.st
    local x, w = MX + 720 + 2 * GAP, CW - 720 - 2 * GAP
    local ix, iy, iw, oa = begin(app, x, ROW2_Y, w, ROW2_H, "Tiempo", "gear", delay)
    local k = prog(app, delay + .15, 1.1)
    T.text("Tiempo jugado", ix, iy - 2, "ui", 16, T.muted, iw)
    T.text(clock(st.time * k), ix, iy + 14, "display", 40, T.paper, iw)
    row(ix, iy + 70, iw, "coin", "Oro ganado en total", whole(st.goldTotal, k), T.gold)
    row(ix, iy + 106, iw, "bag", "Oro en tu bolsa", require("ui.oro").on() and require("ui.oro").SYMBOL or whole(v.d.oro or 0, k))
    finish(oa)
end

function S.draw(app)
    B.draw(app, "options", .3)
    S.v = S.v or gather(app)
    local v = S.v
    -- cabecera: retrato de jugador, título y Volver (como en el resto de pantallas)
    local kh = prog(app, 0, .5)
    local oa = T.gAlpha
    T.gAlpha = oa * kh
    V.playerPortrait(MX + 44, 70, 22, nil, 1, app.data.options.portraitRes)
    T.text("Estadísticas", 156, 30, "display", 42, T.gold)
    T.text("Tu historial en Vesperial.", 158, 86, "ui", 17, T.muted)
    T.gAlpha = oa
    T.button(app, "hdr_back", "Volver", 1110, 38, 130, 42, function() app:go("menu") end, {style="ghost", size=17})
    hero(app, v)
    expediciones(app, v, .12)
    combate(app, v, .2)
    favoritos(app, v, .28)
    coleccion(app, v, .36)
    tiempo(app, v, .44)
end

return S
