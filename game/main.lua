-- Vesperal: roguelike de cartas de fantasía con póker de apoyo.
-- En la versión .exe, permite poner imágenes y fuentes en carpetas junto al ejecutable.
if love.filesystem.isFused and love.filesystem.isFused() then
    pcall(love.filesystem.mount, love.filesystem.getSourceBaseDirectory(), "")
end
local T = require("ui.theme")
local V = require("ui.cardview")
local S = require("save")
local A = require("audio")
local Gd = require("ui.guide")
local g = love.graphics

local app = {t=0, dt=0, mx=0, my=0, hits={}, scene=nil, sceneName=nil, data=nil, fade=0}
_G.VESPERAL = app

local sceneNames = {"menu","bazaar","album","newrun","map","combat","reward","shop","rest","event","summary","options","help","cashout"}
local scenes = {}

function app:save()
    local ok = S.write(self.data)
    if not ok then self:notify("No se pudo guardar la partida.") end
    return ok
end

function app:notify(text, color)
    self.notice = {text=text, t=self.t, color=color}
end

function app:play(name, pitch)
    local o = self.data.options
    A.play(name, o.effects * (o.master or 100) / 100, pitch)
end

-- Cambia de escena con fundido.
function app:go(name, args)
    if self.trans then
        if not self.trans.switched then self.trans.to, self.trans.args = name, args
        else self.pendingGo = {name, args} end
        return
    end
    if not self.scene then
        self:switch(name, args)
        return
    end
    self.trans = {to=name, args=args, t=0, switched=false}
end

function app:switch(name, args)
    self.sceneName = name
    self.scene = scenes[name]
    self.hits = {}
    self.tip = nil
    self.modal = nil
    self.guide = nil
    if self.scene.enter then self.scene.enter(self, args) end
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

function app:applyWindow()
    local o = self.data.options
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
end

function love.load()
    love.math.setRandomSeed(os.time(), math.floor((love.timer.getTime() % 1) * 1e6))
    T.load()
    app.data = S.load()
    app.data.options.language = app.data.options.language or "en"
    app.data.options.master = app.data.options.master or 100
    require("idioma").set(app.data.options.language)
    app.data.foils = app.data.foils or {}
    app.data.fullarts = app.data.fullarts or {}
    -- Hurto del alma viene de serie en versión full art
    if not app.data.fullarts.s4_23 then app.data.fullarts.s4_23 = 1 end
    -- Ecos del Abismo: un par de cartas desbloqueadas para que se vea la colección
    if not app.data.abismoInicial then
        app.data.abismoInicial = true
        for _, id in ipairs({"s1_31", "s4_32"}) do
            app.data.collection[id] = math.max(1, app.data.collection[id] or 0)
        end
    end
    -- los mazos de fantasía ya no se compran: todos disponibles desde el principio
    for _, d in ipairs(require("data.content").decks) do app.data.decks[d.id] = true end
    require("ui.cardview").profile = app.data
    app:applyWindow()
    local icon = love.image.newImageData(32, 32)
    icon:mapPixel(function(x, y)
        local dx, dy = x - 15.5, y - 15.5
        local ring = dx*dx + dy*dy
        if ring > 230 then return 0, 0, 0, 0 end
        if ring > 195 then return .96, .70, .44, 1 end
        if ((x-13)^2 + (y-16)^2 < 82 and (x-17)^2 + (y-13)^2 > 61) then return .98, .77, .48, 1 end
        return .12, .07, .19, 1
    end)
    pcall(love.window.setIcon, icon)
    local logoPath = love.filesystem.getInfo("art/ui/logo.png") and "art/ui/logo.png" or "art/vesper.png"
    if love.filesystem.getInfo(logoPath) then
        app.logo = g.newImage(logoPath)
        app.logo:setFilter("linear", "linear")
    end
    A.load()
    for _, n in ipairs(sceneNames) do scenes[n] = require("scenes." .. n) end
    app:switch("menu")
    pcall(function() app:checkUpdates() end)
end

