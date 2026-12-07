-- Piezas de interfaz comunes de la partida de relevos: nombres, fotos, retratos y marcador de equipos.
-- Solo usa lo que ya hay en el juego (ui/theme.lua, ui/cardview.lua, art/iconos, art/retratos y cartas).
local T = require("ui.theme")
local V = require("ui.cardview")
local K = require("data.content")
local UI = require("online.ui")
local Auth = require("online.auth")
local g = love.graphics

local H = {}

-- Colores de equipo: los mismos del combate (tu héroe turquesa, el rival rojo)
H.TEAM_COL = {{.30,.58,.66}, {.78,.30,.30}}
H.TEAM_TXT = {{.55,.88,.95}, {1.0,.55,.52}}

-- Personas de la sala: uid -> {name, avatar, team}. members = room_state().members
function H.people(members)
    local ppl = {}
    for _, m in ipairs(members or {}) do
        ppl[m.user_id] = {name = m.display_name or m.username or "?", user = m.username, avatar = m.avatar_path, team = m.team,
            cosmetics = m.cosmetics, frame_item = m.frame_item}
        if m.display_name == nil or m.display_name == "" then ppl[m.user_id].name = m.username or "?" end
    end
    return ppl
end

-- Un jugador como fila del servidor (para abrir su ficha con online/profileview.lua).
function H.who(ppl, uid)
    local p = ppl and ppl[uid] or {}
    return {user_id = uid, username = p.user, display_name = p.name, avatar_path = p.avatar, cosmetics = p.cosmetics, frame_item = p.frame_item}
end

function H.name(ppl, uid)
    local p = ppl and ppl[uid]
    if p then return p.name end
    if uid and uid == Auth.userId() then return Auth.username() or "?" end
    return "?"
end

-- Fotos de los demás jugadores: se descargan una vez y se guardan en la carpeta de guardado
local tried = {}
local function avatarFile(uid) return "online_avatars/" .. tostring(uid) .. ".png" end

function H.avatarPath(ppl, uid)
    if uid == Auth.userId() then return V.hasProfile() and V.PROFILE or nil end
    local file = avatarFile(uid)
    if love.filesystem.getInfo(file) then return file end
    local p = ppl and ppl[uid]
    if p and p.avatar and p.avatar ~= "" and not tried[uid] then
        tried[uid] = true
        local ok, Api = pcall(require, "online.api")
        if ok and Api.available() then
            Api.avatar_download(p.avatar, function(done, bytes)
                if done and bytes then
                    pcall(love.filesystem.createDirectory, "online_avatars")
                    pcall(love.filesystem.write, file, bytes)
                end
            end)
        end
    end
    return nil
end

-- Retrato redondo de un jugador. artId = ilustración de carta de su héroe (si no tiene foto).
function H.portrait(ppl, uid, x, y, r, team, artId, a, crown)
    local border = H.TEAM_COL[team] or H.TEAM_COL[1]
    local path = H.avatarPath(ppl, uid)
    if path == V.PROFILE then path = "#pix:48" end
    V.roundPortrait(x, y, r, border, path, artId, a or 1, crown)
end

function H.heroArt(deckId)
    local d = K.deckById[deckId or "starter"] or K.deckById.starter
    return d and d.art, d and d.name
end

function H.teamName(view, team)
    local t = view and view.teams and view.teams[team]
    if t and t.name and t.name ~= "" then return t.name, true end
    return team == 1 and "Equipo 1" or "Equipo 2", false
end

-- m:ss
function H.clock(sec)
    if not sec then return "" end
    sec = math.max(0, math.floor(sec + .5))
    return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
end

-- Nombre del equipo (el que puso el anfitrión no se traduce; los de por defecto, sí)
local function nameText(view, team, x, y, w, align, size, kind)
    local nm, custom = H.teamName(view, team)
    local col = H.TEAM_TXT[team]
    kind = kind or "display"
    if custom then UI.userText(UI.fit(nm, kind, size, w), x, y, kind, size, col, w, align)
    else T.text(nm, x, y, kind, size, col, w, align) end
end
function H.teamLabel(view, team, x, y, w, kind, size, align) nameText(view, team, x, y, w, align or "center", size, kind) end

local function pill(x, y, w, h, c, a)
    T.rrect(x, y, w, h, h / 2, {0,0,0}, .55 * (a or 1))
    T.rrect(x, y, w, h, h / 2, c, a or 1)
end

local function bar(x, y, w, h, v, max, col, rev, a)
    T.rrect(x, y, w, h, h / 2, {0,0,0}, .55 * (a or 1))
    local f = max > 0 and math.max(0, math.min(1, v / max)) or 0
    if f > 0 then
        local bw = math.max(h, w * f)
        local bx = rev and (x + w - bw) or x
        T.rrect(bx, y, bw, h, h / 2, col, a or 1)
        T.vgrad(bx, y, bw, h * .6, {1,1,1}, .28 * (a or 1))
    end
    T.rrect(x + .5, y + .5, w - 1, h - 1, h / 2, {1,1,1}, .14 * (a or 1), "line")
