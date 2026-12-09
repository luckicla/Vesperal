-- Animación «¡Rival encontrado!» / «¡Compañero encontrado!» (~1.2 s) común a todas las colas y emparejamientos.
-- Solo se superpone: la red y la partida siguen su curso; la escena llama a F.update/F.draw y abre la partida cuando
-- F.update devuelve true (≤ 1.5 s, o antes si se pulsa para saltarla). Respeta Opciones > movimiento (sin él: fundido).
--
--   F.start(app, {kind = "rival" | "team" | "rivals", me = uid, onDone = fn})
--   F.setPeople(members, ppl?)   -- members = lista de room_state().members (o {user_id, display_name, team, ...});
--                                   puede llegar después de F.start (mientras tanto, siluetas)
--   F.update(app, dt) -> true cuando ha terminado (una sola vez)     F.draw(app)     F.active()
local T = require("ui.theme")
local X = require("ui.fx")
local H = require("online.relay_hud")
local UI = require("online.ui")
local Auth = require("online.auth")
local g = love.graphics

local F = {}
local st

local DUR, DUR_CALM = 1.25, .7
local TITLE = {rival = "¡Rival encontrado!", team = "¡Compañero encontrado!", rivals = "¡Rivales encontrados!"}

local function ease(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end

function F.active() return st ~= nil end

function F.start(app, opts)
    opts = opts or {}
    st = {t0 = app.t, kind = opts.kind or "rival", me = opts.me or Auth.userId(), onDone = opts.onDone, fx = X.new(app),
        motion = app.data.options.motion, left = {}, right = {}, ppl = {}, boom = false, done = false}
    st.dur = st.motion and DUR or DUR_CALM
    pcall(function() app:play("chord") end)
end

function F.setPeople(members)
    if not st or type(members) ~= "table" then return end
    local ppl = H.people(members)
    st.ppl = ppl
    -- tú a la izquierda; todos los demás (rival, rivales o compañeros) enfrente. No se mira el equipo: en duelos y
    -- partidas rápidas las salas pueden traer a todos con team = 1.
    local left, right = {}, {}
    for _, m in ipairs(members) do
        local u = m.user_id
        if u == st.me then left[1] = {uid = u, team = 1}
        else right[#right + 1] = {uid = u, team = st.kind == "team" and 1 or 2} end
    end
    if #left == 0 then left[1] = {uid = st.me, team = 1} end
    st.left, st.right = left, right
end

function F.update(app, dt)
    if not st then return false end
    X.update(st.fx, dt)
    local t = app.t - st.t0
    if st.motion and not st.boom and t >= .5 then
        st.boom = true
        local cx, cy = T.W / 2, 330
        X.flashScreen(st.fx, {1, .95, .8}, .5)
        X.burst(st.fx, cx, cy, T.gold, 36, 360, .9, 6)
        X.ring(st.fx, cx, cy, 40, T.gold, .7)
        pcall(function() app:play("reveal_boom") end)
    elseif not st.motion and not st.boom and t >= .3 then
        st.boom = true
        pcall(function() app:play("ding") end)
    end
    if (t >= st.dur or st.skip) and not st.done then
        st.done = true
        local cb = st.onDone
        st = nil
        if cb then pcall(cb) end
        return true
    end
    return false
end

local function column(list, side, k, cx, cy)
    local n = math.min(#list, 3)
    if n == 0 then
        -- aún sin datos: silueta
        list = {{uid = nil, team = side == -1 and 1 or 2}}
        n = 1
    end
    local r = n > 2 and 40 or 56
    local gap = r * 2 + 26
    for i = 1, n do
        local e = list[i]
        local ty = cy + (i - (n + 1) / 2) * gap
        local tx = cx + side * 430            -- fuera del título (600 px de ancho)
        local off = (1 - k) * (side == -1 and -(tx - (T.X0 - 140)) or ((T.X1 + 140) - tx))
        local art = H.heroArt("starter")
        local a = math.min(1, k * 1.6)
        if e.uid then
            H.portrait(st.ppl, e.uid, tx + off, ty, r, e.team, art, a)
            local nm = UI.fit(H.name(st.ppl, e.uid), "ui", 15, 200)
            UI.userText(nm, tx + off - 100, ty + r + 12, "ui", 15, {.96,.93,1}, 200, "center", a)
        else
            H.portrait({}, "?", tx + off, ty, r, e.team, art, a * .55)
            T.text("?", tx + off - 40, ty - 18, "display", 40, T.paper, 80, "center", a)
        end
    end
end

function F.draw(app)
    if not st then return end
    local t = app.t - st.t0
    local W, cx = T.W, T.W / 2
    -- velo y bandas a todo el ancho visible (T.X0..T.X1), no solo la mesa de 1280x720
    local veil = st.motion and ease(t / .25) or ease(t / .3)
    T.fill({.02, .01, .04}, .72 * veil)
    local band = st.motion and ease((t - .1) / .3) or 1
    local bh = 150 * band
    T.color(T.gold, .16 * veil); g.rectangle("fill", T.X0, 330 - bh / 2, T.X1 - T.X0, bh)
    T.color(T.gold, .8 * veil); g.rectangle("fill", T.X0, 330 - bh / 2 - 2, T.X1 - T.X0, 2)
    g.rectangle("fill", T.X0, 330 + bh / 2, T.X1 - T.X0, 2)
    T.glow(cx, 330, 320, T.gold, .25 * band)
    -- retratos: entran desde los lados hacia el centro
    local k = st.motion and ease((t - .1) / .4) or 1
    column(st.left, -1, k, cx, 330)
    column(st.right, 1, k, cx, 330)
    -- título
    local tk = st.motion and ease((t - .45) / .22) or ease((t - .2) / .3)
    if tk > 0 then
        local scale = st.motion and (1 + (1 - tk) * .6) or 1
        g.push(); g.translate(cx, 330); g.scale(scale, scale)
        T.shadowText(TITLE[st.kind] or TITLE.rival, -300, -30, "display", 54, T.gold, 600, "center", tk)
        g.pop()
        if st.kind == "rival" and #st.right > 0 then T.text("VS", cx - 60, 215, "display", 30, T.paper, 120, "center", tk * .8) end
    end
    X.draw(st.fx)
    T.text("Pulsa para continuar", T.X0, T.Y1 - 40, "ui", 13, T.muted, T.X1 - T.X0, "center", .5 * veil)
    T.hit(app, T.X0, T.Y0, T.X1 - T.X0, T.Y1 - T.Y0, function() if st then st.skip = true end end, "found_skip")
end

return F
