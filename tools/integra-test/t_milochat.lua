-- Hablar con Milo en el menú: el árbol de diálogo está entero (todas las ramas llevan a algún sitio y todo se puede alcanzar),
-- la amistad sube y baja, y solo siendo amigos te da su carta (una vez; en el online no).
dofile("./lovestub.lua"); dofile("./rec.lua"); math.randomseed(7)
local app = dofile("./appstub.lua"); app.version = "1.0.x"; app.mode = "offline"; _G.VESPERAL = app
REC.patch()
local fails = 0
local function check(c, m) if not c then fails = fails + 1; print("FALLO: " .. m) end end
local Menu = require("scenes.menu")
local MC = require("ui.milochat")
-- árbol: destinos válidos y nodos alcanzables
local SPECIAL = {_menu = true, _adios = true, _amigos = true, _give = true, _cerrar = true}
local reach, queue = {hola = true, enfadado = true}, {"hola", "enfadado"}
for _, t in ipairs(MC.TOPICS) do if not SPECIAL[t[2]] then reach[t[2]] = true; queue[#queue + 1] = t[2] end end
for _, id in ipairs({"poco", "casi", "amigos", "tienes", "online"}) do reach[id] = true; queue[#queue + 1] = id end
local nodes = 0
for id, n in pairs(MC.D) do
    nodes = nodes + 1
    for _, o in ipairs(n.o) do check(SPECIAL[o[2]] or MC.D[o[2]] ~= nil, "destino que no existe: " .. id .. " -> " .. tostring(o[2])) end
end
while #queue > 0 do
    local id = table.remove(queue)
    for _, o in ipairs(MC.D[id].o) do
        if not SPECIAL[o[2]] and not reach[o[2]] then reach[o[2]] = true; queue[#queue + 1] = o[2] end
    end
end
for id in pairs(MC.D) do check(reach[id], "nodo inalcanzable: " .. id) end
check(nodes >= 60, "conversación profunda (60+ nodos): " .. nodes)

local function frame()
    app.t = (app.t or 0) + 1 / 60; CLOCK = app.t; app.dt = 1 / 60
    REC.reset(); app.hits = {}
    Menu.draw(app)
    if app.modal and app.modal.draw then app.modal.draw() end
end
local function hit(id) for i = #app.hits, 1, -1 do if app.hits[i].id == id then return app.hits[i] end end end
local function opt(i)
    frame(); local sk = hit("milo_skip"); if sk then sk.fn() end
    frame(); frame()
    local h = hit("milo_opt" .. i); check(h ~= nil, "respuesta " .. i); if h then h.fn() end
end
local function topic(id) for i, t in ipairs(MC.TOPICS) do if t[2] == id then return i end end end
app.data.collection[MC.CARD] = nil
app.data.milo = nil
Menu.enter(app); app.t = 0
for _ = 1, 90 do frame() end
local h = hit("milo_chat"); check(h ~= nil, "Milo se puede pulsar en el logo")
h.fn(); check(app.modal ~= nil and app.modal.milochat, "se abre la charla")
opt(1)                                  -- «Vengo a charlar» (+1) -> temas
check(MC.friendship(app) == 1, "la amistad sube")
opt(topic("carta")); opt(1)             -- ¿Me das tu carta? -> ¿Somos amigos? -> todavía no
check((app.data.collection[MC.CARD] or 0) == 0, "sin amistad no hay carta")
opt(1)                                  -- vale -> temas
-- rama larga: él -> origen -> pillado -> reina -> lo siento (+2) -> y lo consigues (+1)
opt(topic("el")); opt(1); opt(1); opt(2); opt(1); opt(1)
check(MC.friendship(app) == 4, "rama profunda suma amistad: " .. MC.friendship(app))
opt(topic("tu")); opt(4)                -- ¿Y a ti qué te importa? (-2)
check(MC.friendship(app) == 2, "las bordes restan")
app.data.milo.amistad = MC.AMIGOS
opt(1); opt(1)                          -- perdona (+2) -> gracias -> temas
opt(topic("carta")); opt(1); opt(1)     -- ¿Somos amigos? -> sí -> ¡Gracias!
check(app.data.collection[MC.CARD] == 1, "siendo amigos, Milo da su carta")
for _ = 1, 60 do frame() end
local ok = hit("milo_gift_ok"); check(ok ~= nil, "la carta aparece en el centro"); if ok then ok.fn() end
opt(topic("carta"))
frame(); frame()
check(app.data.collection[MC.CARD] == 1, "no la da dos veces")
opt(1); opt(topic("_adios")); opt(1)
check(app.modal == nil, "se despide y se cierra")
-- online: no la da
app.data.collection[MC.CARD] = nil; app.mode = "online"
MC.open(app); opt(topic("carta")); opt(1)
check((app.data.collection[MC.CARD] or 0) == 0, "online: no la da")
app.mode = "offline"; app.modal = nil
print(fails == 0 and ("MILO CHAT OK (" .. nodes .. " nodos)") or ("FALLOS: " .. fails))
