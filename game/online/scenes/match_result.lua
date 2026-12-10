-- Resultado de una partida 1 contra 1 (duelo o clasificatoria): ganador, marcador de la serie, cambio de puntuación
-- (Elo) animado con su liga, y apuesta ganada o perdida.
--
--   app:go("match_result", {match_id, room_id, mode, result = <meta.result de la partida>, you = "p"|"e",
--       context = <contexto de la partida>, wins = {me, foe}, best_of, back, user_id})
-- Sin `result` o sin `context` los pide al servidor (match_result y una resincronización de la partida).
local T = require("ui.theme")
local B = require("ui.backdrop")
local X = require("ui.fx")
local Api = require("online.api")
local Auth = require("online.auth")
local UI = require("online.ui")
local MU = require("online.match_ui")
local PV = require("online.profileview")
local Cos = require("online.cosmetics")
local Shop = require("online.shop")
local MC = require("online.match_client")
local Presence = require("online.presence")

local S = {}
local st = nil

local function ease(t) return MU.ease(t) end

local function playersOf(ctx, me)
    local mine, foe
    for _, p in ipairs(ctx and ctx.players or {}) do
        if p.user_id == me then mine = p else foe = p end
    end
    return mine, foe
end

local function contains(list, v)
    for _, x in ipairs(list or {}) do if x == v then return true end end
    return false
end

-- Datos que se muestran, a partir del resultado del servidor.
local function compute()
    local res, me = st.result, st.me
    local d = {}
    d.win = contains(res.winners, me)
    d.reason = res.reason or "normal"
    local rt = res.rating
    if type(rt) == "table" then
        local mineR = (rt.winner and rt.winner.user_id == me) and rt.winner or rt.loser
        local foeR = (mineR == rt.winner) and rt.loser or rt.winner
        d.rating = {delta = tonumber(rt.delta) or 0, before = tonumber(mineR and mineR.before) or 0,
            after = tonumber(mineR and mineR.after) or 0, lb = mineR and mineR.league_before, la = mineR and mineR.league_after}
        d.foeRating = foeR and {before = tonumber(foeR.before), after = tonumber(foeR.after)} or nil
        d.signed = d.rating.after - d.rating.before
    end
    d.bet = tonumber(res.bet) or 0
    d.vsBot = res.vs_bot == true      -- rival automático de la cola (0027): sin puntuación ni oro
    local pay = type(res.payout) == "table" and res.payout.payout or nil
    d.gain = tonumber(pay and pay[me]) or 0
    return d
end

local function load(app)
    st.loading = true
    local pending = 0
    local function done()
        pending = pending - 1
        if pending <= 0 then
            st.loading = false
            if st.result then st.data = compute(); st.t0 = app.t end
        end
    end
    if not st.result then
        pending = pending + 1
        Api.match_result(st.matchId, function(ok, data)
            if ok and type(data) == "table" then
                data = MC.normalize(data)
                if data.match_id == nil and type(data[1]) == "table" then data = data[1] end
                st.result = data.result
                st.mode = data.mode or st.mode
            else
                st.error = true
            end
            done()
        end)
    end
    if not st.context then
        pending = pending + 1
        Api.edge("match", {op = "poll", match_id = st.matchId, since = -1}, function(ok, data)
            if ok and type(data) == "table" then
                data = MC.normalize(data)
                st.context = data.context
                if data.view and data.view.series then
                    local sr = data.view.series
                    local w = sr.wins or {}
                    local you = data.view.you
                    if not st.wins then st.wins = {me = w[you or "p"] or 0, foe = w[you == "e" and "p" or "e"] or 0} end
                    st.bestOf = st.bestOf or sr.best_of
                end
            end
            done()
        end, {retries = 1, timeout = 8})
    end
    if pending == 0 then st.loading = false; st.data = compute(); st.t0 = app.t end
end

function S.enter(app, args)
    args = args or {}
    st = {app = app, args = args, matchId = args.match_id, result = args.result, context = args.context,
        mode = args.mode, me = args.user_id or Auth.userId(), wins = args.wins, bestOf = args.best_of,
        back = args.back or "menu", backArgs = args.back_args, t0 = app.t, ticks = 0, soundDone = {}}
    Presence.clear()
    if st.result and st.context then
        st.data = compute()
    else
        load(app)
    end
    pcall(function() require("online.sync").pullSoon(.5) end)
end

