# Encargo: 78 cartas nuevas para Vesperal

> **EMPIEZA YA.** No contestes con un plan, no pidas confirmación, no hagas preguntas. Lee este documento, haz `git pull` en los dos repos y ponte a trabajar siguiendo el orden de la sección 10. Las dudas van al informe final. Lo que no esté claro, resuélvelo con la opción más conservadora.
>
> **Cero cosas raras, cero errores.** Copia el formato de las cartas que ya existen (sección 2b) en lugar de inventar uno. Cada carta que añadas tiene que parecerse en forma a una existente.

Eres el agente que va a diseñar, programar, equilibrar y probar 78 cartas nuevas para Vesperal. Lee este documento entero antes de tocar nada. Está escrito por quien dirige el proyecto y recoge cómo trabajamos. Si algo de aquí choca con lo que ves en el código, manda el código: avísalo en tu informe, no lo «arregles» por tu cuenta.

---

## 1. Qué es Vesperal

- Roguelike de cartas pixel art, fantasía oscura, que mezcla tarot y póker. Motor LÖVE 11.5 con LuaJIT.
- Hay dos juegos con el mismo código: **Vesperal** (offline) y **Vesperal Online**.
- Repositorios:
  - Juego: `/home/claude/luckicla/vesperal` (código en `game/`).
  - Servidor (Supabase): `/home/claude/luckicla/vesperal-online`. Lee `ONLINE.md` antes de tocar nada ahí.
- La dueña es Carlota (GitHub `luckicla`). Trabaja en paralelo, así que **lo primero, siempre: `git pull` en los dos repos**. Si su versión choca con la tuya, gana la suya.
- **No hagas commit ni push.** Deja los cambios en el árbol de trabajo e informa. Publica quien te lo encarga, después de revisarlo.

## 2. Reglas que no se negocian

0. **NO CAMBIES NADA DE LO QUE YA EXISTE. SOLO AÑADE.** Es la regla más importante de este encargo.
   - **No modifiques ninguna carta existente**: ni su coste, ni sus estadísticas, ni sus textos, ni su rareza, ni su arte.
   - **No reescribas, reordenes, renombres ni «limpies» código.** Nada de refactorizaciones, nada de cambiar cómo funciona algo que ya va.
   - En el motor, **solo añadidos pequeños y aislados**: un campo nuevo que se lee si existe y, si no existe, todo sigue exactamente igual que antes. Una carta vieja tiene que comportarse idéntica, bit a bit.
   - **Nada de cosas muy locas.** Ni mecánicas enrevesadas, ni sistemas nuevos grandes, ni efectos que necesiten mucho código. Si una idea pide más de unas pocas líneas en el motor, simplifícala o descártala. Antes que un efecto nuevo, usa uno que ya exista.
   - **LO QUE AÑADAS NO PUEDE ROMPER NADA ANTERIOR.** Tienen que seguir funcionando exactamente igual:
     - todas las cartas y los mazos que ya existen;
     - las partidas guardadas y las expediciones a medias (`perfil.dat`), las colecciones y los mazos online;
     - todos los modos: offline, duelo, ranked, cooperativo, relevos, todos contra todos y torneos;
     - los bots y la IA;
     - los clientes viejos contra el servidor nuevo, y al revés.

     Antes de dar nada por terminado, pasa **todas** las pruebas de la sección 8 y compara con cómo estaban antes de empezar. Lánzalas una vez al principio, antes de tocar nada, para saber cuáles fallaban ya. Si una que pasaba ahora falla, has roto algo: arréglalo.
   - Si una prueba existente falla por tu cambio, el fallo es tuyo: arregla tu añadido, no la prueba (salvo que la prueba cuente cartas o algo que legítimamente crece al añadir).
