-- Sucesos de la Vigilia: escenas de diálogo por pasos.
-- Cada suceso es un grafo de nodos. Un nodo tiene:
--   who   quién habla (clave de M.speakers; sin who habla el narrador)
--   say   texto (cadena o function(c) -> cadena; c = contexto, ver scenes/event.lua)
--   next  nodo siguiente (cadena o function(c)) al tocar para continuar
--   opts  respuestas {label, go, hint, fx, after, set, ifFlag, ifNot, fichas, cards, hp, noRelic, upg}
--   fin   el suceso acaba aquí (aparece «Seguir camino»)
--   set   lista de marcas del registro del perfil (profile.lore.f) que se anotan al llegar
-- El registro del perfil hace que los personajes recuerden y que los secretos se vayan desvelando.
local M = {}
local function O(label, go, t) t = t or {}; t.label = label; t.go = go; return t end

M.speakers = {
    croupier = {name="El croupier ciego", tag="Repartió la última mano",
        path="art/eventos/croupier.png"},
    reflejo = {name="El reflejo", tag="Tú, sin una herida",
        path="art/retratos/jugador.png"},
    ojo = {name="El Ojo que no duerme", tag="Mira desde arriba",
        path="art/retratos/ojo.png"},
    tahur = {name="El Tahúr sin sombra", tag="Siempre una mano más",
        path="art/eventos/apuesta.png"},
    nautilo = {name="El Nautilo archivista", tag="Cuenta las mareas",
        path="art/retratos/nautilo.png"},
    ciervo = {name="El Ciervo de espinas", tag="Señor de la linde",
        path="art/retratos/ciervo.png"},
    mercader = {name="El mercader", tag="Fiador de las cuatro Casas",
        path="art/retratos/mercader.png"},
    farolera = {name="La Farolera", tag="Guardiana del puente",
        path="art/retratos/farolera.png"},
    espejo = {name="El espejo ciego", tag="Devuelve el rostro de quien te espera",
        art="s4_3"},
    cartografo = {name="El Cartógrafo", tag="Maestro de la marea",
        path="art/retratos/cartografo.png"},
}

M.events = {}

-- ======================================================================
-- EL CROUPIER CIEGO
-- ======================================================================
M.events[#M.events+1] = {id="croupier", title="El croupier ciego", art="s4_4",
    kicker="Mesa de la última mano",
    start=function(c)
        if not c.f("mesa") then return "a1" end
        if not c.f("ojos") then return "b1" end
        if not c.f("girar") then return "c1" end
        return "d_" .. c.v
    end,
    nodes={
        -- primera vez ---------------------------------------------------
        a1={say="La vela no oscila, aunque aquí no corre el aire. Alguien baraja sin mirar. El fieltro tiene el color del vino viejo.",
            next="a2"},
        a2={who="croupier", say="Pasos. Pocos. Hace tiempo que nadie llega hasta mi mesa por su propio pie. Siéntate. Aquí todos esperamos a que acabe la mano.",
            next="a3"},
        a3={say="Sus dedos no se detienen. Las cartas pasan de una mano a otra como el agua entre las piedras.",
            next="a4"},
        a4={who="croupier", set={"mesa"},
            say="Hubo una mano. Una sola. Se jugó el alba y no se terminó. Yo repartí la última carta, y desde entonces sigo repartiendo. Por si acaso.",
            opts={O("¿Quiénes jugaban?", "a_quien"),
                  O("¿Y esa última carta?", "a_carta"),
                  O("Prefiero apostar.", "menu")}},
        a_quien={who="croupier",
            say="Cuatro Casas. Ascuas, que vela con fuego. Marea, que vela recordando. Zarza, que vela creciendo. Eclipse, que vela callando. Cada una guardaba una hora de la noche. Las cuatro quisieron el alba.",
            next="a_quien2"},
        a_quien2={say="Las nombra como quien enumera a los muertos de una familia.",
            next="a5"},
        a_carta={who="croupier",
            say="La di boca abajo. A ciegas, por justicia, para que ni yo supiera a quién iba. Sigue sobre la mesa, al fondo, bajo el polvo. Nadie la ha girado.",
            next="a_carta2"},
        a_carta2={who="croupier",
            say="Girarla acabaría la mano, y acabar la mano es decidir de qué color es el día. Por eso nadie la gira. Todos prefieren la noche a perder.",
            next="a5"},
        a5={who="croupier",
            say="Pregunta o apuesta. La vela no durará siempre. Es mentira, pero me gusta decirlo.",
            opts={O("¿Quiénes jugaban?", "a_quien"),
                  O("¿Y esa última carta?", "a_carta"),
                  O("Prefiero apostar.", "menu")}},
        -- segunda vez ---------------------------------------------------
        b1={say="La misma vela, la misma mesa. Antes de que hables, el croupier alza la cabeza hacia ti. Con la venda puesta, el gesto resulta casi indecente.",
            next="b2"},
        b2={who="croupier", say="Has vuelto. Arrastras el pie izquierdo; lo recuerdo. Siéntate.",
            next="b3"},
        b3={who="croupier", say="¿Hablamos, o jugamos?",
            opts={O("¿Por qué llevas esa venda?", "b_venda", {ifNot="venda"}),
                  O("¿A quién le perdiste los ojos?", "b_ojos", {ifFlag="venda"}),
                  O("Jugamos.", "menu")}},
        b_venda={who="croupier", set={"venda"},
            say="Para repartir sin favorecer. Quien ve las caras tiene preferencias, y con preferencias la mano está viciada. Me la até yo mismo la noche en que se sentaron.",
            next="b_venda2"},
        b_venda2={who="croupier",
            say="Pero no te mentiré: lo mío no es discreción. Yo ya no veo nada. Los ojos los aposté, y los perdí.",
            next="b_venda3"},
        b_venda3={say="La seda roja se mueve apenas, como si debajo algo intentara parpadear.",
            next="b3"},
        b_ojos={who="croupier", set={"ojos"},
            say="A Eclipse. A su Reina. Pedí una última mano y puse como fianza lo único que tenía: los ojos de quien reparte. Perdí. Ella no los quiso en la cara. Los puso en el cielo.",
            next="b_ojos2"},
        b_ojos2={say="Muy arriba hay, en efecto, algo que no pestañea.",
            next="menu"},
        -- tercera vez ---------------------------------------------------
        c1={say="Esta vez la vela no está en su sitio: está junto a su mano, inclinada hacia él, como si quisiera oír.",
            next="c2"},
        c2={who="croupier", say="Quieta. Te huelo: sal, tinta y cera. Hueles a camino largo. Y a algo más.",
            next="c3"},
        c3={who="croupier",
            say="Hace unas noches el Ojo parpadeó. Una vez, un instante. Mis ojos, allá arriba, cerraron los párpados, y yo vi. Solo vi una cosa.",
            next="c4"},
        c4={who="croupier", set={"girar"},
            say="Una carta boca abajo, en una mano que caminaba. Y esa mano eras tú.",
            next="c5"},
        c5={say="No sonríe. Pero deja de barajar por primera vez desde que llegaste.",
            next="c6"},
        c6={who="croupier",
            say="No sé qué significa. Yo la repartí a ciegas, ¿recuerdas? Solo sé que quien gire esa carta acabará la Vigilia. Piénsalo antes de enseñársela a nadie.",
            opts={O("No llevo ninguna carta.", "c_nada"),
                  O("¿Y si la giro?", "c_girar"),
                  O("Jugamos.", "menu")}},
        c_nada={who="croupier", say="Entonces eres un mentiroso o un ignorante. Ambos son oficios honrados. Juega.",
            next="menu"},
        c_girar={who="croupier",
            say="Habrá un amanecer. De qué color, no lo sé. Quien lo decida tendrá en contra a la mitad de las Casas, y a la otra mitad llorando de alivio.",
            next="c_girar2"},
        c_girar2={who="croupier", say="Eso cuesta un día, viajero. Mucho más que siete de sangre.",
            next="menu"},
        -- ya lo sabes todo ----------------------------------------------
        d_1={who="croupier", say="El de siempre. Nadie vuelve tanto sin querer perder algo.",
            next="menu"},
        d_2={who="croupier",
            say="Sigo repartiendo. Cada noche, una carta menos en el mazo. Cuando se acaben, alguien tendrá que decidir qué hacer con las manos.",
            next="menu"},
        d_3={who="croupier",
            say="Si llegas hasta la Reina, dile que sigo atado a mi parte del trato. Que no ve a nadie quien no quiere ver.",
            next="menu"},
        -- la mesa --------------------------------------------------------
        menu={who="croupier", say="El fieltro espera. ¿Qué pones encima?",
            opts={O("Apostar 7 de vida", "ok_sangre",
                      {fx="blood_card", hint="Consigues una carta Rara o mejor."}),
                  O("Jugar una carta y 20 fichas", "ok_trueque",
                      {fx="trade", after="trade_pay", fichas=20, cards=6,
                       deckTitle="Trueque", deckSub="Elige la carta que dejas sobre el fieltro.",
                       hint="Cambias una carta de tu mazo por otra Rara o mejor."}),
                  O("Levantarte de la mesa", "bye")}},
        ok_sangre={who="croupier", fin=true,
            say=function(c)
                if c.hp <= 10 then
                    return "Poca te queda, y la has apostado igual. En esta mesa eso se llama estilo. La carta es tuya."
                end
                return "Sangre. El único papel que no se puede falsificar. La carta es tuya; todavía conserva tu temperatura."
            end},
        ok_trueque={who="croupier", fin=true,
            say="Tu carta se queda en el montón. No lo sientas: las cartas se reparten, no se poseen."},
        bye={who="croupier", fin=true,
            say="Vuelve cuando tengas algo que perder. Siempre acabas teniéndolo."},
    }}

