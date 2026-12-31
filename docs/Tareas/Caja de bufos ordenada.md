---
Nombre: Caja de bufos ordenada
Estado: En curso
Resumen: Addon BuffTools. Una segunda caja de bufos con el aspecto de la del juego, ordenada por categorías (curas, bufos de grupo, propios y resto), con iconos apagados opcionales para los bufos que faltan. 0.1.0 publicada; 0.2.0 añade la ventana de configuración y la dirección. 0.3.0 añade la franja propia, ocultar la caja del juego y marcar todo. El usuario dice que la 0.2.0 va bien; falta probar la 0.3.0.
Decisiones: 2026-12-31. La caja imita la del juego (solo iconos), no el aspecto de los addons propios. Los iconos apagados vienen desactivados y se eligen bufo a bufo; una segunda opción, marcada de serie, los limita a cuando son obtenibles. La caja original sigue visible en esta versión. Nombre BuffTools elegido por el usuario (antes, BuffOrder, nunca publicado). El usuario pide publicarla el 2026-12-31 para probarla. 0.2.0, a petición del usuario: ventana de configuración con el aspecto propio, por páginas, donde irá todo lo configurable, y dirección de la caja como en el Modo edición. 0.3.0, a petición del usuario: ocultar la caja original (de serie se ve), casillas en las cabeceras para marcar o desmarcar todo y franja propia con los bufos que elija el jugador.
Bloqueada: []
Fecha de creación: 2026-12-31T09:46:59+01:00
Última modificación: 2026-12-31T11:16:30+01:00
---

# Caja de bufos ordenada

## Objetivo

Saber de un vistazo si se tiene un bufo o una cura en el tiempo, sin buscarlo:
cada categoría en su línea y siempre en el mismo orden.

## ¿Lo cubre el juego?

No. Comprobado el 2026-12-31 en el código del cliente (`1.60.1.71619`, rama
`forever` de `Gethe/wow-ui-source`): la caja nativa se mueve y se redimensiona en
el Modo edición, y puede plegar bufos tras un icono (CVar `consolidateBuffs` y
`collapseExpandBuffs`), pero no los ordena por categoría ni enseña los que faltan.
El usuario no ha mirado aún el gestor de cooldowns para esto.

Addons publicados: AuraGrid (tiempo o nombre, sin categorías) y EternityUI (una
lista propia primero, sin huecos fijos). Runeglow y EternityUI confirman que la
técnica funciona en Forever.

## Diseño

- El juego hace el trabajo: `CustomAuraContainerTemplate` filtra por ID de
  hechizo, ordena y dibuja, también en combate ([[notas-api-midnight]]). El
  addon no lee auras nunca.
- Una línea fija por categoría. En cada una, primero los bufos con "mostrar
  apagado" (celda fija) y después los demás, por nombre. "Resto" va por tiempo
  restante y recoge todo lo que no está en la lista: no se pierde ningún bufo.
- El icono apagado está siempre dibujado debajo; el real lo tapa. El addon no sabe
  cuál se ve. Por eso el apagado **no reacciona al ratón**: que lo hiciera diría
  que el bufo falta, y eso es deducir un secreto ([[normas]], apartado 3).
- "Obtenible": el jugador conoce el hechizo, o hay alguien conectado de esa clase
  con nivel suficiente. Los bufos que solo llegan al grupo (gritos, tótems, auras)
  exigen que esté en el mismo subgrupo de la banda. No mira distancia ni talentos.
- Las curas no tienen opción de icono apagado: pueden venir dos iguales de dos
  sanadores y una celda fija solo enseña una.
- "Bendición (una por paladín)": tantos iconos apagados como paladines haya. En
  Forever solo hay tres bendiciones largas (poderío, sabiduría y reyes).
- Con las auras secretas (combate) no se reconfigura nada: los cambios se aplican
  al terminar.
- `Data.lua` se genera con `scripts/bufftools-data.py <build>` desde las tablas
  del juego (wago.tools). Repetirlo tras un parche.
- Bufos elegidos, por personaje; posición, tamaño y dirección, comunes a todos.
- Configuración (0.2.0): `/bufos` abre una ventana con páginas a la izquierda
  (`PAGES` en `Options.lua`). Todo ajuste nuevo va ahí; el menú del minimapa solo
  lleva a ella, a mover la caja y al estado.
- Dirección (0.2.0): los tres ajustes del Modo edición (orientación, dirección del
  icono y "envoltura") con nombres más claros y un dibujo de cómo se llena. En
  vertical, el tiempo va al lado del icono, como en la caja del juego. En combate
  el cambio espera al final.

