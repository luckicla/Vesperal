local T = require("ui.theme")
local V = require("ui.cardview")
local B = require("ui.backdrop")
local C = require("data.cards")
local P = require("data.poker")
local S = {}

function S.enter(app, args) S.back = args and args.back end

local blocks = {
    {"1. Juega criaturas", "Cada turno tienes maná (gemas moradas), y cada turno uno más. Arrastra una criatura a uno de tus 4 carriles. Los hechizos se sueltan sobre su objetivo. Los Instantáneos también valen en el turno del rival."},
    {"2. Atacan solas", "Al pulsar «Terminar turno», cada criatura golpea lo que tiene enfrente; si el carril está vacío, golpea al rival. Las recién llegadas no atacan ese turno (salvo con Prisa): empiezan en tu siguiente turno."},
    {"3. Usa tu baza de póker", "Cada turno recibes 5 cartas de póker. Puedes marcar algunas y cambiarlas una vez. Al usar la baza, la jugada da la potencia y el palo de las cartas que la forman decide el efecto."},
    {"4. Avanza por el mapa", "Una expedición son 3 actos con un guardián al final de cada uno. Tu vida se mantiene entre duelos. Tras el último guardián, y tras cada jefe del infinito, puedes retirarte con tu oro o seguir (sin multiplicador)."},
}

function S.draw(app)
    B.draw(app, "help", .3)
    T.text("Cómo se juega", 56, 34, "display", 42, T.gold)
    T.text("Baja al rival a 0 de vida antes de que él te lo haga a ti.", 58, 88, "ui", 18, T.muted)
    T.button(app, "hp_back", "Volver", 1110, 38, 130, 42, function()
        if S.back == "options" then app:go("options", {keep=true})
        else app:go(S.back == "combat" and "combat" or "menu") end
    end, {style="ghost", size=17})
    -- Vesperal Online: volver a ver el recorrido de Jester (Amigos, Jugar)
    if app.mode == "online" then
        local okT, Tut = pcall(require, "online.tutorial")
        if okT then
            local okI, Tr = pcall(require, "online.trades")
            T.button(app, "hp_tut", "Recorrido del menú", 870, 38, 230, 42, function() Tut.start(app, true) end,
                {style="gold", size=16, icon = okI and Tr.icon("trueque") or "amigos"})
        end
    end
    -- volver a ver la presentación de Milo (ui/milo.lua)
    T.button(app, "hp_milo", "Conocer a Milo", 390, 38, 230, 42, function()
        require("ui.milo").start(app, {force = true})
    end, {style="gold", size=16})
    -- tutorial básico: duelo de práctica contra un bot con Milo explicando (ui/practice.lua)
    if S.back ~= "combat" then
        T.button(app, "hp_practice", "Partida de prueba", 630, 38, 230, 42, function()
            require("ui.practice").start(app, {back = "menu"})
        end, {style="gold", size=16, icon="swords"})
    end
    for i, b in ipairs(blocks) do
        local x = 56 + ((i - 1) % 2) * 410
        local y = 130 + math.floor((i - 1) / 2) * 200
        T.panel(x, y, 396, 186)
        T.text(b[1], x + 20, y + 14, "display", 25, T.gold)
        T.text(b[2], x + 20, y + 52, "body", 16, T.paper, 360)
    end
    -- leyenda de palos y jugadas
    local x, y = 56, 540
    T.panel(x, y, 806, 160)
    T.text("Palos del póker", x + 20, y + 14, "ui", 15, T.gold)
    local names = {"Llama: daño al rival", "Gota: escudo", "Hoja: vida", "Luna: maná este turno"}
    for s = 1, 4 do
        T.suitIcon(s, x + 34, y + 50 + (s - 1) * 26, 9, C.suits[s].color)
        T.text(names[s], x + 52, y + 40 + (s - 1) * 26, "ui", 15, T.paper)
    end
    T.text("Jugada = potencia", x + 300, y + 14, "ui", 15, T.gold)
    for i, h in ipairs(P.hands) do
        if i <= 8 then
            local cx = x + 300 + math.floor((i - 1) / 4) * 250
            local cy = y + 40 + ((i - 1) % 4) * 26
            T.text(h.name, cx, cy, "ui", 15, T.paper)
            T.text(tostring(h.power), cx + 150, cy, "bold", 15, T.gold, 40, "right")
        end
    end
    -- palabras clave (con desplazamiento: rueda o arrastrar)
    T.panel(880, 130, 360, 570)
    T.text("Palabras clave", 900, 146, "display", 24, T.gold)
    S.kscroll = S.kscroll or 0
    if S.kdrag and love.mouse.isDown(1) then S.kscroll = S.kdrag.start - (app.my - S.kdrag.y) end
    if S.kdrag and not love.mouse.isDown(1) then S.kdrag = nil end
    S.kscroll = math.max(0, math.min(S.kmax or 0, S.kscroll))
    local U2 = require("ui.common")
    U2.scissorVirtual(884, 180, 352, 514)
    local ky0 = 186
    local ky = ky0 - S.kscroll
    for _, k in ipairs(C.keywordOrder) do
        local kw = C.keywords[k]
        T.text(kw.name, 900, ky, "ui", 17, T.gold)
        T.text(kw.text, 900, ky + 22, "body", 15, T.paper, 320)
        local n, lh = T.lines(kw.text, "body", 15, 320)
        ky = ky + 30 + n * lh
    end
    -- términos de la Casa de Eclipse
    for _, k in ipairs(C.termOrder or {}) do
        local tm = C.terms[k]
        T.text(tm.name, 900, ky, "ui", 17, T.gold)
        T.text(tm.text, 900, ky + 22, "body", 15, T.paper, 320)
        local n, lh = T.lines(tm.text, "body", 15, 320)
        ky = ky + 30 + n * lh
    end
    T.text("Aturdida: no ataca en su próximo turno.", 900, ky, "body", 15, T.muted, 320)
    T.text("Escudo: absorbe daño hasta tu siguiente turno.", 900, ky + 40, "body", 15, T.muted, 320)
    love.graphics.setScissor()
    S.kmax = math.max(0, (ky + 90 + S.kscroll) - 694)
    if S.kmax > 0 then
        local g2 = love.graphics
        local bx, by, bh = 1226, 186, 500
        local kh = math.max(36, bh * bh / (bh + S.kmax))
        local kyb = by + (bh - kh) * (S.kscroll / S.kmax)
        T.color({.04,.02,.05}); g2.rectangle("fill", bx, by, 6, bh)
        T.color(T.gold); g2.rectangle("fill", bx, kyb, 6, kh)
    end
end

function S.wheelmoved(app, dx, dy)
    S.kscroll = (S.kscroll or 0) - dy * 60
    return true
end
function S.mousepressed(app, x, y, b)
    if b == 1 and x > 880 and y > 180 and (S.kmax or 0) > 0 then
        S.kdrag = {y=y, start=S.kscroll or 0}
    end
end

return S