local function leagueNameAt(rating) return (MU.leagueOf(rating)).name end

function S.update(app, dt)
    if not st or not st.data then return end
    local d = st.data
    -- primero, la misma animación de final que el duelo sin conexión (gran título, efectos, música); la sala de resultados llega después.
    -- Si el duelo ya la mostró (args.played), se salta.
    if not st.introChecked then
        st.introChecked = true
        if not st.args.played then
            st.intro = require("ui.endtitle").new(app, {win = d.win, sub = MU.reasonText(d.reason), dur = 2.8})
            st.soundDone.title = true
            if d.win then pcall(function() require("online.cosfx").victory(app) end) end   -- tu efecto de victoria equipado
        end
    end
    if st.intro then
        if not require("ui.endtitle").active(app, st.intro) then st.intro = nil; st.t0 = app.t
        else return end
    end
    local t = app.t - st.t0
    if not st.soundDone.title and t > .15 then
        st.soundDone.title = true
        if d.win then app:play("win") elseif not app.defeatAt then require("ui.fx").defeat(app, nil) end
        if d.win and app.data.options.motion then
            X.shockwave(app, 640, 150, 1.2)
        end
        if d.win then pcall(function() require("online.cosfx").victory(app) end) end   -- tu efecto de victoria equipado
    end
    -- tictac del contador y subida de liga
    if d.rating and t > 1.3 then
        local k = ease((t - 1.3) / 1.5)
        local val = d.rating.before + (d.rating.after - d.rating.before) * k
        local tick = math.floor(k * 14)
        if tick ~= st.ticks and k < 1 then
            st.ticks = tick
            app:play("ding", d.win and (.9 + k * .5) or (1.1 - k * .4))
        end
        local lg = MU.leagueIndex(leagueNameAt(val))
        if st.lastLeague and lg ~= st.lastLeague then
            st.bump = app.t
            app:play(lg > st.lastLeague and "chord" or "error")
        end
        st.lastLeague = lg
    end
end

local function drawPlayer(app, x, y, w, p, winner, a, mine, ratingNow)
    T.panel(x, y, w, 150, {r = 12, fill = {.06, .045, .09}, alpha = .95, border = winner and T.goldDk or nil, gold = winner, dark = .15})
    local path = (not mine) and p and MU.avatarPath(p.user_id, p.avatar_path, p.avatar_art) or nil
    MU.drawAvatar(app, path, x + 24, y + 27, 96, a, 0, mine)
    -- el marco que lleva equipado (el contexto de la partida trae frame_item; el tuyo, el de la Tienda)
    local frame = p and PV.eqOf(p).frame
    if mine then frame = Shop.mine().frame or frame end
    Cos.frameOver(frame, x + 24, y + 27, 96, a)
    local nx = x + 144
    local name = p and MU.nameOf(p) or (mine and (Auth.username() or "...") or "...")
    UI.userText(UI.fit(name, "display", 28, w - 144 - 20), nx, y + 24, "display", 28, T.paper, w - 144 - 20, "left", a)
    local rating = ratingNow or (p and p.rating) or 1000
    local lg = MU.leagueOf(rating)
    T.text(lg.name, nx, y + 64, "ui", 17, lg.color, w - 160, "left", a)
    T.text(tostring(math.floor(rating + .5)), nx, y + 88, "num", 24, T.paper, 90, "left", a)
    T.text("puntos", nx + 70, y + 94, "ui", 13, T.faint, 80, "left", a)
    if winner then
        T.icon("crown", x + w - 34, y + 30, 14, T.gold, a)
        T.text("Ganador", nx, y + 120, "ui", 13, T.gold, w - 160, "left", a)
    end
    -- pulsar la ficha abre su perfil con sus cosméticos
    if p and p.user_id and a > .5 then PV.hit(app, p, x + 6, y + 6, w - 12, 138) end
end

