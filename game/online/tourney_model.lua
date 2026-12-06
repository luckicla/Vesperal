-- Torneos: lectura del cuadro que manda el servidor (tournaments.bracket, ver supabase/README.md del servidor).
-- Lógica pura (sin LÖVE): nombres de rondas, camino de un jugador, estado de cada jugador, diferencias entre dos
-- versiones del cuadro (para animar el avance) y reparto previsto del bote. La dibujan tourney_draw.lua y scenes/tournament.lua.
local M = {}

-- Plantillas con números («Ronda %d»): las palabras cortas solo se traducen enteras, así que cada plantilla va completa en el
-- diccionario. tourney_draw.lua cambia esta función por la que traduce (online.i18n_torneos.f).
function M.fmt(t, ...) return string.format(t, ...) end

M.FORMATS = {"single_elim", "double_elim", "round_robin", "swiss", "groups_then_elim"}
M.FORMAT_NAME = {
    single_elim = "Eliminación directa", double_elim = "Doble eliminación", round_robin = "Todos contra todos",
    swiss = "Suizo", groups_then_elim = "Grupos y eliminatoria",
}
M.FORMAT_DESC = {
    single_elim = "Pierdes y te vas. Los mejores sembrados descansan la primera ronda si sobran huecos.",
    double_elim = "Hace falta perder dos veces. Los que caen de ganadores siguen en el cuadro de perdedores; la gran final puede tener revancha.",
    round_robin = "Todos juegan contra todos. Gana quien más victorias suma; desempatan los duelos entre empatados y la diferencia de partidas.",
    swiss = "Rondas emparejadas por puntos sin repetir rival. Pocas rondas, nadie queda fuera.",
    groups_then_elim = "Grupos de liguilla y, con los mejores de cada uno, una eliminatoria cruzada.",
}
M.SEEDING_NAME = {random = "Al azar", rating = "Por puntuación"}
M.PAYOUT_NAME = {winner = "Todo al campeón", podium = "Podio 60 / 30 / 10"}