-- ======================================================================
-- FUENTE DE AZOGUE
-- ======================================================================
M.events[#M.events+1] = {id="fuente", title="Fuente de azogue", art="s2_1",
    kicker="Un claro sin viento",
    start=function(c)
        if not c.f("reflejo") then return "a1" end
        if not c.f("reflejo_carta") then return "b1" end
        return "c_" .. c.v
    end,
    nodes={
        a1={say=function(c)
                if c.hp < c.max then
                    return "El agua es plata líquida y no se mueve. En ella te ves a ti, pero sin los cortes ni el cansancio: tu reflejo no ha pasado por nada. Te mira primero."
                end
                return "El agua es plata líquida y no se mueve. En ella te ves tal como estás, y eso es lo que inquieta: ni ahí tienes una herida que enseñar. Tu reflejo te mira primero."
            end,
            next="a2"},
        a2={who="reflejo", say="Qué cansado vienes. Yo no. Yo estoy aquí, quieto, y nada me alcanza. Es lo único que sé hacer.",
            next="a3"},
        a3={who="reflejo", say="Todos los que beben acaban preguntando lo mismo. ¿Quieres que te lo diga yo?",
            opts={O("Sí. ¿Qué eres?", "a_quien"),
                  O("Prefiero beber.", "menu")}},
        a_quien={who="reflejo", set={"reflejo"},
            say="Lo que serías si hoy no hubiera ocurrido. Si no hubieras empezado a andar. Cada paso que das me deja un poco más lejos de ti.",
            next="a_quien2"},
        a_quien2={who="reflejo", say="Por eso me alegro cuando bebes. Por un momento, volvemos a ser el mismo.",
            next="menu"},
        b1={say="El reflejo ha cambiado. Donde debería estar tu cara hay un reverso de naipe, azul y dorado, con el borde gastado de tanto sostenerlo.",
            next="b2"},
        b2={who="reflejo", say="No te asustes. Siempre te he visto así. Es lo que hay debajo de lo que llevas encima.",
            next="b3"},
        b3={who="reflejo", set={"reflejo_carta"},
            say="Alguien te repartió, viajero. Boca abajo, a ciegas, sin nombre ni palo. Un nombre solo se escribe al girar la carta.",
            next="b4"},
        b4={who="reflejo", say="Nadie te ha girado todavía. Por eso puedes ser cualquier cosa. Y por eso te buscan.",
            opts={O("¿Quién me busca?", "b_busca"),
                  O("No quiero saberlo.", "b_no"),
                  O("Beber, entonces.", "menu")}},
        b_busca={who="reflejo", say="Todos. El que reparte, el que vigila, la que vela. Unos para girarte. Otros para que nadie lo haga.",
            next="menu"},
        b_no={who="reflejo", say="Entonces bebe. Es lo que se hace con lo que no se quiere saber.",
            next="menu"},
        c_1={who="reflejo", say="Ya sabes lo que eres. No cambia nada, ¿verdad? Sigues teniendo sed.",
            next="menu"},
        c_2={who="reflejo", say="Cuando todo esto acabe, ¿me recordarás? Soy el único que sabe cómo eras antes de ser alguien.",
            next="menu"},
        c_3={who="reflejo", say="Es raro. Cada vez que vienes me acuerdo de algo distinto de ti. Hoy, tu risa, antes de las apuestas.",
            next="menu"},
        menu={who="reflejo", say="El agua espera. Puedes beberla, o mojar lo que llevas contigo.",
            opts={O("Beber", "ok_beber", {fx="heal_full", hint="Recuperas toda tu vida."}),
                  O("Mojar tus cartas", "ok_mojar", {fx="upgrade2", hint="Mejora 2 cartas al azar."}),
                  O("Tender la mano al reflejo", "ok_mano",
                      {fx="max_up", ifFlag="reflejo_carta", hint="Ganas 5 de vida máxima."}),
                  O("Irte sin tocar el agua", "bye")}},
        ok_beber={fin=true, say="Sabe a moneda y a invierno. Por un instante las heridas son tuyas y no lo son, como un abrigo prestado que ya devuelves."},
        ok_mojar={fin=true, say="Las cartas salen del agua más afiladas. En la esquina de algunas hay una letra que no es tuya."},
        ok_mano={fin=true, say="Sus dedos están fríos, y tu pulso recuerda de golpe cuántos años llevas a cuestas. Gracias, murmura alguien. O lo murmuras tú."},
        bye={fin=true, say="Le das la espalda a la fuente. El reflejo no te sigue, pero notas que alguien, detrás de ti, ha dejado de respirar."},
    }}

