---
Nombre: Addons externos en el instalador
Estado: En curso
Resumen: El instalador (tools/addon-updater 0.3.0) instala y actualiza también addons de otros autores desde CurseForge, en una sección aparte ("Addons externos"). "Actualizar todo" no los toca; su botón pregunta antes de instalar y dice si esa versión está revisada en el repo. Primer externo - Forever MogIt (sk0lu), 1.3.3 auditada y limpia. 0.3.0 publicada (CI en verde); falta la prueba en el PC de juego.
Decisiones: 2026-12-12. El usuario pide addons externos en el instalador - categoría aparte con separador, "Actualizar todo" solo para los nuestros y sin preguntar como hasta ahora, y el botón de cada externo pregunta antes de instalar para poder revisar la versión nueva. Antes, auditoría de Forever MogIt 1.3.3 - limpia. La lista de externos va fija en el código del instalador (añadir uno exige revisarlo y publicar instalador). La pregunta sale también al instalar por primera vez, no solo al actualizar.
Bloqueada: []
Fecha de creación: 2026-12-12T11:10:00+01:00
Última modificación: 2026-12-23T10:08:10+01:00
---

# Addons externos en el instalador

## Objetivo

Que el instalador del PC de juego también instale addons de otros autores que
el usuario usa, sin mezclarlos con los del repo y sin que se actualicen solos:
una versión nueva de un addon ajeno puede traer código malicioso, así que cada
actualización se confirma a mano después de revisarla.

No es un addon nuestro: no aplica "¿Lo cubre el juego?". Los addons externos no
pasan por [[normas]] como código nuestro, pero sí se auditan antes de añadirlos
(abajo) y en cada versión nueva que el usuario quiera instalar.

## Diseño

- `src/core/external.rs`: la lista fija `EXTERNAL_ADDONS` (carpeta, título,
  autor, proyecto de CurseForge, prefijo del nombre del fichero) y, por cada
  uno, las **versiones revisadas** en el repo: ID del fichero de CurseForge y
  SHA-256 del `.zip`.
- Última versión: la lista de ficheros de la web de CurseForge
  (`www.curseforge.com/api/v1/mods/<proyecto>/files`, sin clave de API; la API
  oficial sí la pide). Se coge el fichero estable (`releaseType` 1) y aprobado
  más nuevo, y la versión sale del nombre (`ForeverMogIt-v1.3.3.zip` →
  `1.3.3`). Es una API no documentada: si cambia o falla, la fila sale "Sin
  datos" y lo nuestro sigue funcionando.
- Descarga: el enlace de descarga de la web
  (`…/files/<id>/download`). Se comprueba el tamaño que anuncia CurseForge y,
  si el fichero es una versión revisada, su SHA-256 (si no coincide, se borra y
  no se instala). Se instala con el mismo `installer::install` que los
  nuestros: el `.zip` solo puede traer la carpeta del addon, sin rutas raras, y
  nunca con el juego abierto.
- Interfaz: la lista de antes pasa a "Addons del repo"; debajo, separada por su
  cabecera, "Addons externos · de otros autores · cada actualización pregunta
  antes". "Actualizar todo" solo usa la lista del repo. El botón de un externo
  abre una pregunta con el autor, el fichero, la versión instalada y la nueva,
  si esa versión está revisada en el repo (o cuál es la última revisada), un
  enlace a su página de CurseForge y los botones Instalar/Actualizar y
  Cancelar.
- La línea de estado de "Comprobar" añade cuántos externos tienen versión nueva
  ("revísala antes de actualizar") o si no se pudo consultar CurseForge.
- Pendiente de confirmar: el enlace de la página es el corto de CurseForge
  (`www.curseforge.com/projects/1821953`), que debe redirigir a la ficha; desde
  Linux CurseForge responde 403 a `curl` y no se pudo comprobar.

### Añadir un externo o una versión revisada

1. Descargar el `.zip` a una carpeta vacía y tratarlo como datos (no ejecutar
   nada). Auditarlo como abajo.
2. Añadir la entrada (o la versión revisada, la primera de su lista) en
   `src/core/external.rs` con su ID de fichero y SHA-256.
3. Subir `version` en `Cargo.toml` del instalador y publicarlo.

