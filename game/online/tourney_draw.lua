-- Torneos: dibujo del cuadro animado (tipo Smash) con cámara de zoom y desplazamiento.
--
-- Una vista (D.new) guarda el cuadro que se ENSEÑA (display) y el último que mandó el servidor (target). Cuando llega uno
-- nuevo se calculan las diferencias (tourney_model.diff) y se reproducen una a una: la partida se ilumina, el ganador se
-- marca, la línea hacia la siguiente ronda se enciende y el retrato viaja hasta su hueco. Los que caen en doble
-- eliminación vuelan al cuadro de perdedores. Todo respeta las opciones «movimiento» y «partículas» del juego.
-- Solo usa recursos del juego: retratos de art/retratos, iconos de art/iconos, fuentes y efectos de ui/*.
local I = require("online.i18n_torneos")
local T = require("ui.theme")
local FX = require("ui.fx")
local Model = require("online.tourney_model")
local Lay = require("online.tourney_layout")
local UI = require("online.ui")
local g = love.graphics

local D = {}
Model.fmt = function(t, ...) return I.f(t, ...) end   -- los nombres de ronda salen ya traducidos

D.ROW, D.STRIP = 24, 14        -- alto de cada jugador y de la franja de arriba
D.MINZ, D.MAXZ = .16, 2.4

local PANEL = {.105, .078, .145}
local STRIP = {.065, .045, .095}
local WIN_FILL = {.30, .21, .09}

local function ease(t) t = math.max(0, math.min(1, t)); return t * t * (3 - 2 * t) end
local function easeOut(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end
local function clamp(x, a, b) return math.max(a, math.min(b, x)) end

local function copy(t)
    if type(t) ~= "table" or getmetatable(t) then return t end
    local c = {}
    for k, v in pairs(t) do c[k] = copy(v) end
    return c
end
D.copy = copy

-- Retratos ---------------------------------------------------------------------------------------------------------------
-- Si existe online/avatars.lua (parte del menú) se usa; si no, una caché mínima con la misma idea: la foto del jugador
-- (Storage) y, mientras baja o si no tiene, su inicial sobre un color. La foto propia es perfil.png del juego.
local okAv, Av = pcall(require, "online.avatars")
if not okAv or type(Av) ~= "table" or type(Av.image) ~= "function" then Av = nil end

local own = {}          -- caché mínima si no hay avatars.lua
local ownActive = 0
local TINTS = {{.34,.20,.46}, {.18,.30,.50}, {.46,.22,.22}, {.20,.40,.30}, {.46,.34,.16}, {.30,.22,.50}}
local function tint(name)
    local h = 0
    for i = 1, #name do h = (h * 31 + name:byte(i)) % 997 end
    return TINTS[h % #TINTS + 1]
end

local function pixelate(src)
    local RES = 40
    local sw, sh = src:getDimensions()
    local side = math.min(sw, sh)
    local ox, oy = (sw - side) / 2, (sh - side) / 2
    local out = love.image.newImageData(RES, RES)
    local step = side / RES
    for j = 0, RES - 1 do
        for i = 0, RES - 1 do
            local r, gg, b = 0, 0, 0
            for _, d in ipairs({{.25,.25}, {.75,.25}, {.25,.75}, {.75,.75}}) do
                local sx = math.min(sw - 1, math.floor(ox + (i + d[1]) * step))
                local sy = math.min(sh - 1, math.floor(oy + (j + d[2]) * step))
                local r2, g2, b2 = src:getPixel(sx, sy)
                r, gg, b = r + r2, gg + g2, b + b2
            end
            out:setPixel(i, j, r / 4, gg / 4, b / 4, 1)
        end
    end
    local ok, im = pcall(g.newImage, out)
    if ok then im:setFilter("nearest", "nearest"); return im end
end

local function ownImage(path)
    if type(path) ~= "string" or path == "" then return nil end
    local ok, Api = pcall(require, "online.api")
    if not ok or not Api.available() then return nil end
    local e = own[path]
    if not e then e = {}; own[path] = e end
    if not e.img and not e.loading and ownActive < 2 and (not e.failAt or love.timer.getTime() - e.failAt > 60) then
        e.loading = true; ownActive = ownActive + 1
        Api.avatar_download(path, function(okD, bytes)
            ownActive = ownActive - 1; e.loading = false
            if okD then
                local okI, img = pcall(function()
                    return pixelate(love.image.newImageData(love.filesystem.newFileData(bytes, "avatar.png")))
                end)
                if okI and img then e.img = img else e.failAt = love.timer.getTime() end
            else
                e.failAt = love.timer.getTime()
            end
        end)
    end
    return e.img
end

local function initial(name)
    name = tostring(name or "?")
    local c = name:match("^[%z\1-\127\194-\244][\128-\191]*") or "?"
    return T.upper(c)
end

-- Retrato cuadrado de un jugador (u = {user_id, username, display_name, avatar_path}). me = es el jugador de este equipo.
function D.portrait(app, u, x, y, size, a, mine)
    a = a or 1
    local img
    if mine then
        local V = require("ui.cardview")
        if V.hasProfile() then img = V.pixelated(V.PROFILE, 32) end
    end
    if not img and u then img = Av and Av.image(u.avatar_path) or (not Av and ownImage(u.avatar_path)) end
    T.rrect(x - 1, y - 1, size + 2, size + 2, 3, {.03,.02,.05}, a)
    if img then
        T.drawCover(img, x, y, size, size, a)
    elseif mine and (T.image("art/retratos/jugador.png")) then
        T.drawCover(T.image("art/retratos/jugador.png"), x, y, size, size, a)
    else
        local name = u and (u.username or u.display_name) or "?"
        T.rrect(x, y, size, size, 2, tint(name), a)
        T.color({1,1,1}, .08 * a); g.rectangle("fill", x, y, size, math.max(1, size * .1))
        local fs = math.max(8, math.floor(size * .58))
        UI.userText(initial(u and (u.display_name ~= "" and u.display_name or u.username)), x, y + (size - fs * 1.12) / 2 + 1, "display", fs, T.paper, size, "center", a)
    end
end

-- Creación ----------------------------------------------------------------------------------------------------------------
function D.new(app)
    local v = {
        app = app, cam = {x = 0, y = 0, z = 1, tx = 0, ty = 0, tz = 1},
        rect = {x = 24, y = 150, w = 1232, h = 520},
        display = nil, target = nil, players = {}, me = nil,
        stages = nil, layout = nil, sig = nil, view = nil,
        queue = {}, cur = nil, fly = {}, pulse = {}, lit = {},
        fx = FX.new(app), nameCache = {}, t = 0,
        hover = nil, drag = nil, selected = nil,
        mine = {matches = {}, edges = {}},
        onChampion = nil, onEvent = nil, onClickNode = nil,
    }
    return v
end

function D.setPlayers(v, players, me)
    v.players = Model.playerMap(players)
    v.me = me
    v.nameCache = {}
end

-- Qué fases enseña (por ejemplo {"main"} o {"w","l","f"}); recalcula el diseño y encaja la cámara.
function D.setView(v, key, stages, fit)
    v.view, v.stages = key, stages
    v.sig = nil
    v.relayoutFit = fit ~= false
end

local function relayout(v)
    local b = v.display
    if not b or not v.stages then v.layout = nil; return end
    local sig = (v.view or "") .. "|" .. Lay.signature(b)
    if sig == v.sig and v.layout then return end
    v.sig = sig
    v.layout = Lay.bracket(b, v.stages)
    if v.relayoutFit then D.start(v); v.relayoutFit = false end
end

-- Cámara ----------------------------------------------------------------------------------------------------------------
local function clampCam(v)
    local c, L, r = v.cam, v.layout, v.rect
    if not L then return end
    local hw, hh = r.w / 2 / c.tz, r.h / 2 / c.tz
    if L.w <= hw * 2 then c.tx = L.w / 2 else c.tx = clamp(c.tx, hw - 60 / c.tz, L.w - hw + 60 / c.tz) end
    if L.h <= hh * 2 then c.ty = L.h / 2 else c.ty = clamp(c.ty, hh - 60 / c.tz, L.h - hh + 60 / c.tz) end
end

function D.fit(v, instant)
    local L = v.layout
    if not L or L.w <= 0 then return end
    local c = v.cam
    c.tz = Lay.fit(L, v.rect.w - 30, v.rect.h - 20, D.MINZ, 1.1)
    c.tx, c.ty = L.w / 2, L.h / 2
    clampCam(v)
    if instant or not v.app.data.options.motion then c.x, c.y, c.z = c.tx, c.ty, c.tz end
end

function D.focus(v, nd, zoom)
    if not nd then return end
    local c = v.cam
    c.tz = clamp(zoom or math.max(c.tz, .9), D.MINZ, D.MAXZ)
    c.tx, c.ty = nd.x + nd.w / 2, nd.y + nd.h / 2
    clampCam(v)
    if not v.app.data.options.motion then c.x, c.y, c.z = c.tx, c.ty, c.tz end
end

-- Mi partida: la que estoy jugando, la siguiente pendiente o la última que jugué.
function D.myNode(v)
    local L, b = v.layout, v.display
    if not (L and b and v.me) then return nil end
    local list = Model.userMatches(b, v.me)
    local pick
    for _, m in ipairs(list) do if L.nodes[m.id] and m.status == "playing" then pick = m end end
    if not pick then for _, m in ipairs(list) do if L.nodes[m.id] and m.status == "pending" then pick = m; break end end end
    if not pick then for _, m in ipairs(list) do if L.nodes[m.id] and m.status ~= "void" then pick = m end end end
    return pick and L.nodes[pick.id] or nil, pick
end

function D.focusMine(v) D.focus(v, (D.myNode(v)), 1) end

-- Vista inicial: todo el cuadro si cabe con letra legible; si no, la zona que importa (mi partida, la primera sin jugar).
function D.start(v)
    D.fit(v, true)
    local c = v.cam
    if c.tz >= .62 or not v.layout then return end
    local nd = D.myNode(v)
    if not nd and v.display then
        for _, id in ipairs(v.layout.order) do
            local m = findIn(v.display, id)
            if m and (m.status == "playing" or m.status == "pending") and (m.a or m.b) then nd = v.layout.nodes[id]; break end
        end
    end
    if not nd then return end
    c.tz = .8
    c.tx, c.ty = nd.x + nd.w / 2 + 120, nd.y + nd.h / 2
    clampCam(v)
    c.x, c.y, c.z = c.tx, c.ty, c.tz
end

function D.zoomBy(v, k, sx, sy)
    local c, r = v.cam, v.rect
    local nz = clamp(c.tz * k, D.MINZ, D.MAXZ)
    if sx then
        -- el punto del mundo bajo el ratón se queda quieto
        local wx = c.tx + (sx - (r.x + r.w / 2)) / c.tz
        local wy = c.ty + (sy - (r.y + r.h / 2)) / c.tz
        c.tx = wx - (sx - (r.x + r.w / 2)) / nz
        c.ty = wy - (sy - (r.y + r.h / 2)) / nz
    end
    c.tz = nz
    clampCam(v)
end

function D.toWorld(v, sx, sy)
    local c, r = v.cam, v.rect
    return c.x + (sx - (r.x + r.w / 2)) / c.z, c.y + (sy - (r.y + r.h / 2)) / c.z
end
function D.toScreen(v, wx, wy)
    local c, r = v.cam, v.rect
    return r.x + r.w / 2 + (wx - c.x) * c.z, r.y + r.h / 2 + (wy - c.y) * c.z
end

-- Estado del cuadro y animación ---------------------------------------------------------------------------------------
local RESULT = {"status", "winner", "loser", "score", "reason", "match_id", "started_at", "show_by"}

local function copyResult(dst, src)
    for _, k in ipairs(RESULT) do dst[k] = copy(src[k]) end
end

local function findIn(b, id)
    for _, r in ipairs(b.rounds or {}) do
        for _, m in ipairs(r.matches or {}) do if m.id == id then return m, r end end
    end
end

local function refreshMine(v)
    v.mine = v.display and v.me and Model.pathOf(v.display, v.me) or {matches = {}, edges = {}}
end

-- Pone el cuadro de golpe (primera vez o con el movimiento desactivado).
local function snap(v, b)
    v.display = copy(b)
    v.queue, v.cur, v.fly = {}, nil, {}
    refreshMine(v)
    relayout(v)
end

-- Las liguillas, el suizo y los grupos se enseñan en tablas y listas: sus resultados se ponen al instante, sin animar.
local INSTANT_STAGE = {league = true, swiss = true, group = true}

local function stageOfId(b, id)
    local m, r = findIn(b, id)
    return r and r.stage
end

-- Pasa al cuadro enseñado lo que no se anima (resultados de liguilla, tablas...). Devuelve los sucesos que sí hay que animar.
local function applyInstant(v, b, evs)
    local keep = {}
    for _, ev in ipairs(evs) do
        local instant = false
        if ev.kind == "round" then
            local tr
            for _, r in ipairs(b.rounds or {}) do if r.id == ev.id then tr = r end end
            if tr and INSTANT_STAGE[tr.stage] then
                v.display.rounds[#v.display.rounds + 1] = copy(tr)
                v.display.round = b.round
                instant = true
            end
        elseif ev.id and INSTANT_STAGE[stageOfId(b, ev.id) or ""] then
            local m = findIn(v.display, ev.id)
            local tm = findIn(b, ev.id)
            if m and tm then
                copyResult(m, tm)
                m.a, m.b = tm.a, tm.b
            end
            instant = true
        end
        if not instant then keep[#keep + 1] = ev end
    end
    -- tablas y datos sueltos
    for _, k in ipairs({"tables", "dropped", "forfeits", "swiss_total", "opts", "groups", "players", "seeds"}) do v.display[k] = copy(b[k]) end
    return keep
end

-- Cuadro nuevo del servidor. animate = false lo pone sin animar.
function D.setBracket(v, b, animate)
    if not b then return end
    if v.target and (b.rev or 0) < (v.target.rev or 0) then return end   -- una respuesta vieja que llegó tarde
    local old = v.target
    v.target = b
    if not v.display or animate == false or not v.app.data.options.motion then snap(v, b); return end
    local evs = Model.diff(old or v.display, b)
    evs = applyInstant(v, b, evs)
    if #evs == 0 then
        -- cambios sin sucesos (puntuaciones, tablas): se ponen sin más cuando no hay animación en curso
        if not v.cur and #v.queue == 0 then snap(v, b) end
        return
    end
    if #evs > 60 then snap(v, b); return end
    for _, e in ipairs(evs) do v.queue[#v.queue + 1] = e end
end

function D.busy(v) return v.cur ~= nil or #v.queue > 0 or #v.fly > 0 end

-- Camino de un jugador de una partida a su hueco en la siguiente (en coordenadas de mundo).
local function slotPoint(nd, side)
    return nd.x + 5 + 10, nd.y + D.STRIP + (side == "a" and 0 or D.ROW) + D.ROW / 2
end

local function pathLength(pts)
    local total, segs = 0, {}
    for i = 2, #pts do
        local l = math.sqrt((pts[i][1] - pts[i - 1][1]) ^ 2 + (pts[i][2] - pts[i - 1][2]) ^ 2)
        segs[#segs + 1] = l
        total = total + l
    end
    return total, segs
end

local function pathAt(pts, segs, total, p)
    local d = clamp(p, 0, 1) * total
    for i, l in ipairs(segs) do
        if d <= l or i == #segs then
            local k = l > 0 and clamp(d / l, 0, 1) or 1
            return pts[i][1] + (pts[i + 1][1] - pts[i][1]) * k, pts[i][2] + (pts[i + 1][2] - pts[i][2]) * k
        end
        d = d - l
    end
    return pts[#pts][1], pts[#pts][2]
end

local function edgeFor(v, from, to, side)
    if not v.layout then return nil end
    for _, e in ipairs(v.layout.edges) do
        if e.from == from and e.to == to and e.side == side then return e end
    end
end

-- Curva (Bézier) para los que caen al cuadro de perdedores.
local function dropPath(a, b)
    local pts = {}
    local cx, cy = (a[1] + b[1]) / 2 + 40, math.min(a[2], b[2]) - 30
    for i = 0, 16 do
        local t = i / 16
        local x = (1 - t) ^ 2 * a[1] + 2 * (1 - t) * t * cx + t ^ 2 * b[1]
        local y = (1 - t) ^ 2 * a[2] + 2 * (1 - t) * t * cy + t ^ 2 * b[2]
        pts[#pts + 1] = {x, y}
    end
    return pts
end

local function startStep(v, ev)
    local b, tb = v.display, v.target
    local step = {kind = ev.kind, ev = ev, t = 0, dur = .4, applied = {}}
    if ev.kind == "start" then
        local m = findIn(b, ev.id)
        local tm = tb and findIn(tb, ev.id)
        if m and tm then copyResult(m, tm) end
        step.dur = .7
        v.pulse[ev.id] = 1
    elseif ev.kind == "done" then
        local m = findIn(b, ev.id)
        local tm = tb and findIn(tb, ev.id)
        if m and tm then copyResult(m, tm) end
        step.dur = 1.5
        step.fills = {}
        -- los huecos que rellena esta partida (ganador adelante, perdedor al otro cuadro)
        for _, q in ipairs(v.queue) do
            if q.kind == "fill" and q.from == ev.id then step.fills[#step.fills + 1] = q end
        end
        for _, f in ipairs(step.fills) do
            for i = #v.queue, 1, -1 do if v.queue[i] == f then table.remove(v.queue, i) end end
        end
        v.pulse[ev.id] = 1
        if v.layout and v.layout.nodes[ev.id] then
            local nd = v.layout.nodes[ev.id]
            local sx, sy = D.toScreen(v, nd.x + nd.w / 2, nd.y + nd.h / 2)
            if v.app.data.options.particles then FX.burst(v.fx, sx, sy, T.gold, 10, 120, .6, 4) end
        end
        if #step.fills == 0 then step.dur = .9 end
        v.app:play("tap")
    elseif ev.kind == "fill" then
        step.dur = .55
    elseif ev.kind == "round" then
        local r = tb and (function()
            for _, rr in ipairs(tb.rounds or {}) do if rr.id == ev.id then return rr end end
        end)()
        if r then
            local rc = copy(r)
            local elim = rc.stage == "main" or rc.stage == "w" or rc.stage == "l" or rc.stage == "f" or rc.stage == "ko"
            if elim then
                -- la eliminatoria aparece vacía y los jugadores llegan con sus «fill»
                for _, m in ipairs(rc.matches) do m.a, m.b = nil, nil end
            end
            b.rounds[#b.rounds + 1] = rc
            b.round = tb.round
            relayout(v)
        end
        step.dur = .6
    elseif ev.kind == "champion" then
        step.dur = .9
    end
    return step
end

local function applyFill(v, f, silent)
    local m = findIn(v.display, f.id)
    if m then m[f.side] = f.user end
    v.pulse[f.id] = 1
    local nd = v.layout and v.layout.nodes[f.id]
    if nd and not silent then
        local px, py = slotPoint(nd, f.side)
        local sx, sy = D.toScreen(v, px, py)
        FX.burst(v.fx, sx, sy, T.gold, 7, 90, .5, 3)
        FX.ring(v.fx, sx, sy, 16 * v.cam.z, T.gold, .4)
    end
end

-- Prepara los portretes que vuelan al empezar la parte «viaje» de una partida terminada.
local function launchFlights(v, step)
    local ev = step.ev
    local L = v.layout
    step.flights = {}
    if not L or not L.nodes[ev.id] then return end
    local from = L.nodes[ev.id]
    for _, f in ipairs(step.fills) do
        local to = L.nodes[f.id]
        if to then
            local e = edgeFor(v, ev.id, f.id, f.side)
            local pts
            local sx = from.x + from.w - 14
            local winnerSide = (findIn(v.display, ev.id) or {}).a == f.user and "a" or "b"
            local sy = from.y + D.STRIP + (winnerSide == "a" and 0 or D.ROW) + D.ROW / 2
            local tx, ty = slotPoint(to, f.side)
            if f.via == "w" and e then
                pts = {{sx, sy}, {from.x + from.w + 2, from.y + from.h / 2}}
                for i = 2, #e.pts do pts[#pts + 1] = e.pts[i] end
                pts[#pts] = {tx, ty}
                step.edge = e
            else
                pts = dropPath({sx, sy}, {tx, ty})
            end
            local total, segs = pathLength(pts)
            step.flights[#step.flights + 1] = {fill = f, pts = pts, segs = segs, total = total, user = f.user, via = f.via}
        end
    end
end

local function finishStep(v, step)
    if step.kind == "fill" then applyFill(v, step.ev)
    elseif step.kind == "done" then
        for _, f in ipairs(step.fills or {}) do if not step.applied[f] then applyFill(v, f); step.applied[f] = true end end
    elseif step.kind == "champion" then
        v.display.champion = step.ev.user
        if v.onChampion then v.onChampion(step.ev.user) end
    end
    refreshMine(v)
end

local function updateAnim(v, dt)
    local app = v.app
    if not v.cur then
        local ev = table.remove(v.queue, 1)
        if not ev then
            -- sin nada más: lo que quede distinto en los datos se pone sin animar
            if v.target and v.display and v.dirty then v.dirty = false; snap(v, v.target) end
            return
        end
        v.cur = startStep(v, ev)
        v.dirty = true
        if v.onEvent then v.onEvent(ev) end
        if ev.kind == "done" then launchFlights(v, v.cur) end
        refreshMine(v)
    end
    local s = v.cur
    local speed = 1 + math.min(2, #v.queue * .25)
    s.t = s.t + dt * speed
    if s.kind == "done" then
        local k = s.t / s.dur
        for i, f in ipairs(s.fills or {}) do
            if k >= .68 and not s.applied[f] then
                s.applied[f] = true
                applyFill(v, f)
                app:play("ding")
            end
        end
    end
    if s.t >= s.dur then
        finishStep(v, s)
        v.cur = nil
    end
end

function D.update(v, app, dt)
    v.t = v.t + dt
    local c = v.cam
    -- arrastrar el cuadro con el ratón
    local d = v.drag
    if d then
        if love.mouse.isDown(1) then
            local dx, dy = app.mx - d.mx, app.my - d.my
            if math.abs(dx) + math.abs(dy) > 6 then d.moved = true end
            if d.moved then
                c.tx, c.ty = d.cx - dx / c.tz, d.cy - dy / c.tz
                clampCam(v)
                c.x, c.y = c.tx, c.ty
            end
        end
    end
    local k = math.min(1, dt * 9)
    c.x = c.x + (c.tx - c.x) * k
    c.y = c.y + (c.ty - c.y) * k
    c.z = c.z * (c.tz / c.z) ^ k
    for id, p in pairs(v.pulse) do
        v.pulse[id] = p - dt * 1.4
        if v.pulse[id] <= 0 then v.pulse[id] = nil end
    end
    relayout(v)
    updateAnim(v, dt)
    FX.update(v.fx, dt)
    -- el ratón sobre una partida
    v.hover = nil
    local r = v.rect
    if v.layout and not app.blockHover and not app.modal and T.inside(r.x, r.y, r.w, r.h, app.mx, app.my) and not v.overUi then
        local wx, wy = D.toWorld(v, app.mx, app.my)
        for id, nd in pairs(v.layout.nodes) do
            if wx >= nd.x and wx <= nd.x + nd.w and wy >= nd.y and wy <= nd.y + nd.h then
                local m = findIn(v.display, id)
                if m and m.status ~= "void" then v.hover = id end
                break
            end
        end
    end
end

-- Ratón -----------------------------------------------------------------------------------------------------------------
function D.mousepressed(v, app, x, y, b)
    local r = v.rect
    if b ~= 1 or not T.inside(r.x, r.y, r.w, r.h, x, y) then return false end
    for _, h in ipairs(app.hits or {}) do
        if T.inside(h.x, h.y, h.w, h.h, x, y) then return false end    -- un botón por encima
    end
    v.drag = {mx = x, my = y, cx = v.cam.tx, cy = v.cam.ty, moved = false}
    return true
end

function D.mousereleased(v, app, x, y, b)
    local d = v.drag
    v.drag = nil
    if d and not d.moved and v.hover and v.onClickNode then v.onClickNode(v.hover) end
end

function D.wheel(v, app, dy)
    local r = v.rect
    if not T.inside(r.x, r.y, r.w, r.h, app.mx, app.my) then return false end
    D.zoomBy(v, 1.18 ^ dy, app.mx, app.my)
    return true
end

function D.key(v, key)
    local c = v.cam
    local step = 80 / c.tz
    if key == "+" or key == "=" or key == "kp+" then D.zoomBy(v, 1.25)
    elseif key == "-" or key == "kp-" then D.zoomBy(v, 1 / 1.25)
    elseif key == "0" or key == "f" then D.fit(v)
    elseif key == "m" then D.focusMine(v)
    elseif key == "left" then c.tx = c.tx - step; clampCam(v)
    elseif key == "right" then c.tx = c.tx + step; clampCam(v)
    elseif key == "up" then c.ty = c.ty - step; clampCam(v)
    elseif key == "down" then c.ty = c.ty + step; clampCam(v)
    else return false end
    return true
end

-- Dibujo de una partida ---------------------------------------------------------------------------------------------
local function userOf(v, uid) return uid and v.players[uid] or nil end

local function fitted(v, uid, w, size)
    local key = tostring(uid) .. ":" .. w .. ":" .. size
    local s = v.nameCache[key]
    if not s then
        s = UI.fit(Model.nameOf(v.players, uid), "ui", size, w)
        v.nameCache[key] = s
    end
    return s
end

local SHORT = {w = "Ganador", l = "Perdedor"}
local function placeholder(v, m, side, nd)
    local src = m[side .. "_src"]
    if not src then return "Por decidir" end
    if src.k == "void" then return "Descansa" end
    if src.k == "w" or src.k == "l" then
        local f = v.layout and v.layout.nodes[src.m]
        local fm = v.display and findIn(v.display, src.m)
        if fm and fm.status == "void" then return "Descansa" end
        local n = f and f.num
        if n then return (SHORT[src.k] or "Ganador") .. " #" .. n end
        return SHORT[src.k] or "Por decidir"
    end
    if src.k == "grp" then
        return I.f("%d.º del grupo %s", src.r, string.char(65 + src.g))
    end
    return "Por decidir"
end

local STATUS_TEXT = {playing = "EN JUEGO", pending = "", done = "", bye = "DESCANSA"}
local REASON_TEXT = {
    no_show = "NO SE PRESENTÓ", walkover = "INCOMPARECENCIA", timeout = "TIEMPO", both_absent = "AUSENTES",
    abandoned = "ABANDONO", withdrawn = "RETIRADA",
}

-- Dibuja una fila de jugador dentro de una partida.
local function drawRow(v, app, nd, m, side, ry, lod, state)
    local uid = m[side]
    local a = 1
    local isWin = m.status == "done" and uid and m.winner == uid
    local isLose = m.status == "done" and uid and m.loser == uid
    if isLose then a = .5 end
    local x, w = nd.x + 3, nd.w - 6
    if isWin then
        T.rrect(x, ry, w, D.ROW - 1, 3, WIN_FILL, 1)
        T.color(T.gold, .9); g.rectangle("fill", x, ry + 1, 3, D.ROW - 3)
    end
    local px = x + 6
    if uid then
        local mine = uid == v.me
        if lod ~= "low" then D.portrait(app, userOf(v, uid), px, ry + 2, D.ROW - 5, a, mine)
        else
            -- muy lejos: solo el retrato pequeño y una barra
            D.portrait(app, userOf(v, uid), px, ry + 4, D.ROW - 10, a, mine)
            T.color(isWin and T.gold or T.muted, .55 * a)
            g.rectangle("fill", px + D.ROW - 3, ry + 9, math.min(w - 40, 60), 4)
        end
        if lod == "full" then
            local sc = m.score and (side == "a" and m.score.a or m.score.b)
            local nameW = w - (D.ROW - 5) - 18 - ((sc ~= nil) and 22 or 0)
            local nm = fitted(v, uid, nameW, 13)
            UI.userText(nm, px + D.ROW - 5 + 7, ry + 4, "ui", 13, isWin and T.gold or (mine and T.paper or {.90,.86,.80}), nil, nil, a)
            if sc ~= nil then
                T.text(tostring(sc), x + w - 24, ry + 4, "bold", 13, isWin and T.gold or T.muted, 20, "right", a)
            elseif isWin then
                T.icon("crown", x + w - 12, ry + D.ROW / 2, 7, T.gold, .9)
            end
        elseif lod == "mid" then
            T.color(isWin and T.gold or T.muted, .5 * a)
            g.rectangle("fill", px + D.ROW - 5 + 6, ry + 8, math.min(w - 50, 10 + #Model.nameOf(v.players, uid) * 5), 6)
        end
    else
        local txt = placeholder(v, m, side, nd)
        if lod == "full" then
            T.text(txt, px + 2, ry + 4, "ui", 12, T.faint, nd.w - 24, "left", .9)
        elseif lod == "mid" then
            T.color(T.faint, .4); g.rectangle("fill", px + 4, ry + 9, 60, 5)
        end
    end
end

local function drawNode(v, app, nd, m, lod)
    local L = v.layout
    local pulse = v.pulse[nd.id] or 0
    local mineHere = v.mine.matches[nd.id]
    local playing = m.status == "playing"
    local hover = v.hover == nd.id
    local done = m.status == "done" or m.status == "bye"
    local x, y, w, h = nd.x, nd.y, nd.w, nd.h
    -- sombra, borde y fondo
    T.rrect(x, y + 4, w, h, 6, {0,0,0}, .35)
    local border = T.line
    if mineHere then border = T.mix(T.goldDk, T.gold, .5 + .5 * math.sin(v.t * 3) * (playing and 1 or 0)) end
    if playing and not mineHere then border = T.mix(T.blue, {1,1,1}, .35 * (math.sin(v.t * 5) * .5 + .5)) end
    if hover then border = T.mix(border, {1,1,1}, .35) end
    if pulse > 0 then border = T.mix(border, {1,1,1}, ease(pulse)) end
    T.rrect(x - 1.5, y - 1.5, w + 3, h + 3, 7, border, 1)
    T.rrect(x, y, w, h, 6, PANEL, 1)
    if pulse > 0 then T.glow(x + w / 2, y + h / 2, 150, T.gold, .45 * ease(pulse)) end
    if playing then T.glow(x + w / 2, y + h / 2, 130, T.blue, .12 + .06 * math.sin(v.t * 5)) end
    -- franja superior
    T.rrect(x + 2, y + 2, w - 4, D.STRIP - 1, 4, STRIP, 1)
    if lod == "full" then
        if nd.num then T.text("#" .. nd.num, x + 8, y + 2, "ui", 10, T.muted, 40, "left") end
        local st = STATUS_TEXT[m.status]
        if m.status == "done" and m.reason and REASON_TEXT[m.reason] then st = REASON_TEXT[m.reason] end
        if st and st ~= "" then
            local col = playing and T.blue or T.faint
            local alpha = playing and (.7 + .3 * math.sin(v.t * 6)) or .9
            T.text(st, x + 8, y + 2, "ui", 10, col, w - 16, "right", alpha)
        end
    elseif lod == "mid" and nd.num then
        T.text("#" .. nd.num, x + 8, y + 2, "ui", 10, T.muted, 40, "left")
    end
    drawRow(v, app, nd, m, "a", y + D.STRIP, lod)
    T.color({1,1,1}, .06); g.rectangle("fill", x + 5, y + D.STRIP + D.ROW - 1, w - 10, 1)
    drawRow(v, app, nd, m, "b", y + D.STRIP + D.ROW, lod)
    if m.status == "bye" then
        -- el que descansa: la fila vacía lo dice
    end
end

-- Líneas -----------------------------------------------------------------------------------------------------------------
local function drawPoly(pts, upto)
    -- polilínea completa o hasta una fracción de su longitud
    local total, segs = pathLength(pts)
    if upto then
        local dist = upto * total
        local line = {pts[1][1], pts[1][2]}
        for i, l in ipairs(segs) do
            if dist >= l then
                line[#line + 1] = pts[i + 1][1]; line[#line + 1] = pts[i + 1][2]
                dist = dist - l
            else
                local k = l > 0 and dist / l or 0
                line[#line + 1] = pts[i][1] + (pts[i + 1][1] - pts[i][1]) * k
                line[#line + 1] = pts[i][2] + (pts[i + 1][2] - pts[i][2]) * k
                break
            end
        end
        if #line >= 4 then g.line(line) end
    else
        local flat = {}
        for _, p in ipairs(pts) do flat[#flat + 1] = p[1]; flat[#flat + 1] = p[2] end
        g.line(flat)
    end
end

local function drawDotted(pts)
    local total, segs = pathLength(pts)
    local pos = 0
    local on = true
    local idx, accum = 1, 0
    local d = 0
    while d < total do
        local x1, y1 = (function() local x, y = pathAt(pts, segs, total, d / total); return x, y end)()
        local nd2 = math.min(total, d + 7)
        local x2, y2 = pathAt(pts, segs, total, nd2 / total)
        g.line(x1, y1, x2, y2)
        d = d + 14
    end
end

local function edgeState(v, e)
    local b = v.display
    local fm, tm = findIn(b, e.from), findIn(b, e.to)
    if not fm or not tm then return "off" end
    if tm.status == "void" then return "off" end
    local fin = fm.status == "done" or fm.status == "bye"
    local landed = fin and fm.winner and (tm.a == fm.winner or tm.b == fm.winner)
    if e.kind == "reset" then return (tm.status ~= "pending" or tm.a) and "lit" or "idle" end
    if landed then return "lit" end
    return "idle"
end

local function drawEdges(v, app)
    local L = v.layout
    g.setLineStyle("rough")
    local animEdge = v.cur and v.cur.kind == "done" and v.cur.edge
    local mine = v.mine
    for pass = 1, 3 do
        for _, e in ipairs(L.edges) do
            local st = edgeState(v, e)
            local isMine = mine.edges[e.key]
            local fm = findIn(v.display, e.from)
            local future = not isMine and fm and v.me and (fm.a == v.me or fm.b == v.me) and fm.status ~= "done" and fm.status ~= "bye"
                and st ~= "off"
            if pass == 1 and st ~= "off" and not isMine and st == "idle" and not future then
                g.setLineWidth(3); T.color(T.line, .55); drawPoly(e.pts)
            elseif pass == 2 and st == "lit" and not isMine then
                g.setLineWidth(3); T.color({.86,.80,.72}, .9); drawPoly(e.pts)
                g.setLineWidth(7); T.color({.86,.80,.72}, .10); drawPoly(e.pts)
            elseif pass == 3 then
                if isMine and st == "lit" then
                    g.setLineWidth(4); T.color(T.gold, 1); drawPoly(e.pts)
                    local mode = g.getBlendMode(); g.setBlendMode("add")
                    g.setLineWidth(9); T.color(T.gold, .16 + .06 * math.sin(v.t * 2.5)); drawPoly(e.pts)
                    g.setBlendMode(mode)
                elseif future then
                    g.setLineWidth(3); T.color(T.gold, .55 + .2 * math.sin(v.t * 3)); drawDotted(e.pts)
                end
            end
        end
    end
    -- la línea que se está encendiendo ahora mismo
    if animEdge and v.cur then
        local s = v.cur
        local p = ease((s.t / s.dur - .30) / .38)
        if p > 0 then
            local mode = g.getBlendMode()
            g.setLineWidth(4); T.color(T.gold, 1); drawPoly(animEdge.pts, p)
            g.setBlendMode("add")
            g.setLineWidth(10); T.color(T.gold, .25); drawPoly(animEdge.pts, p)
            local total, segs = pathLength(animEdge.pts)
            local hx, hy = pathAt(animEdge.pts, segs, total, p)
            T.glow(hx, hy, 34, {1,.92,.6}, .9 * (1 - math.abs(p - .5) * .6))
            g.setBlendMode(mode)
        end
    end
    g.setLineWidth(1)
    g.setLineStyle("smooth")
end

-- Retratos en vuelo -------------------------------------------------------------------------------------------------------
local function drawFlights(v, app)
    local s = v.cur
    if not s or s.kind ~= "done" or not s.flights then return end
    local k = s.t / s.dur
    local p = ease((k - .30) / .38)
    if k < .30 or p >= 1 then return end
    for _, f in ipairs(s.flights) do
        local x, y = pathAt(f.pts, f.segs, f.total, p)
        local lift = math.sin(p * math.pi)
        local size = (D.ROW - 5) * (1 + .55 * lift)
        local mode = g.getBlendMode(); g.setBlendMode("add")
        -- estela
        for i = 1, 5 do
            local tx, ty = pathAt(f.pts, f.segs, f.total, math.max(0, p - i * .035))
            T.glow(tx, ty, 14 - i * 1.6, f.via == "l" and T.red or T.gold, .35 - i * .05)
        end
        g.setBlendMode(mode)
        T.rrect(x - size / 2 - 2, y - size / 2 + 4, size + 4, size + 4, 3, {0,0,0}, .35 * lift)
        D.portrait(app, userOf(v, f.user), x - size / 2, y - size / 2, size, 1, f.user == v.me)
        T.rrect(x - size / 2 - 1.5, y - size / 2 - 1.5, size + 3, size + 3, 3, f.via == "l" and T.red or T.gold, .9, "line")
    end
end

-- Cuadro completo ---------------------------------------------------------------------------------------------------------
local function lodFor(z)
    if z >= .55 then return "full" end
    if z >= .30 then return "mid" end
    return "low"
end

function D.draw(v, app)
    local r = v.rect
    -- fondo de la zona del cuadro
    T.rrect(r.x - 2, r.y - 2, r.w + 4, r.h + 4, 10, {.30,.24,.38}, .9)
    T.rrect(r.x, r.y, r.w, r.h, 9, {.045,.032,.07}, .88)
    local U = require("ui.common")
    U.scissorVirtual(r.x, r.y, r.w, r.h)
    local L, b = v.layout, v.display
    if L and b and #L.order > 0 then
        local c = v.cam
        local oldScale = T.localScale
        g.push()
        g.translate(r.x + r.w / 2, r.y + r.h / 2)
        g.scale(c.z)
        g.translate(-c.x, -c.y)
        T.localScale = oldScale * c.z
        local lod = lodFor(c.z)
        -- zona visible en coordenadas de mundo
        local x0, y0 = c.x - r.w / 2 / c.z - 20, c.y - r.h / 2 / c.z - 20
        local x1, y1 = c.x + r.w / 2 / c.z + 20, c.y + r.h / 2 / c.z + 20
        -- rótulos de sección y de columna
        for _, s in ipairs(L.sections) do
            if lod ~= "low" then
                T.spaced(s.label, s.x, s.y, "ui", 15, s.key == "l" and T.red or T.gold, s.w, "left", .22, .9)
                T.color(s.key == "l" and T.red or T.gold, .25); g.rectangle("fill", s.x, s.y + 22, s.w, 1)
            end
        end
        for _, h in ipairs(L.heads) do
            if h.x + h.w >= x0 and h.x <= x1 then
                T.spaced(Model.roundLabel(b, h.round), h.x, h.y + 6, "ui", 12, T.muted, h.w, "center", .18, .95)
            end
        end
        drawEdges(v, app)
        for _, id in ipairs(L.order) do
            local nd = L.nodes[id]
            if nd.x + nd.w >= x0 and nd.x <= x1 and nd.y + nd.h >= y0 and nd.y <= y1 then
                local m = findIn(b, id)
                if m and m.status ~= "void" and not (m.a_src and m.a_src.k == "void" and m.b_src and m.b_src.k == "void") then
                    drawNode(v, app, nd, m, lod)
                end
            end
        end
        drawFlights(v, app)
        g.pop()
        T.localScale = oldScale
        FX.draw(v.fx)
    else
        T.text("Aquí aparecerá el cuadro cuando empiece la fase.", r.x + 30, r.y + r.h / 2 - 12, "ui", 18, T.muted, r.w - 60, "center")
    end
    g.setScissor()
end

-- Ayuda de la partida bajo el ratón: ronda, jugadores con su resultado y quién gana. Los nombres no se traducen.
function D.drawTip(v, app, id)
    local b = v.display
    local m, rd = findIn(b, id)
    if not m or not v.layout then return end
    local nd = v.layout.nodes[id]
    local title = Model.roundLabel(b, rd) .. (nd and nd.num and (" #" .. nd.num) or "")
    local rows = {}
    for _, side in ipairs({"a", "b"}) do
        local uid = m[side]
        rows[#rows + 1] = {uid = uid, text = uid and Model.nameOf(v.players, uid) or placeholder(v, m, side, nd),
            score = m.score and (side == "a" and m.score.a or m.score.b), win = m.status == "done" and uid and m.winner == uid}
    end
    local notes = {}
    local bo = b.opts and b.opts.best_of or 1
    if bo > 1 then notes[#notes + 1] = I.f("Mejor de %d", bo) end
    if m.status == "playing" then notes[#notes + 1] = "En juego ahora" end
    if m.status == "done" and m.reason and REASON_TEXT[m.reason] then notes[#notes + 1] = REASON_TEXT[m.reason] end
    local w = 250
    local h = 16 + 24 + #rows * 28 + #notes * 20 + 10
    local x, y = app.mx + 18, app.my + 16
    if x + w > T.W - 8 then x = app.mx - w - 14 end
    if y + h > T.H - 8 then y = T.H - h - 8 end
    T.panel(x, y, w, h, {r = 8, fill = {.07,.05,.10}, border = T.goldDk, alpha = .97})
    T.text(title, x + 14, y + 12, "ui", 16, T.gold, w - 28)
    local yy = y + 42
    for _, r in ipairs(rows) do
        if r.uid then
            D.portrait(app, userOf(v, r.uid), x + 14, yy, 22, 1, r.uid == v.me)
            UI.userText(UI.fit(r.text, "ui", 15, w - 100), x + 44, yy + 3, "ui", 15, r.win and T.gold or T.paper)
        else
            T.text(r.text, x + 44, yy + 3, "ui", 14, T.faint, w - 100)
        end
        if r.score then T.text(tostring(r.score), x + w - 44, yy + 3, "bold", 15, r.win and T.gold or T.muted, 30, "right") end
        yy = yy + 28
    end
    for _, n in ipairs(notes) do
        T.text(n, x + 14, yy, "ui", 13, T.muted, w - 28)
        yy = yy + 20
    end
end

D.findMatch = findIn

return D
