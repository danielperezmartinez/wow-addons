---
Nombre: Addons externos en el instalador
Estado: Hecha
Resumen: El instalador (tools/addon-updater) instala y actualiza también addons de otros autores desde CurseForge, en una sección aparte ("Addons externos"). "Actualizar todo" no los toca; su botón pregunta antes de instalar y dice si esa versión está revisada en el repo. Externos - Forever MogIt (sk0lu), OpenMap (mapa del mundo único) y DungeonJournal (mazmorras), los tres auditados. La 0.4.0, publicada, añade los dos últimos; la 0.4.1 da por revisado Forever MogIt 1.3.14. La 0.5.0, publicada, lee la lista de external-addons.json, publicado aparte, así que auditar un externo ya no pide compilar ni actualizar el instalador. Cerrada por el usuario sin resultados anotados de la prueba en el PC de juego.
Decisiones: 2026-12-12. El usuario pide addons externos en el instalador - categoría aparte con separador, "Actualizar todo" solo para los nuestros y sin preguntar como hasta ahora, y el botón de cada externo pregunta antes de instalar para poder revisar la versión nueva. Antes, auditoría de Forever MogIt 1.3.3 - limpia. La lista de externos va fija en el código del instalador (añadir uno exige revisarlo y publicar instalador). La pregunta sale también al instalar por primera vez, no solo al actualizar. 2026-12-28 - el usuario quería un addon propio de mapa del mundo único con solo los extras que le interesan; antes prueba OpenMap, y de paso DungeonJournal. Si OpenMap no le convence, se vuelve a plantear el propio. 2026-12-28 - el usuario pide no tener que actualizar el instalador en cada auditoría y aprueba pasar la lista de externos del código a un fichero de datos (sustituye a "la lista va fija en el código"). Publicada la 0.5.0, el usuario da la tarea por cerrada.
Bloqueada: []
Fecha de creación: 2026-12-12T11:10:00+01:00
Última modificación: 2026-12-28T17:21:31+01:00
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

- `external-addons.json`, en la raíz del repo: la lista de externos (carpeta,
  título, autor, proyecto de CurseForge, prefijo y sufijo del nombre del fichero,
  aviso) y, por cada uno, las **versiones revisadas** en el repo, de la más nueva a
  la más vieja: ID del fichero de CurseForge y SHA-256 del `.zip`.
- El CI la valida (`scripts/check-external-addons.sh`, en `Verificar`) y la publica
  en la release `externos` sin compilar nada. Está fuera de `tools/addon-updater`
  para no lanzar la compilación del instalador.
- El instalador (desde la 0.5.0) la descarga en cada "Comprobar" y la vuelve a
  validar con las mismas reglas (`parse_list` en `src/core/external.rs`; si cambia
  una, cambia la otra). Un solo dato malo rechaza el fichero entero. Guarda la
  última buena junto a su configuración y la usa, avisando, si no puede leer la
  publicada. Descarta los externos con el nombre de un addon del repo.
- Los campos que el instalador no conoce se ignoran, para poder ampliar el fichero
  sin romper los instaladores viejos. Hasta la 0.4.1 llevan la lista fija dentro.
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
- Un proyecto de CurseForge puede publicar para varios clientes (OpenMap: Retail
  y Forever; DungeonJournal: Classic Era y TBC). Solo cuentan los ficheros cuya
  versión de juego es la 1.60 o posterior (`is_for_forever`). `filePrefix` y
  `fileSuffix` se eligen para que la versión salga igual que el `## Version` del
  `.toc`, porque se comparan como texto (OpenMap lleva la «v»).
- La descarga de un `.zip` tiene 30 minutos de límite (antes 60 segundos) y falla
  si pasa 1 minuto sin recibir datos: OpenMap pesa 226 MB. El tamaño sale en la
  pregunta y en la línea de estado.
- `note` (opcional): aviso propio de un addon que sale en su pregunta (lo usa
  DungeonJournal).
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
   `external-addons.json` con su ID de fichero y SHA-256, y pasar
   `scripts/check-external-addons.sh`.
3. Commit y push con el OK del usuario; comprobar que la release `externos` apunta
   a ese commit. En el PC de juego basta con pulsar "Comprobar".

Solo hay que tocar y publicar el instalador si el addon necesita algo que no sabe
hacer (otra web que no sea CurseForge, varias carpetas en el `.zip`…).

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

## Revisión de Forever MogIt 1.3.14 (2026-12-28)

- Fichero 10658767 (`ForeverMogIt-v1.3.14.zip`, 302 074 bytes, SHA-256
  `26a5f402ef6f89a3b4d074c872a1662fb7329b5885c75cb291442826f887dc61`).
  Comparado entero con la 1.3.11 revisada; incluye lo de la 1.3.12 y la 1.3.13.
