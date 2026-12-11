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
        cards={"s4_1","s4_1","s4_2","s4_2","s4_4","s4_4","s4_5","s4_3","s1_3","s2_3","s4_52","s4_58","s4_22","s1_22"}},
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
        deck={"s4_1","s4_1","s4_2","s4_4","s1_1","s2_1","s3_3","s4_4","s1_3","s4_53"}},
    {id="guardia", act=1, kind="elite", name="Guardián de sal", title="Élite · Juró no rendirse", art="s2_4", hp=24, suit=2,
        deck={"s2_4","s2_4","s2_2","s2_2","s2_1","s2_1","s2_5","s1_3","s4_4","s2_3"},
        passive="Empieza cada turno con 1 de escudo.", rule={turnShield=1}},
    {id="farolera", act=1, kind="boss", name="La Farolera", title="Guardiana del puente", art="s1_7", hp=28, suit=1,
        deck={"s1_1","s1_1","s1_2","s1_2","s1_3","s1_5","s4_1","s2_1","s1_7","s3_1"},
        passive="Sus bazas de póker hacen +1 de daño.", rule={pokerDamage=1}},
    -- Acto 2
    {id="hada", act=2, kind="duel", name="Hada sin nombre", title="Baila entre la hojarasca", art="s3_3", hp=22, suit=3,
        deck={"s3_3","s3_3","s3_1","s3_2","s3_4","s3_5","s2_2","s1_3","s3_2","s3_4","s3_42"}},
    {id="cerrajero", act=2, kind="duel", name="Cerrajero de niebla", title="Abre lo que no existe", art="s4_2", hp=22, suit=4,
        deck={"s4_2","s4_1","s4_1","s4_4","s4_4","s4_5","s1_3","s2_3","s4_3","s1_2","s4_41","s4_65"}},
    {id="fenix", act=2, kind="duel", name="Fénix menor", title="Aún aprende a arder", art="s1_3", hp=22, suit=1,
        deck={"s1_3","s1_3","s1_1","s1_2","s1_2","s1_5","s1_4","s4_4","s2_1","s1_1","s1_42"}},
    {id="nautilo", act=2, kind="duel", name="Nautilo antiguo", title="Cuenta las mareas", art="s2_2", hp=23, suit=2,
        deck={"s2_2","s2_2","s2_4","s2_1","s2_5","s2_3","s3_2","s3_4","s1_3","s2_4","s2_42"}},
    {id="ciervo", act=2, kind="elite", name="Ciervo de espinas", title="Élite · Señor de la linde", art="s3_4", hp=28, suit=3,
        deck={"s3_4","s3_4","s3_1","s3_1","s3_2","s3_3","s3_5","s3_6","s2_2","s1_2","s3_3","s3_41"},
        passive="Sus criaturas entran con +1 de salud.", rule={unitHp=1}},
    {id="cartografo", act=2, kind="boss", name="El Cartógrafo", title="Maestro de la marea", art="s2_9", hp=34, suit=2,
        deck={"s2_4","s2_2","s2_1","s2_1","s2_5","s2_3","s2_6","s1_3","s4_4","s2_7","s1_2"},
        passive="Empieza cada turno con 2 de escudo.", rule={turnShield=2}},
    -- Acto 3
    {id="ojo", act=3, kind="duel", name="El Ojo que no duerme", title="Te vio llegar", art="s4_5", hp=28, suit=4,
        deck={"s4_5","s4_4","s4_4","s4_1","s4_1","s4_6","s4_3","s1_3","s2_3","s1_4","s4_2","s4_42","s4_67"}},
    {id="golem", act=3, kind="duel", name="Golem de lava", title="Camina sobre brasas", art="s1_4", hp=29, suit=1,
        deck={"s1_4","s1_2","s1_2","s1_3","s1_1","s1_5","s3_4","s2_4","s1_1","s4_1","s2_1","s1_43"}},
    {id="rosa", act=3, kind="duel", name="Rosa negra", title="Florece en la noche", art="s3_5", hp=28, suit=3,
        deck={"s3_4","s3_4","s3_5","s3_2","s3_6","s3_3","s3_1","s4_4","s2_2","s3_8","s1_3","s3_43"}},
    {id="templo", act=3, kind="duel", name="Templo sumergido", title="Canta bajo el agua", art="s2_5", hp=28, suit=2,
        deck={"s2_4","s2_4","s2_5","s2_6","s2_2","s2_2","s2_3","s3_4","s4_4","s2_1","s1_3","s2_41"}},
    {id="devorasol", act=3, kind="elite", name="Devorasol", title="Élite · Hambre de luz", art="s4_6", hp=33, suit=4,
        deck={"s4_6","s4_4","s4_4","s4_1","s4_1","s4_5","s4_2","s1_3","s3_4","s4_3","s2_1","s4_43","s4_89"},
        passive="Recupera 2 de vida al empezar su turno.", rule={turnHeal=2}},
    {id="reina", act=3, kind="boss", name="La Reina Velada", title="Dueña de la última mesa", art="s4_10", hp=38, suit=4,
        deck={"s4_6","s4_4","s4_4","s4_5","s4_1","s4_10","s3_4","s2_4","s1_3","s4_2","s4_1","s2_1","s4_68"},
        passive="Sus criaturas entran con +1/+1.", rule={unitBuff=1}},
}
K.enemyById = {}
K.baseEnemy = {}
for _, e in ipairs(K.enemies) do K.enemyById[e.id] = e; K.baseEnemy[e.id] = true end

