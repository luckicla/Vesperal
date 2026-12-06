-- Barajas iniciales, rivales, reliquias y sucesos de la expedición.
local K = {}

K.decks = {
    {id="starter", name="Mesa lunar", price=0, suit=nil, art="s2_6", hp=44,
        style="Equilibrada",
        summary="Un poco de todo. La mejor para aprender.",
        passive="Empiezas con 44 de vida máxima (las demás, 40).",
        pokerNote="Póker estándar de 32 cartas.",
        stats={ataque=3, defensa=3, poker=2, dificultad=1},
        cards={"s1_1","s1_1","s2_1","s2_2","s3_1","s3_2","s4_1","s1_2","s3_3","s1_3","s4_4","s1_5","s4_21","s1_22","s3_22","s2_24","s4_23"}},
    {id="ember", name="Corte de brasas", price=150, suit=1, art="s1_6", hp=40,
        style="Agresiva",
        summary="Criaturas rápidas y fuego directo. Acaba el duelo antes de que el rival despierte.",
        passive="Tus bazas de póker hacen +1 de daño si llevan alguna carta de Ascuas.",
        pokerNote="+4 cartas de Ascuas en tu póker (más fácil sacar color de fuego).",
        stats={ataque=5, defensa=1, poker=3, dificultad=2},
        cards={"s1_1","s1_1","s1_1","s1_2","s1_2","s1_3","s1_3","s4_1","s4_7","s1_5","s1_5","s1_4","s1_22","s1_23"}},
    {id="tide", name="Cámara de sal", price=150, suit=2, art="s2_5", hp=40,
        style="Defensiva",
        summary="Escudos, muros y devolver criaturas a la mano. Gana por desgaste.",
        passive="Empiezas cada duelo con 8 de escudo.",
        pokerNote="+4 cartas de Marea en tu póker.",
        stats={ataque=2, defensa=5, poker=3, dificultad=2},
        cards={"s2_1","s2_1","s2_2","s2_2","s2_3","s2_4","s2_4","s2_5","s3_2","s1_3","s4_4","s1_2","s2_22","s1_22"}},
    {id="thorn", name="Pacto de zarzas", price=150, suit=3, art="s3_6", hp=40,
        style="Crecimiento",
        summary="Criaturas que crecen cada turno y espinas que castigan al que ataca.",
        passive="Tus criaturas entran con +1 de salud.",
        pokerNote="+4 cartas de Zarza en tu póker.",
        stats={ataque=3, defensa=4, poker=3, dificultad=3},
        cards={"s3_1","s3_1","s3_2","s3_2","s3_3","s3_3","s3_4","s3_5","s2_2","s2_1","s1_2","s4_4","s3_22","s3_24"}},
    {id="eclipse", name="Velo del eclipse", price=250, suit=4, art="s4_6", hp=40,
        style="Control y combos",
        summary="Maná extra, criaturas letales y eliminación. Difícil, pero muy potente.",
        passive="Tienes 1 de maná máximo extra y puedes cambiar cartas de póker dos veces por turno.",
        pokerNote="+4 cartas de Eclipse en tu póker (más maná con tus bazas).",
        stats={ataque=3, defensa=2, poker=5, dificultad=4},
        cards={"s4_1","s4_1","s4_2","s4_2","s4_4","s4_4","s4_5","s4_3","s1_3","s2_3","s1_1","s2_2","s4_22","s1_22"}},
}
K.deckById = {}
for _, d in ipairs(K.decks) do K.deckById[d.id] = d end

