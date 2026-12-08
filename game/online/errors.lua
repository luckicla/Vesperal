-- Texto en español (sin tecnicismos) para los códigos de error de las RPC de salas, amigos y cola.
require("online.i18n")
local E = {}

local MAP = {
    not_authenticated = "Tu sesión ha caducado. Vuelve a entrar.",
    no_session = "Inicia sesión para jugar en línea.",
    unavailable = "Este dispositivo no puede conectarse todavía.",
    unconfigured = "El servidor todavía no está configurado.",
    network = "No hay conexión con el servidor.",
    not_found = "No se ha encontrado.",
    not_member = "Ya no estás en esa sala.",
    not_host = "Solo el anfitrión puede hacerlo.",
    invalid_mode = "Ese modo no existe.",
    invalid_max_players = "Número de jugadores no válido.",
    invalid_bet = "Apuesta no válida.",
    bet_too_high = "La apuesta es demasiado alta.",
    invalid_rules = "Alguna norma no es válida.",
    insufficient_gold = "No hay oro suficiente para esa apuesta.",
    already_in_match = "Ya estás en una partida.",
    room_full = "La sala está llena.",
    room_not_lobby = "La partida ya ha empezado.",
    wrong_code = "Ese código no existe.",
    not_invited = "Necesitas una invitación o un amigo dentro.",
    mode_not_available = "Ese modo todavía no está disponible en el servidor.",
    not_enough_players = "Faltan jugadores.",
    too_many_players = "Hay demasiados jugadores.",
    odd_players = "Los equipos deben tener los mismos jugadores.",
    players_not_ready = "No todos están listos.",
    teams_unbalanced = "Los equipos no están igualados.",
    deck_invalid = "Tu mazo no es válido para estas normas.",
    deck_rarity = "Tu mazo tiene cartas de más rareza de la permitida.",
    deck_rule_not_supported = "Esa norma de mazo todavía no está disponible.",
    deck_locked = "El anfitrión ha fijado el mazo para todos.",
    poker_locked = "El anfitrión ha fijado la baraja de póker para todos.",
    invalid_team = "Ese equipo no es válido o está lleno.",
    cannot_kick_host = "No puedes expulsarte a ti mismo.",
    invite_expired = "La invitación ha caducado.",
    invite_limit = "Hay demasiadas invitaciones pendientes.",
    already_member = "Ya está en la sala.",
    invalid_user = "Usuario no válido.",
    blocked = "No se puede hacer con este usuario.",
    friend_limit = "Se ha alcanzado el máximo de amigos.",
    request_limit = "Tienes demasiadas solicitudes pendientes.",
    no_request = "Esa solicitud ya no existe.",
    -- trueques (0038)
    trade_disabled = "Los trueques están desactivados ahora mismo.",
    trade_bot = "Los rivales automáticos no hacen trueques.",
    trade_new_account = "Tu cuenta es muy nueva: podrás hacer trueques dentro de un día.",
    trade_target_new = "Su cuenta es muy nueva: todavía no puede hacer trueques.",
    trade_blocked = "No se puede hacer un trueque con este jugador.",
    trade_self = "No puedes hacer un trueque contigo.",
    trade_empty = "Los dos tenéis que poner algo: cartas u oro.",
    trade_too_many_lines = "Demasiadas cartas en el trueque.",
    trade_bad_card = "Esa carta no existe.",
    trade_not_tradeable = "Esa carta no se puede cambiar.",
    trade_card_unavailable = "Ya no tienes libres todas las cartas que se piden (o las ofreces en otro trueque).",
    trade_they_lack = "El otro jugador ya no tiene todo lo del trueque.",
    trade_limit_open = "Tienes demasiados trueques abiertos. Espera respuesta o cancela alguno.",
    trade_limit_pair = "Ya hay un trueque abierto entre vosotros.",
    trade_limit_daily = "Has propuesto muchos trueques hoy. Prueba mañana.",
    trade_gold_limit = "Demasiado oro para un trueque.",
    trade_not_found = "Ese trueque ya no existe.",
    trade_not_open = "Ese trueque ya está cerrado.",
    trade_expired = "Ese trueque ha caducado.",
    trade_not_yours = "Ese trueque no te toca a ti.",
}

-- err = {status, code, message} (como llega de api.lua). fallback: texto por defecto.
function E.text(err, fallback)
    if type(err) ~= "table" then return fallback or "No se pudo completar. Inténtalo de nuevo." end
    local code = tostring(err.message or ""):match("^[%w_]+$") and tostring(err.message) or tostring(err.code or "")
    if MAP[code] then return MAP[code] end
    if err.status == 0 then return MAP[err.code] or MAP.network end
    if fallback then return fallback end
    -- genérico: con el código técnico entre paréntesis (PGRST202, http_404...) para diagnosticar
    local tech = code ~= "" and code or (err.status and err.status ~= 0 and ("http_" .. tostring(err.status))) or nil
    local base = "No se pudo completar. Inténtalo de nuevo."
    return tech and (require("idioma").tr(base) .. " (" .. tech .. ")") or base
end

function E.code(err)
    if type(err) ~= "table" then return nil end
    local m = tostring(err.message or "")
    if m:match("^[%w_]+$") then return m end
    return err.code
end

return E
