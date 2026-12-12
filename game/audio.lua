-- Efectos sintetizados por capas (tono, barrido, ruido filtrado, reverberación corta) y música en bucle.
-- Se generan una sola vez al cargar (A.load) a 44100 Hz y se reutilizan clonando la fuente.
local A = {sounds={}}
local rate = 44100
local tau, pi = math.pi * 2, math.pi
local sin, cos, exp, sqrt, abs, floor, min, max = math.sin, math.cos, math.exp, math.sqrt, math.abs, math.floor, math.min, math.max

-- Capa: {f=Hz, d=duración, t=inicio, w="sine"|"tri"|"sq"|"bell"|"noise"|"band", sw=factor de barrido,
--        v=volumen, a=ataque, dec=caída (def. 2), dk=caída de la campana, det=desafinación en cents (coro),
--        sat=saturación suave, lp/hp=filtros del ruido (0..1, menor = más grave), grain=granos de ruido por
--        segundo (papel), q=resonancia de "band", shape="hann" (sube y baja suave) | swell=crece hasta el final}
-- La lista admite rev (reverberación 0..1) y tail (cola en segundos).
local S = {}
S.tap     = {{f=900, d=.05, w="tri", sw=.75, v=.5, a=.002}, {d=.012, w="noise", lp=.9, hp=.3, v=.22, a=.001}}
S.hover   = {{f=1500, d=.04, w="sine", v=.3, a=.004}}
S.confirm = {{f=523, d=.12, w="tri", v=.45}, {f=784, d=.2, t=.055, w="tri", v=.45}, {f=1568, d=.14, t=.055, w="sine", v=.1}, rev=.08}
S.error   = {{f=190, d=.14, w="sq", sw=.8, v=.3}, {f=130, d=.18, t=.09, w="sq", v=.3}, rev=.04}
S.buy     = {{f=1318, d=.14, w="bell", dk=7, v=.5}, {f=1760, d=.26, t=.06, w="bell", dk=6, v=.5}, {d=.04, w="noise", lp=.9, hp=.35, v=.18},
             rev=.12}
S.pack    = {{d=.4, w="band", f=2600, sw=.6, q=1.4, grain=75, v=.8, shape="hann", skew=.75},
             {d=.3, w="noise", lp=.16, hp=.04, grain=40, v=.35, shape="hann", skew=.7}, {f=170, d=.3, w="tri", sw=.55, v=.1, shape="hann"}, rev=.06}
S.flip    = {{d=.09, w="band", f=2200, sw=2.4, q=1.1, v=.55, shape="hann", skew=.6}, {d=.012, w="noise", lp=.8, hp=.25, v=.22, a=.001},
             {f=640, d=.07, w="sine", sw=1.7, v=.14, shape="hann"}, rev=.05}
S.rare    = {{f=523, d=.22, w="bell", dk=6, v=.45}, {f=659, d=.24, t=.06, w="bell", dk=6, v=.45}, {f=784, d=.28, t=.12, w="bell", dk=6, v=.45},
             {f=1046, d=.7, t=.18, w="bell", dk=4.5, v=.5}, {f=523, d=.7, t=.18, w="sine", det=7, v=.18}, {d=.6, t=.18, w="band", f=6500, q=2, v=.05, shape="hann"},
             rev=.25, tail=.7}
S.draw    = {{d=.11, w="band", f=1500, sw=2.2, q=1.2, v=.5, shape="hann", skew=.7}, {f=700, d=.06, w="tri", sw=1.3, v=.14}, rev=.04}
S.place   = {{f=130, d=.2, w="sine", sw=.45, v=.8, sat=2}, {d=.05, w="noise", lp=.3, v=.3}, {d=.01, w="noise", lp=.7, hp=.2, v=.2, a=.001}, rev=.06}
S.hit     = {{d=.13, w="noise", lp=.45, v=.5}, {f=170, d=.16, w="sine", sw=.4, v=.8, sat=2.5}, {d=.015, w="noise", lp=.9, hp=.3, v=.3, a=.001}, rev=.06}
S.bighit  = {{d=.3, w="noise", lp=.35, v=.6}, {f=95, d=.36, w="sine", sw=.4, v=.9, sat=2.5}, {f=230, d=.22, w="tri", sw=.5, v=.35},
             {d=.02, w="noise", lp=.9, hp=.3, v=.35, a=.001}, rev=.14, tail=.5}
