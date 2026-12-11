-- Clasificación online por puntuación (RPC leaderboard: solo quien ha jugado alguna partida). Escena «leaderboard».
require("online.i18n")
local T = require("ui.theme")
local B = require("ui.backdrop")
local U = require("ui.common")
local Auth = require("online.auth")
local Api = require("online.api")
local UI = require("online.ui")
local Av = require("online.avatars")
local Err = require("online.errors")
local I = require("online.i18n")
local FP = require("online.friendspanel")
local PV = require("online.profileview")
local Cos = require("online.cosmetics")
local Shop = require("online.shop")
local Presence = require("online.presence")
local g = love.graphics
local S = {}

S.rows, S.loading, S.err = nil, false, nil
S.back, S.t0 = "menu", 0
S.scroll, S.target, S.drag = 0, 0, nil
S.vp = nil

local ROW, GAP = 54, 6
local LIMIT = 50

Presence.registerScene("leaderboard", "online", "Mirando la clasificación")

local function ease(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end

local function load(app)
    if S.loading then return end
    S.loading, S.err = true, nil
    Api.rpc("leaderboard", {limit = LIMIT, offset = 0}, function(ok, data, err)
        S.loading = false
        if app.sceneName ~= "leaderboard" then return end
        if ok then S.rows = type(data) == "table" and data or {}
        else S.err = Err.text(err, "No se pudo cargar la clasificación.") end
    end, {retries = 1, timeout = 10})
end

function S.enter(app, args)
    args = args or {}
    S.back = args.back or "menu"
    if S.back == "leaderboard" then S.back = "menu" end
    S.t0 = app.t
    S.rows, S.err, S.scroll, S.target, S.drag = nil, nil, 0, 0, nil
    S.loading = false
    Presence.clear()
    if Auth.loggedIn() then load(app) end
end

local function leave(app) app:go(S.back or "menu") end

function S.update(app, dt)
    S.scroll = S.scroll + (S.target - S.scroll) * math.min(1, dt * 14)
    local d = S.drag
    if d then
        if not love.mouse.isDown(1) then S.drag = nil
        else
            if math.abs(app.my - d.y) > 8 then d.moved = true end
            if d.moved then S.target = math.max(0, math.min(S.maxScroll or 0, d.start - (app.my - d.y))); S.scroll = S.target end
        end
    end
end

local MEDAL = {{1.00, .82, .36}, {.82, .84, .90}, {.85, .55, .30}}

local PX, PY, PW, PH = 160, 108, 960, 580

function S.draw(app)
    B.draw(app, "menu", .35)
    local k = app.data.options.motion and ease((app.t - S.t0) / .35) or 1
    local old = T.gAlpha
    T.gAlpha = old * k
    T.text("Clasificación", 56, 36, "display", 42, T.gold)
    T.text("Los mejores jugadores de Vesperial Online.", 58, 90, "ui", 17, T.muted)
    T.button(app, "lb2_back", "Volver", 1110, 38, 130, 42, function() leave(app) end, {style = "ghost", size = 17})
    local py = PY - (1 - k) * 16
    T.panel(PX, py, PW, PH, {gold = true})
    if not Auth.loggedIn() then
        T.text("Inicia sesión para ver la clasificación.", PX + 40, py + 220, "ui", 20, T.paper, PW - 80, "center")
        T.button(app, "lb2_login", "Iniciar sesión", PX + PW / 2 - 130, py + 290, 260, 52, function() app:go("login", {back = "leaderboard"}) end, {style = "gold", size = 19})
        T.gAlpha = old
        return
    end
    -- cabecera de la tabla
    local hx = PX + 28
    T.text("#", hx, py + 24, "ui", 14, T.muted, 50)
    T.text("Jugador", hx + 130, py + 24, "ui", 14, T.muted, 300)
    T.text("Liga", PX + 560, py + 24, "ui", 14, T.muted, 120)
    T.text("Puntuación", PX + 670, py + 24, "ui", 14, T.muted, 110, "right")
    T.text("V / D", PX + 796, py + 24, "ui", 14, T.muted, 110, "right")
    T.color(T.line, .7); g.rectangle("fill", PX + 20, py + 48, PW - 40, 1)
    local ly, lh = py + 58, PH - 58 - 20
    local vp = {x = PX + 16, y = ly, w = PW - 32, h = lh}
    S.vp = vp
    if S.loading and not S.rows then
        local dots = string.rep(".", math.floor(app.t * 2.5) % 4)
        T.text(I.tr("Cargando") .. dots, PX, py + 260, "ui", 20, T.muted, PW, "center")
    elseif S.err and not S.rows then
        T.text(S.err, PX + 40, py + 240, "ui", 18, T.red, PW - 80, "center")
        T.button(app, "lb2_retry", "Reintentar", PX + PW / 2 - 100, py + 290, 200, 46, function() load(app) end, {style = "normal", size = 17})
    elseif S.rows and #S.rows == 0 then
        T.text("Todavía nadie ha jugado. Sé el primero.", PX + 40, py + 260, "ui", 19, T.muted, PW - 80, "center")
    elseif S.rows then
        local total = #S.rows * (ROW + GAP)
        local max = math.max(0, total - lh)
        S.maxScroll = max
        S.target = math.max(0, math.min(max, S.target))
        U.scissorVirtual(vp.x - 2, vp.y, vp.w + 4, vp.h)
        local hits0 = #app.hits
        local rw = vp.w - (max > 0 and 12 or 0)
        local meId = Auth.userId()
        for i, r in ipairs(S.rows) do
            local y = ly - S.scroll + (i - 1) * (ROW + GAP)
            if y + ROW >= ly - 2 and y <= ly + lh + 2 then
                local mine = r.id == meId
                local over = T.inside(vp.x, y, rw, ROW, app.mx, app.my) and T.inside(vp.x, vp.y, vp.w, vp.h, app.mx, app.my) and not app.blockHover
                T.rrect(vp.x, y, rw, ROW, 8, {.05,.03,.08}, .55)
                T.rrect(vp.x, y, rw, ROW, 8, mine and {.20,.15,.12} or (over and {.18,.13,.24} or {.12,.09,.17}), .96)
                T.rrect(vp.x + .5, y + .5, rw - 1, ROW - 1, 8, mine and T.goldDk or T.line, 1, "line")
                local rank = tonumber(r.rank) or i
                local mc = MEDAL[rank]
                if mc then T.icon("crown", vp.x + 24, y + ROW / 2, 12, mc) end
                T.text(tostring(rank), vp.x + 12 + (mc and 30 or 0), y + 14, "display", 22, mc or T.paper, 60, mc and "left" or "left")
                -- retrato con el marco equipado (leaderboard trae `cosmetics` desde 0035)
                local frame = mine and Shop.mine().frame or PV.eqOf(r).frame
                Cos.avatar(app, vp.x + 98, y + 7, 40, frame, 1, over and 1 or 0, (not mine) and r or nil)
                local name = (r.display_name and r.display_name ~= "" and r.display_name) or r.username or "?"
                local hasSub = r.username and r.username ~= name
                UI.userText(UI.fit(name, "bold", 18, 330), vp.x + 154, hasSub and y + 8 or y + 15, "bold", 18, mine and T.gold or T.paper, 330)
                if r.username and r.username ~= name then UI.userText(UI.fit("@" .. r.username, "ui", 13, 330), vp.x + 154, y + 31, "ui", 13, T.muted, 330) end
                UI.userText(I.tr(tostring(r.league or "")), vp.x + 544, y + 15, "bold", 17, T.gold, 100)
                UI.userText(tostring(r.rating or 0), vp.x + 654, y + 12, "display", 24, T.paper, 110, "right")
                UI.userText((r.wins or 0) .. " / " .. (r.losses or 0), vp.x + 780, y + 15, "ui", 17, T.muted, 110, "right")
                T.hit(app, vp.x, y, rw, ROW, function()
                    if mine then app:go("profile", {back = "leaderboard"}) else PV.open(app, r, {full = true}) end
                end)
            end
        end
        g.setScissor()
        FP.clipHits(app, hits0, vp)
        if max > 0 then
            local bx = vp.x + vp.w - 8
            T.rrect(bx, ly, 8, lh, 3, {.03,.02,.05}, .8)
            local kh = math.max(28, lh * lh / total)
            local ky = ly + (lh - kh) * (S.scroll / max)
            T.rrect(bx, ky, 8, kh, 3, T.goldDk, 1)
            T.rrect(bx + 1, ky + 1, 6, 2, 1, T.gold, .8)
        end
    end
    T.gAlpha = old
end

function S.mousepressed(app, x, y, b)
    local vp = S.vp
    if b == 1 and vp and T.inside(vp.x, vp.y, vp.w, vp.h, x, y) and (S.maxScroll or 0) > 0 then
        S.drag = {y = y, start = S.target, moved = false}
        return true
    end
    return false
end
function S.mousereleased(app, x, y, b)
    local d = S.drag
    if not d then return end
    S.drag = nil
    if not d.moved and b == 1 then app.clickHits(x, y) end
end
function S.wheelmoved(app, dx, dy)
    S.target = math.max(0, math.min(S.maxScroll or 0, S.target - dy * 60))
end
function S.keypressed(app, key)
    if key == "escape" then leave(app); return true end
end

return S
