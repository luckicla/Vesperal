-- Vesperal: roguelike de cartas de fantasía con póker de apoyo.
-- Autoactualización: si en la carpeta de guardado hay una versión más nueva
-- descargada de GitHub (update/Vesperal.love), se monta por delante del juego
-- instalado y se ejecuta su main.lua en lugar de este.
if not _VESPERAL_BOOT then
    _VESPERAL_BOOT = true
    local fs = love.filesystem
    local UPD = "update/Vesperal.love"
    local function ver(txt) return txt and txt:match('"([%d%.]+)"') end
    local function newerV(a, b)
        local pa, pb = {}, {}
        for n in tostring(a):gmatch("%d+") do pa[#pa + 1] = tonumber(n) end
        for n in tostring(b):gmatch("%d+") do pb[#pb + 1] = tonumber(n) end
        for i = 1, math.max(#pa, #pb) do
            local x, y = pa[i] or 0, pb[i] or 0
            if x ~= y then return x > y end
        end
        return false
    end
    -- La compilación de Vesperal Online (build_mode.lua = "online") no usa este mecanismo: la actualiza el launcher, y el
    -- update/Vesperal.love que haya en la carpeta de guardado (compartida) es del juego normal.
    local bm = fs.getInfo("build_mode.lua") and fs.read("build_mode.lua") or ""
    if fs.getInfo(UPD) and not bm:find('"online"', 1, true) then
        local base = ver(fs.read("version.lua"))
        -- una descarga a medias o rota no se usa: tiene que traer los archivos principales del juego
        local function complete()
            for _, f in ipairs({"main.lua", "version.lua", "ui/theme.lua", "ui/common.lua", "ui/cardview.lua", "ui/deckview.lua",
                    "scenes/combat.lua", "scenes/menu.lua", "logic/fight.lua", "data/cards.lua"}) do
                if not fs.getInfo(f) then return false end
            end
            return true
        end
        if pcall(fs.mount, UPD, "", false) and fs.getInfo("main.lua") then
            local upd = ver(fs.read("version.lua"))
            if base and upd and newerV(upd, base) and not complete() then
                pcall(fs.unmount, UPD); pcall(fs.remove, UPD); upd = nil   -- incompleta: se borra y se usa el juego instalado
            end
            if base and upd and newerV(upd, base) then
                local chunk = fs.load("main.lua")
                if chunk then
                    _G.VESPERAL_UPDATED = upd
                    return chunk()
                end
            end
            pcall(fs.unmount, UPD)
        end
        -- la descarga es igual o más vieja que lo instalado: ya no sirve
        if base then pcall(fs.remove, UPD) end
    end
end
-- En la versión .exe, permite poner imágenes y fuentes en carpetas junto al ejecutable.
if love.filesystem.isFused and love.filesystem.isFused() then
    pcall(love.filesystem.mount, love.filesystem.getSourceBaseDirectory(), "")
end
local T = require("ui.theme")
local V = require("ui.cardview")
local S = require("save")
local A = require("audio")
local Gd = require("ui.guide")
local Tutor = require("ui.tutor")
local Seal = require("ui.sello")
local RF = require("ui.runfx")
local Cur = require("ui.cursor")
local Grab = require("ui.grab")   -- agarrar y mover los botones y el logotipo del menú   -- cursor del ratón (23 manos; ui/cursor.lua)
local g = love.graphics

-- Modo de la aplicación (appmode.lua): «online» si el launcher abre Vesperal Online (VESPERAL_START=online); si no, «offline».
-- Son dos juegos con el mismo ejecutable que solo comparten los datos personales.
local Mode = require("appmode")
local VW = require("ui.ventana")
local app = {t=0, dt=0, mx=0, my=0, hits={}, scene=nil, sceneName=nil, data=nil, fade=0, mode=Mode.detect()}
_G.VESPERAL = app

-- escenas que son una mesa de combate (las demás pueden decirlo con S.isBattle(app))
local BATTLE_SCENES = {combat = true, match_duel = true, duel = true, ffa = true}
local sceneNames = {"menu","bazaar","album","newrun","map","combat","reward","shop","rest","event","summary","options","help","cashout","mods","stats"}
local scenes = {}

function app:save()
    local ok = S.write(self.data)
    if not ok then self:notify("No se pudo guardar la partida.") end
    return ok
end

-- Confirmación de compra: «¿Comprar X por N oro?». Al aceptar ejecuta fn y
-- vuelve a la ventana que hubiera abierta antes (si la había).
function app:confirmBuy(what, cost, fn)
    local prev = self.modal
    local function close() self.modal = prev end
    self:play("tap")
    self.modal = {
        outside = close,
        draw = function()
            VW.dim(self, .7)
            local w = 460
            local q = "¿Comprar " .. what .. "?"
            local nb, lb = T.lines(q, "display", 24, w - 60)
            local h = 32 + nb * lb + 14 + 26 + 30 + 48 + 26
            local x0, y0 = T.W / 2 - w / 2, math.floor(T.H / 2 - h / 2)
            VW.begin(self, x0, y0, w, h)
            T.text(q, x0 + 30, y0 + 28, "display", 24, T.gold, w - 60, "center")
            local cy = y0 + 28 + nb * lb + 14
            local cw = T.width(cost, "bold", 20) + 30
            T.icon(cost:find("fichas") and "chip" or "coin", T.W / 2 - cw / 2 + 9, cy + 13, 10, T.gold)
            T.text(cost, T.W / 2 - cw / 2 + 26, cy, "bold", 20, T.gold)
            local by = cy + 26 + 30
            VW.button(self, "cb_no", "Cancelar", T.W / 2 - 200, by, 190, 48, close, {style="ghost", size=16})
            VW.button(self, "cb_yes", "Comprar", T.W / 2 + 10, by, 190, 48, function() close(); fn() end, {style="gold", size=17})
            VW.finish(self)
        end,
    }
end

function app:notify(text, color)
    self.notice = {text=text, t=self.t, color=color}
end

function app:play(name, pitch)
    local o = self.data.options
    A.play(name, o.effects * (o.master or 100) / 100, pitch)
end

-- Una escena que no existe en este modo (el menú normal en Vesperal Online, cualquier pantalla online en Vesperal)
-- lleva a la pantalla de inicio del juego en lugar de fallar.
local function route(name)
    if scenes[name] then return name end
    return Mode.home(app.mode)
end

-- Cambia de escena con fundido.
function app:go(name, args)
    name = route(name)
    if self.trans then
        if not self.trans.switched then self.trans.to, self.trans.args = name, args
        else self.pendingGo = {name, args} end
        return
    end
    if not self.scene then
        self:switch(name, args)
        return
    end
    -- dentro de las pantallas del menú: carga con el sello (ui/sello.lua); en el resto, el fundido de siempre
    if Seal.wantsSeal(self, self.sceneName, name) then
        self.trans = Seal.newTrans(self, name, args)
        return
    end
    self.trans = {to=name, args=args, t=0, switched=false}
end

function app:switch(name, args)
    name = route(name)
    local prev = self.sceneName
    self.sceneName = name
    self.scene = scenes[name]
    self.hits = {}
    self.tip = nil
    self.modal = nil
    self.guide = nil
    if self.scene.enter then self.scene.enter(self, args) end
    RF.onSwitch(self, prev, name, args)   -- VS antes del combate y apertura del mapa (ui/runfx.lua)
end

-- Ventana virtual 1280x720 escalada.
local function viewport()
    local w, h = g.getDimensions()
    local s = math.min(w / T.W, h / T.H)
    return s, (w - T.W * s) / 2, (h - T.H * s) / 2
end
local function toVirtual(x, y)
    local s, ox, oy = viewport()
    return (x - ox) / s, (y - oy) / s
end
app.toVirtual = toVirtual

-- Móvil (Android/iOS): pantalla completa apaisada, toques más generosos,
-- mantener pulsado = clic derecho (cancelar), botón Atrás = Escape.
app.mobile = love.system.getOS() == "Android" or love.system.getOS() == "iOS"

-- Diagnóstico SOLO en móvil: si el fondo animado o la música fallan al cargar, el error se ve en pequeño
-- abajo a la izquierda (en el móvil no hay consola). En PC no se guarda ni se dibuja nada.
function app:diagAdd(msg)
    if not self.mobile then return end
    self.diag = self.diag or {}
    if #self.diag < 6 then self.diag[#self.diag + 1] = tostring(msg):sub(1, 160) end
end

function app:applyWindow()
    local o = self.data.options
    if self.mobile then
        love.window.setMode(0, 0, {fullscreen=true, resizable=false, vsync=1, highdpi=true})
        pcall(love.window.setDisplaySleepEnabled, false)
        o.fullscreen = true
        return
    end
    -- compatibilidad con partidas guardadas antiguas
    if not o.display then o.display = o.fullscreen and "Pantalla completa" or "Ventana" end
    local vs = o.vsync and 1 or 0
    if o.display == "Pantalla completa" then
        love.window.setMode(0, 0, {fullscreen=true, fullscreentype="exclusive", vsync=vs})
    elseif o.display == "Sin bordes" then
        -- ventana sin marco del tamaño exacto del monitor
        local _, _, flags = love.window.getMode()
        local dw, dh = love.window.getDesktopDimensions(flags and flags.display or 1)
        love.window.setMode(dw, dh, {fullscreen=false, borderless=true, resizable=false, vsync=vs, display=flags and flags.display or 1})
        pcall(love.window.setPosition, 0, 0, flags and flags.display or 1)
    else
        local w, h = (o.window or "1280 × 720"):match("^(%d+) × (%d+)$")
        love.window.setMode(tonumber(w) or 1280, tonumber(h) or 720,
            {fullscreen=false, borderless=false, resizable=true, minwidth=960, minheight=540, vsync=vs})
    end
    o.fullscreen = o.display ~= "Ventana"
    if self.applyBranding then self:applyBranding() end
end

-- Título e icono de la ventana. Vesperal Online es otro juego: «Vesperal Online» y su icono (art/vesperal-online-icon.png).
-- Se vuelve a aplicar tras cada setMode (applyWindow), por si el sistema restablece la ventana.
function app:applyBranding()
    if self.mobile then return end
    if self.mode ~= "online" then return end
    pcall(love.window.setTitle, "Vesperial Online")
    if love.filesystem.getInfo("art/vesperal-online-icon.png") then
        if not self.onlineIcon then
            local ok, img = pcall(love.image.newImageData, "art/vesperal-online-icon.png")
            if ok and img then self.onlineIcon = img end
        end
        if self.onlineIcon then pcall(love.window.setIcon, self.onlineIcon) end
    end
end

-- Carga del juego (antes todo en love.load: en Mac la ventana se quedaba negra). Ahora corre dentro de una corrutina que
-- love.update reanuda con un presupuesto de tiempo por frame, mientras love.draw pinta la barra de progreso (drawLoading).
-- tick(f, a, b): f = avance 0..1 del tramo [a, b] de la barra; cede el control si se agotó el presupuesto del frame.
local function bootAll(tick)
    local function span(a, b) return function(f) tick(a + (b - a) * f) end end
    love.math.setRandomSeed(os.time(), math.floor((love.timer.getTime() % 1) * 1e6))
    T.load()
    tick(.02)
    app.data = S.load()
    S.stats(app.data)   -- estadísticas del perfil (valores por defecto en perfiles viejos)
    -- reset del oro a 225, una sola vez por perfil (con sesión, el oro lo vuelve a poner el servidor, que ya lo tiene a 225)
    if require("ui.oro").reset225(app.data) then pcall(S.write, app.data) end
    app.data.options.language = app.data.options.language or "en"
    app.data.options.master = app.data.options.master or 100
    require("idioma").set(app.data.options.language)
    tick(.05)
    -- mods: escanea mods/, registra los activados y limpia la partida guardada (todo con pcall)
    pcall(function() require("mods").load(app) end)
    tick(.08)
    app.data.foils = app.data.foils or {}
    app.data.fullarts = app.data.fullarts or {}
    -- cada copia foil tiene su estilo (data/foilstyles.lua): a las de perfiles de antes se les sortea uno
    pcall(function() require("data.foilstyles").reconcile(app.data) end)
    -- Hurto del alma viene de serie en versión full art
    if not app.data.fullarts.s4_23 then app.data.fullarts.s4_23 = 1 end
    -- Ecos del Abismo: un par de cartas desbloqueadas para que se vea la colección
    if not app.data.abismoInicial then
        app.data.abismoInicial = true
        for _, id in ipairs({"s1_31", "s4_32"}) do
            app.data.collection[id] = math.max(1, app.data.collection[id] or 0)
        end
    end
    -- tu mazo de 17 cartas (y el regalo inicial de 26 cartas la primera vez)
    require("logic.mazo").ensure(app.data)
    -- los mazos de fantasía ya no se compran: todos disponibles desde el principio
    for _, d in ipairs(require("data.content").decks) do app.data.decks[d.id] = true end
    require("ui.cardview").profile = app.data
    tick(.1)
    app:applyWindow()
    tick(.14)
    local okIcon, iconImg = pcall(love.image.newImageData, "art/ui/icono.png")
    if okIcon and iconImg then pcall(love.window.setIcon, iconImg) end
    local icon = love.image.newImageData(32, 32)
    icon:mapPixel(function(x, y)
        local dx, dy = x - 15.5, y - 15.5
        local ring = dx*dx + dy*dy
        if ring > 230 then return 0, 0, 0, 0 end
        if ring > 195 then return .96, .70, .44, 1 end
        if ((x-13)^2 + (y-16)^2 < 82 and (x-17)^2 + (y-13)^2 > 61) then return .98, .77, .48, 1 end
        return .12, .07, .19, 1
    end)
    if not okIcon then pcall(love.window.setIcon, icon) end
    local logoPath = love.filesystem.getInfo("art/ui/logo.png") and "art/ui/logo.png" or "art/vesper.png"
    if love.filesystem.getInfo(logoPath) then
        -- el logotipo, algo más pixelado (bloques de ~2,5 px en pantalla)
        app.logo = T.pixelated(logoPath, 7) or g.newImage(logoPath)
    end
    tick(.18)
    A.load(span(.18, .62))
    if app.mobile then
        local n = 0
        for _ in pairs(A.tracks or {}) do n = n + 1 end
        if n == 0 then app:diagAdd("Música: no se cargó ninguna pista") end
    end
    -- Escenas según el modo. Vesperal (offline): las del juego normal y NINGUNA del online. Vesperal Online: las del online
    -- y las pantallas de datos personales que necesita (álbum y mazo, bazar, opciones, ayuda, mods), sin menú normal ni
    -- expediciones.
    local function loadScenes()
        for i, n in ipairs(sceneNames) do
            if not scenes[n] and not (app.mode == "online" and Mode.EXPEDITION[n]) then scenes[n] = require("scenes." .. n) end
            tick(.62 + .22 * i / #sceneNames)
        end
    end
    loadScenes()
    -- Vesperal Online (game/online/): con pcall. Sin servidor configurado ni sesión no hace nada y el juego queda igual que siempre.
    local okOn, On = pcall(require, "online")
    if app.mode == "online" then
        if okOn then pcall(On.registerScenes, scenes) end
        if not (okOn and scenes.menu and scenes.login) then
            -- no se pudo cargar la capa online: se abre el juego normal en lugar de quedarse sin pantalla
            app.mode = "offline"
            app.version = Mode.version("offline")
            loadScenes()
        end
    end
    tick(.88)
    if okOn then pcall(On.boot, app) end
    app:applyBranding()
    tick(.92)
    pcall(Seal.preload, span(.92, 1))
    local startName, startArgs
    if app.mode == "online" then
        -- el launcher abre la ficha de Vesperal Online: menú online (o inicio de sesión online)
        local okS, n, a = pcall(On.requestedStart, scenes)
        if okS and n and scenes[n] then startName, startArgs = n, a end
        if not startName then startName = "menu" end
    end
    app.startName, app.startArgs = startName, startArgs
    tick(1)
end

-- Último paso (hilo principal): empieza el menú y, con él, la intro. La intro cuenta desde aquí, no desde el arranque.
local function finishLoad()
    app.loading = nil
    app.introPending = true   -- intro del sello en la primera visita al menú de esta ejecución (scenes/menu.lua)
    Seal.markVisited(app.startName or "menu")
    app:switch(app.startName or "menu", app.startArgs)
    -- las actualizaciones ya no se buscan desde el juego: las hace el launcher
end

-- LÖVE llama a love.load antes del primer frame: aquí solo se prepara la corrutina; el trabajo va en love.update.
-- Las pruebas (_G.VESPERAL_SYNC_LOAD) cargan todo de golpe, como siempre.
function love.load()
    if rawget(_G, "VESPERAL_SYNC_LOAD") then
        bootAll(function() end)
        finishLoad()
        return
    end
    local budget = .012
    local t0
    local function tick(f)
        app.loadProg = f
        if love.timer.getTime() - t0 >= budget then coroutine.yield() end
    end
    app.loading = {co = coroutine.create(function() bootAll(tick) end), shown = 0, draws = 0, idle = 0}
    app.loadResume = function()
        t0 = love.timer.getTime()
        local ok, err = coroutine.resume(app.loading.co)
        if not ok then error(err, 0) end
        return coroutine.status(app.loading.co) == "dead"
    end
end

-- Pantalla de carga (como la de Balatro): fondo oscuro y una barra fina de oro con "Cargando… NN %".
local function drawLoading()
    local L = app.loading
    L.draws = L.draws + 1
    local s, ox, oy = viewport()
    local ww, wh = g.getDimensions()
    T.screenScale = s
    T.X0, T.Y0, T.X1, T.Y1 = -ox / s, -oy / s, (ww - ox) / s, (wh - oy) / s
    g.clear(.02, .014, .03)
    g.push()
    g.translate(ox, oy)
    g.scale(s)
    local bw, bh = 340, 7
    local x, y = T.W / 2 - bw / 2, T.H / 2 - bh / 2
    g.setColor(.11, .085, .16)
    g.rectangle("fill", x, y, bw, bh, bh / 2, bh / 2)
    local fw = math.max(bh, bw * math.min(1, L.shown))
    if L.shown > .005 then
        g.setColor(.83, .67, .31)
        g.rectangle("fill", x, y, fw, bh, bh / 2, bh / 2)
        g.setColor(.94, .78, .40, .35)
        g.rectangle("fill", x + 2, y + 1, math.max(0, fw - 4), 2, 1, 1)
    end
    local ow = T.waveAmp; T.waveAmp = 0
    pcall(T.text, "Cargando…  " .. math.floor(math.min(1, L.shown) * 100 + .5) .. " %", 0, y + 26, "ui", 15, {.62, .56, .70}, T.W, "center")
    T.waveAmp = ow
    g.pop()
    Cur.update(app)   -- mientras carga: la mano «esperar»
end

function love.update(dt)
    local L = app.loading
    if L then
        -- el primer frame se dibuja antes de empezar a cargar (la ventana nunca sale en negro)
        dt = math.min(dt, 1 / 30)
        if L.draws >= 1 then
            if not L.done then L.done = app.loadResume() end
            L.shown = L.shown + ((L.done and 1 or (app.loadProg or 0)) - L.shown) * math.min(1, dt * 9)
            if L.done and L.shown > .985 then finishLoad() end
        end
        return
    end
    if app.mobile then app.updateHold(); app.updateTouch(dt) end
    if app.audioRetry and love.timer.getTime() > app.audioRetry then app.audioRetry = nil; A.resume() end
    if app.updThread then app:pollUpdates() end
    if app.dlThread then app:pollDownload() end
    if app.onlineUpdate then pcall(app.onlineUpdate, dt) end   -- red, sesión, sincronización y presencia
    -- respuesta del selector de imagen de perfil (hilo aparte)
    if app.pickThread and love.thread then
        local r = love.thread.getChannel("vesperal_pick"):pop()
        if r then app.pickThread = nil; app:loadProfileFromPath(r) end
    end
    -- modo depuración: oro infinito (ui/oro.lua). El oro interno se mantiene alto para que comprar no lo gaste y todas las
    -- pantallas enseñan «∞». El de verdad se guarda en app.data.oroAntes y, con sesión, en el servidor (online/debug_gold.lua,
    -- migración 0054), y al desactivarlo se vuelve exactamente a ese oro.
    if app.data and app.data.debug then app.data.oro = require("ui.oro").FORCED end
    if app.data and app.mx then T.relicMotion = app.data.options.motion; T.relicMx, T.relicMy = app.mx, app.my end
    if app.data and app.mx then V.mx, V.my = app.mx, app.my; V.eyeFollow = app.data.options.eyeFollow ~= false
        local o = app.data.options
        V.profileStyle.shape, V.profileStyle.color, V.profileStyle.top = o.pfShape or "Cuadrado", o.pfColor or 1, o.pfTop or "Ojo"
    end
    if app.data and app.data.stats and type(app.data.stats.time) == "number" then
        app.data.stats.time = app.data.stats.time + math.min(dt, 1)   -- estadísticas: tiempo jugado (s)
    end
    dt = math.min(dt, 1/20)
    app.dt = dt
    app.t = app.t + dt
    app.mx, app.my = toVirtual(love.mouse.getPosition())
    if app.mobile and not app.tid and not love.mouse.isDown(1) then app.mx, app.my = -9999, -9999 end   -- sin hover pegado tras soltar
    local sn = app.sceneName
    local run = app.data and app.data.run
    local music, muffle = "menu", false
    -- Opciones > Sonido: «Tranquila» (de serie) = combate tranquilo y fuera más intensa; «Intensa» al revés
    local calmFight = (app.data and (app.data.options.battleMusic or "Tranquila") or "Tranquila") == "Tranquila"
    local OUT, FIGHT = calmFight and "run_verse" or "run_piano", calmFight and "run_piano" or "run_verse"
    if sn == "menu" or sn == "help" then music = "menu"
    elseif sn == "album" or sn == "options" or sn == "stats" then music = "menu2"
    elseif sn == "bazaar" then music = "bazar"
    elseif sn == "newrun" then music = OUT                  -- preparar la expedición (antes sonaba en el mapa)
    elseif sn == "map" or sn == "reward" then music = "run_intro"   -- mapa: la que antes sonaba al preparar la expedición
    elseif sn == "shop" then music = "run_intro"
    elseif sn == "rest" then music = "run_breakdown"          -- descanso: la versión más tranquila
    elseif sn == "event" then music, muffle = OUT, true
    elseif sn == "cashout" then music, muffle = OUT, true
    elseif sn == "summary" then music = (run and run.result == "lose") and "derrota" or OUT
    elseif sn == "combat" then
        local kind = run and run.fightKind
        music = kind == "boss" and "run_neuro" or kind == "elite" and "run_intro" or FIGHT
        -- el jefe final usa la misma música que los demás jefes
        -- jefes de mods con «music» (boss o final): su pista, si existe en el juego
        local fid = run and run.fight and run.fight.enemyId
        local en = fid and require("data.content").enemyById[fid]
        if en and en.mod and en.music then music = en.music end
        -- ganado: tras «Victoria» y su onda, directo a la pista de la siguiente zona (mapa/botín), con el fundido de siempre
        local okV, cmb = pcall(require, "scenes.combat")
        local cv = okV and cmb._view and cmb._view()
        if run and run.fight and run.fight.outcome == "win" and cv and cv.outcomeAt and app.t - cv.outcomeAt > 1.4 then
            music, muffle = OUT, false
        end
    elseif sn and not ({menu=1, help=1, album=1, options=1, stats=1})[sn] then
        -- escenas de Vesperal Online (duelo, relevos, todos contra todos, cooperativo, sala, Tienda...): online/music.lua
        local okM, OM = pcall(require, "online.music")
        if okM then
            local okP, m, mf = pcall(OM.pick, app, sn, OUT, FIGHT)
            if okP and m then music, muffle = m, mf or false end
        end
    end
    -- música oscura: al perder, en los eventos más siniestros y con poca vida (salvo jefes)
    if run then
        local f = run.fight
        local lose = sn == "combat" and f and f.outcome == "lose"
        local dark = sn == "event" and (run.event == "croupier" or run.event == "altar")
        local dying = sn == "combat" and run.fightKind ~= "boss" and f and not f.outcome and f.p
            and f.p.hp > 0 and f.p.hp <= math.max(6, f.p.max * .2)
        if lose or dark or dying then music, muffle = "derrota", false end
    end
    -- derrota o rendición (cualquier modo): la música de muerte hasta volver al menú
    if app.defeatAt then
        if sn == "menu" or sn == "online_menu" or sn == "newrun" then app.defeatAt = nil
        else music, muffle = "derrota", false end
    end
    -- ventana del mazo: la misma música, apagada (como al pausar en Balatro)
    if app.modal and app.modal.music then muffle = true end
    -- abriendo sobres (tienda normal u online): la música se sigue oyendo, pero amortiguada
    if not muffle then
        local okB, BZ = pcall(require, "scenes.bazaar")
        if okB and BZ and BZ.open and (sn == "bazaar" or app.scene == BZ) then muffle = .4 end
    end
    -- la música del menú empieza DESPUÉS de la intro (o al saltarla): antes solo suenan los efectos del sello
    if not (Seal.intro or app.loading or (app.introPending and sn == "menu")) then
        A.update(music, app.data.options.music * (app.data.options.master or 100) / 100, dt, muffle)
    end
    Seal.update(app, dt)
    if app.trans then
        local tr = app.trans
        local finished
        if tr.kind == "seal" then
            finished = Seal.updateTrans(app, tr, dt)
        else
            tr.t = tr.t + dt
            if not tr.switched and tr.t >= .2 then
                tr.switched = true
                app:switch(tr.to, tr.args)
            end
            finished = tr.t >= .45
        end
        if finished then
            app.trans = nil
            if app.pendingGo then
                local pg = app.pendingGo
                app.pendingGo = nil
                if pg[1] ~= app.sceneName then app:go(pg[1], pg[2]) end
            end
        end
    end
    RF.update(app, dt)
    pcall(Tutor.update, app, dt)   -- consejos de Jester (antes que la escena: apaga el viejo tutorial() del duelo)
    if app.scene and app.scene.update and not RF.blocksScene() then app.scene.update(app, dt) end
    Gd.update(app)
    Cur.maybeAsk(app)   -- primer arranque: Jester pregunta qué mano quieres
    pcall(Grab.update, app)   -- menú: pulsado -> cogido (al mantener o arrastrar)
end

-- Onda expansiva de ruido (victoria): la pantalla se pinta en un lienzo y se deforma.
local SHOCK_SRC = [[
extern vec2 center;
extern number prog;
extern number aspect;
extern number seed;
extern vec3 tint;      // color de la onda (victoria: sin tinte)
extern number tintAmt; // 0 = sin tinte
extern number inward;  // 0 = la onda se expande; 1 = se cierra hacia el centro (derrota)
float h(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233)) + seed) * 43758.5453); }
vec4 effect(vec4 col, Image tex, vec2 tc, vec2 sc) {
    vec2 d = tc - center; d.x *= aspect;
    float dist = max(length(d), 0.0001);
    float r = (inward > 0.5 ? 1.0 - prog : prog) * 1.7;
    float x = (dist - r) / 0.11;
    float band = exp(-x * x * 1.6);
    float fade = (1.0 - prog) * (1.0 - prog);
    vec2 dir = d / dist; dir.x /= aspect;
    float n = h(floor(tc * vec2(320.0, 180.0)) + floor(prog * 50.0));
    vec2 off = dir * 0.045 * band * fade * x + (n - 0.5) * 0.025 * band * fade;
    if (inward > 0.5) off = -off;
    vec4 c;
    c.r = Texel(tex, tc - off * 1.25).r;
    c.g = Texel(tex, tc - off).g;
    c.b = Texel(tex, tc - off * 0.75).b;
    c.a = 1.0;
    c.rgb += (n - 0.5) * 0.5 * band * fade;
    c.rgb = mix(c.rgb, vec3(dot(c.rgb, vec3(0.3, 0.55, 0.15))) * tint + tint * 0.08 * band, clamp(tintAmt * band * fade * 1.6, 0.0, 0.85));
    return c * col;
}
]]
local shockShader, shockCanvas
-- Lienzo «detrás»: si el fotograma anterior tuvo una ventana con interior translúcido (ui/ventana.lua), este fotograma se
-- dibuja en un lienzo para que la ventana pueda desenfocar lo que tiene literalmente detrás (no solo el fondo).
local behindCanvas
local function behindBegin()
    local Vn = package.loaded["ui.ventana"]
    if not (Vn and Vn.wantBehind and Vn.wantBehind()) then return false end
    local ww, wh = g.getDimensions()
    if not behindCanvas or behindCanvas:getWidth() ~= ww or behindCanvas:getHeight() ~= wh then
        local ok, cv = pcall(g.newCanvas, ww, wh)
        behindCanvas = ok and cv or false
    end
    if not behindCanvas then return false end
    g.setCanvas({behindCanvas, stencil = true})
    return true