- Sin cambios: las 4 librerías, los 4 ficheros de datos, `Catalog.lua`,
  `Learn.lua` y `Tooltip.lua`. Mismos 17 ficheros.
- Código nuevo: ventana de tamaño libre y a pantalla completa (`/fmog full`), y
  arreglos de la vista 3D que se recargaba sin parar.
- Un solo global nuevo, de lectura: `C_Texture` (iconos del botón).
- En mazmorra, si el juego oculta si el tooltip está visible, usa los avisos
  `OnShow`/`OnHide` del propio tooltip; solo decide si se ve la vista 3D.
- Conclusión: limpia. El instalador 0.4.0 avisa de que no está revisada; el 0.4.1
  la trae como revisada.

## Auditoría de OpenMap 0.8.19.2 (2026-12-28)

- Fuente: CurseForge, proyecto 1735937, fichero 10415838
  (`OpenMap-v0.8.19.2-forever.zip`, 226 344 466 bytes, SHA-256
  `c92e6148282f5e78794d8a0c396f19d0c2732885e881b68f962d50c4f5a6fe17`). Autor
  jigrobbulus, licencia MIT. 3753 ficheros: 108 `.lua`, 8 `.xml` y 3632 imágenes
  (589 MB descomprimido). Ningún ejecutable.
- **Igual que su repo público** (`openmap-world/openmap`, etiqueta `v0.8.19.2`):
  todos los `.lua`, `.xml` y el `.toc` coinciden, salvo la línea de versión que
  pone el empaquetado. Las imágenes no se han comparado.
- **Librerías**: LibStub, CallbackHandler y Ace3. 9 ficheros de Ace3 son de una
  revisión anterior a la actual del repo oficial; se revisaron las diferencias de
  6 y son mejoras de Ace3. Los otros 3 (`AceGUIContainer-DropDownGroup`,
  `AceGUIContainer-InlineGroup`, `AceGUIWidget-ColorPicker`) solo se sabe que
  difieren en unas pocas líneas.
- Los ficheros de datos no llaman a nada, salvo `Tiles.lua` (10 llamadas).
  Escribe solo sus globales.
- Único `loadstring`: `Map/QuestieDB.lua`, para leer tablas del addon QuestieDB si
  está instalado. No recibe nada de otros jugadores.
- **Mensajes a otros** (`OpenMapLoc` y los de marcas, con límite de envío):
  - Tu posición, a la hermandad y a los amigos que usan OpenMap: **apagado de
    serie**; lo pregunta una vez al abrir el mapa. Nunca dentro de mazmorras,
    bandas ni campos de batalla.
  - **De serie**, un saludo oculto con la versión del addon a cada amigo que se
    conecta. Se evita apagando «Amigos en el mapa», «Miembros de la hermandad en
    el mapa» y «Compartir tu ubicación».
  - Marcas del mapa, solo al pulsar compartir; las que llegan preguntan antes.
- Cambia opciones del juego (coordenadas y fundido del mapa, tamaño de ventana) y
  devuelve las coordenadas y el fundido al salir. Los FPS y el vsync, solo durante
  su prueba de rendimiento o si se pone un límite.
- **No hay**: chat visible, oro, correo, subasta, comercio, macros ni acciones por
  el jugador. Sus botones seguros solo pulsan los del mapa, con mando.
- Conclusión: limpio. Modifica el mapa del juego en vez de abrir otro, así que un
  posible *taint* solo se ve jugando. Pide desactivar otros addons de mapa.

## Auditoría de DungeonJournal 4.0.3 (2026-12-28)

- Fuente: CurseForge, proyecto 1707971, fichero 10662723 (`DungeonJournal4.0.3.zip`,
  45 675 651 bytes, SHA-256
  `01bb8b0b01a9a413f18a31e0e9c5298f1ff25496e64581f7f7a8cf82983430e5`). Autor
  ExehnTV, todos los derechos reservados, sin repo público. Carpeta
  `ForeverDungeonJournal`; 1010 ficheros: 102 `.lua` y 903 imágenes. Ningún
  ejecutable.
- Son unos 12 MB de Lua: se ha revisado por los globales que usa (bytecode) y
  leyendo el código de cada llamada delicada, **no línea a línea**. Legible, sin
  ofuscar, pero con los comentarios quitados.
- **No hay**: `loadstring`, `RunScript`, `setfenv`, oro, correo, subasta, comercio
  ni acceso a los datos de otros addons por esas vías.
- LibDeflate 1.0.2: mismo bytecode que la oficial, salvo el año del copyright y
  una línea que la expone como `FDJLibDeflate`.