-- ======================================================================
-- ALTAR DEL ECLIPSE
-- ======================================================================
local altarOpts = {O("¿Quién eres?", "a_quien"),
                   O("¿Qué ves desde ahí?", "a_ves"),
                   O("¿Qué aceptas?", "menu")}
M.events[#M.events+1] = {id="altar", title="Altar del eclipse", art="s4_5",
    kicker="Capilla del Ojo",
    start=function(c)
        if not c.f("ojo_1") then return "a1" end
        if not c.f("reina_vela") then return "b1" end
        return "c_" .. c.v
    end,
    nodes={
        a1={say="Dos estatuas veladas flanquean un cuenco de plata lleno de cartas quemadas. Sobre el altar, a una altura que no es la de este techo, hay un ojo violeta. Está abierto. Parece que lleva siglos así.",
            next="a2"},
        a2={who="ojo", set={"ojo_1"}, say="Papel. Siempre me traéis papel.", next="a3"},
        a3={who="ojo", say="Unos vienen a pedirme que no parpadee. Otros, que parpadee ya. Yo hago lo que hago. Tú traes los pasos de quien no ha venido a pedir.",
            next="a4"},
        a4={who="ojo", say="Pregunta menos. O paga más.", opts=altarOpts},
        a_quien={who="ojo", say="Un testigo. Alguien tenía que ver la última mano, y no podía ser ninguno de los que jugaban.",
            next="a_quien2"},
        a_quien2={say="Una de las estatuas inclina la cabeza, apenas. Bajo el velo de piedra no hay nada que se parezca a una cara.",
            next=function(c) return c.f("ojos") and "a_ojos" or "a5" end},
        a_ojos={who="ojo", say="Él te habló de mí. Estos ojos fueron suyos, y me los dejaron puestos sin pedirme permiso. No me compadezcas: lo que ve la vista lo sufro yo.",
            next="a5"},
        a_ves={who="ojo", say="Todo. Es una condena, no un don. Veo la mesa, la carta boca abajo y el polvo sobre su dorso. Veo tus manos y las que te faltan.",
            next="a_ves2"},
        a_ves2={who="ojo", set={"boca_abajo"},
            say="No te diré qué carta es. Solo que sigue boca abajo, y que la Reina Velada vive sentada a su lado, con una mano encima, para que nadie la gire.",
            next="a5"},
        a5={who="ojo", say="No cuesta nada preguntar. Cuesta lo que se responde.", opts=altarOpts},
        b1={say="Las estatuas parecen haberse movido. Una tiene ahora la mano extendida, y en la mano sostiene una carta de piedra, boca abajo.",
            next="b2"},
        b2={who="ojo", say="Volviste. Es raro. Casi nadie vuelve ante lo que ya vio.",
            next="b3"},
        b3={who="ojo", say="Habla.",
            opts={O("Háblame de la Reina Velada.", "b_reina"),
                  O("¿Por qué las estatuas?", "b_estatuas"),
                  O("¿Qué aceptas?", "menu")}},
        b_reina={who="ojo", say="Se llama Eclipse porque eso hace: se interpone. Sabe lo que hay bajo la carta, porque yo se lo dije cuando lo vi. Desde entonces no se ha levantado de la silla.",
            next="b_reina2"},
        b_reina2={who="ojo", set={"reina_vela"},
            say="No la guarda por avaricia, viajero. La guarda por piedad. Si la carta se gira, tres Casas pierden un día y una lo gana todo. Ella prefiere que todas sigan creyendo que podrían ganar.",
            next="b3"},
        b_estatuas={who="ojo", say="Eran sus damas. Se quedaron quietas tanto tiempo que la piedra decidió por ellas. No se quejan. Quien vela no necesita cara.",
            next="b3"},
        c_1={who="ojo", say="Ya sabes lo que hay. Entonces sabes por qué no te pediré nada que no puedas pagar.",
            next="menu"},
        c_2={who="ojo", set={"devorasol"},
            say="Devorasol ha vuelto a comer. Faltan dos estrellas desde la última vez que viniste. Cuando se acabe la última, me quedaré mirando un cielo vacío, y eso me dolerá más que cerrar los ojos.",
            next="menu"},
        c_3={who="ojo", say="Hace siglos que no parpadeo. Pero cuando alguien me trae papel de verdad, siento algo parecido a la tentación.",
            next="menu"},
        menu={who="ojo", say="El cuenco acepta lo que fue importante. ¿Qué dejas?",
            opts={O("Ofrecer una carta", "ok_carta",
                      {fx="remove", after="offer_card", cards=6, deckTitle="Ofrenda",
                       deckSub="Elige la carta que entregas al altar.",
                       hint="Quita una carta de tu mazo."}),
                  O("Ofrecer sangre", "ok_sangre",
                      {fx="gold_hp", hint="Pierdes 5 de vida, ganas 60 fichas."}),
                  O("Marcharte", "bye")}},
        ok_carta={who="ojo", fin=true, say="Papel. Bien. Ahora pesas menos."},
        ok_sangre={who="ojo", fin=true, say="Roja. Tampoco esa dura mucho. Toma lo que dejaron los otros, para que no parezca un trueque."},
        bye={who="ojo", fin=true, say="Anda. Ya sé hacia dónde. No te lo diré: es más amable no saberlo."},
    }}