end
local function behindEnd()
    g.setCanvas()
    g.push("all"); g.origin(); g.setShader(); g.setBlendMode("alpha", "premultiplied"); g.setColor(1, 1, 1, 1)
    g.draw(behindCanvas, 0, 0)
    g.pop()
end
local function shockBegin()
    local sh = app.shock
    if not sh then return false end
    if app.t - sh.t0 > sh.dur then app.shock = nil; return false end
    if shockShader == nil then
        local ok, s = pcall(g.newShader, SHOCK_SRC)
        shockShader = ok and s or false
    end
    if not shockShader then return false end
    local ww, wh = g.getDimensions()
    if not shockCanvas or shockCanvas:getWidth() ~= ww or shockCanvas:getHeight() ~= wh then
        shockCanvas = g.newCanvas(ww, wh)
    end
    g.setCanvas({shockCanvas, stencil = true})
    return true
end
local function shockEnd(s, ox, oy)
    local sh = app.shock
    g.setCanvas()
    local ww, wh = g.getDimensions()
    local cx, cy = (sh.x * s + ox) / ww, (sh.y * s + oy) / wh
    pcall(shockShader.send, shockShader, "center", {cx, cy})
    pcall(shockShader.send, shockShader, "prog", (app.t - sh.t0) / sh.dur)
    pcall(shockShader.send, shockShader, "aspect", ww / wh)
    pcall(shockShader.send, shockShader, "seed", sh.seed)
    pcall(shockShader.send, shockShader, "tint", sh.tint or {1, 1, 1})
    pcall(shockShader.send, shockShader, "tintAmt", sh.tint and 1 or 0)
    pcall(shockShader.send, shockShader, "inward", sh.inward and 1 or 0)
    g.setShader(shockShader)
    g.setColor(1, 1, 1)
    g.draw(shockCanvas, 0, 0)
    g.setShader()