local function drawRating(app, d, x, y, w, t)
    local h = 150
    T.panel(x, y, w, h, {r = 12, fill = {.06, .045, .09}, alpha = .95})
    local r = d.rating
    local k = (t > 1.3) and ease((t - 1.3) / 1.5) or 0
    if not app.data.options.motion then k = 1 end
    local val = r.before + (r.after - r.before) * k
    local lg, idx = MU.leagueOf(val)
    -- medalla
    local bump = st.bump and math.max(0, 1 - (app.t - st.bump) / .7) or 0
    local cx, cy = x + 88, y + 74
    local scale = 1 + bump * .18
    MU.badge(app, cx, cy, 34 * scale, lg.name, 1, .3 + bump * .7)
    T.text(lg.name, x + 20, y + 118, "ui", 16, lg.color, 136, "center")
    -- puntuación
    local px = x + 190
    T.text("Puntuación", px, y + 16, "ui", 14, T.muted, 200, "left")
    T.text(tostring(math.floor(val + .5)), px, y + 36, "display", 52, T.paper, 200, "left")
    -- cambio
    local sign = d.signed or 0
    local col = sign >= 0 and T.green or T.red
    local txt = (sign >= 0 and "+" or "") .. tostring(sign)
    local pa = ease((t - 1.1) / .4)
    if not app.data.options.motion then pa = 1 end
    T.rrect(px + 190, y + 46, 96, 46, 10, T.mix(col, {0, 0, 0}, .6), .9 * pa)
    T.rrect(px + 190.5, y + 46.5, 95, 45, 10, col, .8 * pa, "line")
    T.text(txt, px + 190, y + 52, "display", 34, col, 96, "center", pa)
    -- progreso hacia la siguiente liga
    local bx, bw = x + 190, w - 190 - 30
    local nxt = MU.LEAGUES[idx + 1]
    local from = lg.min
    if nxt then
        T.bar(bx, y + 106, bw, 12, math.max(0, val - from), nxt.min - from, lg.color)
        T.text(lg.name, bx, y + 122, "ui", 13, T.muted, 120, "left")
        T.text(nxt.name, bx + bw - 120, y + 122, "ui", 13, T.muted, 120, "right")
        T.text(tostring(math.max(0, nxt.min - math.floor(val + .5))) .. " para subir", bx, y + 122, "ui", 13, T.faint, bw, "center")
    else
        T.bar(bx, y + 106, bw, 12, 1, 1, lg.color)
        T.text("Liga máxima", bx, y + 122, "ui", 13, T.faint, bw, "center")
    end
    -- cambio de liga
    if r.lb and r.la and r.lb ~= r.la and t > 2.8 then
        local up = MU.leagueIndex(r.la) > MU.leagueIndex(r.lb)
        local ma = ease((t - 2.8) / .5)
        T.text(up and "Subes de liga" or "Bajas de liga", px + 190 + 96 + 18, y + 58, "ui", 17, up and T.gold or T.red, 260, "left", ma)
    end
end

local function drawBet(app, d, x, y, w, t)
    local h = 66
    local a = ease((t - 2.2) / .4)
    if not app.data.options.motion then a = 1 end
    T.panel(x, y, w, h, {r = 12, fill = {.06, .045, .09}, alpha = .95 * a})
    local oa = T.gAlpha
    T.gAlpha = oa * a
    T.icon("coin", x + 36, y + h / 2, 16, T.gold)
    if d.win then
        T.text("Apuesta ganada", x + 66, y + 12, "ui", 17, T.paper, 300, "left")
        T.text("Has apostado " .. tostring(d.bet) .. " y recibes el bote", x + 66, y + 36, "ui", 13, T.muted, 380, "left")
        T.text("+" .. tostring(d.gain), x + w - 190, y + 10, "display", 40, T.green, 160, "right")
    else
        T.text("Apuesta perdida", x + 66, y + 12, "ui", 17, T.paper, 300, "left")
        T.text("Tu apuesta pasa al ganador", x + 66, y + 36, "ui", 13, T.muted, 380, "left")
        T.text("-" .. tostring(d.bet), x + w - 190, y + 10, "display", 40, T.red, 160, "right")
    end
    T.gAlpha = oa
end

