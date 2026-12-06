-- Efectos sintetizados por capas (tono, barrido, ruido filtrado, eco) y música en bucle.
local A = {sounds={}}
local rate = 22050
local tau = math.pi * 2

-- Capa: {f=Hz, d=duración, t=inicio, w="sine"|"tri"|"sq"|"noise"|"bell", sw=factor de barrido,
--        v=volumen, lp=filtro (0..1, menor = más grave), a=ataque}
local S = {}
S.tap     = {{f=900, d=.05, w="tri", sw=.75, v=.5}}
S.hover   = {{f=1300, d=.03, w="sine", v=.25}}
S.confirm = {{f=523, d=.10, w="tri", v=.5}, {f=784, d=.16, t=.05, w="tri", v=.5}}
S.error   = {{f=190, d=.12, w="sq", sw=.8, v=.35}, {f=130, d=.16, t=.08, w="sq", v=.35}}
S.buy     = {{f=1318, d=.08, w="bell", v=.5}, {f=1760, d=.16, t=.06, w="bell", v=.5}, {d=.03, w="noise", lp=.9, v=.3}}
S.pack    = {{d=.45, w="noise", lp=.5, v=.6, sw=2}, {f=180, d=.3, w="tri", sw=.5, v=.3}}
S.flip    = {{d=.06, w="noise", lp=.8, v=.4}, {f=900, d=.07, w="tri", sw=1.4, v=.35}}
S.rare    = {{f=523, d=.18, w="bell", v=.45}, {f=659, d=.2, t=.06, w="bell", v=.45}, {f=784, d=.24, t=.12, w="bell", v=.45},
             {f=1046, d=.45, t=.18, w="bell", v=.5}, {d=.5, t=.18, w="noise", lp=.95, v=.08}}
S.draw    = {{d=.09, w="noise", lp=.6, v=.35, sw=2}, {f=700, d=.06, w="tri", sw=1.3, v=.25}}
S.place   = {{f=130, d=.16, w="sine", sw=.45, v=.8}, {d=.05, w="noise", lp=.3, v=.4}}
S.hit     = {{d=.11, w="noise", lp=.45, v=.7}, {f=170, d=.13, w="sine", sw=.4, v=.8}}
S.bighit  = {{d=.28, w="noise", lp=.35, v=.8}, {f=95, d=.32, w="sine", sw=.4, v=.9}, {f=230, d=.2, w="tri", sw=.5, v=.4}}
S.shield  = {{f=660, d=.16, w="sine", sw=1.5, v=.4}, {f=990, d=.25, t=.06, w="bell", v=.35}}
S.heal    = {{f=523, d=.15, w="bell", v=.4}, {f=659, d=.18, t=.07, w="bell", v=.4}, {f=784, d=.3, t=.14, w="bell", v=.4}}
S.mana    = {{f=740, d=.14, w="sine", sw=1.5, v=.4}, {f=1480, d=.2, t=.05, w="bell", v=.25}}
S.death   = {{d=.32, w="noise", lp=.4, v=.6, sw=.3}, {f=320, d=.34, w="tri", sw=.25, v=.45}}
S.chips   = {{d=.025, w="noise", lp=.95, v=.5}, {d=.025, t=.05, w="noise", lp=.95, v=.5}, {d=.025, t=.1, w="noise", lp=.95, v=.45},
             {f=2093, d=.12, t=.1, w="bell", v=.2}}
S.poker   = {{f=392, d=.12, w="tri", v=.4}, {f=523, d=.12, t=.06, w="tri", v=.4}, {f=659, d=.14, t=.12, w="tri", v=.4},
             {f=880, d=.3, t=.18, w="bell", v=.45}}
S.turn    = {{f=330, d=.2, w="bell", v=.4}, {f=494, d=.35, t=.1, w="bell", v=.4}}
S.win     = {{f=392, d=.2, w="tri", v=.4}, {f=523, d=.2, t=.12, w="tri", v=.4}, {f=659, d=.25, t=.24, w="tri", v=.4},
             {f=784, d=.3, t=.36, w="tri", v=.45}, {f=1046, d=.8, t=.48, w="bell", v=.5}, {f=523, d=.8, t=.48, w="sine", v=.3}}