1. **No inventes nada que no se pida.** Ni pantallas nuevas, ni opciones, ni «mejoras» de paso. Solo cartas y lo justo del motor para que funcionen.
2. **No crees imágenes por código.** Ni dibujos, ni ilustraciones generadas, ni retoques de píxeles. Las cartas nuevas usan `artOf="<id existente>"`, la ilustración de otra carta que pegue, como hacen Ecos del Abismo y casi todo Eclipse. Al final entregas el pedido para ChatGPT (sección 9).
3. **LuaJIT:** nada de `//`, ni librería `utf8`, ni `goto`, ni `table.unpack` sin proteger. Pasa `tools/jitcheck.lua` por cada archivo Lua que toques.
4. **Pantalla virtual de 1280x720.** Ningún texto puede salirse de la carta.
5. **Inglés:** cada nombre, texto y frase de ambientación nuevos llevan su traducción en `game/lang_en*.lua`. La clave es el texto exacto en español. Busca dónde están las de cartas parecidas (por ejemplo, las de Ecos del Abismo en `lang_en.lua`) y ponlas en el mismo bloque.
6. **Paridad offline/online:** la lógica de combate (`game/logic/fight.lua` y lo que use) corre también en el servidor. Se copia con `bash /home/claude/luckicla/vesperal-online/scripts/sync-lua.sh /home/claude/luckicla/vesperal`; el argumento es la raíz del repo, no `game/`. Todo lo que añadas al motor tiene que funcionar igual en los dos sitios.
7. **Compatibilidad:** un cliente viejo con el servidor nuevo y uno nuevo con el servidor viejo no pueden romperse. Una carta que un cliente viejo no conoce se filtra (`C.byId`). Compruébalo y no cambies firmas de RPC.
8. **Migraciones:** numeradas y nunca se editan una vez publicadas. La última publicada es la `0050_abismo_ampliacion.sql`; la tuya será la `0051_...` (si al hacer `git pull` ya existe una 0051, usa el siguiente número libre). Sigue el formato de `0036_cartas_eclipse.sql` y `0050`: filas generadas con `scripts/gen-catalog.lua` y `on conflict (id) do update`. Añade comprobaciones SQL en `supabase/tests/run_sql_tests.sh`, del mismo estilo que las de la 0050.
9. **La Tienda online solo vende cosméticos.** Las cartas salen de sobres, de expediciones y de recompensas, como ahora. No toques la tienda.

## 2b. Dónde mirar y ejemplos que copiar

**Lee estos archivos antes de escribir una sola carta:**

| Qué | Dónde |
|---|---|
| Todas las cartas, palabras clave (`C.keywords`) y rarezas | `game/data/cards.lua` (léelo entero) |
| Qué hace cada efecto: `effect=` de hechizos y `enter=`, `death=`, `turn=`, `unveil=` como `{"tipo", n}` | `game/logic/fight.lua`: la función que empieza con `if kind == "hero_damage"` (~línea 487) y la que empieza con `if kind == "foresee"` (~línea 867). **Usa solo los tipos que aparecen ahí** |
| Cómo valora la IA cada efecto | `game/logic/fight.lua`, ~línea 1882 (`if kind == "foresee" then return …`) |
| Equipos (`equip={atk,hp,kw}`) y refuerzos | `game/logic/fight.lua`: `c.type == "equip"` (~1214) y `c.type == "reinforce"` (~1201), más `F.reinforceCost` (~567) |
| Las últimas cartas añadidas, que sirven de modelo | `game/data/cards.lua`, bloque `-- ECOS DEL ABISMO` (s1_31… s4_36) |
| Traducciones de esas cartas | `game/lang_en.lua`, busca «Pavesa del fondo» |
| La última migración de cartas, que sirve de modelo | `vesperal-online/supabase/migrations/0050_abismo_ampliacion.sql` y sus pruebas en `supabase/tests/run_sql_tests.sh` |

**Ejemplos reales, copiados tal cual de `cards.lua`.** Copia esta forma exacta: mismos campos, mismo orden y mismo estilo de texto.

