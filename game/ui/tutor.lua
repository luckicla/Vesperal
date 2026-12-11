-- Los consejos de Jester (ui/guide.lua), todos MUY cortos: una línea, señala y oscurece el resto, y no sigue hasta que el
-- jugador toca lo señalado. Dos tipos:
--   * Lo básico, rápido (jugar una carta, la baza de póker, terminar turno = atacar): Tutor.basics(ctx, opts) devuelve las
--     líneas. Las usan el primer duelo de la expedición (aquí, Tutor.update) y la partida de prueba (online/practice.lua).
--   * Todo lo demás se explica la PRIMERA vez que aparece, en una frase (Gd.tip: una sola vez por cuenta): refuerzos, equipos,
--     artefactos, instantáneos, cambios de póker, y en Vesperal Online amigos, trueques, tienda, inventario y los modos por
--     equipos. Se vuelven a activar con Opciones > «Volver a ver el tutorial».
-- Se llama desde main.lua (love.update) con pcall.
--
-- Nota: el duelo (scenes/combat.lua) todavía trae su viejo tutorial() atado a fight.tutorial; aquí se apaga esa marca
-- (fight.tutorial = false, guardando fight.jester) para que no salga dos veces.
local Gd = require("ui.guide")
local V = require("ui.cardview")
local F = require("logic.fight")
local C = require("data.cards")

local Tutor = {}

local st = {scene = nil, t = 0}
local function Combat() return require("scenes.combat") end

