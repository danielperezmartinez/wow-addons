---
Nombre: Ventana de votaciones de botín
Estado: En curso
Resumen: Ventana de LootRollAnchor (0.2.0) con una tarjeta por objeto en votación - el objeto, el tiempo que queda, qué ha elegido cada miembro del grupo (Necesidad, Codicia, Transfiguración, Pasar o aún eligiendo), su tirada y quién gana. Solo informativa, con el aspecto del instalador y posición configurable. Escrita y probada en simulación local; publicada; pendiente de probar en el juego.
Decisiones: 2026-12-11 - el usuario aparca la idea porque /loot parecía bastar. 2026-12-12 - tras probar /loot no le convence y pide la ventana en LootRollAnchor - objeto, tiempo restante, quién ha votado y qué ha elegido. Se añaden por propuesta propia - tirada y ganador, quién falta por elegir y modo compacto en bandas; el usuario puede quitarlos.
Bloqueada: []
Fecha de creación: 2026-12-12T15:40:00+01:00
Última modificación: 2026-12-12T15:50:00+01:00
---

# Ventana de votaciones de botín

## Objetivo

Ver de un vistazo, mientras dura cada votación de botín, qué ha elegido cada
miembro del grupo, cuánto tiempo queda y quién se lo lleva.

## ¿Lo cubre el juego?

En parte, y el usuario lo considera insuficiente.

- La ventana `/loot` de Forever (historial de botín del juego) muestra las
  votaciones; el usuario la probó el 2026-12-11 y el 2026-12-12 y no le acabó
  de gustar.
- Hay addons publicados para Forever que lo hacen (Forever Loot Rolls,
  Rollkeeper, Roll Recap, WhoRolled; búsqueda del 2026-12-11 en
  [[Mover las votaciones de botín]]): leen lo mismo que `/loot`, así que esos
  datos se pueden leer en Forever.

## Diseño

- Parte de [[Mover las votaciones de botín|LootRollAnchor]] (`Window.lua`), con
  el tema del instalador (`Theme.lua`: colores, fuente Marcellus para textos,
  Archivo Narrow para números, textura de panel; todo en `media/`, OFL o
  propio).
- **Datos**: `C_LootHistory` (lo mismo que la ventana `/loot`, según el código
  de la interfaz en Gethe/wow-ui-source, `LootHistory.lua`):
  `LOOT_HISTORY_UPDATE_DROP` → `GetSortedInfoForDrop(encounterID,
  lootListKey)`; `LOOT_HISTORY_UPDATE_ENCOUNTER` →
  `GetSortedDropsForEncounter`; `LOOT_HISTORY_CLEAR_HISTORY` vacía la ventana.
  Por jugador: nombre, clase, estado (`Enum.EncounterLootDropRollState`:
  Necesidad principal o secundaria, Transfiguración, Codicia, aún sin elegir,
  Pasar), tirada y si gana. Por objeto: enlace, `startTime`/`duration` (en la
  escala de `GetLootHistoryTime()`), líder actual, empate, ganador, todos
  pasan.
- **Tarjeta por objeto**: icono (con su descripción al pasar el ratón), nombre,
  estado ("Faltan por elegir: n", "Va ganando X con 54", "Gana X (87)",
  "Todos han pasado"), barra y segundos que quedan, y una fila por jugador con
  nombre en color de clase, su elección en color y su tirada. Tu fila y la del
  ganador van resaltadas. Con más de 8 jugadores (bandas), los que pasan y los
  que aún eligen van en una línea cada grupo.
- **Cuándo se ve**: se abre sola al empezar una votación (se puede apagar), y
  cada tarjeta queda 30 s tras terminar; sin tarjetas, se cierra. La `x` la
  oculta hasta la siguiente votación nueva. `/lootmove window` la abre o cierra
  a mano.
- **Colocar**: se arrastra en cualquier momento; en el modo de colocar
  (`/lootmove`) sale con datos de ejemplo junto a la muestra de las
  votaciones. Posición en `LootRollAnchorDB.windowPos`.
- **Tiempo**: se refresca 10 veces por segundo solo mientras hay tarjetas
  (`C_Timer.NewTicker`, se para al vaciarse). Unidades de `duration`: segundos,
  o milisegundos si pasa de 1000 (por confirmar en el juego con
  `/lootmove debug`).
- **Valores secretos**: no se espera que lo sean (otros addons de Forever los
  leen), pero solo se comparan o se usan como clave si `issecretvalue` dice que
  no lo son; si lo fueran, se muestran tal cual con `SetText` o como "?".
- No se guarda nada de otros jugadores.

## Criterios de finalización

- En una mazmorra en grupo, la ventana se abre con cada votación y muestra el
  objeto, el tiempo que queda (cuenta atrás correcta), lo que elige cada uno a
  medida que vota, las tiradas y el ganador; se cierra sola al terminar.
- Sin errores de Lua, también en combate.
- CI en verde y lista de comprobación de [[normas]] repasada.

## Verificación

- `luac5.1 -p addons/*/*.lua`: OK (2026-12-12).
- Simulación local con API falsa (fuera del repo): el modo de colocar muestra
  la ventana con datos de ejemplo; una votación nueva abre la ventana, la
  tarjeta sigue al terminar y la ventana se cierra 30 s después; duraciones en
  milisegundos; `debug` y el menú funcionan (2026-12-12).
- Lista de comprobación de [[normas]] repasada: solo API del juego (la misma
  que `/loot`); no deduce valores secretos, solo comprueba si lo son con la
  función oficial; no vota ni pulsa nada; sin mensajes; refresco limitado a 10
  por segundo y solo con tarjetas; no guarda datos de otros jugadores.
- CI del commit `a03938c`: Verificar, Fugas y Publicar en verde; `latest` apunta a
  ese commit y `versions.json` da LootRollAnchor 0.2.0, con `media/` en el `.zip`
  (2026-12-12).
- Pendiente: prueba en el juego (y anotar en [[notas-api-midnight]] lo que
  se vea de `C_LootHistory` en Forever).

## Resultado
