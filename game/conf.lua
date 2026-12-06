function love.conf(t)
    t.identity = "arcana-medianoche"
    t.version = "11.5"
    t.window.title = "Vesperal"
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