end

-- Marcador de equipos según la condición de victoria elegida (view.win):
--   team_hp    barras de vida total de cada equipo
--   rounds     rondas ganadas por equipo (puntos)
--   last_table mesas en pie y quién ganó cada mesa caída
-- Ocupa un panel de w x h (h = 92 en horizontal). Devuelve nada; solo dibuja.
function H.scoreboard(app, x, y, w, h, view, hover)
    local win = view.win
    T.panel(x, y, w, h, {r = 10, fill = {.07,.05,.10}, gold = true})
    local mid = x + w / 2
    local compact = w < 520
    local cw = compact and 140 or 260                      -- ancho de la zona central
    local sideW = (w - cw) / 2 - (compact and 14 or 16)
    local nsize = compact and 16 or 21
    -- centro: condición y ronda
    local label = win == "team_hp" and "Vida del equipo" or win == "rounds" and "Rondas ganadas" or "Última mesa en pie"
    T.text(label, mid - cw / 2, y + 9, "ui", 13, T.muted, cw, "center")
    T.text("Ronda " .. math.min(view.round or 1, view.max_rounds or 1) .. "/" .. (view.max_rounds or 1), mid - cw / 2, y + 23, "display", compact and 21 or 24, T.gold, cw, "center")
    -- laterales: nombre del equipo y su vida total
    nameText(view, 1, x + 14, y + 9 + (compact and 3 or 0), sideW, "left", nsize)
    nameText(view, 2, x + w - 14 - sideW, y + 9 + (compact and 3 or 0), sideW, "right", nsize)
    local t1, t2 = view.teams[1], view.teams[2]
    if win ~= "team_hp" then
        T.text("Vida " .. t1.hp, x + 14, y + 35, "ui", 13, T.muted, sideW, "left")
        T.text("Vida " .. t2.hp, x + w - 14 - sideW, y + 35, "ui", 13, T.muted, sideW, "right")
    end
    local by = y + 58
    if win == "team_hp" then
        local m1, m2 = 0, 0
        for _, t in ipairs(view.tables) do m1 = m1 + (t.p.max or 0); m2 = m2 + (t.e.max or 0) end
        bar(x + 14, by, sideW, 14, t1.hp, m1, H.TEAM_COL[1], false)
        bar(x + w - 14 - sideW, by, sideW, 14, t2.hp, m2, H.TEAM_COL[2], true)
        T.text(t1.hp .. " / " .. m1, x + 14, by + 15, "num", 14, T.paper, sideW, "left")
        T.text(t2.hp .. " / " .. m2, x + w - 14 - sideW, by + 15, "num", 14, T.paper, sideW, "right")
    elseif win == "rounds" then
        local n = view.max_rounds or 5
        local size = math.max(10, math.min(22, math.floor((sideW - 4) / math.max(1, n)) - 4))
        if n * (size + 4) - 4 > sideW then
            -- demasiadas rondas para dibujarlas una a una: solo la cifra
            for team = 1, 2 do
                T.text((view.teams[team].rounds_won or 0) .. " / " .. n, team == 1 and (x + 14) or (x + w - 14 - sideW), by - 2, "display", 24,
                    H.TEAM_TXT[team], sideW, team == 1 and "left" or "right")
            end
            n = 0
        end
        for team = 1, 2 do
            if n == 0 then break end
            local won = view.teams[team].rounds_won or 0
            local total = n * (size + 4) - 4
            local sx = team == 1 and (x + 14) or (x + w - 14 - total)
            for i = 1, n do
                local cx, cy = sx + (i - 1) * (size + 4) + size / 2, by + 11
                T.rrect(cx - size / 2, cy - size / 2, size, size, size / 2, {0,0,0}, .5)
                if i <= won then
                    T.rrect(cx - size / 2 + 1, cy - size / 2 + 1, size - 2, size - 2, size / 2, H.TEAM_COL[team])
                    T.icon("star", cx, cy, size * .38, T.paper)
                end
            end
        end
    else
        local n = view.n or #view.tables
        local size = math.max(14, math.min(24, math.floor(cw / math.max(1, n)) - 6))
        local total = n * (size + 6) - 6
        local sx = mid - total / 2
        for i = 1, n do
            local tb = view.tables[i]
            local cx = sx + (i - 1) * (size + 6)
            T.rrect(cx, by - 2, size, size, 6, {0,0,0}, .55)
            if tb.open then
                T.rrect(cx + 2, by, size - 4, size - 4, 5, {.30,.26,.38})
                T.icon("swords", cx + size / 2, by - 2 + size / 2, size * .36, T.paper)
            else
                local team = tb.winner == "p" and 1 or 2
                T.rrect(cx + 2, by, size - 4, size - 4, 5, H.TEAM_COL[team])
                T.icon("crown", cx + size / 2, by - 2 + size / 2, size * .36, T.gold)
            end
        end
    end
end

return H