```lua
-- Criatura con palabra clave y efecto al morir
{id="s1_34", set="abismo", name="Pavesa del fondo", type="unit", cost=2, atk=2, hp=1, kw={echo=true}, death={"hero_damage",1}, rar=1, artOf="s1_31",
    text="Al morir: 1 de daño al rival.", flavor="Se apaga en el agua. Se enciende en la orilla."},

-- Criatura que deja una ficha al morir
{id="s3_35", set="abismo", name="Árbol hundido", type="unit", cost=3, atk=2, hp=3, kw={echo=true}, death={"summon",1,"t_brote"}, rar=2, artOf="s3_16",
    text="Al morir: crea un Brote 1/1 que Crece.", flavor="Lo talaron bajo el agua. Rebrotó dos veces."},

-- Criatura con Acecho y efecto al desvelarse (fíjate en terms={"unveil"})
{id="s4_35", set="abismo", name="Ladrona de ecos", type="unit", cost=3, atk=2, hp=3, kw={stealth=true}, unveil={"recall",1}, terms={"unveil"}, rar=2, artOf="s4_62",
    text="Al desvelarse: la última criatura de tu descarte vuelve a tu mano.", flavor="Recupera lo que el pozo se tragó."},

-- Hechizo de robar (v = valor normal, uv = valor mejorado, $ en el texto se cambia por el valor)
{id="s2_15", name="Torbellino", type="spell", cost=1, target="none", effect="draw", v=2, uv=3, rar=1, artOf="s2_6",
    text="Roba $ cartas.", flavor="Lo que se lleva, lo devuelve."},

-- Equipo
{id="s1_18", name="Espada flamígera", type="equip", cost=2, target="ally_unit", rar=1, artOf="s1_3", equip={atk=2, kw="haste"},
    text="Equipa: +2 de ataque y Prisa.", flavor="Corta el aire y lo deja ardiendo."},

-- Refuerzo
{id="s1_25", name="Escudero de ceniza", type="reinforce", cost=1, atk=1, hp=1, target="ally_unit", rar=1, artOf="s1_1",
    text="Refuerzo. Si matan a la criatura de delante, ocupa su carril y ataca al instante a quien la mató.", flavor="Siempre un paso por detrás. Hasta que hace falta."},

-- Artefactos: efecto cada turno (turn=) y aura (aura=)
{id="s1_16", name="Brasero eterno", type="artifact", cost=2, target="none", rar=1, artOf="s1_2", turn={"hero_damage",1}, ...},
{id="s1_17", name="Corona de llamas", type="artifact", cost=4, target="none", rar=3, artOf="s1_7", aura={atk=1}, ...},
```

(En los artefactos, el `...` del final son `text=` y `flavor=`: míralos completos en el archivo.)

**Efectos de robo que ya existen** (úsalos antes de crear ninguno):

- `draw`: roba N.
- `draw_to`: roba hasta tener N cartas en la mano.
- `foresee`: Augurio N.
- `pilfer`: roba la primera carta del mazo del rival.
- `recall`: vuelve a tu mano la última criatura de tu descarte.
- `draw_shield`: roba y gana escudo (es un `effect=` de hechizo).

Varios efectos seguidos se escriben así: `{{"foresee",2},{"draw",1}}`. Busca ese comentario en `fight.lua`.

**Comprobación final de cada carta:**

1. Tiene `id`, `name`, `type`, `cost`, `rar`, `artOf`, `text` y `flavor`.
2. Las criaturas y los refuerzos tienen `atk` y `hp`, y los hechizos, equipos, artefactos y refuerzos tienen `target`.
3. Cada tipo de efecto existe en `fight.lua`.
4. El texto dice exactamente lo que hace.
5. Las palabras clave están escritas como en `C.keywords`.
6. Tiene su traducción al inglés.

## 3. Lo que pide Carlota (palabra por palabra lo importante)

> «Cartas guapas con sobre todo efectos de **robar cartas**, cartas con **profundidad** también, cartas **útiles y balanceadas**, **equipos chulos**… Molan las runs en las que puedes hacerte una baraja que tenga cartas con **Prisa**, por ejemplo, y puedas meterle **equipos, refuerzos**… Haz **refuerzos que al estar equipados hagan cosas** y que **cuando se muera su principal, vayan ellos**… como **un padre y su hija** o algo así. Invéntate unas **78 cartas nuevas** y repártelas en las **categorías que menos cartas tengan**.»

En concreto:

- **78 cartas nuevas.**
- **Prioridad de reparto: rellenar lo que menos tiene.** Recuento actual de `game/data/cards.lua` (vuelve a contarlo tras el `git pull`):

  | Casa | Criaturas | Hechizos | Artefactos | Equipos | Refuerzos | Total |
  |---|---|---|---|---|---|---|
  | Ascuas (s1) | 15 | 4 | 2 | 3 | 2 | 26 |
  | Marea (s2) | 12 | 6 | 2 | 3 | 1 | 24 |
  | Zarza (s3) | 15 | 4 | 2 | 2 | 1 | 24 |
  | Eclipse (s4) | 38 | 29 | 5 | 3 | 2 | 77 |

  Por tipo, en todo el juego: refuerzos 6, equipos 11, artefactos 11, hechizos 43 y criaturas 80.

