-- Arnés del foil por carta (data/foilstyles.lua, ui/foilfx.lua, ui/cardfx.lua, Bazar, álbum, sincronización online):
--   1) los 8 estilos: pesos (suman 1000 y son los del servidor, migración 0040), sorteo con esos pesos, efecto del shader;
--   2) perfil: las foils de antes reciben estilo, sobran -> se pierden las más comunes, el estilo que se ve (el más raro o el
--      elegido en el álbum), copias por estilo;
--   3) Bazar sin sesión: cada copia foil de un sobre recibe su estilo y queda guardada; la apertura entera de un sobre de foils
--      con un Eclipse: fanfarria, cartel del estilo, abanico final;
--   4) fanfarria escalonada: cada rareza de estilo suena y brilla más que la anterior (solo sonidos que ya existen);
--   5) Vesperal Online: el estilo llega del servidor (buy_pack -> foil_style, get_foil_styles) y el cliente no inventa ninguno;
--   6) álbum: la vista grande enseña cada estilo que tienes con su nombre y su rareza y deja elegir cuál se ve;
--   7) inglés: nombres de estilos y rarezas traducidos.
-- Uso: SRV=<vesperal-online> texlua t_foil_carta.lua [shots]      (capturas en /tmp/foil-*.png)
dofile("./lovestub.lua")
dofile("./rec.lua")
math.randomseed(40)
local app = dofile("./appstub.lua")
REC.patch()
local shots = arg[1] == "shots"
local errors = {}
local function check(cond, msg) if not cond then errors[#errors + 1] = msg; print("FALLO: " .. msg) end end
local Lang = require("idioma")
pcall(Lang.set, "es"); app.data.options.language = "es"
local FSt = require("data.foilstyles")
local FX = require("ui.cardfx")
local V = require("ui.cardview")
local C = require("data.cards")
local K = require("data.content")
local SRV = os.getenv("SRV") or "../../../srv-integra"

-- 1) estilos -------------------------------------------------------------------------------------------------------------
check(#FSt.LIST == 8, "8 estilos")
check(FSt.TOTAL == 1000, "los pesos suman 1000")
local ids, prevW = {}, math.huge
for i, s in ipairs(FSt.LIST) do
    ids[#ids + 1] = s.id
    check(s.weight <= prevW, "de más común a más raro: " .. s.id)
    prevW = s.weight
    check(FX.styleIndex("x", s.id) == s.idx, "efecto del shader de " .. s.id)
    check(FX.STYLES[s.idx + 1] == s.id, "FX.STYLES[" .. s.idx .. "] = " .. s.id)
    check(FSt.TIERS[s.tier] ~= nil, "rareza de " .. s.id)
    if i > 1 then check(s.tier >= FSt.LIST[i - 1].tier, "la rareza sube con la rareza del estilo: " .. s.id) end
end
check(FSt.byId.eclipse.tier == 5 and FSt.byId.eclipse.weight == 10, "el negativo (eclipse) es el más raro (1 %)")
check(FSt.byId.foil.idx == 0 and FSt.byId.holo.idx == 1 and FSt.byId.poly.idx == 2 and FSt.byId.eclipse.idx == 3, "los 4 de siempre conservan su efecto")
-- el shader tiene un efecto por estilo (0..7)
do
    local f = io.open("../../game/ui/cardfx.lua"); local src = f:read("*a"); f:close()
    for _, cut in ipairs({"uStyle < 0.5", "uStyle < 1.5", "uStyle < 2.5", "uStyle < 3.5", "uStyle < 4.5", "uStyle < 5.5", "uStyle < 6.5"}) do
        check(src:find(cut, 1, true), "rama del shader: " .. cut)
    end
    for _, name in ipairs({"PAN DE ORO", "ESCARCHA", "AURORA", "VIDRIERA"}) do check(src:find(name, 1, true), "efecto nuevo " .. name) end
end
-- mismos pesos que el servidor (0040)
do
    local f = io.open(SRV .. "/supabase/migrations/0040_foil_por_carta.sql")
    check(f ~= nil, "migración 0040 en " .. SRV)
    if f then
        local sql = f:read("*a"); f:close()
        for _, s in ipairs(FSt.LIST) do
            local w = sql:match("%('" .. s.id .. "',%s*'[^']*',%s*%d+,%s*%d+,%s*(%d+)%)")
            check(tonumber(w) == s.weight, "peso de " .. s.id .. " en el servidor (" .. tostring(w) .. " / " .. s.weight .. ")")
            local tier = sql:match("%('" .. s.id .. "',%s*'[^']*',%s*%d+,%s*(%d+),")
            check(tonumber(tier) == s.tier, "rareza de " .. s.id .. " en el servidor")
        end
    end
end
-- sorteo
do
    local N, cnt = 200000, {}
    for _ = 1, N do local s = FSt.roll(math.random); cnt[s] = (cnt[s] or 0) + 1 end
    local line = {}
    for _, s in ipairs(FSt.LIST) do
        local p = (cnt[s.id] or 0) / N
        line[#line + 1] = string.format("%s %.2f%%", s.id, p * 100)
        check(math.abs(p - s.weight / 1000) < math.max(.004, s.weight / 1000 * .08), "sorteo de " .. s.id .. string.format(" (%.3f)", p))
    end
    print("sorteo de " .. N .. ": " .. table.concat(line, ", "))
end

-- 2) perfil --------------------------------------------------------------------------------------------------------------
do
    local d = {foils = {s1_1 = 2, s2_2 = 1, s3_3 = 0}, foilStyle = {s2_2 = "aurora"}}
    FSt.reconcile(d, math.random)
    check(#d.foilStyles.s1_1 == 2 and #d.foilStyles.s2_2 == 1, "las foils de antes reciben estilo")
    check(d.foilStyles.s2_2[1] == "aurora", "el estilo guardado de antes se respeta")
    check(d.foilStyles.s3_3 == nil and d.foilStyle == nil, "sin foils, sin estilos; el campo viejo se limpia")
    d.foils.s1_1 = 3; d.foilStyles.s1_1 = {"foil", "eclipse", "gold", "holo"}
    FSt.reconcile(d)
    table.sort(d.foilStyles.s1_1)
    check(table.concat(d.foilStyles.s1_1, ",") == "eclipse,gold,holo", "sobran estilos: se pierde el más común (" .. table.concat(d.foilStyles.s1_1, ",") .. ")")
    check(FSt.shown(d, "s1_1") == "eclipse", "se ve el estilo más raro")
    d.foilShow = {s1_1 = "gold"}
    check(FSt.shown(d, "s1_1") == "gold", "o el elegido en el álbum")
    d.foilShow.s1_1 = "poly"; FSt.reconcile(d)
    check(d.foilShow.s1_1 == nil and FSt.shown(d, "s1_1") == "eclipse", "elegido que ya no tienes: vuelve el más raro")
    d.foilStyles.s1_1 = {"foil", "foil", "aurora"}; d.foils.s1_1 = 3
    local cp = FSt.copies(d, "s1_1")
    check(#cp == 2 and cp[1].style == "aurora" and cp[2].count == 2, "copias por estilo, de más raro a más común")
    -- el dibujo usa el estilo de la copia
    V.profile = d
    check(V.foilStyle("s1_1") == "aurora", "V.foilStyle: el que se ve")
    check(V.foilStyle("s1_1", "frost") == "frost", "V.foilStyle: la copia que pide la vista")
    check(FSt.valid(V.foilStyle("s4_4")), "carta sin copias con estilo: uno estable")
    V.profile = app.data
end

-- 3) Bazar sin sesión ----------------------------------------------------------------------------------------------------
app.data.collection, app.data.foils, app.data.foilStyles, app.data.fullarts, app.data.foilShow = {}, {}, {}, {}, nil
app.data.oro = 999999
local B = require("scenes.bazaar")
local X = require("ui.fx")
local FF = require("ui.foilfx")
local sounds = {}
function app:play(name, pitch) sounds[#sounds + 1] = name; self.sounds = (self.sounds or 0) + 1 end
B.fx = X.new(app)
local foilPack
for _, p in ipairs(K.packs) do if p.allFoil then foilPack = p end end
check(foilPack ~= nil, "hay sobre de foils")
local cnt, total = {}, 0
for _ = 1, 600 do
    local o = B.beginOpen(app, foilPack, 640, 360)
    local last
    for _, c in ipairs(o.cards) do
        check(c.foil and FSt.valid(c.foilStyle), "carta del sobre de foils con estilo")
        cnt[c.foilStyle] = (cnt[c.foilStyle] or 0) + 1; total = total + 1
        -- a igual rareza y versión, la copia foil más rara sale después
        if last and C.byId[last.id].rarity == C.byId[c.id].rarity and not last.full and not c.full then
            check(FSt.rankOf(last.foilStyle) <= FSt.rankOf(c.foilStyle), "orden del sobre por estilo")
        end
        last = c
    end
    B.open = nil
end
local sumF, sumS = 0, 0
for id, n in pairs(app.data.foils) do
    sumF = sumF + n
    sumS = sumS + #(app.data.foilStyles[id] or {})
    check(#(app.data.foilStyles[id] or {}) == n, "copias con estilo de " .. id)
end
check(sumF == total and sumS == total, "cada foil guardada con su estilo (" .. sumF .. "/" .. sumS .. "/" .. total .. ")")
for _, s in ipairs(FSt.LIST) do
    local p = (cnt[s.id] or 0) / total
    check(math.abs(p - s.weight / 1000) < math.max(.02, s.weight / 1000 * .5), "reparto del Bazar: " .. s.id .. string.format(" %.3f", p))
end
-- foil en un sobre normal: también con estilo
do
    local vela = K.packById and K.packById.vela or K.packs[1]
    local got = 0
    for _ = 1, 400 do
        local o = B.beginOpen(app, vela, 640, 360)
        for _, c in ipairs(o.cards) do if c.foil then got = got + 1; check(FSt.valid(c.foilStyle), "foil de un sobre normal con estilo") end end
        B.open = nil
    end
    check(got > 0, "en 400 sobres normales sale algún foil (" .. got .. ")")
end

-- 4) fanfarria escalonada ------------------------------------------------------------------------------------------------
local KNOWN = {}
do
    local f = io.open("../../game/audio.lua"); local src = f:read("*a"); f:close()
    for name in src:gmatch("\nS%.([%w_]+)%s*=") do KNOWN[name] = true end
end
local prevSounds, prevParts = -1, -1
for tier = 1, 5 do
    local style
    for _, s in ipairs(FSt.LIST) do if s.tier == tier then style = s.id end end
    sounds = {}
    local fx = X.new(app)
    app.t = 100 * tier
    local st = FF.reveal(app, fx, style, 640, 360, 236)
    for _ = 1, 60 do app.t = app.t + 1/30; FF.update(app) end
    check(not FF.busy(), "la fanfarria termina")
    local set = {}
    for _, s in ipairs(sounds) do set[s] = true; check(KNOWN[s], "sonido que existe: " .. s) end
    local n = #sounds
    check(n > prevSounds, "rareza " .. tier .. " suena más (" .. n .. " > " .. prevSounds .. ")")
    check(#fx.parts > prevParts, "rareza " .. tier .. " brilla más (" .. #fx.parts .. " partículas)")
    prevSounds, prevParts = n, #fx.parts
    check(st and st.tier == tier, "estado de la fanfarria")
    if tier == 1 then check(not set.rare and not set.reveal_boom, "común: sin fanfarria grande") end
    if tier >= 3 then check(set.rare, "raro: fanfarria «rare»") end
    if tier >= 4 then check(set.reveal_jingle and fx.flash > 0 or set.reveal_jingle, "épico: jingle") end
    if tier == 5 then check(set.reveal_boom and set.reveal_jingle, "legendario: boom y jingle") end
    -- sin animaciones no se lanza la onda
    print(string.format("fanfarria %-10s (%s): %d sonidos [%s], %d partículas", FSt.TIERS[tier].name, style, n, table.concat(sounds, " "), #fx.parts))
end
app.t = 0

-- apertura entera de un sobre de foils con un Eclipse (capturas: cartel del estilo y abanico final)
FX.enabled = false   -- el renderizador de capturas no tiene shaders: las cartas se pintan sin efecto
local function frames(n)
    for _ = 1, n do
        app.t = app.t + 1/30; CLOCK = app.t; app.dt = 1/30
        local ok, err = pcall(B.update, app, 1/30); if not ok then check(false, "update: " .. tostring(err)) end
        REC.reset(); app.hits = {}
        local ok2, err2 = xpcall(B.draw, debug.traceback, app); if not ok2 then check(false, "draw: " .. tostring(err2)) end
        if app.modal then local ok3, e3 = pcall(app.modal.draw, app); if not ok3 then check(false, "modal: " .. tostring(e3)) end end
    end
end
local function texts()
    local out = {}
    for _, e in ipairs(REC.log) do if e.op == "text" then out[#out + 1] = e.s end end
    return table.concat(out, "\n")
end
local function shot(name)
    if not shots then return end
    REC.dump("./" .. name .. ".log")
    os.execute("GAME=../../game python3 ./render.py ./" .. name .. ".log /tmp/" .. name .. ".png")
    print("captura /tmp/" .. name .. ".png")
end
B.enter(app, {})
local preset = {{id = "s1_2", new = true, gold = 0, flipped = false, foil = true, foilStyle = "gold"},
    {id = "s2_10", new = true, gold = 0, flipped = false, foil = true, foilStyle = "aurora"},
    {id = "s4_7", new = true, gold = 0, flipped = false, foil = true, foilStyle = "eclipse"}}
local o = B.beginOpen(app, foilPack, 640, 600, preset)
frames(30)
B.keypressed(app, "return")       -- rasgar el sobre
for _ = 1, 200 do frames(1); if o.stage == "cards" then break end end
check(o.stage == "cards", "el sobre se abre (" .. tostring(o.stage) .. ")")
local seen = {}
sounds = {}
for i = 1, #preset do
    check(o.cur == i, "carta de arriba " .. i .. " (" .. tostring(o.cur) .. ")")
    if not o.cards[i].shown then B.keypressed(app, "space") end
    for _ = 1, 90 do frames(1); if o.cards[i].shown then break end end
    frames(20)
    check(o.cards[i].shown and o.cards[i].ffx and o.cards[i].ffx.style == preset[i].foilStyle, "fanfarria de la carta " .. i)
    local tx = texts()
    local st = FSt.byId[preset[i].foilStyle]
    check(tx:find("Foil · " .. st.name, 1, true) and tx:find(FSt.TIERS[st.tier].name, 1, true), "cartel «Foil · " .. st.name .. "» con su rareza")
    seen[i] = table.concat(sounds, " ")
    shot("foil-sobre-" .. i .. "-" .. st.id)
    -- se aparta: los sonidos que vengan son ya de la siguiente
    sounds = {}
    if i < #preset then frames(15); B.keypressed(app, "space"); frames(2) end
end
print("sonidos al ver Pan de oro: " .. seen[1])
print("sonidos al ver Aurora: " .. seen[2])
print("sonidos al ver Eclipse: " .. seen[3])
check(#seen[3] > #seen[1], "el Eclipse suena más que el Pan de oro")
B.keypressed(app, "space"); frames(60)
for _ = 1, 120 do frames(1); if o.stage == "summary" then break end end
check(o.stage == "summary", "abanico final")
frames(40)
check(texts():find("Foil · Eclipse", 1, true), "abanico: cartel del estilo de la seleccionada")
shot("foil-sobre-abanico")
B.open = nil

-- 5) Vesperal Online: estilo del servidor ---------------------------------------------------------------------------------
do
    package.loaded["online.auth"] = {userId = function() return "u-me" end, loggedIn = function() return true end, username = function() return "aria" end,
        on = function() end, setProfile = function() end, verifying = function() return false end, profile = function() return {username = "aria"} end}
    package.loaded["online.net"] = {reachable = true, available = function() return true end, update = function() end}
    package.loaded["online.config"] = {ok = function() return true end}
    local Fk = dofile("./fakeserver.lua")
    package.loaded["online.api"] = Fk.api()
    local Api = package.loaded["online.api"]
    local Sync = require("online.sync")
    Sync.init(app)
    app.data.collection, app.data.foils, app.data.foilStyles = {}, {}, {}
    local cards = Sync.cardsFromServer({price = 0}, {gold = 100, cards = {
        {id = "s1_3", foil = true, foil_style = "glass", gold = 0}, {id = "s1_4", foil = true, foil_style = "nada", gold = 0},
        {id = "s1_5", foil = false, gold = 0}}})
    check(cards and #cards == 3, "cartas del servidor")
    local by = {}; for _, c in ipairs(cards) do by[c.id] = c end
    check(by.s1_3.foilStyle == "glass" and app.data.foilStyles.s1_3[1] == "glass", "estilo del servidor en la carta y en la colección")
    check(by.s1_4.foilStyle == nil and app.data.foilStyles.s1_4 == nil, "estilo desconocido: el cliente no inventa ninguno")
    check(cards[#cards].id == "s1_3" or C.byId[cards[#cards].id].rarity > C.byId.s1_3.rarity, "la foil de Vidriera, al final (a igual rareza)")
    -- get_foil_styles sustituye a los locales
    app.data.foils = {s1_3 = 2, s2_2 = 1}
    Api.get_foil_styles = function(cb) cb(true, {styles = {s1_3 = {"eclipse", "foil"}, s2_2 = {"frost"}, zz = {"holo"}, s3_3 = {"malo"}}}) end
    local ok
    Sync.fetchFoilStyles(function(r) ok = r end)
    check(ok and app.data.foilStyles.s1_3[1] == "eclipse" and #app.data.foilStyles.s1_3 == 2 and app.data.foilStyles.s2_2[1] == "frost", "get_foil_styles se aplica")
    check(app.data.foilStyles.zz == nil and app.data.foilStyles.s3_3 == nil, "ids y estilos desconocidos fuera")
    -- la API real tiene la RPC (la falsa no lleva SPEC)
    package.loaded["online.api"] = nil
    local okR, Real = pcall(require, "online.api")
    check(okR and Real.SPEC.get_foil_styles ~= nil, "SPEC de get_foil_styles en online/api.lua")
end

-- 6) álbum -----------------------------------------------------------------------------------------------------------------
do
    local AL = require("scenes.album")
    app.data.collection = {s1_7 = 5}
    app.data.foils = {s1_7 = 4}
    app.data.fullarts = {s1_7 = 0}
    app.data.foilStyles = {s1_7 = {"foil", "aurora", "eclipse", "aurora"}}
    app.data.foilShow = nil
    V.profile = app.data
    local vers = AL.versionsOf(app.data, "s1_7", app.data)
    local labels = {}
    for _, v in ipairs(vers) do labels[#labels + 1] = (v.style or v.label) .. "x" .. v.count end
    check(table.concat(labels, ",") == "Normalx1,eclipsex1,aurorax2,foilx1", "versiones del álbum: " .. table.concat(labels, ","))
    app.modal = nil
    AL.enter(app, {mode = "mazo"})
    AL.openCardView(app, "s1_7", 300, 300, 104)
    for _ = 1, 20 do
        app.t = app.t + 1/30; CLOCK = app.t
        REC.reset(); app.hits = {}
        local okD, e = xpcall(AL.draw, debug.traceback, app); if not okD then check(false, "álbum draw: " .. tostring(e)) end
        if app.modal then local okM, e2 = xpcall(app.modal.draw, debug.traceback, app); if not okM then check(false, "álbum modal: " .. tostring(e2)) end end
    end
    local tx = texts()
    for _, nm in ipairs({"Eclipse", "Aurora", "Foil", "Legendario", "Raro", "Común"}) do check(tx:find(nm, 1, true), "álbum enseña «" .. nm .. "»") end
    shot("foil-album")
    -- tocar la Aurora: es la que se ve en todas partes
    check(V.foilStyle("s1_7") == "eclipse", "antes se ve el Eclipse (el más raro)")
    local hit
    for _, h in ipairs(app.hits) do
        if h.x and h.x < 640 and h.x + h.w > 500 and h.y < 232 and h.y + h.h > 232 then hit = h end
    end
    -- la tercera carta (Aurora) está a la derecha del centro: se busca la zona clicable bajo su centro
    local CW, GAP, n = 250, 36, #vers
    local fit = math.min(1, (1280 - 80) / (n * (CW + GAP)))
    local ax = 640 + ((3 - 1) - (n - 1) / 2) * (CW + GAP) * fit
    local found
    for i = #app.hits, 1, -1 do local h = app.hits[i]; if ax >= h.x and ax <= h.x + h.w and 232 >= h.y and 232 <= h.y + h.h then found = h; break end end
    check(found ~= nil, "zona clicable sobre la Aurora")
    if found then found.fn() end
    check(app.data.foilShow and app.data.foilShow.s1_7 == "aurora" and V.foilStyle("s1_7") == "aurora", "elegir el foil que se ve")
    app.modal = nil
    -- rejilla de la colección: SIN etiqueta del estilo encima de la carta (decisión de la usuaria; se ve en la vista grande)
    AL.enter(app, {mode = "cards"}); AL.suit = 1
    for _ = 1, 3 do app.t = app.t + 1/30; REC.reset(); app.hits = {}; pcall(AL.draw, app) end
    check(not texts():find("Aurora", 1, true), "la rejilla del álbum no pone el estilo encima de la carta foil")
    shot("foil-album-rejilla")
end

-- 6b) álbum en Vesperal Online: la vista grande y el hover pasan por el foil (FX.card), plano e inclinado, también en móvil -----------
do
    local AL = require("scenes.album")
    local oldMode = app.mode
    app.mode = "online"
    app.data.collection = {s1_7 = 5}; app.data.foils = {s1_7 = 4}; app.data.fullarts = {s1_7 = 0}
    app.data.foilStyles = {s1_7 = {"foil", "aurora", "eclipse", "aurora"}}; app.data.foilShow = nil
    V.profile = app.data
    local realCard, calls = FX.card, {}
    FX.card = function(o) calls[#calls + 1] = {foil = o.foil, top = o.top, prio = o.prio, style = o.foilStyle}; return realCard(o) end
    local function frames(n) for _ = 1, n do
        app.t = app.t + 1/30; CLOCK = app.t; REC.reset(); app.hits = {}
        if FX.beginFrame then FX.beginFrame() end
        pcall(AL.draw, app); if app.modal then pcall(app.modal.draw, app) end
    end end
    local function nfoil(top) local n = 0; for _, c in ipairs(calls) do if c.foil and (not top or c.top) then n = n + 1 end end return n end
    app.modal = nil
    AL.enter(app, {mode = "mazo"})
    local mx0, my0 = app.mx, app.my
    app.mx, app.my = 5, 5; V.mx, V.my = 5, 5          -- raton lejos de las cartas: planas
    AL.openCardView(app, "s1_7", 300, 300, 104)
    calls = {}; frames(12)
    check(nfoil(true) >= 3, "online: la vista grande del album pinta sus 3 cartas foil por FX.card, sin inclinar y con top (" .. nfoil(true) .. ")")
    -- inclinada: raton sobre la carta del centro del modal
    calls = {}
    app.mx, app.my = 640, 232; V.mx, V.my = 640, 232
    frames(14)
    check(nfoil(true) >= 3, "online: la vista grande con una carta inclinada sigue pasando por el foil (" .. nfoil(true) .. ")")
    app.modal = nil
    -- hover en grande (U.preview, p. ej. al pasar el raton): foil y top
    calls = {}
    for _ = 1, 8 do
        app.t = app.t + 1/30; REC.reset(); if FX.beginFrame then FX.beginFrame() end
        V.mx, V.my = 200, 200
        pcall(V.card, "s1_7", false, 200, 200, 200, {foil = true, foilStyle = "aurora", hover = true, hkey = "t6b"})
    end
    check(nfoil(true) >= 1, "online: carta foil con hover/inclinacion pasa por FX.card con top")
    FX.card = realCard
    -- movil: la rejilla del album llena de foils (todas prio) ya gasto el tope duro; la carta ampliada conserva el foil
    local src = io.open("../../game/ui/cardfx.lua"); local code = src:read("*a"); src:close()
    check(code:find("used >= MOB_HARD and not o.top", 1, true), "movil: el tope duro de efectos no se aplica a las cartas top (vista grande / hover)")
    check(code:find("used >= FX.MAX and not o.prio and not o.top", 1, true), "tope FX.MAX tampoco para top")
    local oldOS = love.system.getOS
    love.system.getOS = function() return "Android" end
    local sv = package.loaded["ui.cardfx"]; package.loaded["ui.cardfx"] = nil
    local okM, FXm = pcall(require, "ui.cardfx")
    love.system.getOS = oldOS
    if okM and FXm and FXm.card then
        FXm.beginFrame()
        local function try(extra) local o = {kind = "face", W = V.CW, H = V.CH, fn = function() end, foil = true, foilStyle = "gold", id = "s1_7",
            x = 640, y = 360, w = 200, mx = 5, my = 5, prio = true}; for k, v in pairs(extra or {}) do o[k] = v end; return FXm.card(o) end
        for _ = 1, 20 do try() end
        check(try() == false, "movil: pasado el tope duro una carta prio normal pierde el efecto (comportamiento previsto)")
        check(try({top = true}) == true, "movil: la carta top (vista grande del album) conserva el foil pasado el tope duro")
    else check(false, "no se pudo recargar ui.cardfx en modo movil: " .. tostring(FXm)) end
    package.loaded["ui.cardfx"] = sv
    app.mode = oldMode; app.mx, app.my = mx0, my0; V.mx, V.my = mx0, my0
end

-- 8) los acabados de las cartas llegan al otro lado (0049: spec.cos -> view.players[..].cos / view.cos) ---------------------------
do
    package.path = package.path .. ";" .. SRV .. "/supabase/functions/_shared/lua/?.lua"
    local J = require("json")
    local COS = {s4_6 = {foil = "eclipse", full = true}, s1_7 = {foil = "gold"}, zz_nope = {foil = "eclipse"},
        s1_1 = {foil = "hacker"}, s1_2 = "x"}
    local function spec(uid, seat, deck, cos)
        return {user_id = uid, seat = seat, team = 1, deck = deck, poker = "clasica", mazo = K.deckById[deck].cards, cos = cos}
    end
    local function okCos(c, who)
        check(type(c) == "table", who .. ": llega cos")
        if type(c) ~= "table" then return end
        check(c.s4_6 and c.s4_6.foil == "eclipse" and c.s4_6.full == true, who .. ": foil Eclipse + full art de s4_6")
        check(c.s1_7 and c.s1_7.foil == "gold" and not c.s1_7.full, who .. ": foil de oro de s1_7")
        check(c.zz_nope == nil, who .. ": una carta que no existe se descarta")
        check(c.s1_1 == nil and c.s1_2 == nil, who .. ": un estilo que no es de la lista (o basura) se descarta")
    end
    -- duelo (también clasificatoria, rápida, relevos y torneos: usan el mismo motor): cada uno ve los acabados del otro
    local H = require("headless")
    local r = J.decode(H.new_match(J.encode({specs = {spec("u-a", 1, "starter", COS), spec("u-b", 2, "ember", nil)}, rules = {best_of = 1}, seed = 5})))
    check(r.ok, "duelo creado")
    if r.ok then
        for _, u in ipairs({"p", "e"}) do
            local v = r.view[u]
            okCos(v.players.p.cos, "duelo, vista de " .. u .. " (acabados de A)")
            check(v.players.e.cos == nil, "duelo: quien no tiene acabados no manda cos")
        end
        local v2 = J.decode(H.view(J.encode(r.state), "u-b")).view
        okCos(v2.players.p.cos, "duelo H.view del rival")
    end
    -- servidor viejo (spec sin cos): la vista no trae cos y el cliente no inventa nada
    local r0 = J.decode(H.new_match(J.encode({specs = {spec("u-a", 1, "starter", nil), spec("u-b", 2, "ember", nil)}, rules = {best_of = 1}, seed = 5})))
    check(r0.ok and r0.view.e.players.p.cos == nil, "sin cos en la spec, la vista no trae cos")
    -- todos contra todos
    local HF = require("ffa_headless")
    local rf = J.decode(HF.new_match(J.encode({specs = {spec("u-a", 1, "starter", COS), spec("u-b", 2, "ember", nil), spec("u-c", 3, "tide", nil)}, rules = {}})))
    check(rf.ok, "ffa creada: " .. tostring(rf.error))
    if rf.ok then
        local vb = J.decode(HF.view(J.encode(rf.state), "u-b")).view
        okCos(vb.players[1].cos, "ffa, vista del jugador 2 (acabados del 1)")
        check(vb.players[2].cos == nil, "ffa: sin cos propio")
    end
    -- cooperativo: los compañeros ven los acabados de cada uno
    local HC = require("coop_headless")
    local rc = J.decode(HC.new_match(J.encode({specs = {spec("u-a", 1, "starter", COS), spec("u-b", 2, "ember", nil)}, rules = {acts = 1}, seed = 9})))
    check(rc.ok, "coop creada: " .. tostring(rc.error))
    if rc.ok then
        local vb = J.decode(HC.view(J.encode(rc.state), "u-b")).view
        okCos(vb.cos and vb.cos["u-a"], "coop, vista del compañero")
        check(vb.cos and vb.cos["u-b"] == nil, "coop: sin cos propio")
    end
    -- el cliente: lo del rival se dibuja con SU foil y nunca con el del perfil local
    app.data.foils, app.data.fullarts = {s1_1 = 2}, {}
    V.profile = app.data
    local lf = V.variant("s1_1")
    check(lf == true, "perfil local: s1_1 con foil")
    local f1, u1, st1 = V.variant("s1_1", {})
    check(f1 == false and u1 == false and st1 == nil, "con los acabados de otro, el foil local no cuenta")
    local f2, u2, st2 = V.variant("s4_6", {s4_6 = {foil = "eclipse", full = true}})
    check(f2 == true and u2 == true and st2 == "eclipse", "con los acabados de otro se ve su foil Eclipse y su full art")
    local ok1, e1 = pcall(V.card, "s4_6", false, 300, 300, 200, {cos = {s4_6 = {foil = "eclipse", full = true}}, prio = true})
    check(ok1, "V.card con cos del rival: " .. tostring(e1))
    local ok2, e2 = pcall(V.unitCard, {id = "s4_6", up = false, hp = 6, max = 6, atk = 6, uid = 1, kw = {}}, 6, 400, 300, 100, {cos = {s4_6 = {foil = "gold"}}, board = true})
    check(ok2, "V.unitCard con cos del rival: " .. tostring(e2))
    -- una carta del rival (cos = {} si no se sabe) nunca consulta el perfil local: V.variant siempre recibe la tabla
    local realVariant, seen = V.variant, {}
    V.variant = function(id, cos) seen[#seen + 1] = type(cos); return realVariant(id, cos) end
    pcall(V.card, "s1_1", false, 300, 300, 200, {cos = {}, prio = true})
    pcall(V.unitCard, {id = "s1_1", up = false, hp = 3, max = 3, atk = 2, uid = 2, kw = {}}, 2, 400, 300, 100, {cos = {}, board = true})
    V.variant = realVariant
    local allTbl = #seen > 0
    for _, t in ipairs(seen) do if t ~= "table" then allTbl = false end end
    check(allTbl, "carta del rival dibujada en tu pantalla: V.variant recibe sus cos y nunca cae a tu coleccion (" .. table.concat(seen, ",") .. ")")
    local f3 = V.variant("s1_1", {})
    check(f3 == false, "carta del rival con cos vacio: sin tus foils aunque tengas s1_1 foil")
    -- escenas: el rival se pide siempre con cos (combate: tambien contra la IA)
    local function src(path) local fh = io.open("../../game/" .. path, "r"); local t = fh and fh:read("*a") or ""; if fh then fh:close() end return t end
    local cs = src("scenes/combat.lua")
    check(cs:find('if side == "e" then return D and D.foe and D.foe.cos or {} end', 1, true), "combate: cosOfSide('e') = cos del rival o {} (tambien contra la IA)")
    check(cs:find("cos=cosOfSide(gh.side)", 1, true) and cs:find('cos=cosOfSide("e")', 1, true), "combate: fantasmas y cartas devueltas del rival con cos")
    check(src("online/relay_overview.lua"):find("{alpha = a, cos = cos}", 1, true), "relevo (resumen): unidades de otras mesas con cos")
    check(src("online/scenes/ffa.lua"):find("cos = cosOf(gh.owner)", 1, true), "ffa: fantasmas con los cos de su dueno")
end

-- 7) inglés ----------------------------------------------------------------------------------------------------------------
pcall(Lang.set, "en")
for _, s in ipairs(FSt.LIST) do
    if s.name ~= "Foil" and s.name ~= "Aurora" and s.name ~= "Eclipse" then check(Lang.tr(s.name) ~= s.name, "inglés: " .. s.name) end
    check(Lang.tr(s.text) ~= s.text, "inglés: " .. s.text)
end
for _, t in ipairs(FSt.TIERS) do check(Lang.tr(t.name) ~= t.name, "inglés: " .. t.name) end
check(Lang.tr("Foil · Pan de oro") == "Foil · Gold Leaf", "inglés por trozos: " .. Lang.tr("Foil · Pan de oro"))
pcall(Lang.set, "es")

print(string.format("foil por carta: errores=%d", #errors))
print(#errors == 0 and "FOIL POR CARTA OK" or "FOIL POR CARTA FALLA")
os.exit(#errors == 0 and 0 or 1)
