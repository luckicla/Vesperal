-- Búsqueda de rival (clasificatoria o partida rápida): entra en la cola, espera con una pantalla animada, y al
-- encontrar rival abre la partida. Se puede cancelar en cualquier momento.
-- Sirve también a la partida rápida de los modos de grupo (servidor 0048): coop, relay y ffa. Ahí el servidor rellena
-- con bots si no hay gente (mismo criterio que el duelo) y, al emparejar, la partida se abre con la escena del modo
-- (Modes.open) tras pedir el estado de la sala; la pantalla enseña cuántos jugadores hay en la cola.
--
--   app:go("ranked_queue", {mode = "ranked" | "duel" | "coop" | "relay" | "ffa", back = "menu"})
local T = require("ui.theme")
local VW = require("ui.ventana")
local B = require("ui.backdrop")
local Api = require("online.api")
local Auth = require("online.auth")
local MU = require("online.match_ui")
local Presence = require("online.presence")
local W = require("online.waitscreen")
local Modes = require("online.modes")
local I = require("online.i18n")
local F = require("online.found_anim")

local S = {}
local st = nil

local POLL_EVERY = 2.0      -- los primeros segundos (lo normal es emparejar enseguida)
local POLL_LATER = 3.0      -- pasados POLL_FAST_FOR s en la cola
local POLL_FAST_FOR = 12
local POLL_SLOW = 4.0       -- pasado POLL_SLOW_AFTER s (esperas largas) o con la ventana en segundo plano
local POLL_SLOW_AFTER = 45
local Net = require("online.net")

-- Segundos entre consultas de la cola ahora mismo.
function S.pollEvery(app)
    local waitedS = app.t - st.t0
    if (Net.unfocused and Net.unfocused()) or waitedS >= POLL_SLOW_AFTER then return POLL_SLOW end
    return waitedS < POLL_FAST_FOR and POLL_EVERY or POLL_LATER
end
local WINDOW_MAX = 600      -- server_config.queue.window_max

local function ease(t) return MU.ease(t) end

local function openMatch(app, data)
    st.phase = "found"
    st.foundAt = app.t
    st.found = data
    -- animación de «encontrado» (≤1.5 s, saltable): la partida ya existe; solo se retrasa el cambio de escena
    st.animDone = false
    local kind = st.mode == "coop" and "team" or (st.mode == "ffa" and "rivals" or (st.mode == "relay" and "team" or "rival"))
    F.start(app, {kind = kind, onDone = function() if st then st.animDone = true end end})
    if data.room_id then
        Api.room_state(data.room_id, function(ok, rs)
            if type(rs) == "table" and rs.room == nil and type(rs[1]) == "table" then rs = rs[1] end
            if st and ok and type(rs) == "table" then
                st.rs = rs
                if rs.members then F.setPeople(rs.members) end
            end
        end)
    end
end

local GROUP = {coop = true, relay = true, ffa = true}

local function isGroup() return GROUP[st.mode] == true end

-- Modos de grupo: se abre con la escena del modo, con el estado de la sala recién creada por el servidor.
local function goGroup(app)
    local d = st.found
    Presence.clear()
    st.opening = true
    local function go(data)
        data.match_id = data.match_id or d.match_id
        if Modes.open(app, data, st and st.back or "menu") then return true end
    end
    if st.rs and st.rs.room and go(st.rs) then return end
    Api.room_state(d.room_id, function(ok, data)
        if type(data) == "table" and data.room == nil and type(data[1]) == "table" then data = data[1] end
        if ok and type(data) == "table" and data.room then
            data.match_id = data.match_id or d.match_id
            if Modes.open(app, data, st and st.back or "menu") then return end
        end
        if st then st.phase, st.error, st.opening = "error", "error", false; st.leaving = false end
    end)
end

local function goMatch(app)
    local d = st.found
    if isGroup() then return goGroup(app) end
    Presence.clear()
    app:go("match_duel", {match_id = d.match_id, room_id = d.room_id, mode = d.mode or st.mode, fresh = true, back = st.back})
end

local function applyStatus(app, data)
    if type(data) ~= "table" then return end
    if data.status == "matched" and data.match_id then
        openMatch(app, data)
    elseif data.status == "waiting" then
        st.phase = "waiting"
        st.rating = tonumber(data.rating) or st.rating
        st.window = tonumber(data.window) or st.window
        if data.waited_s then st.waitedBase = {s = tonumber(data.waited_s) or 0, t = app.t} end
        if data.group then st.players, st.fill = tonumber(data.players), tonumber(data.fill) end
    elseif data.status == "idle" and st.phase == "waiting" then
        -- la cola caducó: se vuelve a entrar
        st.phase = "expired"
    end
end

