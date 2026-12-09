-- Música de las escenas de Vesperal Online, con las mismas reglas que el juego (main.lua):
--   combates = la versión de combate de la expedición (Opciones > Sonido: «Tranquila» / «Intensa»), jefes y élites la
--   suya, poca vida la oscura; preparar partida (sala, cola, torneos) = la de preparar la expedición; Tienda y Bazar = la
--   del taller (bazar.ogg, «Workshop»); amigos, perfil y clasificación = la del álbum y las opciones.
-- main.lua llama a Music.pick(app, sn, OUT, FIGHT) solo con escenas que no son del juego normal; devuelve música y
-- si va apagada, o nil si la escena no es online (entonces main.lua deja la del menú).
local Music = {}

local PREP = {lobby = true, ranked_queue = true, tournament = true}
local CALM = {friends = true, profile = true, leaderboard = true, login = true}

local function loaded(name)
    local m = package.loaded[name]
    return type(m) == "table" and m or nil
end

-- Poca vida en una mesa (como en el juego: <= 20 % o <= 6, y viva).
local function dying(side)
    return type(side) == "table" and type(side.hp) == "number" and type(side.max) == "number"
        and side.hp > 0 and side.hp <= math.max(6, side.max * .2)
end

local function coop(app, OUT, FIGHT)
    local S = loaded("online.scenes.coop_game")
    local v = S and S.view
    if not v then return OUT, false end
    local ph = v.phase
    if v.over or ph == "end" then
        local r = v.result
        local won = type(r) == "table" and (r.victory == true or r.reason == "victory")
        return won and OUT or "derrota", false
    end
    if ph == "fight" and v.fight then
        local f = v.fight
        local music = f.kind == "boss" and "run_neuro" or f.kind == "elite" and "run_intro" or FIGHT
        -- jefe del último acto: la música rápida del jefe final
        if f.kind == "boss" and v.map and v.map.act and v.map.acts and v.map.act >= v.map.acts then music = "jefefinal" end
        local mine = f.tables and v.you and f.tables[v.you]
        if f.kind ~= "boss" and mine and mine.p and dying(mine.p) then music = "derrota" end
        return music, false
    end
    if ph == "rest" then return "run_breakdown", false end
    if ph == "shop" then return "run_intro", false end
    if ph == "event" then return OUT, true end
    return "run_intro", false                           -- mapa y botín (igual que el mapa del juego normal)
end

function Music.pick(app, sn, OUT, FIGHT)
    if sn == "coop" or sn == "coop_game" then return coop(app, OUT, FIGHT) end
    if sn == "relay" then
        -- banquillo (esperas a que juegue tu compañero): la pista más tranquila de la familia de la expedición
        -- (run_breakdown, sincronizada con la de combate: al volver a la mesa solo cambia la versión que se oye)
        local R = loaded("online.scenes.relay")
        if R and R.onBench and R.onBench() then return "run_breakdown", false end
        return FIGHT, false
    end
    if sn == "ffa" or sn == "match_duel" or sn == "duel" then return FIGHT, false end
    if PREP[sn] then return OUT, false end                -- preparar partida = como preparar la expedición
    if sn == "match_result" then
        local R = loaded("online.scenes.match_result")
        local won = R and R.won and R.won()
        if won == false then return "derrota", false end
        return OUT, false
    end
    if sn == "online_shop" then return "bazar", false end
    if CALM[sn] then return "menu2", false end
    return nil
end

return Music
