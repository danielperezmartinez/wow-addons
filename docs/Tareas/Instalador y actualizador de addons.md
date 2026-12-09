---
Nombre: Instalador y actualizador de addons
Estado: Hecha
Resumen: Aplicación sencilla para el PC de juego (Windows) que instala y actualiza los addons del repo desde la release latest de GitHub, con ruta configurable, botones de actualizar por addon y actualizar todo, y exportación de los registros de errores de los addons. C# WinForms sobre .NET Framework 4.8 en tools/AddonUpdater/, publicada en la release "instalador". Implementada la 0.1.0 en la rama instalador (compila y pasa 77 comprobaciones en Linux); integrada, publicada (releases latest con versions.json e instalador) y probada por el usuario en el PC de juego el 2026-12-09.
Decisiones: 2026-12-09. Idea del usuario; la lleva una sesión propia ("WoW addons: instalador"). 2026-12-09. Regla 6 comprobada; WowUp no cubre actualizar por addon ni exportar errores. El usuario elige app propia, C# WinForms .NET Framework 4.8 y release aparte "instalador", y aprueba el diseño.
Bloqueada: []
Fecha de creación: 2026-12-09T00:00:00+01:00
Última modificación: 2026-12-09T13:35:00+01:00
---

# Instalador y actualizador de addons

## Objetivo

Que el usuario no tenga que descargar y descomprimir los `.zip` a mano en el PC
de juego. Una aplicación pequeña que:

- Detecta los addons del repo instalados y su versión.
- Comprueba si hay versiones nuevas en la release `latest` de GitHub.
- Muestra un botón "Actualizar" por addon y otro "Actualizar todo".
- Tiene una pantalla de configuración con la ruta del juego (por defecto
  `…\World of Warcraft\_forever_\`) y un botón "Examinar".
- Exporta los registros de errores de los addons
  ([[Registro de errores en los addons]]) con un botón, para pasárselos al
  agente.

## ¿Lo cubre algo existente? (regla 6)

Comprobado el 2026-12-09:

- **WowUp** soporta Forever con un tipo de cliente propio desde la 2.24.x
  ([PR #1590](https://github.com/WowUp/WowUp/pull/1590)) e instala desde
  releases de GitHub. Pero su proveedor de GitHub
  (`github-addon-provider.ts`) da **un addon por URL de repo**: elige el primer
  `.zip` cuyo nombre acabe en `-forever.zip`/`_camelot.zip` (o el que indique un
  `release.json` del empaquetador de BigWigs con `flavor: forever`). Con una
  release de un `.zip` por addon sin sufijo cogería uno cualquiera. Solo
  funcionaría con un `.zip` conjunto de todos los addons (una entrada, todo a
  la vez). Detecta actualizaciones porque la release se recrea (id nuevo).
- CurseForge App: solo addons publicados en CurseForge.
- Ninguno exporta los registros de errores propios ni actualiza addon a addon
  desde una release con varios `.zip`. El usuario elige app propia.

## Restricciones

- [[normas]]: ninguna herramienta externa interactúa con el juego en marcha. La
  app solo toca ficheros: instala o actualiza **con el juego cerrado** (si
  detecta el juego abierto, avisa y no escribe en `Interface\AddOns`) y lee los
  SavedVariables que el juego ya ha escrito (tras `/reload` o al salir).
- Secretos: la app no necesita ninguna clave. La release es pública: descarga
  por enlace directo (`releases/latest/download/<fichero>`), sin la API de
  GitHub ni token.
- Datos personales: los SavedVariables llevan el nombre de la cuenta y de los
  personajes; lo que exporte la app no se sube nunca al repo.
- Entorno ([[Entorno y flujo de trabajo]]): el desarrollo es en Linux y el
  juego en Windows, sin herramientas de desarrollo. El `.exe` lo compila el CI
  (o este Linux) y se publica en una release. Sin firma de código, Windows
  SmartScreen avisará la primera vez.
- El repo es público: nada de rutas personales, nombres de cuenta ni datos del
  entorno del usuario en el código, la documentación o los commits.

## Diseño

### Tecnología y ubicación

- **C# con WinForms sobre .NET Framework 4.8**: viene con Windows 10/11, así que
  en el PC de juego no se instala nada. El `.exe` pesa unos KB.
- Compila en Linux con el SDK de `dotnet` y el paquete oficial
  `Microsoft.NETFramework.ReferenceAssemblies` (probado el 2026-12-09 con
  `dotnet` 10: un WinForms `net48` con `HttpClient` y `ZipFile` compila sin
  avisos). El CI (Ubuntu) trae `dotnet`.
- Descartados: .NET 8+ autocontenido (60–150 MB), Go o Rust (interfaz de
  Windows pobre o compilación cruzada), PowerShell (política de ejecución).
- Código en `tools/AddonUpdater/` de este repo. Sin dependencias de NuGet en
  tiempo de ejecución.

### Publicación (`ci.yml`)

- Job `Publicar`: añade a la release `latest` un `versions.json` generado desde
  el `## Version` del `.toc` de cada addon (el `<Addon>.toc` o, si no existe, el
  primero que haya), p. ej. `{"RaidStyleFrames": "0.4.6", "RosterReport": "0.2.1"}`.