local function join(app)
    st.phase, st.busy = "joining", true
    Api.queue_join(st.mode, nil, function(ok, data, err)
        st.busy = false
        if st.leaving then return end
        if ok then
            if type(data) == "table" and data.status == nil and type(data[1]) == "table" then data = data[1] end
            applyStatus(app, data)
            if st.phase == "joining" then st.phase = "waiting" end
            return
        end
        local code = err and err.code or "error"
        if code == "already_in_match" then
            -- ya hay una partida en marcha: se reabre
            Api.my_active_match(function(ok2, d2)
                if ok2 and type(d2) == "table" then
                    if d2.match_id == nil and type(d2[1]) == "table" then d2 = d2[1] end
                    if d2.match_id then
                        st.found = {match_id = d2.match_id, room_id = d2.room_id, mode = d2.mode}
                        st.phase, st.foundAt = "found", app.t
                        st.resume = true
                        return
                    end
                end
                st.phase, st.error = "error", code
            end)
            return
        end
        st.phase, st.error = "error", code
    end)
end

function S.enter(app, args)
    args = args or {}
    st = {app = app, mode = args.mode or "ranked", back = args.back or "menu", t0 = app.t, phase = "joining",
        poll = 0, rating = nil, window = nil}
    Presence.set("online", "Buscando partida")
    if GROUP[st.mode] then st.players = 1 end
    join(app)
end

local function leaveQueue(app)
    if st.leaving then return end
    st.leaving = true
    Presence.clear()
    if st.phase == "waiting" or st.phase == "joining" or st.phase == "expired" then
        Api.queue_leave(function(ok, data)
            if ok and type(data) == "table" and data.status == "matched" and data.match_id and isGroup() then
                -- (te habían emparejado justo al cancelar: la partida sigue en «reanudar»)
                return
            elseif ok and type(data) == "table" and data.status == "matched" and data.match_id then
                app:go("match_duel", {match_id = data.match_id, room_id = data.room_id, mode = data.mode or st.mode, fresh = true, back = st.back})
            end
        end)
    end
    app:go(st.back)
end

function S.update(app, dt)
    if not st then return end
    if F.active() then F.update(app, dt) end
    if st.phase == "waiting" and not st.busy then
        st.poll = st.poll + dt
        if st.poll >= S.pollEvery(app) then
            st.poll = 0
            st.busy = true
            Api.queue_poll(function(ok, data, err)
                st.busy = false
                if st.leaving then return end
                if ok then
                    if type(data) == "table" and data.status == nil and type(data[1]) == "table" then data = data[1] end
                    applyStatus(app, data)
                elseif err and err.status ~= 0 then
                    st.phase, st.error = "error", err.code
                end
            end)
        end
    elseif st.phase == "expired" and not st.busy then
        join(app)
    elseif st.phase == "found" and not st.leaving and not st.opening and (st.animDone or st.resume) then
        st.leaving = true
        goMatch(app)
    end
end

local function waited(app)
    local b = st.waitedBase
    if b then return b.s + (app.t - b.t) end
    return app.t - st.t0
end

function S.draw(app)
    B.draw(app, "menu", .25)
    if not st then return end
    local motion = app.data.options.motion
    local k = 1   -- el fundido y la apertura los lleva la ventana (ui/ventana.lua)
    local old = T.gAlpha
    T.gAlpha = old * k
    local PW, PH = 560, 300
    local px, py = (T.W - PW) / 2, (T.H - PH) / 2 - 20 - (1 - k) * 18
    VW.begin(app, px, py, PW, PH, {key = "ranked_queue", gems = true})
    local found = st.phase == "found"
    if st.phase == "error" then
        T.text(MU.errorText(st.error), px + 40, py + 60, "ui", 18, T.red, PW - 80, "center")
        VW.button(app, "rq_back", "Volver", px + 170, py + PH - 82, PW - 340, 52, function() leaveQueue(app) end, {style = "gold", size = 19})
    elseif found and not F.active() and not st.animDone then
        T.text(st.resume and "Reabriendo tu partida" or (isGroup() and "Partida encontrada" or "Rival encontrado"), px, py + 76, "display", 36, T.green, PW, "center")
        T.text(isGroup() and "Preparando la partida" or "Preparando el duelo", px, py + 128, "ui", 16, T.muted, PW, "center")
    else
        -- bloque común de espera con su «Cancelar» (sale de la cola)
        W.block(app, {x = px + PW / 2, y = py + 22, logo = W.logo(st.mode), text = isGroup() and "Buscando jugadores" or "Buscando rival",
            secs = waited(app), t = app.t - (st.t0 or 0), onCancel = function() leaveQueue(app) end, cancelId = "rq_cancel"})
    end
    if isGroup() and st.players and not found and st.phase ~= "error" then
        local n, f = st.players, math.max(st.players, st.fill or st.players)
        T.text(string.format(I.tr("En la cola: %d de %d. Si no llega nadie, te acompañan bots."), n, f), px + 20, py + PH - 30, "ui", 13,
            T.muted, PW - 40, "center", .85)
    end
    VW.finish(app)
    T.gAlpha = old
    F.draw(app)
end

function S.keypressed(app, key)
    if key == "escape" and st then
        if not W.escape(app) then leaveQueue(app) end
        return true
    end
    return false
end

S._state = function() return st end

return S