function S.draw(app)
    B.draw(app, "menu", .25)
    if not st then return end
    if not st.data then
        local w, h = 440, 140
        local x0, y0 = (T.W - w) / 2, (T.H - h) / 2
        T.panel(x0, y0, w, h, {gold = true})
        if st.error then
            T.text("No se pudo leer el resultado", x0, y0 + 30, "display", 28, T.gold, w, "center")
            T.button(st.app, "mr_back0", "Volver", x0 + 130, y0 + 84, w - 260, 40, function() st.app:go(st.back, st.backArgs) end, {style = "gold", size = 17})
        else
            local dots = string.rep(".", math.floor(app.t * 2.5) % 4)
            T.text("Leyendo el resultado" .. dots, x0, y0 + 50, "display", 28, T.gold, w, "center")
        end
        return
    end
    local d = st.data
    if st.intro then require("ui.endtitle").draw(app, st.intro); return end
    local t = app.t - st.t0
    local motion = app.data.options.motion
    if not motion then t = 10 end
    local ta = ease(t / .45)
    local old = T.gAlpha
    -- título
    local ty = 38 - (1 - ta) * 24
    T.gAlpha = old * ta
    T.glow(T.W / 2, 100, 360, d.win and T.gold or T.red, .22)
    local bo = st.bestOf or 1
    local title = d.win and "Victoria" or "Derrota"
    T.text(title, 0, ty, "display", 84, d.win and T.gold or T.red, T.W, "center")
    local sub = MU.reasonText(d.reason)
    T.text(sub, 0, ty + 100, "ui", 19, T.muted, T.W, "center")
    T.gAlpha = old
    -- jugadores
    local pa = ease((t - .35) / .5)
    local PW = 400
    local lx, rx = 640 - 14 - PW, 640 + 14
    local py = 214 - (1 - pa) * 20
    local mineP, foeP = playersOf(st.context, st.me)
    T.gAlpha = old * pa
    drawPlayer(app, lx, py, PW, mineP, d.win, pa, true, d.rating and (d.rating.before + (d.rating.after - d.rating.before) * ((t > 1.3) and ease((t - 1.3) / 1.5) or 0)) or nil)
    drawPlayer(app, rx, py, PW, foeP, not d.win, pa, false, d.foeRating and d.foeRating.after or nil)
    -- marcador de la serie (entre el título y las fichas)
    if st.wins and bo > 1 then
        T.text(tostring(st.wins.me) .. "  -  " .. tostring(st.wins.foe), 640 - 80, 166, "num", 30, T.gold, 160, "center", pa)
        T.text(bo == 3 and "Mejor de 3" or "Mejor de 5", 640 + 100, 176, "ui", 14, T.faint, 160, "left", pa)
    end
    T.gAlpha = old
    -- puntuación / apuesta
    local y = 390
    local W = PW * 2 + 28
    if d.rating then
        local ra = ease((t - 1.0) / .4)
        T.gAlpha = old * ra
        drawRating(app, d, lx, y - (1 - ra) * 14, W, t)
        T.gAlpha = old
        y = y + 162
    else
        local ra = ease((t - 1.0) / .4)
        T.text(d.vsBot and "Rival automático: esta partida no cambia tu puntuación." or "Esta partida no cambia tu puntuación.",
            lx, y + 20, "ui", 16, T.muted, W, "center", ra)
        y = y + 54
    end
    if d.bet > 0 then
        drawBet(app, d, lx, y, W, t)
        y = y + 78
    end
    -- botones
    local by = 640
    local ba = ease((t - 2.4) / .4)
    T.gAlpha = old * ba
    local ranked = st.mode == "ranked"
    local enabled = ba > .85
    -- partidas de torneo: se vuelve al cuadro (la escena de torneos reanuda con back_args)
    local backLabel = st.back == "tournament" and "Volver al torneo" or "Volver al menú online"
    if ranked then
        T.button(app, "mr_again", "Buscar otra partida", lx, by, 300, 54, enabled and function()
            app:go("ranked_queue", {mode = "ranked", back = st.back})
        end or nil, {style = "gold", size = 19})
        T.button(app, "mr_back", backLabel, lx + 316, by, W - 316, 54, enabled and function() app:go(st.back, st.backArgs) end or nil,
            {style = "ghost", size = 18})
    else
        T.button(app, "mr_back", backLabel, 640 - 170, by, 340, 54, enabled and function() app:go(st.back, st.backArgs) end or nil,
            {style = "gold", size = 19})
    end
    T.gAlpha = old
end

function S.mousepressed(app, x, y, b)
    if st and st.intro then require("ui.endtitle").skip(st.intro); return true end
    return false
end

function S.keypressed(app, key)
    if st and st.intro then require("ui.endtitle").skip(st.intro); return true end
    if key == "escape" or key == "return" then
        app:go(st and st.back or "menu", st and st.backArgs)
        return true
    end
    return false
end

S._state = function() return st end

-- ¿Ganó el jugador? (lo usa online/music.lua: victoria = música de la expedición, derrota = la oscura). nil si aún no se sabe.
function S.won()
    return st and st.data and st.data.win
end

return S
