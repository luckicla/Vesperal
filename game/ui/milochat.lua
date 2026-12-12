-- Hablar con Milo en el menú (scenes/menu.lua): se le pulsa sentado en la R del logo y se queda ahí, con un bocadillo al lado y
-- tus respuestas debajo, como un chat (sin ventanas: el menú sigue a la vista). Clic fuera o Esc: se despide y se cierra.
--   * Conversación de ligue con muchas ramas (él, el amor, la corte, las cartas, la noche, tú, música, sueños, miedos...).
--     Milo es coqueto y le gustan los chicos; todo en tono de piropo y romance, nada subido de tono.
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
    -- saludo ----------------------------------------------------------------------------------------------------------------
    hola = {t = "Vaya, vaya... ¿y este quesito que viene a buscarme? :3 Siéntate aquí conmigo, que en la R hay sitio para dos... si nos apretamos un poquito ;3", o = {
        {"Vengo a charlar contigo", "charla", f = 1}, {"¿Qué haces ahí sentado?", "sentado"}, {"Nada, pasaba por aquí", "pasaba"}}},
    sentado = {t = "Esperar a que alguien guapo suba a hacerme compañía. Desde aquí arriba se ve todo... y tú tienes muy buenas vistas :P", o = {
        {"¿Me estás llamando guapo?", "guapo"}, {"Qué directo eres", "directo"}}},
    guapo = {t = "Te lo estoy llamando y te lo estoy diciendo. Guapo. ¿Ves? Otra vez :3", o = {{"Para, que me sonrojo", "_menu", f = 2}, {"Ya, ya", "_menu"}}},
    directo = {t = "La vida es corta y las partidas, más. Si algo me gusta, lo digo :)", o = {{"Me parece bien", "_menu", f = 1}, {"Ten cuidado", "cuidado"}}},
    cuidado = {t = "¿Cuidado? Cielo, soy bufón: tropezar con gracia es mi especialidad ;3", o = {{"JAJA vale", "_menu", f = 1}}},
    pasaba = {t = "¿Solo pasabas? :( Qué pena... Con lo bien que te queda pararte un ratito conmigo.", o = {{"Bueno, un ratito", "_menu", f = 1}, {"Mejor otro día", "_adios"}}},
    charla = {t = "¡Bien! Hablar contigo es mi plan favorito de la noche. Bueno, el segundo. El primero es que me sigas mirando así :P", o = {}},

    -- él ----------------------------------------------------------------------------------------------------------------------
    el = {t = "¿Quieres saber cosas de mí? Uy, eso me encanta :3 Pregunta lo que quieras, que hoy estoy de buenas.", o = {
        {"¿De dónde vienes?", "origen"}, {"¿Por qué eres bufón?", "bufon"}, {"¿Y esa rosa?", "rosa"}, {"Tus cascabeles suenan mucho", "cascabeles"}}},
    origen = {t = "De un pueblito al pie del castillo. Mi madre cosía trajes para la corte y yo me los probaba todos a escondidas :P", o = {
        {"¿Y te pillaban?", "pillado"}, {"¡Por eso vistes tan bien!", "viste", f = 1}}},
    pillado = {t = "Siempre. Un día me pilló la mismísima reina con su vestido de gala puesto... Se rió tanto que al día siguiente ya era bufón de la corte :v", o = {
        {"Qué historia más bonita", "_menu", f = 1}, {"¿La reina sigue por aquí?", "reina"}}},
    reina = {t = "Ya no... Se fue hace muchos inviernos :( Desde entonces el castillo está muy callado. Por eso me gusta tanto que vengas.", o = {
        {"Lo siento mucho, Milo", "reina2", f = 2}, {"Bueno, eso fue hace mucho", "reina3", f = -1}}},
    reina2 = {t = "Gracias, cielo. De verdad :) Ella decía que la risa es la única magia que no se gasta. Yo intento hacerle caso... y contigo es facilísimo.", o = {{"Y lo consigues", "_menu", f = 1}}},
    reina3 = {t = "Ya... Pero hay cosas que no se pasan con el tiempo, ¿sabes? :(", o = {{"Perdona, no quería...", "_menu", f = 1}, {"Vale", "_menu"}}},
    viste = {t = "¿Verdad? Este jubón lo diseñé yo. Se abrocha con doce botones... aunque nunca nadie ha tenido paciencia para contarlos ;3", o = {
        {"¡Milo!", "viste2", f = 1}, {"Es un poco chillón", "chillon"}}},
    viste2 = {t = "¿Qué pasa? Hablaba de los botones. ¿En qué estabas pensando tú, eh? :P", o = {{"Ya, claro...", "_menu", f = 1}}},
    chillon = {t = "¿CHILLÓN? Es ELEGANTE. Hmpf :l Pues que sepas que a los chicos de la guardia les encanta.", o = {{"Vale, vale, es elegante", "_menu", f = 1}, {"Chillón", "_menu", f = -1}}},
    bufon = {t = "Porque alguien tiene que hacer sonreír a la gente bonita. Mira, ya estás sonriendo :3", o = {
        {"¿Qué es lo más gracioso que has hecho?", "gracioso"}, {"¿No es un trabajo duro?", "duro"}}},
    gracioso = {t = "Cambié todas las cartas del rey por recetas de cocina. Jugó tres manos con una tarta de manzana antes de darse cuenta :v", o = {
        {"JAJAJA", "_menu", f = 1}, {"Qué cruel", "_menu"}}},
    duro = {t = "A veces. Hacer reír cuando tú estás triste cuesta :( Pero cuando alguien se ríe de verdad conmigo... se me olvida todo c:", o = {
        {"Eres más profundo de lo que parece", "profundo", f = 2}, {"Pues no te pongas triste", "_menu"}}},
    profundo = {t = "Shhh, no lo digas muy alto. Tengo fama de cabeza hueca y guapa, y solo quiero perder la primera parte ;3", o = {{"Tu secreto está a salvo", "_menu", f = 1}}},
    rosa = {t = "Es del rosal de la torre. Cojo una cada noche por si me cruzo con alguien que se la merezca... ¿La quieres? :3", o = {
        {"¿Para mí?", "rosa2", f = 1}, {"Eres un poco supersticioso, ¿no?", "supers"}}},
    rosa2 = {t = "Bueno... te la presto. Si vuelves mañana, te la doy de verdad ;3 Así me aseguro de que vuelves.", o = {{"Trato hecho", "_menu", f = 1}}},
    supers = {t = "¿Un poco? Muchísimo. Nunca barajo con la izquierda, nunca juego un siete en martes y nunca, NUNCA, me quito el gorro :v", o = {
        {"¿Qué pasa si te quitas el gorro?", "gorro"}, {"Me parece justo", "_menu", f = 1}}},
    gorro = {t = "Que se me ve el pelo aplastado. Y no pienso dejar que me veas así hasta la tercera cita por lo menos :P", o = {{"¿Tercera cita?", "gorro2", f = 1}, {"JAJA vale", "_menu"}}},
    gorro2 = {t = "Uy, ¿he dicho cita? Lapsus. Lapsus de bufón :3 ...Aunque a la tercera ya me quito el gorro. Y lo que haga falta.", o = {{"A mí tampoco", "_menu", f = 2}, {"Ya, lapsus", "_menu"}}},
    cascabeles = {t = "¡Es su trabajo! Así todo el mundo sabe cuándo llego. Y tú ahora sabrás cuándo estoy cerca ;3", o = {
        {"Pues lo consigues", "_menu", f = 1}, {"¿Nunca te los quitas?", "cascabeles2"}}},
    cascabeles2 = {t = "Solo para dormir. Una vez me di la vuelta en la cama y desperté a toda la guardia. Los chicos no me dejaron en paz en una semana :v", o = {{"Pobres guardias", "_menu"}}},

    -- el amor (rama de ligue) -------------------------------------------------------------------------------------------------
    amor = {t = "¿El amor? Uy, mi tema favorito después de mí mismo :3 ¿Qué quieres saber?", o = {
        {"¿Tienes pareja?", "pareja"}, {"¿Qué tipo de chico te gusta?", "tipo"}, {"¿Te has enamorado alguna vez?", "enamorado"}, {"¿Estás ligando conmigo?", "ligando"}}},
    pareja = {t = "Nop. Soltero y entero :) Los chicos del castillo son muy guapos pero muy aburridos. Juegan a las cartas sin gracia.", o = {
        {"Yo juego con mucha gracia", "pareja2", f = 1}, {"Ya encontrarás a alguien", "pareja3"}}},
    pareja2 = {t = "¿Ah, sí? Pues habrá que comprobarlo... muy de cerca. Y sin prisas ;3", o = {{"Cuando quieras", "_menu", f = 2}, {"Era broma", "_menu"}}},
    pareja3 = {t = "Eso espero... A lo mejor ya lo he encontrado y no me he dado cuenta. O sí. Quién sabe :P", o = {{"¿Lo dices por mí?", "ligando"}, {"Quién sabe", "_menu"}}},
    tipo = {t = "Me gustan los chicos que me hacen reír, que tienen buenas manos... para las cartas, ¿eh? Y que no se asustan de mis cascabeles c:", o = {
        {"Eso me describe bastante", "tipo2", f = 1}, {"Pides mucho", "tipo3"}}},
    tipo2 = {t = "Ya me había dado cuenta, ya... :3 Por eso estás aquí sentado y no otro.", o = {{"Qué suerte la mía", "_menu", f = 2}}},
    tipo3 = {t = "¿Mucho? Soy un bufón de corte, cielo. Yo merezco un príncipe. O como mínimo alguien que me traiga queso :v", o = {{"Te traeré queso", "_menu", f = 1}, {"Vale, vale", "_menu"}}},
    enamorado = {t = "Una vez. De un trovador que pasó por el castillo. Me cantó una balada, se llevó mi rosa... y no volvió nunca :(", o = {
        {"Él se lo perdió", "enamorado2", f = 2}, {"Qué triste", "enamorado3", f = 1}}},
    enamorado2 = {t = "...¿Sabes que eso es justo lo que necesitaba oír? Gracias, cielo :) Tú no te llevarías mi rosa sin volver, ¿verdad?", o = {{"Nunca", "_menu", f = 2}, {"Depende de la rosa", "_menu"}}},
    enamorado3 = {t = "Ya... Pero aprendí una cosa: a los que valen la pena se les nota en cómo te escuchan. Como tú ahora c:", o = {{"Te escucho siempre", "_menu", f = 1}}},
    ligando = {t = "¿Yo? ¿Ligando? ...Pues claro que estoy ligando contigo, ¿no se nota? Llevo toda la conversación tirándote los tejos :P", o = {
        {"Se nota, y me gusta", "ligando2", f = 2}, {"Un poco sí", "ligando3", f = 1}, {"Para, Milo", "ligando4"}}},
    ligando2 = {t = "AY. Vale. No me lo esperaba tan fácil. Ahora me he puesto rojo yo... y no solo en la cara :3", o = {{"Estás muy mono así", "_menu", f = 2}}},
    ligando3 = {t = "¿Un poco? Pues habrá que esforzarse más ;3 Prepárate.", o = {{"Estoy preparado", "_menu", f = 1}}},
    ligando4 = {t = "Vale, vale, ya paro :( Pero que conste que eres tú el que es muy fácil de piropear.", o = {{"Bueno, sigue un poco", "_menu", f = 1}, {"Vale", "_menu"}}},

    -- el juego ----------------------------------------------------------------------------------------------------------------
    juego = {t = "¡Las cartas! Mi segunda pasión. La primera ya sabes cuál es... hablar contigo ;3 ¿Qué quieres saber?", o = {
        {"¿Cuál es tu palo favorito?", "palo"}, {"¿Algún consejo para jugar?", "consejo"}, {"¿Qué es el Ojo del Vesperal?", "ojo"}, {"¿Me ganarías una partida?", "reto"}}},
    palo = {t = "Las Estrellas, obvio. Brillan, son bonitas y les encanta lucirse. Como yo :3 ¿Y el tuyo?", o = {
        {"Las Lunas", "palo_l", f = 1}, {"Los Soles", "palo_s", f = 1}, {"Las Estrellas, como tú", "palo_e", f = 2}, {"Ninguno, todos son iguales", "palo_n"}}},
    palo_l = {t = "Ooh, misterioso. Te pega, tienes cara de guardar secretos... y de que me apetezca descubrirlos ;3", o = {{"Puede ser...", "_menu"}}},
    palo_s = {t = "¡Mucha energía! Me gustan los chicos que juegan con ganas :)", o = {{"¡Siempre!", "_menu"}}},
    palo_e = {t = "¡LO SABÍA! Tienes un gusto excelente. Para las cartas y para los bufones :3", o = {{"Lo sé", "_menu"}}},
    palo_n = {t = "¿Iguales? Que no te oigan las cartas, que son muy sensibles. Como yo :(", o = {{"Perdón, cartas. Y perdón, Milo", "_menu", f = 1}}},
    consejo = {t = "Uno de verdad: no gastes todo al principio. Las mejores cosas se disfrutan despacio, cielo. En las cartas y en todo ;3", o = {
        {"¿Otro?", "consejo2"}, {"Gracias, Milo", "_menu", f = 1}}},
    consejo2 = {t = "Fíjate en las combinaciones de póker de tu fila. Una escalera a tiempo vale más que tres criaturas sueltas c:", o = {
        {"¿Y otro más?", "consejo3"}, {"Me lo apunto", "_menu", f = 1}}},
    consejo3 = {t = "El último y el más importante: diviértete. Y si pierdes, ven aquí, que yo te consuelo. Tengo mis métodos :P", o = {{"Lo haré", "_menu", f = 1}}},
    ojo = {t = "Dicen que es el ojo de la noche, que mira cada partida. Yo creo que solo es un cotilla. Ahora mismo nos está mirando, ¿eh? :v", o = {
        {"¿Te da miedo?", "ojo2"}, {"Que mire", "ojo3", f = 1}}},
    ojo2 = {t = "Un poquito... Cuando juego mal, juraría que parpadea. Como diciendo «ay, Milo» :l", o = {{"Seguro que no", "_menu", f = 1}}},
    ojo3 = {t = "¡Uy! Qué atrevido. Me gusta :3 Que mire y que se muera de envidia.", o = {{"Exacto", "_menu"}}},
    reto = {t = "¿Ganarte? Cielo, yo te he enseñado. Pero te dejaría ganar... a cambio de una cita :P", o = {
        {"No necesito que me dejes", "reto2", f = 1}, {"Acepto la cita", "reto3", f = 2}}},
    reto2 = {t = "Uyyy, con carácter. Me gustan los chicos que no se dejan ganar... me gusta más cuando al final sí ;3", o = {{"Ya verás", "_menu"}}},
    reto3 = {t = "¿S-sí? Ay. Vale. Eh... no pensaba que fueras a decir que sí :3 Me has dejado sin chiste.", o = {{"Primera vez que pasa", "_menu", f = 1}}},

    -- la noche ----------------------------------------------------------------------------------------------------------------
    noche = {t = "La noche es mi hora. Todo el castillo duerme menos yo... y ahora tú ;3", o = {
        {"¿No duermes nunca?", "duerme"}, {"¿Qué haces de noche?", "noche2"}, {"¿Te sientes solo?", "solo"}}},
    duerme = {t = "Poquito. Dormir solo es muy aburrido, ¿sabes? Prefiero quedarme despierto contigo :3", o = {{"Ay, Milo", "_menu", f = 1}}},
    noche2 = {t = "Barajo, practico trucos, hablo con la luna... y espero a que venga a verme un chico guapo. Hoy ha habido suerte c:", o = {{"¿Hablas con la luna?", "luna"}, {"Qué plan", "_menu"}}},
    luna = {t = "Claro. Nunca contesta, pero escucha muy bien. Como tú. Aunque tú eres mucho más guapo :P", o = {{"Yo sí contesto", "luna2", f = 1}}},
    luna2 = {t = "Por eso me gustas más que la luna ;3 No se lo digas, que se pone celosa.", o = {{"Será nuestro secreto", "_menu", f = 1}}},
    solo = {t = "...A veces :( El castillo es muy grande para un bufón solo. Pero luego vienes tú y ya no tanto c:", o = {
        {"Puedes contar conmigo", "solo2", f = 2}, {"Pues búscate amigos", "solo3", f = -1}}},
    solo2 = {t = "...Eso ha sido muy bonito. Me lo guardo aquí, en el corazón. Al lado de mi rosa :3", o = {{"Me parece bien", "_menu", f = 1}}},
    solo3 = {t = "Ya... en eso estoy. Contigo, por ejemplo. Aunque me lo pones difícil :(", o = {{"Era broma, Milo", "_menu", f = 1}, {"Ya", "_menu"}}},

    -- tú ----------------------------------------------------------------------------------------------------------------------
    tu = {t = "¡Ahora te toca a ti! Siempre hablo yo. ¿Qué tal estás, guapo? :)", o = {
        {"Muy bien, gracias", "tu_bien", f = 1}, {"Regular...", "tu_reg", f = 1}, {"Cansado", "tu_cans", f = 1}, {"¿Y a ti qué te importa?", "tu_mal", f = -2}}},
    tu_bien = {t = "¡Me alegro! Se te nota en la cara... que, por cierto, es una cara estupenda :3", o = {{"¡Gracias!", "_menu"}}},
    tu_reg = {t = "Vaya :( Pues quédate conmigo, que de animar sé un montón. Mira: ¿por qué el As nunca miente? Porque siempre va de frente :v", o = {
        {"JAJA qué malo", "tu_reg2", f = 1}, {"Gracias, Milo", "_menu", f = 1}}},
    tu_reg2 = {t = "¡Pero te has reído! Y qué sonrisa más bonita, por cierto. Misión cumplida c:", o = {{"Misión cumplida", "_menu"}}},
    tu_cans = {t = "Pues apóyate un ratito en mí, que tengo el hombro libre ;3 Y si no te basta el hombro, ya buscaremos otra cosa.", o = {{"Gracias por cuidarme", "_menu", f = 1}}},
    tu_mal = {t = "...Vale. Solo preguntaba :(", o = {{"Perdona, mal día", "tu_perd", f = 2}, {"Pues no preguntes", "_menu", f = -1}}},
    tu_perd = {t = "No pasa nada, cielo. Todos tenemos días así. Para eso estoy yo :)", o = {{"Gracias", "_menu"}}},

    -- gustos ------------------------------------------------------------------------------------------------------------------
    gustos = {t = "¿Mis gustos? Uy, tengo muchos. Y uno de ellos está aquí sentado conmigo ;3 Pregunta, pregunta.", o = {
        {"¿Tu comida favorita?", "comida"}, {"¿Qué música te gusta?", "musica"}, {"¿Tienes algún sueño?", "sueno"}, {"¿Qué te da miedo?", "miedo"}}},
    comida = {t = "El queso. Sin dudarlo. Por eso a los chicos que me gustan los llamo quesito :P", o = {
        {"Me has llamado quesito antes...", "quesito", f = 1}, {"Qué raro eres", "_menu"}}},
    quesito = {t = "Ah, ¿sí? Qué casualidad... Ups, me has pillado. Y el queso, cuanto más curado, más rico, ¿lo sabías? ;3", o = {{"Te he pillado", "_menu", f = 2}}},
    musica = {t = "Las baladas de laúd. Me sé todas, aunque canto fatal. El cocinero dice que espanto a los ratones :v", o = {
        {"Cántame una", "canta"}, {"Seguro que no cantas tan mal", "_menu", f = 1}}},
    canta = {t = "La la la, el bufón y su galán, bajo la luna se besarán... Vale, ya paro. Qué vergüenza :l", o = {
        {"¡Ha sido precioso!", "_menu", f = 2}, {"Sí, mejor para", "_menu", f = -1}}},
    sueno = {t = "Ser el mejor jugador de cartas de todos los reinos. Y tener mi propia torre con un rosal entero c:", o = {
        {"Lo conseguirás", "sueno2", f = 1}, {"¿Y el tuyo de verdad?", "sueno3"}}},
    sueno2 = {t = "¿Tú crees? ...Gracias. Nadie me lo había dicho nunca :3", o = {{"Pues ya te lo digo yo", "_menu", f = 1}}},
    sueno3 = {t = "...Que alguien me lleve de paseo por los jardines y me coja de la mano sin que tenga que hacer ningún chiste. Ya está, ya lo he dicho :(", o = {
        {"Yo te llevaría", "sueno4", f = 2}, {"Qué cursi", "_menu", f = -1}}},
    sueno4 = {t = "...No digas eso si no lo piensas, que me lo creo :3 ...¿Lo piensas?", o = {{"Lo pienso", "_menu", f = 2}, {"Puede", "_menu"}}},
    miedo = {t = "Las arañas. Y la Muerte súbita. Y que te vayas y no vuelvas :( ...Lo de las arañas es lo más grave, eh.", o = {
        {"Volveré, Milo", "miedo2", f = 2}, {"¿Arañas? JAJA", "arana"}}},
    miedo2 = {t = "Más te vale :3 Te estaré esperando aquí, en mi R. Con la puerta de la torre abierta, por si acaso ;3", o = {{"Lo sé", "_menu"}}},
    arana = {t = "¡No te rías! Tienen OCHO patas. ¿Para qué quiere nadie ocho patas? Es sospechoso :l Si veo una, me tiro a tus brazos, avisado quedas.", o = {{"Te cogeré", "_menu", f = 1}}},

    -- la carta ----------------------------------------------------------------------------------------------------------------
    carta = {t = "¿Mi carta? Ay... esa carta es muy especial. Solo se la doy a alguien que me haya robado un poquito el corazón ;3", o = {
        {"¿Y yo te lo he robado?", "_amigos"}, {"Lo entiendo", "_menu", f = 1}}},
    poco = {t = "Todavía no... Me gustas, pero aún nos estamos conociendo. Sigue hablando conmigo, que vas bien :)", o = {{"Vale", "_menu"}}},
    casi = {t = "Casi, casi... Me tienes a punto. Un poquito más y caigo del todo :3", o = {{"Pues sigamos hablando", "_menu", f = 1}}},
    amigos = {t = "...Vale, me rindo. Me has robado el corazón entero. Toma, guapo, mi carta. Así me llevas contigo a todas las partidas :3", o = {{"Gracias, Milo. La cuidaré", "_give"}}},
    tienes = {t = "Ya tienes mi carta, tonto. Y a mí también, que no se te olvide :3", o = {{"No se me olvida", "_menu"}}},
    online = {t = "Aquí en el online mi carta no la puedo dar, guapo. Ven a verme al juego normal y seguimos ;3", o = {{"Vale", "_menu"}}},
    enfadado = {t = "Hmpf. Hoy no me apetece hablar contigo :( Me hiciste daño, ¿sabes? Prueba a ser más majo.", o = {{"Lo siento, Milo", "_menu", f = 2}, {"Vale", "_adios"}}},
}
-- temas del «menú» de la charla
local TOPICS = {
    {"Háblame de ti", "el"}, {"Hablemos de amor", "amor"}, {"Hablemos del juego", "juego"}, {"¿Cómo son tus noches?", "noche"},
    {"Pregúntame algo", "tu"}, {"¿Qué cosas te gustan?", "gustos"}, {"¿Me das tu carta?", "carta"}, {"Adiós, Milo", "_adios"},
}
local MENU_LINES = {"¿De qué más hablamos, guapo? :3", "Cuéntame, cuéntame :)", "¿Y ahora qué? ;3", "Me encanta hablar contigo c:",
    "No te vayas todavía, ¿eh? :P", "Sigue, sigue, que me tienes enganchado :3"}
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
    if mm.hablado and st.node == "_menu" then text = "¡Has vuelto! Sabía que no podrías estar sin mí :3 ¿De qué hablamos hoy?" end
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
                    set("_menu"); text = "Ahora una parte de mí va contigo a todas las partidas. Trátala bien, ¿eh? :3"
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
                        text, opts, st.tt = "¿Ya te vas? :( Vale... pero vuelve pronto, guapo. Te guardo sitio en la R ;3", {{"Hasta luego", "_cerrar"}}, app.t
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