-- Rivales. art = carta cuya ilustración sirve de retrato.
K.enemies = {
    -- Acto 1
    {id="polilla", act=1, kind="duel", name="Polilla de cera", title="Merodeadora de velas", art="s1_2", hp=16, suit=1,
        deck={"s1_1","s1_1","s1_2","s1_2","s4_1","s1_3","s3_1","s2_1","s1_5"}},
    {id="contrabandista", act=1, kind="duel", name="Contrabandista de sal", title="Mercader sin puerto", art="s2_1", hp=17, suit=2,
        deck={"s2_1","s2_1","s2_2","s2_2","s1_1","s2_3","s3_2","s2_4","s4_1"}},
    {id="jardinero", act=1, kind="duel", name="Jardinero mudo", title="Poda lo que no florece", art="s3_2", hp=18, suit=3,
        deck={"s3_1","s3_1","s3_2","s3_2","s3_3","s2_2","s1_2","s1_1","s4_1"}},
    {id="acolita", act=1, kind="duel", name="Acólita del velo", title="Guarda la llave", art="s4_1", hp=16, suit=4,
        deck={"s4_1","s4_1","s4_2","s4_4","s1_1","s2_1","s3_3","s4_4","s1_3"}},
    {id="guardia", act=1, kind="elite", name="Guardián de sal", title="Élite · Juró no rendirse", art="s2_4", hp=24, suit=2,
        deck={"s2_4","s2_4","s2_2","s2_2","s2_1","s2_1","s2_5","s1_3","s4_4","s2_3"},
        passive="Empieza cada turno con 1 de escudo.", rule={turnShield=1}},
    {id="farolera", act=1, kind="boss", name="La Farolera", title="Guardiana del puente", art="s1_7", hp=28, suit=1,
        deck={"s1_1","s1_1","s1_2","s1_2","s1_3","s1_5","s4_1","s2_1","s1_7","s3_1"},
        passive="Sus bazas de póker hacen +1 de daño.", rule={pokerDamage=1}},
    -- Acto 2
    {id="hada", act=2, kind="duel", name="Hada sin nombre", title="Baila entre la hojarasca", art="s3_3", hp=22, suit=3,
        deck={"s3_3","s3_3","s3_1","s3_2","s3_4","s3_5","s2_2","s1_3","s3_2","s3_4"}},
    {id="cerrajero", act=2, kind="duel", name="Cerrajero de niebla", title="Abre lo que no existe", art="s4_2", hp=22, suit=4,
        deck={"s4_2","s4_1","s4_1","s4_4","s4_4","s4_5","s1_3","s2_3","s4_3","s1_2"}},
    {id="fenix", act=2, kind="duel", name="Fénix menor", title="Aún aprende a arder", art="s1_3", hp=22, suit=1,
        deck={"s1_3","s1_3","s1_1","s1_2","s1_2","s1_5","s1_4","s4_4","s2_1","s1_1"}},
    {id="nautilo", act=2, kind="duel", name="Nautilo antiguo", title="Cuenta las mareas", art="s2_2", hp=23, suit=2,
        deck={"s2_2","s2_2","s2_4","s2_1","s2_5","s2_3","s3_2","s3_4","s1_3","s2_4"}},
    {id="ciervo", act=2, kind="elite", name="Ciervo de espinas", title="Élite · Señor de la linde", art="s3_4", hp=28, suit=3,
        deck={"s3_4","s3_4","s3_1","s3_1","s3_2","s3_3","s3_5","s3_6","s2_2","s1_2","s3_3"},
        passive="Sus criaturas entran con +1 de salud.", rule={unitHp=1}},
    {id="cartografo", act=2, kind="boss", name="El Cartógrafo", title="Maestro de la marea", art="s2_9", hp=34, suit=2,
        deck={"s2_4","s2_2","s2_1","s2_1","s2_5","s2_3","s2_6","s1_3","s4_4","s2_7","s1_2"},
        passive="Empieza cada turno con 2 de escudo.", rule={turnShield=2}},
    -- Acto 3
    {id="ojo", act=3, kind="duel", name="El Ojo que no duerme", title="Te vio llegar", art="s4_5", hp=28, suit=4,
        deck={"s4_5","s4_4","s4_4","s4_1","s4_1","s4_6","s4_3","s1_3","s2_3","s1_4","s4_2"}},
    {id="golem", act=3, kind="duel", name="Golem de lava", title="Camina sobre brasas", art="s1_4", hp=29, suit=1,
        deck={"s1_4","s1_2","s1_2","s1_3","s1_1","s1_5","s3_4","s2_4","s1_1","s4_1","s2_1"}},
    {id="rosa", act=3, kind="duel", name="Rosa negra", title="Florece en la noche", art="s3_5", hp=28, suit=3,
        deck={"s3_4","s3_4","s3_5","s3_2","s3_6","s3_3","s3_1","s4_4","s2_2","s3_8","s1_3"}},
    {id="templo", act=3, kind="duel", name="Templo sumergido", title="Canta bajo el agua", art="s2_5", hp=28, suit=2,
        deck={"s2_4","s2_4","s2_5","s2_6","s2_2","s2_2","s2_3","s3_4","s4_4","s2_1","s1_3"}},
    {id="devorasol", act=3, kind="elite", name="Devorasol", title="Élite · Hambre de luz", art="s4_6", hp=33, suit=4,
        deck={"s4_6","s4_4","s4_4","s4_1","s4_1","s4_5","s4_2","s1_3","s3_4","s4_3","s2_1"},
        passive="Recupera 2 de vida al empezar su turno.", rule={turnHeal=2}},
    {id="reina", act=3, kind="boss", name="La Reina Velada", title="Dueña de la última mesa", art="s4_10", hp=38, suit=4,
        deck={"s4_6","s4_4","s4_4","s4_5","s4_1","s4_10","s3_4","s2_4","s1_3","s4_2","s4_1","s2_1"},
        passive="Sus criaturas entran con +1/+1.", rule={unitBuff=1}},
}
K.enemyById = {}
K.baseEnemy = {}
for _, e in ipairs(K.enemies) do K.enemyById[e.id] = e; K.baseEnemy[e.id] = true end

