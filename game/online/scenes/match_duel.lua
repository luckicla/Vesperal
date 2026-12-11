-- Partida online 1 contra 1 (duelo y clasificatoria; mejor de 1, 3 o 5).
--
-- Reutiliza el combate del juego (scenes/combat.lua) tal cual: el mismo dibujado, las mismas animaciones y la misma
-- interacción. La diferencia es de dónde sale el estado: el SERVIDOR manda (online/match_client.lua), esta escena
-- reconstruye el tablero con lo que el servidor cuenta y le envía las acciones del jugador.
--
--   * Los eventos del servidor traen una foto del tablero público (`s`) y pausas (`wait`): se reproducen en orden
--     dentro de la corrutina del combate, con el mismo ritmo y los mismos efectos que en una expedición.
--   * Lo privado (tu mano y tu mano de póker) llega solo a ti como eventos `priv`. La mano del rival son cartas boca abajo.
--   * Siempre eres el lado «p» (abajo): si en el servidor eres «e», se da la vuelta a todo al recibirlo y al enviarlo.
--   * Tras reproducir todo se compara con la vista autoritativa del servidor (reconcilia): el cliente nunca decide nada.
--
-- Abrir:  app:go("match_duel", {match_id = ..., room_id = ..., mode = "duel" | "ranked", back = "menu"})
--   (también como escena «duel», el nombre que busca el registro de modos). Sin match_id se busca la partida activa.
local T = require("ui.theme")
local VW = require("ui.ventana")
local W = require("online.waitscreen")
local B = require("ui.backdrop")
local K = require("data.content")
local F = require("logic.fight")
local Combat = require("scenes.combat")
local MC = require("online.match_client")
local MU = require("online.match_ui")
local PV = require("online.profileview")
local UI = require("online.ui")
local Api = require("online.api")
local Auth = require("online.auth")
local Presence = require("online.presence")
local Lang = require("idioma")
local I = require("online.i18n")
local VS = require("online.versus")

local S = {}

local f = {}            -- estado del duelo para el combate: la tabla es siempre la misma (el combate la guarda)
local st = nil          -- estado de la escena (se rehace en cada enter)

local SPEED_FAST = .55

-- ---------------------------------------------------------------------------------------------
-- Utilidades
-- ---------------------------------------------------------------------------------------------
local function sp(app) return app.data.options.speed == "Rápida" and SPEED_FAST or 1 end

-- Lado local <-> lado del servidor (es el mismo cambio en los dos sentidos).
local function fl(k)
    if st and st.you == "e" then return k == "p" and "e" or (k == "e" and "p" or k) end
    return k
end

local function blankSide(key)
    return {key = key, hp = 0, max = 1, shield = 0, mana = 0, cap = 0, turns = 0,
        deck = {}, hand = {}, discard = {}, lanes = {}, artifacts = {}, deckN = 0, discN = 0,
        poker = {deck = {}, hand = {}, discard = {}, swapsLeft = 0, used = false, bonus = 0, played = 0, streak = 0},
        mods = F.playerMods({deck = "none", relics = {}}), rule = {}, spellsThisTurn = 0, rs = {}}
end

local function applyPriv(d)
    st.priv = d
    local p = f.p
    p.hand = d.hand or {}
    p.poker.hand = d.phand or {}
    p.poker.canRevert = d.revert and true or false
    p.poker.prevHand = d.revert and {} or nil
    p.poker.nextMult = d.nmult
    -- carta que se puede devolver a la mano (deshacer): {uid, kind, lane}; la valida el servidor al pedirlo
    p.undoInfo = type(d.undo) == "table" and d.undo or nil
end

local function resetFight()
    for k in pairs(f) do f[k] = nil end
    f.uid, f.round, f.active, f.enemyId, f.outcome, f.first, f.difficulty = 0, 1, "p", "pvp", nil, "p", "Normal"
    f.p, f.e = blankSide("p"), blankSide("e")
    if st.priv then applyPriv(st.priv) end
    local cv = st.cv
    if cv then
        cv.vis, cv.ghosts, cv.burns = {}, {}, nil
        cv.pokerShow, cv.showcase, cv.combo, cv.outcomeAt = nil, nil, nil, nil
        cv.swapSel, cv.sel, cv.drag, cv.press = {}, nil, nil, nil
        cv.lag = {p = 0, e = 0}
        cv.pending = nil
    end
    -- jugadas predichas: un duelo nuevo empieza sin nada pendiente de casar
    st.preds, st.undoStack = {}, {}
    st.countsKnown, st.uidKnown = false, false
end

local function setFoeHand(n)
    local h = f.e.hand
    local cap = F.handMax and 999 or F.HAND   -- con mano máxima variable el servidor ya manda la cuenta buena
    n = math.max(0, math.min(cap, n or 0))
    while #h > n do h[#h] = nil end
    while #h < n do h[#h + 1] = {uid = -(#h + 1), id = "back", up = false, hidden = true} end
end

-- ---------------------------------------------------------------------------------------------
-- Fotos del tablero (eventos) y vista autoritativa
-- ---------------------------------------------------------------------------------------------
local function applySideSnap(key, d)
    local side = f[key]
    for _, k in ipairs({"hp", "max", "shield", "mana", "cap", "turns"}) do
        if d[k] ~= nil then side[k] = d[k] end
    end
    if d.deck ~= nil then side.deckN = d.deck end
    if d.disc ~= nil then side.discN = d.disc end
    local p = side.poker
    if d.pused ~= nil then p.used = d.pused end
    if d.swaps ~= nil then p.swapsLeft = d.swaps end
    if d.pbonus ~= nil then p.bonus = d.pbonus end
    if d.pplayed ~= nil then p.played = d.pplayed end
    if d.streak ~= nil then p.streak = d.streak end
    if d.hand ~= nil and key == "e" then setFoeHand(d.hand) end
    if d.lanes then
        for k, u in pairs(d.lanes) do
            local l = tonumber(k)
            if l then side.lanes[l] = (type(u) == "table") and u or nil end
        end
    end
    if d.arts then side.artifacts = d.arts end
end

-- s: foto YA orientada (orientSnap): {g = {round, active}, p = {...tu lado...}, e = {...el rival...}}
local function applySnap(s)
    if type(s) ~= "table" then return end
    if s.g then
        if s.g.round ~= nil then f.round = s.g.round end
        if s.g.active ~= nil then f.active = s.g.active end
    end
    if s.p then applySideSnap("p", s.p) end
    if s.e then applySideSnap("e", s.e) end
end