-- ======================================================================
-- MESA DE APUESTAS
-- ======================================================================
M.events[#M.events+1] = {id="apuesta", title="Mesa de apuestas", art="s4_8",
    kicker="Mesa de manos cortas",
    start=function(c)
        if not c.f("tahur_1") then return "a1" end
        if not c.f("acaba") then return "b1" end
        return "c_" .. c.v
    end,
    nodes={
        a1={set={"tahur_1"},
            say="Una mesa pequeña, un sombrero alto, un montón de fichas gastadas hasta el borde. El jugador te sonríe con media boca; la otra media parece cansada. La vela proyecta tu sombra en el suelo. La suya, no.",
            next="a2"},
        a2={who="tahur", say="Una mano rápida, viajero. Cinco cartas, una sola ronda, sin trampas. Bueno, sin demasiadas.",
            next="a3"},
        a3={who="tahur", say="Aquí las manos terminan. No imaginas lo raro que es eso.",
            next="a4"},
        a4={who="tahur", say="¿Una mano, o prefieres preguntar?",
            opts={O("¿Por qué sonríes así?", "a_sonrisa", {ifNot="sombra"}),
                  O("¿Dónde está tu sombra?", "a_sombra", {ifFlag="sombra", ifNot="sombra2"}),
                  O("Apostar.", "menu")}},
        a_sonrisa={who="tahur", say="Porque he perdido tantas veces que ya no duele. Y porque acabas de pisar mi mesa y tienes sombra. Me gusta mirarla.",
            next="a_sonrisa2"},
        a_sonrisa2={set={"sombra"}, say="Baja la vista al suelo, a tus pies, con un hambre callada. Después levanta la cabeza, avergonzado.",
            next="a4"},
        a_sombra={who="tahur", set={"sombra2"},
            say="Se la gané a un hombre mejor que yo, y luego se la jugué a alguien mejor que él. A la Reina, en su sala. Dicen que ahora le sirve de velo. Yo me quedé con el sombrero.",
            next="a_sombra2"},
        a_sombra2={who="tahur", say="No te quitaré la tuya, no te asustes. Solo me gusta jugar con quien aún tiene una.",
            next="a4"},
        b1={say="El tahúr baraja para nadie. Al verte deja las cartas en fila, como si llevara horas esperando y no quisiera que se notara.",
            next="b2"},
        b2={who="tahur", say="Mira quién es. Mi cliente de la sombra.", next="b3"},
        b3={who="tahur", say="Pregunta de tahúr: ¿cuál es la mejor mano? No la de más valor: la que se cierra. Una escalera, un color, una pareja pobre. Lo importante es poder decir se acabó y levantarte.",
            next="b4"},
        b4={who="tahur", set={"acaba"},
            say="La mano grande, la del alba, no se acabó. Se quedó a medias. Los que estábamos en esa mesa llevamos dentro una mano abierta, y pesa. Esto es mi manera de cerrar manos pequeñas hasta que llegue la grande.",
            next="menu"},
        c_1={who="tahur", say="Una mano rápida, viajero. Lo que sea, menos la grande.", next="menu"},
        c_2={who="tahur", say="Hoy he ganado tres veces, o tres veces me han dejado ganar. En esta mesa cuesta distinguirlo.",
            next="menu"},
        c_3={who="tahur", say="Si ves a la Reina, no le menciones el sombrero. Ya se ríe bastante sin mí.",
            next="menu"},
        sit={say="Te sientas frente a él. No hay fichas entre los dos, solo una baraja vieja. Él habla, tú escuchas, y durante un rato la mesa se parece a una mesa cualquiera.",
            next="sit2"},
        sit2={who="tahur", say="Aprendí a repartir con un ciego. Se tapó los ojos para ser justo. Yo no tuve ese valor, y de ahí viene todo lo demás: la sombra, el sombrero, esta mesa.",
            next="sit3"},
        sit3={who="tahur", say="Toma. Es de mi manga. Siempre lo ha sido. Una carta que no gana por ser mejor: gana por ser mía.",
            opts={O("Aceptar la carta", "ok_don",
                      {fx="poker_free", set={"tahur_don"}, hint="Una carta de póker especial para tu baraja."}),
                  O("Rechazarla", "bye2")}},
        ok_don={fin=true, say="Está tibia, como si la hubiera tenido en la mano mucho tiempo. Él se lleva el sombrero al pecho un segundo, y vuelve a ser el tahúr."},
        bye2={who="tahur", fin=true, say="Orgullo. Lo respeto. Es mala estrategia, pero buen carácter."},
        menu={who="tahur", say="Cinco cartas, pareja o mejor, y ganas.",
            opts={O("Apostar 25 fichas", "bet_res", {fx="bet", fichas=25, hint="Si ganas, recibes 70."}),
                  O("Sentarte sin apostar", "sit",
                      {ifFlag="acaba", ifNot="tahur_don", hint="Escuchas. No cuesta nada."}),
                  O("No apostar", "bye")}},
        bet_res={who="tahur", fin=true,
            say=function(c)
                if c.won then
                    return "Bien jugado. Cuenta despacio las fichas: así dura más la sensación."
                end
                return "Carta alta. Qué elegante manera de perder. La mesa te recordará."
            end},
        bye={who="tahur", fin=true, say="Como quieras. Esta mesa no se va a ninguna parte. Eso tiene de bueno y de malo."},
    }}

