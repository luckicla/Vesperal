# Lore de Vesperal (guía interna para escribir sucesos)

## La Vigilia
Hubo un día en que el alba se jugó a las cartas. En **la última mesa** se sentaron cuatro Casas, cada una dueña de una hora de la noche y de una manera de velar, y apostaron el amanecer a una sola mano: quien la ganase decidiría de qué color sería el día. La mano no se terminó. La última carta se repartió **boca abajo y a ciegas** y nadie la ha vuelto a girar. Mientras siga así, no hay día ni noche cerrada: hay **la Vigilia**, vísperas eternas («vesperal»). Girar la carta acabaría la mano, y nadie quiere perder.

**Vesper** es la estrella de las vísperas: la primera que sale y la última que queda. Mientras brille, la mano sigue abierta.

## Por qué existen los palos
Son las cuatro Casas, las cuatro maneras de velar:
- **Ascuas**: vela con fuego (calor, la vela, el puente iluminado).
- **Marea**: vela recordando (mapas, archivos, el agua que devuelve).
- **Zarza**: vela creciendo (paciencia, estaciones). Su silla, la de la **Emperatriz**, lleva vacía desde que se levantó una noche y no volvió.
- **Eclipse**: vela callando (ocultar, interponerse). Su Reina guarda la mesa.
Todo lo que existe en la Vigilia fue repartido alguna vez, por eso el idioma del mundo son las cartas. Los Arcanos son las figuras que ocuparon la mesa.

## El viajero
Es una carta sin nombre ni palo, repartida a ciegas y todavía boca abajo. Cada partida es un intento distinto de llegar a la mesa. Quien lo gire decidirá el alba. Por eso lo buscan: unos para girarlo, otros para impedirlo. (Se desvela en el reflejo de la fuente, el croupier y el espejo.)

## Los jefes y lo que los une
Todos son guardianes de miedo, no de maldad; fueron amigos en la misma mesa.
- **La Farolera** (Ascuas, acto del puente de las velas): enciende un farol cada noche para que nadie caiga. Teme que Devorasol se coma Vesper. Pagó el aceite al mercader con su **nombre**; ya no lo recuerda.
- **El Cartógrafo** (Marea, la marea de vidrio): dibuja mapas con tinta de marea y los dibuja **falsos a propósito**: un viajero perdido es un viajero vivo. Fue amigo de la Reina; borró la sala del mapa a los tres días. Su archivista es el **Nautilo**.
- **La Reina Velada** (Eclipse, la última mesa): lleva la mano sobre la carta para que nadie la gire. Lo hace por piedad: mientras esté boca abajo, todas las Casas pueden creer que ganarán. Su velo es la sombra que le ganó al Tahúr.
- **El Ojo que no duerme**: testigo de la última mano. Sus ojos eran del croupier, que los apostó y los perdió ante la Reina. Parpadea una vez cada siglo.
- **Devorasol**: el Sol, apostado por las Casas sin que nadie le preguntara. Al ver que la mano no acababa, dejó de esperar y empezó a comerse el cielo, estrella a estrella.
- **El Ciervo de espinas**: guarda la linde de Zarza y la silla vacía de la Emperatriz. La Rosa negra florece de noche porque la primavera quedó atrapada.

## Los que están fuera del combate
- **El mercader**: el Fiador. Prestó a las Casas lo que no tenían (aceite a Ascuas, papel a Marea, tiempo a Zarza, silencio a Eclipse). Mientras la mano esté abierta nadie le paga ni deja de deberle: el mejor negocio del mundo y el único que lamenta. Vende olvido porque una deuda se cancela pagando, muriendo o olvidando. Guarda una página en blanco para quien gire la carta.
- **El croupier ciego**: repartió la última mano. Se vendó los ojos él mismo para no favorecer a nadie y después perdió los ojos de verdad. Cada vez que el Ojo parpadea, ve un instante.
- **El Tahúr sin sombra**: aprendiz del croupier, no tuvo valor para vendarse. Perdió su sombra con la Reina y juega manos cortas porque son las únicas que terminan.

## Secretos (registro profile.lore.f)
Se anotan al verlos y cambian lo que dicen los personajes en las partidas siguientes:
`mesa`, `venda`, `ojos`, `girar` (croupier) · `reflejo`, `reflejo_carta` (fuente) · `ojo_1`, `boca_abajo`, `reina_vela`, `devorasol` (altar) · `tahur_1`, `sombra`, `sombra2`, `acaba`, `tahur_don` (apuesta) · `biblio_1`, `mapa_falso`, `nautilo_amigo`, `nautilo_llave`, `farolera_nombre` (biblioteca) · `cofre_1`, `emperatriz`, `devorasol_sol` (cofre) · `merc_1`, `merc_libro`, `merc_nombre`, `merc_robado` (caravana) · `farol_1`, `farolera_miedo`, `farol_robado` (farol) · `espejo_1`, `espejo_roto` (espejo) · `mapa_1`, `carto_reina`, `carto_ruta` (mapa).
Algunas opciones solo aparecen cuando se conoce un secreto (por ejemplo, tender la mano al reflejo, o pedir el volumen sellado).
