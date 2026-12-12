---
Nombre: Mover las votaciones de botín
Estado: En curso
Resumen: Addon LootRollAnchor - deja elegir dónde salen en pantalla los recuadros de votación de botín del juego (Necesidad, Codicia, Pasar), que siempre salen abajo en el centro y tapan la interfaz. Solo cambia su posición - se vota en los recuadros del juego igual que siempre. 0.1.0 probada en el juego. 0.2.0 - arregla que el ancla invisible tapara los clics tras reconectar y lleva también el cartel de objeto ganado junto a las votaciones; publicada; pendiente de probar en el juego.
Decisiones: 2026-12-11. El usuario descarta un addon propio de historial de votaciones - la ventana nativa de /loot de Forever ya muestra lo que eligió cada uno (la idea queda aparcada por si esa ventana no le convence). Pide en cambio poder mover los recuadros de votación y aprueba un addon pequeño, con recuadro de muestra para colocarlo, apilado hacia arriba o abajo y menú en el botón de addons. 2026-12-12 - el usuario pide arreglar el ancla que tapa clics y llevar también el cartel de objeto ganado (objeto y tirada) al ancla; la ventana de votaciones va en su propia tarea, [[Ventana de votaciones de botín]].
Bloqueada: []
Fecha de creación: 2026-12-11T09:00:00+01:00
Última modificación: 2026-12-12T15:50:00+01:00
---

# Mover las votaciones de botín

## Objetivo

Cuando cae botín en grupo, los recuadros para votar (Necesidad, Codicia,
Pasar) salen abajo en el centro y tapan partes de la interfaz. El usuario
quiere elegir dónde salen.

## ¿Lo cubre el juego?

No.

- **Modo edición**: el usuario lo ha revisado en Forever (2026-12-11, y antes
  por su cuenta) y no hay ningún marco de botín ni de votaciones.
- **Código de la interfaz** (Gethe/wow-ui-source, rama `live`,
  `Blizzard_UIPanels_Game/Mainline/GroupLootFrame.lua` y `.xml`):
  `GroupLootContainer` hereda de `BottomManagedFrameTemplate`, es decir, lo
  coloca el gestor de marcos de la parte inferior (`layoutIndex` 3), no el Modo
  edición. `GroupLootContainer_Update` apila los recuadros
  (`GroupLootFrame1..4`, y los de tirada extra) con
  `SetPoint("CENTER", contenedor, "BOTTOM", 0, 100 * (i - 0.5))`.