-- ======================================================================
-- BIBLIOTECA HUNDIDA
-- ======================================================================
M.events[#M.events+1] = {id="biblioteca", title="Biblioteca hundida", art="s2_5",
    kicker="Archivo del Cartógrafo",
    pickText="Tres cartas se mecen sobre el agua.",
    start=function(c)
        if not c.f("biblio_1") then return "a1" end
        if not c.f("mapa_falso") then return "b1" end
        return "c_" .. c.v
    end,
    nodes={
        a1={set={"biblio_1"},
            say="El agua llega a la rodilla y huele a tinta vieja. Entre estanterías que nadie vació flotan tres cartas intactas, secas sobre la superficie como barcas diminutas. Algo de muchos brazos las vigila desde un atril.",
            next="a2"},
        a2={who="nautilo", say="Cuidado con las olas que haces. Cada una borra una línea, y aquí las líneas son lo único que queda.",
            next="a3"},
        a3={who="nautilo", say="Soy quien cuenta. Sé cuántas veces ha subido el agua y cuántas ha bajado, y sé que desde hace mucho el número es el mismo. La marea ya no decide.",
            next="a4"},
        a4={who="nautilo", say="¿Qué quieres saber?",
            opts={O("¿Qué lugar es este?", "a_bib"),
                  O("¿De quién son esas cartas?", "a_cartas"),
                  O("Quiero una.", "menu")}},
        a_bib={who="nautilo", say="El archivo del Cartógrafo. Cada libro es el mapa de un camino que existió una noche. Él los dibuja con tinta de marea, así que se borran con la luna. Por eso los guardo bajo el agua: aquí, al menos, se borran despacio.",
            next="a4"},
        a_cartas={who="nautilo", say="De los que pasaron y no volvieron. Nadie las reclama: no son de ningún mazo ni de ninguna Casa. Tómala, si quieres. El agua las devolverá a otro de todos modos.",
            next="a4"},
        b1={say="El nautilo ha cambiado de sitio. Ahora está junto a un libro abierto, con un tentáculo en cada página, como quien lee a escondidas.",
            next="b2"},
        b2={who="nautilo", say="Te diré algo que no debería. Los mapas del maestro están mal.",
            next="b3"},
        b3={who="nautilo", set={"mapa_falso"},
            say="No por torpeza: los dibuja torcidos a propósito. Un camino falso aleja a un viajero de la Reina, y un viajero lejos de la Reina sigue vivo. Cada mapa falso es un cuerpo que no se cuenta.",
            next="b4"},
        b4={who="nautilo", say="Pregunta, antes de que suba el agua.",
            opts={O("¿Por qué le importa tanto?", "b_porque", {ifNot="nautilo_amigo"}),
                  O("¿Y el mapa verdadero?", "b_verdadero", {ifNot="nautilo_llave"}),
                  O("Quiero una carta.", "menu")}},
        b_porque={who="nautilo", set={"nautilo_amigo"},
            say="Fue amigo de la Reina Velada, hace tanto que nadie lo recuerda, salvo yo. Y ahora tú. Quien dibuja mal el camino hacia ella lo hace por cariño.",
            next="b4"},
        b_verdadero={who="nautilo", set={"nautilo_llave"},
            say="Existe. Está en el último estante, sellado con sal. Se abre por un precio: lo que pierdes al leerlo es lo que ya has andado.",
            next="b4"},
        c_1={who="nautilo", say="Han subido las aguas un dedo. O he contado mal. Es la primera vez en mil años.",
            next="menu"},
        c_2={who="nautilo", say="El maestro vino anoche. Miraba los estantes sin acercarse, como un hombre ante la casa donde fue joven.",
            next="menu"},
        c_3={who="nautilo", set={"farolera_nombre"},
            say="Si ves a la Farolera, dile que su nombre sigue en el índice. El mercader lo compró, pero yo lo copié antes de que se secara la tinta.",
            next="menu"},
        menu={who="nautilo", say="Las tres cartas se mecen, atentas.",
            opts={O("Tomar una carta", "ok_carta", {fx="free_card", hint="Elige 1 de 3 cartas."}),
                  O("Pedir el volumen sellado", "ok_vol",
                      {fx="hp_pick8", ifFlag="nautilo_llave", hp=9,
                       hint="Pierdes 8 de vida. Eliges 1 de 3 cartas de más calidad."}),
                  O("Dejarlas", "bye")}},
        ok_carta={who="nautilo", fin=true, say="Tuya. El agua ya la ha olvidado."},
        ok_vol={who="nautilo", fin=true, say="Has leído lo bastante. Lo andado ya no se puede desandar."},
        bye={who="nautilo", fin=true, say="El agua lo devuelve todo tarde o temprano. Incluso lo que no tomas."},
    }}

-- ======================================================================
-- COFRE DE ESPINAS
-- ======================================================================
M.events[#M.events+1] = {id="cofre", title="Cofre de espinas", art="s3_5",
    kicker="La linde de Zarza",
    start=function(c)
        if not c.f("cofre_1") then return "a1" end
        if not c.f("devorasol_sol") then return "b1" end
        return "c_" .. c.v
    end,
    nodes={
        a1={set={"cofre_1"},
            say="Un cofre de oro viejo entre zarzas que parecen respirar. La luz que se cuela por la rendija es la de un atardecer de otro año. A diez pasos, inmóvil, un ciervo de astas floridas te mira sin hostilidad.",
            next="a2"},
        a2={who="ciervo", say="No lo toques con las manos. Se defiende con lo único que tiene, y lo único que tiene es hambre de sangre.",
            next="a3"},
        a3={who="ciervo", say="Yo guardo la linde. No impido a nadie coger lo que es suyo. Pero este cofre no es de quien lo abre: es de quien se sienta en esa silla.",
            next="a4"},
        a4={say="Al lado crece un asiento de raíces trenzadas, vacío, con una corona de espinas apoyada en el respaldo.",
            next="a5"},
        a5={who="ciervo", say="El bosque no tiene prisa. Tú, quizá sí.",
            opts={O("¿Quién se sienta ahí?", "a_quien"),
                  O("¿Qué hay dentro?", "a_dentro"),
                  O("Ocuparme del cofre.", "menu")}},
        a_quien={who="ciervo", set={"emperatriz"},
            say="La Emperatriz de Zarza. La cuarta de la mesa. Se levantó una noche a estirar las piernas y no regresó. Desde entonces las estaciones no saben en qué orden venir.",
            next="a_quien2"},
        a_quien2={who="ciervo", say="La Rosa negra florece en su lugar. Es lo único que el bosque ha podido hacer: florecer de noche, porque la primavera quedó atrapada.",
            next="a5"},
        a_dentro={who="ciervo", say="Lo que ella dejó para quien se atreviera a sentarse. No te diré qué es. Los cofres honrados no se cuentan.",
            next="a5"},
        b1={say="Las zarzas han crecido un palmo. El ciervo ya no está de pie: se ha echado junto a la silla vacía, con el hocico sobre las raíces, como un perro que espera.",
            next="b2"},
        b2={who="ciervo", say="He oído al Ojo. Dice que Devorasol ha vuelto a comer. Hubo un tiempo en que lo llamábamos de otra manera.",
            next="b3"},
        b3={who="ciervo", set={"devorasol_sol"},
            say="El Sol. Se jugó a las cartas como todo lo demás: apostado por las Casas, no por sí mismo. Nadie le preguntó. Cuando vio que la mano no se acababa, dejó de esperar a que lo giraran y empezó a comerse el cielo.",
            next="b4"},
        b4={who="ciervo", say="Hay cosas que, cuando las apuestan sin ti, te vuelven monstruo. Piénsalo antes de llamar bestia a nadie.",
            next="menu"},
        c_1={who="ciervo", say="Hoy la linde está en calma. Es la señal de que algo se acerca.", next="menu"},
        c_2={who="ciervo", say="La Emperatriz tenía una canción. Hace una estación que no la oigo. Creo que la silla la guarda.",
            next="menu"},
        c_3={who="ciervo", say="Me pregunto si, cuando todo acabe, las estaciones volverán por orden. Yo apostaría que sí. Pero ya sabes lo que pasa con quien apuesta.",
            next="menu"},
        menu={who="ciervo", say="El cofre late bajo las zarzas.",
            opts={O("Abrirlo a la fuerza", "ok_forzar", {fx="thorn_relic", hint="Pierdes 8 de vida, ganas una reliquia."}),
                  O("Dejar monedas en la silla", "ok_oath",
                      {fx="thorn_oath", ifFlag="emperatriz", fichas=30, hp=5,
                       hint="Pierdes 4 de vida y 30 fichas, ganas una reliquia."}),
                  O("Dejarlo", "bye")}},
        ok_forzar={who="ciervo", fin=true, say="La sangre arrancada no florece. Pero hoy el cofre se deja."},
        ok_oath={who="ciervo", fin=true, say="Monedas en su silla, sangre dada de buen grado. Es lo que ella habría pedido. Gracias por no cortar nada."},
        bye={who="ciervo", fin=true, say="Buen camino. El bosque recordará que lo respetaste. No es poco. No es mucho."},
    }}