local function applyView(v)
    if type(v) ~= "table" or type(v.sides) ~= "table" then return end
    st.you = v.you or st.you
    for _, k in ipairs({"p", "e"}) do
        local sv = v.sides[fl(k)]
        if sv then
            local side = f[k]
            side.hp, side.max, side.shield = sv.hp or 0, math.max(1, sv.max or 1), sv.shield or 0
            side.mana, side.cap, side.turns = sv.mana or 0, sv.cap or 0, sv.turns or 0
            side.lanes = MC.lanes(sv.lanes)
            side.artifacts = sv.artifacts or {}
            side.rule = sv.rule or {}
            if type(sv.mods) == "table" then
                local m = F.playerMods({deck = "none", relics = {}})
                for mk, mv in pairs(sv.mods) do m[mk] = mv end
                side.mods = m
            end
            side.deckN, side.discN = sv.deckCount or 0, sv.discardCount or 0
            -- contadores del motor que no se ven en la mesa (servidor nuevo): para predecir las jugadas igual que él
            local sim = sv.sim
            if type(sim) == "table" then
                side.playsThisTurn, side.spellsThisTurn = tonumber(sim.plays) or 0, tonumber(sim.spells) or 0
                side.capBonus = tonumber(sim.capBonus) or 0
                -- cartas nuevas: mano máxima extra (Cangrejo cargado), descuento del próximo Equipo (Escudero forjado) y
                -- muertes del duelo (Colosos que se abaratan por muertes)
                side.handBonus = tonumber(sim.handBonus) or 0
                side.equipDiscount = tonumber(sim.equipDiscount) or nil
                if sim.deaths ~= nil then f.deaths = tonumber(sim.deaths) or 0 end
                if type(sim.rs) == "table" then side.rs = sim.rs end
                st.countsKnown = true
            end
            local pk = sv.poker or {}
            side.poker.used = pk.used and true or false
            side.poker.swapsLeft, side.poker.bonus = pk.swapsLeft or 0, pk.bonus or 0
            side.poker.played, side.poker.streak = pk.played or 0, pk.streak or 0
            if k == "p" then
                side.hand, side.deck, side.discard = sv.hand or {}, sv.deck or {}, sv.discard or {}
                side.poker.hand = pk.hand or {}
                side.poker.canRevert = pk.canRevert and true or false
                side.poker.prevHand = pk.canRevert and {} or nil
                side.poker.nextMult = pk.nextMult
                side.undoInfo = type(sv.undo) == "table" and sv.undo or nil
                st.priv = {hand = side.hand, phand = side.poker.hand, revert = pk.canRevert, nmult = pk.nextMult, undo = sv.undo}
            else
                setFoeHand(sv.handCount or 0)
            end
        end
    end
    f.round = v.round or f.round
    if tonumber(v.uid) then f.uid, st.uidKnown = tonumber(v.uid), true end
    f.active = fl(v.active or "p")
    f.first = fl(v.first or "p")
    local oc = v.outcome
    if oc and st.you == "e" then oc = oc == "win" and "lose" or "win" end
    f.outcome = oc
    local sr = v.series
    if sr then
        st.series = {best_of = sr.best_of or 1, game = sr.game or 1,
            wins = {p = (sr.wins or {})[fl("p")] or 0, e = (sr.wins or {})[fl("e")] or 0}}
    end
    -- ventana de instantáneos
    local cv = st.cv
    local reacting = st.mc:reacting()
    if v.react then
        st.react = {side = fl(v.react.side)}
    else
        st.react = nil
    end
    if cv then
        if reacting and not cv.reacting then
            cv.msg = {text = "Turno rival: puedes lanzar un instantáneo antes de que ataquen.", t = st.app.t}
        end
        cv.reacting = reacting
        cv.reactQueue = nil
        if reacting == false and cv.sel and f.active ~= "p" then cv.sel = nil end
        if cv.lag.p > f.p.max then cv.lag.p = f.p.hp end
        if cv.lag.e > f.e.max then cv.lag.e = f.e.hp end
    end
end

-- ---------------------------------------------------------------------------------------------
-- Eventos del servidor: orientación
-- ---------------------------------------------------------------------------------------------
local SIDE_KEYS = {side = true, hero = true, hand = true, poker = true, winner = true, first = true, second = true, ender = true}
local function flipVal(v) return v == "p" and "e" or (v == "e" and "p" or v) end

local function flipRef(t)
    if type(t) ~= "table" then return end
    for k, v in pairs(t) do
        if SIDE_KEYS[k] and type(v) == "string" then t[k] = flipVal(v) end
    end
end

-- Da la vuelta (si eres «e») a los lados de un evento, en el sitio.
local function orientEvent(kind, d)
    if st.you ~= "e" then return end
    for k, v in pairs(d) do
        if SIDE_KEYS[k] and type(v) == "string" then d[k] = flipVal(v)
        elseif k == "to" or k == "from" then flipRef(v)
        elseif k == "wins" and type(v) == "table" then d[k] = {p = v.e or 0, e = v.p or 0}
        elseif k == "result" and kind == "outcome" and type(v) == "string" then d[k] = v == "win" and "lose" or "win" end
    end
end

local function orientSnap(s)
    if not s or st.you ~= "e" then return s end
    local o = {p = s.e, e = s.p}
    if s.g then o.g = {round = s.g.round, active = s.g.active and flipVal(s.g.active)} end
    return o
end

-- Acción local -> acción del servidor (los lados de los objetivos se dan la vuelta si eres «e»).
local function orientTarget(t)
    if not t then return nil end
    local o = {}
    for k, v in pairs(t) do o[k] = v end
    if st.you == "e" then flipRef(o) end
    return o
end

-- ---------------------------------------------------------------------------------------------
-- Superposiciones (inicio de duelo, fin de duelo, fin de serie)
-- ---------------------------------------------------------------------------------------------
local function setOverlay(kind, dur, data)
    local ov = data or {}
    ov.kind, ov.t0, ov.dur = kind, st.app.t, dur
    st.overlay = ov
end

local function wait(t) if not st.fast then Combat._env.wait(t) end end

local function banner(title, sub, col, secs)
    local X = require("ui.fx")
    local cv = st.cv
    X.banner(cv.fx, title, sub, col, secs)
end

local function scoreLine()
    local sr = st.series or {best_of = 1, game = 1, wins = {p = 0, e = 0}}
    return sr.wins.p, sr.wins.e
end

-- ---------------------------------------------------------------------------------------------
-- Reproducción de eventos
-- ---------------------------------------------------------------------------------------------
-- Eventos que el combate no conoce (los pone el servidor para la serie y la ventana de instantáneos).
local function serverEvent(kind, d)
    local app, cv = st.app, st.cv
    local k = sp(app)
    if kind == "match_start" then
        st.series = st.series or {best_of = d.best_of or 1, game = 1, wins = {p = 0, e = 0}}
        st.series.best_of = d.best_of or st.series.best_of
        return true
    elseif kind == "game_start" then
        st.series = st.series or {best_of = 1, game = 1, wins = {p = 0, e = 0}}
        st.series.game = d.game or st.series.game
        st.ready = true
        st.meFirst = d.first == "p"
        setOverlay("start", 1.9 * k + .3, {game = st.series.game, meFirst = st.meFirst})
        app:play("chord")
        wait(1.9)
        return true
    elseif kind == "game_end" then
        if d.wins then st.series.wins = {p = d.wins.p or 0, e = d.wins.e or 0} end
        local win = d.winner == "p"
        local last = st.series and (st.series.wins.p >= math.floor((st.series.best_of + 1) / 2) or st.series.wins.e >= math.floor((st.series.best_of + 1) / 2))
        if d.reason == "surrender" then last = true end
        setOverlay("end", (last and (st.args.embedded and 1.5 or 2.6) or 2.4) * k + .3, {win = win, reason = d.reason, last = last})
        if last and not st.args.embedded then
            -- final de la serie: el mismo gran título y los mismos efectos que el duelo sin conexión (ui/endtitle.lua). Si el evento
            -- «outcome» ya los disparó en el combate, no se repiten (silent).
            local oa = cv and cv.outcomeAt
            st.overlay.es = require("ui.endtitle").new(app, {win = win, sub = MU.reasonText(d.reason), fx = cv and cv.fx,
                silent = oa ~= nil and app.t - oa < 6, dur = st.overlay.dur})
            st.endPlayed = true
        elseif win then app:play("win")
        elseif last then require("ui.fx").defeat(app, nil) end   -- (relevos) perder la serie: rojo y música de muerte
        wait(last and (st.args.embedded and 1.5 or 2.6) or 2.4)
        return true
    elseif kind == "match_end" then
        st.matchEnded = true
        return true
    elseif kind == "react_start" then
        if d.side == "p" then
            cv.reacting = true
            cv.reactQueue = nil
            cv.msg = {text = "Turno rival: puedes lanzar un instantáneo antes de que ataquen.", t = app.t}
            st.react = {side = "p"}
            app:play("chord")
        else
            st.react = {side = "e"}
        end
        return true
    elseif kind == "react_end" then
        cv.reacting = false
        cv.reactQueue = nil
        cv.sel = nil
        st.react = nil
        return true
    elseif kind == "timeout" then
        local mine = d.side == "p"
        if mine then
            banner("Tiempo agotado", "Pierdes el turno", {.95, .35, .30}, 1.1 * k + .2)
        else
            banner("Tiempo agotado", "El rival pierde su turno", T.gold, 1.1 * k + .2)
        end
        app:play("error")
        wait(1.1)
        return true
    end
    return false
