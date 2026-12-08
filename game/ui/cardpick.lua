-- Elección de carta animada: reparto en abanico desde el centro, giro, elevación al pasar el
-- ratón y vuelo de la carta elegida. La comparten la pantalla de recompensa y los sucesos.
local T = require("ui.theme")
local V = require("ui.cardview")
local X = require("ui.fx")
local C = require("data.cards")
local R = require("logic.run")
local P = {}

local function easeOutBack(k) local c = 1.7; k = k - 1; return 1 + k * k * ((c + 1) * k + c) end
local function easeOut(k) return 1 - (1 - k) ^ 3 end
local function lerp(a, b, k) return a + (b - a) * k end

-- Estado de la animación (t0: inicio del reparto, anim: suavizado de cada carta,
-- picked: carta elegida que vuela al centro, skipT: instante en que se descartaron).
function P.new(app)
    return {t0=app.t, anim={}, picked=nil, skipT=nil}
end

-- st: estado (P.new o una escena con los mismos campos).
-- o.cards: lista {id, up}      o.y: borde superior de la zona (las cartas quedan en y + 190)
-- o.taken / o.skipped: lo ya decidido (al volver a la escena)
-- o.take(i, card) -> esNueva    o.skip()    o.fx: efectos de la escena
-- o.helpX, o.helpY: dónde se ve la ayuda de palabras clave    o.noSkip: sin botón de descartar
-- o.pickText, o.takenText, o.skipText, o.skipLabel: textos
function P.draw(app, st, o)
    local cards, y = o.cards, o.y
    local W = T.W
    local CW, GAP = o.cw or 214, o.gap or 270            -- ancho de carta y separación (por defecto, los de la recompensa)
    local baseY = y + (o.dy or 190)
    local dt = math.min(.05, app.dt or .016)
    if o.taken and not st.picked then
        -- al volver a la escena con la carta ya cogida: directamente en el centro
        st.picked = {i=o.taken, t=-99, x=W/2, y=baseY}
    end
    if st.picked then
        local Pk = st.picked
        local c = cards[Pk.i]
        local k = math.min(1, (app.t - Pk.t) / .55)
        local e = easeOutBack(k)
        -- las demás caen y se apagan
        for i, oc in ipairs(cards) do
            if i ~= Pk.i and app.t - Pk.t < .7 then
                local fk = math.min(1, (app.t - Pk.t) / .6)
                local ox = W/2 + (i - 2) * GAP
                V.card(oc.id, oc.up, ox + (i < Pk.i and -1 or 1) * fk * 80, baseY + fk * fk * 260, CW * (1 - fk * .25),
                    {alpha=1 - fk, rot=(i < Pk.i and -1 or 1) * fk * .5})
            end
        end
        local cx, cy = lerp(Pk.x, W/2, e), lerp(Pk.y, baseY, e)
        local w = lerp(CW, CW * 1.075, e) * (1 + .12 * math.sin(math.min(1, k) * math.pi))
        local rot = (1 - k) * .25 * (Pk.x < W/2 and -1 or Pk.x > W/2 and 1 or 0)
        if k >= 1 then
            -- respira suavemente una vez colocada
            cy = cy + math.sin(app.t * 1.6) * 3
            T.text(o.takenText or "Añadida a tu mazo", 0, y + 4, "ui", 16, T.muted, W, "center")
        end
        V.card(c.id, c.up, cx, cy, w, {glow=T.gold, glowPulse=.7 + .3 * math.sin(app.t * 3), rot=rot})
    elseif o.skipped then
        local fk = st.skipT and math.min(1, (app.t - st.skipT) / .6) or 1
        if fk < 1 then
            for i, oc in ipairs(cards) do
                local ox = W/2 + (i - 2) * GAP
                V.card(oc.id, oc.up, ox, baseY + fk * fk * 300, CW, {alpha=1 - fk, rot=(i - 2) * fk * .3})
            end
        end
        T.text(o.skipText or "Has dejado pasar las cartas.", 0, y + 120, "ui", 18, T.muted, W, "center", fk)
    else
        T.text(o.pickText or "Elige una carta para tu mazo", 0, y + 4, "ui", 16, T.muted, W, "center")
        local hovered
        for i, c in ipairs(cards) do
            local tx = W/2 + (i - 2) * GAP
            local an = st.anim[i] or {h=0, rot=0, tilt=0}
            st.anim[i] = an
            -- reparto: salen del mazo del centro en abanico, giran y se dan la vuelta
            local ak = math.max(0, math.min(1, (app.t - st.t0 - .2 - i * .14) / .5))
            local e = easeOutBack(ak)
            local x = lerp(W/2, tx, e)
            local w = CW
            local cyBase = lerp(baseY + 220, baseY, easeOut(ak))
            local over = ak >= 1 and T.inside(tx - w/2, baseY - w * .7, w, w * 1.4, app.mx, app.my)
            local isNew = not R.owned(app.data, c.id)
            local card = C.byId[c.id]
            -- estado suave: elevación e inclinación hacia el ratón
            local kk = math.min(1, dt * 12)
            an.h = lerp(an.h, over and 1 or 0, kk)
            local targetTilt = over and math.max(-1, math.min(1, (app.mx - tx) / (w / 2))) * .06 or 0
            an.tilt = lerp(an.tilt, targetTilt, kk)
            local idle = math.sin(app.t * 1.4 + i * 1.7) * 3 * (1 - an.h)
            local cy = cyBase - an.h * 16 + idle
            local ww = w * (1 + an.h * .07)
            local rot = (1 - ak) * (i - 2) * .6 + an.tilt
            local flip = math.min(1, ak * 1.6) * 2 - 1
            V.card(c.id, c.up, x, cy, ww,
                {alpha=math.min(1, ak * 2.5), flip=flip, rot=rot, prio=true,
                 glow=an.h > .05 and C.rarities[card.rarity].color or nil, glowPulse=an.h})
            if ak > .3 and ak < .6 and not an.dealt then
                an.dealt = true; app:play("slide")
            end
            if isNew and ak >= 1 then
                T.newTag(x, cy - ww * .7 - 18)
            end
            if over then hovered = c end
            if ak >= 1 then
                T.hit(app, tx - w/2, baseY - w * .7, w, w * 1.4, function()
                    local wasNew = o.take(i, c)
                    st.picked = {i=i, t=app.t, x=x, y=cy}
                    app:play(card.rarity >= 3 and "rare" or "confirm")
                    local col = C.suits[card.suit].color
                    X.burst(o.fx, x, cy, col, 46, 280, .9, 6)
                    X.ring(o.fx, W/2, baseY, 170, col, .8)
                    X.ring(o.fx, W/2, baseY, 120, T.gold, .6)
                    if wasNew then app:notify("Nueva carta en tu álbum: " .. card.name, T.gold) end
                    app:save()
                end)
            end
        end
        if hovered then V.keywordHelp(hovered.id, o.helpX or 1066, o.helpY or (y + 60), 200) end
        if not o.noSkip then
            T.button(app, "rw_skip", o.skipLabel or "No coger ninguna", W/2 - 110, 668, 220, 40, function()
                o.skip()
                st.skipT = app.t
            end, {style="ghost", size=15})
        end
    end
end

return P
