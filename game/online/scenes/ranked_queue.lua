-- Búsqueda de rival (clasificatoria o partida rápida): entra en la cola, espera con una pantalla animada, y al
-- encontrar rival abre la partida. Se puede cancelar en cualquier momento.
--
--   app:go("ranked_queue", {mode = "ranked" | "duel", back = "menu"})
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
    st = {app = app, mode = args.mode or "ranked", back = args.back or "menu", t0 = app.t, phase = "joining",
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

-- Animación de espera: un cubo de pegatinas (tipo cubo de Rubik) en perspectiva isométrica que se va completando pegatina
-- a pegatina por sus tres caras visibles; al completarse gira sobre sí mismo y enseña otra cara con los colores de otra Casa
-- (Ascuas, Marea, Zarza, Eclipse) y vuelve a empezar. Se dibuja con polígonos en la rejilla de píxeles, sin arte nuevo.
local CUBE_COLS = {
    {{1.00,.58,.24}, {.86,.36,.16}, {.58,.20,.10}},   -- Ascuas: cara de arriba, derecha, izquierda
    {{.42,.80,.96}, {.22,.56,.82}, {.12,.32,.56}},    -- Marea
    {{.56,.88,.46}, {.32,.66,.30}, {.18,.42,.20}},    -- Zarza
    {{.78,.56,1.00}, {.54,.34,.86}, {.32,.18,.58}},   -- Eclipse
}
local CUBE_FILL, CUBE_TURN = 2.2, .55                 -- segundos llenando y girando
local CUBE_ORDER                                      -- orden en que aparecen las 27 pegatinas (barajado fijo)
do
    CUBE_ORDER = {}
    for i = 1, 27 do CUBE_ORDER[i] = i end
    local seed = 7
    for i = 27, 2, -1 do
        seed = (seed * 1103515245 + 12345) % 2147483648
        local j = seed % i + 1
        CUBE_ORDER[i], CUBE_ORDER[j] = CUBE_ORDER[j], CUBE_ORDER[i]
    end
end

local function drawCube(cx, cy, size, t, motion)
    local g = love.graphics
    local cycle = CUBE_FILL + CUBE_TURN
    local n = math.floor(t / cycle)
    local p = motion and (t % cycle) or CUBE_FILL * .7
    local filled = math.floor(math.min(1, p / CUBE_FILL) * 27 + .0001)
    local turn = p > CUBE_FILL and (p - CUBE_FILL) / CUBE_TURN or 0
    local pal = CUBE_COLS[(n + (turn >= .5 and 1 or 0)) % #CUBE_COLS + 1]
    if turn >= .5 then filled = 0 end                 -- la cara nueva empieza vacía
    local sx = turn > 0 and math.max(.06, math.abs(math.cos(turn * math.pi))) or 1
    local u = size / 3
    local c30, s30 = .866 * u, .5 * u
    local A, B, D = {c30 * sx, -s30}, {-c30 * sx, -s30}, {0, u}
    local F = {cx, cy - u * .5}                      -- vértice frontal superior: el cubo queda centrado en (cx, cy)
    local on = {}
    for i = 1, filled do on[CUBE_ORDER[i]] = true end
    local function quad(ox, oy, v1, v2, idx, col)
        local ins = .14
        local x0, y0 = ox + (v1[1] + v2[1]) * ins, oy + (v1[2] + v2[2]) * ins
        local a1, a2 = 1 - 2 * ins, 1 - 2 * ins
        local pts = {
            x0, y0,
            x0 + v1[1] * a1, y0 + v1[2] * a1,
            x0 + v1[1] * a1 + v2[1] * a2, y0 + v1[2] * a1 + v2[2] * a2,
            x0 + v2[1] * a2, y0 + v2[2] * a2,
        }
        for k = 1, #pts do pts[k] = math.floor(pts[k] + .5) end
        if on[idx] then
            T.color(col, 1); g.polygon("fill", pts)
            T.color({1,1,1}, .18); g.polygon("line", pts)
        else
            T.color({1,1,1}, .07); g.polygon("fill", pts)
            T.color({1,1,1}, .16); g.polygon("line", pts)
        end
    end
    -- cuerpo oscuro del cubo
    local body = {F[1], F[2], F[1] + 3 * A[1], F[2] + 3 * A[2], F[1] + 3 * A[1] + 3 * B[1], F[2] + 3 * A[2] + 3 * B[2],
        F[1] + 3 * B[1], F[2] + 3 * B[2], F[1] + 3 * B[1] + 3 * D[1], F[2] + 3 * B[2] + 3 * D[2], F[1] + 3 * D[1], F[2] + 3 * D[2],
        F[1] + 3 * A[1] + 3 * D[1], F[2] + 3 * A[2] + 3 * D[2]}
    T.color({.04,.03,.07}, .92)
    g.polygon("fill", body[1], body[2], body[3], body[4], body[5], body[6], body[7], body[8])
    g.polygon("fill", body[1], body[2], body[3], body[4], body[13], body[14], body[11], body[12])
    g.polygon("fill", body[1], body[2], body[7], body[8], body[9], body[10], body[11], body[12])
    local idx = 0
    for i = 0, 2 do for j = 0, 2 do          -- arriba
        idx = idx + 1
        quad(F[1] + i * A[1] + j * B[1], F[2] + i * A[2] + j * B[2], A, B, idx, pal[1])
    end end
    for i = 0, 2 do for k = 0, 2 do          -- derecha
        idx = idx + 1
        quad(F[1] + i * A[1] + k * D[1], F[2] + i * A[2] + k * D[2], A, D, idx, pal[2])
    end end
    for j = 0, 2 do for k = 0, 2 do          -- izquierda
        idx = idx + 1
        quad(F[1] + j * B[1] + k * D[1], F[2] + j * B[2] + k * D[2], B, D, idx, pal[3])
    end end
    T.color({1,1,1}, 1)
end

function S.draw(app)
    B.draw(app, "menu", .25)
    if not st then return end
    local motion = app.data.options.motion
    local k = motion and ease((app.t - st.t0) / .4) or 1
    local old = T.gAlpha
    T.gAlpha = old * k
    local PW, PH = 560, 260
    local px, py = (T.W - PW) / 2, (T.H - PH) / 2 - 20 - (1 - k) * 18
    T.panel(px, py, PW, PH, {gold = true})
    local found = st.phase == "found"
    if st.phase == "error" then
        T.text(MU.errorText(st.error), px + 40, py + 60, "ui", 18, T.red, PW - 80, "center")
        T.button(app, "rq_back", "Volver", px + 170, py + PH - 82, PW - 340, 52, function() leaveQueue(app) end, {style = "gold", size = 19})
    elseif found then
        T.text(st.resume and "Reabriendo tu partida" or "Rival encontrado", px, py + 76, "display", 36, T.green, PW, "center")
        T.text("Preparando el duelo", px, py + 128, "ui", 16, T.muted, PW, "center")
    else
        -- «Buscando rival» con el cubo al lado (el conjunto centrado) y el tiempo debajo
        local label = "Buscando rival"
        local fs = 34
        local tw = T.font("display", fs):getWidth(require("idioma").tr(label))
        local cubeS = 46
        local gap = 26
        local total = tw + gap + cubeS
        local lx = math.floor(px + PW / 2 - total / 2)
        local ly = py + 52
        T.text(label, lx, ly, "display", fs, T.paper, tw + 8, "left")
        drawCube(lx + tw + gap + cubeS / 2, ly + fs * .62 + 6, cubeS, app.t - (st.t0 or 0), motion)
        local w = math.floor(waited(app))
        T.text(MU.clock(w), px, ly + 64, "num", 30, T.gold, PW, "center")
        T.button(app, "rq_cancel", "Cancelar", px + 180, py + PH - 72, PW - 360, 44, function() leaveQueue(app) end,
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