end

-- Adapta eventos del combate para el rival (la mano del rival no se ve) y los que dependen del jugador.
local function pre(kind, d)
    local app, cv = st.app, st.cv
    if kind == "draw" and d.side == "e" then
        local n = #f.e.hand
        cv.vis[-n] = nil
        local v = cv.vis[-n] or {x = 900, y = -40, s = .2, r = 0, a = 1, flash = 0}
        cv.vis[-n] = v
        app:play("draw")
        return true
    elseif kind == "hand_swap" and d.hidden then
        app:play("flip")
        return true
    elseif kind == "poker_play" and d.side == "e" then
        f.e.poker.hand = d.cards or {}
        return false
    elseif kind == "outcome" then
        f.outcome = d.result
        return false
    elseif kind == "idle_baza" and d.side == "e" then
        banner("Baza sin usar del rival", "Tu próxima baza gana +" .. tostring(d.n or 2) .. " de potencia", T.green, 1.0)
        app:play("ding")
        return true
    end
    return false
end

-- ---------------------------------------------------------------------------------------------
-- Jugadas predichas (juego optimista)
-- ---------------------------------------------------------------------------------------------
-- Al jugar, la escena no espera al servidor: ejecuta la MISMA regla (logic/fight.lua) sobre su copia del tablero y la anima
-- al momento, y la acción sale a la vez. Solo se predice lo que no depende de nada oculto: primero se ensaya sobre una
-- copia sin animar (dryRun) y, si la jugada roba, baraja, tira dados, toca la mano del rival o acaba el duelo, no se
-- predice (la carta solo se adelanta hacia su destino: Combat._pending, y el servidor rellena el resultado).
-- Cada predicción guarda la firma de sus eventos (st.preds). Cuando llegan los del servidor se casan uno a uno: si
-- coinciden no se vuelven a animar (ni a aplicar: la vista final, igual, no cambia nada a la vista). Si el servidor
-- rechaza la acción o cuenta otra cosa, se deja de casar, lo que quede en cola se aplica sin animar y se toma la vista del
-- servidor tal cual (la carta vuelve sola a la mano, con un aviso).
S.OPTIMISTIC = true
local UNSAFE = {draw = true, hand_swap = true, reshuffle = true, outcome = true, curse_add = true, glass_break = true,
    poker_new = true, phoenix = true}

local function dcopy(v, depth)
    if type(v) ~= "table" then return v end
    depth = (depth or 0) + 1
    if depth > 24 then return nil end
    local o = {}
    for k, x in pairs(v) do o[k] = dcopy(x, depth) end
    return o
end

-- Firma de un evento (ya orientado: «p» eres tú): tipo, lado, carril, cantidad y carta.
local function sigOf(kind, d)
    local u = (type(d.unit) == "table" and d.unit) or (type(d.inst) == "table" and d.inst) or nil
    return tostring(kind) .. "|" .. tostring(d.side) .. "|" .. tostring(d.lane) .. "|" .. tostring(d.n) .. "|" .. tostring(u and u.uid)
end