- **Internet**: hay addons publicados solo para esto, en retail
  ([LootRollMover](https://www.curseforge.com/wow/addons/lootrollmover),
  [Loot Anchor](https://www.curseforge.com/wow/addons/loot-anchor)) y en Forever
  ([Forever Loot Roll Mover](https://www.curseforge.com/wow/addons/foreverlootrollmover)).
  Técnica habitual: un ancla movible y volver a colocar los recuadros cada vez
  que aparece una votación. Alguno saca el contenedor del gestor inferior; aquí
  no se hace (ver Diseño).
- Relacionado: para ver qué votó cada uno, Forever ya tiene la ventana `/loot`
  (comprobado por el usuario el 2026-12-11), así que no se hace addon para eso.

## Diseño

- `addons/LootRollAnchor`, independiente. Comandos `/lootmove` y
  `/lootrollanchor`; menú en el botón de addons del minimapa (textos en
  español), como [[Menús de comandos en el botón de addons]].
- **Cómo mueve los recuadros**: `hooksecurefunc("GroupLootContainer_Update", …)`
  y, tras la colocación del juego, vuelve a anclar cada recuadro visible a un
  marco propio, en el mismo orden y separación (100). No toca
  `GroupLootContainer` ni el gestor inferior, ni llama a funciones de Blizzard:
  así no ensucia (*taint*) la colocación del juego, que también mueve marcos
  protegidos. Los recuadros de votación no son protegidos.
- **Sin colocar, no cambia nada**: mientras no haya posición guardada, las
  votaciones salen donde siempre. "Volver a la posición del juego" (`reset`)
  borra la posición.
- **Colocar**: `/lootmove` muestra un recuadro de muestra (colores del tema del
  instalador) y un hueco tenue donde iría la siguiente votación; se arrastra y
  se bloquea con clic derecho o repitiendo `/lootmove`. `up`/`down`: hacia
  dónde se apilan las siguientes. `status`: diagnóstico en el chat.
- Con la interfaz de mando (gamepad) no hace nada: el juego usa otra ventana.
- SavedVariables `LootRollAnchorDB`: solo posiciones y opciones.
- **0.2.0, ancla que tapaba clics**: con el addon recién cargado, el ancla
  invisible no dejaba pulsar lo que había debajo (en el caso del usuario, los
  botones de aceptar y rechazar misiones); tras mover y bloquear, sí. Causa
  probable: el ancla tenía guiones de ratón (`OnMouseUp`, arrastre) puestos
  *después* de `EnableMouse(false)`, y el juego activa el ratón de un marco al
  ponerle guiones de ratón; al bloquear se volvía a llamar a
  `EnableMouse(false)`. Arreglo: el ancla no tiene guiones ni ratón nunca; lo
  que se arrastra es el recuadro de muestra, que solo existe en pantalla
  mientras se coloca.
- **0.2.0, cartel de objeto ganado**: los carteles del `LootAlertSystem` (objeto
  y tirada; también otros carteles de botín de ese sistema) los coloca
  `AlertFrame:UpdateAnchors`. Un gancho posterior (`hooksecurefunc`) los pone
  justo después de las votaciones que haya en pantalla, apilados en el mismo
  sentido. Solo se fija su punto `BOTTOM`, el mismo que fija el juego (que no
  borra los demás): así, al desactivarlo o con `reset`, el juego lo recoloca
  entero y un cartel reutilizado nunca queda estirado. Otros carteles que el
  juego apile encima de uno movido lo siguen mientras se ve. Se puede apagar
  (`/lootmove toasts`, casilla en el menú).
- **0.2.0, aspecto**: la muestra usa el tema del instalador (`Theme.lua`, con
  la fuente Marcellus y la textura de panel en `media/`), compartido con la
  ventana de votaciones.

## Criterios de finalización

- En una mazmorra en grupo, las votaciones salen donde el usuario colocó el
  recuadro, también con dos o más a la vez, y se vota en ellas con normalidad,
  sin errores de Lua ni avisos de acción bloqueada, también en combate.
- `reset` las devuelve abajo en el centro.
- 0.2.0: tras reconectar, donde está el ancla se puede pulsar lo que hay debajo;
  el cartel de objeto ganado sale junto a las votaciones.
- CI en verde y lista de comprobación de [[normas]] repasada.

## Verificación

- `luac5.1 -p addons/*/*.lua`: OK (2026-12-11).
- Simulación local con API falsa (fuera del repo): sin posición no cambia la
  colocación del juego; al arrastrar se guarda la posición; dos y tres
  votaciones se apilan hacia arriba y hacia abajo desde el ancla; una votación
  nueva se vuelve a colocar por el gancho; `reset` las devuelve al contenedor;
  el menú se construye (2026-12-11).
- Lista de comprobación de [[normas]] repasada: solo API del juego; no lee
  valores secretos; no vota ni pulsa nada, solo cambia posiciones; sin mensajes
  ni trabajo por fotograma (solo actúa cuando el juego recoloca las votaciones);
  SavedVariables mínimos, sin datos de otros jugadores.
- CI del commit `8aac904`: Verificar, Fugas y Publicar en verde; `latest` apunta
  a ese commit y `versions.json` da LootRollAnchor 0.1.0 (2026-12-11).
- Prueba en el juego del usuario (2026-12-11): instalado con el instalador,
  colocado con `/lootmove`; las votaciones salen donde se colocó y se vota con
  normalidad. El usuario lo da por bueno ("funciona bien"); no detalló si
  coincidieron varias votaciones a la vez ni si fue en combate: si falla en
  esos casos, se reabre la tarea.
- 0.2.0: `luac5.1` OK y simulación local con API falsa: el ancla no tiene
  ratón ni al cargar ni tras colocar; los carteles se colocan tras las
  votaciones hacia arriba y hacia abajo con un solo punto, y al apagarlo vuelve
  la colocación del juego (2026-12-12).
- 0.2.0: CI del commit `a03938c`: Verificar, Fugas y Publicar en verde; `latest` apunta a
  ese commit y `versions.json` da LootRollAnchor 0.2.0, con `media/` en el `.zip`
  (2026-12-12). Pendiente: prueba en el juego.

## Resultado

LootRollAnchor 0.1.0: las votaciones de botín salen donde el usuario coloca el
recuadro de muestra, apiladas hacia arriba o hacia abajo, con menú en el botón
de addons y `reset` para volver a la posición del juego.
