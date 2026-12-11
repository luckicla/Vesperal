-- Piezas de interfaz de las partidas online: ligas, fotos de los jugadores, reloj y mensajes de error.
-- Solo usa lo que ya existe en el juego (T.*, ui/cardview, art/iconos/*.png). Lo comparten las pantallas de
-- duelo, clasificatoria, resultado y clasificación (y las de los demás modos de partida).
local T = require("ui.theme")
local V = require("ui.cardview")
local Api = require("online.api")
local Lang = require("idioma")
local g = love.graphics

-- Inglés de estas pantallas (se añade en marcha: no toca idioma.lua)
pcall(function() Lang.add("en", require("lang_en_duelo")) end)

local MU = {}

-- Ligas (mismos umbrales que server_config.leagues). Iconos: solo los que ya hay en game/art/iconos.
MU.LEAGUES = {
    {name = "Bronce",  min = 0,    color = {.80, .52, .30}, icon = "shield"},
    {name = "Plata",   min = 1100, color = {.80, .84, .92}, icon = "sword"},
    {name = "Oro",     min = 1300, color = {1.00, .78, .42}, icon = "crown"},
    {name = "Arcano",  min = 1500, color = {.76, .58, 1.00}, icon = "luna"},
    {name = "Eclipse", min = 1700, color = {.95, .36, .50}, icon = "palo_eclipse"},
}

function MU.leagueIndex(name)
    for i, l in ipairs(MU.LEAGUES) do if l.name == name then return i end end
    return 1
end
function MU.leagueOf(rating)
    local idx = 1
    for i, l in ipairs(MU.LEAGUES) do if (rating or 0) >= l.min then idx = i end end
    return MU.LEAGUES[idx], idx
end
-- Siguiente liga (o nil en la última) y puntos que faltan.
function MU.nextLeague(rating)
    local _, idx = MU.leagueOf(rating)
    local nx = MU.LEAGUES[idx + 1]
    if not nx then return nil end
    return nx, nx.min - (rating or 0)
end

-- Medalla de liga: disco con el color de la liga y su icono en el centro.
function MU.badge(app, cx, cy, r, leagueName, a, glow)
    local l = MU.LEAGUES[MU.leagueIndex(leagueName)]
    a = a or 1
    local oa = T.gAlpha
    T.gAlpha = oa * a
    if glow and glow > 0 then T.glow(cx, cy, r * 2.2, l.color, .35 * glow) end
    -- art/ui/emblemas/liga_<nombre>.png (bronce, plata, oro, arcano, eclipse) sustituye al disco + icono de código
    if not T.drawEmblem("liga_" .. l.name:lower(), cx, cy, r + 6, 1) then
        T.color({.03, .02, .05}, 1); V.pixelDisc(cx, cy, r + 6, 3)
        T.color(T.mix(l.color, {0, 0, 0}, .4), 1); V.pixelDisc(cx, cy + 1, r + 4, 3)
        T.color(l.color, 1); V.pixelDisc(cx, cy - 1, r + 3, 3)
        T.color({.07, .05, .10}, 1); V.pixelDisc(cx, cy, r - 2, 3)
        T.color(l.color, .22); V.pixelDisc(cx, cy, r - 2, 3)
        T.icon(l.icon, cx, cy, r * .62, l.color)
    end
    T.gAlpha = oa
end

-- ---------------------------------------------------------------------------------------------
-- Fotos de los demás jugadores
-- ---------------------------------------------------------------------------------------------
local avatars = {}     -- user_id -> {state = "loading" | "ok" | "none", path = archivo en la carpeta de guardado}

-- Retrato del juego como foto (los rivales automáticos de la cola, migración 0027 del servidor, traen `avatar_art`):
-- solo vale un retrato que ya existe en art/retratos/; cualquier otra cosa se ignora.
function MU.artAvatar(art)
    if type(art) ~= "string" or not art:match("^art/retratos/[%w_%-]+%.png$") then return nil end
    local ok, info = pcall(love.filesystem.getInfo, art)
    if ok and info then return art end
    return nil
end

-- Devuelve la ruta (en la carpeta de guardado) de la foto de un jugador, o nil si no tiene o aún se descarga.
-- avatar_art (opcional): retrato del juego que se usa en lugar de una foto subida.
function MU.avatarPath(uid, avatar_path, avatar_art)
    local art = MU.artAvatar(avatar_art)
    if art then return art end
    if not uid then return nil end
    local a = avatars[uid]
    if a then return a.path end
    if not avatar_path or avatar_path == "" then avatars[uid] = {state = "none"}; return nil end
    avatars[uid] = {state = "loading"}
    Api.avatar_download(avatar_path, function(ok, png)
        local entry = {state = "none"}
        if ok and type(png) == "string" then
            local name = "onlav_" .. tostring(uid):gsub("[^%w_%-]", "") .. ".png"
            local okw = pcall(love.filesystem.write, name, png)
            if okw then
                pcall(T.forgetImage, name)
                entry = {state = "ok", path = name}
            end
        end
        avatars[uid] = entry
    end)
    return nil
end

function MU.forgetAvatars() avatars = {} end

-- Foto cuadrada con marco (la propia o la de otro jugador; sin foto, el retrato por defecto del juego).
function MU.drawAvatar(app, path, x, y, size, alpha, hover, mine)
    local img
    if mine and V.hasProfile() then img = V.pixelated(V.PROFILE, 32)
    elseif path then img = V.pixelated(path, 32) end
    if not img then img = T.image("art/retratos/jugador.png") end
    local a = alpha or 1
    local border = T.mix(T.goldDk, T.gold, hover or 0)
    T.rrect(x - 4, y - 4, size + 8, size + 8, 6, {.04, .02, .06}, a)
    T.rrect(x - 3, y - 3, size + 6, size + 6, 6, border, a)
    T.rrect(x - 1, y - 1, size + 2, size + 2, 4, {.04, .02, .06}, a)
    if img then T.drawCover(img, x, y, size, size, a) else T.rrect(x, y, size, size, 3, T.panel2 or {.1, .08, .14}, a) end
end

-- ---------------------------------------------------------------------------------------------
-- Textos
-- ---------------------------------------------------------------------------------------------
function MU.clock(sec)
    sec = math.max(0, math.ceil(sec or 0))
    return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
end

local ERRORS = {
    not_your_turn = "No es tu turno.",
    rotated = "¡Relevo! Esa jugada era de tu mesa anterior.",       -- relevos por reloj: la acción se preparó antes del giro
    rotating = "¡Relevo! La jugada llegó tarde.",
    version_mismatch = "El estado cambió; se ha actualizado.",
    stale_action = "Esa carta ya no está ahí.",
    invalid_card = "Esa carta no existe.",
    react_instants_only = "En el turno rival solo puedes lanzar instantáneos.",
    react_only = "Ahora solo puedes lanzar un instantáneo o no responder.",
    not_reacting = "Ya no hay ventana de instantáneos.",
    game_over = "El duelo ha terminado.",
    match_finished = "La partida ha terminado.",
    network = "Sin conexión: la acción no se envió.",
    unavailable = "Este dispositivo no puede conectarse.",
    no_session = "Tu sesión ha caducado.",
    already_in_match = "Ya estás en una partida.",
    deck_invalid = "Tu mazo online no vale: necesita de 10 a 17 cartas, y solo cartas que tengas (máx. 3 copias).",
    deck_rarity = "Tu mazo tiene cartas que las normas no permiten.",
    mode_not_available = "Este modo todavía no está disponible.",
    insufficient_gold = "No tienes oro suficiente.",
    not_authenticated = "Inicia sesión para jugar.",
    not_member = "Esta partida no es tuya.",
    match_not_found = "No se encuentra la partida.",
    busy = "Espera un momento.",
    undo_not_yours = "Esa carta la jugó otro: no puedes devolverla.",
}
-- motivos de deshacer (fight.lua, F.undo) que se enseñan tal cual
local UNDO_WHY = {["No hay ninguna carta que devolver."] = true, ["Solo en tu turno."] = true,
    ["Esa carta es de otro turno."] = true, ["Ya ha pasado algo en la mesa: esa carta no se puede devolver."] = true,
    ["Solo puedes devolver la última carta que jugaste."] = true, ["Esa carta ya ha hecho pareja con un compañero."] = true}
-- Mensaje en español de un código del servidor («illegal:...» y desconocidos, genéricos).
function MU.errorText(code)
    code = tostring(code or "")
    if ERRORS[code] then return ERRORS[code] end
    local why = code:match("^illegal:(.*)$")
    if why and UNDO_WHY[why] then return why end
    if code:find("^illegal") then return "Esa jugada no es válida." end
    if code:find("^http_5") then return "El servidor no responde. Reintentando." end
    -- genérico: se añade el código técnico (p. ej. PGRST202, http_404) para poder saber qué pasa
    local base = Lang.tr("No se pudo completar. Inténtalo de nuevo.")
    if code ~= "" and code ~= "nil" then return base .. " (" .. code .. ")" end
    return base
end

-- Nombre visible de un jugador del contexto de la partida (display_name o username).
function MU.nameOf(p)
    if not p then return "..." end
    local dn = p.display_name
    if dn and dn ~= "" then return dn end
    return p.username or "..."
end

-- Texto del motivo de fin de partida.
local REASONS = {
    normal = "Vida a cero",
    surrender = "Rendición",
    timeout = "Tiempo agotado",
}
function MU.reasonText(reason) return REASONS[reason or "normal"] or REASONS.normal end

-- Easing suave y un contador que se acerca a su valor (para animar puntos y oro).
function MU.ease(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end

return MU
