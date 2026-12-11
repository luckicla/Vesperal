function love.conf(t)
    t.identity = "arcana-medianoche"
    -- 11.5 en PC y en el Vesperal de Android; el Online de Android va con LÖVE 12 (HTTPS) y así no sale el aviso de versión
    t.version = (love._version_major or 11) >= 12 and "12.0" or "11.5"
    t.window.title = "Vesperial"
    t.window.width = 1280
    t.window.height = 720
    t.window.minwidth = 960
    t.window.minheight = 540
    t.window.resizable = true
    t.modules.physics = false
    t.modules.video = false
    -- en el móvil: pantalla completa y apaisada
    if love._os == "Android" or love._os == "iOS" then
        t.window.fullscreen = true
        t.window.resizable = false
        t.window.highdpi = true
        t.externalstorage = false
    end
end
