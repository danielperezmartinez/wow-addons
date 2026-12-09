---
Nombre: Retirar ProbeAuras
Estado: Hecha
Resumen: Cuando ya no haga falta sondear la API, borrar addons/ProbeAuras del repo y pedir al usuario que quite la carpeta de Interface\AddOns en el PC de juego.
Decisiones: El usuario pide retirarla el 2026-12-09 (ya no la necesita); la segunda ronda se archiva.
Bloqueada: []
Fecha de creación: 2026-11-28T00:00:00+01:00
Última modificación: 2026-12-09T00:00:00+01:00
---

# Retirar ProbeAuras

## Objetivo

ProbeAuras es una sonda desechable. Cuando ya no se necesite, se retira para que
no siga cargándose ni publicándose en la release.

## Criterios de finalización

- `addons/ProbeAuras/` borrado del repo y sus globales quitados de `.luarc.json`.
- El usuario ha borrado `World of Warcraft\<carpeta>\Interface\AddOns\ProbeAuras`
  (y, si quiere, su SavedVariables).
- La guía [[prueba-probeauras]] se conserva como histórico.

## Verificación

- 2026-12-09: `addons/ProbeAuras/` borrado, globales quitados de `.luarc.json`, `pull-sv.*` ya no lo
  usan por defecto, README y bóveda actualizados. `luac5.1 -p addons/*/*.lua` en verde.
- 2026-12-09: push de `74f3694`; `ci` en verde (todos los jobs) y la release `latest` apunta a ese commit
  con solo `RaidStyleFrames.zip`, `RosterReport.zip` y `versions.json`.
- 2026-12-09: el usuario ha borrado `Interface\AddOns\ProbeAuras` en el PC de juego.

## Resultado

ProbeAuras retirada del repo, de la release `latest` y del PC de juego. La guía
[[prueba-probeauras]] queda como histórico.
