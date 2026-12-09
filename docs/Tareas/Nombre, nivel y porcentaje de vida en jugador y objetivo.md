---
Nombre: Nombre, nivel y porcentaje de vida en jugador y objetivo
Estado: En curso
Resumen: En RaidStyleFrames, los marcos del jugador y del objetivo llevan el nombre arriba a la izquierda, el nivel (solo el número, sin círculo) arriba a la derecha y el porcentaje de vida de Blizzard en el centro; el texto de la barra de poder se oculta. Mascota y objetivo del objetivo no cambian. Implementado en 0.6.0; 0.6.1 muestra los textos de poder (y los de vida de mascota y objetivo del objetivo) solo con el ratón encima de la barra. Probado en el juego fuera de combate el 2026-12-09 (bien); falta la prueba en combate con /rsf errors.
Decisiones: 2026-12-09, a petición del usuario. Mascota y objetivo del objetivo se quedan como están (no caben nombre arriba y porcentaje). Sin porcentaje de maná. El porcentaje lo escribe Blizzard (opción "Texto de estado"); el addon no lee la vida. Sustituye a [[Nivel por encima de las barras]]. Tras la primera prueba (0.6.0, texto de estado "Ambos"): el usuario quiere seguir viendo el maná al pasar el ratón por la barra de poder, y el marco de la mascota mostraba vida y maná en los dos formatos, montados con el nombre.
Bloqueada: []
Fecha de creación: 2026-12-09T00:00:00+01:00
Última modificación: 2026-12-09T13:35:00+01:00
---

# Nombre, nivel y porcentaje de vida en jugador y objetivo

## Objetivo

Que en los recuadros de banda de RaidStyleFrames no se monten los textos:

```
┌──────────────────────────────────┐
│ Nombre                        70 │
│              85 %                │
├──────────────────────────────────┤
│ (barra de poder, sin texto)      │
└──────────────────────────────────┘
```

El círculo del nivel tapaba parte de la barra de poder
([[Nivel por encima de las barras]]), y el porcentaje de vida, centrado, se
montaría con el nombre si este sigue centrado en vertical.

## ¿Lo cubre el juego?

No es un addon nuevo: es la colocación de piezas en los marcos que ya rehace
RaidStyleFrames. El juego no deja mover el nombre ni el nivel de los marcos de
unidad. El texto del porcentaje sí es nativo (Opciones → Interfaz → Texto de
estado → Porcentaje) y se usa tal cual.

## Diseño (0.6.0)

- Solo jugador y objetivo (`textLayout` en la definición del marco).
- **Nombre**: arriba a la izquierda dentro de la barra de vida, sin salto de
  línea, dejando 30 px a la derecha para el nivel.
- **Nivel**: las piezas con `Level` en el nombre de depuración ya se llevaban a
  un marco propio por encima de las barras (0.4.5). Ahora el número y la
  calavera de nivel alto (`HighLevel`/`Skull` en el nombre) se anclan arriba a
  la derecha de la barra de vida; el resto (círculo, aro) se pone con alfa 0.
- **Porcentaje de vida**: el texto de estado de Blizzard de la barra de vida
  (`TextString`, o `HealthBarText` del contenedor) se pasa al mismo marco propio
  y se centra en la barra. Blizzard sigue escribiéndolo; el addon no lee la vida.
  Con "Ambos", los textos izquierdo y derecho quedan donde los pone Blizzard.
- **Barra de poder**: sus textos de estado (`TextString`, `LeftText`,
  `RightText`) se ponen con alfa 0.
- Recolocar y cambiar de padre, solo fuera de combate (se aplaza a
  `PLAYER_REGEN_ENABLED`); los alfas, en cualquier momento. Ganchos posteriores en
  `SetPoint` (número, calavera, texto de vida) y `SetAlpha` (círculo, textos de
  poder) para reaplicar si Blizzard los cambia.
- En vehículo vuelve todo a su padre, capa, anclajes y alfa originales.
- `/rsf`: la línea `layout` añade `hp text centred|not found` y `mp texts N`.

## Ajuste tras la primera prueba (0.6.1)

Captura del usuario con 0.6.0 y el texto de estado en "Ambos": jugador y
objetivo bien (nombre arriba, nivel a la derecha, "100%" y el valor a izquierda y
derecha en medio de la barra de vida). Dos problemas:

- Al pasar el ratón por la barra de poder ya no se veía el maná, porque sus
  textos tenían alfa 0 siempre.
- La mascota mostraba la vida y el maná en los dos formatos, montados con el
  nombre (el marco es muy bajo).

Cambio: los textos de estado de las "barras con ratón" (la de poder de todos los
marcos y, en mascota y objetivo del objetivo, también la de vida) tienen alfa 0
salvo mientras el ratón está sobre esa barra. Ganchos posteriores con
`HookScript` en `OnEnter`/`OnLeave` de la propia barra; los manejadores de
Blizzard se ejecutan antes y sin cambios. Solo se cambia el alfa, también en
combate.

## Criterios de finalización

- En jugador y objetivo: nombre arriba a la izquierda, número de nivel arriba a
  la derecha sin círculo, porcentaje centrado, barra de poder sin texto ni
  nada encima. Sin errores en combate (`/rsf errors`).
- Mascota y objetivo del objetivo, sin cambios.
- CI en verde y lista de comprobación de [[normas]] repasada.

## Verificación

- `luac5.1 -p addons/*/*.lua`: OK (2026-12-09).
- Simulación local con un entorno falso de la API (fuera del repo): colocación,
  reaplicado tras cambios de Blizzard, aplazamiento en combate y vuelta al
  vehículo, sin errores (2026-12-09).
- Lista de comprobación de [[normas]]: repasada (2026-12-09). Solo cambia
  anclajes, padres y alfas de piezas visuales; no lee valores de vida ni
  secretos.
- CI del commit `7a4c86e` (0.6.0): Verificar, Fugas, Instalador, Publicar y
  Publicar instalador en verde; la release `latest` apunta a ese commit y
  `versions.json` da RaidStyleFrames 0.6.0 (2026-12-09).
- 0.6.1: `luac5.1` OK y simulación local con el ratón entrando y saliendo de
  las barras, sin errores (2026-12-09). Lista de comprobación de [[normas]]
  repasada: solo alfa, sin leer valores.
- CI del commit `f9b6182` (0.6.1): todo en verde; `latest` apunta a ese commit
  y `versions.json` da RaidStyleFrames 0.6.1 (2026-12-09).
- Prueba del usuario con 0.6.1 (2026-12-09, en ciudad, fuera de combate, texto
  de estado "Ambos"): jugador y objetivo con nombre arriba, nivel a la derecha
  sin círculo, porcentaje y valor de vida en medio, barra de poder limpia. Con el
  ratón en la barra de poder del jugador sale el maná ("100%" y el valor). La
  mascota y el objetivo del objetivo solo muestran el nombre.
- Pendiente: entrar y salir de combate y revisar `/rsf errors`.

## Resultado
