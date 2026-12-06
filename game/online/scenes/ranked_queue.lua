-- Búsqueda de rival (clasificatoria o partida rápida): entra en la cola, espera con una pantalla animada, y al
-- encontrar rival abre la partida. Se puede cancelar en cualquier momento.
--
--   app:go("ranked_queue", {mode = "ranked" | "duel", back = "online_menu"})
local T = require("ui.theme")
local B = require("ui.backdrop")
local Api = require("online.api")
local Auth = require("online.auth")
local MU = require("online.match_ui")
local Presence = require("online.presence")

local S = {}
local st = nil

local POLL_EVERY = 2.0
local WINDOW_MAX = 600      -- server_config.queue.window_max

local function ease(t) return MU.ease(t) end

local function openMatch(app, data)
    st.phase = "found"
    st.foundAt = app.t
    st.found = data
    app:play("chord")
end

local function goMatch(app)
    local d = st.found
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
    st = {app = app, mode = args.mode or "ranked", back = args.back or "online_menu", t0 = app.t, phase = "joining",
        poll = 0, rating = nil, window = nil}
    Presence.set("online", "Buscando partida")
    join(app)
end

local function leaveQueue(app)
    if st.leaving then return end
    st.leaving = true
    Presence.clear()
    if st.phase == "waiting" or st.phase == "joining" or st.phase == "expired" then
        Api.queue_leave(function(ok, data)
            if ok and type(data) == "table" and data.status == "matched" and data.match_id then
                app:go("match_duel", {match_id = data.match_id, room_id = data.room_id, mode = data.mode or st.mode, fresh = true, back = st.back})
            end
        end)
    end
    app:go(st.back)
end

function S.update(app, dt)
    if not st then return end
    if st.phase == "waiting" and not st.busy then
        st.poll = st.poll + dt
        if st.poll >= POLL_EVERY then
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
    elseif st.phase == "found" and app.t - st.foundAt > 1.1 and not st.leaving then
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
    local k = motion and ease((app.t - st.t0) / .4) or 1
    local old = T.gAlpha
    T.gAlpha = old * k
    local PW, PH = 640, 510
    local px, py = (T.W - PW) / 2, 100 - (1 - k) * 18
    T.panel(px, py, PW, PH, {gold = true})
    local ranked = st.mode == "ranked"
    T.text(ranked and "Clasificatoria" or "Partida rápida", px, py + 24, "display", 44, T.gold, PW, "center")
    local rating = st.rating
    local lg = MU.leagueOf(rating or 1000)
    local cx, cy = px + PW / 2, py + 170
    -- ondas que salen de la medalla
    local found = st.phase == "found"
    local col = found and T.green or lg.color
    if motion then
        for i = 0, 2 do
            local ph = ((app.t * .45) + i / 3) % 1
            local rr = 80 + ph * 150
            T.glow(cx, cy, rr, col, .34 * (1 - ph) * (found and 1.4 or 1))
        end
    else
        T.glow(cx, cy, 120, col, .25)
    end
    MU.badge(app, cx, cy, 52, lg.name, 1, .4)
    if rating then
        T.text(lg.name, px, cy + 70, "ui", 20, lg.color, PW, "center")
        T.text(tostring(rating) .. " puntos", px, cy + 94, "ui", 15, T.muted, PW, "center")
    end
    local ty = py + 304
    if st.phase == "error" then
        T.text(MU.errorText(st.error), px + 40, ty, "ui", 18, T.red, PW - 80, "center")
        T.button(app, "rq_back", "Volver", px + 190, py + 430, PW - 380, 52, function() leaveQueue(app) end, {style = "gold", size = 19})
    elseif found then
        T.text(st.resume and "Reabriendo tu partida" or "Rival encontrado", px, ty - 4, "display", 36, T.green, PW, "center")
        T.text("Preparando el duelo", px, ty + 44, "ui", 16, T.muted, PW, "center")
    else
        local dots = string.rep(".", math.floor(app.t * 2.5) % 4)
        T.text("Buscando rival" .. dots, px, ty - 4, "display", 30, T.paper, PW, "center")
        local w = math.floor(waited(app))
        T.text(MU.clock(w), px, ty + 40, "num", 28, T.gold, PW, "center")
        -- rango de búsqueda
        if st.window then
            local bx, bw = px + 110, PW - 220
            T.bar(bx, py + 388, bw, 8, st.window, WINDOW_MAX, lg.color)
            T.text("Rango de búsqueda: " .. "±" .. tostring(math.floor(st.window)) .. " puntos", px, py + 402, "ui", 13, T.faint, PW, "center")
        end
        T.button(app, "rq_cancel", "Cancelar", px + 220, py + 440, PW - 440, 44, function() leaveQueue(app) end,
            {style = "danger", size = 17})
    end
    T.gAlpha = old
end

function S.keypressed(app, key)
    if key == "escape" and st then leaveQueue(app); return true end
    return false
end

S._state = function() return st end

return S