function love.update(dt)
    if app.updThread then app:pollUpdates() end
    -- respuesta del selector de imagen de perfil (hilo aparte)
    if app.pickThread and love.thread then
        local r = love.thread.getChannel("vesperal_pick"):pop()
        if r then app.pickThread = nil; app:loadProfileFromPath(r) end
    end
    if app.data and app.data.debug then app.data.oro = 999999 end
    if app.data and app.mx then V.mx, V.my = app.mx, app.my; V.eyeFollow = app.data.options.eyeFollow ~= false
        local o = app.data.options
        V.profileStyle.shape, V.profileStyle.color, V.profileStyle.top = o.pfShape or "Cuadrado", o.pfColor or 1, o.pfTop or "Ojo"
    end
    dt = math.min(dt, 1/20)
    app.dt = dt
    app.t = app.t + dt
    app.mx, app.my = toVirtual(love.mouse.getPosition())
    local sn = app.sceneName
    local run = app.data and app.data.run
    local music, muffle = "menu", false
    -- Opciones > Sonido: «Tranquila» (de serie) = combate tranquilo y fuera más intensa; «Intensa» al revés
    local calmFight = (app.data and (app.data.options.battleMusic or "Tranquila") or "Tranquila") == "Tranquila"
    local OUT, FIGHT = calmFight and "run_verse" or "run_piano", calmFight and "run_piano" or "run_verse"
    if sn == "menu" or sn == "help" then music = "menu"
    elseif sn == "album" or sn == "options" then music = "menu2"
    elseif sn == "bazaar" then music = "bazar"
    elseif sn == "newrun" then music = OUT                  -- equiparte: ya empieza la canción de la expedición
    elseif sn == "map" or sn == "reward" then music = OUT
    elseif sn == "shop" then music = "run_intro"
    elseif sn == "rest" then music = "run_breakdown"          -- descanso: la versión más tranquila
    elseif sn == "event" then music, muffle = OUT, true
    elseif sn == "cashout" then music, muffle = OUT, true
    elseif sn == "summary" then music = (run and run.result == "lose") and "derrota" or OUT
    elseif sn == "combat" then
        local kind = run and run.fightKind
        music = kind == "boss" and "run_neuro" or kind == "elite" and "run_intro" or FIGHT
        -- jefe final (acto 3, o cada tercer jefe del modo infinito): la música rápida
        if kind == "boss" and run and ((run.mode ~= "infinito" and run.act >= 3) or (run.mode == "infinito" and run.act % 3 == 0)) then
            music = "jefefinal"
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
    -- ventana del mazo: la misma música, apagada (como al pausar en Balatro)
    if app.modal and app.modal.music then muffle = true end
    A.update(music, app.data.options.music * (app.data.options.master or 100) / 100, dt, muffle)
    if app.trans then
        local tr = app.trans
        tr.t = tr.t + dt
        if not tr.switched and tr.t >= .2 then
            tr.switched = true
            app:switch(tr.to, tr.args)
        end
        if tr.t >= .45 then
            app.trans = nil
            if app.pendingGo then
                local pg = app.pendingGo
                app.pendingGo = nil
                if pg[1] ~= app.sceneName then app:go(pg[1], pg[2]) end
            end
        end
    end
    if app.scene and app.scene.update then app.scene.update(app, dt) end
    Gd.update(app)
end

function love.draw()
    require("ui.cardview").pokerStyle = app.data and app.data.run and app.data.run.pokerDeck or "clasica"
    local s, ox, oy = viewport()
    local ww, wh = g.getDimensions()
    T.screenScale = s
    T.X0, T.Y0 = -ox / s, -oy / s
    T.X1, T.Y1 = (ww - ox) / s, (wh - oy) / s
    g.clear(.02, .014, .03)
    g.push()
    g.translate(ox, oy)
    g.scale(s)
    app.hits = {}
    app.tip = nil
    app.blockHover = app.trans ~= nil
    -- transición: el fondo nunca se va a negro; solo se desvanece el contenido de la
    -- pantalla y el fondo se funde con los colores de la siguiente.
    local fade = 0
    if app.trans then
        local tr = app.trans
        fade = tr.t < .2 and tr.t / .2 or math.max(0, 1 - (tr.t - .2) / .25)
        fade = fade * fade * (3 - 2 * fade)
    end
    T.transFade = fade
    T.gAlpha = 1 - fade
    if app.scene then app.scene.draw(app) end
    T.gAlpha = 1
    T.transFade = 0
    if app.guide then
        app.tip = nil
        Gd.draw(app)
    end
    if app.modal then
        app.blockHover = false
        app.hits = {}
        app.modal.draw(app)
    end
    T.drawTooltip(app)
    if app.data.options.fps then
        T.text(love.timer.getFPS() .. " FPS", T.X1 - 90, T.Y0 + 4, "ui", 13, T.green, 84, "right")
    end
    if app.notice then
        local k = app.t - app.notice.t
        if k > 2.8 then app.notice = nil
        else
            local a = math.min(1, k * 6, (2.8 - k) * 3)
            local w = T.width(app.notice.text, "ui", 17) + 48
            T.panel(T.W/2 - w/2, 18 - (1 - a) * 20, w, 42, {r=10, fill={.08,.05,.10}, border=T.goldDk, alpha=.96 * a})
            T.text(app.notice.text, T.W/2 - w/2, 28 - (1 - a) * 20, "ui", 17, app.notice.color or T.paper, w, "center", a)
        end
    end
    g.pop()
