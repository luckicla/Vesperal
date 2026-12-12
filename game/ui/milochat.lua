-- Hablar con Milo en el menú (scenes/menu.lua): se le pulsa sentado en la R del logo y se queda ahí, con un bocadillo al lado y
-- tus respuestas debajo, como un chat (sin ventanas: el menú sigue a la vista). Clic fuera o Esc: se despide y se cierra.
--   * Conversación con muchas ramas (él, la corte, las cartas, la noche, tú, música, comida, sueños, miedos, secretos...).
--   * Amistad (app.data.milo.amistad): sube con respuestas amables o curiosas y baja con las bordes. Se guarda.
--   * Al llegar a AMIGOS, Milo te ofrece su carta (s4_jester, BlackCard) una sola vez. Solo en el juego normal: en Vesperal
--     Online la colección la lleva el servidor. Una BlackCard que ya tienes no se vuelve a dar ni a tocar en sobres
--     (scenes/bazaar.lua y el buy_pack del servidor).
local T = require("ui.theme")
local VW = require("ui.ventana")
local g = love.graphics

local M = {}
M.CARD = "s4_jester"
M.AMIGOS = 10          -- amistad necesaria para que te dé su carta

-- Cada nodo: t = lo que dice Milo, o = respuestas {texto, ir a, f = cambio de amistad}. "_menu" vuelve a los temas.
-- Texto con su tono y caritas (:3 :P c: ;3 :v :l).
local D = {
    -- temas -----------------------------------------------------------------------------------------------------------------
    hola = {t = "¿Me buscabas, cielo? :3 Siéntate, siéntate, que aquí arriba se está de lujo.", o = {
        {"Vengo a charlar un rato", "charla", f = 1}, {"¿Qué haces ahí sentado?", "sentado"}, {"Nada, pasaba por aquí", "pasaba"}}},
    sentado = {t = "Vigilar el menú. Alguien tiene que hacerlo, ¿no? Además desde la R se ve todo el castillo c:", o = {
        {"¿Y no te aburres?", "aburre"}, {"Tiene sentido", "_menu", f = 1}}},
    aburre = {t = "A veces... pero entonces llega alguien como tú y se me pasa :P", o = {{"Ay, qué mono", "_menu", f = 1}, {"Ya, claro", "_menu"}}},
    pasaba = {t = "Pues ya que pasas, quédate un ratito. No muerdo... mucho ;3", o = {{"Vale, un ratito", "_menu", f = 1}, {"Mejor otro día", "_adios"}}},
    charla = {t = "¡Bien! Me encanta charlar. ¿De qué hablamos? c:", o = {}},

    -- él ----------------------------------------------------------------------------------------------------------------------
    el = {t = "¿De mí? Uy, eso es un tema muy largo y muy interesante :3 ¿Qué quieres saber?", o = {
        {"¿De dónde vienes?", "origen"}, {"¿Por qué eres bufón?", "bufon"}, {"¿Y esa rosa?", "rosa"}, {"Tus cascabeles suenan mucho", "cascabeles"}}},
    origen = {t = "Nací en un pueblito al pie del castillo. Mi madre cosía trajes para la corte y yo me probaba todos a escondidas :P", o = {
        {"¿Y te pillaban?", "pillado"}, {"¡Por eso vistes tan bien!", "viste", f = 1}}},
    pillado = {t = "Siempre. Un día me pilló la mismísima reina... y en vez de echarme, se rió. Al día siguiente ya era bufón de la corte :v", o = {
        {"Qué historia más bonita", "_menu", f = 1}, {"¿La reina sigue por aquí?", "reina"}}},
    reina = {t = "Ya no... Se fue hace muchos inviernos. Desde entonces el castillo está más callado :l Por eso me gusta tanto que venga gente.", o = {
        {"Lo siento mucho, Milo", "reina2", f = 2}, {"Bueno, eso fue hace mucho", "reina3", f = -1}}},
    reina2 = {t = "Gracias, cielo. De verdad c: Ella decía que la risa es la única magia que no se gasta. Yo intento hacerle caso.", o = {{"Y lo consigues", "_menu", f = 1}}},
    reina3 = {t = "Ya... ya sé. Pero hay cosas que no se pasan con el tiempo, ¿sabes? :l", o = {{"Perdona, no quería...", "_menu", f = 1}, {"Vale", "_menu"}}},
    viste = {t = "¿Verdad que sí? Este jubón lo diseñé yo. Los rombos dorados fueron idea mía, no dejes que nadie te diga lo contrario ;3", o = {
        {"Te queda genial", "_menu", f = 1}, {"Es un poco chillón", "chillon"}}},
    chillon = {t = "¿CHILLÓN? Es ELEGANTE. Con personalidad. Hmpf :l", o = {{"Vale, vale, es elegante", "_menu", f = 1}, {"Chillón", "_menu", f = -1}}},
    bufon = {t = "Porque alguien tiene que hacer reír a los reyes, y a mí se me da de miedo :P Bueno, y porque el traje es monísimo.", o = {
        {"¿Qué es lo más gracioso que has hecho?", "gracioso"}, {"¿No es un trabajo duro?", "duro"}}},
    gracioso = {t = "Una vez cambié todas las cartas del rey por cartas de cocina. Jugó tres manos con una receta de tarta antes de darse cuenta :v", o = {
        {"JAJAJA", "_menu", f = 1}, {"Qué cruel", "_menu"}}},
    duro = {t = "A veces. Hacer reír cuando tú estás triste cuesta... pero cuando alguien se ríe de verdad, se me olvida todo c:", o = {
        {"Eres más profundo de lo que parece", "profundo", f = 2}, {"Pues no te pongas triste", "_menu"}}},
    profundo = {t = "Shhh, no se lo digas a nadie. Tengo una reputación de cabeza hueca que mantener ;3", o = {{"Tu secreto está a salvo", "_menu", f = 1}}},
    rosa = {t = "Es de un rosal que hay en el jardín de la torre. Cada mañana cojo una. Si se marchita antes de la noche, mala suerte en las cartas :3", o = {
        {"¿Y si no se marchita?", "rosa2"}, {"Eres un poco supersticioso, ¿no?", "supers"}}},
    rosa2 = {t = "¡Entonces toca jugar toda la noche! Hoy aguanta preciosa, así que ya sabes lo que significa c:", o = {{"¡A jugar!", "_menu", f = 1}}},
    supers = {t = "¿Un poco? Muchísimo. Nunca barajo con la izquierda, nunca juego un siete en martes y nunca, NUNCA, me quito el gorro :v", o = {
        {"¿Qué pasa si te quitas el gorro?", "gorro"}, {"Me parece justo", "_menu", f = 1}}},
    gorro = {t = "Que se me ve el pelo aplastado. Y eso es una catástrofe mucho peor que perder una partida :P", o = {{"JAJAJA vale", "_menu", f = 1}}},
    cascabeles = {t = "¡Es su trabajo! Si no suenan, nadie sabe que he llegado. Y yo quiero que todo el mundo sepa que he llegado ;3", o = {
        {"Pues lo consigues", "_menu", f = 1}, {"¿Nunca te los quitas?", "cascabeles2"}}},
    cascabeles2 = {t = "Solo para dormir. Si no, me despierto cada vez que me doy la vuelta. Una vez desperté a toda la guardia :l", o = {{"Pobres guardias", "_menu"}}},

    -- el juego ----------------------------------------------------------------------------------------------------------------
    juego = {t = "¡Mi tema favorito! Las cartas lo son todo en Vesperial. ¿Qué te pica la curiosidad? c:", o = {
        {"¿Cuál es tu palo favorito?", "palo"}, {"¿Algún consejo para jugar?", "consejo"}, {"¿Qué es el Ojo del Vesperal?", "ojo"}, {"¿Me ganarías una partida?", "reto"}}},
    palo = {t = "Las Estrellas, obvio. Brillan, son bonitas y se lucen. Como yo :3 ¿Y el tuyo?", o = {
        {"Las Lunas", "palo_l", f = 1}, {"Los Soles", "palo_s", f = 1}, {"Las Estrellas, como tú", "palo_e", f = 2}, {"Ninguno, todos son iguales", "palo_n"}}},
    palo_l = {t = "Ooh, misterioso. Te pega, tienes cara de guardar secretos ;3", o = {{"Puede ser...", "_menu"}}},
    palo_s = {t = "¡Mucha energía! Me gusta la gente que juega con ganas c:", o = {{"¡Siempre!", "_menu"}}},
    palo_e = {t = "¡LO SABÍA! Tienes un gusto excelente, cielo :3", o = {{"Lo sé", "_menu"}}},
    palo_n = {t = "¿Iguales? Que no te oigan las cartas, que son muy sensibles :v", o = {{"Perdón, cartas", "_menu", f = 1}}},
    consejo = {t = "Uno de verdad: no gastes todo el maná al principio. Las partidas largas se ganan guardando una sorpresa para el final ;3", o = {
        {"¿Otro?", "consejo2"}, {"Gracias, Milo", "_menu", f = 1}}},
    consejo2 = {t = "Fíjate en las combinaciones de póker de tu fila. Una escalera a tiempo vale más que tres criaturas sueltas c:", o = {
        {"¿Y otro más?", "consejo3"}, {"Me lo apunto", "_menu", f = 1}}},
    consejo3 = {t = "El último y el más importante: diviértete. Si te enfadas, juegas peor. Palabra de bufón :P", o = {{"Palabra de bufón", "_menu", f = 1}}},
    ojo = {t = "Dicen que es el ojo de la noche, que mira cada partida y recuerda cada jugada. Yo creo que solo es muy cotilla :v", o = {
        {"¿Te da miedo?", "ojo2"}, {"Como tú", "ojo3"}}},
    ojo2 = {t = "Un poquito... Cuando juego mal, juraría que parpadea. Como diciendo «ay, Milo» :l", o = {{"Seguro que no", "_menu", f = 1}}},
    ojo3 = {t = "¡Oye! Yo no soy cotilla, soy... bien informado ;3", o = {{"Claro, claro", "_menu"}}},
    reto = {t = "¿Ganarte? Cielo, yo soy el que te ha enseñado. Pero te dejaría ganar una vez, porque me caes bien :P", o = {
        {"No necesito que me dejes", "reto2", f = 1}, {"Trato hecho", "_menu"}}},
    reto2 = {t = "Uyyy, con carácter. Me gusta. Pues a ver si es verdad c:", o = {{"Ya verás", "_menu"}}},

    -- la noche y el castillo --------------------------------------------------------------------------------------------------
    noche = {t = "La noche es mi hora. Todo el castillo duerme menos yo... y las cartas ;3", o = {
        {"¿No duermes nunca?", "duerme"}, {"¿Qué haces de noche?", "noche2"}, {"¿Te sientes solo?", "solo"}}},
    duerme = {t = "Sí, pero poquito. Dormir es aburrido y me pierdo cosas. Como esta conversación :3", o = {{"Ay, Milo", "_menu", f = 1}}},
    noche2 = {t = "Barajo, practico trucos, hablo con la luna... y espero a que alguien venga a jugar c:", o = {{"¿Hablas con la luna?", "luna"}, {"Qué plan", "_menu"}}},
    luna = {t = "Claro. Nunca contesta, pero escucha muy bien. Como tú ahora mismo :P", o = {{"Yo sí contesto", "luna2", f = 1}}},
    luna2 = {t = "Por eso me gustas más que la luna ;3 No se lo digas, que se pone celosa.", o = {{"Será nuestro secreto", "_menu", f = 1}}},
    solo = {t = "...A veces. El castillo es muy grande para un bufón solo. Pero luego vienes tú y ya no tanto c:", o = {
        {"Puedes contar conmigo", "solo2", f = 2}, {"Pues búscate amigos", "solo3", f = -1}}},
    solo2 = {t = "...Eso ha sido muy bonito. Me lo guardo, ¿vale? :3", o = {{"Vale", "_menu", f = 1}}},
    solo3 = {t = "Ya... en eso estoy. Contigo, por ejemplo. Aunque me lo pones difícil :l", o = {{"Era broma, Milo", "_menu", f = 1}, {"Ya", "_menu"}}},

    -- tú ----------------------------------------------------------------------------------------------------------------------
    tu = {t = "¡Ahora te toca a ti! Siempre hablo yo. ¿Qué tal estás, cielo? c:", o = {
        {"Muy bien, gracias", "tu_bien", f = 1}, {"Regular...", "tu_reg", f = 1}, {"Cansado", "tu_cans", f = 1}, {"¿Y a ti qué te importa?", "tu_mal", f = -2}}},
    tu_bien = {t = "¡Me alegro muchísimo! Se te nota, tienes cara de buena racha :3", o = {{"¡Gracias!", "_menu"}}},
    tu_reg = {t = "Vaya... Pues quédate un rato conmigo, que yo de animar sé un montón. Mira: ¿por qué el As nunca miente? Porque siempre va de frente :v", o = {
        {"JAJA qué malo", "tu_reg2", f = 1}, {"Gracias, Milo", "_menu", f = 1}}},
    tu_reg2 = {t = "¡Pero te has reído! Misión cumplida c:", o = {{"Misión cumplida", "_menu"}}},
    tu_cans = {t = "Pues descansa un poquito, ¿eh? Las cartas no se van a ir a ningún sitio. Yo tampoco ;3", o = {{"Gracias por cuidarme", "_menu", f = 1}}},
    tu_mal = {t = "...Vale. Solo preguntaba :l", o = {{"Perdona, mal día", "tu_perd", f = 2}, {"Pues no preguntes", "_menu", f = -1}}},
    tu_perd = {t = "No pasa nada, cielo. Todos tenemos días así. Para eso estoy yo c:", o = {{"Gracias", "_menu"}}},

    -- gustos ------------------------------------------------------------------------------------------------------------------
    gustos = {t = "¿Mis gustos? Uy, tengo muchos. Pregunta, pregunta :3", o = {
        {"¿Tu comida favorita?", "comida"}, {"¿Qué música te gusta?", "musica"}, {"¿Tienes algún sueño?", "sueno"}, {"¿Qué te da miedo?", "miedo"}}},
    comida = {t = "El queso. Sin dudarlo. Por eso a la gente que me cae bien la llamo quesito :P", o = {
        {"¿Yo soy un quesito?", "quesito"}, {"Qué raro eres", "_menu"}}},
    quesito = {t = "El mejor quesito del castillo. Curado y todo ;3", o = {{"Lo acepto con honor", "_menu", f = 1}}},
    musica = {t = "Las baladas de laúd. Me sé todas, aunque canto fatal. El cocinero dice que espanto a los ratones :v", o = {
        {"Cántame una", "canta"}, {"Seguro que no cantas tan mal", "_menu", f = 1}}},
    canta = {t = "♪ La la la, la reina y el bufón, se jugaron el corazón ♪ ...Vale, ya paro. Qué vergüenza :l", o = {
        {"¡Ha sido precioso!", "_menu", f = 2}, {"Sí, mejor para", "_menu", f = -1}}},
    sueno = {t = "Ser el mejor jugador de cartas de todos los reinos. Y tener mi propia torre. Con un rosal entero para mí c:", o = {
        {"Lo conseguirás", "sueno2", f = 1}, {"¿Y el tuyo de verdad?", "sueno3"}}},
    sueno2 = {t = "¿Tú crees? ...Gracias. Nadie me lo había dicho nunca :3", o = {{"Pues ya te lo digo yo", "_menu", f = 1}}},
    sueno3 = {t = "...Que alguien se acuerde de mí cuando no estoy delante. Ya está, ya lo he dicho. No te rías :l", o = {
        {"Yo me acordaré de ti", "sueno4", f = 2}, {"Qué cursi", "_menu", f = -1}}},
    sueno4 = {t = "...Vale. Me lo creo. No me hagas quedar mal, ¿eh? c:", o = {{"Prometido", "_menu", f = 1}}},
    miedo = {t = "Las arañas. Y las partidas en Muerte súbita. Y quedarme sin rosas. Y... vale, me da miedo un montón de cosas :v", o = {
        {"Eres valiente igual", "_menu", f = 1}, {"¿Arañas? JAJA", "arana"}}},
    arana = {t = "¡No te rías! Tienen OCHO patas. ¿Para qué quiere nadie ocho patas? Es sospechoso :l", o = {{"Muy sospechoso", "_menu", f = 1}}},

    -- la carta ----------------------------------------------------------------------------------------------------------------
    carta = {t = "¿Mi carta? Ay... esa carta es muy especial para mí. Solo se la daría a un amigo de verdad ;3", o = {
        {"¿Y somos amigos?", "_amigos"}, {"Lo entiendo", "_menu", f = 1}}},
    poco = {t = "Todavía no... Me caes bien, pero aún nos estamos conociendo. Hablemos un poco más, ¿vale? c:", o = {{"Vale", "_menu"}}},
    casi = {t = "Casi, casi... Un poquito más y ya está. Me lo estás poniendo muy fácil :3", o = {{"Pues sigamos hablando", "_menu", f = 1}}},
    amigos = {t = "...¿Sabes qué? Sí. Eres mi amigo. Y a los amigos se les da lo mejor que uno tiene. Toma, cielo, mi carta. Cuídala :3", o = {{"Gracias, Milo. La cuidaré", "_give"}}},
    tienes = {t = "Ya tienes mi carta, tonto. Y a mí también, que no se te olvide c:", o = {{"No se me olvida", "_menu"}}},
    online = {t = "Aquí en el online mi carta no la puedo dar, cielo. Ven a verme al juego normal y hablamos ;3", o = {{"Vale", "_menu"}}},
    enfadado = {t = "Hmpf. Hoy no me apetece mucho hablar contigo :l Prueba a ser más majo, ¿eh?", o = {{"Lo siento, Milo", "_menu", f = 2}, {"Vale", "_adios"}}},
}
-- temas del «menú» de la charla
local TOPICS = {
    {"Háblame de ti", "el"}, {"Hablemos del juego", "juego"}, {"¿Cómo son tus noches?", "noche"},
    {"Pregúntame algo", "tu"}, {"¿Qué cosas te gustan?", "gustos"}, {"¿Me das tu carta?", "carta"}, {"Adiós, Milo", "_adios"},
}
local MENU_LINES = {"¿De qué más hablamos? c:", "Cuéntame, cuéntame :3", "¿Y ahora qué? ;3", "Me encanta hablar contigo c:"}
M.D, M.TOPICS = D, TOPICS

