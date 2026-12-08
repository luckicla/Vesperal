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

-- Animación de espera: un cubito blanco pequeño (rejilla de 7x7 píxeles) que se va rellenando de color de fuera hacia dentro,
-- anillo a anillo; al completarse da una vuelta (flip) hacia un lado, abajo, el otro lado o arriba, y la cara nueva empieza
-- blanca y se rellena con otro color del juego (violeta de Eclipse, naranja de Ascuas, oro, turquesa de Marea, verde de Zarza).
local CUBE_COLS = {
    {.66,.42,.96}, {1.00,.56,.22}, {.98,.80,.34}, {.36,.80,.86}, {.52,.86,.42}, {.86,.30,.52},
}
local CUBE_N = 7                                       -- píxeles por lado (anillos: 4)
local CUBE_FILL, CUBE_HOLD, CUBE_FLIP = 1.25, .18, .32 -- segundos rellenando, quieto lleno y girando
local CUBE_DIRS = {{1, 0}, {0, 1}, {-1, 0}, {0, -1}}   -- derecha, abajo, izquierda, arriba

local function drawCube(cx, cy, size, t, motion)
    local g = love.graphics
    local cycle = CUBE_FILL + CUBE_HOLD + CUBE_FLIP
    local n = motion and math.floor(t / cycle) or 0
    local p = motion and (t % cycle) or CUBE_FILL * .6
    local col = CUBE_COLS[n % #CUBE_COLS + 1]
    local rings = math.ceil(CUBE_N / 2)
    local fillP = math.min(1, p / CUBE_FILL)
    local filledRings = math.floor(fillP * rings + .0001)
    local flip = p > CUBE_FILL + CUBE_HOLD and (p - CUBE_FILL - CUBE_HOLD) / CUBE_FLIP or 0
    local dir = CUBE_DIRS[n % #CUBE_DIRS + 1]
    -- durante la vuelta: primera mitad la cara llena se aplasta hacia el lado del giro; segunda mitad aparece la cara nueva
    -- (blanca) desde el lado contrario
    local sx, sy, ox, oy = 1, 1, 0, 0
    local face = "full"
    if flip > 0 then
        local h = flip < .5 and (1 - flip * 2) or (flip * 2 - 1)
        h = h * h * (3 - 2 * h)
        local sgn = flip < .5 and 1 or -1
        if dir[1] ~= 0 then sx = math.max(.08, h); ox = dir[1] * sgn * (1 - h) * size * .5
        else sy = math.max(.08, h); oy = dir[2] * sgn * (1 - h) * size * .5 end
        face = flip < .5 and "full" or "blank"
    end
    local px = size / CUBE_N
    local w, hgt = size * sx, size * sy
    local x0, y0 = math.floor(cx + ox - w / 2 + .5), math.floor(cy + oy - hgt / 2 + .5)
    local cw, ch = w / CUBE_N, hgt / CUBE_N
    -- sombra suave y borde
    T.color({0,0,0}, .35); g.rectangle("fill", x0 + 2, y0 + 3, math.ceil(w), math.ceil(hgt))
    for i = 0, CUBE_N - 1 do
        for j = 0, CUBE_N - 1 do
            local ring = math.min(i, j, CUBE_N - 1 - i, CUBE_N - 1 - j)   -- 0 = borde, sube hacia el centro
            local c
            if face == "blank" then c = {.94,.92,.98}
            elseif face == "full" and flip > 0 then c = col
            elseif ring < filledRings then c = col
            else c = {.94,.92,.98} end
            -- un poco de relieve: borde exterior algo más oscuro, centro algo más claro
            local lit = ring == 0 and .82 or (ring >= rings - 1 and 1.08 or 1)
            T.color({math.min(1, c[1] * lit), math.min(1, c[2] * lit), math.min(1, c[3] * lit)}, 1)
            g.rectangle("fill", math.floor(x0 + i * cw + .5), math.floor(y0 + j * ch + .5),
                math.max(1, math.floor(x0 + (i + 1) * cw + .5) - math.floor(x0 + i * cw + .5)),
                math.max(1, math.floor(y0 + (j + 1) * ch + .5) - math.floor(y0 + j * ch + .5)))
        end
    end
    -- brillo de la arista superior
    T.color({1,1,1}, .35); g.rectangle("fill", x0, y0, math.ceil(w), math.max(1, math.floor(ch * .5)))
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
        local cubeS = 28
        local gap = 18
        local total = tw + gap + cubeS
        local lx = math.floor(px + PW / 2 - total / 2)
        local ly = py + 52
        T.text(label, lx, ly, "display", fs, T.paper, tw + 8, "left")
        drawCube(lx + tw + gap + cubeS / 2, ly + fs * .58, cubeS, app.t - (st.t0 or 0), motion)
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
