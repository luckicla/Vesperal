-- Menú de Vesperal Online: botón JUGAR con el selector de modo (tarjetas), accesos a Tienda, Amigos, Perfil y
-- Clasificación. JUGAR abre el panel del modo (crear sala, unirse con código o partida rápida); un modo sin escena
-- de partida registrada en online/modes.lua se ve con su tarjeta pero «En preparación».
require("online.i18n")
local T = require("ui.theme")
local B = require("ui.backdrop")
local Auth = require("online.auth")
local Api = require("online.api")
local UI = require("online.ui")
local Modes = require("online.modes")
local Social = require("online.social")
local MP = require("online.modepanel")
local Presence = require("online.presence")
local I = require("online.i18n")
local g = love.graphics
local S = {}

S.sel = "duel"
S.t0 = 0
S.hv, S.selA = {}, {}

local function ease(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end

function S.enter(app)
    S.t0 = app.t
    Presence.clear()
    Social.room = nil
    if not Modes.get(S.sel) then S.sel = "duel" end
    if Auth.loggedIn() then Social.fetchMe() end
end

local function playersText(d)
    local p = d.players or {min = d.min or 2, max = d.max or 2}
    if p.min == p.max then return I.f("%d jugadores", p.min) end
    return I.f("%d a %d jugadores", p.min, p.max)
end

local ENTRY_WORD = {create = "Sala", join = "Código", quick = "Cola"}
local function entriesText(d)
    local t = {}
    for _, e in ipairs(d.entries or {}) do t[#t + 1] = I.tr(ENTRY_WORD[e]) end
    return table.concat(t, " · ")
end

local function openPlay(app)
    if not Auth.loggedIn() then app:go("login", {back = "online_menu"}); return end
    local d = Modes.get(S.sel)
    if not (d and Modes.available(d)) then return end
    -- torneos: su escena trae la lista, la creación, la inscripción y el cuadro
    if d.hub and Modes.hasScene(d.hub) then app:go(d.hub, {back = "online_menu"}); return end
    -- modos solo de cola (ranked): directo a la pantalla de búsqueda de rival
    local only = d.entries and #d.entries == 1 and d.entries[1] == "quick"
    if only and d.queueScene and Modes.hasScene(d.queueScene) then
        app:go(d.queueScene, {mode = d.queue or d.id, back = "online_menu"})
        return
    end
    MP.open(app, d.id)
end

local function drawCard(app, d, i, n, x, y, w, h, vp)
    local selected = S.sel == d.id
    local avail = Modes.available(d)
    local appear = app.data.options.motion and ease((app.t - S.t0 - (i - 1) * .05) / .3) or 1
    local over = T.inside(x, y, w, h, app.mx, app.my) and not app.blockHover
    S.hv[d.id] = (S.hv[d.id] or 0) + ((over and 1 or 0) - (S.hv[d.id] or 0)) * math.min(1, app.dt * 14)
    S.selA[d.id] = (S.selA[d.id] or 0) + ((selected and 1 or 0) - (S.selA[d.id] or 0)) * math.min(1, app.dt * 12)
    local hv, sa = S.hv[d.id], S.selA[d.id]
    local old = T.gAlpha
    T.gAlpha = old * appear
    local yy = y - sa * 6 - hv * 3 + (1 - appear) * 22
    if sa > .02 then T.glow(x + w / 2, yy + h / 2, w * 1.25, T.gold, .16 * sa) end
    T.rrect(x, yy + 8, w, h, 12, {0,0,0}, .5)
    T.rrect(x - 2, yy - 2, w + 4, h + 4, 12, T.mix(T.line, T.gold, sa), 1)
    T.rrect(x, yy, w, h, 12, T.mix(T.mix({.10,.07,.14}, {.17,.12,.23}, hv), {.20,.14,.20}, sa * .6), 1)
    T.vgrad(x + 3, yy + 3, w - 6, h * .45, T.mix(T.violet, T.gold, sa), .10 + .08 * sa)
    local cx = x + w / 2
    local a = avail and 1 or .42
    T.icon(d.icon or "question", cx, yy + 58, 31, T.paper, a)
    local ln, lh = T.lines(d.label, "display", 21, w - 16)
    ln = math.min(ln, 2)
    T.text(d.label, x + 8, yy + 98 + (2 - ln) * lh / 2, "display", 21, avail and T.mix(T.paper, T.gold, sa) or T.faint, w - 16, "center")
    T.text(playersText(d), x + 6, yy + 157, "ui", 14, avail and T.muted or T.faint, w - 12, "center")
    if avail then
        T.text(entriesText(d), x + 6, yy + 177, "ui", 12, T.faint, w - 12, "center")
    else
        local tw = T.width("EN PREPARACIÓN", "ui", 12) + 20
        T.rrect(cx - tw / 2, yy + 174, tw, 20, 9, {.03,.02,.05}, .9)
        local nt = T.noOutline; T.noOutline = true
        T.text("EN PREPARACIÓN", cx - tw / 2, yy + 177, "ui", 12, T.muted, tw, "center")
        T.noOutline = nt
    end
    T.gAlpha = old
    T.hit(app, x, y, w, h, function()
        if S.sel == d.id then openPlay(app) else S.sel = d.id end
    end)
end

local function drawBase(app, k)
    local old = T.gAlpha
    T.gAlpha = old * k
    local logged = Auth.loggedIn()
    -- cabecera
    T.text("Vesperal Online", 96, 14, "display", 46, T.gold, 600)
    -- oro y liga (arriba a la derecha)
    local me = Social.me
    local st = me and me.stats
    local gx, gw = T.W - 56 - 262, 262
    T.panel(gx, 16, gw, 58, {r = 10, fill = {.06,.04,.08}, alpha = .9})
    T.icon("coin", gx + 26, 45, 12, T.gold)
    T.text((app.data.oro or 0) .. " oro", gx + 46, 22, "bold", 20, T.gold, gw - 60)
    if st then
        UI.userText(I.tr(tostring(st.league or "")) .. " · " .. tostring(st.rating or 0), gx + 46, 47, "ui", 14, T.muted, gw - 60)
    else
        T.text(UI.stateText(), gx + 46, 47, "ui", 14, T.muted, gw - 60)
    end
    -- JUGAR
    local d = Modes.get(S.sel) or Modes.list()[1]
    local avail = d and Modes.available(d)
    local bw, bh = 560, 92
    local bx, by = (T.W - bw) / 2, 100 + math.sin(app.t * 2) * (app.data.options.motion and 2 or 0)
    if logged then
        T.button(app, "om_play", "JUGAR", bx, by, bw, bh, function() openPlay(app) end,
            {style = "gold", size = 46, font = "display", disabled = not avail, pulse = avail and not MP.isOpen()})
        local cap
        if not avail then cap = I.tr(d.label) .. " · " .. I.tr("En preparación")
        else cap = I.tr(d.label) .. " · " .. playersText(d) end
        UI.userText(cap, bx, by + bh + 22, "ui", 17, avail and T.paper or T.muted, bw, "center")
    else
        T.button(app, "om_login", "INICIAR SESIÓN", bx, by, bw, bh, function() app:go("login", {back = "online_menu"}) end,
            {style = "gold", size = 38, font = "display", pulse = true})
        T.text("Inicia sesión para jugar en línea.", bx, by + bh + 22, "ui", 17, T.muted, bw, "center")
    end
    -- tarjetas de modo
    local list = Modes.list()
    local n = #list
    local gap = 12
    local cw = math.min(186, math.floor((1176 - (n - 1) * gap) / n))
    local total = n * cw + (n - 1) * gap
    local x0 = (T.W - total) / 2
    local cy, ch = 258, 200
    for i, m in ipairs(list) do
        drawCard(app, m, i, n, x0 + (i - 1) * (cw + gap), cy, cw, ch)
    end
    -- descripción del modo elegido
    T.panel(52, 476, 1176, 64, {r = 10, fill = {.06,.04,.08}, alpha = .88})
    if d then
        T.text(d.desc or "", 80, 476 + (64 - select(1, T.lines(d.desc or "", "body", 17, 1120)) * select(2, T.lines(d.desc or "", "body", 17, 1120))) / 2,
            "body", 17, T.paper, 1120, "center")
    end
    -- accesos
    local shopAcc = Modes.accesos and Modes.accesos.shop
    local items = {
        {shopAcc and shopAcc.label or "Tienda", shopAcc and shopAcc.icon or "bag", shopAcc and shopAcc.scene or "online_shop"},
        {"Amigos", "amigos", "friends"},
        {"Perfil", "star", "profile"},
        {"Clasificación", "crown", "leaderboard"},
    }
    local aw, agap = 270, 16
    local ax0 = (T.W - (4 * aw + 3 * agap)) / 2
    for i, it in ipairs(items) do
        local sceneOk = Modes.hasScene(it[3])
        local x = ax0 + (i - 1) * (aw + agap)
        local over = T.button(app, "om_" .. it[3], it[1], x, 562, aw, 62, function()
            app:go(it[3], {back = "online_menu"})
        end, {icon = it[2], size = 21, disabled = not logged or not sceneOk})
        if it[3] == "friends" and logged then
            local nn = Social.incomingCount() + #Social.invites
            if nn > 0 then
                local bx2, by2 = x + aw - 10, 566
                T.color({.03,.02,.05}); g.circle("fill", bx2, by2, 14, 20)
                T.color(T.red); g.circle("fill", bx2, by2, 12, 20)
                T.text(tostring(math.min(nn, 99)), bx2 - 12, by2 - 9, "bold", 15, {1,1,1}, 24, "center")
            end
        end
        if not sceneOk and logged then
            T.text("En preparación", x, 624 + 4, "ui", 12, T.faint, aw, "center")
        end
    end
    -- pie: datos personales (álbum, mazo, opciones), mi cuenta y salir. Vesperal Online no tiene menú normal ni expediciones:
    -- álbum, mazo y opciones vuelven siempre a este menú, y «Salir» cierra el juego (con confirmación).
    T.button(app, "om_album", "Álbum", 52, 656, 168, 44, function() app:go("album") end, {style = "ghost", size = 16, icon = "book"})
    T.button(app, "om_mazo", "Mazo", 232, 656, 168, 44, function() app:go("album", {mode = "mazo"}) end, {style = "ghost", size = 16, icon = "deck"})
    T.button(app, "om_opts", "Opciones", 412, 656, 168, 44, function() app:go("options") end, {style = "ghost", size = 16, icon = "gear"})
    T.button(app, "om_acc", logged and "Mi cuenta" or "Iniciar sesión", 592, 656, 190, 44,
        function() app:go("login", {back = "online_menu"}) end, {style = "ghost", size = 16})
    T.button(app, "om_quit", "Salir del juego", T.W - 52 - 210, 656, 210, 44, function() S.askQuit(app) end, {style = "ghost", size = 16})
    -- versión de Vesperal Online (online_version.lua), abajo a la derecha bajo «Salir del juego»
    T.text("v" .. (app.version or "?"), T.W - 52 - 210, 703, "ui", 12, T.faint, 210, "right")
    T.gAlpha = old
    UI.chip(app)
end

-- Salir del juego: la misma confirmación en tres pasos del menú principal (scenes/menu.lua).
function S.askQuit(app)
    local okM, Menu = pcall(require, "scenes.menu")
    if okM and Menu.quitModal then app.modal = Menu.quitModal(app, 1)
    else app:save(); love.event.quit() end
end

function S.update(app, dt)
    MP.update(app, dt)
end

function S.draw(app)
    B.draw(app, "menu", .25)
    local k = app.data.options.motion and ease((app.t - S.t0) / .4) or 1
    local overlay = MP.isOpen()
    local oldBlock = app.blockHover
    if overlay then app.blockHover = true end
    drawBase(app, k)
    if overlay then
        app.hits = {}
        app.blockHover = oldBlock
        MP.draw(app)
    end
end

function S.mousepressed(app, x, y, b)
    if MP.isOpen() then return MP.mousepressed(app, x, y, b) end
    return false
end
function S.textinput(app, text) if MP.isOpen() then MP.textinput(app, text) end end
function S.keypressed(app, key)
    if MP.isOpen() then return MP.keypressed(app, key) end
    local list = Modes.list()
    local idx = 1
    for i, m in ipairs(list) do if m.id == S.sel then idx = i end end
    if key == "left" then S.sel = list[(idx - 2) % #list + 1].id; return true
    elseif key == "right" then S.sel = list[idx % #list + 1].id; return true
    elseif key == "return" or key == "kpenter" then openPlay(app); return true
    elseif key == "escape" then S.askQuit(app); return true end
end

return S