-- ======================================================================
-- EL FUEGO DEL MERCADER (nuevo)
-- ======================================================================
M.events[#M.events+1] = {id="caravana", title="El fuego del mercader", art="s2_16",
    pic="art/eventos/hoguera.png", kicker="Fuego de caravana",
    start=function(c)
        if c.f("merc_libro") and c.f("farol_robado") and not c.f("merc_robado") then return "r1" end
        if not c.f("merc_1") then return "a1" end
        if not c.f("merc_nombre") then return "b1" end
        return "c_" .. c.v
    end,
    nodes={
        a1={set={"merc_1"},
            say="Una hoguera pequeña en un claro. Sentado en un baúl, junto al fuego, el mercader remienda una bota con la paciencia de los siglos. Sin su mostrador parece más viejo, y más cercano.",
            next="a2"},
        a2={who="mercader", say="Fuera de horario, viajero. Pero siéntate: el fuego cobra poco.", next="a3"},
        a3={who="mercader", say="Aquí no vendo cartas. Eso lo dejo para el mostrador. Aquí llevo cuentas.", next="a3b"},
        a3b={set={"merc_libro"}, say="Abre un cuaderno de tapas quemadas. Dentro hay columnas de nombres, y junto a cada nombre una cifra que ha cambiado muchas veces.",
            next="a4"},
        a4={who="mercader", say="Todo tiene precio, hasta el olvido. Te lo dije, ¿verdad? Lo que no te dije es que soy yo quien lo paga.",
            opts={O("¿Qué cuentas?", "a_cuentas"),
                  O("¿Y el olvido?", "a_olvido"),
                  O("Vamos a negocios.", "menu")}},
        a_cuentas={who="mercader", say="Las de las Casas. Cuando se sentaron a jugarse el alba, ninguna llevaba fichas suficientes. Yo les presté: a Ascuas, aceite; a Marea, papel; a Zarza, tiempo; a Eclipse, silencio.",
            next="a_cuentas2"},
        a_cuentas2={who="mercader", say="Mientras la mano siga abierta, nadie me paga y nadie deja de deberme. El mejor negocio del mundo. El único que no quisiera haber hecho.",
            next="a4"},
        a_olvido={who="mercader", say="Una deuda se cancela de tres maneras: pagándola, muriendo u olvidándola. Las dos primeras tienen mala prensa. La tercera la vendo por unidades.",
            next="a4"},
        r1={who="mercader", set={"merc_robado"},
            say="Llevas un farol de bronce que huele a ella. Ah. No sé quién es más pobre de los dos, entonces.",
            next=function(c) if c.f("merc_nombre") then return "c_" .. c.v end return "b1" end},
        b1={say="Hoy el mercader no remienda. Tiene el cuaderno abierto sobre las rodillas y lo hojea con el dedo, hacia atrás, hacia atrás.",
            next="b2"},
        b2={who="mercader", say="Hay un nombre que no cuadra. La Farolera.", next="b3"},
        b3={who="mercader", set={"merc_nombre"},
            say="Nunca me pagó el aceite en moneda. Me dio su nombre. Entero, sin regatear, la primera noche. Ya no lo recuerda: la gente no recuerda lo que vende.",
            next=function(c) return c.f("farolera_nombre") and "b3b" or "b4" end},
        b3b={who="mercader", say="Ese molusco del archivo copió la página, ya lo sé. No se lo reprocho: el papel es público; la deuda, no.",
            next="b4"},
        b4={who="mercader", say="Está aquí, en esta página. Era un nombre bonito, te lo aseguro.",
            opts={O("¿Cuánto vale ese nombre?", "b_vale"),
                  O("Devuélveselo.", "b_devolver"),
                  O("Vamos a negocios.", "menu")}},
        b_vale={who="mercader", say="Más que todo lo que llevas encima. Y menos de lo que costaría devolverlo.",
            next="b4"},
        b_devolver={who="mercader", say="¿Gratis? Eso no. Pero si ella viene a pedirlo, me ablandaré. Es mala política, lo sé. Me ocurre cada trescientos años.",
            next="b4"},
        c_1={who="mercader", say="¿Otra vez? Vas a acabar debiéndome dinero solo por la compañía.", next="menu"},
        c_2={who="mercader", say="Queda una página en blanco al final del libro. La reservo para quien gire la carta. Al final pagan todos. Hasta quien cierra la cuenta.",
            next="menu"},
        c_3={who="mercader", say="Un consejo gratis, que es el más caro: no firmes nada que no puedas leer a la luz de Vesper.",
            next="menu"},
        menu={who="mercader", say="Los negocios, entonces. Mi fuego, mis precios.",
            opts={O("Comprar olvido (45 fichas)", "ok_olvido",
                      {fx="forget", after="forget_pay", fichas=45, cards=6, deckTitle="Olvido",
                       deckSub="Elige la carta que el mercader borra de tu mazo.",
                       hint="Pagas 45 fichas y quitas una carta de tu mazo."}),
                  O("Pedir un adelanto", "ok_adelanto",
                      {fx="loan", hint="Recibes 90 fichas y pierdes 5 de vida máxima."}),
                  O("Comprar una reliquia (90 fichas)", "ok_reliq",
                      {fx="relic_pay", fichas=90, hint="Una reliquia al azar, más barata que en la tienda."}),
                  O("Marcharte", "bye")}},
        ok_olvido={who="mercader", fin=true, say="Hecho. Tú no lo recordarás, pero yo sí. Para eso estoy."},
        ok_adelanto={who="mercader", fin=true, say="Firma aquí. Y aquí. Y aquí, que se corra la tinta. Los intereses, por adelantado: así no hay sorpresas."},
        ok_reliq={who="mercader", fin=true, say="Un objeto con historia. Todos la tienen. Este, además, tiene recibo."},
        bye={who="mercader", fin=true, say="Que la luz te dure. Si no, ya sabes dónde está mi fuego."},
    }}