- **Reparto orientativo**, ajústalo si al diseñar algo no encaja:
  - **Por casa:** unas 24 para Ascuas, 24 para Marea, 24 para Zarza y 6 para Eclipse (Eclipse ya tiene muchas).
  - **Por tipo:** unos 22 refuerzos, 20 equipos, 12 artefactos, 14 hechizos (casi todos de robar o filtrar cartas) y 10 criaturas (sobre todo los «principales» de las parejas, sección 4).
  - **Por rareza**, dentro de cada casa: la mitad comunes (rar 1), un tercio raras (rar 2), algunas míticas (rar 3) y 1 o 2 Arcanos (rar 4).
- **Robar cartas** es el tema estrella. Hay que dar herramientas de robo y de filtrado a las casas que casi no las tienen, cada una con su sabor:
  - **Ascuas:** robar quemando, es decir, descartas o te haces daño para robar.
  - **Marea:** mirar y elegir, con Augurio y robo condicionado.
  - **Zarza:** robo que crece, por ejemplo robar al morir un brote o cuando una criatura llega a cierto tamaño.
  - **Eclipse:** robar del rival o desde el descarte.

  Que no se rompa: nada de robo infinito, ni de bucles con Eco y con «al entrar: roba». Ponles topes («una vez por turno», «si tienes menos de N cartas»).
- **Mazos con identidad.** Tiene que poder salir un mazo de **Prisa** con equipos y refuerzos que lo potencien. Piensa también en otros 2 o 3 temas (Vuelo, Espinas/Crece, Acecho, Eco…) y dales piezas que encajen entre sí, sin que haga falta tenerlas todas.

## 4. La mecánica nueva: refuerzos que actúan y parejas

Hoy un **Refuerzo** (`type="reinforce"`) se pone detrás de una criatura tuya y cuesta su maná más el de esa criatura. Cuando la matan, ocupa su carril y ataca al instante a quien la mató. Mira `C.keywords.reinforce` en `data/cards.lua` y, en `logic/fight.lua`, `F.reinforceCost` y el bloque `c.type == "reinforce"`.

Hay que añadir dos cosas. Impleméntalas en el motor una sola vez, de forma genérica y guiada por datos, nada de casos especiales por id. **Recuerda la regla 0: son añadidos pequeños.** Engánchalos a los disparadores y auras que ya existen, sin tocar cómo funcionan los refuerzos actuales: los 6 de hoy tienen que comportarse exactamente igual. Si para algo de lo de abajo hiciera falta cambiar el funcionamiento actual, quédate con la versión más simple que sea solo un añadido.

1. **Refuerzos que hacen cosas mientras están detrás («equipados»).** Un campo nuevo de carta, por ejemplo `behind={...}`, con efectos que solo valen mientras el refuerzo está detrás de una criatura. Algunas ideas:
   - aura a su criatura delantera: +X/+Y o una palabra clave (Prisa, Égida…);
   - «al empezar tu turno: roba 1 si tu criatura delantera está herida»;
   - «cuando tu criatura delantera ataca: 1 de daño al rival».

   El efecto se va cuando el refuerzo deja de estar detrás (porque pasa delante, porque lo silencian o porque lo destruyen). Reutiliza el sistema de auras y disparadores que ya existe; busca cómo funcionan las auras de los artefactos y los `onTurnStart`, `enter` y `death` de las criaturas.
2. **Parejas («padre e hija»).** Un refuerzo puede nombrar a su principal, por ejemplo `pair="s1_xx"`. Si está detrás de **su** principal:
   - recibe una bonificación extra mientras están juntos, definida en datos, por ejemplo `pairBonus={atk=1, kw="haste"}`;
   - cuando el principal muere, el refuerzo entra en su carril (como ya pasa) y además dispara su efecto de pareja, por ejemplo `onPairFall={...}`: «hereda las palabras clave de su padre», «roba 2 cartas», «gana +2/+2 y Prisa»…

   El texto de la carta lo dice claro: «Pareja: Herrero de ascuas. Si cae, …».

   Haz entre **6 y 8 parejas** repartidas por las casas, cada una con su historia corta en la frase de ambientación: padre e hija, maestra y aprendiz, la reina y su guardia, un lobo y su cría… Que sean emotivas y oscuras, en el tono del juego. El principal es una criatura normal que también se puede jugar sola.