## Auditoría de Forever MogIt 1.3.3 (2026-12-12)

- Fuente: CurseForge, proyecto 1821953, fichero 10207543
  (`ForeverMogIt-v1.3.3.zip`, 287 083 bytes, SHA-256
  `7466d33cf59ecdabbfefc976764148afe00613864761ac2cf3a434d9d18bbd7c`). Autor
  sk0lu, licencia MIT, sin repo público. 17 ficheros: `.toc`, `README.txt`, 10
  `.lua` propios y 4 librerías.
- `.toc`: Interface 16001, un único SavedVariables propio (`ForeverMogItDB`),
  `AddonCompartmentFunc` propia; carga solo sus ficheros.
- **Ficheros de datos** (`Sources.lua`, `ItemData.lua`, `Appearances.lua`,
  `Sets.lua`): compilados con `luac5.1 -l` (sin ejecutarlos) solo contienen
  constantes y tablas (LOADK, NEWTABLE, SETTABLE, SETLIST): ninguna llamada ni
  acceso a globales. Sin bytes fuera de ASCII salvo tildes en textos.
- **Globales que usa cada fichero** (sacados del bytecode, así no se escapa
  ninguno): solo API de interfaz, objetos, colección de transfiguración,
  temporizadores, tooltips, popups y sonidos. Escribe solo `ForeverMogItDB`,
  sus comandos (`/fmog`), su función del compartimento y `UISpecialFrames`.
- **No hay**: `loadstring`, `RunScript`, `load`, `setfenv`/`getfenv`, acceso a
  `_G` (salvo LibStub, estándar), código ofuscado o cifrado, `string.char` ni
  escapes numéricos sospechosos; `SendChatMessage`, `C_ChatInfo`,
  `SendAddonMessage`, susurros, canales ni BNet; oro, subasta, correo,
  comercio, banco, mercader, macros, atajos ni acciones seguras; ni
  manipulación de otros addons (`C_AddOns`, `EnableAddOn`…) o de sus
  SavedVariables.
- Hooks: `TooltipDataProcessor.AddTooltipPostCall` y `HookScript` de
  `GameTooltip` (una línea en el tooltip y una vista 3D opcional; su `OnUpdate`
  se limita a cada 0,1 s) y `OnEnter`/`OnLeave` del minimapa (LibDBIcon). Nada
  protegido ni en combate.
- Lo que toca fuera de su ventana: los **conjuntos personalizados** de
  transfiguración del propio juego (`C_TransmogCollection.NewCustomSet`,
  `ModifyCustomSet`, `RenameCustomSet`, `DeleteCustomSet`), solo cuando el
  usuario pulsa "Al juego"/"Del juego" o activa "mantener sincronizado" (apagado
  por defecto); sustituir uno con otro nombre o borrarlo pregunta antes.
- Datos que guarda: lista de deseos, atuendos y lo que "aprende" al jugar
  (nombre de PNJ y vendedores y la zona donde sueltan o venden objetos con
  apariencia). Solo guarda PNJ: filtra por GUID `Creature`/`Vehicle`, nunca
  jugadores. No envía nada a nadie.
- Única URL: la de Wowhead de un objeto, que solo se muestra en una caja para
  copiarla. Compartir atuendos genera un texto (`FMOG1:…`) para copiarlo a
  mano; al importarlo solo acepta números.
- **Librerías**, comparadas byte a byte (sin contar finales de línea) con
  copias independientes: LibStub (rev. 76, minor 2), CallbackHandler-1.0
  (minor 8, rev. 26), LibDataBroker-1.1 (minor 4, igual que el repo oficial de
  tekkub) y LibDBIcon-1.0 (minor 57, igual que en 11 addons publicados):
  idénticas.
- Conclusión: limpio. Lo más delicado es que puede crear, cambiar y borrar los
  conjuntos personalizados del juego, siempre a petición del usuario.

## Revisión de Forever MogIt 1.3.11 (2026-12-23)