local function mem(app)
    local d = app.data
    d.milo = d.milo or {}
    d.milo.amistad = d.milo.amistad or 0
    return d.milo
end
local function have(app)
    local col = app.data and app.data.collection
    return col ~= nil and (col[M.CARD] or 0) > 0
end
function M.friendship(app) return mem(app).amistad end

local function give(app, st)
    if have(app) or app.mode == "online" then return end
    app.data.collection = app.data.collection or {}
    app.data.collection[M.CARD] = 1
    pcall(function() app:save() end)
    st.gift = app.t
    app:play("rare"); app:play("chord", 1.2)
end

function M.open(app, rect)
    if app.modal or app.guide then return false end
    local mm = mem(app)
    local st = {tt = app.t, rect = rect}
    local text, opts
    local function set(id)
        if id == "_menu" then
            local k = love.math.random(#MENU_LINES)
            text = MENU_LINES[k]
            opts = TOPICS
        elseif id == "_amigos" then
            if have(app) then return set("tienes")
            elseif app.mode == "online" then return set("online")
            elseif mm.amistad >= M.AMIGOS then return set("amigos")
            elseif mm.amistad >= M.AMIGOS - 3 then return set("casi")
            else return set("poco") end
        else
            local n = D[id]
            text = n.t
            opts = (#n.o > 0) and n.o or TOPICS
            if id == "carta" and have(app) then return set("tienes") end
        end
        st.node = id
        st.tt = app.t
    end
    set(mm.amistad <= -4 and "enfadado" or (mm.hablado and "_menu" or "hola"))
    if mm.hablado and st.node == "_menu" then text = "¡Hola otra vez, quesito! :3 ¿De qué hablamos hoy?" end
    mm.hablado = true
    local m = {milochat = true}
    local function close()
        if app.modal == m then app.modal = nil end
        pcall(function() app:save() end)
    end
    m.close = close
    m.outside = function() if not st.gift then close() end end
    m.draw = function()
        local ml = require("ui.sello").menuLogo
        local hx, hy, hw, hh = M.hitRect(ml)
        if not hx then hx, hy, hw, hh = T.W / 2 + 90, 30, 130, 120 end
        if st.gift then
            local k = math.min(1, (app.t - st.gift) / .6)
            local e = 1 - (1 - k) ^ 3
            VW.dim(app, .55)
            T.glow(T.W / 2, T.H / 2 - 20, 300 * e + 40, {1, .55, .85}, .35 * e)
            local V = require("ui.cardview")
            V.card(M.CARD, false, T.W / 2, T.H / 2 - 30 + (1 - e) * 60, 250 * (.6 + .4 * e), {alpha = e, face = "enamorada", eager = true, shadow = true})
            T.text("¡Milo te da su carta!", 0, T.H / 2 + 175, "display", 30, T.gold, T.W, "center", e)
            if k >= 1 then
                VW.button(app, "milo_gift_ok", "Guardar en el álbum", T.W / 2 - 130, T.H / 2 + 222, 260, 46, function()
                    st.gift = nil
                    if app.notify then app:notify("Nueva carta en tu álbum: Milo", T.gold) end
                    set("_menu"); text = "Ahora una parte de mí va contigo a todas las partidas :3"
                end)
            end
            return
        end
        -- bocadillo a la derecha de Milo (o a la izquierda si no cabe)
        -- a la derecha del logo, sobre las nubes (sin tapar el logo ni los botones del menú)
        local logoR = ml and (ml.cx + ml.w * ml.s / 2) or (hx + hw)
        local bx = math.max(hx + hw + 14, logoR + 10)
        local bw = math.min(360, T.W - 12 - bx)
        if bw < 260 then bw = 300; bx = T.W - 12 - bw end
        local by = math.max(14, hy + 6)
        local n = math.floor((app.t - st.tt) * 48)
        local shown = text
        local len = utf8 and utf8.len(text) or #text
        local typing = utf8 and n < len
        if typing then shown = text:sub(1, (utf8.offset(text, n + 1) or (#text + 1)) - 1) end
        local nl, lh = T.lines(text, "body", 16, bw - 32)
        local bh = 44 + nl * lh
        T.rrect(bx + 4, by + 5, bw, bh, 14, {0, 0, 0}, .35)
        T.rrect(bx, by, bw, bh, 14, {.16, .08, .2}, .94)
        g.setLineWidth(2); T.color({1, .62, .85}, .8); g.rectangle("line", bx, by, bw, bh, 14, 14); g.setLineWidth(1)
        -- piquito hacia Milo
        local tipX = bx < hx and bx + bw or bx   -- (si el bocadillo está lejos de Milo, el piquito apunta igual hacia él)
        local dir = bx < hx and 1 or -1
        T.color({.16, .08, .2}, .94)
        g.polygon("fill", tipX, by + 26, tipX + dir * 14, by + 34, tipX, by + 42)
        T.text("Milo", bx + 16, by + 10, "bold", 15, {1, .65, .88}, 200, "left")
        local hearts = math.max(0, math.min(M.AMIGOS, mm.amistad))
        T.text(have(app) and "amigos <3" or (hearts .. "/" .. M.AMIGOS .. " <3"), bx + bw - 116, by + 10, "bold", 13, {1, .5, .75}, 100, "right")
        T.text(shown, bx + 16, by + 32, "body", 16, T.paper, bw - 32, "left")
        -- respuestas, como en un chat
        if not typing then
            local oy = by + bh + 10
            for i, o in ipairs(opts) do
                VW.button(app, "milo_opt" .. i, o[1], bx + 16, oy, bw - 16, 32, function()
                    if o.f then
                        mm.amistad = math.max(-6, math.min(M.AMIGOS + 5, mm.amistad + o.f))
                        if o.f > 0 then app:play("tap", 1.2) end
                    end
                    if o[2] == "_adios" then
                        text, opts, st.tt = "¡Hasta luego, quesito! Vuelve pronto :3", {{"Hasta luego", "_cerrar"}}, app.t
                    elseif o[2] == "_cerrar" then close()
                    elseif o[2] == "_give" then give(app, st)
                    else set(o[2]); app:play("tap") end
                end, {style = "ghost", size = 13})
                oy = oy + 37
            end
        else
            -- clic para terminar de escribir
            T.hit(app, bx, by, bw, bh, function() st.tt = app.t - 99 end, "milo_skip")
        end
    end
    app.modal = m
    app:play("tap")
    return true
end

-- Zona de Milo sobre el logo (fracciones del logo recortado: Milo sentado encima de la R)
M.HIT = {x0 = .60, x1 = .82, y0 = 0, y1 = .52}
function M.hitRect(ml)
    if not ml then return nil end
    local w, h = ml.w * ml.s, ml.h * ml.s
    local x0, y0 = ml.cx - w / 2, ml.cy - h / 2
    return x0 + w * M.HIT.x0, y0 + h * M.HIT.y0, w * (M.HIT.x1 - M.HIT.x0), h * (M.HIT.y1 - M.HIT.y0)
end

return M