S.lose    = {{f=392, d=.35, w="tri", v=.4}, {f=330, d=.35, t=.3, w="tri", v=.4}, {f=262, d=.8, t=.6, w="tri", sw=.9, v=.45}}
S.rip     = {{d=.42, w="noise", lp=.7, v=.7, crackle=true}, {f=140, d=.3, w="sine", sw=.6, v=.3}}
S.whoosh  = {{d=.3, w="noise", lp=.25, v=.55, sw=4}}
S.thud    = {{f=95, d=.2, w="sine", sw=.45, v=.9}, {d=.06, w="noise", lp=.25, v=.4}}
S.ding    = {{f=1046, d=.35, w="bell", v=.45}}
S.chord   = {{f=523, d=1.0, w="bell", v=.3}, {f=659, d=1.0, t=.03, w="bell", v=.3}, {f=784, d=1.0, t=.06, w="bell", v=.3},
             {f=1046, d=1.1, t=.09, w="bell", v=.3}, {f=262, d=1.0, w="sine", v=.35}, {d=.9, w="noise", lp=.97, v=.05}}

-- Revelación de una carta especial: carga que sube, explosión y fanfarria propia.
S.reveal_charge = {{f=110, d=1.5, w="tri", sw=4.2, v=.32, swell=true}, {f=220, d=1.5, w="sine", sw=4.2, v=.22, swell=true},
                   {d=1.5, w="noise", lp=.08, sw=9, v=.35, swell=true}, {f=55, d=1.5, w="sine", sw=2, v=.35, swell=true}}
S.reveal_boom   = {{d=1.1, w="noise", lp=.3, v=.95}, {f=70, d=1.0, w="sine", sw=.35, v=1}, {f=140, d=.6, w="tri", sw=.4, v=.5},
                   {d=1.4, t=.05, w="noise", lp=.95, v=.12}}
S.reveal_jingle = {{f=523, d=.16, w="bell", v=.45}, {f=659, d=.16, t=.11, w="bell", v=.45}, {f=784, d=.16, t=.22, w="bell", v=.45},
                   {f=988, d=.18, t=.33, w="bell", v=.45}, {f=1046, d=1.3, t=.46, w="bell", v=.55},
                   {f=523, d=1.3, t=.46, w="tri", v=.3}, {f=659, d=1.3, t=.46, w="tri", v=.25}, {f=784, d=1.3, t=.46, w="tri", v=.25},
                   {f=262, d=1.4, t=.46, w="sine", v=.4}, {d=1.2, t=.46, w="noise", lp=.97, v=.06}}
S.slide         = {{d=.22, w="noise", lp=.35, v=.45, sw=3}, {f=600, d=.08, t=.12, w="tri", sw=1.3, v=.15}}

local function wave(w, ph)
    if w == "tri" then local x = ph % 1; return 4 * math.abs(x - .5) - 1
    elseif w == "sq" then return (ph % 1) < .5 and .6 or -.6
    elseif w == "bell" then return math.sin(tau * ph) * .7 + math.sin(tau * ph * 2.76) * .2 + math.sin(tau * ph * 5.4) * .1
    end
    return math.sin(tau * ph)
end

local function make(layers)
    local length = 0
    for _, l in ipairs(layers) do length = math.max(length, (l.t or 0) + l.d) end
    local echo = math.floor(.11 * rate)
    local samples = math.floor((length + .3) * rate)
    local buf = {}
    for i = 1, samples do buf[i] = 0 end
    local seed = 12345
    local function noise() seed = (seed * 1103515245 + 12345) % 2147483648; return seed / 1073741824 - 1 end
    for _, l in ipairs(layers) do
        local start = math.floor((l.t or 0) * rate)
        local n = math.floor(l.d * rate)
        local ph, lpv = 0, 0
        local att = l.a or .006
        local k = l.lp or .5
        for i = 0, n - 1 do
            local p = i / rate
            local prog = i / n
            local env = math.min(1, p / att) * (1 - prog) ^ 2
            if l.swell then env = prog ^ 1.6 * math.min(1, (1 - prog) * 12) end   -- crece hasta el final
            local v
            if l.w == "noise" then
                local kk = k
                if l.sw then kk = math.min(.99, k * (1 + (l.sw - 1) * prog)) end
                lpv = lpv + (noise() - lpv) * kk
                v = lpv * 1.6
                if l.crackle and (math.floor(p * 90) % 3 == 0) then v = v * 1.8 end
            else
                local f = l.f * (l.sw and (1 + (l.sw - 1) * prog) or 1)
                ph = ph + f / rate
                v = wave(l.w, ph)
            end
            local idx = start + i + 1
            if idx <= samples then buf[idx] = buf[idx] + v * env * (l.v or .5) * .5 end
        end
    end
    local data = love.sound.newSoundData(samples, rate, 16, 1)
    for i = 1, samples do
        local v = buf[i]
        if i > echo then v = v + buf[i - echo] * .22 end
        buf[i] = v
        data:setSample(i - 1, math.max(-1, math.min(1, v)))
    end
    return love.audio.newSource(data, "static")