-- Ensaya fn(copia) sin animar. Devuelve la lista de firmas si es seguro predecirla; nil si no.
local function dryRun(fn)
    local g = dcopy(f)
    local sigs, unsafe = {}, false
    local cap = {emit = function(kind, d)
        d = d or {}
        if UNSAFE[kind] then unsafe = true end
        sigs[#sigs + 1] = sigOf(kind, d)
    end, wait = function() end}
    local rnd, rng0 = F.random, F.rngCount
    -- azar = no se predice (y no se toca el generador de ninguna partida)
    F.random = function(a, b) unsafe = true; F.rngCount = F.rngCount + 1; if a == nil then return .5 end; return b and a or 1 end
    F.setEnv(cap)
    st.dryEnv = cap
    local ok, res = pcall(fn, g)
    st.dryEnv = nil
    F.random, F.rngCount = rnd, rng0
    F.setEnv(Combat._env)
    if not ok or res == false or unsafe or g.outcome or #sigs == 0 then return nil end
    if #g.e.hand ~= #f.e.hand or #g.p.deck ~= #f.p.deck or #(g.e.deck or {}) ~= #(f.e.deck or {}) then return nil end
    if g.uid ~= f.uid and not st.uidKnown then return nil end      -- crea cartas nuevas y no se sabe su número
    return sigs
end

-- Firma casada: true. Distinta: se abandona la predicción (lo que queda en cola se aplica sin animar).
local function diverge()
    st.preds, st.undoStack = {}, {}
    st.silentN = #st.queue
    st.forceView = true
    st.countsKnown = st.uidKnown       -- (con un servidor viejo los contadores ya no son fiables hasta el próximo turno)
end

local function trackCounts(kind, d)
    local side = d.side and f[d.side]
    if not side then return end
    if kind == "turn" then
        side.playsThisTurn, side.spellsThisTurn = 0, 0
        st.countsKnown = true
    elseif kind == "play" and type(d.inst) == "table" then
        side.playsThisTurn = (side.playsThisTurn or 0) + 1
        local c = require("data.cards").byId[d.inst.id]
        if c and c.type == "spell" then side.spellsThisTurn = (side.spellsThisTurn or 0) + 1 end
    end
end

local function playItem(ev)
    local kind, d = ev.kind, ev.data or {}
    local P = st.preds[1]
    if P and not ev._silent then
        if kind == "priv" or kind == "wait" then return end       -- lo privado llega igual con la vista final
        orientEvent(kind, d)
        if P.sigs[P.i] == sigOf(kind, d) then
            P.i = P.i + 1
            if P.i > #P.sigs then table.remove(st.preds, 1) end
            return
        end
        diverge()
        ev._silent = true
    elseif kind ~= "priv" then
        orientEvent(kind, d)
    end
    if kind == "priv" then
        applyPriv(d)
        return
    end
    if kind == "game_start" then resetFight() end
    applySnap(orientSnap(ev.s))
    st.ready = true
    if kind ~= "wait" then
        -- algo que no venía de una predicción: lo que se pudiera devolver a la mano ya no lo sabe la escena
        st.undoStack = {}
        if not ev._silent then trackCounts(kind, d) end
        if kind == "play" and d.side == "p" and type(d.inst) == "table" then Combat._pending(d.inst.uid, false) end
    end
    if kind == "wait" then
        if not st.fast and not ev._silent and d.t then Combat._env.wait(d.t) end
        return
    end
    if st.fast or ev._silent then
        -- retraso grande (reconexión): solo se actualiza el estado, sin animar
        if kind == "outcome" then f.outcome = d.result end
        if kind == "game_start" or kind == "game_end" or kind == "match_end" then
            local was = st.fast
            st.fast = true          -- (sin pausas)
            serverEvent(kind, d)
            st.fast = was
        end
        return
    end
    if serverEvent(kind, d) then return end
    local ok, err = pcall(Combat._onEvent, kind, d)
    if not ok then st.errors[#st.errors + 1] = tostring(kind) .. ": " .. tostring(err) end
end

local function pump()
    while true do
        local ev = table.remove(st.queue, 1)
        if not ev then st.silentN = 0; return end
        if (st.silentN or 0) > 0 then st.silentN = st.silentN - 1; ev._silent = true end
        local ok, err = pcall(playItem, ev)
        if not ok then st.errors[#st.errors + 1] = tostring(ev.kind) .. ": " .. tostring(err) end
    end
end

local function replayIdle() return st.cv == nil or (st.cv.co == nil and #st.queue == 0) end

local function startReplay()
    if #st.queue > 0 and st.cv and st.cv.co == nil then
        st.fast = #st.queue > 500
        Combat._replay(pump)
    end
end

-- ---------------------------------------------------------------------------------------------
-- Cliente de partida
-- ---------------------------------------------------------------------------------------------
local function playerById(uid)
    local ctx = st.mc and st.mc.context
    for _, p in ipairs(ctx and ctx.players or {}) do
        if p.user_id == uid then return p end
    end
    return nil
end

local function refreshFoe()
    local ctx = st.mc.context
    if not ctx then return end
    local me = Auth.userId()
    local foeP, meP
    for _, p in ipairs(ctx.players or {}) do
        if p.user_id == me then meP = p else foeP = p end
    end
    st.meP, st.foeP = meP, foeP
    if not foeP then return end
    local name = MU.nameOf(foeP)
    local deckId = nil
    local v = st.mc.view
    local fk0 = fl("e")
    if v and v.players then
        local fk = fl("e")
        deckId = v.players[fk] and v.players[fk].deck
    end
    local deck = deckId and K.deckById[deckId] or K.deckById.starter
    local league = foeP.league or MU.leagueOf(foeP.rating).name
    local title = league .. " · " .. tostring(foeP.rating or 1000)
    if st.args.foeTitle then title = st.args.foeTitle(foeP) or title end      -- relevos: el equipo del rival
    local portrait = MU.avatarPath(foeP.user_id, foeP.avatar_path, foeP.avatar_art)
    if st.foeName ~= name then
        st.foeName = name
        -- el nombre de un jugador nunca se traduce: se registra como «ya traducido»
        pcall(Lang.add, "en", {[name] = name})
    end
    st.foe = st.foe or {id = "pvp", kind = "duel", mod = true}
    st.foe.name, st.foe.title, st.foe.portrait = name, title, portrait or nil
    st.foe.user = foeP      -- dorso y marco del rival (ui/cardview.lua: V.cos.of)
    st.foe.art = deck and deck.art or nil
    -- acabados (foil/full art) de las cartas del rival, que manda el servidor (view.players[..].cos): scenes/combat.lua los dibuja
    st.foe.cos = (v and v.players and v.players[fk0] and type(v.players[fk0].cos) == "table") and v.players[fk0].cos or nil
    if v and v.players and v.players[fl("p")] and K.deckById[v.players[fl("p")].deck] then
        st.run.deck = v.players[fl("p")].deck
    end
    if st.mc.watch and #st.mc.watch == 0 then st.mc.watch = {foeP.user_id} end
end

local function seriesInfo()
    local sr = st.series or {best_of = 1, game = 1, wins = {p = 0, e = 0}}
    return sr
end

local function leave(to, args)
    if st.leaving then return end
    st.leaving = true
    if not st.args.embedded then VS.stop() end
    if st.mc then st.mc:stop() end
    Presence.clear()
    -- (el combate sigue dibujándose durante el fundido: el conductor se suelta en el próximo Combat.enter)
    st.app.modal = nil
    st.app:go(to, args)
end

local function finish()
    if st.args.embedded then return end      -- la escena que lo contiene (relevos) decide el final
    local mc = st.mc
    local res = st.result
    st.done = true
    local sr = seriesInfo()
    if not res then
        st.app:notify("La partida se anuló. No se ha tocado tu puntuación ni tu oro.", T.gold)
        leave(st.args.back or "menu", st.args.back_args)
        return
    end
    pcall(function() require("online.sync").pullSoon(.6) end)
    leave("match_result", {match_id = mc.id, room_id = st.roomId, mode = st.mode, result = res, you = mc.you,
        context = mc.context, wins = {me = sr.wins.p, foe = sr.wins.e}, best_of = sr.best_of, back = st.args.back,
        back_args = st.args.back_args,
        user_id = mc.userId, played = st.endPlayed})
end

local function fatalModal(code)
    local app = st.app
    local text = MU.errorText(code)
    app.modal = {
        draw = function()
            VW.dim(app, .8)
            local w, h = 460, 230
            local x0, y0 = (T.W - w) / 2, (T.H - h) / 2
            VW.begin(app, x0, y0, w, h)
            T.text("No se puede abrir la partida", x0 + 20, y0 + 24, "display", 28, T.gold, w - 40, "center")
            T.text(text, x0 + 30, y0 + 84, "ui", 17, T.paper, w - 60, "center")
            VW.button(app, "md_fatal", "Volver", x0 + 130, y0 + h - 70, w - 260, 48, function() leave(st.args.back or "menu", st.args.back_args) end,
                {style = "gold", size = 19})
        end,
    }
end

local function onItems(items, mc)
    st.you = mc.you or st.you
    for _, ev in ipairs(items) do st.queue[#st.queue + 1] = ev end
    refreshFoe()
end

local function onView(view, meta, mc)
    st.you = mc.you or st.you
    st.pendingView = view
    st.pendingVersion = meta and meta.version
    refreshFoe()
end

local function onFinished(result, mc)
    st.finished = true
    st.result = result
    st.finishedAt = nil
end

local function onError(code, mc)
    if code == "not_member" or code == "match_not_found" or code == "invalid_match_id" or code == "mode_not_implemented"
        or code == "not_authenticated" then
        st.fatal = code
        fatalModal(code)
    end
end

local function startClient(app)
    local args = st.args
    if args.client then
        -- cliente propio de otro modo (relevos: online/relay_duel.lua) con la misma interfaz que match_client
        st.mc = args.client
        st.mc:bind{on_items = onItems, on_view = onView, on_finished = onFinished, on_error = onError,
            on_status = function(status) st.status = status end}
        st.mc:start()
        return
    end
    st.mc = MC.new{match_id = st.matchId, mode = st.mode, fresh = args.fresh ~= false, watch = {},
        on_items = onItems, on_view = onView, on_finished = onFinished, on_error = onError,
        on_status = function(status) st.status = status end}
    st.mc:start()
end

-- Acciones enviadas y aún sin respuesta (la que está en vuelo y las que esperan detrás de ella).
local function outstanding() return st.inflight ~= nil or #st.outbox > 0 end

-- Reconcilia con la vista del servidor cuando ya no queda nada por animar ni por confirmar. Tras una jugada predicha
-- que el servidor confirma tal cual, la vista es la misma que ya se ve (las cartas se reconocen por su uid): no cambia
-- nada en pantalla. Tras un rechazo o una diferencia (forceView), se toma la última vista del servidor.
local function reconcile()
    if not replayIdle() or outstanding() then return end
    local v = st.pendingView
    if not v and st.forceView then v = st.mc and st.mc.view end
    st.forceView = nil
    if #st.preds > 0 then st.preds = {} end
    if v then
        st.pendingView = nil
        Combat._pending(nil)
        applyView(v)
        st.ready = true
    end
end

-- ---------------------------------------------------------------------------------------------
-- Acciones del jugador
-- ---------------------------------------------------------------------------------------------
-- ¿Se puede encadenar otra acción sin esperar la respuesta? Solo detrás de acciones predichas (su resultado ya se ve).
local function chainable()
    if st.inflight and not st.inflight.predicted then return false end
    for _, j in ipairs(st.outbox) do if not j.predicted then return false end end
    return #st.outbox < 3
end

-- El servidor no aceptó una acción: lo que se predijo se deshace tomando su vista (la carta vuelve a la mano sola,
-- desde donde esté: su dibujo se reconoce por el uid) y lo que esperaba detrás se descarta.
local function rollback(job, code)
    local cv = st.cv
    local hadPred = job.predicted or #st.preds > 0 or #st.outbox > 0
    st.outbox = {}
    st.preds, st.undoStack = {}, {}
    if cv and st.predCo and cv.co == st.predCo then cv.co = nil end      -- su animación se corta
    st.predCo = nil
    Combat._pending(nil)
    if hadPred then
        st.forceView = true
        st.silentN = #st.queue       -- lo ya recibido de antes se aplica sin volver a animarlo
        if cv then cv.showcase = nil end
    end
    if cv then
        cv.msg = {text = MU.errorText(code), t = st.app.t}
        cv.sel = nil
    end
    -- relevos por reloj: una jugada que el giro deja sin efecto no es un error del jugador (sin pitido)
    if code ~= "rotated" and code ~= "rotating" then st.app:play("error") end
    -- sin red: puede que el servidor sí la aplicara; se pide la partida ya (sin esperar a la consulta larga)
    if (code == "network" or code == "timeout" or code == "bad_response") and st.mc.resync then pcall(st.mc.resync, st.mc) end
end

local dispatch
local function actDone(job, good, code)
    if st.inflight ~= job then return end
    st.inflight = nil
    if good then
        local nxt = table.remove(st.outbox, 1)
        if nxt then dispatch(nxt) else st.acting = false end
        return
    end
    st.acting = false
    rollback(job, code)
end

function dispatch(job)
    st.inflight = job
    st.acting = true
    st.sent = (st.sent or 0) + 1
    local ok = st.mc:act(job.action, function(good, code) actDone(job, good, code) end)
    if ok == false and st.inflight == job then actDone(job, false, "busy") end
end

local function canPredict()
    return S.OPTIMISTIC and st.countsKnown and st.ready and st.cv ~= nil and st.cv.co == nil and #st.queue == 0
        and not st.fast and not f.outcome and not VS.active()
end

-- Envía una acción. predict(g) (opcional) la aplica a un tablero g con las reglas del juego: si es seguro, se anima ya
-- sobre el tablero de la escena. after() se ejecuta tras la animación predicha. hold = {uid, target, inst}: si no se
-- pudo predecir, esa carta se adelanta hacia su destino mientras responde el servidor.
local function send(action, predict, after, hold)
    if st.finished or st.leaving then return end
    if st.acting and not chainable() then return end
    local sigs = predict and canPredict() and dryRun(predict) or nil
    if sigs then
        st.preds[#st.preds + 1] = {sigs = sigs, i = 1}
        st.predicted = (st.predicted or 0) + 1
        Combat._replay(function()
            F.setEnv(Combat._env)      -- (las reglas avisan al combate: otro módulo pudo cambiar el entorno entretanto)
            predict(f)
            if after then after() end
        end)
        st.predCo = st.cv.co
    else
        st.undoStack = {}
        if hold and hold.uid then Combat._pending(hold.uid, hold.target, hold.inst) end
    end
    local job = {action = action, predicted = sigs ~= nil}
    if st.inflight then st.outbox[#st.outbox + 1] = job else dispatch(job) end
end

local function openPause()
    local app = st.app
    if st.finished or st.leaving then return end
    local confirm = false
    local function close() app.modal = nil end
    local bet = st.bet or 0
    app.modal = {
        outside = function() if confirm then confirm = false else close() end end,
        draw = function()
            VW.dim(app, .78)
            if not confirm then
                local w, h = 440, 350
                local x0, y0 = (T.W - w) / 2, (T.H - h) / 2
                VW.begin(app, x0, y0, w, h)
                T.text("Pausa", x0, y0 + 22, "display", 36, T.gold, w, "center")
                T.text("El duelo sigue en marcha: el tiempo del turno no se detiene.", x0 + 36, y0 + 76, "ui", 15, T.muted, w - 72, "center")
                VW.button(app, "mdp_go", "Continuar", x0 + 70, y0 + 134, w - 140, 52, close, {style = "gold", size = 20})
                if st.args.pauseExtra then
                    -- relevos: no hay rendición; el segundo botón lo pone la escena (ver todas las mesas)
                    local e = st.args.pauseExtra
                    VW.button(app, "mdp_extra", e.label, x0 + 70, y0 + 202, w - 140, 48, function() close(); e.fn() end, {style = "normal", size = 17})
                else
                    VW.button(app, "mdp_surr", "Rendirse", x0 + 70, y0 + 202, w - 140, 48, function() confirm = true end, {style = "danger", size = 17})
                end
                -- Ajustes encima de la partida (sin salir del duelo: el turno sigue corriendo)
                VW.button(app, "mdp_opts", "Ajustes", x0 + 70, y0 + 262, w - 140, 48, function()
                    close(); require("scenes.options").openOverlay(app)
                end, {style = "ghost", size = 17, icon = "gear"})
            else
                local w, h = 520, 330
                local x0, y0 = (T.W - w) / 2, (T.H - h) / 2
                VW.begin(app, x0, y0, w, h)
                T.text("¿Rendirte?", x0, y0 + 22, "display", 36, T.red, w, "center")
                local series = (st.series and st.series.best_of or 1) > 1
                T.text(series and "Perderás toda la serie, no solo este duelo." or "Perderás el duelo.", x0 + 40, y0 + 80, "ui", 17, T.paper, w - 80, "center")
                local ranked = st.mode == "ranked"
                local ly = y0 + 130
                if ranked then
                    T.text("Tu puntuación bajará como en una derrota.", x0 + 40, ly, "ui", 15, T.muted, w - 80, "center")
                    ly = ly + 30
                end
                if bet > 0 then
                    T.text("Oro apostado que perderás", x0 + 40, ly, "ui", 15, T.muted, w - 160, "left")
                    T.icon("coin", x0 + w - 110, ly + 9, 10, T.gold)
                    T.text(tostring(bet), x0 + w - 94, ly - 2, "num", 20, T.gold, 60, "left")
                end
                VW.button(app, "mdp_keep", "Seguir jugando", x0 + 40, y0 + h - 90, (w - 100) / 2, 52, function() confirm = false end, {style = "gold", size = 18})
                VW.button(app, "mdp_yes", "Rendirme", x0 + 60 + (w - 100) / 2, y0 + h - 90, (w - 100) / 2, 52, function()
                    close()
                    st.surrendering = true
                    st.mc:surrender(function(ok, code)
                        if not ok and code ~= "match_finished" then
                            st.surrendering = false
                            st.cv.msg = {text = MU.errorText(code), t = app.t}
                        end
                    end)
                end, {style = "danger", size = 18})
            end
        end,
    }
end

-- Tras una jugada predicha: lo que se podría devolver a la mano (como lo calcula fight.lua) pasa a la escena.
local function afterPlay()
    local top = f.p.undo and f.p.undo[#f.p.undo]
    if top then
        st.undoStack[#st.undoStack + 1] = top
        f.p.undoInfo = {uid = top.uid, kind = top.kind, lane = top.lane}
    else
        st.undoStack = {}
        f.p.undoInfo = nil
    end
    f.p.undo = nil
    -- instantáneo en la ventana del rival: si ya no te queda ninguno, el servidor la cierra
    local cv = st.cv
    if cv and cv.reacting and not F.hasInstant(f, f.p) then cv.reacting = false end
end

-- Deshacer predicho: la última jugada predicha (y aún en lo alto de la pila del servidor) vuelve a la mano con la
-- instantánea que tomó fight.lua al jugarla (igual que F.undo).
local function undoPredictor(uid)
    local top = st.undoStack[#st.undoStack]
    local u = f.p.undoInfo
    if not top or top.uid ~= uid or type(u) ~= "table" or u.uid ~= uid or f.active ~= "p" or (st.cv and st.cv.reacting) then return nil end
    local data = {side = "p", inst = dcopy(top.inst), kind = top.kind, lane = top.lane, mana = top.mana}
    return function(g)
        local side = g.p
        local snap = dcopy(top.snap)
        for k in pairs(side) do
            if k ~= "key" and k ~= "deck" and k ~= "poker" and k ~= "undo" and snap[k] == nil then side[k] = nil end
        end
        for k, v in pairs(snap) do if k ~= "key" then side[k] = v end end
        g.uid = top.fuid
        -- (en el ensayo los avisos van al entorno de captura de dryRun)
        local env = (g == f) and Combat._env or st.dryEnv
        if g == f then
            table.remove(st.undoStack)
            local nxt = st.undoStack[#st.undoStack]
            side.undoInfo = nxt and {uid = nxt.uid, kind = nxt.kind, lane = nxt.lane} or nil
        end
        env.emit("undo", dcopy(data))
        env.wait(.35)
        return true
    end
end

local driver = {}
function driver.play(hi, target)
    local inst = f.p.hand[hi]
    if not inst then return end
    send({type = "play", index = hi, uid = inst.uid, target = orientTarget(target)},
        function(g) return F.play(g, g.p, hi, target) end, afterPlay, {uid = inst.uid, target = target, inst = inst})
end
function driver.swap(idx) send({type = "poker_swap", idx = idx}) end
function driver.undo(uid)
    local fn = undoPredictor(uid)
    send({type = "undo", uid = uid}, fn)
end
function driver.revert() send({type = "poker_revert"}) end
function driver.pokerPlay() send({type = "poker_play"}, function(g) return F.pokerPlay(g, g.p) end,
    function() st.undoStack = {}; f.p.undo = nil; f.p.undoInfo = nil end) end
function driver.endTurn() send({type = "end_turn"}) end
function driver.pass() send({type = "react_pass"}) end
function driver.busy()
    if not st then return true end
    if st.finished or st.leaving or st.surrendering or #st.queue > 0 or (st.react ~= nil and st.react.side == "e") then return true end
    if st.acting and not chainable() then return true end
    return false
end
function driver.pause() openPause() end
function driver.quiet() return VS.active() end
driver.pre = function(kind, d) return pre(kind, d) end
-- clic derecho en un retrato: la ficha de perfil de ese jugador (con sus cosméticos), encima de la partida
function driver.profile(side)
    local who = side == "e" and st and st.foeP or (st and st.meP) or {user_id = Auth.userId(), username = Auth.username and Auth.username() or nil}
    if who and st and st.app and not st.app.modal then PV.open(st.app, who) end
end
function driver.kindName() return st.args.kindName or (st.mode == "ranked" and "Clasificatoria" or "Duelo") end
driver.f = f

-- ---------------------------------------------------------------------------------------------
-- Escena
-- ---------------------------------------------------------------------------------------------
function S.enter(app, args)
    args = args or {}
    st = {app = app, args = args, queue = {}, errors = {}, outbox = {}, preds = {}, undoStack = {}, mode = args.mode or (args.room and args.room.mode) or "duel",
        matchId = args.match_id, roomId = args.room_id or (args.room and args.room.id), t0 = app.t,
        series = {best_of = 1, game = 1, wins = {p = 0, e = 0}}, you = nil,
        run = {deck = "starter", pokerDeck = "clasica", cards = {}, relics = {}, poker = {}, hp = 1, max = 1, mode = "pvp",
            fightKind = "duel", act = 1}}
    driver.run = st.run
    resetFight()
    st.foe = {id = "pvp", kind = "duel", mod = true, name = "...", title = "", art = nil}
    driver.foe = st.foe
    st.cv = Combat.enterOnline(app, driver)
    st.cv.lag = {p = 0, e = 0}
    pcall(MU.forgetAvatars)
    local ranked = st.mode == "ranked"
    if not args.embedded then Presence.set("match", ranked and "En una clasificatoria" or "En un duelo", st.roomId) end
    local function begin()
        if not st.matchId then
            st.error = "match_not_found"
            fatalModal("match_not_found")
            return
        end
        startClient(app)
    end
    if st.matchId then
        begin()
    else
        -- sin identificador: se busca la partida activa del jugador (reconexión)
        st.finding = true
        Api.my_active_match(function(ok, data)
            st.finding = false
            if st.leaving then return end
            if ok and type(data) == "table" then
                if data.match_id == nil and type(data[1]) == "table" then data = data[1] end
                if data.match_id then
                    st.matchId, st.roomId, st.mode = data.match_id, data.room_id or st.roomId, data.mode or st.mode
                    args.fresh = false
                end
            end
            begin()
        end)
    end
end

-- ---------------------------------------------------------------------------------------------
-- Presentación «VS» (online/versus.lua) al empezar una partida nueva
-- ---------------------------------------------------------------------------------------------
-- ¿La vista es la de una partida que acaba de empezar? (al reconectar a media partida no se presenta)
local function earlyView(v)
    if type(v) ~= "table" or type(v.sides) ~= "table" then return false end
    if (tonumber(v.round) or 1) > 1 then return false end
    if v.series and (tonumber(v.series.game) or 1) > 1 then return false end
    -- (quien empieza ya cuenta su primer turno)
    local turns = 0
    for _, sv in pairs(v.sides) do
        if type(sv) == "table" then turns = turns + (tonumber(sv.turns) or 0) end
    end
    return turns <= 1 and not v.outcome
end

-- Vida, escudo y maná de salida de los dos lados (para que la mesa se vea bien bajo la cuenta atrás; el reparto de
-- cartas y el resto llegan después con los eventos, como siempre).
local function primeBoard(v)
    for _, k in ipairs({"p", "e"}) do
        local sv = v.sides and v.sides[fl(k)]
        if type(sv) == "table" then
            local s = f[k]
            s.hp, s.max, s.shield = sv.hp or 0, math.max(1, sv.max or 1), sv.shield or 0
            s.mana, s.cap = sv.mana or 0, sv.cap or 0
        end
    end
    f.round = v.round or 1
    if st.cv then st.cv.lag = {p = f.p.hp, e = f.e.hp} end
end

local function vsLabel()
    if st.args.tournament then return "Torneo" end
    local v = st.mc and st.mc.view
    local rules = st.mc and st.mc.context and st.mc.context.room and st.mc.context.room.rules or {}
    local sr = {best_of = tonumber(v and v.series and v.series.best_of) or tonumber(rules.best_of) or seriesInfo().best_of}
    local base
    if st.mode == "ranked" then base = "Clasificatoria"
    elseif st.args.fresh == true then base = "Duelo rápido"
    else base = "Duelo" end
    if sr.best_of and sr.best_of > 1 then return I.tr(base) .. " · " .. I.f("Mejor de %d", sr.best_of) end
    return base
end

local function maybeVersus()
    if st.vsTried or st.args.embedded or st.args.noIntro then return end
    local mc = st.mc
    if not mc or not mc.context or not mc.view then return end
    st.vsTried = true
    if VS.seen(st.matchId) or st.args.fresh == false or not earlyView(mc.view) or not st.meP or not st.foeP then return end
    local H = Combat.HERO or {e = {x = 582, y = 58, r = 30}, p = {x = 66, y = 556, r = 40}}
    local started = VS.begin(st.app, {key = st.matchId, mode = st.mode, label = vsLabel(), cx = 577, cy = 300,
        entries = {
            {who = st.meP, me = true, side = 1, target = function() return H.p.x - H.p.r, H.p.y - H.p.r, H.p.r * 2 end},
            {who = st.foeP, side = 2, target = function() return H.e.x - H.e.r, H.e.y - H.e.r, H.e.r * 2 end},
        }})
    if started then
        primeBoard(mc.view)
        st.ready = true          -- la mesa se dibuja debajo (vacía de cartas hasta que acaba la presentación)
    end
end

local function captureContext()
    local mc = st.mc
    if not mc or not mc.context or st.ctxDone then return end
    st.ctxDone = true
    local ctx = mc.context
    st.bet = tonumber(ctx.room and ctx.room.bet) or 0
    st.mode = (ctx.room and ctx.room.mode) or st.mode
    st.roomId = (ctx.room and ctx.room.id) or st.roomId
    st.turnSeconds = tonumber(ctx.room and ctx.room.rules and ctx.room.rules.turn_seconds) or 90
    refreshFoe()
end

function S.update(app, dt)
    if not st or not st.cv then return end
    if st.mc then
        st.mc:update(dt)
        captureContext()
        maybeVersus()
    end
    VS.update(dt)
    -- mientras se presenta no se reproduce nada (el servidor ya da ese margen en el primer turno)
    if not VS.active() then startReplay() end
    Combat.update(app, dt)
    reconcile()
    -- fin: cuando ya no queda nada por animar
    if st.finished and not st.leaving and replayIdle() and not st.pendingView then
        st.finishedAt = st.finishedAt or app.t
        if app.t - st.finishedAt > (st.result and 1.0 or .2) then finish() end
    end
    -- aviso de poco tiempo (una vez por plazo)
    local mc = st.mc
    if mc and mc:myTurn() and not st.finished then
        local rem = mc:remaining()
        if rem and rem <= 10 and st.warnedFor ~= mc.deadline then
            st.warnedFor = mc.deadline
            app:play("error")
        end
    end
end

function S.mousepressed(app, x, y, b)
    if VS.mousepressed(x, y, b) then return true end
    return Combat.mousepressed(app, x, y, b)
end
function S.mousereleased(app, x, y, b)
    if VS.mousereleased(x, y, b) then return true end
    return Combat.mousereleased(app, x, y, b)
end
function S.mousemoved(app, x, y) return Combat.mousemoved and Combat.mousemoved(app, x, y) end
function S.keypressed(app, key)
    if VS.keypressed(key) then return true end
    if st and not st.ready then
        if key == "escape" then W.escape(app) end
        return true
    end
    return Combat.keypressed(app, key)
end

-- ---------------------------------------------------------------------------------------------
-- Dibujado
-- ---------------------------------------------------------------------------------------------
local function ease(t) return MU.ease(t) end

local function statusLine()
    local mc = st.mc
    if mc.status == "reconnecting" then
        return "Sin conexión. Reintentando...", {.95, .45, .40}
    end
    if st.foeP and mc:isAway(st.foeP.user_id) then return "El rival parece desconectado", {.95, .45, .40} end
    if st.react and st.react.side == "p" then return "Lanza un instantáneo o pasa", T.gold end
    if st.react and st.react.side == "e" then return "El rival puede responder", T.muted end
    return nil
end

local function drawTimer(app)
    local mc = st.mc
    local x, y, w, h = 950, 70, 272, 140
    T.panel(x, y, w, h, {r = 10, fill = {.06, .045, .09}, alpha = .94})
    local over = f.outcome ~= nil or st.finished
    local mine, label, lcol
    if over then label, lcol = "Duelo terminado", T.muted
    elseif st.react then
        mine = st.react.side == "p"
        label, lcol = mine and "Tu respuesta" or "Responde el rival", mine and T.gold or T.muted
    elseif f.active == "p" then mine, label, lcol = true, "Tu turno", T.gold
    else mine, label, lcol = false, "Turno rival", T.red end
    T.text(label, x + 16, y + 12, "ui", 15, lcol, w - 120, "left")
    T.text("Ronda " .. tostring(f.round), x + 16, y + 13, "ui", 13, T.faint, w - 32, "right")
    -- reloj
    local rem = (not over) and mc:remaining() or nil
    local total = st.react and 12 or (st.turnSeconds or 90)
    local ccol = T.muted
    if rem then
        ccol = (rem <= 10 and mine) and T.red or (mine and T.paper or T.muted)
        if rem <= 10 and mine and app.data.options.motion then
            local pul = .65 + .35 * math.sin(app.t * 7)
            T.text(MU.clock(rem), x + 16, y + 30, "display", 40, ccol, w - 32, "left", pul)
        else
            T.text(MU.clock(rem), x + 16, y + 30, "display", 40, ccol, w - 32, "left")
        end
        T.bar(x + 16, y + 82, w - 32, 8, rem, math.max(total, rem, 1), (rem <= 10 and mine) and T.red or (mine and T.gold or {.45, .45, .55}))
    else
        T.text("--:--", x + 16, y + 30, "display", 40, T.faint, w - 32, "left")
        T.bar(x + 16, y + 82, w - 32, 8, 0, 1, {.45, .45, .55})
    end
    -- marcador de la serie (o lo que ponga la escena que contiene el duelo: relevos)
    local sr = seriesInfo()
    if st.args.timerInfo then
        st.args.timerInfo(app, x, y + 96, w)
        local sl, scol = statusLine()
        if sl then T.text(sl, x + 12, y + 122, "ui", 12, scol, w - 24, "center") end
        return
    end
    if sr.best_of > 1 then
        local a, b = scoreLine()
        T.text("Tú", x + 16, y + 100, "ui", 15, T.paper, 60, "left")
        T.text(tostring(a) .. "  -  " .. tostring(b), x, y + 96, "num", 24, T.gold, w, "center")
        UI.userText(UI.fit(st.foe.name or "...", "ui", 15, 80), x + w - 16 - 80, y + 100, "ui", 15, T.paper, 80, "right")
    else
        T.text("Duelo único", x, y + 99, "ui", 15, T.muted, w, "center")
    end
    local sl, scol = statusLine()
    if sl then
        T.text(sl, x + 12, y + 122, "ui", 12, scol, w - 24, "center")
    elseif sr.best_of > 1 then
        local k = math.floor((sr.best_of + 1) / 2)
        T.text(sr.best_of == 3 and "Mejor de 3" or "Mejor de 5", x + 12, y + 122, "ui", 12, T.faint, w - 24, "center")
    end
end

local function drawOverlay(app)
    local ov = st.overlay
    if not ov then return end
    local t = app.t - ov.t0
    if t > ov.dur then st.overlay = nil; return end
    local a = math.min(1, t / .25) * math.min(1, (ov.dur - t) / .3)
    local k = ease(t / .35)
    local motion = app.data.options.motion
    if ov.es then
        -- final de la serie: el gran título del combate sin conexión (Victoria / Derrota)
        require("ui.endtitle").draw(app, ov.es)
        return
    end
    local old = T.gAlpha
    T.gAlpha = old * a
    -- centrado en el tablero (columnas de la izquierda y panel de póker quedan fuera)
    local w, h = 540, 150
    local x0 = 577 - w / 2
    local y0 = 268 - (motion and (1 - k) * 22 or 0)
    T.panel(x0, y0, w, h, {gold = true, fill = {.05, .035, .08}})
    local sr = seriesInfo()
    if ov.kind == "start" then
        if sr.best_of > 1 then
            T.text("Duelo " .. tostring(ov.game) .. "/" .. tostring(sr.best_of), x0, y0 + 22, "display", 42, T.gold, w, "center")
        else
            T.text(st.mode == "ranked" and "Clasificatoria" or "Duelo", x0, y0 + 22, "display", 42, T.gold, w, "center")
        end
        T.text(ov.meFirst and "Empiezas tú" or "Empieza el rival", x0, y0 + 80, "ui", 20, ov.meFirst and T.paper or T.muted, w, "center")
        if ov.meFirst then
            T.text("Quien empieza segundo roba una carta extra", x0 + 20, y0 + 112, "ui", 13, T.faint, w - 40, "center")
        else
            T.text("Tú, al ir segundo, empiezas con una carta extra", x0 + 20, y0 + 112, "ui", 13, T.faint, w - 40, "center")
        end
    else
        local col = ov.win and T.gold or T.red
        local title
        if ov.last then title = ov.win and "Serie ganada" or "Serie perdida"
        else title = ov.win and "Duelo ganado" or "Duelo perdido" end
        if sr.best_of == 1 then title = ov.win and "Victoria" or "Derrota" end
        T.text(title, x0, y0 + 20, "display", 44, col, w, "center")
        local sub = MU.reasonText(ov.reason)
        T.text(sub, x0, y0 + 80, "ui", 17, T.muted, w, "center")
        if sr.best_of > 1 then
            local a1, b1 = scoreLine()
            T.text(tostring(a1) .. "  -  " .. tostring(b1), x0, y0 + 104, "num", 30, T.paper, w, "center")
        end
    end
    T.gAlpha = old
end

-- «Cancelar» de la espera del rival: la partida ya existe, así que se confirma y cuenta como rendición (con la apuesta).
-- Sin partida todavía (buscándola para reconectar), se sale sin más. En relevos (embedded) lo decide la escena que lo contiene.
local function cancelWait()
    local app = st.app
    if st.leaving then return end
    if st.args.embedded then
        if st.args.onCancel then st.args.onCancel() end
        return
    end
    if not st.mc or not st.matchId then leave(st.args.back or "menu", st.args.back_args); return end
    local bet = tonumber(st.bet) or 0
    local text = I.tr("La partida ya está creada: si la abandonas ahora, cuenta como rendición.")
    if st.mode == "ranked" then text = text .. " " .. I.tr("Tu puntuación bajará como en una derrota.") end
    if bet > 0 then text = text .. " " .. I.f("Pierdes los %d de oro apostados.", bet) end
    W.confirm(app, {title = "¿Abandonar la partida?", text = text, yes = "Abandonar", no = "Seguir esperando", onYes = function()
        local mc = st.mc
        st.surrendering = true
        pcall(function() mc:surrender(function() end) end)
        leave(st.args.back or "menu", st.args.back_args)
    end})
end

local function drawLoading(app)
    B.draw(app, "combat", .3)
    local w, h = 560, 300
    local x0, y0 = (T.W - w) / 2, (T.H - h) / 2
    T.panel(x0, y0, w, h, {gold = true})
    local el = W.elapsed(app, "duel")
    local canCancel = not st.args.embedded or st.args.onCancel ~= nil
    W.block(app, {x = T.W / 2, y = y0 + 24, logo = W.logo(st and st.mode or "duel"), text = "Esperando a tu rival", secs = el, t = el,
        onCancel = canCancel and cancelWait or nil, cancelId = "md_cancel"})
end

function S.draw(app)
    if not st or not st.cv then return end
    if not st.ready then
        drawLoading(app)
        return
    end
    Combat.draw(app)
    -- el nombre del rival (arriba, a la izquierda de su retrato) abre su ficha con sus cosméticos; el retrato no, que es
    -- un objetivo de las cartas
    if st.foeP and st.foeP.user_id and not app.modal then
        PV.hit(app, st.foeP, 300, 10, 220, 50, {tip = false})
    end
    drawTimer(app)
    drawOverlay(app)
    if not st.args.embedded then VS.draw() end
end

-- Cambio de silla (relevos: al girar heredas otra partida): se vacía el tablero y se toma la vista nueva entera.
function S.reseat()
    if not st then return end
    st.queue = {}
    resetFight()
    st.ctxDone = false
    st.pendingView = st.mc and st.mc.view or nil
    st.you = st.mc and st.mc.you or st.you
    st.overlay = nil
    if st.pendingView then applyView(st.pendingView); st.pendingView = nil; st.ready = true end
    refreshFoe()
end
function S.idle() return replayIdle() end

-- Para las pruebas y para otros modos que quieran inspeccionar la escena.
S._state = function() return st end
S._fight = f
S._applyView = function(v) applyView(v) end
S._driver = driver

return S