-- Rectángulo de un botón de la escena por su id (los que dibujó en el último fotograma), o la unión de los que empiezan por un prefijo
local function hitRect(app, id, prefix)
    local x0, y0, x1, y1
    for _, h in ipairs(app.hits or {}) do
        if h.id == id or (prefix and type(h.id) == "string" and h.id:sub(1, #prefix) == prefix) then
            x0, y0 = math.min(x0 or h.x, h.x), math.min(y0 or h.y, h.y)
            x1, y1 = math.max(x1 or h.x + h.w, h.x + h.w), math.max(y1 or h.y + h.h, h.y + h.h)
        end
    end
    if not x0 then return nil end
    return {x = x0, y = y0, w = x1 - x0, h = y1 - y0}
end
Tutor.hitRect = hitRect

-- Lo básico del duelo ---------------------------------------------------------------------------------------------------
-- ctx = {f = fight, view = vista del duelo, busy = bool} (quien llama lo refresca cada fotograma).
-- o.equip: paso del equipo (partida de prueba). o.bot: explica el turno del bot y el instantáneo. o.last: frase final.
function Tutor.basics(ctx, o)
    o = o or {}
    local function R() return Combat().RECTS end
    local function f() return ctx.f end
    local function v() return ctx.view or {} end
    local function myUnits()
        local n = 0
        for l = 1, F.LANES do if f().p.lanes[l] then n = n + 1 end end
        return n
    end
    local function idle() return f().active == "p" and not ctx.busy and not v().reacting end
    local L = {}
    L[#L + 1] = {text = "Hola, soy Milo. Arrastra una criatura a tu fila, cielo.",
        focus = function() return R().table end, at = "top", side = "right",
        wait = function() return myUnits() > 0 or v().placed == true end}
    if o.equip then
        L[#L + 1] = {text = "Ahora el equipo: suéltalo sobre ella y la dejas guapísima.",
            focus = function() return R().table end, at = "top", side = "right",
            wait = function()
                for l = 1, F.LANES do local u = f().p.lanes[l]; if u and u.equips and #u.equips > 0 then return true end end
                return false
            end}
    end
    L[#L + 1] = {text = "Tu baza de póker: pulsa «Usar baza».",
        focus = function() return R().panel end, arrow = "right", side = "left", at = {150, 150, scale = .8}, bw = 440,
        wait = function() return f().p.poker.used end}
    L[#L + 1] = {text = "Y «Terminar turno»: tus criaturas atacan solas.",
        focus = function() return R().endTurn end, arrow = true, side = "left", at = {150, 150, scale = .8}, bw = 440,
        wait = function() return f().active ~= "p" or f().outcome ~= nil end}
    if o.bot then
        L[#L + 1] = {text = "Turno del bot. Tú, mírame a mí.", side = "left", at = {150, 150, scale = .8}, bw = 420,
            wait = function() return v().reacting or idle() or f().outcome ~= nil end}
        L[#L + 1] = {text = "Un instantáneo: arrástralo a su retrato antes de que ataque.",
            focus = function() return R().table end, at = "top", side = "right",
            wait = function() return not v().reacting and (idle() or f().outcome ~= nil) end}
    else
        L[#L + 1] = {text = "Muy bien, estrella. Ahora juega el rival.", side = "left", at = {150, 150, scale = .8}, bw = 420,
            wait = function() return idle() or f().outcome ~= nil end}
    end
    if o.last then L[#L + 1] = {text = o.last} end
    return L
end

-- Datos del duelo de ahora: fight, vista y si es la partida de prueba (nil fuera de «combat»)
local function combatNow(app)
    if app.sceneName ~= "combat" then return nil end
    local Cb = Combat()
    local ok, view = pcall(Cb._view)
    if not ok or not view then return nil end
    local f
    if view.practice then f = view.practice.run and view.practice.run.fight
    else f = app.data.run and app.data.run.fight end
    if not f or not f.p then return nil end
    return f, view, view.practice ~= nil
end

local ctx = {}

-- Primer duelo de la expedición (el del tutorial): lo básico, una sola vez
local function offlineBasics(app, f, view, busy)
    if f.tutorial then f.jester = f.jester or {}; f.tutorial = false end   -- apaga el viejo tutorial() del duelo
    local j = f.jester
    if not j or j.done then return end
    if app.data.options and app.data.options.tip_practice then j.done = true; return end   -- ya hizo el tutorial básico
    if app.guide or app.modal or busy or f.outcome or f.active ~= "p" or f.p.turns < 1 or j.started then return end
    j.started = true
    local function finish() j.done = true end
    Gd.say(app, Tutor.basics(ctx), {side = "right", done = finish, skip = finish})
end

-- Carta de la mano por su tipo (para señalarla): rectángulo aproximado de donde está en la mano
local function handCardRect(f, pred)
    local n = #f.p.hand
    local spacing = n == 1 and 0 or math.min(112, 470 / math.max(1, n - 1))
    local cw = 128
    local ch = cw * V.TH / V.TW
    for i, inst in ipairs(f.p.hand) do
        local c = C.byId[inst.id]
        if c and pred(c, inst) then
            local k = n == 1 and 0 or (i - 1) / (n - 1) * 2 - 1
            local x = 577 - spacing * (n - 1) / 2 + (i - 1) * spacing
            local y = 598 + k * k * 14
            local ry = math.min(y - ch / 2, 720 - ch - 4)
            return {x = x - cw / 2, y = ry, w = cw, h = ch}
        end
    end
    return nil
end

local function combatTips(app, f, view, practice, busy)
    if app.guide or app.modal or app.trans or f.outcome then return end
    if practice and not ctx.practiceDone then return end
    if not practice and f.jester and not f.jester.done then return end
    local R = Combat().RECTS
    -- instantáneo: cuando por fin puedes lanzarlo en el turno rival
    if view.reacting and F.hasInstant(f, f.p) then
        if Gd.tip(app, "instantaneo", {text = "Instantáneo: se lanza en el turno rival, antes de que ataquen.",
            focus = function() return R.table end, tap = "swallow", at = "top", side = "right"}) then return end
    end
    if busy or f.active ~= "p" or view.reacting then return end
    local function hand(typ)
        return function(c) return c.type == typ end
    end
    local function tipCard(id, typ, text)
        if Gd.tipSeen(app, id) then return false end
        local r = handCardRect(f, hand(typ))
        if not r then return false end
        return Gd.tip(app, id, {text = text, focus = function()
            return handCardRect(f, hand(typ)) or R.hand end, arrow = "up", tap = true, at = "top", side = "right"})
    end
    if tipCard("refuerzo", "reinforce", "Refuerzo: va detrás de una criatura tuya y le cubre las espaldas.") then return end
    if tipCard("equipo", "equip", "Equipo: suéltalo sobre una criatura y la deja estupenda.") then return end
    if tipCard("artefacto", "artifact", "Artefacto: se queda contigo y hace su magia solo.") then return end
    -- cambios de póker: a partir del segundo turno, con la baza sin usar
    if f.p.turns >= 2 and not f.p.poker.used and (f.p.poker.swapsLeft or 0) > 0 then
        Gd.tip(app, "cambios", {text = "Cambios: marca cartas de póker y cámbialas por una jugada mejor.",
            focus = function() return R.panel end, arrow = "right", tap = true, side = "left", at = {150, 150, scale = .8}})
    end
end

-- Consejos por escena (primera vez que entras). Jester solo habla cuando la escena lleva un rato quieta.
local SCENE_TIPS = {
    friends = {id = "amigos", text = "Tus amigos, a un Mayús derecho de distancia en cualquier pantalla.",
        focus = function(app) return hitRect(app, nil, "fr_t") end, tap = "swallow"},
    profile = {id = "trueque", text = "Desde aquí le propones un trueque: cartas, foils y oro.",
        focus = function(app) return hitRect(app, "pf_trade") end, tap = true},
    trade = {id = "trueque_editor", text = "Toca cartas suyas para pedirlas y tuyas para ofrecerlas.",
        focus = function(app) return hitRect(app, nil, "tq_s_") end, tap = "swallow"},
    trades = {id = "trueque_bandeja", text = "Aquí te llegan las ofertas: aceptas, rechazas o contraofertas.",
        focus = function(app) return hitRect(app, nil, "tqs_tab_") end, tap = "swallow"},
    online_shop = {id = "tienda", text = "Marcos, dorsos, foils y mazos: lo bonito está aquí.",
        focus = function(app) return hitRect(app, nil, "tab_") end, tap = "swallow"},
    online_inventory = {id = "inventario", text = "Lo que compres se equipa aquí. A presumir.",
        focus = function(app) return hitRect(app, "inv_shop") end, tap = "swallow"},
    -- modos por equipos: sin botón que señalar (solo se oscurece la mesa)
    coop_game = {id = "cooperativo", text = "Cooperativo: jugáis juntos contra el mismo rival.", tap = "swallow", free = true},
    relay = {id = "relevos", text = "Relevos: la mesa va rotando entre el equipo. Juega cuando te toque.", tap = "swallow", free = true},
    ffa = {id = "todos", text = "Todos contra todos: toca una ficha de arriba para elegir a quién atacas.", tap = "swallow", free = true},
}
Tutor.SCENE_TIPS = SCENE_TIPS

function Tutor.update(app, dt)
    if not app or not app.data then return end
    if app.sceneName ~= st.scene then st.scene = app.sceneName; st.t = 0 end
    st.t = st.t + (dt or 0)
    -- primer arranque del juego normal: Jester pregunta por el tutorial básico (tras la pregunta de la mano)
    if app.mode ~= "online" and app.sceneName == "menu" and not app.data.tutAsked and ((app.data.runs or 0) == 0 or app.data.miloRedo)
        and app.data.cursorAsked and st.t > .4 and require("ui.milo").seen(app) and not app.guide and not app.modal and not app.trans
        and not app.cursorAsking and not app.introPending then
        app.data.tutAsked = true
        app.data.miloRedo = nil
        pcall(function() app:save() end)
        require("ui.practice").askWithJester(app, {})
        return
    end
    -- duelo
    local f, view, practice = combatNow(app)
    if f then
        local Cb = Combat()
        local busy = Cb._busy()
        ctx.f, ctx.view, ctx.busy = f, view, busy
        if not practice then offlineBasics(app, f, view, busy) end
        combatTips(app, f, view, practice, busy)
        return
    end
    -- escenas online: solo con sesión iniciada en Vesperal Online
    local tip = SCENE_TIPS[app.sceneName]
    if tip and app.mode == "online" and st.t > .9 and not app.guide and not app.modal and not app.trans
        and not Gd.tipSeen(app, tip.id) then
        local fr = tip.focus and tip.focus(app) or nil
        if not tip.free and not fr then return end    -- su botón aún no se ha dibujado: espera
        Gd.tip(app, tip.id, {text = tip.text, focus = fr and function() return tip.focus(app) end or nil,
            arrow = fr and true or nil, tap = tip.tap, side = "right"})
    end
end

-- La partida de prueba avisa cuando ha terminado su guion (para soltar los consejos de «primera vez»)
function Tutor.practiceDone() ctx.practiceDone = true end
function Tutor.practiceReset() ctx.practiceDone = false end

return Tutor