S.shield  = {{f=660, d=.18, w="sine", sw=1.5, v=.4}, {f=990, d=.3, t=.06, w="bell", dk=6, v=.35}, rev=.1}
S.heal    = {{f=523, d=.18, w="bell", dk=6, v=.4}, {f=659, d=.22, t=.07, w="bell", dk=6, v=.4}, {f=784, d=.4, t=.14, w="bell", dk=5, v=.4}, rev=.2}
S.mana    = {{f=740, d=.16, w="sine", sw=1.5, v=.4}, {f=1480, d=.26, t=.05, w="bell", dk=6, v=.25}, rev=.15}
S.death   = {{d=.34, w="noise", lp=.4, v=.5, sw=.3}, {f=320, d=.38, w="tri", sw=.25, v=.45}, rev=.15, tail=.5}
S.chips   = {{d=.035, w="band", f=3200, q=2.5, v=.6}, {d=.035, t=.05, w="band", f=3500, q=2.5, v=.6}, {d=.035, t=.1, w="band", f=3000, q=2.5, v=.55},
             {f=2093, d=.14, t=.1, w="bell", dk=7, v=.18}, rev=.06}
S.poker   = {{f=392, d=.14, w="tri", v=.4}, {f=523, d=.14, t=.06, w="tri", v=.4}, {f=659, d=.16, t=.12, w="tri", v=.4},
             {f=880, d=.4, t=.18, w="bell", dk=5, v=.45}, rev=.15}
S.turn    = {{f=330, d=.24, w="bell", dk=5, v=.4}, {f=494, d=.4, t=.1, w="bell", dk=5, v=.4}, rev=.2}
S.win     = {{f=392, d=.22, w="tri", v=.4}, {f=523, d=.22, t=.12, w="tri", v=.4}, {f=659, d=.27, t=.24, w="tri", v=.4},
             {f=784, d=.32, t=.36, w="tri", v=.45}, {f=1046, d=.9, t=.48, w="bell", dk=4.5, v=.5}, {f=523, d=.9, t=.48, w="sine", det=6, v=.3},
             rev=.25, tail=.7}
S.lose    = {{f=392, d=.38, w="tri", v=.4}, {f=330, d=.38, t=.3, w="tri", v=.4}, {f=262, d=.9, t=.6, w="tri", sw=.9, v=.45, det=8},
             rev=.2, tail=.6}
S.rip     = {{d=.5, w="band", f=3400, sw=.55, q=.9, grain=105, v=.9, a=.012, dec=1.3},
             {d=.45, w="noise", lp=.5, hp=.3, grain=140, v=.4, a=.01, dec=1.5},
             {d=.4, w="noise", lp=.1, hp=.03, v=.3, a=.02, dec=1.6, sw=.5},
             {f=120, d=.16, w="sine", sw=.6, v=.2, sat=1.5}, rev=.07, tail=.35}
