-- Catálogo de cartas de fantasía de Vesperal.
local C = {}

C.suits = {
    {key="ascuas", name="Ascuas",  color={1.00,.45,.30}, dark={.36,.09,.06}, effect="Daño",   verb="daño al rival"},
    {key="marea",  name="Marea",   color={.36,.80,1.00}, dark={.05,.18,.32}, effect="Escudo", verb="escudo"},
    {key="zarza",  name="Zarza",   color={.52,.92,.46}, dark={.08,.24,.09}, effect="Vida",   verb="vida"},
    {key="eclipse",name="Eclipse", color={.76,.56,1.00}, dark={.18,.08,.32}, effect="Maná",   verb="maná extra"},
}

C.rarities = {
    {name="Común",  color={.78,.76,.82}},
    {name="Rara",   color={.45,.75,1.00}},
    {name="Mítica", color={1.00,.62,.28}},
    {name="Arcano", color={1.00,.86,.45}},
}

C.keywords = {
    haste   = {name="Prisa",     text="Ataca en el mismo turno en que entra."},
    flying  = {name="Vuelo",     text="Ignora a la criatura de enfrente y golpea directamente al rival."},
    aegis   = {name="Égida",     text="Ignora el primer daño que recibe."},
    thorns  = {name="Espinas",   text="Cuando la atacan, hace 2 de daño al atacante."},
    deadly  = {name="Letal",     text="Destruye a cualquier criatura a la que haga daño."},
    drain   = {name="Vampírico", text="Al hacer daño, recuperas esa misma vida."},
    grow    = {name="Crece",     text="Gana +1/+1 al empezar tu turno."},
    vengeance = {name="Venganza", text="Si una criatura la mata atacándola, esa criatura también muere."},
    echo    = {name="Eco",       text="La primera vez que muere, vuelve a tu mano."},
    stealth = {name="Acecho",    text="Los hechizos y efectos del rival no pueden elegirla hasta que ataque."},
    fury    = {name="Ira",       text="Tiene +2 de ataque mientras esté herida."},
    brutal  = {name="Daño brutal", text="Si mata a una criatura que tiene un Refuerzo detrás, el daño que sobra golpea también al Refuerzo."},
}
C.keywordOrder = {"haste","flying","stealth","aegis","thorns","deadly","drain","grow","fury","echo","vengeance","brutal"}
-- Términos de la Casa de Eclipse (no son palabras clave de criatura: se explican en la ayuda de la carta que los usa).
C.terms = {
    foresee = {name="Augurio", text="Augurio N: miras las N primeras cartas de tu mazo y te llevas a la mano la de mayor coste. Las demás vuelven, boca abajo, al fondo del mazo."},
    combo   = {name="Combo", text="Efecto extra si ya has jugado otra carta en este mismo turno."},
    silence = {name="Silencio", text="La criatura se queda sin habilidades: deja de tener Vuelo, Prisa y las demás, pierde su Égida y ya no hace nada al morir, en cada turno ni como aura. Sigue con el mismo ataque y vida."},
    unveil  = {name="Al desvelarse", text="Efecto que se activa cuando la criatura sale del Acecho al atacar."},
    devour  = {name="Devorar", text="Destruye a tu otra criatura más débil (primero las fichas) y gana su ataque y su salud."},
    pilfer  = {name="Robar del rival", text="La primera carta del mazo del rival pasa a tu mano (si está llena, a tu descarte)."},
    ghost   = {name="Copia fugaz", text="Se desvanece al usarla: no vuelve a tu descarte."},
}
C.termOrder = {"foresee", "combo", "silence", "unveil", "devour", "pilfer", "ghost"}
C.keywords.reinforce = {name="Refuerzo", text="Se pone detrás de una criatura tuya. Cuesta su maná + el de esa criatura. Cuando la maten, el Refuerzo ocupa su carril y ataca al instante a quien la mató."}
-- Refuerzos que actúan detrás y parejas (se explican en la ayuda de la carta que los usa)
C.terms.behind = {name="Detrás", text="Efecto de un Refuerzo mientras está detrás de una criatura tuya. Si silencian a esa criatura, lo pierde."}
C.terms.pair = {name="Pareja", text="Refuerzo que nombra a su principal. Juntos: lo que gana el principal mientras el Refuerzo está detrás de él. Si cae: lo que pasa cuando el principal muere y el Refuerzo ocupa su carril."}
C.termOrder[#C.termOrder+1] = "behind"
C.termOrder[#C.termOrder+1] = "pair"

-- type: "unit" o "spell".
-- target (hechizos): none, enemy_any (criatura enemiga o rival), enemy_unit, ally_unit, any_unit.
-- v = valor principal; uv = valor mejorado. Los hechizos sin valor bajan su coste al mejorarse.
local list = {
    -- ASCUAS
    {id="s1_1", name="Fósforo", type="unit", cost=1, atk=2, hp=1, kw={haste=true},
        flavor="Se enciende al oír su nombre."},
    {id="s1_2", name="Carbón vivo", type="unit", cost=2, atk=2, hp=3, death={"hero_damage",2},
        text="Al morir: 2 de daño al rival.", flavor="Bajo la ceniza, espera otra aurora."},
    {id="s1_3", name="Pájaro de ceniza", type="unit", cost=3, atk=3, hp=2, kw={flying=true},
        flavor="Deja un amanecer tras cada incendio."},
    {id="s1_4", name="Horno errante", type="unit", cost=5, atk=5, hp=6, enter={"damage_front",3},
        text="Al entrar: 3 de daño a la criatura de enfrente.", flavor="Los herreros le piden fuego prestado."},
    {id="s1_5", name="Pira de cristal", type="spell", cost=2, target="enemy_any", effect="damage", v=3, uv=4,
        text="Haz $ de daño a una criatura enemiga o al rival.", flavor="Hasta el cristal tiene un punto de ignición."},
    {id="s1_6", name="Corona de lava", type="spell", cost=5, target="none", effect="damage_all_enemy", v=2, uv=3,
        text="Haz $ de daño a cada criatura enemiga y al rival.", flavor="El rey ardió. La corona siguió reinando."},
    {id="s1_7", name="El Mago", type="unit", cost=3, atk=2, hp=3, aura={poker=1},
        text="Tus bazas de póker tienen +1 de potencia.", flavor="Siempre guarda un truco entre las mangas."},
    {id="s1_8", name="La Fuerza", type="unit", cost=4, atk=4, hp=4, aura={atk=1},
        text="Tus otras criaturas tienen +1 de ataque.", flavor="La leona bajó la cabeza por voluntad propia."},
    {id="s1_9", name="La Torre", type="spell", cost=10, target="none", effect="destroy_all",
        text="Destruye todas las criaturas.", flavor="Cayó primero la campana."},
    {id="s1_10", name="El Sol", type="unit", cost=7, atk=5, hp=6, kw={flying=true}, enter={"damage_enemy_units",2},
        text="Al entrar: 2 de daño a cada criatura enemiga.", flavor="Hasta los muertos recuerdan su calor."},
    -- MAREA
    {id="s2_1", name="Gota de azogue", type="unit", cost=1, atk=1, hp=2, enter={"shield",2},
        text="Al entrar: ganas 2 de escudo.", flavor="Una gota basta para reflejar el cielo."},
    {id="s2_2", name="Concha errante", type="unit", cost=2, atk=1, hp=3, kw={aegis=true},
        flavor="Lleva todas sus mareas a cuestas."},
    {id="s2_3", name="Mar de vidrio", type="spell", cost=2, target="any_unit", effect="bounce",
        text="Devuelve una criatura a la mano de su dueño.", flavor="Las olas se rompieron sin mojar la orilla."},
    {id="s2_4", name="Guardia de sal", type="unit", cost=3, atk=2, hp=5, enter={"shield",3},
        text="Al entrar: ganas 3 de escudo.", flavor="La sal guarda el nombre de quien juró."},
    {id="s2_5", name="Templo sumergido", type="spell", cost=3, target="none", effect="draw_shield", v=3, uv=5,
        text="Roba 2 cartas y gana $ de escudo.", flavor="Las plegarias aún suben en burbujas."},
    {id="s2_6", name="Leviatán lunar", type="unit", cost=7, atk=6, hp=8, enter={"stun_enemy_units"},
        text="Al entrar: aturde a todas las criaturas enemigas.", flavor="La luna le marca el rumbo."},
    {id="s2_7", name="La Sacerdotisa", type="unit", cost=2, atk=1, hp=3, aura={swap=1},
        text="Puedes cambiar cartas de póker una vez más por turno.", flavor="Escucha lo que cuentan las aguas quietas."},
    {id="s2_8", name="El Carro", type="unit", cost=5, atk=4, hp=4, kw={haste=true}, enter={"bounce_front"},
        text="Al entrar: devuelve a la mano la criatura de enfrente.", flavor="La marea abrió paso a sus ruedas."},
    {id="s2_9", name="La Templanza", type="spell", cost=4, target="none", effect="heal_shield", v=5, uv=7,
        text="Recuperas $ de vida y ganas $ de escudo.", flavor="Mezcla dos mares sin derramar una gota."},
    {id="s2_10", name="La Luna", type="spell", cost=6, target="none", effect="bounce_all_enemy",
        text="Devuelve todas las criaturas enemigas a la mano del rival.", flavor="A veces la luna se refleja antes de salir."},
    -- ZARZA
    {id="s3_1", name="Brote de plata", type="unit", cost=1, atk=0, hp=2, kw={grow=true},
        flavor="El bosque empieza por un brote."},
    {id="s3_2", name="Seta de rocío", type="unit", cost=2, atk=1, hp=3, enter={"heal",3},
        text="Al entrar: recuperas 3 de vida.", flavor="La primera gota de rocío es su corona."},
    {id="s3_3", name="Hada de la hojarasca", type="unit", cost=2, atk=2, hp=1, kw={flying=true}, enter={"buff_random_ally",1},
        text="Al entrar: otra criatura tuya gana +1/+1.", flavor="Quédate quieto. Está cruzando el camino."},
    {id="s3_4", name="Ciervo de espinas", type="unit", cost=4, atk=3, hp=6, kw={thorns=true},
        flavor="Lleva la linde del bosque en sus astas."},
    {id="s3_5", name="Rosal de obsidiana", type="spell", cost=3, target="ally_unit", effect="buff_thorns", v=2, uv=3,
        text="Una criatura tuya gana +$/+$ y Espinas.", flavor="Cada espina protege un juramento."},
    {id="s3_6", name="Corazón del bosque", type="unit", cost=6, atk=4, hp=8, turn={"buff_others",1},
        text="Al empezar tu turno: tus otras criaturas ganan +1/+1.", flavor="Hay veranos enteros entre sus anillos."},
    {id="s3_7", name="La Emperatriz", type="unit", cost=4, atk=3, hp=5, enter={"buff_others",2},
        text="Al entrar: tus otras criaturas ganan +2/+2.", flavor="Donde pisa, el invierno pierde terreno."},
    {id="s3_8", name="El Ermitaño", type="unit", cost=3, atk=2, hp=4, turn={"heal",2},
        text="Al empezar tu turno: recuperas 2 de vida.", flavor="Apaga el farol al llegar a casa."},
    {id="s3_9", name="La Estrella", type="spell", cost=3, target="none", effect="heal_buff", v=6, uv=8,
        text="Recuperas $ de vida. Tus criaturas ganan +1/+1.", flavor="Cayó en un lago y germinó."},
    {id="s3_10", name="El Mundo", type="unit", cost=8, atk=7, hp=9, kw={aegis=true,grow=true},
        flavor="Sus raíces enlazan todos los caminos."},
    -- ECLIPSE
    {id="s4_1", name="Sombra breve", type="unit", cost=1, atk=1, hp=1, kw={deadly=true},
        flavor="La luz de la vela no llegó a tocarla."},
    {id="s4_2", name="Llave de niebla", type="spell", cost=0, target="none", effect="mana", v=2, uv=3,
        text="Ganas $ de maná este turno.", flavor="Solo gira en las cerraduras que sueñas."},
    {id="s4_3", name="Espejo ciego", type="spell", cost=3, target="enemy_unit", effect="copy", gray=.7, artY=.12,
        text="Crea una copia de la carta de una criatura enemiga en tu lado de ese carril. Al estar ciego, no copia sus mejoras ni sus equipos.",
        flavor="Devuelve el rostro de quien te está esperando."},
    {id="s4_4", name="Umbral vacío", type="unit", cost=3, atk=3, hp=3, kw={drain=true},
        flavor="Tras el umbral, las horas pesan."},
    {id="s4_5", name="Ojo de la noche", type="spell", cost=3, target="enemy_unit", effect="destroy_small", v=4, uv=5,
        text="Destruye una criatura enemiga con $ o menos de salud.", flavor="Parpadea una vez cada siglo."},
    {id="s4_6", name="Devorasol", type="unit", cost=7, atk=6, hp=6, kw={flying=true,drain=true},
        flavor="El alba llegó con una estrella menos."},
    {id="s4_7", name="El Loco", type="unit", cost=1, atk=1, hp=1, kw={haste=true}, death={"draw",2},
        text="Al morir: robas 2 cartas.", flavor="Dio el primer paso sin mirar abajo."},
    {id="s4_8", name="La Rueda", type="spell", cost=1, target="none", effect="wheel", v=2, uv=3,
        text="Nuevas 5 cartas de póker y tu baza gana +$ de potencia este turno.", flavor="Las agujas del reloj giraron con ella."},
    {id="s4_9", name="La Muerte", type="spell", cost=5, target="any_unit", effect="reap",
        text="Destruye una criatura. Recuperas tanta vida como salud tenía.", flavor="Vino a podar lo que ya no florecía."},
    {id="s4_10", name="El Juicio", type="unit", cost=6, atk=5, hp=5, enter={"destroy_strongest"},
        text="Al entrar: destruye la criatura enemiga con más ataque.", flavor="Al nombrarte, el coro guardó silencio."},

    -- AMPLIACIÓN · ASCUAS
    {id="s1_11", name="Salamandra forjadora", type="unit", cost=2, atk=2, hp=2, rar=1, artOf="s1_1", enter={"summon",1,"t_chispa"},
        text="Al entrar: crea una Chispa 1/1 con Prisa, como Refuerzo.", flavor="Cada escama, un yunque diminuto."},
    {id="s1_12", name="Gnomo pirómano", type="unit", cost=3, atk=3, hp=2, rar=2, artOf="s1_2", turn={"damage_random_enemy",1},
        text="Al empezar tu turno: 1 de daño a una criatura enemiga al azar.", flavor="Nadie le prestó cerillas. Nadie."},
    {id="s1_13", name="Coloso de magma", type="unit", cost=6, atk=6, hp=6, rar=3, artOf="s1_4", enter={"damage_enemy_units",1},
        text="Al entrar: 1 de daño a todas las criaturas enemigas.", flavor="La montaña decidió caminar."},
    {id="s1_14", name="Lluvia de brasas", type="spell", cost=3, target="none", effect="damage_split", v=5, uv=7, rar=1, artOf="s1_5",
        text="Reparte $ de daño al azar entre los enemigos.", flavor="Ningún tejado aguanta."},
    {id="s1_15", name="Furia del volcán", type="spell", cost=2, target="none", effect="poker_mult", v=2, uv=3, rar=2, artOf="s1_6",
        text="Tu próxima baza de este turno se multiplica x$.", flavor="Primero un temblor. Después, todo."},
    {id="s1_16", name="Brasero eterno", type="artifact", cost=2, target="none", rar=1, artOf="s1_2", turn={"hero_damage",1},
        text="Al empezar tu turno: 1 de daño al rival.", flavor="Nadie recuerda quién lo encendió."},
    {id="s1_17", name="Corona de llamas", type="artifact", cost=4, target="none", rar=3, artOf="s1_7", aura={atk=1},
        text="Tus criaturas tienen +1 de ataque.", flavor="Quema solo a quien no la merece."},
    {id="s1_18", name="Espada flamígera", type="equip", cost=2, target="ally_unit", rar=1, artOf="s1_3", equip={atk=2, kw="haste"},
        text="Equipa: +2 de ataque y Prisa.", flavor="Corta el aire y lo deja ardiendo."},
    {id="s1_19", name="Guantelete de ceniza", type="equip", cost=3, target="ally_unit", rar=2, artOf="s1_4", equip={atk=3, hp=1},
        text="Equipa: +3/+1.", flavor="Pesa lo que pesa un juramento."},
    {id="s1_20", name="Fénix del alba", type="unit", cost=5, atk=4, hp=3, rar=4, artOf="s1_3", kw={flying=true}, death={"summon",2,"t_chispa"},
        text="Al morir: crea dos Chispas 1/1 con Prisa.", flavor="Se apaga para encender a otros."},
    -- AMPLIACIÓN · MAREA
    {id="s2_11", name="Tortuga de coral", type="unit", cost=2, atk=1, hp=4, rar=1, artOf="s2_3", kw={aegis=true},
        flavor="Su casa es más vieja que el puerto."},
    {id="s2_12", name="Sirena de bruma", type="unit", cost=3, atk=2, hp=3, rar=2, artOf="s2_1", enter={"stun_front"},
        text="Al entrar: aturde a la criatura de enfrente.", flavor="Canta y el mundo se queda quieto."},
    {id="s2_13", name="Leviatán dormido", type="unit", cost=7, atk=7, hp=8, rar=3, artOf="s2_4", enter={"shield",5},
        text="Al entrar: ganas 5 de escudo.", flavor="Si despierta, que nos pille lejos."},
    {id="s2_14", name="Marea creciente", type="spell", cost=2, target="none", effect="aegis_all", rar=2, artOf="s2_5",
        text="Tus criaturas ganan Égida.", flavor="El agua sube y lo cubre todo."},
    {id="s2_15", name="Torbellino", type="spell", cost=1, target="none", effect="draw", v=2, uv=3, rar=1, artOf="s2_6",
        text="Roba $ cartas.", flavor="Lo que se lleva, lo devuelve."},
    {id="s2_16", name="Faro de sal", type="artifact", cost=3, target="none", rar=1, artOf="s2_2", turn={"shield",2},
        text="Al empezar tu turno: ganas 2 de escudo.", flavor="Ilumina a los que vuelven."},
    {id="s2_17", name="Concha del oráculo", type="artifact", cost=2, target="none", rar=2, artOf="s2_3", aura={swap=1},
        text="Tienes 1 cambio de póker más por turno.", flavor="Escucha y oirás tu próxima mano."},
    {id="s2_18", name="Escudo de nácar", type="equip", cost=1, target="ally_unit", rar=1, artOf="s2_3", equip={hp=3, kw="aegis"},
        text="Equipa: +3 de salud y Égida.", flavor="Brilla como la luna sobre el agua."},
    {id="s2_19", name="Tridente abisal", type="equip", cost=3, target="ally_unit", rar=2, artOf="s2_4", equip={atk=2, hp=2},
        text="Equipa: +2/+2.", flavor="Tres puntas, tres mareas."},
    {id="s2_20", name="Kraken de las profundidades", type="unit", cost=6, atk=5, hp=6, rar=4, artOf="s2_7", enter={"summon",2,"t_gota"},
        text="Al entrar: crea dos Gotas 0/3 con Égida, como Refuerzos.", flavor="Sus brazos llegan a todos los puertos."},
    -- AMPLIACIÓN · ZARZA
    {id="s3_11", name="Erizo espinado", type="unit", cost=1, atk=1, hp=2, rar=1, artOf="s3_1", kw={thorns=true},
        flavor="Pequeño, redondo e innegociable."},
    {id="s3_12", name="Druida de musgo", type="unit", cost=3, atk=2, hp=4, rar=2, artOf="s3_2", turn={"heal",2},
        text="Al empezar tu turno: recuperas 2 de vida.", flavor="Su barba tiene estaciones."},
    {id="s3_13", name="Treant milenario", type="unit", cost=6, atk=5, hp=7, rar=3, artOf="s3_4", kw={grow=true},
        flavor="Mil años creciendo hacia ti."},
    {id="s3_14", name="Floración", type="spell", cost=3, target="none", effect="buff_all", v=1, uv=2, rar=1, artOf="s3_5",
        text="Tus criaturas ganan +$/+$.", flavor="Un solo día de primavera."},
    {id="s3_15", name="Semillero", type="spell", cost=2, target="none", effect="summon", token="t_brote", v=2, uv=3, rar=1, artOf="s3_3",
        text="Crea $ Brotes 1/1 que Crecen.", flavor="Plántalos hoy, témelos mañana."},
    {id="s3_16", name="Árbol de la vida", type="artifact", cost=3, target="none", rar=1, artOf="s3_6", turn={"heal",2},
        text="Al empezar tu turno: recuperas 2 de vida.", flavor="Sus raíces beben de todos los ríos."},
    {id="s3_17", name="Raíz madre", type="artifact", cost=4, target="none", rar=3, artOf="s3_7", turn={"buff_random_ally",1},
        text="Al empezar tu turno: una criatura tuya al azar gana +1/+1.", flavor="Todo lo verde es su hijo."},
    {id="s3_18", name="Capa de hiedra", type="equip", cost=2, target="ally_unit", rar=1, artOf="s3_2", equip={hp=2, kw="thorns"},
        text="Equipa: +2 de salud y Espinas.", flavor="Abraza y no suelta."},
    {id="s3_19", name="Colmillo de jabalí", type="equip", cost=2, target="ally_unit", rar=2, artOf="s3_4", equip={atk=1, hp=1, kw="grow"},
        text="Equipa: +1/+1 y Crece.", flavor="Afilado por el hambre del bosque."},
    {id="s3_20", name="Gran Ent guardián", type="unit", cost=5, atk=3, hp=6, rar=4, artOf="s3_8", enter={"summon",2,"t_brote"},
        text="Al entrar: crea dos Brotes 1/1 que Crecen, como Refuerzos.", flavor="Donde pisa, nace un bosque."},
    -- AMPLIACIÓN · ECLIPSE
    {id="s4_11", name="Búho de medianoche", type="unit", cost=2, atk=2, hp=1, rar=1, artOf="s4_2", kw={flying=true},
        flavor="Ve lo que tú no quieres ver."},
    {id="s4_12", name="Bruja del velo", type="unit", cost=3, atk=2, hp=3, rar=2, artOf="s4_1", enter={"draw",1},
        text="Al entrar: robas 1 carta.", flavor="Teje con hilos que no existen."},
    {id="s4_13", name="Devorador de estrellas", type="unit", cost=6, atk=5, hp=5, rar=3, artOf="s4_3", kw={flying=true, drain=true},
        flavor="Cada noche hay una estrella menos."},
    {id="s4_14", name="Pacto sombrío", type="spell", cost=1, target="none", effect="drain_hero", v=3, uv=4, rar=1, artOf="s4_4",
        text="Haz $ de daño al rival y recupera $ de vida.", flavor="Firma con lo que no tienes."},
    {id="s4_15", name="Ejecución", type="spell", cost=2, target="enemy_unit", effect="execute", rar=2, artOf="s4_9",
        text="Destruye una criatura enemiga herida.", flavor="La sombra termina lo que otros empiezan."},
    {id="s4_16", name="Reloj de luna", type="artifact", cost=3, target="none", rar=3, artOf="s4_8", turn={"mana",1},
        text="Al empezar tu turno: ganas 1 de maná extra.", flavor="Marca horas que aún no han pasado."},
    {id="s4_17", name="Cáliz de sombras", type="artifact", cost=2, target="none", rar=2, artOf="s4_5", aura={poker=1},
        text="Tus bazas de póker tienen +1 de potencia.", flavor="Nunca se vacía. Nunca se llena."},
    {id="s4_18", name="Velo de humo", type="equip", cost=1, target="ally_unit", rar=1, artOf="s4_2", equip={atk=1, kw="flying"},
        text="Equipa: +1 de ataque y Vuelo.", flavor="Ahora estás, ahora no."},
    {id="s4_19", name="Daga del eclipse", type="equip", cost=3, target="ally_unit", rar=2, artOf="s4_6", equip={atk=1, kw="deadly"},
        text="Equipa: +1 de ataque y Letal.", flavor="Un corte. Una noche eterna."},
    {id="s4_20", name="Señor de la noche", type="unit", cost=7, atk=6, hp=6, rar=4, artOf="s4_10", kw={flying=true}, enter={"summon",2,"t_sombra"},
        text="Al entrar: crea dos Sombras 1/1 con Vuelo, como Refuerzos.", flavor="Cuando llega, la luna se esconde."},
    -- UN SOLO USO: se queman al lanzarlas y no vuelven a tu mazo en este duelo
    {id="s1_21", name="Pira final", type="spell", cost=1, target="enemy_any", effect="damage", v=5, uv=7, rar=2, once=true, artOf="s1_8",
        text="Haz $ de daño a una criatura enemiga o al rival.", flavor="Arde una vez. Arde del todo."},
    {id="s2_21", name="Oráculo de espuma", type="spell", cost=0, target="none", effect="draw", v=3, uv=4, rar=2, once=true, artOf="s2_8",
        text="Roba $ cartas.", flavor="Leyó el futuro y se deshizo en el agua."},
    {id="s3_21", name="Semilla del mundo", type="spell", cost=2, target="none", effect="buff_all", v=2, uv=3, rar=3, once=true, artOf="s3_9",
        text="Tus criaturas ganan +$/+$.", flavor="Solo existe una. Ahora es de todos."},
    {id="s4_21", name="Trueque del destino", type="spell", cost=0, target="hand", effect="swap_top", rar=1, once=true, artOf="s4_8",
        text="Elige otra carta de tu mano: se cambia por la primera de tu mazo, y la tuya ocupa su lugar.", flavor="Lo que das, alguien lo recoge."},
    -- INSTANTÁNEOS: se pueden lanzar también en el turno del rival
    {id="s1_22", name="Rayo súbito", type="spell", cost=2, target="enemy_any", effect="damage", v=3, uv=4, rar=1, instant=true, artOf="s1_5",
        text="Haz $ de daño a una criatura enemiga o al rival.", flavor="Más rápido que el trueno que lo anuncia."},
    {id="s2_22", name="Contracorriente", type="spell", cost=1, target="any_unit", effect="bounce", rar=1, instant=true, artOf="s2_3",
        text="Devuelve una criatura a la mano de su dueño.", flavor="El mar se lleva lo que no ata."},
    {id="s3_22", name="Raíz trampa", type="spell", cost=2, target="enemy_unit", effect="destroy_small", v=3, uv=4, rar=1, instant=true, artOf="s3_5",
        text="Destruye una criatura enemiga con $ de vida o menos.", flavor="El suelo también tiene hambre."},
    {id="s4_22", name="Golpe de sombra", type="spell", cost=3, target="enemy_unit", effect="destroy_small", v=5, uv=6, rar=2, instant=true, artOf="s4_5",
        text="Destruye una criatura enemiga con $ de vida o menos.", flavor="No la viste venir. Nadie la ve."},
    -- PRISA POTENTE: atacan nada más entrar
    {id="s1_23", name="Jinete de magma", type="unit", cost=4, atk=5, hp=3, kw={haste=true}, rar=2, artOf="s1_13",
        flavor="Llega galopando y se va dejando un surco de lava."},
    {id="s1_24", name="Dragón de la aurora", type="unit", cost=6, atk=6, hp=5, kw={haste=true, flying=true}, rar=3, artOf="s1_10",
        flavor="Amanece donde abre las alas."},
    {id="s2_24", name="Tiburón de vidrio", type="unit", cost=3, atk=4, hp=2, kw={haste=true}, rar=1, artOf="s2_2",
        flavor="Transparente hasta que muerde."},
    {id="s3_24", name="Lobo de zarzas", type="unit", cost=3, atk=3, hp=3, kw={haste=true, thorns=true}, rar=2, artOf="s3_4", artX=.92,
        flavor="Caza en manada. Sangra en manada."},
    {id="s4_24", name="Asesina del velo", type="unit", cost=4, atk=3, hp=2, kw={haste=true, deadly=true}, rar=2, artOf="s4_1",
        flavor="Un paso, un corte, ningún ruido."},
    {id="s4_25", name="Caballero sin sombra", type="unit", cost=5, atk=5, hp=4, kw={haste=true, drain=true}, rar=3, artOf="s4_6",
        flavor="Perdió su sombra. Ahora se lleva las de otros."},
    -- REFUERZOS: van detrás de una criatura y salen cuando la matan (coste: el suyo + el de esa criatura)
    {id="s1_25", name="Escudero de ceniza", type="reinforce", cost=1, atk=1, hp=1, target="ally_unit", rar=1, artOf="s1_1",
        text="Refuerzo. Si matan a la criatura de delante, ocupa su carril y ataca al instante a quien la mató.", flavor="Siempre un paso por detrás. Hasta que hace falta."},
    {id="s2_25", name="Gota de reserva", type="reinforce", cost=1, atk=0, hp=3, kw={aegis=true}, target="ally_unit", rar=1, artOf="s2_1",
        text="Refuerzo. Si matan a la criatura de delante, ocupa su carril.", flavor="La marea siempre guarda algo."},
    {id="s3_25", name="Retoño guardián", type="reinforce", cost=1, atk=1, hp=2, kw={grow=true}, target="ally_unit", rar=1, artOf="s3_1",
        text="Refuerzo. Si matan a la criatura de delante, ocupa su carril y ataca al instante a quien la mató.", flavor="Crece a la sombra de los grandes."},
    {id="s4_27", name="Eco de la sombra", type="reinforce", cost=2, atk=1, hp=1, kw={deadly=true}, target="ally_unit", rar=2, artOf="s4_2",
        text="Refuerzo. Si matan a la criatura de delante, ocupa su carril y ataca al instante a quien la mató.", flavor="Cuando cae la luz, despierta su sombra."},
    {id="s1_26", name="Guardia del Sol", type="reinforce", cost=3, atk=3, hp=3, target="ally_unit", rar=3, artOf="s1_7",
        text="Refuerzo. Si matan a la criatura de delante, ocupa su carril y ataca al instante a quien la mató.", flavor="Juró proteger la corona. Y a quien la lleve."},
    -- DAÑO BRUTAL: castigan a los refuerzos
    {id="s1_27", name="Ariete de magma", type="unit", cost=4, atk=5, hp=3, kw={brutal=true}, rar=2, artOf="s1_11",
        flavor="Primero la puerta. Luego lo que hay detrás."},
    {id="s3_26", name="Jabalí de zarzas", type="unit", cost=3, atk=4, hp=2, kw={brutal=true}, rar=1, artOf="s3_11",
        flavor="No esquiva. Atraviesa."},
    {id="s2_26", name="Martillo de marea", type="equip", cost=2, target="ally_unit", rar=2, artOf="s2_12", equip={atk=2, kw="brutal"},
        text="Equipa: +2 de ataque y Daño brutal.", flavor="Golpea como la ola que rompe dos veces."},
    -- COLECCIÓN «ECOS DEL ABISMO»: solo salen en su sobre (ninguna viene de serie)
    {id="s1_31", set="abismo", name="Brasa del abismo", type="unit", cost=2, atk=2, hp=2, kw={echo=true}, rar=1, artOf="s1_2",
        flavor="La apagaron tres veces. Volvió cuatro."},
    {id="s1_32", set="abismo", name="Furia volcánica", type="unit", cost=3, atk=2, hp=4, kw={fury=true}, rar=1, artOf="s1_4",
        flavor="Cada grieta la hace arder más."},
    {id="s1_33", set="abismo", name="Señor de las brasas hundidas", type="unit", cost=6, atk=5, hp=5, kw={fury=true, haste=true}, rar=3, artOf="s1_13",
        flavor="Durmió bajo el mar mil años. Despertó con hambre."},
    {id="s2_31", set="abismo", name="Medusa abisal", type="unit", cost=2, atk=1, hp=3, kw={stealth=true}, enter={"stun_front"}, rar=1, artOf="s2_12",
        text="Al entrar: aturde a la criatura de enfrente.", flavor="Brilla solo cuando ya es tarde."},
    {id="s2_32", set="abismo", name="Kraken dormido", type="unit", cost=5, atk=4, hp=6, kw={echo=true}, rar=2, artOf="s2_13",
        flavor="Lo hundiste. Siempre vuelve a subir."},
    {id="s2_33", set="abismo", name="Profeta de las fosas", type="spell", cost=2, target="none", effect="draw", v=2, uv=3, rar=2, instant=true, artOf="s2_5",
        text="Roba $ cartas.", flavor="Lee el futuro en la oscuridad del fondo."},
    {id="s3_31", set="abismo", name="Raíz ahogada", type="unit", cost=1, atk=1, hp=2, kw={echo=true}, rar=1, artOf="s3_1",
        flavor="Ni el agua la arranca."},
    {id="s3_32", set="abismo", name="Bestia de coral", type="unit", cost=4, atk=3, hp=5, kw={fury=true, thorns=true}, rar=2, artOf="s3_4",
        flavor="Herirla es despertarla."},
    {id="s4_31", set="abismo", name="Acechador sin rostro", type="unit", cost=3, atk=3, hp=2, kw={stealth=true, deadly=true}, rar=2, artOf="s4_5",
        flavor="No tiene cara. No la necesita."},
    {id="s4_32", set="abismo", name="Sombra del pozo", type="unit", cost=2, atk=2, hp=1, kw={stealth=true, echo=true}, rar=1, artOf="s4_2",
        flavor="Sale del pozo. Siempre vuelve al pozo."},
    {id="s4_33", set="abismo", name="La Fosa", type="unit", cost=7, atk=6, hp=7, kw={stealth=true, echo=true, fury=true}, rar=4, artOf="s4_10",
        flavor="El fondo del mundo. Y te está mirando."},
    {id="s4_34", set="abismo", name="Llamada del abismo", type="spell", cost=2, target="none", effect="summon", token="t_sombra", v=2, uv=3, rar=1, artOf="s4_8",
        text="Crea $ Sombras 1/1 con Vuelo.", flavor="Algo responde desde abajo."},
    -- AMPLIACIÓN de «Ecos del Abismo»: lo que vuelve (Eco), lo que se enfurece (Ira) y lo que acecha (Acecho)
    {id="s1_34", set="abismo", name="Pavesa del fondo", type="unit", cost=2, atk=2, hp=1, kw={echo=true}, death={"hero_damage",1}, rar=1, artOf="s1_31",
        text="Al morir: 1 de daño al rival.", flavor="Se apaga en el agua. Se enciende en la orilla."},
    {id="s1_35", set="abismo", name="Toro de las simas", type="unit", cost=4, atk=4, hp=3, kw={fury=true, brutal=true}, rar=2, artOf="s1_27",
        flavor="Cada herida le enseña el camino."},
    {id="s1_36", set="abismo", name="Corazón de la sima", type="unit", cost=6, atk=4, hp=4, kw={fury=true, echo=true}, death={"damage_enemy_units",1}, rar=3, artOf="s1_32",
        text="Al morir: 1 de daño a cada criatura enemiga.", flavor="Late bajo el mar. Cuando se rompe, todo hierve."},
    {id="s2_34", set="abismo", name="Anguila de las fosas", type="unit", cost=3, atk=2, hp=3, kw={stealth=true}, unveil={"stun_front"}, terms={"unveil"}, rar=1, artOf="s2_31",
        text="Al desvelarse: aturde a la criatura de enfrente.", flavor="Primero la descarga. Luego, la boca."},
    {id="s2_35", set="abismo", name="Ballena hundida", type="unit", cost=5, atk=3, hp=6, kw={echo=true}, enter={"shield",3}, rar=2, artOf="s2_32",
        text="Al entrar: ganas 3 de escudo.", flavor="Su canto aún sube desde el fondo."},
    {id="s2_36", set="abismo", name="La Gran Resaca", type="unit", cost=8, atk=5, hp=6, kw={stealth=true, echo=true}, unveil={"tsunami",1}, terms={"unveil"}, rar=4, artOf="s2_13",
        text="Al desvelarse: devuelve las criaturas enemigas a la mano. Ganas 1 de escudo por cada una.", flavor="Se lo lleva todo. Y siempre vuelve."},
    {id="s3_33", set="abismo", name="Musgo de las simas", type="unit", cost=2, atk=1, hp=2, kw={stealth=true, grow=true}, rar=1, artOf="s3_31",
        flavor="Crece donde nadie mira."},
    {id="s3_34", set="abismo", name="Coral rencoroso", type="unit", cost=3, atk=2, hp=4, kw={vengeance=true}, rar=1, artOf="s3_32",
        flavor="Quien lo rompe se corta."},
    {id="s3_35", set="abismo", name="Árbol hundido", type="unit", cost=3, atk=2, hp=3, kw={echo=true}, death={"summon",1,"t_brote"}, rar=2, artOf="s3_16",
        text="Al morir: crea un Brote 1/1 que Crece.", flavor="Lo talaron bajo el agua. Rebrotó dos veces."},
    {id="s3_36", set="abismo", name="El Bosque Ahogado", type="unit", cost=7, atk=4, hp=7, kw={thorns=true, echo=true}, turn={"buff_others",1}, rar=4, artOf="s3_20",
        text="Al empezar tu turno: tus otras criaturas ganan +1/+1.", flavor="Bajo la marea, sus raíces aún recuerdan el sol."},
    {id="s4_35", set="abismo", name="Ladrona de ecos", type="unit", cost=3, atk=2, hp=3, kw={stealth=true}, unveil={"recall",1}, terms={"unveil"}, rar=2, artOf="s4_62",
        text="Al desvelarse: la última criatura de tu descarte vuelve a tu mano.", flavor="Recupera lo que el pozo se tragó."},
    {id="s4_36", set="abismo", name="Cazador de la sima", type="unit", cost=5, atk=4, hp=3, kw={stealth=true, echo=true}, unveil={"weaken_front",2}, terms={"unveil"}, rar=3, artOf="s4_79",
        text="Al desvelarse: la criatura de enfrente pierde -2/-2.", flavor="Lo viste caer al pozo. No lo viste salir."},
    -- VARIANTE INVERTIDA de Sombra breve
    {id="s4_26", name="Sombra rencorosa", type="unit", cost=2, atk=1, hp=1, kw={vengeance=true}, rar=2, artOf="s4_1", invert=true,
        flavor="La vela que la apagó se apagó con ella."},
    -- ROBO: te quedas la criatura del rival tal cual
    {id="s4_23", name="Hurto del alma", type="spell", cost=7, target="enemy_unit", effect="steal", rar=3, artOf="s4_3",
        text="Roba una criatura enemiga con todo: ataque, vida, habilidades y equipos. Necesitas un carril libre. Atacará desde tu próximo turno.",
        flavor="Lo que era suyo ahora te obedece."},

    -- ILUSTRACIONES DE JOANA MARGARETA: 12 cartas con pintura propia (pixel fino, marco nacarado en las cuadradas).
    -- Las verticales (fullOnly) son siempre full art. Salen en sobres y recompensas según su rareza.
    -- ASCUAS
    {id="s1_41", name="Cicatrices de alas", type="equip", cost=2, target="ally_unit", rar=2, joana=true, fullOnly=true, pixel=2,
        equip={atk=2, hp=1, kw="fury"},
        text="Equipa: +2/+1 e Ira.", flavor="Donde estuvieron las alas, ahora arde."},
    {id="s1_42", name="Siniestro total", type="unit", cost=4, atk=4, hp=2, rar=2, joana=true, fullOnly=true, pixel=2,
        kw={haste=true}, death={"damage_enemy_units",2},
        text="Al morir: 2 de daño a cada criatura enemiga.", flavor="Nadie mira atrás. Todos miran el humo."},
    {id="s1_43", name="Rey Calabaza", type="unit", cost=6, atk=3, hp=5, rar=3, joana=true, fullOnly=true, pixel=2,
        turn={"damage_enemy_units",1},
        text="Al empezar tu turno: 1 de daño a cada criatura enemiga.", flavor="Cuando sopla el viento, las hojas cantan su nombre."},
    -- MAREA
    {id="s2_41", name="Dama de la Gran Ola", type="unit", cost=6, atk=3, hp=6, rar=4, joana=true, pixel=2,
        enter={"tsunami",2},
        text="Al entrar: devuelve a la mano a todas las criaturas enemigas y ganas 2 de escudo por cada una.", flavor="La luna le prestó el cabello. La ola, el resto."},
    {id="s2_42", name="Último vals", type="unit", cost=3, atk=2, hp=3, rar=3, joana=true, fullOnly=true, pixel=2,
        kw={echo=true}, enter={"heal",3},
        text="Al entrar: recuperas 3 de vida.", flavor="Ella ya no pesa. Él aún no se cansa."},
    {id="s2_43", name="Mirada fija", type="spell", cost=2, target="enemy_unit", effect="stare", rar=1, instant=true, joana=true, pixel=2,
        text="Aturde a una criatura enemiga y roba 1 carta.", flavor="Nunca parpadea. Tú tampoco podrás."},
    -- ZARZA
    {id="s3_41", name="Durmiente de flores", type="unit", cost=4, atk=1, hp=5, rar=2, joana=true, pixel=2,
        turn={"buff_random_ally",1},
        text="Al empezar tu turno: otra criatura tuya gana +1/+1.", flavor="Sueña, y de su sueño brota todo."},
    {id="s3_42", name="Cuervo tuerto", type="unit", cost=4, atk=2, hp=2, rar=3, joana=true, fullOnly=true, pixel=2,
        kw={flying=true, stealth=true}, enter={"stun_front"},
        text="Al entrar: aturde a la criatura de enfrente.", flavor="Se llevó el ojo como pago. No dice de quién."},
    {id="s3_43", name="Unicornio de la última luz", type="unit", cost=6, atk=4, hp=6, rar=4, joana=true, fullOnly=true, pixel=2,
        kw={aegis=true}, enter={"aegis_others"},
        text="Al entrar: tus otras criaturas ganan Égida.", flavor="Queda uno solo. Aun así, protege a todos."},
    -- ECLIPSE
    {id="s4_41", name="Tejedora de pesadillas", type="unit", cost=4, atk=2, hp=3, rar=3, joana=true, fullOnly=true, pixel=2,
        kw={deadly=true}, death={"summon",2,"t_sombra"},
        text="Al morir: crea dos Sombras 1/1 con Vuelo.", flavor="Teje lo que sueñas antes de que lo sueñes."},
    {id="s4_42", name="Ramo de despedida", type="spell", cost=1, target="ally_unit", effect="offering", rar=2, joana=true, fullOnly=true, pixel=2,
        text="Destruye una criatura tuya. Recuperas tanta vida como salud tenía y robas 1 carta.", flavor="Las flores no preguntan para quién son."},
    {id="s4_43", name="Catador de ultratumba", type="artifact", cost=3, target="none", rar=2, joana=true, fullOnly=true, pixel=2,
        turn={"drain_hero",1},
        text="Al empezar tu turno: 1 de daño al rival y recuperas 1 de vida.", flavor="Huele la cosecha. Siempre es buena añada."},
    -- LA CASA DE ECLIPSE · «CARTAS SOMBRÍAS» (gran ampliación): Augurio, Silencio, Combo, Al desvelarse, Devorar,
    -- copias fugaces, robar del mazo rival... Ilustración provisional: artOf (la de otra carta de Eclipse);
    -- las suyas irán en art/ilustraciones/<id>.png (1024x768, 4:3).
    -- COMUNES
    {id="s4_51", name="Polilla de medianoche", type="unit", cost=1, atk=1, hp=1, rar=1, artOf="s4_11", kw={stealth=true},
        unveil={"draw",1}, terms={"unveil"},
        text="Al desvelarse: robas 1 carta.", flavor="Solo vuela hacia las velas que ya se apagaron."},
    {id="s4_52", name="Vidente de la penumbra", type="unit", cost=2, atk=1, hp=2, rar=1, artOf="s4_12", enter={"foresee",2}, terms={"foresee"},
        text="Al entrar: Augurio 2.", flavor="Lee la última carta antes de que la repartan."},
    {id="s4_53", name="Novicia del velo", type="unit", cost=2, atk=2, hp=2, rar=1, artOf="s4_1", combo={"draw",1}, terms={"combo"},
        text="Combo: robas 1 carta.", flavor="Aprende a callar antes que a rezar."},
    {id="s4_54", name="Gato de luna nueva", type="unit", cost=2, atk=2, hp=1, rar=1, artOf="s4_32", kw={stealth=true},
        unveil={"weaken_front",1}, terms={"unveil"},
        text="Al desvelarse: la criatura de enfrente pierde -1/-1.", flavor="Cuando no hay luna, todos los gatos son suyos."},
    {id="s4_55", name="Murciélago del eclipse", type="unit", cost=3, atk=2, hp=3, rar=1, artOf="s4_13", kw={flying=true, drain=true},
        flavor="Bebe la luz que se escapa por los bordes de la luna."},
    {id="s4_56", name="Luciérnaga negra", type="unit", cost=1, atk=1, hp=1, rar=1, artOf="s4_34", death={"foresee",2}, terms={"foresee"},
        text="Al morir: Augurio 2.", flavor="Alumbra hacia dentro."},
    {id="s4_57", name="Doble sombrío", type="reinforce", cost=1, atk=1, hp=2, rar=1, artOf="s4_27", kw={stealth=true}, target="ally_unit",
        text="Refuerzo. Si matan a la criatura de delante, ocupa su carril y ataca al instante a quien la mató.", flavor="Siempre a tu espalda. Siempre un paso tarde."},
    {id="s4_58", name="Lectura de posos", type="spell", cost=0, target="none", effect="foresee", v=2, uv=3, rar=1, artOf="s4_17", terms={"foresee"},
        text="Augurio $.", flavor="El fondo de la taza siempre sabe más que tú."},
    {id="s4_59", name="Marca de la luna", type="spell", cost=1, target="enemy_unit", effect="weaken", v=1, uv=2, rar=1, artOf="s4_14",
        text="Una criatura enemiga pierde -$/-$.", flavor="La luna marca. La noche cobra."},
    {id="s4_60", name="Silencio de la vela", type="spell", cost=2, target="enemy_unit", effect="silence", rar=1, artOf="s4_22", terms={"silence"},
        text="Silencia a una criatura enemiga.", flavor="Eclipse vela callando."},
    {id="s4_61", name="Velo protector", type="spell", cost=1, target="ally_unit", effect="veil", rar=1, instant=true, artOf="s4_18",
        text="Una criatura tuya gana Égida y Acecho.", flavor="Lo que no se ve no se puede herir."},
    {id="s4_62", name="Recuerdo de sombra", type="spell", cost=2, target="none", effect="recall", v=1, uv=2, rar=1, artOf="s4_26",
        text="Las $ últimas criaturas de tu descarte vuelven a tu mano.", flavor="Las sombras no olvidan a quién pertenecían."},
    {id="s4_63", name="Pacto de medianoche", type="spell", cost=1, target="ally_unit", effect="sacrifice_draw", v=2, uv=3, rar=1, artOf="s4_42",
        text="Destruye una criatura tuya y roba $ cartas.", flavor="A medianoche todo tiene precio."},
    {id="s4_64", name="Luna de sangre", type="spell", cost=2, target="none", effect="drain_hero", v=2, uv=2, rar=1, instant=true, artOf="s4_43",
        text="Haz $ de daño al rival y recupera $ de vida.", flavor="Sale roja cuando alguien hace trampas."},
    -- RARAS
    {id="s4_65", name="Ladrón de velas", type="unit", cost=3, atk=2, hp=3, rar=2, artOf="s4_24", enter={"pilfer",1}, terms={"pilfer"},
        text="Al entrar: robas la primera carta del mazo del rival.", flavor="Se lleva la luz y te deja la cera."},
    {id="s4_66", name="Danzante de la penumbra", type="unit", cost=3, atk=2, hp=2, rar=2, artOf="s4_25", combo={"buff_self",2}, terms={"combo"},
        text="Combo: gana +2/+2.", flavor="Baila mejor cuando la música ya ha empezado."},
    {id="s4_67", name="Oráculo menguante", type="unit", cost=4, atk=3, hp=3, rar=2, artOf="s4_12", enter={"foresee",3}, terms={"foresee"},
        text="Al entrar: Augurio 3.", flavor="Cada noche ve un poco menos. Cada noche acierta un poco más."},
    {id="s4_68", name="Monja del silencio", type="unit", cost=3, atk=2, hp=3, rar=2, artOf="s4_21", enter={"silence_front"}, terms={"silence"},
        text="Al entrar: silencia a la criatura de enfrente.", flavor="Hizo voto de silencio. Y de silenciar."},
    {id="s4_69", name="Devoradora de sombras", type="unit", cost=3, atk=2, hp=2, rar=2, artOf="s4_33", enter={"devour"}, terms={"devour"},
        text="Al entrar: devora a tu otra criatura más débil.", flavor="Su sombra pesa por todas las que se comió."},
    {id="s4_70", name="Pesadilla", type="spell", cost=2, target="none", effect="discard_enemy", v=1, uv=2, rar=2, artOf="s4_41",
        combo={"draw",1}, terms={"combo"},
        text="El rival descarta $ carta(s) al azar. Combo: robas 1 carta.", flavor="Despiertas y te falta algo. No sabes qué."},
    {id="s4_71", name="Destierro lunar", type="spell", cost=4, target="enemy_unit", effect="tuck", rar=2, artOf="s4_23",
        text="Pon una criatura enemiga al fondo del mazo de su dueño.", flavor="La luna se la llevó al otro lado del cielo."},
    {id="s4_72", name="Reflejo en el lago negro", type="spell", cost=3, target="ally_unit", effect="mirror_ally", rar=2, artOf="s4_3", gray=.4,
        text="Crea una copia de una criatura tuya (sin mejoras ni equipos) en un carril libre.", flavor="El lago devuelve lo que mira. Casi igual."},
    {id="s4_73", name="Luna creciente", type="spell", cost=3, target="none", effect="ramp", rar=2, artOf="s4_16",
        text="Ganas 1 de maná máximo durante el resto del duelo.", flavor="Cada noche un poco más de plata."},
    {id="s4_74", name="Eco del vacío", type="spell", cost=1, target="hand", effect="dup_hand", rar=2, artOf="s4_21", terms={"ghost"},
        text="Elige otra carta de tu mano: añade a tu mano una copia fugaz de ella.", flavor="El vacío repite lo último que oyó."},
    {id="s4_75", name="Paso entre sombras", type="spell", cost=1, target="ally_unit", effect="vanish", rar=2, instant=true, artOf="s4_32",
        text="Devuelve una criatura tuya a tu mano y roba 1 carta.", flavor="Un paso a la sombra. Otro, de vuelta a casa."},
    {id="s4_76", name="Emboscada nocturna", type="spell", cost=3, target="none", effect="summon", token="t_sombra", v=2, uv=2, rar=2, instant=true, artOf="s4_34",
        text="Crea $ Sombras 1/1 con Vuelo.", flavor="El camino estaba vacío. Ya no."},
    {id="s4_77", name="Ritual de la luna nueva", type="spell", cost=1, target="none", effect="shadow_mana", rar=2, artOf="s4_17",
        text="Ganas 1 de maná por cada criatura tuya.", flavor="Cuatro velas apagadas, cuatro deseos encendidos."},
    {id="s4_78", name="Bibliotecaria sin rostro", type="unit", cost=4, atk=2, hp=3, rar=2, artOf="s4_31", enter={"draw_to",4},
        text="Al entrar: robas hasta tener 4 cartas en la mano.", flavor="Presta libros que aún no se han escrito."},
    {id="s4_79", name="Acechador de Vesper", type="unit", cost=4, atk=4, hp=3, rar=2, artOf="s4_31", kw={stealth=true},
        unveil={"silence_front"}, terms={"unveil","silence"},
        text="Al desvelarse: silencia a la criatura de enfrente.", flavor="Espera a que Vesper parpadee."},
    {id="s4_80", name="Mensajera de la Reina", type="unit", cost=3, atk=2, hp=2, rar=2, artOf="s4_11", kw={flying=true},
        combo={"foresee",2}, terms={"combo","foresee"},
        text="Combo: Augurio 2.", flavor="Trae noticias de la última mesa. Nunca buenas."},
    {id="s4_81", name="Trato del Fiador", type="spell", cost=0, target="none", effect="life_draw", v=2, uv=3, rar=2, artOf="s4_14",
        text="Pierdes 3 de vida (sin bajar de 1) y robas $ cartas.", flavor="Eclipse le debe su silencio. Tú le deberás esto."},
    {id="s4_82", name="Reunión de sombras", type="unit", cost=4, atk=2, hp=2, rar=2, artOf="s4_20", enter={"buff_per_ally",1},
        text="Al entrar: gana +1/+1 por cada otra criatura tuya.", flavor="Ninguna sombra llega sola."},
    {id="s4_83", name="Hoja de luna negra", type="equip", cost=2, target="ally_unit", rar=2, artOf="s4_19", equip={atk=2, kw="stealth"},
        text="Equipa: +2 de ataque y Acecho.", flavor="Corta sin reflejar nada."},
    {id="s4_84", name="Gemelos del eclipse", type="unit", cost=5, atk=3, hp=3, rar=2, artOf="s4_26", enter={"mirror_self"},
        text="Al entrar: crea una copia de sí misma en un carril libre.", flavor="Una es la luna. La otra, su sombra."},
    {id="s4_85", name="Contraluz", type="spell", cost=2, target="enemy_unit", effect="weaken", v=2, uv=2, rar=2, instant=true, artOf="s4_15",
        text="Una criatura enemiga pierde -$/-$.", flavor="A contraluz, todos parecen más pequeños."},
    {id="s4_86", name="Respuesta sombría", type="spell", cost=3, target="enemy_unit", effect="silence_stun", rar=2, instant=true, artOf="s4_22",
        terms={"silence"},
        text="Silencia y aturde a una criatura enemiga.", flavor="La sombra contesta antes de que acabes la pregunta."},
    -- MÍTICAS
    {id="s4_87", name="El croupier ciego", type="unit", cost=5, atk=2, hp=5, rar=3, artOf="s4_8", turn={"draw",1},
        text="Al empezar tu turno: robas 1 carta.", flavor="Repartió la última mano. Sigue repartiendo de memoria."},
    {id="s4_88", name="El Tahúr sin sombra", type="unit", cost=4, atk=3, hp=3, rar=3, artOf="s4_25", kw={stealth=true},
        enter={"pilfer",1}, unveil={"pilfer",1}, terms={"pilfer","unveil"},
        text="Al entrar y al desvelarse: robas la primera carta del mazo del rival.", flavor="Juega manos cortas: son las únicas que terminan."},
    {id="s4_89", name="Cazadora de eclipses", type="unit", cost=5, atk=4, hp=4, rar=3, artOf="s4_24", kw={flying=true}, enter={"weaken_front",2},
        text="Al entrar: la criatura de enfrente pierde -2/-2.", flavor="Persigue a la luna por todo el cielo."},
    {id="s4_90", name="Sacerdotisa de la luna negra", type="unit", cost=5, atk=3, hp=5, rar=3, artOf="s4_41",
        enter={"foresee",2}, combo={"summon",2,"t_sombra"}, terms={"foresee","combo"},
        text="Al entrar: Augurio 2. Combo: crea dos Sombras 1/1 con Vuelo, como Refuerzos.", flavor="Reza a la luna que no sale."},
    {id="s4_91", name="Eclipse menor", type="spell", cost=4, target="none", effect="eclipse_small", v=2, uv=3, rar=3, artOf="s4_10",
        text="Destruye todas las criaturas con $ o menos de ataque (también las tuyas).", flavor="Unos minutos de noche a mediodía bastan."},
    {id="s4_92", name="Medianoche", type="spell", cost=4, target="none", effect="stun_all", rar=3, instant=true, artOf="s4_16",
        text="Aturde a todas las criaturas enemigas.", flavor="Doce campanadas y nadie se mueve."},
    {id="s4_93", name="Devorador de lunas", type="unit", cost=6, atk=4, hp=4, rar=3, artOf="s4_13", kw={flying=true}, enter={"devour"}, terms={"devour"},
        text="Al entrar: devora a tu otra criatura más débil.", flavor="Primero las estrellas. Ahora, las lunas."},
    {id="s4_94", name="Nigromante del velo", type="unit", cost=5, atk=3, hp=4, rar=3, artOf="s4_33", enter={"recall",2},
        text="Al entrar: las 2 últimas criaturas de tu descarte vuelven a tu mano.", flavor="Tras el velo nadie muere del todo."},
    {id="s4_95", name="Espejo de obsidiana", type="artifact", cost=5, target="none", rar=3, artOf="s4_3", turn={"foresee",2}, terms={"foresee"},
        text="Al empezar tu turno: Augurio 2.", flavor="Refleja la carta que vas a robar."},
    {id="s4_96", name="Mil ojos", type="spell", cost=3, target="none", effect="hand_damage", rar=3, artOf="s4_5",
        text="Haz al rival tanto daño como cartas tengas en la mano.", flavor="Cada carta que guardas te está mirando."},
    -- ARCANOS
    {id="s4_97", name="La Reina Velada", type="unit", cost=8, atk=6, hp=7, rar=4, artOf="s4_10",
        enter={{"silence_enemy_units"},{"stun_enemy_units"}}, terms={"silence"},
        text="Al entrar: silencia y aturde a todas las criaturas enemigas.", flavor="Lleva la mano sobre la carta para que nadie la gire."},
    {id="s4_98", name="Eclipse total", type="spell", cost=8, target="none", effect="eclipse_total", rar=4, artOf="s4_6",
        text="Destruye todas las criaturas enemigas. Tus criaturas quedan aturdidas.", flavor="Por un instante, la mano terminó."},
    {id="s4_99", name="El Ojo que no duerme", type="unit", cost=7, atk=4, hp=6, rar=4, artOf="s4_5",
        enter={"foresee",3}, turn={"stun_strongest"}, terms={"foresee"},
        text="Al entrar: Augurio 3. Al empezar tu turno: aturde a la criatura enemiga con más ataque.", flavor="Parpadea una vez cada siglo. Hoy no toca."},
    {id="s4_100", name="El Velo del mundo", type="artifact", cost=5, target="none", rar=4, artOf="s4_18", turn={"stealth_allies"},
        text="Al empezar tu turno: tus criaturas ganan Acecho.", flavor="Mientras esté echado, todas las Casas pueden creer que ganarán."},
    {id="s4_101", name="La Sombra del Tahúr", type="unit", cost=6, atk=4, hp=4, rar=4, artOf="s4_25", kw={stealth=true, deadly=true},
        unveil={"steal_front"}, terms={"unveil"},
        text="Al desvelarse: te quedas la criatura de enfrente (si tienes un carril libre).", flavor="La Reina se la ganó al Tahúr. Ahora juega sola."},
    -- REFUERZOS QUE ACTÚAN, PAREJAS Y EQUIPOS (78 cartas). Detrás: efecto del Refuerzo mientras está detrás de una
    -- criatura (behind). Pareja: el Refuerzo nombra a su principal (pair); juntos le da pairBonus y, si el principal
    -- cae, el Refuerzo ocupa su carril y dispara onPairFall. Equipos: equip.attack (al atacar; fresh = solo el turno en
    -- que entró la criatura) y equip.transfer (pasa al Refuerzo que ocupe su carril).
    -- ASCUAS · robar quemando, Prisa
    {id="s1_44", name="Herrero de ascuas", type="unit", cost=3, atk=2, hp=4, kw={fury=true}, rar=1, artOf="s1_4",
        flavor="Templa el acero con lo que le queda de pena."},
    {id="s1_45", name="Hija del herrero", type="reinforce", cost=1, atk=1, hp=2, target="ally_unit", rar=2, artOf="s1_11",
        pair="s1_44", pairBonus={atk=1, kw="haste"}, onPairFall={{"buff_self",1}, inherit=true}, terms={"pair"},
        text="Pareja: Herrero de ascuas. Juntos: +1 de ataque y Prisa. Si cae: hereda sus palabras clave y gana +1/+1.",
        flavor="Él le enseñó a templar el acero. Ella aprendió a templar la pena."},
    {id="s1_46", name="La Reina de ceniza", type="unit", cost=6, atk=5, hp=5, kw={flying=true}, enter={"damage_front",3}, rar=4, artOf="s1_10",
        text="Al entrar: 3 de daño a la de enfrente.", flavor="Su corona se fundió con ella. Nadie se atrevió a quitársela."},
    {id="s1_47", name="Guardia de la Reina", type="reinforce", cost=2, atk=3, hp=2, target="ally_unit", rar=3, artOf="s1_26",
        pair="s1_46", pairBonus={atk=1}, onPairFall={"damage_front",3}, terms={"pair"},
        text="Pareja: La Reina de ceniza. +1 ataque. Si cae: 3 de daño al frente.",
        flavor="Juró morir antes que ella. Llegó tarde por un latido."},
    {id="s1_48", name="Aprendiz de fragua", type="reinforce", cost=1, atk=1, hp=1, target="ally_unit", rar=1, artOf="s1_25",
        behind={atk=1}, terms={"behind"},
        text="Refuerzo. Detrás: la criatura de delante tiene +1 de ataque.", flavor="Sopla el fuelle. Algún día será el fuego."},
    {id="s1_49", name="Corneta de brasas", type="reinforce", cost=1, atk=1, hp=1, target="ally_unit", rar=1, artOf="s1_1",
        behind={kw="haste"}, terms={"behind"},
        text="Refuerzo. Detrás: la criatura de delante gana Prisa.", flavor="Un toque y la ceniza echa a correr."},
    {id="s1_50", name="Atizador", type="reinforce", cost=2, atk=2, hp=1, target="ally_unit", rar=2, artOf="s1_12",
        behind={attack={"hero_damage",1}}, terms={"behind"},
        text="Detrás: al atacar la de delante, 1 de daño al rival.", flavor="Remueve las brasas. Siempre salta alguna."},
    {id="s1_51", name="Escudera en llamas", type="reinforce", cost=2, atk=2, hp=2, target="ally_unit", rar=2, artOf="s1_25",
        behind={turn={{"self_hurt",1},{"draw",1}}}, terms={"behind"},
        text="Detrás: cada turno, pierdes 1 de vida y robas 1.", flavor="Arde un poco cada mañana. Así aprende."},
    {id="s1_52", name="Heraldo del incendio", type="reinforce", cost=3, atk=3, hp=3, target="ally_unit", rar=2, artOf="s1_23",
        behind={atk=2}, terms={"behind"},
        text="Refuerzo. Detrás: la criatura de delante tiene +2 de ataque.", flavor="Anuncia el fuego. El fuego nunca llega tarde."},
    {id="s1_53", name="Espuelas de brasa", type="equip", cost=1, target="ally_unit", rar=1, artOf="s1_18", equip={atk=1, kw="haste"},
        text="Equipa: +1 de ataque y Prisa.", flavor="Al caballo no le preguntaron."},
    {id="s1_54", name="Antorcha del mensajero", type="equip", cost=2, target="ally_unit", rar=2, artOf="s1_22",
        equip={atk=1, kw="haste", attack={"draw",1}, fresh=true},
        text="Equipa: +1 de ataque y Prisa. Al atacar el turno en que entró: robas 1 carta.", flavor="Trae noticias. Todas arden."},
    {id="s1_55", name="Hacha de la sima", type="equip", cost=3, target="ally_unit", rar=2, artOf="s1_27", equip={atk=3, kw="brutal"},
        text="Equipa: +3 de ataque y Daño brutal.", flavor="No corta. Abre camino."},
    {id="s1_56", name="Guantes de herrero", type="equip", cost=2, target="ally_unit", rar=1, artOf="s1_19", equip={atk=1, hp=1, transfer=true},
        text="Equipa: +1/+1. Si muere, pasa al Refuerzo que ocupe su carril.", flavor="Aún guardan el calor de otras manos."},
    {id="s1_57", name="Brasa en el pecho", type="equip", cost=1, target="ally_unit", rar=1, artOf="s1_32", equip={hp=1, kw="fury"},
        text="Equipa: +1 de salud e Ira.", flavor="Cuanto más duele, más arde."},
    {id="s1_58", name="Martillo del padre", type="equip", cost=4, target="ally_unit", rar=3, artOf="s1_13", equip={atk=3, hp=2, kw="haste", transfer=true},
        text="Equipa: +3/+2 y Prisa. Si muere, pasa al Refuerzo que ocupe su carril.", flavor="Pesa más desde que él no está."},
    {id="s1_59", name="Fragua del sacrificio", type="artifact", cost=3, target="none", rar=2, artOf="s1_16", turn={{"self_hurt",2},{"draw",1}},
        text="Al empezar tu turno: pierdes 2 de vida (sin bajar de 1) y robas 1 carta.", flavor="El hierro pide sangre. La fragua, también."},
    {id="s1_60", name="Cuerno de la carga", type="artifact", cost=4, target="none", rar=3, artOf="s1_17", turn={"summon",1,"t_chispa"},
        text="Al empezar tu turno: crea una Chispa 1/1 con Prisa.", flavor="Cada nota enciende a un soldado."},
    {id="s1_61", name="Brasero de los caídos", type="artifact", cost=2, target="none", rar=1, artOf="s1_2", turn={"damage_random_enemy",1},
        text="Al empezar tu turno: 1 de daño a una criatura enemiga al azar.", flavor="Arde con los nombres de los que no volvieron."},
    {id="s1_62", name="Quemar las naves", type="spell", cost=1, target="hand", effect="rummage", v=2, uv=3, rar=1, artOf="s1_14",
        text="Descarta otra carta de tu mano y roba $ cartas.", flavor="Ya no hay vuelta atrás. Solo hacia delante."},
    {id="s1_63", name="Ofrenda al fuego", type="spell", cost=1, target="ally_unit", effect="sacrifice_draw", v=2, uv=3, rar=1, artOf="s1_15",
        text="Destruye una criatura tuya y roba $ cartas.", flavor="El fuego no da nada sin quemar algo antes."},
    {id="s1_64", name="Sangre por tinta", type="spell", cost=1, target="none", effect="life_draw", v=2, uv=3, rar=1, artOf="s1_21",
        text="Pierdes 3 de vida (sin bajar de 1) y robas $ cartas.", flavor="Cada carta, escrita con una gota."},
    {id="s1_65", name="Golpe de forja", type="spell", cost=2, target="enemy_any", effect="damage", v=2, uv=3, rar=2, artOf="s1_5",
        combo={"draw",1}, terms={"combo"},
        text="Haz $ de daño a una criatura enemiga o al rival. Combo: robas 1 carta.", flavor="El segundo golpe siempre suena mejor."},
    {id="s1_66", name="Mensajero en llamas", type="unit", cost=2, atk=2, hp=1, kw={haste=true}, death={"draw",1}, rar=1, artOf="s1_3",
        text="Al morir: robas 1 carta.", flavor="Llega ardiendo. El mensaje, intacto."},
    {id="s1_67", name="Tizón arrojado", type="spell", cost=1, target="enemy_any", effect="damage", v=2, uv=3, rar=1, instant=true, artOf="s1_22",
        text="Haz $ de daño a una criatura enemiga o al rival.", flavor="Lo que sobra de la hoguera."},
    -- MAREA · mirar y elegir
    {id="s2_44", name="Farera ciega", type="unit", cost=3, atk=1, hp=4, enter={"foresee",2}, rar=1, artOf="s2_16", terms={"foresee"},
        text="Al entrar: Augurio 2.", flavor="No ve la luz. Sabe cuándo encenderla."},
    {id="s2_45", name="Lazarillo de la farera", type="reinforce", cost=1, atk=1, hp=2, target="ally_unit", rar=2, artOf="s2_25",
        pair="s2_44", pairBonus={kw="aegis"}, onPairFall={"foresee",3}, terms={"pair","foresee"},
        text="Pareja: Farera ciega. Juntos: Égida. Si cae: Augurio 3.",
        flavor="Él le describía el mar. Ella fingía no recordarlo."},
    {id="s2_46", name="Capitán ahogado", type="unit", cost=5, atk=4, hp=5, enter={"shield",3}, rar=3, artOf="s2_13",
        text="Al entrar: ganas 3 de escudo.", flavor="Su barco se hundió. Él siguió al mando."},
    {id="s2_47", name="Grumete del capitán", type="reinforce", cost=1, atk=1, hp=2, target="ally_unit", rar=2, artOf="s2_22",
        pair="s2_46", pairBonus={atk=1}, onPairFall={{"shield",3},{"draw",1}}, terms={"pair"},
        text="Pareja: Capitán ahogado. +1 ataque. Si cae: +3 escudo y robas 1.",
        flavor="Le prometió volver a puerto. Cumplió, a su manera."},
    {id="s2_48", name="Vigía de la marea", type="reinforce", cost=1, atk=0, hp=3, target="ally_unit", rar=1, artOf="s2_17",
        behind={turn={"shield",1}}, terms={"behind"},
        text="Refuerzo. Detrás: al empezar tu turno, ganas 1 de escudo.", flavor="Cuenta las olas para que nadie las olvide."},
    {id="s2_49", name="Escudero de espuma", type="reinforce", cost=1, atk=1, hp=1, target="ally_unit", rar=1, artOf="s2_18",
        behind={kw="aegis"}, terms={"behind"},
        text="Refuerzo. Detrás: la criatura de delante gana Égida.", flavor="Se deshace al primer golpe. Para eso está."},
    {id="s2_50", name="Remolino guardián", type="reinforce", cost=2, atk=2, hp=2, target="ally_unit", rar=1, artOf="s2_15",
        behind={attack={"shield",2}}, terms={"behind"},
        text="Detrás: si la de delante ataca, ganas 2 de escudo.", flavor="Gira detrás de quien avanza."},
    {id="s2_51", name="Oráculo de la resaca", type="reinforce", cost=2, atk=1, hp=3, target="ally_unit", rar=2, artOf="s2_21",
        behind={turn={"draw_to",3}}, terms={"behind"},
        text="Detrás: robas hasta tener 3 cartas cada turno.", flavor="La resaca siempre devuelve algo."},
    {id="s2_52", name="Centinela de sal", type="reinforce", cost=3, atk=2, hp=5, kw={aegis=true}, target="ally_unit", rar=2, artOf="s2_4",
        behind={atk=1, kw="aegis"}, terms={"behind"},
        text="Detrás: +1 de ataque y Égida a la de delante.", flavor="La sal no duerme. Él tampoco."},
    {id="s2_53", name="Perla del oráculo", type="equip", cost=3, target="ally_unit", rar=3, artOf="s2_43", equip={hp=1, attack={"foresee",2}},
        terms={"foresee"}, text="Equipa: +1 de salud. Al atacar: Augurio 2.", flavor="Dentro, otra perla. Y dentro, el futuro."},
    {id="s2_54", name="Arpón ballenero", type="equip", cost=2, target="ally_unit", rar=1, artOf="s2_19", equip={atk=2, hp=1},
        text="Equipa: +2/+1.", flavor="Mide su vida en ballenas."},
    {id="s2_55", name="Caparazón de tortuga", type="equip", cost=2, target="ally_unit", rar=1, artOf="s2_11", equip={hp=4},
        text="Equipa: +4 de salud.", flavor="Cien años de mar a la espalda."},
    {id="s2_56", name="Brújula ahogada", type="equip", cost=1, target="ally_unit", rar=1, artOf="s2_14", equip={hp=1, attack={"shield",2}},
        text="Equipa: +1 de salud. Al atacar: ganas 2 de escudo.", flavor="Siempre señala hacia el fondo."},
    {id="s2_57", name="Ancla del capitán", type="equip", cost=3, target="ally_unit", rar=2, artOf="s2_26", equip={atk=1, hp=2, transfer=true},
        text="Equipa: +1/+2. Si muere, pasa al Refuerzo que ocupe su carril.", flavor="Sujeta el barco. Y a quien se quede."},
    {id="s2_58", name="Corona de coral", type="equip", cost=4, target="ally_unit", rar=3, artOf="s2_20", equip={atk=1, hp=3, kw="aegis", transfer=true},
        text="Equipa: +1/+3 y Égida. Si muere, pasa al Refuerzo que ocupe su carril.", flavor="El mar corona a quien no se rinde."},
    {id="s2_59", name="Caracola susurrante", type="artifact", cost=3, target="none", rar=2, artOf="s2_17", turn={"draw_to",3},
        text="Al empezar tu turno: robas hasta tener 3 cartas en la mano.", flavor="Repite lo que el mar dijo anoche."},
    {id="s2_60", name="Fanal de náufragos", type="artifact", cost=1, target="none", rar=1, artOf="s2_16", turn={"shield",1},
        text="Al empezar tu turno: ganas 1 de escudo.", flavor="Una luz pequeña para los que se rindieron tarde."},
    {id="s2_61", name="El Ojo del faro", type="artifact", cost=5, target="none", rar=4, artOf="s2_41", turn={{"foresee",2},{"shield",1}},
        terms={"foresee"}, text="Al empezar tu turno: Augurio 2 y ganas 1 de escudo.", flavor="Ve todos los barcos. Los que vienen y los que no volverán."},
    {id="s2_62", name="Mirar el horizonte", type="spell", cost=1, target="none", effect="foresee", v=2, uv=3, rar=1, instant=true, artOf="s2_33",
        terms={"foresee"}, text="Augurio $.", flavor="Lo que viene siempre se ve primero en el agua."},
    {id="s2_63", name="Ola de retorno", type="spell", cost=2, target="any_unit", effect="bounce", rar=2, artOf="s2_3",
        combo={"draw",1}, terms={"combo"},
        text="Devuelve una criatura a la mano de su dueño. Combo: robas 1 carta.", flavor="Lo que el mar se lleva, lo trae de vuelta."},
    {id="s2_64", name="Botella al mar", type="spell", cost=1, target="none", effect="draw", v=1, uv=2, rar=1, artOf="s2_5",
        combo={"foresee",2}, terms={"combo","foresee"},
        text="Roba $ carta(s). Combo: Augurio 2.", flavor="Alguien la escribió para ti. Hace cien años."},
    {id="s2_65", name="Trueque con la marea", type="spell", cost=1, target="hand", effect="rummage", v=1, uv=2, rar=1, artOf="s2_12",
        text="Descarta otra carta de tu mano y roba $ carta(s).", flavor="La marea acepta cualquier cosa. A cambio de otra."},
    {id="s2_66", name="Pescadora de augurios", type="unit", cost=3, atk=2, hp=4, enter={"foresee",2}, rar=1, artOf="s2_24", terms={"foresee"},
        text="Al entrar: Augurio 2.", flavor="Saca peces sin ojos. Y a veces, cartas."},
    {id="s2_67", name="Sueño del ahogado", type="spell", cost=2, target="none", effect="foresee", v=3, uv=4, rar=2, artOf="s2_31",
        terms={"foresee"}, text="Augurio $.", flavor="Bajo el agua, el tiempo pasa más despacio."},
    -- ZARZA · robo que crece
    {id="s3_44", name="Loba de las zarzas", type="unit", cost=4, atk=3, hp=4, kw={thorns=true}, rar=1, artOf="s3_24",
        flavor="Aúlla una vez por cada cría que perdió."},
    {id="s3_45", name="Cría de loba", type="reinforce", cost=1, atk=1, hp=1, kw={grow=true}, target="ally_unit", rar=2, artOf="s3_25",
        pair="s3_44", pairBonus={atk=1}, onPairFall={{"buff_self",2}, inherit=true}, terms={"pair"},
        text="Pareja: Loba de las zarzas. Juntos: +1 de ataque. Si cae: hereda sus palabras clave y gana +2/+2.",
        flavor="Aprendió a cazar viéndola sangrar."},
    {id="s3_46", name="Jardinera anciana", type="unit", cost=2, atk=1, hp=3, turn={"heal",1}, rar=1, artOf="s3_12",
        text="Al empezar tu turno: recuperas 1 de vida.", flavor="Riega con lo que recuerda."},
    {id="s3_47", name="Nieta de la jardinera", type="reinforce", cost=1, atk=0, hp=2, kw={grow=true}, target="ally_unit", rar=2, artOf="s3_31",
        pair="s3_46", pairBonus={kw="thorns"}, onPairFall={{"summon",2,"t_brote"},{"draw",1}}, terms={"pair"},
        text="Pareja: Jardinera anciana. Juntos: Espinas. Si cae: crea dos Brotes 1/1 que Crecen y robas 1 carta.",
        flavor="Su abuela plantó un bosque. Ella plantará otro encima."},
    {id="s3_48", name="Raíz vigilante", type="reinforce", cost=1, atk=0, hp=3, target="ally_unit", rar=2, artOf="s3_22",
        behind={turn={"draw",1}, hurt=true}, terms={"behind"},
        text="Detrás: si la de delante está herida, robas 1 por turno.", flavor="Siente cada herida en la savia."},
    {id="s3_49", name="Espino guardián", type="reinforce", cost=1, atk=1, hp=2, target="ally_unit", rar=1, artOf="s3_11",
        behind={kw="thorns"}, terms={"behind"},
        text="Refuerzo. Detrás: la criatura de delante gana Espinas.", flavor="Crece entre los pies de los valientes."},
    {id="s3_50", name="Musgo nodriza", type="reinforce", cost=1, atk=0, hp=2, target="ally_unit", rar=1, artOf="s3_2",
        behind={turn={"heal",2}}, terms={"behind"},
        text="Refuerzo. Detrás: al empezar tu turno, recuperas 2 de vida.", flavor="Cura despacio. Pero cura."},
    {id="s3_51", name="Tejón de raíz", type="reinforce", cost=2, atk=2, hp=3, target="ally_unit", rar=1, artOf="s3_26",
        behind={kw="grow"}, terms={"behind"},
        text="Refuerzo. Detrás: la criatura de delante gana Crece.", flavor="Cava túneles para que el bosque respire."},
    {id="s3_52", name="Guardabosques", type="reinforce", cost=3, atk=3, hp=4, kw={thorns=true}, target="ally_unit", rar=3, artOf="s3_13",
        behind={atk=1, attack={"heal",2}}, terms={"behind"},
        text="Refuerzo. Detrás: la criatura de delante tiene +1 de ataque. Cuando ataca, recuperas 2 de vida.", flavor="Conoce cada árbol por su nombre."},
    {id="s3_53", name="Corona de espinas", type="equip", cost=3, target="ally_unit", rar=2, artOf="s3_17", equip={atk=1, hp=2, kw="thorns"},
        text="Equipa: +1/+2 y Espinas.", flavor="Nadie la quiere. Todos la temen."},
    {id="s3_54", name="Semilla en el pecho", type="equip", cost=1, target="ally_unit", rar=1, artOf="s3_15", equip={hp=1, kw="grow"},
        text="Equipa: +1 de salud y Crece.", flavor="Late como un segundo corazón."},
    {id="s3_55", name="Savia de roble", type="equip", cost=2, target="ally_unit", rar=2, artOf="s3_16", equip={hp=3, kw="vengeance"},
        text="Equipa: +3 de salud y Venganza.", flavor="Quien hiere al roble, sangra savia."},
    {id="s3_56", name="Cuerno de alce", type="equip", cost=2, target="ally_unit", rar=1, artOf="s3_19", equip={atk=2, attack={"heal",2}},
        text="Equipa: +2 de ataque. Al atacar: recuperas 2 de vida.", flavor="El bosque cura a quien lo defiende."},
    {id="s3_57", name="Raíces heredadas", type="equip", cost=2, target="ally_unit", rar=1, artOf="s3_18", equip={hp=2, kw="grow", transfer=true},
        text="Equipa: +2 de salud y Crece. Si muere, pasa al Refuerzo que ocupe su carril.", flavor="Lo que crece no se pierde: cambia de dueño."},
    {id="s3_58", name="Coraza de corteza", type="equip", cost=4, target="ally_unit", rar=3, artOf="s3_20", equip={atk=2, hp=4, kw="thorns", transfer=true},
        text="Equipa: +2/+4 y Espinas. Si muere, pasa al Refuerzo que ocupe su carril.", flavor="Cien inviernos encima. Ninguno la rompió."},
    {id="s3_59", name="Huerto de los nombres", type="artifact", cost=4, target="none", rar=3, artOf="s3_21", turn={"summon",1,"t_brote"},
        text="Al empezar tu turno: crea un Brote 1/1 que Crece.", flavor="Cada brote lleva el nombre de alguien que se fue."},
    {id="s3_60", name="Raíz que escucha", type="artifact", cost=2, target="none", rar=2, artOf="s3_14", turn={{"heal",1},{"draw_to",2}},
        text="Al empezar tu turno: recuperas 1 de vida y robas hasta tener 2 cartas.", flavor="Bajo tierra se oye todo."},
    {id="s3_61", name="El Primer Árbol", type="artifact", cost=6, target="none", rar=4, artOf="s3_10", turn={"buff_others",1},
        text="Al empezar tu turno: tus criaturas ganan +1/+1.", flavor="Antes de los nombres, ya daba sombra."},
    {id="s3_62", name="Abono", type="spell", cost=1, target="none", effect="summon", token="t_brote", v=1, uv=2, rar=1, artOf="s3_15",
        combo={"draw",1}, terms={"combo"},
        text="Crea $ Brote(s) 1/1 que Crece(n). Combo: robas 1 carta.", flavor="Lo que muere alimenta lo que viene."},
    {id="s3_63", name="Ofrenda de raíces", type="spell", cost=1, target="ally_unit", effect="offering", rar=1, artOf="s3_9",
        text="Destruye una criatura tuya. Recuperas tanta vida como salud tenía y robas 1 carta.", flavor="El bosque devuelve lo que se le da."},
    {id="s3_64", name="Espinas súbitas", type="spell", cost=1, target="ally_unit", effect="buff_thorns", v=1, uv=2, rar=2, instant=true, artOf="s3_5",
        text="Una criatura tuya gana +$/+$ y Espinas.", flavor="La zarza despierta antes que tú."},
    {id="s3_65", name="Brote de la memoria", type="unit", cost=1, atk=0, hp=1, kw={grow=true}, death={"draw",1}, rar=1, artOf="s3_1",
        text="Al morir: robas 1 carta.", flavor="Si lo cortas, recuerdas algo."},
    {id="s3_66", name="Haya de los susurros", type="unit", cost=4, atk=2, hp=4, kw={grow=true}, death={"draw",2}, rar=2, artOf="s3_6",
        text="Al morir: robas 2 cartas.", flavor="Cuando cae, el bosque entero se lo cuenta."},
    {id="s3_67", name="Viejo tejo", type="reinforce", cost=2, atk=1, hp=4, target="ally_unit", rar=1, artOf="s3_8",
        behind={kw="vengeance"}, terms={"behind"},
        text="Refuerzo. Detrás: la criatura de delante gana Venganza.", flavor="Ha visto morir a mil. Recuerda a cada asesino."},
    -- ECLIPSE · robar del rival
    {id="s4_102", name="La Tahúr vieja", type="unit", cost=4, atk=3, hp=3, kw={stealth=true}, unveil={"pilfer",1}, terms={"unveil","pilfer"}, rar=2, artOf="s4_88",
        text="Al desvelarse: robas la primera carta del rival.", flavor="Perdió la vista, no las manos."},
    {id="s4_103", name="Aprendiz de la Tahúr", type="reinforce", cost=1, atk=1, hp=1, kw={stealth=true}, target="ally_unit", rar=2, artOf="s4_57",
        pair="s4_102", pairBonus={atk=1}, onPairFall={"recall",1}, terms={"pair"},
        text="Pareja: La Tahúr vieja. Juntos: +1 de ataque. Si cae: la última criatura de tu descarte vuelve a tu mano.",
        flavor="Le robó el oficio. Ahora le guarda la silla."},
    {id="s4_104", name="Guante de carterista", type="equip", cost=3, target="ally_unit", rar=3, artOf="s4_65", equip={atk=1, attack={"pilfer",1}},
        terms={"pilfer"}, text="Equipa: +1 de ataque. Al atacar: robas la primera carta del mazo del rival.", flavor="Los dedos más rápidos de la noche."},
    {id="s4_105", name="Capucha de la penumbra", type="equip", cost=1, target="ally_unit", rar=1, artOf="s4_83", equip={atk=1, kw="stealth"},
        text="Equipa: +1 de ataque y Acecho.", flavor="Debajo, nadie. Eso dicen."},
    {id="s4_106", name="Candelabro del velatorio", type="artifact", cost=2, target="none", rar=1, artOf="s4_17", turn={"draw_to",2},
        text="Al empezar tu turno: robas hasta tener 2 cartas en la mano.", flavor="Nunca se apaga mientras quede alguien despierto."},
    {id="s4_107", name="Hurto a la luz de la luna", type="spell", cost=2, target="none", effect="pilfer", v=1, uv=2, rar=1, artOf="s4_70",
        terms={"pilfer"}, text="Robas $ carta(s) de encima del mazo del rival.", flavor="La luna mira. No dice nada."},
}

-- Fichas: criaturas que crean otras cartas (no se coleccionan; se dibujan a toda carta).
local tokens = {
    {id="t_chispa", name="Chispa", type="unit", cost=0, atk=1, hp=1, suit=1, kw={haste=true}, token=true, artOf="s1_1",
        flavor="Nace de una brasa y vive un suspiro."},
    {id="t_gota", name="Gota", type="unit", cost=0, atk=0, hp=3, suit=2, kw={aegis=true}, token=true, artOf="s2_1",
        flavor="Pequeña, pero la marea la defiende."},
    {id="t_brote", name="Brote", type="unit", cost=0, atk=1, hp=1, suit=3, kw={grow=true}, token=true, artOf="s3_1",
        flavor="Hoy un brote. Mañana, un muro."},
    {id="t_sombra", name="Sombra", type="unit", cost=0, atk=1, hp=1, suit=4, kw={flying=true}, token=true, artOf="s4_2",
        flavor="Revolotea donde no llega la luz."},
}

C.list, C.byId, C.tokens = {}, {}, {}
for _, card in ipairs(list) do
    local suit, idx = card.id:match("^s(%d)_(%d+)$")
    card.suit = tonumber(suit)
    card.index = tonumber(idx)
    card.rarity = card.rar or (card.index <= 3 and 1 or card.index <= 5 and 2 or card.index == 6 and 3 or 4)
    card.kw = card.kw or {}
    card.text = card.text or ""
    C.list[#C.list+1] = card
    C.byId[card.id] = card
end
for _, card in ipairs(tokens) do
    card.rarity = 1
    card.index = 0
    card.text = card.text or ""
    C.tokens[#C.tokens+1] = card
    C.byId[card.id] = card
end

-- Versiones especiales: solo salen en sobres (sobre todo en el prismático).
C.foils = {"s1_7","s2_7","s3_7","s4_7","s1_20","s2_20","s3_20","s4_20","s1_13","s4_13","s4_97","s4_99"}
C.fullarts = {"s1_10","s2_10","s3_10","s4_10","s1_17","s2_13","s3_13","s4_16","s1_6","s3_6","s4_23"}
-- C.foils sigue siendo la lista de cartas «destacadas» (las que busca a propósito el sobre prismático).
-- Foil, en cambio, puede salir en cualquier carta jugable (no en fichas; las de mods solo si lo piden).
C.isFoil, C.isFull, C.isFeaturedFoil = {}, {}, {}
for _, id in ipairs(C.foils) do C.isFeaturedFoil[id] = true end
for _, card in ipairs(C.list) do C.isFoil[card.id] = true end
for _, id in ipairs(C.fullarts) do C.isFull[id] = true end

-- Coste efectivo y descripción teniendo en cuenta la mejora.
function C.cost(id, up)
    local c = C.byId[id]
    if up and ((c.type == "spell" and not c.v) or c.type == "artifact") then return math.max(0, c.cost - 1) end
    return c.cost
end

function C.stats(id, up)
    local c = C.byId[id]
    if c.type ~= "unit" and c.type ~= "reinforce" then return nil end
    return c.atk + (up and 1 or 0), c.hp + (up and 1 or 0)
end

function C.value(id, up)
    local c = C.byId[id]
    if not c.v then return nil end
    return up and c.uv or c.v
end

function C.describe(id, up)
    local c = C.byId[id]
    local ok, Lang = pcall(require, "idioma")
    local text = ok and Lang.tr(c.text) or c.text
    local v = C.value(id, up)
    if v then text = text:gsub("%$", tostring(v)) end
    return text
end

C.keywords.once = {name="Un solo uso", text="Se quema al lanzarla: no vuelve a tu mazo en este duelo."}
-- Los Instantáneos no se pueden mejorar (ni en la hoguera ni en sucesos).
function C.canUpgrade(id) local c = C.byId[id]; return c ~= nil and not c.instant end
C.keywords.instant = {name="Instantáneo", text="También puedes lanzarlo en el turno del rival, justo antes de que ataquen sus criaturas (con el maná que te sobró)."}
function C.keywordLine(id)
    local c = C.byId[id]
    local names = {}
    for _, k in ipairs(C.keywordOrder) do
        if c.kw[k] then names[#names+1] = C.keywords[k].name end
    end
    if c.instant then table.insert(names, 1, "Instantáneo") end
    if c.once then names[#names+1] = "Un solo uso" end
    -- cada palabra clave se traduce por separado (la línea entera no está en el diccionario)
    local ok, Lang = pcall(require, "idioma")
    if ok and Lang and Lang.tr then
        for i, n in ipairs(names) do names[i] = Lang.tr(n) end
    end
    return table.concat(names, " · ")
end

C.typeNames = {unit="Criatura", spell="Hechizo", artifact="Artefacto", equip="Equipo", reinforce="Refuerzo"}
function C.typeName(id)
    local c = C.byId[id]
    local t = c.token == true and "Ficha" or C.typeNames[c.type] or "Carta"
    return t .. " de " .. C.suits[c.suit].name
end

-- Bonus del equipo (la versión mejorada da +1 de ataque).
function C.equipOf(id, up)
    local c = C.byId[id]
    if not c.equip then return nil end
    return (c.equip.atk or 0) + (up and 1 or 0), c.equip.hp or 0, c.equip.kw
end

return C