-- ======================================================================
-- EL FAROL DEL PUENTE (nuevo)
-- ======================================================================
M.events[#M.events+1] = {id="farol", title="El farol del puente", art="s1_16",
    kicker="Puente de las velas",
    start=function(c)
        if not c.f("farol_1") then return "a1" end
        if not c.f("farolera_miedo") then return "b1" end
        return "c_" .. c.v
    end,
    nodes={
        a1={set={"farol_1"},
            say="Un farol de bronce cuelga de un poste torcido, a medio camino de ninguna parte. Arde con una llama baja y azul. No hay nadie. Aun así, el aire tiene dueña. La voz sale de la llama, no del poste, y suena a alguien que lleva mucho sin hablar.",
            next="a2"},
        a2={who="farolera", say="Acércate sin ruido. A la llama le asusta lo que corre.", next="a3"},
        a3={who="farolera", say="Soy quien enciende los faroles del puente. Uno cada noche, y la noche no acaba. Son muchos faroles ya.",
            next="a4"},
        a4={who="farolera", say="Hablar gasta aceite. Pregunta poco.",
            opts={O("¿Para qué tanta luz?", "a_luz"),
                  O("¿De quién eres?", "a_casa"),
                  O("Acércame la llama.", "menu")}},
        a_luz={who="farolera", say="Para que quien cruce no caiga. El puente es largo y está hecho de lo que la gente deja de recordar. Con luz, al menos, se ve dónde se pisa.",
            next="a4"},
        a_casa={who="farolera", say="De Ascuas. La primera Casa, la que vela con fuego. Éramos muchos. Quedo yo.",
            next="a4"},
        b1={say="La llama ha crecido. Algo la alimenta, y no es aceite.", next="b2"},
        b2={who="farolera", say="Hoy te veo. Quizá porque hoy no tengo miedo. O porque hoy lo tengo tanto que ya no cabe.",
            next="b3"},
        b3={who="farolera", say="Hay una estrella. Vesper. La primera que sale al caer la tarde y la última que queda. Mi llama le contesta. Es mi manera de decirle que sigo aquí.",
            next="b4"},
        b4={who="farolera", set={"farolera_miedo"},
            say="Devorasol se la comerá. No es una intuición: lo oigo masticar por las noches. Y cuando Vesper se apague, la mano acabará sola, sin que nadie la gire, y el último color será el negro.",
            next="b5"},
        b5={who="farolera", say="Dime algo que me sirva, aunque sea mentira.",
            opts={O("¿Qué puedo hacer?", "b_hacer"),
                  O("¿Por qué no lo detienes tú?", "b_porque"),
                  O("Acércame la llama.", "menu")}},
        b_hacer={who="farolera", say="Llegar. A la mesa, a la Reina. Y decidir antes de que la noche decida por todos. Si necesitas luz, toma esta. Pero antes deberías saber lo que cuesta.",
            next="b5"},
        b_porque={who="farolera", say="Me quedé cuidando el puente. Si lo dejo, se cae. Si lo cuido, no puedo ir a la mesa. Es una trampa muy cómoda para alguien con miedo.",
            next="b5"},
        c_1={who="farolera", say="La llama baja cuando duermes cerca. No te muevas: me gusta verte descansar.", next="menu"},
        c_2={who="farolera", say="Con esta llama recuerdo cosas. Una voz que decía mi nombre, un tejado. Luego se apaga y solo es luz.",
            next="menu"},
        c_3={who="farolera", say="Si algún día me vences en el puente, no apagues el farol. Déjalo ardiendo. Es lo único que sé hacer bien.",
            next="menu"},
        menu={who="farolera", say="La llama espera, baja y azul.",
            opts={O("Dejar 25 fichas de aceite", "ok_aceite", {fx="pay_heal", fichas=25, hint="Recuperas 15 de vida."}),
                  O("Llevarte la llama", "ok_robar",
                      {fx="relic_farol", noRelic="farol", hp=7, set={"farol_robado"},
                       hint="Pierdes 6 de vida. Consigues el Farol de bronce."}),
                  O("Marcharte", "bye")}},
        ok_aceite={who="farolera", fin=true, say="El aceite sube por la mecha como si tuviera ganas. Gracias. Hay quien ni lo ofrece."},
        ok_robar={who="farolera", fin=true, say="Llévala. No te lo impido: se enciende sola cuando alguien necesita verse las manos. Solo te pido que no la apagues."},
        bye={who="farolera", fin=true, say="Anda. El puente es largo. Yo seguiré en él."},
    }}

-- ======================================================================
-- EL ESPEJO CIEGO (nuevo)
-- ======================================================================
local function porJefe(a, b, c3) return function(c) return c.boss == 1 and a or c.boss == 2 and b or c3 end end
M.events[#M.events+1] = {id="espejo", title="Espejo ciego", art="s4_3",
    kicker="Camino sin nombre",
    start=function(c)
        if c.f("espejo_roto") then return "r1" end
        if not c.f("espejo_1") then return "a1" end
        return "b1"
    end,
    nodes={
        a1={set={"espejo_1"},
            say="Un espejo de cuerpo entero, apoyado en un árbol que lleva tiempo muerto. El cristal no te devuelve la cara. Te devuelve una sala.",
            next="a2"},
        a2={say=porJefe("En la sala hay una mujer de espaldas, con un farol, vigilando un puente que no se ve.",
                        "En la sala hay un anciano que vierte agua sobre un mapa y no mira lo que dibuja.",
                        "En la sala hay una mesa larga, una silla alta y una figura con velo, inmóvil, con la mano sobre algo que no se ve."),
            next="a3"},
        a3={who="espejo", say="Soy el espejo ciego. No sé quién eres. Sé quién te espera, que es lo único que a un espejo le importa.",
            next="a4"},
        a4={who="espejo", say="¿Quieres oírlo?",
            opts={O("¿Quién me espera?", "a_quien"),
                  O("¿Qué me ofreces?", "menu"),
                  O("Seguir sin mirar.", "bye")}},
        a_quien={who="espejo",
            say=porJefe("Una guardiana. Tiene miedo, y por eso es peligrosa: lo que se defiende por miedo no escucha. Pero no te odia.",
                        "Un maestro. Cree que te salva engañándote. Tiene razón a medias, que es lo más peligroso que puede tener un maestro.",
                        "Una reina. Lleva mucho tiempo esperando a que alguien llegue, y más tiempo esperando que no llegue nadie."),
            next=function(c) return c.f("reflejo_carta") and "a_quien2" or "a4" end},
        a_quien2={who="espejo", say="Tú ya sabes qué llevas. El que espera, también. Eso es lo que hace tan largo el camino.",
            next="a4"},
        b1={say=porJefe("La mujer del farol se ha dado la vuelta. No tiene cara de guardiana: tiene la de alguien que lleva siglos sin dormir.",
                        "El anciano ha dejado de verter. Mira el agua del mapa como si alguien se hubiera ahogado en ella.",
                        "La figura del velo ha movido la mano apenas. Debajo asoma el borde de un naipe, dorado y gastado, boca abajo."),
            next="b2"},
        b2={who="espejo", say="No son lo que parecen, viajero. Casi nadie lo es. El peor error de quien llega es creer que quien espera es un enemigo.",
            next="menu"},
        r1={say="El marco sigue en pie, vacío de cristal. Los fragmentos que dejaste siguen mirando la sala desde el suelo, en silencio, como ojos sin párpado.",
            next="r2"},
        r2={who="espejo", say="Me rompiste. No te lo reprocho: era lo que querías. Pero aún veo, aunque sea a pedazos. Quien te espera no ha cambiado de sitio.",
            next="r3"},
        r3={who="espejo", fin=true, say="Hay cosas que se rompen y siguen diciendo la verdad. Es lo peor que tienen."},
        menu={who="espejo", say="El cristal vibra, a la espera.",
            opts={O("Pedir una copia", "ok_copia",
                      {fx="dup", after="dup_pay", hp=7, deckTitle="Copia",
                       deckSub="Elige la carta que el espejo duplica.",
                       hint="Pierdes 6 de vida y duplicas una carta de tu mazo."}),
                  O("Romper el cristal", "ok_romper",
                      {fx="shards", hp=5, set={"espejo_roto"}, hint="Pierdes 4 de vida y ganas 40 fichas."}),
                  O("Mirar y seguir", "bye")}},
        ok_copia={who="espejo", fin=true, say="Dos de lo mismo. Copiar es fácil. Merecerlo, no sé."},
        ok_romper={fin=true, say="El cristal se deshace en una lluvia de plata sin sonido. En el suelo, cada fragmento sigue mostrando la sala. Te llevas los que valen algo."},
        bye={who="espejo", fin=true, say="Que te vean bien. Es lo mínimo que puedes pedirle a quien te espera."},
    }}

