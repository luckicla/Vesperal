-- Tutorial básico = partida de práctica, igual en el juego normal y en Vesperal Online (la baraja fija M.HAND/M.DECK está
-- SOLO aquí, y solo con cartas de siempre). Pr.ask(app, {onNo}) es la pregunta de Jester; Pr.start(app) el duelo.
-- Partida de prueba: un duelo LOCAL contra un bot (el motor del juego, logic/fight.lua, y la pantalla de duelo de
-- siempre, scenes/combat.lua), sin servidor, sin puntuación y sin oro. La expedición guardada (app.data.run) no se toca:
-- el duelo lleva su propio `run`.
--   * Mano y mazo preparados para que salgan todos los tipos de carta: criaturas con Prisa, Vuelo, Acecho y Égida, una que
--     aturde, hechizo, instantáneo, artefacto, equipo y refuerzo; y tu baza de póker.
--   * Jester (ui/guide.lua) lo explica sobre la marcha, una línea por paso: señala lo que hay que tocar y ESPERA a que
--     lo hagas; «Saltar» lo calla y sigues jugando. Lo demás (refuerzos, cambios de póker...) lo cuenta ui/tutor.lua cuando
--     aparece. Esc > «Salir de la prueba» sale cuando quieras.
--   * Al acabar (o al salir) vuelves al menú (online), sin la pantalla de derrota ni su música.
-- La abre el tutorial del menú online (online/tutorial.lua) y Ayuda > «Partida de prueba» (scenes/help.lua).
local C = require("data.cards")
local P = require("data.poker")
local K = require("data.content")
local F = require("logic.fight")
local Gd = require("ui.guide")
local Tutor = require("ui.tutor")

local M = {}

-- Mano inicial (en este orden) y mazo (se roba desde el final: la última de la lista sale la primera)
M.HAND = {"s1_1", "s1_18", "s1_22", "s2_2", "s1_16", "s1_5", "s2_31"}
M.DECK = {"s3_4", "s2_5", "s1_1", "s2_11", "s4_31", "s3_2", "s1_25", "s1_3", "s2_4"}
M.FOE_DECK = {"s3_1", "s1_1", "s2_1", "s3_2", "s1_1", "s3_1", "s2_1", "s1_2", "s3_2", "s1_1"}
M.FOE_HP = 16

local function foeDef()
    local ids = {}
    for id, e in pairs(K.enemyById) do
        if (e.act or 1) == 1 and e.kind == "duel" and not e.mod then ids[#ids + 1] = id end
    end
    table.sort(ids)
    local base = K.enemyById[ids[1]] or {}
    return {id = base.id or "practice", act = 1, kind = "duel", name = base.name, hp = M.FOE_HP, deck = M.FOE_DECK, rule = {}}
end

-- Duelo de prueba ya montado: {deck, cards, hp, relics, poker, fight}
function M.newRun()
    local pdeck = P.deckById.clasica
    local poker = pdeck.build()
    for i, c in ipairs(poker) do c.pid = i end
    local run = {deck = "starter", pokerDeck = "clasica", cards = {}, hp = 30, max = 30, relics = {}, poker = poker,
        mode = "practice", fightKind = "duel", gold = 0}
    for _, id in ipairs(M.DECK) do run.cards[#run.cards + 1] = {id = id, up = false} end
    local f = F.new(run, foeDef(), "Aprendiz")
    -- mano y mazo del guion (los uid siguen siendo únicos)
    local function inst(id) f.uid = f.uid + 1; return {uid = f.uid, id = id, up = false} end
    f.p.hand, f.p.deck, f.p.discard = {}, {}, {}
    for _, id in ipairs(M.HAND) do f.p.hand[#f.p.hand + 1] = inst(id) end
    for _, id in ipairs(M.DECK) do f.p.deck[#f.p.deck + 1] = inst(id) end
    -- más maná para enseñar varias cartas en el primer turno (5, luego 6...)
    f.p.mods.startCap = 3
    run.fight = f
    return run
end

-- Guion de Jester: lo básico (online/../ui/tutor.lua, Tutor.basics) con el equipo y el instantáneo de esta mano preparada.
-- `ctx` = {f, view, busy} (la pantalla lo actualiza en cada fotograma)
local function script(ctx)
    return Tutor.basics(ctx, {equip = true, bot = true, last = "Listo, estrella. Sigue con el bot o sal con Esc."})
end

-- Empieza la partida de prueba. opts.back = escena a la que volver (por defecto, el menú)
function M.start(app, opts)
    opts = opts or {}
    app.data.options = app.data.options or {}
    app.data.options.tip_practice = true      -- ya hecho: el primer duelo de la expedición no repite lo básico
    app.guide = nil
    app.defeatAt = nil
    local run = M.newRun()
    local ctx = {}
    local started = false
    local done = false
    local practice = {run = run}
    function practice.finish(outcome)
        if done then return end
        done = true
        app.guide = nil
        app.defeatAt = nil            -- nunca deja puesta la derrota (música de muerte) al volver al menú
        app:go(opts.back or "menu")
        if outcome == "win" then
            app:notify(app.mode == "online" and "¡Prueba superada! Ya puedes jugar contra gente de verdad."
                or "Tutorial superado. No ha estado mal... para ser tú.")
        end
    end
    function practice.update(a, f, view, busy)
        ctx.f, ctx.view, ctx.busy = f, view, busy
        if not started and f.active == "p" and f.p.turns >= 1 and not busy and not a.modal then
            started = true
            ctx.lines = script(ctx)
            Tutor.practiceReset()
            Gd.say(a, ctx.lines, {side = "right", skip = Tutor.practiceDone, done = Tutor.practiceDone})
        end
    end
    M.current = practice
    app:go("combat", {practice = practice})
    return practice
end

-- La pregunta de Jester: ¿tutorial básico? (primer arranque y Vesperal Online). onNo se llama al decir que no.
function M.ask(app, opts)
    opts = opts or {}
    local VW = require("ui.ventana")
    local T = require("ui.theme")
    local function close() app.modal = nil end
    local function no()
        close()
        app:notify("Si te lo piensas mejor, estoy en Ayuda. No te hagas el duro.")
        if opts.onNo then opts.onNo() end
    end
    app.modal = {
        outside = no,
        draw = function()
            VW.dim(app, .72)
            local w, h = 560, 250
            local x0, y0 = T.W / 2 - w / 2, T.H / 2 - h / 2
            VW.begin(app, x0, y0, w, h)
            T.text("¿Tutorial básico?", x0, y0 + 24, "display", 32, T.gold, w, "center")
            T.text("Un duelo contra un bot, sin puntos ni oro. Dos minutos conmigo, no te vas a arrepentir.",
                x0 + 40, y0 + 76, "body", 18, T.paper, w - 80, "center")
            VW.button(app, "tut_np", "Ahora no", x0 + 40, y0 + h - 76, 220, 50, no, {style = "ghost", size = 17})
            VW.button(app, "tut_yes", "¡Vamos!", x0 + w - 260, y0 + h - 76, 220, 50, function()
                close()
                M.start(app, {back = "menu"})
            end, {style = "gold", size = 20, pulse = true})
        end,
    }
end

-- Jester pregunta con una frase y luego sale la ventana
function M.askWithJester(app, opts)
    Gd.say(app, {"Eh, tú. ¿Tutorial básico? No es que me importe... bueno, un poquito."},
        {side = "right", done = function() M.ask(app, opts) end, skip = function() M.ask(app, opts) end})
end

return M