- Job nuevo `Instalador`: compila la app en cada push y PR (falla el CI si no
  compila). En `main`, si cambia `tools/AddonUpdater/` (o a mano), regenera la
  release aparte `instalador` con `AddonUpdater.exe`. Esa release no la toca el
  job `Publicar`, así que no se borra con cada publicación de addons.
- Convención: **cada cambio de addon que llegue al juego sube `## Version`**; si
  no, la app no ve la actualización. Avisado a las sesiones de RaidStyleFrames y
  RosterReport.

### Pantalla

- Ruta del juego (por defecto
  `C:\Program Files (x86)\World of Warcraft\_forever_`, si existe) con botón
  "Examinar". Se guarda en `%APPDATA%\wow-addons\AddonUpdater.json`. La app
  comprueba que la carpeta tiene `Interface\AddOns` o `WTF` antes de aceptarla.
- Lista de addons (los de `versions.json`): nombre · versión instalada (`## Version` del `.toc` en disco) · versión
  disponible · botón "Instalar" o "Actualizar" (desactivado si está al día).
- Botones "Comprobar", "Actualizar todo" (solo los instalados con versión
  distinta; no instala addons nuevos) y "Exportar errores", y una línea de
  estado. Los textos de la interfaz van en español (excepción a la regla 5 de
  idioma, anotada en el [[README]]).

### Instalar y actualizar

1. Si hay un proceso `Wow`/`WowT`/`WowB` abierto, avisa y no escribe nada (solo
   mira la lista de procesos; no lee ni toca el juego).