- Fichero 10527139 (`ForeverMogIt-v1.3.11.zip`, 299 457 bytes, SHA-256
  `e35e25326a57e3b1db9209c52fcbfd233deffcf82843a59c3d597ca05b077fe2`).
  Comparado entero con la 1.3.3 auditada; incluye lo de la 1.3.4 a la 1.3.10,
  cuyos `.zip` no se han revisado uno a uno.
- Sin cambios: las 4 librerías, `Learn.lua`, `Tooltip.lua` y `Sets.lua`. Mismos
  17 ficheros. `.toc`: versión e Interface `16001, 16002`.
- Los ficheros de datos siguen sin llamadas ni globales (`luac5.1 -l`).
- Globales nuevos: solo `TooltipUtil` y `_G`, este para leer
  `ShoppingTooltip1` y `ShoppingTooltip2` (colocar la vista 3D). Ninguno nuevo
  de escritura.
- Código nuevo: huecos ocultos en los atuendos, posición de la vista 3D, sus
  arreglos en la subasta (solo lee el tooltip) y más datos de botín.
- Conclusión: limpia. El instalador 0.3.0 avisa de que no está revisada y solo
  comprueba su tamaño; el 0.3.1 la trae como revisada, con su SHA-256.

## Criterios de finalización

- El instalador 0.3.0 publicado en la release `instalador` (CI en verde).
- En el PC de juego: la sección "Addons externos" sale aparte; "Actualizar
  todo" no toca Forever MogIt; su botón pregunta antes e instala la 1.3.3, que
  pasa a "Al día", y el enlace abre su página de CurseForge.

## Verificación

- 2026-12-12, PC de desarrollo (Linux), en `tools/addon-updater`:
  `RUSTFLAGS=-Dwarnings cargo clippy --all-targets` limpio; `cargo test`: 31 de
  la lógica (4 nuevas de `external` y 1 de la comprobación de la descarga), 1
  de la barra de ventana, 1 nueva de la sección de externos y su pregunta y 2
  del tema, todas OK.
- `cargo test --test live_release external -- --ignored`: CurseForge responde
  (última 1.3.3), la descarga del fichero revisado coincide con su SHA-256 y se
  instala en una carpeta de juego falsa con la versión 1.3.3.
- 2026-12-12, push de `7711d7c` a `main`: CI entero en verde (Verificar,
  Fugas, Instalador, Publicar y Publicar instalador). La release `instalador`
  apunta a ese commit con `AddonUpdater-Setup.exe` (5,2 MB) y `app.json`
  (0.3.0).
- 2026-12-23, instalador 0.3.1 (1.3.11 revisada), en local: clippy limpio y
  `cargo test` en verde; la prueba en vivo descarga la 1.3.11, coincide con su
  SHA-256 y se instala. Falta publicarlo.
- Pendiente: prueba en el PC de juego. Con esta versión se prueba también la
  actualización automática pendiente de
  [[Instalador en Rust con aspecto de Forever]] (0.2.0 → 0.3.0).

## Prueba en el PC de juego

1. Abre el instalador: debe salir la franja dorada de versión nueva (0.3.0).
   Pulsa "Actualizar instalador": se cierra y se vuelve a abrir ya en 0.3.0
   ("Acerca de" lo dice).
2. Pulsa "Comprobar". Debajo de "Addons del repo" debe salir "Addons externos"
   con ForeverMogIt.
   Si ya lo tenías instalado en 1.3.3 sale "Al día" sin botón: para probar la
   pregunta, borra antes la carpeta `World of Warcraft\_forever_\Interface\AddOns\ForeverMogIt`
   con el juego cerrado (sus datos guardados, en `WTF`, no se tocan).
3. Si tienes algún addon del repo desactualizado, pulsa "Actualizar todo": solo
   debe tocar los del repo, nunca ForeverMogIt.
4. Pulsa el botón de ForeverMogIt: debe salir la pregunta con el autor, la
   versión y "Esta versión es la que se revisó en el repo". Pulsa "Abrir su
   página en CurseForge" y di si abre la ficha del addon. Luego "Cancelar": no
   debe instalar nada.
5. Vuelve a pulsarlo y acepta: debe quedar "Al día" con 1.3.3. En el juego,
   el addon aparece en la lista de addons como "Forever MogIt".
6. Cuenta en una frase qué viste.

## Resultado

<Se rellena al completar.>