-- Rarezas de las reliquias: común, rara y legendaria (las legendarias solo salen de guardianes y de sucesos concretos).
K.relicRarities = {
    common    = {name="Común",      color={.78,.76,.82}, order=1},
    rare      = {name="Rara",       color={.45,.75,1.00}, order=2},
    legendary = {name="Legendaria", color={1.00,.62,.28}, order=3},
}
-- Pesos de cada rareza según de dónde viene la reliquia (R.relicChoices). Peso 0 (o ausente) = no sale de ahí.
-- Duelo: reservado (los duelos normales no dan reliquias). Élite, Guardián (jefe), Mercader (tienda), Tesoro,
-- Suceso (sucesos al azar) y Hoguera («Ofrenda a la llama»). Las legendarias solo se reparten entre guardianes.
K.relicOrigins = {
    duel     = {common=.85, rare=.15},
    elite    = {common=.62, rare=.38},
    boss     = {common=.27, rare=.65, legendary=.08},
    shop     = {common=.62, rare=.38},
    treasure = {common=.50, rare=.50},
    event    = {common=.50, rare=.50},
    rest     = {common=.55, rare=.45},
}

-- icon: número del icono de reserva (1-16) que se pinta mientras no exista art/reliquias/<id>.png.
K.relics = {
    {id="brasa",   name="Brasa perpetua",  icon=1, rarity="common", text="Tus bazas de póker hacen +1 de daño si llevan Ascuas."},
    {id="sal",     name="Vidrio de sal",   icon=2, rarity="common", text="Tus bazas dan +1 de escudo si llevan Marea."},
    {id="semilla", name="Semilla dorada",  icon=3, rarity="common", text="Tus bazas curan +1 si llevan Zarza."},
    {id="aguja",   name="Aguja lunar",     icon=4, rarity="common", text="Tus bazas dan +1 de maná si llevan Eclipse."},
    {id="dado",    name="Dado trucado",    icon=5, rarity="rare", text="Puedes cambiar cartas de póker una vez más por turno."},
    {id="marcada", name="Baraja marcada",  icon=6, rarity="common", text="Tu primera baza de cada duelo tiene +3 de potencia."},
    {id="reloj",   name="Reloj de arena",  icon=7, rarity="rare", text="Empiezas cada duelo con 1 de maná máximo extra."},
    {id="corona",  name="Corona de espinas", icon=8, rarity="rare", text="Tus criaturas tienen Espinas."},
    {id="farol",   name="Farol de bronce", icon=9, rarity="common", text="Empiezas cada duelo con 6 de escudo."},
    {id="caliz",   name="Cáliz de rocío",  icon=10, rarity="common", text="Al ganar un duelo, recuperas 6 de vida."},
    {id="moneda",  name="Moneda de dos caras", icon=11, rarity="common", text="Ganas un 40% más de fichas."},
    {id="pluma",   name="Pluma de fénix",  icon=12, rarity="rare", text="La primera vez que fueras a caer, te quedas con 12 de vida."},
    {id="lente",   name="Lente de amatista", icon=13, rarity="rare", text="Tu primer hechizo de cada turno cuesta 1 menos."},
    {id="estandarte", name="Estandarte",   icon=14, rarity="common", text="Tus criaturas entran con +1 de ataque."},
    {id="grimorio", name="Grimorio",       icon=15, rarity="rare", text="Robas 1 carta más al empezar cada duelo."},
    {id="comodin", name="Comodín de ónice", icon=16, rarity="common", text="Carta alta y Pareja tienen +1 de potencia."},

    -- COMUNES nuevas
    {id="hucha",   name="Hucha del Fiador", icon=11, rarity="common",
        text="Empiezas cada duelo con 1 de escudo por cada 25 fichas que lleves (máx. 8)."},
    {id="balanza", name="Balanza de latón", icon=15, rarity="common",
        text="Todo en el Mercader cuesta un 20% menos."},
    {id="tizon",   name="Tizón de vigilia", icon=1, rarity="common",
        text="Descansar en la hoguera cura un 15% más de tu vida máxima y te da 10 fichas."},
    {id="testigo", name="Testigo del relevo", icon=14, rarity="common",
        text="Tus Refuerzos entran con +2/+2 cuando relevan a una criatura caída."},
    -- RARAS nuevas
    {id="vidriera", name="Vidriera de las Casas", icon=13, rarity="rare",
        text="Si tu baza puntúa con los cuatro palos, gana +1 de daño, escudo, vida y maná."},
    {id="cubilete", name="Cubilete de hueso", icon=5, rarity="rare",
        text="Una vez por turno, un cambio de póker que mejora tu mano no gasta cambio."},
    {id="cascabel", name="Cascabel de bufón", icon=16, rarity="rare",
        text="Empiezas cada duelo con un Comodín extra mezclado en tu baraja de póker."},
    {id="sello",   name="Sello de sangre",  icon=10, rarity="rare",
        text="Tus bazas tienen +3 de potencia, pero cada una te cuesta 2 de vida (sin matarte)."},
    {id="frasco",  name="Frasco de Vesper", icon=4, rarity="rare",
        text="El maná que no gastes al acabar tu turno (hasta 3) se guarda para el siguiente."},
    {id="centinela", name="Pedernal centinela", icon=9, rarity="rare",
        text="Tus instantáneos cuestan 1 menos. Si lanzas uno en el turno rival, robas 1 carta."},
    -- LEGENDARIAS (solo de guardianes y de sucesos concretos)
    {id="boca_abajo", name="La carta boca abajo", icon=6, rarity="legendary",
        text="Al bajar a un tercio de vida (una vez por duelo), tu próxima baza se multiplica x3."},
    {id="venda",   name="Venda del croupier", icon=13, rarity="legendary",
        text="Cada turno se reparten tres manos de póker y te quedas con la mejor."},
    {id="cuatro_sillas", name="Las cuatro sillas", icon=8, rarity="legendary",
        text="Si empiezas tu turno con los cuatro carriles ocupados: +1/+1 a todas y +1 de maná."},
    {id="cuerno",  name="Cuerno de la Vigilia", icon=1, rarity="legendary",
        text="Si tu baza es Trío o mejor, tus criaturas atacan al instante (y otra vez al final)."},
    {id="pagina",  name="Página en blanco", icon=15, rarity="legendary",
        text="En cada Mercader, la primera reliquia en venta es gratis."},
}
-- Rareza de una reliquia: {key, name, color, order}
function K.relicRar(r)
    local key = r and r.rarity or "common"
    local d = K.relicRarities[key] or K.relicRarities.common
    return {key=key, name=d.name, color=d.color, order=d.order}
