---
Nombre: Nombre, nivel y porcentaje de vida en jugador y objetivo
Estado: En curso
Resumen: En RaidStyleFrames, los marcos del jugador y del objetivo llevan el nombre arriba a la izquierda, el nivel (solo el número, sin círculo) arriba a la derecha y el porcentaje de vida de Blizzard en el centro; el texto de la barra de poder se oculta. Mascota y objetivo del objetivo no cambian. Implementado en 0.6.0, pendiente de prueba en el juego.
Decisiones: 2026-12-09, a petición del usuario. Mascota y objetivo del objetivo se quedan como están (no caben nombre arriba y porcentaje). Sin porcentaje de maná. El porcentaje lo escribe Blizzard (opción "Texto de estado"); el addon no lee la vida. Sustituye a [[Nivel por encima de las barras]].
Bloqueada: []
Fecha de creación: 2026-12-09T00:00:00+01:00
Última modificación: 2026-12-09T00:00:00+01:00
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
- Pendiente: prueba en el juego del usuario.

## Resultado