- **Posición en mazmorra, activada de serie** (`Systems/DungeonPosition.lua`): el
  juego no da a los addons la posición dentro de instancias. El addon la deduce:
  cambia el punto de seguimiento a sitios conocidos, oculta la flecha del juego,
  mide dónde la coloca en pantalla y calcula dónde estás. Usa API permitida y se
  salta los valores secretos, pero rodea una restricción: en un addon nuestro lo
  prohíbe [[normas]] (apartado 3). No se envía a nadie. Se apaga en sus opciones
  con «Desactivar la posición en directo» (también hay un botón en el mapa).
- **Automatismos, apagados de serie**: aceptar y entregar las misiones de la ruta
  y coger el vuelo que marca la flecha. Recomendado no activarlos.
- Solo al pulsar: seleccionar un jefe (y marcar a los raros), compartir misiones,
  buscar o publicar grupo, usar un objeto, abandonar misión (con la pregunta del
  juego). Son botones seguros del juego.
- Mensajes a otros: solo su versión, a la hermandad y al grupo, para avisar de
  actualizaciones.
- Guarda un registro de mazmorras con el nombre y la clase de los compañeros de
  grupo, solo en su archivo local.
- "Exportar" crea un código con personaje, reino, misiones, talentos y mazmorras
  para pegarlo a mano en `foreverjournal.pro`. El addon no puede enviarlo solo.
- Conclusión: sin código malicioso, con el aviso de la posición, que el instalador
  enseña antes de instalar.

## Criterios de finalización

- El instalador 0.3.0 publicado en la release `instalador` (CI en verde).
- El instalador 0.4.0 publicado, y OpenMap y DungeonJournal instalados con él en
  el PC de juego.
- El instalador 0.5.0 y la release `externos` publicados, y una auditoría posterior
  que llegue al PC de juego sin actualizar el instalador.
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
- 2026-12-28, instalador 0.4.0, en local: `cargo test` en verde (32 de la lógica,
  1 nueva: ficheros de otros clientes), clippy limpio y la prueba en vivo descarga
  los tres externos, coinciden con su SHA-256 y se instalan. La lista y la
  pregunta con el aviso caben en la ventana (imagen generada).
- 2026-12-28, push de `cf7864b` a `main`: CI entero en verde; la release
  `instalador` apunta a ese commit (0.4.0) y el `.exe` coincide con su SHA-256.
- 2026-12-28, instalador 0.5.0 (lista descargable), en local: clippy limpio,
  `cargo test` en verde (34 de la lógica), la prueba en vivo descarga e instala los
  tres externos leyendo `external-addons.json`, y el script rechaza 19 listas mal
  hechas.
- 2026-12-28, push de `6cb4bf2` a `main`: CI entero en verde; las releases
  `externos`, `instalador` (0.5.0) y `latest` apuntan a ese commit. La lista
  publicada es idéntica a la del repo y el `.exe` coincide con su SHA-256.
- Sin resultado anotado: la prueba en el PC de juego. Con esta versión se prueba también la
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

Con la 0.4.0, OpenMap y DungeonJournal:

1. Con el juego cerrado, pulsa "Instalar" en OpenMap. Son 226 MB: tarda, y la
   línea de estado dice "Descargando OpenMap, 226 MB…". Debe quedar "Al día" con
   `v0.8.19.2`.
2. Pulsa "Instalar" en ForeverDungeonJournal: la pregunta debe traer el aviso de
   la posición. Debe quedar "Al día" con `4.0.3`.
3. Entra al juego y abre el mapa (M). Cuando pregunte si compartes tu ubicación,
   elige lo que prefieras. Acerca y aleja con la rueda entre zonas, y prueba a
   abrir el mapa también en combate.
4. Escribe `/dj`, entra en las opciones y marca «Desactivar la posición en
   directo» si no la quieres, antes de entrar en una mazmorra.
5. Cuenta qué extras de OpenMap te sobran y cuáles usas, y si sale algún error.

Con la 0.5.0, la lista descargable:

1. Actualiza el instalador a la 0.5.0 y pulsa "Comprobar": deben salir los mismos
   tres externos, sin ningún aviso de que no se pudo leer la lista.
2. Tras la siguiente auditoría, pulsa solo "Comprobar" y luego el botón del addon:
   la pregunta debe decir que esa versión está revisada, sin actualizar el
   instalador.

## Resultado

El instalador ofrece los addons externos en su sección, preguntando antes de
instalar, y desde la 0.5.0 lee la lista de la release `externos`: auditar uno solo
cambia `external-addons.json`. El usuario cerró la tarea el 2026-12-28 sin contar el
resultado de las pruebas en el PC de juego; si algo falla allí, se reabre esta nota.