Para las dos mecánicas:

- **Si la palabra clave «Refuerzo» o la de «Pareja» necesitan explicación**, añade una entrada en `C.keywords` con su texto y su traducción, como las demás. Verás que el panel de ayuda de palabras clave las recoge.
- **IA:** la IA (`logic/ai*.lua` o donde esté; búscalo) tiene que saber jugar refuerzos detrás de criaturas y preferir poner cada refuerzo detrás de su pareja. Comprueba que no se atasca ni hace jugadas imposibles.
- **Cooperativo y todos contra todos** usan la misma lógica a través de `F.play` y los disparadores. Comprueba que tus mecánicas no rompen esos modos (hay pruebas para ello).
- **Interfaz:** el refuerzo ya se dibuja detrás de su criatura. Si el refuerzo está con su pareja, basta con un detalle mínimo que ya exista en el juego (por ejemplo, el brillo de aura). **No inventes pantallas ni animaciones nuevas.**

## 5. Equipos chulos

Un equipo hoy (`type="equip"`) da `equip={atk=, hp=, kw=}` a una criatura tuya. La mayoría de los equipos nuevos deberían ser solo eso, bien elegido. Si hace falta algo más, como mucho, y siempre como añadido pequeño (regla 0), puedes ampliarlo de forma genérica con:

- `equip.onAttack`, `equip.onKill` o `equip.onDeath`, con efectos ya existentes en el motor;
- un efecto «al equipar» (`enter` del equipo);
- equipos que **se pasan** a otra criatura cuando muere la que los lleva (`equip.transfer=true`): encajan con la idea de herencia de las parejas.

Que haya equipos para el mazo de Prisa (por ejemplo, «con Prisa, ataca dos veces el turno en que entra» o «al atacar el turno en que entró: roba 1») y para los otros temas. Mantén las cifras en la curva de los equipos actuales (`s1_18`, `s1_19`, `s2_18`… mira sus costes y estadísticas).

## 6. Profundidad («capas que sobresalen»)

Las cartas más potentes (rar 3 y 4, y alguna rara muy vistosa) llevarán una **capa de profundidad**: un PNG `game/art/pop/<id>_pop.png` con la figura recortada que sobresale de la carta al inclinarse. Mira `popLoad` en `game/ui/cardview.lua`.

**Tú no haces esas imágenes.** Eliges qué cartas la llevan, de unas 15 a 20, y entregas el pedido para ChatGPT (sección 9). Cuando lleguen las figuras, se meten con `python3 tools/pop_import.py <zip>`, que ya resuelve `artOf`.

## 7. Diseño y equilibrio

- **Antes de inventar, lee** `data/cards.lua` completo: palabras clave, `effect=`, `enter=`, `death=`, `aura=`, el formato de `text=` y `flavor=`, y cómo se escala con `$` según la mejora (`v`/`uv`).
- **Prefiere efectos que ya existen.** Si necesitas uno nuevo, impleméntalo en `logic/fight.lua` de forma genérica, con su prueba.
- **Curva:** compara coste, ataque, vida y rareza con cartas parecidas de su casa. Una común de coste 2 no puede valer más que una rara de coste 2.
- **Identidad de cada casa:**
  - Ascuas: daño, Prisa, Ira y sacrificio.
  - Marea: escudo, control, Augurio y devolver a la mano.
  - Zarza: crecer, Espinas, fichas y vida.
  - Eclipse: Acecho, Eco, robar al rival y negativo.
- **Textos cortos.** Que quepan en la carta al tamaño de letra normal, no al mínimo. Mídelo con las fuentes reales, igual que se hizo con Ecos del Abismo (busca cómo `cardview` reparte el texto), y en los dos idiomas.
- **Nombres y frases** en español, con el tono del juego: oscuro, poético y breve. Mira las de Ecos del Abismo y Eclipse.
- **Ids:** usa los siguientes libres de cada casa. Comprueba que no chocan con nada (fichas, mods, otros archivos, servidor).
- **Equilibrio con partidas simuladas.** Copia `tools/integra-test/t_eclipse.lua` a un archivo temporal apuntado a tus cartas, mete cada carta 2 veces en mazos de su casa y juega más de 80 partidas IA contra IA.
  - Ninguna carta debe ganar mucho más que las de referencia de su rareza (las rar 3 y 4 de esa casa).
  - Ajusta cifras y documenta los cambios.
  - Borra la copia temporal al acabar.