K.relics = {
    {id="brasa",   name="Brasa perpetua",  icon=1, text="Tus bazas de póker hacen +1 de daño si llevan Ascuas."},
    {id="sal",     name="Vidrio de sal",   icon=2, text="Tus bazas dan +1 de escudo si llevan Marea."},
    {id="semilla", name="Semilla dorada",  icon=3, text="Tus bazas curan +1 si llevan Zarza."},
    {id="aguja",   name="Aguja lunar",     icon=4, text="Tus bazas dan +1 de maná si llevan Eclipse."},
    {id="dado",    name="Dado trucado",    icon=5, text="Puedes cambiar cartas de póker una vez más por turno."},
    {id="marcada", name="Baraja marcada",  icon=6, text="Tu primera baza de cada duelo tiene +3 de potencia."},
    {id="reloj",   name="Reloj de arena",  icon=7, text="Empiezas cada duelo con 1 de maná máximo extra."},
    {id="corona",  name="Corona de espinas", icon=8, text="Tus criaturas tienen Espinas."},
    {id="farol",   name="Farol de bronce", icon=9, text="Empiezas cada duelo con 6 de escudo."},
    {id="caliz",   name="Cáliz de rocío",  icon=10, text="Al ganar un duelo, recuperas 6 de vida."},
    {id="moneda",  name="Moneda de dos caras", icon=11, text="Ganas un 40% más de fichas."},
    {id="pluma",   name="Pluma de fénix",  icon=12, text="La primera vez que fueras a caer, te quedas con 12 de vida."},
    {id="lente",   name="Lente de amatista", icon=13, text="Tu primer hechizo de cada turno cuesta 1 menos."},
    {id="estandarte", name="Estandarte",   icon=14, text="Tus criaturas entran con +1 de ataque."},
    {id="grimorio", name="Grimorio",       icon=15, text="Robas 1 carta más al empezar cada duelo."},
    {id="comodin", name="Comodín de ónice", icon=16, text="Carta alta y Pareja tienen +1 de potencia."},
}
K.relicById = {}
for _, r in ipairs(K.relics) do K.relicById[r.id] = r end

K.nodeTypes = {
    duel     = {name="Duelo",     text="Un rival normal. Ganas fichas y eliges una carta."},
    elite    = {name="Élite",     text="Rival difícil. Recompensa: una reliquia y mejores cartas."},
    shop     = {name="Mercader",  text="Compra cartas y reliquias con tus fichas, o quita cartas del mazo."},
    rest     = {name="Hoguera",   text="Descansa para recuperar vida o mejora una carta."},
    event    = {name="Misterio",  text="Un encuentro extraño. Puede salir bien… o no."},
    treasure = {name="Tesoro",    text="Un cofre con una reliquia."},
    boss     = {name="Guardián",  text="El guardián de este acto."},
}

