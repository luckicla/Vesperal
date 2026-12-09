-- Partida de prueba: un duelo LOCAL contra un bot (el motor del juego, logic/fight.lua, y la pantalla de duelo de
-- siempre, scenes/combat.lua), sin servidor, sin puntuación y sin oro. La expedición guardada (app.data.run) no se toca:
-- el duelo lleva su propio `run`.
--   * Mano y mazo preparados para que salgan todos los tipos de carta: criaturas con Prisa, Vuelo, Acecho y Égida, una que
--     aturde, hechizo, instantáneo, artefacto, equipo y refuerzo; y tu baza de póker.
--   * El bufón (ui/guide.lua) lo explica sobre la marcha, muy corto: cada paso señala lo que hay que tocar y ESPERA a que
--     lo hagas (o «Siguiente»); «Saltar» lo calla y sigues jugando. Esc > «Salir de la prueba» sale cuando quieras.
--   * Al acabar (o al salir) vuelves al menú (online), sin la pantalla de derrota ni su música.
-- La abre el tutorial del menú online (online/tutorial.lua) y Ayuda > «Partida de prueba» (scenes/help.lua).
local C = require("data.cards")
local P = require("data.poker")
local K = require("data.content")
local F = require("logic.fight")
local Gd = require("ui.guide")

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

local R = function() return require("scenes.combat").RECTS end

-- Guion del bufón. `ctx` = {f, view} (la pantalla lo actualiza en cada fotograma)
local function script(ctx)
    local function f() return ctx.f end
    local function v() return ctx.view or {} end
    local function myUnits()
        local n = 0
        for l = 1, F.LANES do if f().p.lanes[l] then n = n + 1 end end
        return n
    end
    local undos0
    local function myTurnIdle() return f().active == "p" and not ctx.busy and not v().reacting end
    return {
        {text = "¡Partida de prueba! Un duelo contra un bot que no cuenta para nada. Te explico lo justo; pulsa «Saltar» cuando quieras."},
        {text = "Cada carta cuesta maná: la gema morada de su esquina. Tu maná está aquí y sube cada turno.", focus = function() return R().mana end, arrow = true},
        {text = "Arrastra el Fósforo hasta uno de tus carriles (la fila de abajo de la mesa). Tiene Prisa: ataca este mismo turno.",
         focus = function() return R().table end, wait = function() return myUnits() > 0 end, next = true, at = "top", side = "right"},
        {text = "¿Te has equivocado? Doble clic sobre la carta que acabas de poner: vuelve a tu mano y recuperas el maná (mientras no pase nada más). Pruébalo.",
         focus = function() return R().row end, arrow = true, onShow = function() undos0 = v().undos or 0 end,
         wait = function() return (v().undos or 0) > (undos0 or 0) end, next = true, at = "top", side = "right"},
        {text = "Vuelve a ponerla y arrástrale encima la Espada flamígera: un equipo, +2 de ataque para ella.",
         focus = function() return R().table end, next = true, at = "top", side = "right",
         wait = function()
             for l = 1, F.LANES do local u = f().p.lanes[l]; if u and u.equips and #u.equips > 0 then return true end end
             return false
         end},
        {text = "Pasa el ratón por cualquier carta y la lees a la izquierda: Vuelo, Acecho (no la pueden elegir), Égida (aguanta un golpe)... Hay hechizos, artefactos y refuerzos.",
         focus = function() return R().hand end, at = "top", side = "right"},
        {text = "Tu baza de póker: la jugada (pareja, trío, color...) multiplica la potencia y el palo decide: llama daño, gota escudo, hoja vida y luna maná. Pulsa «Usar baza».",
         focus = function() return R().panel end, arrow = "right", side = "left", at = {150, 150, scale = .8}, bw = 460,
         wait = function() return f().p.poker.used end, next = true},
        {text = "Guarda 2 de maná y pulsa «Terminar turno»: tus criaturas atacan solas lo que tengan enfrente; con el carril libre, ¡al rival!",
         focus = function() return R().endTurn end, arrow = true, side = "left", at = {150, 150, scale = .8}, bw = 460,
         wait = function() return f().active ~= "p" or f().outcome ~= nil end, next = true},
        {text = "Ahora juega el bot. Atento...", side = "left", at = {150, 150, scale = .8}, bw = 420,
         wait = function() return v().reacting or myTurnIdle() or f().outcome ~= nil end},
        {text = "¡Tu Rayo súbito es un instantáneo! En el turno rival se lanza antes de que ataquen: arrástralo a una criatura o a su retrato. O pulsa «No responder».",
         focus = function() return R().table end, at = "top", side = "right",
         wait = function() return not v().reacting and (myTurnIdle() or f().outcome ~= nil) end},
        {text = "Escudo: absorbe el daño antes que tu vida y se va al empezar tu turno. Aturdida: esa criatura se salta su próximo ataque. La Medusa abisal aturde a la que tenga delante.",
         focus = function() return R().table end, at = "top", side = "right"},
        {text = "¡Ya sabes jugar! Acaba con el bot o sal cuando quieras (Esc). Te espero en el menú."},
    }
end

-- Empieza la partida de prueba. opts.back = escena a la que volver (por defecto, el menú)
function M.start(app, opts)
    opts = opts or {}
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
        if outcome == "win" then app:notify("¡Prueba superada! Ya puedes jugar contra gente de verdad.") end
    end
    function practice.update(a, f, view, busy)
        ctx.f, ctx.view, ctx.busy = f, view, busy
        if not started and f.active == "p" and f.p.turns >= 1 and not busy and not a.modal then
            started = true
            ctx.lines = script(ctx)
            Gd.say(a, ctx.lines, {side = "right", skip = function() end})
        end
    end
    M.current = practice
    app:go("combat", {practice = practice})
    return practice
end

return M