- **Sobres:** las cartas nuevas tienen que salir en el sobre que les toque (`set`). Si creas una colección nueva (`set="..."`) con su sobre, eso ya es inventar: **no lo hagas**. Usa los sets y sobres que ya existen. Pregunta en tu informe si crees que haría falta uno.

## 8. Pruebas (obligatorias)

**Integración**, de una en una, nunca en paralelo, porque todas escriben en `./save`:

```
cd /home/claude/luckicla/vesperal/tools/integra-test
python3 genwidths.py
SRV=/home/claude/luckicla/vesperal-online texlua t_X.lua
```

Como mínimo: t_scenes, t_sobre_inventario, t_bazar_compra, t_combate_visual, t_arranque, t_eclipse_srv, t_inventario, t_sala_mazos, t_trueques, t_mazos_online, t_foil_carta, t_coop, t_versus y t_menu3.

- **`t_eclipse` se cuelga** (ya pasaba antes): no la lances.
- Ya fallaban antes, no son culpa tuya: la idempotencia de `bots_sql.sh` y `relay_sim.mjs`.
- **Escribe pruebas nuevas** para las mecánicas de refuerzo y pareja: aura mientras está detrás, que se quita al salir, el disparo al caer el principal, el silencio y el Eco combinado. Pruébalas en offline, en el motor del servidor y en coop/FFA.

**Servidor (Lua):** después de `sync-lua.sh`, `scripts/test-bundle`, `test-headless`, `test-bots`, `test-ffa` y `test-grupo-bots` (mira cómo se lanzan en `scripts/`).

**SQL:** `supabase/tests/run_sql_tests.sh` con un Postgres local. La comprobación `0026 nameplate: cobra` falla según la fecha (descuentos del día) y no tiene que ver con las cartas. Si arrancas un Postgres, páralo al terminar.

## 9. Lo que entregas

1. **Cambios en los dos repos**, sin commit.
2. **Informe en español**, corto y claro, para Carlota:
   - tabla de las 78 cartas (id, nombre, casa, tipo, rareza, coste, atk/vida, efecto en una línea);
   - las parejas, con su historia;
   - los mazos temáticos que permiten (Prisa, etc.);
   - los cambios del motor;
   - el equilibrio: qué ajustaste y por qué;
   - las pruebas, con sus resultados;
   - las dudas.
3. **Pedido para ChatGPT** en un zip (ojo: no es «crear imágenes»; son instrucciones para que las haga ella con ChatGPT). Sigue el formato de `/tmp/pop2/vesperal-capas-profundidad.zip` si existe; si no, lo describes:
   - `ilustraciones/prompt.txt`: un texto para pegar en ChatGPT que pide la ilustración de cada carta nueva, una a una, en el mismo estilo pixel art y con las mismas proporciones que las del juego. Incluye `referencias.zip` con 4 o 5 ilustraciones actuales como guía de estilo y una lista «id: nombre, descripción visual en una línea».
   - `profundidad/prompt.txt`: el mismo formato que el pedido anterior (la figura sola sobre magenta liso #FF00FF, mismas pose y encuadre, imágenes de una en una). Sirve para las cartas elegidas en la sección 6. Se usará cuando existan sus ilustraciones.

## 10. Cómo trabajar (para que no se pierda nada)

- **Por tandas:**
  1. Lee y cuenta.
  2. Diseña las 78 en una tabla (en un archivo temporal) y revisa que el reparto cumple la sección 3.
  3. Implementa las mecánicas nuevas con sus pruebas.
  4. Añade las cartas por casas.
  5. Traducciones.
  6. Migración.
  7. Equilibrio.
  8. Pruebas completas.
  9. Informe y pedidos.
- **Revisa tu propio trabajo** antes de informar. Abre `cards.lua` y comprueba que cada carta tiene todos los campos y que el texto describe exactamente lo que hace el código. Un texto que miente es un fallo.
- **Si algo no está claro**, elige la opción más conservadora, la que menos cambia el juego, y apúntalo en «dudas». No te pares a preguntar.
- **No toques** la economía, la tienda, los menús, los shaders ni las ventanas. Hay otro trabajo pendiente sobre la economía online/offline y no debe mezclarse con este.
