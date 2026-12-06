-- Menú online PROVISIONAL: solo un panel «Vesperal Online» con el botón JUGAR desactivado y
-- «Próximamente». Otro agente rehará esta escena (ver README.md).
local T = require("ui.theme")
local B = require("ui.backdrop")
local Auth = require("online.auth")
local UI = require("online.ui")
local S = {}

local function ease(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end

function S.enter(app) S.t0 = app.t end

function S.draw(app)
    B.draw(app, "menu", .25)
    local k = app.data.options.motion and ease((app.t - S.t0) / .4) or 1
    local old = T.gAlpha
    T.gAlpha = old * k
    local PW, PH = 560, 360
    local px, py = (T.W - PW) / 2, math.floor((T.H - PH) / 2) - (1 - k) * 18
    T.panel(px, py, PW, PH, {gold = true})
    T.text("Vesperal Online", px, py + 30, "display", 44, T.gold, PW, "center")
    if Auth.loggedIn() then
        UI.userText(UI.fit(Auth.username() or "...", "display", 24, PW - 80), px + 40, py + 96, "display", 24, T.paper, PW - 80, "center")
        T.text(UI.stateText(), px + 40, py + 130, "ui", 15, T.muted, PW - 80, "center")
    else
        T.text("Inicia sesión para jugar en línea.", px + 40, py + 104, "ui", 17, T.muted, PW - 80, "center")
    end
    T.button(app, "om_play", "JUGAR", px + 100, py + 172, PW - 200, 70, nil, {style = "gold", size = 32, font = "display", disabled = true})
    T.text("Próximamente", px, py + 254, "ui", 18, T.muted, PW, "center")
    local half = (PW - 80 - 12) / 2
    T.button(app, "om_menu", "Ir al juego normal", px + 40, py + 296, half, 44, function() app:go("menu") end, {style = "ghost", size = 15})
    T.button(app, "om_acc", Auth.loggedIn() and "Mi cuenta" or "Iniciar sesión", px + 40 + half + 12, py + 296, half, 44,
        function() app:go("login", {back = "online_menu"}) end, {style = Auth.loggedIn() and "ghost" or "gold", size = 15})
    T.gAlpha = old
    UI.chip(app)
end

return S