end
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

-- Sucesos: escenas de diálogo por pasos con personajes que recuerdan (ver data/sucesos.lua y game/LORE.md).
-- Cada suceso lleva sus nodos de conversación y sus opciones; los efectos los resuelve run.lua (R.resolveEvent).
local sucesos = require("data.sucesos")
K.speakers = sucesos.speakers
K.events = sucesos.events
K.eventById = {}
for _, e in ipairs(K.events) do K.eventById[e.id] = e end

-- Sobres del bazar (fuera de la expedición, se pagan con oro).
K.packs = {
    {id="vela", name="Sobre de vela", price=60, count=4, art="s1_7", suit=1,
        text="4 cartas Raras o mejores",
        odds={0, 0.9, 0.08, 0.02}, guarantee=2},
    {id="eclipse", name="Sobre de eclipse", price=120, count=5, art="s4_6", suit=4,
        text="5 cartas · al menos 1 Mítica o Arcano",
        odds={0, 0.72, 0.2, 0.08}, guarantee=3},
    {id="arcano", name="Sobre de arcanos", price=200, count=3, art="s4_8", suit=2,
        text="3 cartas · todas Arcano",
        odds={0, 0, 0, 1}, guarantee=4, foil=.30},
    {id="forja", name="Sobre de la forja", price=100, count=4, art="s1_4", suit=3,
        text="4 artefactos y equipos",
        odds={0.5, 0.39, 0.09, 0.02}, types={artifact=true, equip=true}},
    {id="prisma", name="Sobre prismático", price=160, count=4, art="s4_10", suit=4,
        text="4 cartas · foils y full art mucho más fáciles",
        odds={0, 0.7, 0.22, 0.08}, special=.6, foil=.30, full=.45, guarantee=3},
    -- Todas las cartas son foil. Su arte (art/sobres/foil*.png) puede faltar: entonces usa el del prismático.
    {id="foil", name="Sobre de foils", price=180, count=3, art="s4_7", suit=4, allFoil=true, artFallback="prisma",
        text="3 cartas · todas foil",
        odds={0, 0.7, 0.22, 0.08}, foil=1},
    -- Solo cartas de la Casa de Eclipse (onlySuit): las «cartas sombrías» de la gran ampliación y las de siempre.
    {id="sombras", name="Sobre de las sombras", price=130, count=5, art="s4_41", suit=4, onlySuit=4,
        text="5 cartas de la Casa de Eclipse · al menos 1 Rara",
        odds={0.45, 0.4, 0.11, 0.04}, guarantee=2},
    {id="abismo", name="Sobre del Abismo", price=150, count=4, art="s4_10", suit=2, set="abismo",
        text="4 cartas de la colección Ecos del Abismo (solo aquí)",
        odds={0.5, 0.37, 0.1, 0.03}, guarantee=2},
}
-- foil POR SOBRE (no por carta): 3 % en los normales, 30 % en arcanos y prismático (si trae, 15 % de que sean 2; máx. 2). El de foils, todo foil
for _, p in ipairs(K.packs) do p.foil = p.foil or .03; p.full = p.full or .04 end
-- los sobres se muestran de más barato a más caro
table.sort(K.packs, function(a, b) return a.price < b.price end)
K.dupGold = {8, 18, 35, 50}

return K