-- Nº de partidas que juega cada uno (aprox.) y de rondas, para el resumen al crear el torneo.
function M.estimate(format, n)
    n = math.max(2, n or 2)
    local function pow2(x) local p = 1 while p < x do p = p * 2 end return p end
    local function log2(x) return math.floor(math.log(x) / math.log(2) + .5) end
    if format == "single_elim" then
        return {matches = n - 1, rounds = log2(pow2(n)), perMin = 1, perMax = log2(pow2(n)), perPlayer = "1 a " .. log2(pow2(n))}
    elseif format == "double_elim" then
        local k = log2(math.max(4, pow2(n)))
        return {matches = 2 * (n - 1) + 1, rounds = k + 2 * (k - 1) + 2, perMin = 2, perMax = 2 * k, perPlayer = "2 a " .. (2 * k)}
    elseif format == "round_robin" then
        return {matches = n * (n - 1) // 1 / 2, rounds = (n % 2 == 0) and n - 1 or n, perMin = n - 1, perMax = n - 1, perPlayer = tostring(n - 1)}
    elseif format == "swiss" then
        local r = math.max(1, math.min(n - 1, math.ceil(math.log(math.max(2, n)) / math.log(2) - 1e-9)))
        return {matches = math.floor(n / 2) * r, rounds = r, perMin = r, perMax = r, perPlayer = tostring(r)}
    elseif format == "groups_then_elim" then
        local g = 2
        while math.ceil(n / g) > 5 and g < 8 do g = g * 2 end
        local per = math.ceil(n / g)
        local q = 0
        for i = 1, g do
            local size = math.floor(n / g) + ((i <= n % g) and 1 or 0)
            q = q + (size >= 3 and 2 or math.max(0, size - 1))
        end
        local ko = math.max(1, pow2(math.max(2, q)))
        return {matches = (n >= g and (g * per * (per - 1) / 2) or 0) + q - 1, rounds = (per % 2 == 0 and per - 1 or per) + log2(ko),
                perMin = per - 1, perMax = (per - 1) + log2(ko), perPlayer = (per - 1) .. " a " .. ((per - 1) + log2(ko))}
    end
    return {matches = 0, rounds = 0, perPlayer = "?"}
end

-- Rondas -------------------------------------------------------------------------------------------------------------

-- Rondas de una fase, en orden.
function M.stageRounds(bracket, stage)
    local out = {}
    for _, r in ipairs(bracket.rounds or {}) do if r.stage == stage then out[#out + 1] = r end end
    return out
end

local ELIM_NAMES = {[0] = "Final", "Semifinales", "Cuartos de final", "Octavos de final", "Dieciseisavos"}

-- Nombre de una ronda (español; se traduce con la tabla del inglés).
function M.roundLabel(bracket, round)
    local st = round.stage
    local rounds = M.stageRounds(bracket, st)
    local total = #rounds
    local left = total - (round.round or 1)
    if st == "main" or st == "ko" then
        return ELIM_NAMES[left] or M.fmt("Ronda %d", round.round or 0)
    elseif st == "w" then
        return left == 0 and M.fmt("Final de ganadores") or M.fmt("Ganadores %d", round.round or 0)
    elseif st == "l" then
        return left == 0 and M.fmt("Final de perdedores") or M.fmt("Perdedores %d", round.round or 0)
    elseif st == "f" then
        return round.round == 1 and M.fmt("Gran final") or M.fmt("Revancha")
    elseif st == "league" or st == "group" then
        return M.fmt("Jornada %d", round.round or 0)
    elseif st == "swiss" then
        return M.fmt("Ronda %d", round.round or 0)
    end
    return M.fmt("Ronda %d", round.round or 0)
end

-- Búsquedas -----------------------------------------------------------------------------------------------------------

function M.index(bracket)
    local idx = {}
    for ri, r in ipairs(bracket.rounds or {}) do
        for _, m in ipairs(r.matches or {}) do idx[m.id] = {m = m, round = r, ri = ri} end
    end
    return idx
end

function M.finished(m) return m.status == "done" or m.status == "bye" or m.status == "void" end

-- Partidas en las que juega (o jugó) `uid`, en orden de ronda.
function M.userMatches(bracket, uid)
    local out = {}
    for _, r in ipairs(bracket.rounds or {}) do
        for _, m in ipairs(r.matches or {}) do
            if m.a == uid or m.b == uid then out[#out + 1] = m end
        end
    end
    return out
end

-- Su partida en juego ahora (si la hay).
function M.playingMatch(bracket, uid)
    for _, m in ipairs(M.userMatches(bracket, uid)) do if m.status == "playing" then return m end end
end

-- Su próxima partida pendiente (esperando rival o fecha) o nil.
function M.pendingMatch(bracket, uid)
    for _, m in ipairs(M.userMatches(bracket, uid)) do if m.status == "pending" then return m end end
end

local function contains(list, v)
    for _, x in ipairs(list or {}) do if x == v then return true end end
    return false
end
M.contains = contains

-- Estado de un jugador en el torneo: "champion", "playing", "waiting", "out", "idle" (no tiene partida ahora) o "spectator".
function M.playerState(bracket, uid)
    if not uid or not contains(bracket.players, uid) then return "spectator" end
    if bracket.champion == uid then return "champion" end
    if bracket.champion then return "out" end
    if contains(bracket.dropped, uid) then return "out" end
    if M.playingMatch(bracket, uid) then return "playing" end
    if M.pendingMatch(bracket, uid) then return "waiting" end
    -- sin partidas pendientes: eliminado si ya perdió una eliminatoria; si no, espera a que se cree la siguiente
    local idx = M.index(bracket)
    for _, m in ipairs(M.userMatches(bracket, uid)) do
        local r = idx[m.id].round
        if m.status == "done" and m.loser == uid and (r.stage == "main" or r.stage == "ko" or r.stage == "l" or
            (r.stage == "f" and not (idx.F2 and idx.F2.m.status ~= "void"))) then return "out" end
    end
    if bracket.format == "groups_then_elim" then
        local ko = M.stageRounds(bracket, "ko")[1]
        if ko then
            local all = true
            for _, m in ipairs(ko.matches) do if m.a_src and m.a_src.k == "grp" and not m.a then all = false end end
            local inKo = false
            for _, m in ipairs(ko.matches) do if m.a == uid or m.b == uid then inKo = true end end
            if all and not inKo then return "out" end
        end
    end
    return "idle"
end

-- Camino de un jugador: conjuntos de partidas y de aristas (feeder -> destino) que recorrió o recorrerá.
-- Devuelve {matches = {id = true}, edges = {["feeder>target"] = true}}.
function M.pathOf(bracket, uid)
    local path = {matches = {}, edges = {}}
    if not uid then return path end
    local idx = M.index(bracket)
    for _, m in ipairs(M.userMatches(bracket, uid)) do path.matches[m.id] = true end
    for _, r in ipairs(bracket.rounds or {}) do
        for _, m in ipairs(r.matches or {}) do
            for _, side in ipairs({"a", "b"}) do
                local src = m[side .. "_src"]
                if src and (src.k == "w" or src.k == "l") and path.matches[m.id] and m[side] == uid then
                    local f = idx[src.m] and idx[src.m].m
                    if f and (f.a == uid or f.b == uid) then
                        path.edges[src.m .. ">" .. m.id .. ":" .. side] = true
                    end
                end
            end
        end
    end
    return path
end

-- Datos de un jugador del torneo por id (de tournament_get().players) -> mapa.
function M.playerMap(players)
    local map = {}
    for _, p in ipairs(players or {}) do map[p.user_id] = p end
    return map
end

-- Nombre visible de un jugador.
function M.nameOf(map, uid)
    local p = map and map[uid]
    if not p then return "?" end
    local d = p.display_name
    if d and d ~= "" then return d end
    return p.username or "?"
end

-- Diferencias entre dos versiones del cuadro -----------------------------------------------------------------------

-- Lista de sucesos para animar. kinds:
--   start  {id}                    una partida pasa a jugarse
--   done   {id, winner, loser}     una partida termina
--   fill   {id, side, user, from, kind}   un hueco recibe a un jugador (from = id de la partida de origen, kind "w"|"l")
--   champion {user}
--   round  {id}                    aparece una ronda nueva (suizo)
function M.diff(old, new)
    local ev = {}
    if not old or not new then return ev end
    local oidx = M.index(old)
    for _, r in ipairs(new.rounds or {}) do
        local known = false
        for _, ro in ipairs(old.rounds or {}) do if ro.id == r.id then known = true break end end
        if not known and #(old.rounds or {}) > 0 then ev[#ev + 1] = {kind = "round", id = r.id} end
        for _, m in ipairs(r.matches or {}) do
            local o = oidx[m.id] and oidx[m.id].m
            if o then
                if o.status ~= "playing" and m.status == "playing" then ev[#ev + 1] = {kind = "start", id = m.id} end
                if not M.finished(o) and (m.status == "done" or m.status == "bye") and m.winner then
                    ev[#ev + 1] = {kind = "done", id = m.id, winner = m.winner, loser = m.loser}
                end
                for _, side in ipairs({"a", "b"}) do
                    if not o[side] and m[side] then
                        local src = m[side .. "_src"]
                        ev[#ev + 1] = {kind = "fill", id = m.id, side = side, user = m[side],
                            from = src and src.m or nil, via = src and src.k or nil, grp = src and src.k == "grp" and src or nil}
                    end
                end
            elseif #(old.rounds or {}) > 0 and (m.a or m.b) and r.stage ~= "swiss" and r.stage ~= "league" and r.stage ~= "group" then
                -- una partida nueva de eliminatoria: sus huecos ya llegan rellenos
                for _, side in ipairs({"a", "b"}) do
                    if m[side] then
                        local src = m[side .. "_src"]
                        ev[#ev + 1] = {kind = "fill", id = m.id, side = side, user = m[side], from = src and src.m or nil, via = src and src.k or nil}
                    end
                end
            end
        end
    end
    if new.champion and not old.champion then ev[#ev + 1] = {kind = "champion", user = new.champion} end
    return ev
end

-- Reparto del bote ----------------------------------------------------------------------------------------------------

-- Lo mismo que el servidor (payoutShares): ganador = todo; podio = 60/30/10 con los empates repartidos.
-- placements = [{user_id, place}]. Devuelve lista [{user_id, pct, gold}] con el bote `pot`.
function M.payout(placements, mode, pot)
    placements = placements or {}
    local out = {}
    local function finish(list)
        local sumG, first = 0, nil
        for i, s in ipairs(list) do
            s.gold = math.floor((pot or 0) * s.pct / 100 + 1e-9)
            sumG = sumG + s.gold
            first = first or i
        end
        if first then list[first].gold = list[first].gold + ((pot or 0) - sumG) end
        return list
    end
    if mode ~= "podium" or #placements < 3 then
        for _, p in ipairs(placements) do if p.place == 1 then out[1] = {user_id = p.user_id, pct = 100} break end end
        return finish(out)
    end
    local table60 = {60, 30, 10}
    local byPlace, places = {}, {}
    for _, p in ipairs(placements) do
        if not byPlace[p.place] then byPlace[p.place] = {}; places[#places + 1] = p.place end
        table.insert(byPlace[p.place], p.user_id)
    end
    table.sort(places)
    local slot = 0
    for _, pl in ipairs(places) do
        if slot >= 3 then break end
        local users = byPlace[pl]
        local sum = 0
        for k = 1, #users do if slot + k <= 3 then sum = sum + table60[slot + k] end end
        for _, u in ipairs(users) do out[#out + 1] = {user_id = u, pct = sum / #users} end
        slot = slot + #users
    end
    return finish(out)
end

-- Tiempo restante (s) hasta un instante ISO 8601 UTC («2030-01-01T00:03:00.000Z»); nil si no se entiende.
function M.parseTime(s)
    if type(s) ~= "string" then return nil end
    local y, mo, d, h, mi, se = s:match("^(%d+)-(%d+)-(%d+)[T ](%d+):(%d+):(%d+)")
    if not y then return nil end
    y, mo, d = tonumber(y), tonumber(mo), tonumber(d)
    -- días desde 1970 (algoritmo de Howard Hinnant)
    local yy = mo <= 2 and y - 1 or y
    local era = math.floor(yy / 400)
    local yoe = yy - era * 400
    local doy = math.floor((153 * (mo + (mo > 2 and -3 or 9)) + 2) / 5) + d - 1
    local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
    local days = era * 146097 + doe - 719468
    local frac = s:match("^[^%.]*%.(%d+)")
    return days * 86400 + tonumber(h) * 3600 + tonumber(mi) * 60 + tonumber(se) + (frac and tonumber("0." .. frac) or 0)
end

-- Tabla de clasificación a mostrar según el formato: lista de {title, rows} (grupos: una por grupo).
function M.tables(bracket)
    local t = bracket.tables or {}
    if bracket.format == "round_robin" and t.league then return {{title = "Clasificación", rows = t.league}} end
    if bracket.format == "swiss" and t.swiss then return {{title = "Clasificación", rows = t.swiss}} end
    if bracket.format == "groups_then_elim" and t.groups then
        local out = {}
        for i, rows in ipairs(t.groups) do
            out[i] = {title = M.fmt("Grupo %s", string.char(64 + i)), rows = rows, group = i - 1, advance = bracket.opts and bracket.opts.advance and bracket.opts.advance[i]}
        end
        return out
    end
    return {}
end

return M