end

-- Sonidos grabados: si existe sfx/<nombre>.ogg (o .wav/.mp3) sustituye al sintetizado.
-- Puedes poner variantes (sfx/<nombre>_2.ogg, _3...) y se elige una al azar cada vez.
A.files = {}
local function loadFile(path)
    if love.filesystem.getInfo(path) then
        local ok, src = pcall(love.audio.newSource, path, "static")
        if ok then return src end
    end
end
local function loadRecorded(name)
    local list = {}
    for k = 1, 8 do
        local base = "sfx/" .. name .. (k == 1 and "" or ("_" .. k))
        local src = loadFile(base .. ".ogg") or loadFile(base .. ".wav") or loadFile(base .. ".mp3")
        if src then list[#list+1] = src elseif k > 1 then break end
    end
    if #list > 0 then A.files[name] = list end
end

-- Música ---------------------------------------------------------------------
-- Como en Balatro: las versiones de una misma canción forman una «familia». Mientras una
-- familia está en uso, todas sus versiones suenan a la vez y sincronizadas (las que no se
-- oyen, a volumen 0). Al cambiar de pantalla solo cambia qué versión se oye: la música
-- sigue por el mismo segundo pero con otro tono. Entre canciones distintas hay un fundido
-- cruzado con filtro, y cada canción recuerda por dónde iba.
A.TRACKS = {"run_verse", "run_breakdown", "run_piano", "run_neuro", "run_intro",
    "menu", "menu2", "bazar", "derrota", "jefefinal"}
A.FAMILY = {run_verse="run", run_breakdown="run", run_piano="run", run_neuro="run", run_intro="run"}
-- volumen relativo de cada pista (los archivos ya están igualados a -14 LUFS)
A.GAIN = {run_verse=1, run_breakdown=1, run_piano=1, run_neuro=1, run_intro=1,
    menu=1, menu2=1, bazar=1, derrota=1, jefefinal=1}
local SAME_FADE = .9              -- cambio dentro de la misma canción (como Balatro)
local FADE_IN, FADE_OUT = 2.2, 1.6
local MUFFLED = .22               -- filtro para la versión «apagada» (pausa, hoguera...)
local mus = {cur=nil, k={}, lp={}, started=false}

local function setLP(src, hg)
    if not src.setFilter then return end
    if hg >= .99 then pcall(src.setFilter, src) else pcall(src.setFilter, src, {type="lowpass", volume=1, highgain=math.max(.01, hg)}) end
end

local function members(fam)
    local list = {}
    for _, name in ipairs(A.TRACKS) do if A.FAMILY[name] == fam and A.tracks[name] then list[#list+1] = name end end
    return list
end

-- chosen: pista que debe oírse; muffle: versión apagada (filtro cerrado)
function A.update(chosen, volume, dt, muffle)
    if not A.tracks then return end
    if not A.tracks[chosen] then chosen = A.tracks.menu and "menu" or next(A.tracks) end
    if not chosen then return end
    local prevCur = mus.cur
    if not mus.started then
        mus.started = true
        mus.lp[chosen] = .08
    end
    local switching = chosen ~= mus.cur
    local sameFam = switching and mus.cur and A.FAMILY[chosen] and A.FAMILY[chosen] == A.FAMILY[mus.cur]
    if switching then
        mus.fast = sameFam
        if not sameFam then mus.lp[chosen] = math.min(mus.lp[chosen] or .08, .08) end
        mus.cur = chosen
    end
    -- familias: si alguna versión se oye o va a oírse, todas suenan sincronizadas
    local fams = {}
    for name, tr in pairs(A.tracks) do
        local fam = A.FAMILY[name]
        if fam and (name == chosen or (mus.k[name] or 0) > 0) then fams[fam] = true end
    end
    for fam in pairs(fams) do
        local list = members(fam)
        local master
        for _, n in ipairs(list) do if A.tracks[n]:isPlaying() then master = A.tracks[n]; break end end
        local pos = master and master:tell() or (mus.famPos and mus.famPos[fam]) or 0
        for _, n in ipairs(list) do
            local tr = A.tracks[n]
            if not tr:isPlaying() then pcall(tr.seek, tr, pos); tr:play()
            elseif tr ~= master then
                local d = math.abs(tr:tell() - pos)
                if d > .04 and d < tr:getDuration() - .5 then pcall(tr.seek, tr, pos) end
            end
        end
    end
    -- canciones sueltas: la elegida suena, las demás se pausan al apagarse
    local tr = A.tracks[chosen]
    if not A.FAMILY[chosen] and not tr:isPlaying() then tr:play() end
    -- fundidos: curva de igual potencia + filtro paso bajo
    local inT = mus.fast and SAME_FADE or FADE_IN
    local outT = mus.fast and SAME_FADE or FADE_OUT
    mus.famPos = mus.famPos or {}
    for name, s in pairs(A.tracks) do
        local on = name == mus.cur
        local k = mus.k[name] or 0
        if on then k = math.min(1, k + dt / inT) else k = math.max(0, k - dt / outT) end
        mus.k[name] = k
        local target = on and (muffle and MUFFLED or 1) or .04
        local f = mus.lp[name] or 1
        local rate = dt / ((on and inT or outT) * .7)
        if f < target then f = math.min(target, f + rate) else f = math.max(target, f - rate) end
        mus.lp[name] = f
        s:setVolume(math.sin(k * math.pi / 2) * (volume / 100) * (A.GAIN[name] or 1))
        setLP(s, f)
    end
    -- pausar lo que ya no se oye (las familias enteras a la vez, recordando el punto)
    local famAlive = {}
    for name in pairs(A.tracks) do
        local fam = A.FAMILY[name]
        if fam and (mus.k[name] or 0) > 0 then famAlive[fam] = true end
    end
    for name, s in pairs(A.tracks) do
        local fam = A.FAMILY[name]
        if s:isPlaying() and (mus.k[name] or 0) <= 0 and name ~= mus.cur then
            if not fam then s:pause()
            elseif not famAlive[fam] and A.FAMILY[mus.cur] ~= fam then
                mus.famPos[fam] = s:tell()
                s:pause()
            end
        end
    end
end

-- Al volver de segundo plano (sobre todo en Android) el sistema puede dejar las
-- fuentes «sonando» pero mudas: se reinician desde donde iban.
function A.resume()
    if not A.tracks then return end
    pcall(function() love.audio.setVolume(love.audio.getVolume()) end)
    for name, s in pairs(A.tracks) do
        local pos = 0
        pcall(function() pos = s:tell() end)
        local wasOn = (mus.k[name] or 0) > 0 or name == mus.cur
        pcall(s.stop, s)
        if wasOn then pcall(s.seek, s, pos); pcall(s.play, s) end
    end
end

function A.load()
    for name, layers in pairs(S) do
        local ok, src = pcall(make, layers)
        if ok then A.sounds[name] = src end
        loadRecorded(name)
    end
    for _, extra in ipairs({"burn", "shuffle", "coin"}) do loadRecorded(extra) end
    A.tracks = {}
    for _, key in ipairs(A.TRACKS) do
        local path = "music/" .. key .. ".ogg"
        if not love.filesystem.getInfo(path) then path = "music/" .. key .. ".wav" end
        if not love.filesystem.getInfo(path) then path = "music/" .. key .. ".mp3" end
        if love.filesystem.getInfo(path) then
            local ok, src = pcall(love.audio.newSource, path, "stream")
            if ok then src:setLooping(true); A.tracks[key] = src end
        end
    end
end

function A.play(name, volume, pitch)
    local rec = A.files[name]
    if rec and volume and volume > 0 then
        local s = rec[love.math.random(#rec)]:clone()
        s:setVolume(volume / 100)
        -- variación leve de tono para que no suene siempre igual
        pcall(s.setPitch, s, (pitch or 1) * (.96 + love.math.random() * .08))
        s:play()
        return
    end
    if name == "burn" then name = "rip" end
    local source = A.sounds[name]
    if source and volume and volume > 0 then
        local s = source:clone()
        s:setVolume(volume / 100)
        if pitch then pcall(s.setPitch, s, pitch) end
        s:play()
    end
end


return A