- Franja propia (0.3.0, `Strip.lua`): primera línea de la caja, solo si tiene algún
  bufo. Un bufo de la franja deja su línea de siempre. `Data.track` trae los que no
  están en otra categoría (piedra de alma, piedra de hechizos, sacrificios, procs);
  fuera de la franja siguen en "Todo lo demás". Cualquier otro se añade desde los
  que se llevan puestos: se leen una vez, al pulsar, y nunca con las auras secretas.
- Caja original (0.3.0): el Modo edición solo deja ocultar la de defensivos, así que
  se cuelga de un marco oculto propio. Vuelve sola en el Modo edición y si la caja
  del addon falla. Los encantamientos del arma salen ahora en "Todo lo demás".
- Casillas de cabecera (0.3.0): con unas marcadas y otras no, enseñan un guion y el
  clic marca todas; el siguiente las desmarca. Al marcar todas se dejan fuera las
  bendiciones sueltas: "Bendición (una por paladín)" ya las cubre.

## Criterios de finalización

- El usuario comprueba en el juego los puntos de la guía de abajo.
- CI en verde y lista de comprobación de [[normas]] repasada.

## Guía de prueba en el juego

1. Entrar con un personaje. Debe salir una segunda caja debajo de la del juego,
   con los mismos bufos ordenados por líneas.
2. `/bufos mover`: arrastrarla a su sitio; clic derecho para bloquearla.
3. `/bufos`: marcar "Apagado si me falta" en un bufo propio (p. ej. la armadura
   del brujo). Quitarse el bufo: debe quedar el icono apagado. Ponérselo: debe
   taparlo el icono normal en el mismo sitio.
4. Marcar Intelecto Arcano: sin mago en el grupo no debe salir nada; con un mago,
   el icono apagado.
5. **Mientras se pega a un enemigo**: recibir o ponerse un bufo o una cura en el
   tiempo y ver que aparece en su línea y que el tiempo baja.
6. En combate, clic derecho sobre un bufo de la caja nueva: ¿se quita?
7. Repetir el 4 y el 5 dentro de una mazmorra.
8. En `/bufos`, página "Caja": probar fila y columna, izquierda y derecha, abajo y
   arriba. La caja debe llenarse como en el dibujo, y los iconos apagados deben
   seguir justo debajo de los reales.
9. Cambiar la dirección en combate: debe avisar en el chat y aplicarse al acabar.
10. Página "Caja": ocultar la caja del juego. Debe desaparecer, volver al abrir el
    Modo edición y ocultarse al cerrarlo. Los perjuicios no deben moverse.
11. Con la caja oculta, ponerse un veneno, aceite o piedra en el arma: debe salir en
    "Todo lo demás", con su tiempo.
12. Página "Mi franja": marcar piedra de alma, piedra de hechizos y sacrificio, con
    icono apagado. Usarlos y ver que tapan su icono, también en combate.
13. Añadir a la franja un bufo que se lleve puesto (comida, pergamino) y quitarlo con
    la cruz roja.
14. Página "Bufos apagados": casillas de las cabeceras con todo, algo y nada marcado.
15. Si algo falla, `/bufos estado` y copiar lo que salga en el chat.

## Pendiente para después

- Franja propia suelta, movible aparte de la caja (si el usuario la quiere).
- Líneas de defensivos y consumibles.
- Parpadeo del icono cuando el bufo está a punto de caducar.

## Verificación

- `luac5.1 -p addons/*/*.lua`: OK (2026-12-31).
- Simulación local con una API falsa que copia las reglas de filtrado del cliente
  (fuera del repo): sin configurar, los 622 hechizos de la lista salen una sola vez
  y sin solaparse; iconos apagados con y sin mago, desconectado, de nivel bajo o de
  otro subgrupo; cambios en combate aplazados; uno, dos y ningún paladín.
- 0.1.0: CI del commit `25b167e` en verde; `latest` apunta a él y `versions.json`
  da BuffTools 0.1.0 (2026-12-31).
- 0.2.0: `luac5.1` OK y la misma simulación en las ocho combinaciones de dirección,
  también al cambiarla con iconos puestos y en combate (2026-12-31).
- Lista de comprobación de [[normas]]: repasada (2026-12-31).
- 0.2.0: CI del commit `09ec406` en verde y publicada. El usuario dice que va bien,
  sin detallar puntos de la guía (2026-12-31).
- 0.3.0: `luac5.1` OK y simulación en las ocho direcciones con la franja, los 779
  hechizos en ella a la vez, encantamientos, caja original y cabeceras (2026-12-31).
- Pendiente: CI y prueba en el juego de la 0.3.0.

## Resultado