end

local function clickHits(x, y)
    for i = #app.hits, 1, -1 do
        local h = app.hits[i]
        if T.inside(h.x, h.y, h.w, h.h, x, y) then
            app:play("tap")
            h.fn()
            return true
        end
    end
    return false
end

app.clickHits = function(x, y) return clickHits(x, y) end
function love.mousepressed(x, y, b)
    if app.trans then return end
    x, y = toVirtual(x, y)
    app.mx, app.my = x, y
    if app.guide and not app.modal then Gd.advance(app); return end
    if app.modal then
        if b == 1 then
            if not clickHits(x, y) and app.modal and app.modal.outside and not app.modal.sticky then app.modal.outside(app) end
        elseif b == 2 and app.modal.outside then app.modal.outside(app) end
        return
    end
    if app.scene.mousepressed and app.scene.mousepressed(app, x, y, b) then return end
    if b == 1 then clickHits(x, y) end
end

function love.mousereleased(x, y, b)
    x, y = toVirtual(x, y)
    if app.modal or app.guide then return end
    if app.scene and app.scene.mousereleased then app.scene.mousereleased(app, x, y, b) end
end

function love.wheelmoved(dx, dy)
    if app.modal and app.modal.wheel then app.modal.wheel(app, dy); return end
    if app.scene and app.scene.wheelmoved then app.scene.wheelmoved(app, dx, dy) end
end

function love.keypressed(key)
    if key == "f11" then
        local o = app.data.options
        o.display = (o.display == "Ventana" or not o.display) and "Sin bordes" or "Ventana"
        app:applyWindow(); app:save()
        return
    end
    if app.guide then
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
            '$f = New-Object System.Windows.Forms.OpenFileDialog; $f.Title = \'Vesperal\'; ' ..
            '$f.Filter = \'PNG o JPG|*.png;*.jpg;*.jpeg\'; if ($f.ShowDialog() -eq \'OK\') { [Console]::Out.Write($f.FileName) }"'
    elseif osName == "OS X" then
        cmd = [[osascript -e 'POSIX path of (choose file of type {"png","jpg","jpeg","public.png","public.jpeg"})' 2>/dev/null]]
    elseif osName == "Linux" then
        cmd = [[zenity --file-selection --file-filter='*.png *.jpg *.jpeg' 2>/dev/null]]
    end
    if not cmd then
        self:notify("Arrastra una imagen PNG o JPG a la ventana del juego.", T.muted)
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
app.version = (function() local ok, v = pcall(require, "version"); return ok and v or "0" end)()
local function newer(a, b)   -- ¿a es más nueva que b? (formato 1.2.3)
    local function parts(v) local t = {}; for n in tostring(v):gmatch("%d+") do t[#t + 1] = tonumber(n) end; return t end
    local pa, pb = parts(a), parts(b)
    for i = 1, math.max(#pa, #pb) do
        local x, y = pa[i] or 0, pb[i] or 0
        if x ~= y then return x > y end
    end
    return false
end
function app:checkUpdates()
    if not love.thread or self.updThread then return end
    local code = [[
        require("love.thread")
        local cmd = 'curl -s -m 8 -H "Accept: application/vnd.github+json" https://api.github.com/repos/luckicla/Vesperal/releases/latest'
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
    local tag = r:match('"tag_name"%s*:%s*"v?([^"]+)"')
    local url = r:match('"html_url"%s*:%s*"(https://github.com/[^"]-/releases/tag/[^"]+)"')
    if tag and newer(tag, self.version) then self.update = {version=tag, url=url or "https://github.com/luckicla/Vesperal/releases/latest"} end
end

function love.filedropped(file)
    local name = (file:getFilename() or ""):lower()
    if name:match("%.png$") or name:match("%.jpe?g$") or name:match("%.bmp$") or name:match("%.tga$") then
        app:setProfileImage(file)
    else
        app:notify("Arrastra una imagen PNG o JPG para usarla como retrato.", T.muted)
    end
end

function love.resize() end

function love.quit()
    if app.data then app:save() end
end