end

function love.draw()
    if app.loading then drawLoading(); return end
    require("ui.cardview").pokerStyle = app.data and app.data.run and app.data.run.pokerDeck or "clasica"
    require("ui.cardfx").beginFrame()
    local s, ox, oy = viewport()
    local ww, wh = g.getDimensions()
    T.screenScale = s
    local shocking = shockBegin()
    local behind = not shocking and behindBegin()
    T.X0, T.Y0 = -ox / s, -oy / s
    T.X1, T.Y1 = (ww - ox) / s, (wh - oy) / s
    g.clear(.02, .014, .03)
    g.push()
    g.translate(ox, oy)
    g.scale(s)
    app.hits = {}
    app.noHits = nil
    app.tip = nil
    app.blockHover = app.trans ~= nil or Seal.blocking(app) or (app.onlineBlocks ~= nil and app.onlineBlocks())   -- panel de amigos superpuesto
    V.blockHover = app.blockHover or app.modal ~= nil   -- las cartas no se inclinan con el ratón bajo una ventana, panel o transición
    -- transición: el fondo nunca se va a negro; solo se desvanece el contenido de la
    -- pantalla y el fondo se funde con los colores de la siguiente.
    local fade = 0
    if app.trans and app.trans.kind ~= "seal" then
        local tr = app.trans
        fade = tr.t < .2 and tr.t / .2 or math.max(0, 1 - (tr.t - .2) / .25)
        fade = fade * fade * (3 - 2 * fade)
    end
    T.transFade = fade
    T.gAlpha = 1 - fade
    local shx, shy = Seal.shakeOff(app)
    if shx ~= 0 or shy ~= 0 then g.push(); g.translate(shx, shy) end
    -- mesas de combate (también sus pausas y ventanas): paneles más oscuros, sin inclinación ni lente de ratón (ui/ventana.lua)
    VW.battle = BATTLE_SCENES[app.sceneName] == true or (app.scene ~= nil and app.scene.isBattle ~= nil and app.scene.isBattle(app) == true)
    if app.scene then app.scene.draw(app) end
    VW.cleanup(app)   -- ventanas de escena (ui/ventana.lua) que se hayan quedado abiertas
    T.gAlpha = 1
    Seal.drawOverlay(app)   -- iris de píxeles, sello, trozos y destellos (intro y carga del menú)
    if shx ~= 0 or shy ~= 0 then g.pop() end
    require("ui.fx").drawDefeat(app)   -- derrota: la pantalla se tiñe de rojo un momento
    T.transFade = 0
    if app.guide then
        app.tip = nil
        Gd.draw(app)
    end
    if app.modal then
        app.blockHover = false
        V.blockHover = false
        app.hits = {}
        app.noHits = nil
        VW.owner = app.modal
        app.modal.draw(app)
        VW.cleanup(app)
        VW.owner = nil
        VW.track(app, app.modal)
    elseif VW.lastModal then
        VW.drawClosing(app)   -- animación de cierre de la ventana modal que acaba de cerrarse
    end
    RF.draw(app)   -- VS y cuenta atrás antes del combate (encima de todo)
    T.drawTooltip(app)
    if app.data.options.fps then
        T.text(love.timer.getFPS() .. " FPS", T.X1 - 90, T.Y0 + 4, "ui", 13, T.green, 84, "right")
    end
    if app.onlineDraw then pcall(app.onlineDraw, app) end   -- avisos de invitación de Vesperal Online (en cualquier pantalla)
    if app.notice then
        local k = app.t - app.notice.t
        if k > 2.8 then app.notice = nil
        else
            local a = math.min(1, k * 6, (2.8 - k) * 3)
            -- ancho al texto, con margen interior seguro del marco; si no cabe en pantalla, se reduce el cuerpo
            local nsz = 17
            local maxw = T.W - 40
            while nsz > 11 and T.width(app.notice.text, "ui", nsz) + 56 > maxw do nsz = nsz - 1 end
            local w = math.min(maxw, T.width(app.notice.text, "ui", nsz) + 56)
            local nh = math.max(42, math.floor(nsz * 1.25 + 26))
            T.panel(T.W/2 - w/2, 18 - (1 - a) * 20, w, nh, {r=10, fill={.08,.05,.10}, border=T.goldDk, alpha=.96 * a})
            T.text(app.notice.text, T.W/2 - w/2 + 28, 18 - (1 - a) * 20 + (nh - T.font("ui", nsz):getHeight()) / 2, "ui", nsz, app.notice.color or T.paper, w - 56, "center", a)
        end
    end
    if app.mobile and app.diag then
        for i, line in ipairs(app.diag) do
            T.text(line, T.X0 + 8, T.Y1 - 8 - (#app.diag - i + 1) * 15, "ui", 11, {1, .55, .55}, T.X1 - T.X0 - 16, "left", .9)
        end
    end
    g.pop()
    if shocking then shockEnd(s, ox, oy) end
    if behind then behindEnd() end
    Cur.update(app)   -- cursor del ratón según el contexto (ui/cursor.lua)
end

local function clickHits(x, y)
    for i = #app.hits, 1, -1 do
        local h = app.hits[i]
        local m = app.mobile and 8 or 0
        if T.inside(h.x - m, h.y - m, h.w + 2 * m, h.h + 2 * m, x, y) then
            app:play("tap")
            h.fn()
            return true
        end
    end
    return false
end

app.clickHits = function(x, y) return clickHits(x, y) end
-- Móvil: un toque no hace clic al pulsar sino al soltar (app.pend). Si el dedo se mueve más de ~10 px (escalado con la densidad)
-- es un arrastre: se convierte en love.wheelmoved continuo y proporcional (1:1 con el dedo), con inercia al soltar y sin clic.
-- Factor 1:1: cada escena multiplica la rueda por un paso fijo (60 por defecto); WHEEL_PX guarda ese paso por escena.
-- Las escenas que ya arrastran con el ratón emulado (listas, cartas...) consumen mousepressed y no pasan por aquí.
local WHEEL_PX = {album=90, mods=70, online_shop=150, lobby=50, bazaar=120, newrun=104}
local TG = {inertia=nil}
local function dpiScale() return (love.window.getDPIScale and love.window.getDPIScale()) or 1 end
local function wheelPx() if app.modal then return 80 end return WHEEL_PX[app.sceneName] or 60 end
local function stepped() return (app.modal and app.modal.wheelStep) or (not app.modal and app.sceneName == "newrun") end
local function scrollable() return (app.modal and app.modal.wheel) or (app.scene and app.scene.wheelmoved) or app.onlineWheel end
-- d: píxeles virtuales de desplazamiento del dedo en el eje; (vx, vy): posición virtual del dedo (la rueda usa app.mx/my)
local function emitWheel(p, axis, d, vx, vy)
    app.mx, app.my = vx, vy
    local u = d / (stepped() and (app.modal and 90 or 104) or wheelPx())
    if stepped() then
        p.acc = (p.acc or 0) + u
        u = p.acc >= 0 and math.floor(p.acc) or math.ceil(p.acc)
        p.acc = p.acc - u
        if u == 0 then return end
    end
    if axis == "x" then love.wheelmoved(u, 0) else love.wheelmoved(0, u) end
end
local function doClick(x, y)
    app.mx, app.my = x, y
    if app.modal then
        if not clickHits(x, y) and app.modal and app.modal.outside and not app.modal.sticky then app.modal.outside(app) end
    else clickHits(x, y) end
end
-- Fin del toque (lo llaman touchreleased y mousereleased; solo actúa la primera vez).
function app.touchFinish()
    local p = app.pend
    app.pend = nil
    if not p or p.cancel or app.trans then return end
    if p.drag then
        local sm = p.samples
        local n = #sm
        if n >= 2 and not stepped() and love.timer.getTime() - sm[n].t < .08 then
            local i = n
            while i > 1 and sm[n].t - sm[i - 1].t < .1 do i = i - 1 end
            local dt = sm[n].t - sm[i].t
            if dt > .01 then
                local v = 0
                for k = i + 1, n do v = v + sm[k].d end
                v = math.max(-4000, math.min(4000, v / dt))
                if math.abs(v) > 120 then TG.inertia = {v=v, axis=p.axis, x=p.vx, y=p.vy, scene=app.sceneName, modal=app.modal, p={}} end
            end
        end
        return
    end
    doClick(p.x, p.y)
end
function app.updateTouch(dt)
    local I = TG.inertia
    if not I then return end
    if app.tid or app.trans or I.scene ~= app.sceneName or I.modal ~= app.modal then TG.inertia = nil; return end
    I.v = I.v * math.exp(-4 * dt)
    if math.abs(I.v) < 25 then TG.inertia = nil; return end
    emitWheel(I.p, I.axis, I.v * dt, I.x, I.y)
end

-- Mantener el dedo quieto ~0,55 s sobre la pantalla equivale a un clic derecho.
app.hold = nil
function love.touchpressed(id, x, y)
    if app.mobile then
        TG.inertia = nil
        if app.tid == nil then app.tid = id; app.tmulti = false else app.pend = nil; app.tmulti = true end   -- segundo dedo (pellizco): sin clic ni scroll
    end
    app.hold = {id=id, x=x, y=y, t=love.timer.getTime(), fired=false}
end
function love.touchmoved(id, x, y)
    local h = app.hold
    if h and h.id == id and ((x - h.x) ^ 2 + (y - h.y) ^ 2) > 400 then app.hold = nil end
    local p = app.pend
    if not app.mobile or not p or id ~= app.tid or p.cancel then return end
    if not p.drag then
        local dx, dy = x - p.rx, y - p.ry
        local d2, thr = dx * dx + dy * dy, 10 * dpiScale()
        if d2 <= thr * thr then return end
        if scrollable() then
            p.drag, p.axis = true, (math.abs(dx) > math.abs(dy) and "x" or "y")
            p.lx, p.ly = p.rx, p.ry   -- el primer desplazamiento incluye el recorrido del umbral
            app.hold = nil
        else
            if d2 > (2.5 * thr) ^ 2 then p.cancel = true end   -- nada que desplazar: toque tolerante, pero no un arrastre largo
            return
        end
    end
    local d = (p.axis == "x" and x - p.lx or y - p.ly) / (viewport())
    p.lx, p.ly = x, y
    local vx, vy = toVirtual(x, y)
    p.vx, p.vy = vx, vy
    p.samples[#p.samples + 1] = {t=love.timer.getTime(), d=d}
    if #p.samples > 12 then table.remove(p.samples, 1) end
    emitWheel(p, p.axis, d, vx, vy)
end
function love.touchreleased(id)
    if app.hold and app.hold.id == id then app.hold = nil end
    if app.mobile and id == app.tid then
        app.tid = nil
        app.touchFinish()
    end
end
function app.updateHold()
    local h = app.hold
    if h and not h.fired and love.timer.getTime() - h.t > .55 and not (app.pend and app.pend.drag) then
        h.fired = true
        app.longPressed = true
        app.pend = nil
        love.mousepressed(h.x, h.y, 2)
        pcall(love.system.vibrate, .02)
    end
end

function love.mousepressed(x, y, b, istouch)
    if Seal.blocking(app) then Seal.skip(app); return end   -- clic durante la intro o la carga: se acelera
    do
        local vx, vy = toVirtual(x, y)
        if RF.mousepressed(app, vx, vy, b) then return end   -- VS / apertura del mapa: un clic los salta
    end
    if app.trans then return end
    local rx, ry = x, y
    local defer = app.mobile and b == 1 and (istouch or app.tid ~= nil) and not app.tmulti   -- móvil: clic al soltar
    x, y = toVirtual(x, y)
    app.mx, app.my = x, y
    if app.onlineClick then
        local okC, used = pcall(app.onlineClick, app, x, y, b)
        if okC and used then return end
    end
    if app.guide and not app.modal then
        if Gd.mousepressed(app, x, y, b) then return end
        -- los pasos que esperan al jugador (tutorial de la partida de prueba) dejan pasar el clic a la escena
        if not Gd.passthrough(app) then Gd.advance(app); return end
    end
    if app.modal then
        if b == 1 then
            if defer then app.pend = {x=x, y=y, rx=rx, ry=ry, vx=x, vy=y, samples={}}
            elseif not clickHits(x, y) and app.modal and app.modal.outside and not app.modal.sticky then app.modal.outside(app) end
        elseif b == 2 and app.modal.outside then app.modal.outside(app) end
        return
    end
    -- menú principal: mantener pulsado un botón o el logotipo lo coge (ui/grab.lua); el clic corto va al soltar
    if not defer and Grab.press(app, x, y, b) then return end
    if app.scene.mousepressed and app.scene.mousepressed(app, x, y, b) then return end
    if b == 1 then
        if not defer then clickHits(x, y)
        elseif not app.scene.kdrag then app.pend = {x=x, y=y, rx=rx, ry=ry, vx=x, vy=y, samples={}} end   -- kdrag: la Ayuda ya arrastra sola
    end
end

function love.mousereleased(x, y, b)
    -- tras una pulsación larga, el levantar el dedo no cuenta como clic
    if app.longPressed and b == 1 then app.longPressed = false; return end
    if app.pend and b == 1 then app.touchFinish() end   -- móvil: el clic diferido (si no hubo arrastre)
    x, y = toVirtual(x, y)
    if Grab.release(app, x, y, b) then return end   -- menú: clic corto o soltar lo que llevabas cogido
    if app.onlineRelease and app.onlineRelease(app, x, y, b) then return end
    if app.modal or (app.guide and not Gd.passthrough(app)) then return end
    if app.scene and app.scene.mousereleased then app.scene.mousereleased(app, x, y, b) end
end

function love.wheelmoved(dx, dy)
    if app.onlineWheel and app.onlineWheel(app, dx, dy) then return end
    if app.modal and app.modal.wheel then app.modal.wheel(app, dy); return end
    if app.scene and app.scene.wheelmoved then app.scene.wheelmoved(app, dx, dy) end
end

function love.keypressed(key)
    if key == "acback" then key = "escape" end
    if key == "f11" and not app.mobile then
        local o = app.data.options
        o.display = (o.display == "Ventana" or not o.display) and "Sin bordes" or "Ventana"
        app:applyWindow(); app:save()
        return
    end
    if Seal.blocking(app) then Seal.skip(app); return end
    if RF.keypressed(app, key) then return end
    if app.onlineKey and app.onlineKey(app, key) then return end   -- Shift derecho: panel de amigos (online/overlay.lua)
    if app.guide and not Gd.passthrough(app) then
        if key == "space" or key == "return" or key == "escape" then Gd.advance(app) end
        return
    end
    if app.modal then
        if key == "escape" and app.modal.outside then app.modal.outside(app) end
        return
    end
    if app.scene and app.scene.keypressed and app.scene.keypressed(app, key) then return end
    if key == "escape" and app.sceneName ~= "menu" and app.sceneName ~= "combat" then
        if app.data.run and ({map=1,reward=1,shop=1,rest=1,event=1})[app.sceneName] then app:go("menu")
        else app:go("menu") end
    end
end

-- Texto escrito (campos de texto de las escenas, p. ej. la semilla en Nueva expedición).
function love.textinput(text)
    if app.onlineText and app.onlineText(app, text) then return end
    if app.guide or app.modal or app.trans then return end
    if app.scene and app.scene.textinput then app.scene.textinput(app, text) end
end

-- Arrastrar una imagen a la ventana: se usa como retrato del jugador.
function app:setProfileImage(file)
    local ok, err = pcall(function()
        file:open("r")
        local data = file:read("data")
        file:close()
        local src = love.image.newImageData(data)
        -- recorte cuadrado centrado y reducido a 128x128 (rápido: se pixela después)
        local sw, sh = src:getDimensions()
        local side = math.min(sw, sh)
        local ox, oy = math.floor((sw - side) / 2), math.floor((sh - side) / 2)
        local N = math.min(128, side)
        local out = love.image.newImageData(N, N)
        local step = side / N
        for j = 0, N - 1 do
            local sy = math.min(sh - 1, oy + math.floor((j + .5) * step))
            for i = 0, N - 1 do
                out:setPixel(i, j, src:getPixel(math.min(sw - 1, ox + math.floor((i + .5) * step)), sy))
            end
        end
        local png = out:encode("png")
        love.filesystem.write(V.PROFILE, png)
    end)
    V.forgetProfile()
    if ok then
        self:play("confirm")
        self:notify("Imagen de perfil actualizada.", T.gold)
    else
        self:notify("No se pudo leer esa imagen (usa PNG o JPG).", T.red)
    end
end
-- Abre el selector de archivos del sistema para elegir la imagen de perfil.
function app:pickProfileImage()
    local osName = love.system.getOS()
    local cmd
    if osName == "Windows" then
        cmd = 'powershell -NoProfile -STA -Command "Add-Type -AssemblyName System.Windows.Forms; ' ..
            '$f = New-Object System.Windows.Forms.OpenFileDialog; $f.Title = \'Vesperial\'; ' ..
            '$f.Filter = \'PNG o JPG|*.png;*.jpg;*.jpeg\'; if ($f.ShowDialog() -eq \'OK\') { [Console]::Out.Write($f.FileName) }"'
    elseif osName == "OS X" then
        cmd = [[osascript -e 'POSIX path of (choose file of type {"png","jpg","jpeg","public.png","public.jpeg"})' 2>/dev/null]]
    elseif osName == "Linux" then
        cmd = [[zenity --file-selection --file-filter='*.png *.jpg *.jpeg' 2>/dev/null]]
    end
    if not cmd then
        self:notify(self.mobile and "En el móvil todavía no se puede elegir imagen: ponla desde el PC." or "Arrastra una imagen PNG o JPG a la ventana del juego.", T.muted)
        return
    end
    -- el selector se abre en un hilo aparte: el juego no se congela mientras eliges
    if self.pickThread and self.pickThread:isRunning() then return end
    local code = [[
        require("love.thread")
        local cmd = ...
        local ok, r = pcall(function()
            local h = io.popen(cmd)
            if not h then return "" end
            local out = h:read("*a"); h:close()
            return out
        end)
        love.thread.getChannel("vesperal_pick"):push(ok and r or "")
    ]]
    local okT, th = false, nil
    if love.thread then okT, th = pcall(love.thread.newThread, code) end
    if okT and th then
        self.pickThread = th
        th:start(cmd)
        return
    end
    -- sin hilos: a la antigua (bloquea un momento)
    local h = io.popen(cmd)
    local path = h and h:read("*a") or ""
    if h then h:close() end
    self:loadProfileFromPath(path)
end
function app:loadProfileFromPath(path)
    path = (path or ""):gsub("[\r\n]+$", "")
    if path == "" then return end
    local f = io.open(path, "rb")
    if not f then self:notify("No se pudo abrir ese archivo.", T.red); return end
    local bytes = f:read("*a"); f:close()
    local name = path:match("[^/\\]+$") or "imagen.png"
    -- mismo camino que arrastrar: un objeto con open/read/close
    local fd = love.filesystem.newFileData(bytes, name)
    self:setProfileImage({open=function() end, read=function() return fd end, close=function() end})
end
function app:clearProfileImage()
    love.filesystem.remove(V.PROFILE)
    V.forgetProfile()
    self:notify("Retrato por defecto restaurado.", T.gold)
end
-- Aviso de actualizaciones: en segundo plano pregunta a GitHub por la última versión publicada.
app.version = Mode.version(app.mode)   -- online_version.lua en Vesperal Online, version.lua en el juego normal
local function newer(a, b)   -- ¿a es más nueva que b? (formato 1.2.3)
    local function parts(v) local t = {}; for n in tostring(v):gmatch("%d+") do t[#t + 1] = tonumber(n) end; return t end
    local pa, pb = parts(a), parts(b)
    for i = 1, math.max(#pa, #pb) do
        local x, y = pa[i] or 0, pb[i] or 0
        if x ~= y then return x > y end
    end
    return false
end
function app:checkUpdates(manual)
    if manual then
        if self.update and self.update.ready then self:notify("La versión " .. self.update.version .. " ya está descargada: reinicia el juego.", T.gold); return end
        if self.update and self.update.downloading then self:notify("Descargando la versión " .. self.update.version .. "...", T.gold); return end
        if self.updThread then return end
        self.update = nil
        self.updManual = true
        self.updChecking = true
    end
    if not love.thread or self.updThread then return end
    local code = [[
        require("love.thread")
        local cmd = 'curl -s -L -m 8 -H "Accept: application/vnd.github+json" https://api.github.com/repos/luckicla/Vesperial/releases/latest'
        local ok, r = pcall(function()
            local h = io.popen(cmd)
            if not h then return "" end
            local out = h:read("*a"); h:close(); return out
        end)
        love.thread.getChannel("vesperal_upd"):push(ok and r or "")
    ]]
    local ok, th = pcall(love.thread.newThread, code)
    if ok and th then self.updThread = th; th:start() end
end
function app:pollUpdates()
    if not self.updThread or self.update then return end
    local r = love.thread.getChannel("vesperal_upd"):pop()
    if not r then return end
    self.updThread = nil
    self.updChecking = false
    local manual = self.updManual; self.updManual = false
    local tag = r:match('"tag_name"%s*:%s*"v?([^"]+)"')
    local url = r:match('"html_url"%s*:%s*"(https://github.com/[^"]-/releases/tag/[^"]+)"')
    if tag and newer(tag, self.version) then
        self.update = {version=tag, url=url or "https://github.com/luckicla/Vesperial/releases/latest"}
        self:downloadUpdate(tag)
        if manual then self:notify("Hay una versión nueva (" .. tag .. "). Descargando...", T.gold) end
    elseif manual then
        if tag then self:notify("Ya tienes la última versión (v" .. self.version .. ").", T.green)
        elseif self.mobile then
            -- el móvil no puede comprobarlo por sí solo: se descarga el APK más reciente para instalarlo encima
            self:notify("Descargando el instalador más reciente. Ábrelo al terminar para actualizar.", T.gold)
            love.system.openURL("https://github.com/luckicla/Vesperial/releases/latest/download/Vesperal-Android.apk")
        else self:notify("No se pudo comprobar. Revisa tu conexión a internet.", T.red) end
    end
end
-- Descarga la nueva versión (Vesperal.love de la release) a la carpeta de
-- guardado. Al reiniciar, el arranque la monta por encima del juego instalado.
function app:downloadUpdate(tag)
    local os_ = love.system.getOS()
    if os_ == "iOS" or not love.thread then return end
    love.filesystem.createDirectory("update")
    local dir = love.filesystem.getSaveDirectory() .. "/update"
    local urlL = "https://github.com/luckicla/Vesperial/releases/download/v" .. tag .. "/Vesperal.love"
    local code = [[
        require("love.thread")
        local dir, url, win = ...
        local part, final = dir .. "/Vesperal.part", dir .. "/Vesperal.love"
        if win then part = part:gsub("/", "\\"); final = final:gsub("/", "\\") end
        -- sin tope corto de tiempo (el juego pesa cientos de MB) y solo vale si curl termina bien
        local cmd = 'curl -L -s -f -m 7200 --retry 3 -o "' .. part .. '" "' .. url .. '"'
        local exitOk = false
        local ok = pcall(function()
            local h = io.popen(cmd .. (win and ' && echo VESPERAL_OK' or ' && echo VESPERAL_OK'))
            if h then exitOk = (h:read("*a") or ""):find("VESPERAL_OK", 1, true) ~= nil; h:close() end
        end)
        local f = ok and exitOk and io.open(part, "rb")
        local good = false
        if f then
            -- un zip completo termina con el registro de fin de directorio central («PK\5\6») en los últimos 64 KB
            local head = f:read(2); local size = f:seek("end")
            local tailLen = math.min(size or 0, 65557)
            f:seek("set", (size or 0) - tailLen)
            local tail = f:read(tailLen) or ""
            f:close()
            good = head == "PK" and size and size > 100000 and tail:find("PK\5\6", 1, true) ~= nil
        end
        if good then
            os.remove(final)
            good = os.rename(part, final) and true or false
        else
            os.remove(part)
        end
        love.thread.getChannel("vesperal_dl"):push(good and "ok" or "fail")
    ]]
    local ok, th = pcall(love.thread.newThread, code)
    if ok and th then
        self.dlThread = th
        self.update.downloading = true
        th:start(dir, urlL, os_ == "Windows")
    end
end
function app:pollDownload()
    if not self.dlThread then return end
    local r = love.thread.getChannel("vesperal_dl"):pop()
    if not r then return end
    self.dlThread = nil
    if self.update then
        self.update.downloading = false
        self.update.ready = r == "ok"
        if r == "ok" then self:notify("Actualización " .. self.update.version .. " descargada. Se aplica al reiniciar.", T.gold) end
    end
end

-- Mods soltados sobre la ventana: archivo .vesmod/.zip o carpeta.
local function modDropped(ok, res, msg)
    local Mods = require("mods")
    if ok and res then
        Mods.dirty = true
        Mods.lastInstalled = msg   -- la pantalla Mods selecciona el recién instalado
        if app.sceneName == "mods" or app.sceneName == "menu" then pcall(Mods.reload, app) end
        app:notify("Mod instalado: " .. tostring(msg), T.gold)
        app:play("confirm")
    else
        app:notify(ok and tostring(msg) or "No se pudo importar el mod.", T.red)
    end
end

function love.filedropped(file)
    local name = (file:getFilename() or ""):lower()
    if name:match("%.vesmod$") or name:match("%.zip$") then
        local Mods = require("mods")
        modDropped(pcall(Mods.importFile, file))
        return
    end
    if name:match("%.png$") or name:match("%.jpe?g$") or name:match("%.bmp$") or name:match("%.tga$") then
        app:setProfileImage(file)
    else
        app:notify("Arrastra una imagen PNG o JPG para usarla como retrato.", T.muted)
    end
end

function love.directorydropped(path)
    local Mods = require("mods")
    modDropped(pcall(Mods.importDir, path))
end

function love.resize() end

-- salir a otra app / volver: el sonido se pausa a mano al salir y se reanuda al volver (en LÖVE 11 no existe
-- love.audio.resume(): lo de antes no hacía nada y en Android el juego se quedaba mudo)
local pausedSrc
local function leaveGame()
    if pausedSrc then return end
    local ok, list = pcall(love.audio.pause)
    pausedSrc = ok and list or {}
end
local function backToGame()
    local list = pausedSrc
    pausedSrc = nil
    if list and #list > 0 then pcall(love.audio.play, list) end
    A.resume()
    app.audioRetry = love.timer.getTime() + .6   -- segundo intento por si el sistema tarda
end
function love.focus(f) if app.mobile then if f then backToGame() else leaveGame() end end end
function love.visible(v) if v then backToGame() else leaveGame() end end

function love.quit()
    if app.data then app:save() end
end

-- durante la carga no hay datos ni escenas: se ignoran las entradas
for _, n in ipairs({"touchpressed", "touchmoved", "touchreleased", "mousepressed", "mousereleased", "wheelmoved", "keypressed",
    "textinput", "filedropped", "directorydropped"}) do
    local f = love[n]
    if f then love[n] = function(...) if app.loading then return end return f(...) end end
end
