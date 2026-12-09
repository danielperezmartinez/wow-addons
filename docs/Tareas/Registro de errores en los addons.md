---
Nombre: Registro de errores en los addons
Estado: En curso
Resumen: Que cada addon del repo guarde sus propios errores de Lua en sus SavedVariables con un formato común, para leerlos después (a mano o con el instalador). Primero RaidStyleFrames. Formato aprobado el 2026-12-09; implementado en RaidStyleFrames 0.5.0, pendiente de prueba en el juego.
Decisiones: 2026-12-09. El usuario prefiere un registro propio en los addons (no BugGrabber) y que el futuro instalador lo exporte. El taint.log del juego (/console taintLog 1) es un complemento opcional. Formato aprobado por el usuario el 2026-12-09 tal cual.
Bloqueada: []
Fecha de creación: 2026-12-09T00:00:00+01:00
Última modificación: 2026-12-09T00:00:00+01:00
---

# Registro de errores en los addons

## Objetivo

El juego no escribe en disco el texto de los errores de Lua: solo salen en la
ventana de error y hay que copiarlos o fotografiarlos. Cada addon propio debe
guardar **sus** errores para que se puedan leer en el PC de desarrollo y, más
adelante, exportar desde [[Instalador y actualizador de addons]].

## ¿Lo cubre el juego?

No. El juego solo escribe `Logs\taint.log` si se activa `/console taintLog 1`, y
ese fichero dice qué addon ensució qué código, no el texto de los errores.
Alternativa de terceros: BugGrabber (+ BugSack), que guarda los errores de
todos los addons en sus SavedVariables. Descartada por el usuario: recoge mucho
más de lo necesario, es de terceros y no está comprobada en Forever.

## Formato (aprobado el 2026-12-09)

Es un contrato entre los addons y el instalador: si cambia, se cambia en los
dos lados.

- SavedVariable propia por addon: `<Addon>Errors` (p. ej. `RaidStyleFramesErrors`),
  separada de los datos del addon.
- Estructura:

  ```lua
  RaidStyleFramesErrors = {
    format = 1,              -- versión del formato
    addon = "RaidStyleFrames",
    version = "0.4.6",       -- ## Version del .toc al registrar
    build = "1.60.1 71037",  -- GetBuildInfo()
    errors = {               -- máximo 20; si se llena, se descarta el más antiguo
      {
        message = "...",     -- texto del error (cadena; un secreto sale como "<secret number>")
        stack = "...",       -- debugstack() recortado a 2000 caracteres
        first = 1764590000,  -- time() de la primera vez
        last = 1764590300,   -- time() de la última vez
        count = 3,           -- repeticiones (mismo message + misma primera línea de stack)
        combat = true,       -- InCombatLockdown() la última vez
      },
    },
  }
  ```

- Qué se recoge: solo los errores cuyo mensaje o traza mencionan
  `Interface/AddOns/<Addon>/` o "tainted by '<Addon>'".
- Cómo: encadenándose al gestor de errores existente
  (`geterrorhandler`/`seterrorhandler`): el addon apunta el error y llama al
  gestor anterior, así la ventana de error de siempre sigue saliendo. Nunca se
  guardan valores de variables (los *locals*), solo cadenas: los secretos no
  pueden llegar al fichero ([[normas]], apartado 4).
- Se escribe en disco cuando el juego guarda los SavedVariables (`/reload`,
  cambio de personaje o salir). Ruta:
  `World of Warcraft\_forever_\WTF\Account\<CUENTA>\SavedVariables\<Addon>.lua`.
  Ese fichero lleva el nombre de la cuenta: se deja en `results/`, nunca en el
  repo.
- Comandos: `/<addon> errors` (cuántos hay y el último) y `/<addon> errors clear`.

## Plan

1. Aprobar el formato con el usuario.
2. Implementarlo en RaidStyleFrames (archivo propio dentro del addon, sin
   dependencias entre addons, como manda la arquitectura del README).
3. Probar en el juego provocando un error de verdad no es aceptable si exige
   forzar nada: basta con esperar a que salga uno, o con un comando de prueba
   que lance un error controlado (`/rsf errors test`).
4. Llevarlo después a los demás addons (RosterReport, coordinando con su
   sesión).

## Implementación en RaidStyleFrames (0.5.0)

- `addons/RaidStyleFrames/ErrorLog.lua`, cargado antes que el resto del addon
  (para captar también los errores de carga). Los errores anteriores a la carga
  de los SavedVariables se guardan aparte y se añaden en `ADDON_LOADED`.
- `## SavedVariables: RaidStyleFramesErrors` en el `.toc`; global añadido a
  `.luarc.json`.
- `/rsf errors`, `/rsf errors clear` y `/rsf errors test` (lanza un error
  controlado del propio addon con `C_Timer.After(0, …)` para comprobar que se
  registra).
- Simulación local (fuera del repo): errores antes y después de la carga,
  repetidos (se agrupan), ajenos (se ignoran), más de 20 (se descartan los más
  antiguos) y paso al gestor anterior en todos los casos.

## Criterios de finalización

- RaidStyleFrames guarda sus errores con el formato aprobado y se leen bien
  desde `results/`.
- CI en verde y lista de comprobación de [[normas]] repasada.

## Verificación

- `luac5.1 -p addons/*/*.lua`: OK (2026-12-09). Simulaciones locales sin errores.
- Lista de comprobación de [[normas]]: repasada (2026-12-09).
- Pendiente: CI y prueba en el juego (fichero de SavedVariables real en
  `results/`).

## Resultado