K.acts = {"El puente de las velas", "La marea de vidrio", "La última mesa"}

-- Sucesos. Cada opción tiene un id que resuelve run.lua.
K.events = {
    {id="croupier", title="El croupier ciego", art="s4_4",
        text="Una mesa iluminada por una sola vela. El croupier baraja sin mirar: «Apuesta tu sangre y te daré algo raro».",
        options={{id="blood_card", label="Apostar 7 de vida", hint="Consigues una carta Rara o mejor."},
                 {id="leave", label="Seguir camino", hint=""}}},
    {id="fuente", title="Fuente de azogue", art="s2_1",
        text="El agua plateada refleja una versión de ti que no está herida.",
        options={{id="heal_full", label="Beber", hint="Recuperas toda tu vida."},
                 {id="upgrade2", label="Mojar tus cartas", hint="Mejora 2 cartas al azar."}}},
    {id="altar", title="Altar del eclipse", art="s4_5",
        text="Un altar hambriento. Acepta ofrendas de papel.",
        options={{id="remove", label="Ofrecer una carta", hint="Quita una carta de tu mazo."},
                 {id="gold_hp", label="Ofrecer sangre", hint="Pierdes 5 de vida, ganas 60 fichas."},
                 {id="leave", label="Marcharte", hint=""}}},
    {id="apuesta", title="Mesa de apuestas", art="s4_8",
        text="Un jugador de sombrero alto te invita a una mano rápida. Si sacas pareja o más, ganas.",
        options={{id="bet", label="Apostar 25 fichas", hint="Si ganas, recibes 70."},
                 {id="leave", label="No apostar", hint=""}}},
    {id="biblioteca", title="Biblioteca hundida", art="s2_5",
        text="Entre estanterías inundadas flotan tres cartas intactas.",
        options={{id="free_card", label="Tomar una", hint="Elige 1 de 3 cartas."},
                 {id="leave", label="Dejarlas", hint=""}}},
    {id="cofre", title="Cofre de espinas", art="s3_5",
        text="Un cofre envuelto en zarzas. Dentro brilla algo valioso.",
        options={{id="thorn_relic", label="Abrirlo a la fuerza", hint="Pierdes 8 de vida, ganas una reliquia."},
                 {id="leave", label="Dejarlo", hint=""}}},
}
K.eventById = {}
for _, e in ipairs(K.events) do K.eventById[e.id] = e end

-- Sobres del bazar (fuera de la expedición, se pagan con oro).
K.packs = {
    {id="vela", name="Sobre de vela", price=60, count=4, art="s1_7", suit=1,
        text="4 cartas Raras o mejores",
        odds={0, 0.72, 0.21, 0.07}, guarantee=2},
    {id="eclipse", name="Sobre de eclipse", price=120, count=5, art="s4_6", suit=4,
        text="5 cartas · al menos 1 Mítica o Arcano",
        odds={0, 0.45, 0.35, 0.20}, guarantee=3},
    {id="arcano", name="Sobre de arcanos", price=200, count=3, art="s4_8", suit=2,
        text="3 cartas · todas Arcano",
        odds={0, 0, 0, 1}, guarantee=4},
    {id="forja", name="Sobre de la forja", price=100, count=4, art="s1_4", suit=3,
        text="4 artefactos y equipos",
        odds={0.35, 0.45, 0.15, 0.05}, types={artifact=true, equip=true}},
    {id="prisma", name="Sobre prismático", price=160, count=4, art="s4_10", suit=4,
        text="4 cartas · foils y full art mucho más fáciles",
        odds={0, 0.5, 0.35, 0.15}, special=.6, foil=.5, full=.45, guarantee=3},
    {id="abismo", name="Sobre del Abismo", price=150, count=4, art="s4_10", suit=2, set="abismo",
        text="4 cartas de la colección Ecos del Abismo (solo aquí)",
        odds={0.4, 0.38, 0.16, 0.06}, guarantee=2},
}
for _, p in ipairs(K.packs) do p.foil = p.foil or .05; p.full = p.full or .04 end
-- los sobres se muestran de más barato a más caro
table.sort(K.packs, function(a, b) return a.price < b.price end)
K.dupGold = {8, 18, 35, 50}

return K