for k, tt in ipairs({0, .045, .1, .16, .22, .3, .37}) do     -- crujidos de las fibras del papel
    S.rip[#S.rip + 1] = {d=.014, t=tt, w="band", f=2400 + (k * 977) % 2600, q=2, v=.55 - k * .04, a=.001}
end
S.whoosh  = {{d=.34, w="band", f=380, sw=4, q=.8, v=.8, shape="hann", skew=.8}, {d=.3, w="noise", lp=.12, sw=3, v=.25, shape="hann"}, rev=.1}
S.thud    = {{f=100, d=.22, w="sine", sw=.45, v=.9, sat=2}, {d=.06, w="noise", lp=.25, v=.3}, {d=.012, w="band", f=1800, q=1.5, v=.25, a=.001}, rev=.06}
S.ding    = {{f=1046, d=.5, w="bell", dk=5, v=.45}, rev=.18, tail=.5}
S.chord   = {{f=523, d=1.1, w="bell", dk=3.5, v=.3}, {f=659, d=1.1, t=.03, w="bell", dk=3.5, v=.3}, {f=784, d=1.1, t=.06, w="bell", dk=3.5, v=.3},
             {f=1046, d=1.2, t=.09, w="bell", dk=3.2, v=.3}, {f=262, d=1.1, w="sine", det=6, v=.3}, {d=.9, w="band", f=7000, q=2, v=.05, shape="hann"},
             rev=.3, tail=.9}

-- Revelación de una carta especial: carga que sube, explosión y fanfarria propia.
S.reveal_charge = {{f=110, d=1.2, w="tri", sw=4.2, v=.3, swell=true}, {f=220, d=1.2, w="sine", sw=4.2, v=.22, swell=true},
                   {d=1.2, w="band", f=300, sw=9, q=1.2, v=.35, swell=true}, {f=55, d=1.2, w="sine", sw=2, v=.35, swell=true},
                   {f=1760, d=1.2, w="sine", sw=2, v=.05, swell=true, det=12}, rev=.1, tail=.15}
S.reveal_boom   = {{d=.02, w="noise", lp=.9, hp=.3, v=.5, a=.001}, {d=1.0, w="noise", lp=.3, v=.55}, {f=70, d=1.0, w="sine", sw=.35, v=1, sat=2.5},
                   {f=140, d=.6, w="tri", sw=.4, v=.45}, {d=1.4, t=.05, w="band", f=5200, q=1.6, v=.1, shape="hann", skew=.4}, rev=.22, tail=.9}
S.reveal_jingle = {{f=523, d=.18, w="bell", dk=6, v=.45}, {f=659, d=.18, t=.11, w="bell", dk=6, v=.45}, {f=784, d=.18, t=.22, w="bell", dk=6, v=.45},
                   {f=988, d=.2, t=.33, w="bell", dk=6, v=.45}, {f=1046, d=1.3, t=.46, w="bell", dk=3.2, v=.55},
                   {f=523, d=1.3, t=.46, w="tri", det=7, v=.25}, {f=659, d=1.3, t=.46, w="tri", det=7, v=.2}, {f=784, d=1.3, t=.46, w="tri", det=7, v=.2},
                   {f=262, d=1.4, t=.46, w="sine", v=.4}, {d=1.2, t=.46, w="band", f=7000, q=2, v=.05, shape="hann"}, rev=.3, tail=1.1}
S.slide         = {{d=.22, w="band", f=1500, sw=2.2, q=1.3, v=.55, shape="hann", skew=.7}, {d=.012, t=.15, w="band", f=3800, q=1.8, v=.3, a=.001},
                   {f=600, d=.08, t=.12, w="tri", sw=1.3, v=.1}, rev=.05}

-- Volumen final de cada sonido (pico), para que queden equilibrados entre sí.
local GAIN = {hover=.2, tap=.36, confirm=.46, error=.42, buy=.5, pack=.5, flip=.45, rare=.6, draw=.45, place=.7, hit=.72, bighit=.88,
    shield=.5, heal=.52, mana=.5, death=.7, chips=.5, poker=.55, turn=.5, win=.62, lose=.58, rip=.72, whoosh=.5, thud=.78, ding=.5,
    chord=.6, reveal_charge=.55, reveal_boom=.95, reveal_jingle=.68, slide=.42}

-- Partes de la campana: razón de frecuencia, amplitud, caída extra
local BELL = {{1, .62, 0}, {2, .14, .6}, {2.756, .28, 1}, {4.07, .1, 1.5}, {5.404, .14, 2}}

local function ramp(x) if x >= 1 then return 1 end return .5 - .5 * cos(pi * x) end

-- Envolvente: ataque en coseno (sin clics), caída suave hasta cero.
local function envAt(l, i, n, att)
    local prog = i / n
    if l.shape == "hann" then
        local s = sin(pi * (l.skew and prog ^ l.skew or prog))
        return s * s
    elseif l.swell then
        return prog ^ 1.6 * min(1, (1 - prog) * 14)
    end
    return ramp(i / rate / att) * (1 - prog) ^ (l.dec or 2)
end

local function soft(v, sat)
    local s = v * sat
    return s / (1 + abs(s)) * (1 + sat) / sat
end

-- Un tono (sin armónicos limitados en banda para que no haya aliasing)
local function osc(w, x, f)
    local v = sin(x)
    if w == "tri" then
        if f < 3500 then v = v - sin(3 * x) / 9 + sin(5 * x) / 25 end
    elseif w == "sq" then
        v = v * .75
        if f < 3000 then v = v + sin(3 * x) / 4 + sin(5 * x) / 7 + sin(7 * x) / 10 end
    end
    return v
end

local function renderTone(l, buf, samples)
    local start = floor((l.t or 0) * rate)
    local n = floor(l.d * rate)
    local att = l.a or .005
    local amp = (l.v or .5) * .5
    local sw = l.sw or 1
    local det = l.det and 2 ^ (l.det / 1200)
    local ph, ph2 = 0, 0
    for i = 0, n - 1 do
        local idx = start + i + 1
        if idx > samples then break end
        local f = l.f * (1 + (sw - 1) * i / n)
        ph = ph + f / rate
        local v = osc(l.w, tau * ph, f)
        if det then
            ph2 = ph2 + f * det / rate
            v = (v + osc(l.w, tau * ph2, f)) * .5
        end
        if l.sat then v = soft(v, l.sat) end
        buf[idx] = buf[idx] + v * envAt(l, i, n, att) * amp
    end
end

local function renderBell(l, buf, samples)
    local start = floor((l.t or 0) * rate)
    local n = floor(l.d * rate)
    local att = l.a or .002
    local amp = (l.v or .5) * .5
    local dk = l.dk or 5.5
    local sw = l.sw or 1
    local m = #BELL
    local ph, a, dec = {}, {}, {}
    for j = 1, m do ph[j] = 0; a[j] = BELL[j][2]; dec[j] = exp(-dk * (1 + BELL[j][3] * .5) / n) end
    for i = 0, n - 1 do
        local idx = start + i + 1
        if idx > samples then break end
        local f = l.f * (1 + (sw - 1) * i / n)
        local v = 0
        for j = 1, m do
            local fj = f * BELL[j][1]
            if fj < 16000 then
                ph[j] = ph[j] + fj / rate
                v = v + sin(tau * ph[j]) * a[j]
            end
            a[j] = a[j] * dec[j]
        end
        -- ataque suave y salida a cero en el último tramo
        buf[idx] = buf[idx] + v * ramp(i / rate / att) * min(1, (n - i) / (.02 * rate)) * amp
    end
end

-- Ruido filtrado: "noise" (paso bajo de dos polos + paso alto opcional) o "band" (filtro de estado resonante).
local function renderNoise(l, buf, samples, rnd)
    local start = floor((l.t or 0) * rate)
    local n = floor(l.d * rate)
    local att = l.a or .008
    local amp = (l.v or .5) * .6
    local sw = l.sw or 1
    local band = l.w == "band"
    local k = l.lp or .5
    local hpk = l.hp and (1 - sqrt(1 - l.hp))
    local s1, s2, h1, low, bnd = 0, 0, 0, 0, 0
    local q1 = 1 / (l.q or 1.2)
    local gdt, gTarget, gAmp, gCoef = 0, 1, 1, 0
    local gEvery
    if l.grain then gEvery = floor(rate / l.grain); gCoef = 1 - exp(-4 * l.grain / rate) end
    for i = 0, n - 1 do
        local idx = start + i + 1
        if idx > samples then break end
        local prog = i / n
        local x = rnd()
        local v
        if band then
            local fc = min(7000, l.f * (1 + (sw - 1) * prog))
            local f1 = 2 * sin(pi * fc / rate)
            low = low + f1 * bnd
            local high = x - low - q1 * bnd
            bnd = bnd + f1 * high
            v = bnd * q1 * min(10, 1 / sqrt(pi * fc * q1 / rate))
        else
            local kk = min(.99, max(.004, k * (1 + (sw - 1) * prog)))
            kk = 1 - sqrt(1 - kk)
            s1 = s1 + (x - s1) * kk
            s2 = s2 + (s1 - s2) * kk
            local a = 1 - kk
            v = s2 / sqrt(kk * (1 + a * a) / (2 - kk) ^ 3)
            if v > 6 then v = 6 elseif v < -6 then v = -6 end
            v = v * .7
        end
        if hpk then h1 = h1 + (v - h1) * hpk; v = v - h1 end
        if gEvery then
            if i % gEvery == 0 then gTarget = (rnd() * .5 + .5) ^ 2 end
            gAmp = gAmp + (gTarget - gAmp) * gCoef
            v = v * (.2 + .8 * gAmp * 1.6)
        end
        buf[idx] = buf[idx] + v * envAt(l, i, n, att) * amp
    end
end

-- Reverberación corta (4 peines con amortiguación + 2 pasa-todo), mezclada con la señal seca.
local function reverb(buf, samples, mix)
    local ms = {29.7, 37.1, 41.1, 43.7}
    local combs = {}
    for j, m in ipairs(ms) do
        local len = floor(m * rate / 1000)
        local line = {}
        for i = 1, len do line[i] = 0 end
        combs[j] = {line=line, len=len, pos=1, lp=0}
    end
    local aps = {}
    for j, m in ipairs({5, 1.7}) do
        local len = floor(m * rate / 1000)
        local line = {}
        for i = 1, len do line[i] = 0 end
        aps[j] = {line=line, len=len, pos=1}
    end
    local fb, damp = .78, .35
    for i = 1, samples do
        local x = buf[i]
        local w = 0
        for j = 1, 4 do
            local c = combs[j]
            local y = c.line[c.pos]
            c.lp = c.lp + (y - c.lp) * (1 - damp)
            c.line[c.pos] = x + c.lp * fb
            c.pos = c.pos + 1
            if c.pos > c.len then c.pos = 1 end
            w = w + y
        end
        w = w * .25
        for j = 1, 2 do
            local ap = aps[j]
            local y = ap.line[ap.pos]
            local z = w + y * .5
            ap.line[ap.pos] = z
            w = y - z * .5
            ap.pos = ap.pos + 1
            if ap.pos > ap.len then ap.pos = 1 end
        end
        buf[i] = x + w * mix * 1.6
    end
end

local function make(name, layers)
    local length = 0
    for _, l in ipairs(layers) do length = max(length, (l.t or 0) + l.d) end
    local rev = layers.rev or 0
    local tail = layers.tail or (rev > 0 and .3 or .06)
    local samples = floor((length + tail) * rate)
    local buf = {}
    for i = 1, samples do buf[i] = 0 end
    local seed = 12345
    for c = 1, #name do seed = (seed * 31 + name:byte(c)) % 2147483647 end
    local function rnd() seed = seed * 16807 % 2147483647; return seed / 1073741824 - 1 end
    for _, l in ipairs(layers) do
        if l.w == "noise" or l.w == "band" then renderNoise(l, buf, samples, rnd)
        elseif l.w == "bell" then renderBell(l, buf, samples)
        else renderTone(l, buf, samples) end
    end
    if rev > 0 then reverb(buf, samples, rev) end
    -- quita continua, suaviza lo más agudo y deja la salida a cero en los extremos
    local fade = min(floor(.05 * rate), floor(tail * .6 * rate))
    local x1, y1, lp = 0, 0, 0
    local peak = 1e-9
    for i = 1, samples do
        local x = buf[i]
        local y = x - x1 + .997 * y1
        x1, y1 = x, y
        lp = lp + (y - lp) * .82
        local left = samples - i
        local f = left < fade and ramp(left / fade) or 1
        local o = lp * f * ramp(i / (.002 * rate))
        buf[i] = o
        if abs(o) > peak then peak = abs(o) end
    end
    local g = (GAIN[name] or .55) / peak
    local data = love.sound.newSoundData(samples, rate, 16, 1)
    for i = 1, samples do data:setSample(i - 1, buf[i] * g) end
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

-- chosen: pista que debe oírse; muffle: versión apagada (true: filtro cerrado; número 0..1: cuánto agudo deja pasar)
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
        -- muffle: true = apagada del todo (pausa, eventos); un número = cuánto pasa (abrir sobres: algo amortiguada)
        local target = on and ((type(muffle) == "number" and muffle) or (muffle and MUFFLED) or 1) or .04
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

-- tick(f): opcional, f entre 0 y 1; la pantalla de carga de main.lua lo usa para repartir el trabajo entre frames.
function A.load(tick)
    local total, n = 3 + #A.TRACKS, 0
    for _ in pairs(S) do total = total + 1 end
    local function step() n = n + 1; if tick then tick(n / total) end end
    for name, layers in pairs(S) do
        local ok, src = pcall(make, name, layers)
        if ok then A.sounds[name] = src end
        loadRecorded(name)
        step()
    end
    for _, extra in ipairs({"burn", "shuffle", "coin"}) do loadRecorded(extra); step() end
    A.tracks = {}
    for _, key in ipairs(A.TRACKS) do
        local path = "music/" .. key .. ".ogg"
        if not love.filesystem.getInfo(path) then path = "music/" .. key .. ".wav" end
        if not love.filesystem.getInfo(path) then path = "music/" .. key .. ".mp3" end
        if love.filesystem.getInfo(path) then
            local ok, src = pcall(love.audio.newSource, path, "stream")
            if ok then src:setLooping(true); A.tracks[key] = src
            else
                local app = rawget(_G, "VESPERAL")
                if app and app.diagAdd then app:diagAdd("Música " .. key .. ": " .. tostring(src)) end
            end
        end
        step()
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