-- ======================================================================
-- EL MAPA SIN TINTA (nuevo)
-- ======================================================================
M.events[#M.events+1] = {id="mapa", title="El mapa sin tinta", art="s2_9",
    kicker="La roca del pergamino",
    start=function(c)
        if not c.f("mapa_1") then return "a1" end
        if not c.f("carto_reina") then return "b1" end
        return "c_" .. c.v
    end,
    nodes={
        a1={set={"mapa_1"},
            say="Un pliego de pergamino extendido sobre una roca, sujeto con cuatro piedras. El agua de lluvia dibuja en él líneas que se retiran cuando las miras. Detrás, medio hecho de tinta, un anciano vierte agua de un ánfora que nunca se vacía.",
            next="a2"},
        a2={who="cartografo", say="No te acerques de frente. El mapa se asusta. Mejor de costado, como se acerca uno a un animal herido.",
            next="a3"},
        a3={who="cartografo", say="Dibujo caminos. Los que existen, los que dejaron de existir y los que se necesitan. A veces coinciden.",
            next="a4"},
        a4={who="cartografo", say="Rápido, que se seca el agua.",
            opts={O("¿Puedes dibujarme el camino?", "a_camino"),
                  O("¿Por qué se borra el mapa?", "a_borra"),
                  O("Quiero tu ayuda.", "menu")}},
        a_camino={who="cartografo", say="Puedo. Pero un mapa es una opinión, y la mía es cara. Te lo diré con franqueza: te dibujaré un camino y tendrá errores.",
            next="a_camino2"},
        a_camino2={who="cartografo", set={"mapa_falso"},
            say="No por maldad. Un camino perfecto lleva adonde llegas. Uno imperfecto te obliga a mirar. Eso mantiene vivos a los viajeros.",
            next="a4"},
        a_borra={who="cartografo", say="Porque la tinta es marea. Va y viene. Lo que dibujo hoy se lo lleva la luna.",
            next="a4"},
        b1={say="El anciano está en el mismo sitio, o ha vuelto a él. El pergamino tiene ahora una cruz pequeña y torpe, trazada por una mano que tiembla.",
            next="b2"},
        b2={who="cartografo", say="Al fondo del mapa hay una sala. La mesa larga, la silla alta. La dibujé una vez con todo detalle. La borré a los tres días.",
            next="b3"},
        b3={who="cartografo", set={"carto_reina"},
            say="Fue mi amiga. Cuando la mano empezó, ella y yo nos reíamos de los otros por jugar con tanta solemnidad. Quién iba a decirnos.",
            next="b4"},
        b4={who="cartografo", say="Ahora me dedico a engañar a quien quiere llegar hasta ella. No es crueldad: si llegan, tendrá que decirles lo que hay bajo la carta, y no sé cuál de los dos lo soportaría.",
            next="b5"},
        b5={who="cartografo", say="Pregunta, o dibuja.",
            opts={O("Dime la ruta verdadera.", "b_ruta", {ifNot="carto_ruta"}),
                  O("Eres un cobarde.", "b_cobarde"),
                  O("Quiero tu ayuda.", "menu")}},
        b_ruta={who="cartografo", set={"carto_ruta"},
            say="Cuesta. Un mapa verdadero es una herida: la que se te hace al leerlo y la que me hago al escribirlo. Lo dibujaré, si estás listo.",
            next="b5"},
        b_cobarde={who="cartografo", say="Sí. Y llevo mucho tiempo siéndolo con buena letra.", next="b5"},
        c_1={who="cartografo", say="Cada gota que cae en este pergamino es una mañana que no hubo.", next="menu"},
        c_2={who="cartografo", say="He pensado en dibujarte hasta el final. Pero me tiembla la mano al llegar a la sala. Siempre me ha temblado.",
            next="menu"},
        c_3={who="cartografo", say="Si la ves, dile que sigo dibujando la silla, cada vez más pequeña.", next="menu"},
        menu={who="cartografo", say="El agua baja por el pergamino. Hay tiempo para una línea.",
            opts={O("Pedir la ruta verdadera", "ok_ruta",
                      {fx="hp_pick10", ifFlag="carto_ruta", hp=11,
                       hint="Pierdes 10 de vida. Eliges 1 de 3 cartas de más calidad."}),
                  O("Pedirle un trazo", "ok_trazo", {fx="upgrade1", upg=true, hint="Mejora 1 carta al azar."}),
                  O("Marcharte", "bye")}},
        ok_ruta={who="cartografo", fin=true, say="Ya está. No leas la última línea. Es un consejo de amigo."},
        ok_trazo={who="cartografo", fin=true, say="Un trazo en el borde, un golpe de tinta fría. Que no te desdibuje la lluvia."},
        bye={who="cartografo", fin=true, say="Buen viaje. Si el camino miente, no me lo cuentes: ya lo sé."},
    }}

return M