2. Descarga `releases/download/latest/<Addon>.zip` (por etiqueta, no depende de
   qué release marca GitHub como la última) a `Interface\AddonUpdater.tmp\`
   (misma unidad que `AddOns`, fuera de ella: el juego no la carga).
3. Comprueba que el `.zip` solo contiene la carpeta `<Addon>/` y ninguna ruta
   con `..` ni absoluta.
4. Lo descomprime en temporal, renombra la carpeta instalada a una copia de
   seguridad, mueve la nueva a `Interface\AddOns\<Addon>` y borra la copia. Si
   algo falla, restaura la copia; una copia que quede de una ejecución
   interrumpida se restaura en la siguiente, nunca se borra sin tener el addon
   en su sitio.

### Exportar errores

- Recorre `WTF\Account\*\SavedVariables\<Addon>.lua` de los addons del repo y
  extrae la variable `<Addon>Errors` con el formato aprobado en
  [[Registro de errores en los addons]].
- Se lee con un lector de tablas Lua de verdad (cadenas con escapes, claves
  `["x"]` y `x`, números, booleanos, tablas anidadas, todo en una línea o en
  varias), no con expresiones regulares: el juego serializa a su manera.
- Escribe un `.txt` en el Escritorio
  (`wow-addons-errores-AAAAMMDD-HHMM.txt`): por addon y cuenta, versión, build
  y cada error con fechas legibles, veces, combate, mensaje y traza. La carpeta
  de la cuenta sale como `<CUENTA>` y la ruta del juego como `<JUEGO>`.
  Opcional (casilla): añadir `Logs\taint.log`.
- Botón para abrir la carpeta del fichero.

## Criterios de finalización

- El usuario instala la app en el PC de juego, actualiza un addon con ella y
  exporta un registro de errores.
- CI en verde, comprobaciones de seguridad de la bóveda en verde.

## Código

- `tools/AddonUpdater/`: la app. `Core/` es la lógica sin interfaz
  (`LuaReader`, `FlatJson`, `Toc`, `GamePaths`, `AddonInstaller`,
  `ErrorExport`, `ReleaseClient`); `MainForm.cs` la ventana; `Settings.cs` la
  configuración. Versión de la app: `<Version>` del `.csproj`.
- `tools/AddonUpdater.Tests/`: pruebas de `Core/` sin framework (programa de
  consola `net8.0`), corren en Linux y en el CI.
- Paquetes de NuGet fijados con hash en `packages.lock.json` y restaurados con
  `--locked-mode`: solo `Microsoft.NETFramework.ReferenceAssemblies` (compilación).

## Prueba en el PC de juego

1. Con el juego **cerrado**, descarga `AddonUpdater.exe` de la release
   `instalador` y ábrelo. Si Windows SmartScreen avisa: "Más información" →
   "Ejecutar de todas formas".
2. Si la ruta no sale sola, pulsa "Examinar…" y elige
   `World of Warcraft\_forever_`.
3. Mira la lista: cada addon con su versión instalada y la disponible.
4. Pulsa "Actualizar" (o "Instalar") en un addon. Debe decir "Instalado: …" y la
   fila pasar a "Al día".
5. Abre el juego y pulsa "Actualizar" otra vez: debe avisar de que el juego está
   abierto y no tocar nada.
6. Con un addon que ya guarde su registro de errores
   ([[Registro de errores en los addons]]), haz `/reload` en el juego, ciérralo
   y pulsa "Exportar errores". Sale `wow-addons-errores-AAAAMMDD-HHMM.txt` en el
   Escritorio; "Mostrar el fichero" lo señala en el Explorador.
7. Trae ese `.txt` al PC de desarrollo (no se sube al repo) y cuenta en una
   frase qué viste.

## Verificación

- 2026-12-09, PC de desarrollo (Linux, `dotnet` 10), en `tools/`: los mismos
  comandos que el job `Instalador` (`dotnet restore … --locked-mode`,
  `dotnet build AddonUpdater -c Release` sin avisos con `TreatWarningsAsErrors`,
  `dotnet run --project AddonUpdater.Tests -c Release`): **OK, 77
  comprobaciones**. `AddonUpdater.exe` de 50 KB.
- El script de `versions.json` del job `Publicar`, ejecutado en local sobre
  `addons/`, da `{"ProbeAuras": "0.1.0", "RaidStyleFrames": "0.4.6",
  "RosterReport": "0.2.1"}`. Los bloques `run` de `ci.yml` pasan `bash -n`; el
  YAML lo valida el CI.
- 2026-12-09, push de `1eae9a9` a `main`: `ci` en verde (Verificar, Fugas,
  Instalador, Publicar, Publicar instalador). La release `latest` apunta a
  `1eae9a9` con los tres `.zip` y `versions.json` (`RaidStyleFrames` 0.5.0); la
  release `instalador` trae `AddonUpdater.exe` (51 712 bytes) y GitHub sigue
  marcando `latest` como la última.
- 2026-12-09, prueba del usuario en el PC de juego: la app abre, actualiza un
  addon y lo deja "Al día"; con el juego abierto avisa y no toca nada. Exportó
  el registro tras `/rsf errors test` y `/reload`: un `.txt` con el error de
  prueba de RaidStyleFrames 0.5.0 (fechas, combate, mensaje y traza), la cuenta
  como `<CUENTA>` y el aviso de que no hay `taint.log`. El fichero está en
  `results/` (no se versiona).
- La ruta no salió sola: el juego del usuario no está en ninguna de las dos
  rutas por defecto. Con "Examinar…" se guardó y ya sale sola.

## Resultado

AddonUpdater 0.1.0 publicado en la release `instalador` y en uso en el PC de
juego. Sustituido el 2026-12-09 por [[Instalador en Rust con aspecto de Forever]] (el código C# se retiró del repo; queda en el historial). Mejoras posibles, sin tarea abierta: detectar la ruta del juego desde el
registro de Battle.net y concordar los plurales del informe ("1 veces").

### 0.1.1: sin caché al comprobar (2026-12-09)

- **Fallo visto por el usuario:** tras publicar RaidStyleFrames 0.6.0, el botón
  Comprobar seguía mostrando 0.5.0 como disponible; al reiniciar el instalador
  apareció la 0.6.0. Desde Linux, la misma URL ya daba 0.6.0.
- **Causa probable:** el servidor de los ficheros de la release responde con
  `Last-Modified` y `ETag` pero sin `Cache-Control`, y en .NET Framework
  `HttpClient` va sobre `HttpWebRequest`, que puede reutilizar la copia
  guardada. No se pudo reproducir sin Windows.
- **Arreglo (`Core/ReleaseClient.cs`):** en .NET Framework, `WebRequestHandler`
  con `RequestCacheLevel.NoCacheNoStore` (referencia
  `System.Net.Http.WebRequest` en el `.csproj`), y en todas las peticiones
  `Cache-Control: no-cache, no-store` y `Pragma: no-cache`. Las pruebas
  (.NET 8, sin esa caché) usan `HttpClientHandler`.
- Verificación local: compila sin avisos y pasan las 77 comprobaciones.
  CI del commit `5bb4f92` en verde y 0.1.1 publicado en la release
  `instalador`. El usuario confirmó el 2026-12-09 que Comprobar ya detecta
  la versión nueva (RaidStyleFrames 0.6.1) sin reiniciar el instalador.
