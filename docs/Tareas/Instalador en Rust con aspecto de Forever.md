---
Nombre: Instalador en Rust con aspecto de Forever
Estado: Hecha
Resumen: Instalador (tools/addon-updater) rehecho en Rust con interfaz Slint, aspecto que recuerda a WoW Forever con todo el aspecto en ui/theme.slint y ui/assets/, ventana sin marco del sistema, instalación NSIS de verdad (menú Inicio, icono, desinstalador, sin administrador) y actualización automática desde la release "instalador". Sustituye a la versión C# WinForms, retirada del repo. Compila y pasa las pruebas en Linux y el .exe y su instalación se generan desde Linux; CI en verde, publicado y probado en el PC de juego; la actualización automática, probada también (a la 0.5.0).
Decisiones: 2026-12-09. El usuario aprueba Rust + Slint e instalador NSIS. Pide aspecto que recuerde a WoW Forever y que se pueda cambiar fácilmente si Blizzard cambia el suyo; aprueba la maqueta. Pide quitar la barra del sistema y llevar minimizar/maximizar/cerrar a la propia app. Pide la actualización automática ya. Licencia de Slint - la gratuita con atribución ("Acerca de"). Compilación para Windows desde Linux (mingw), en local dentro de Docker para no instalar nada en el sistema.
Bloqueada: []
Fecha de creación: 2026-12-09T12:27:00+01:00
Última modificación: 2026-12-28T17:30:09+01:00
---

# Instalador en Rust con aspecto de Forever

## Objetivo

La versión C# ([[Instalador y actualizador de addons]]) funcionaba, pero:

- Era un `.exe` suelto, con el icono por defecto de Windows: no se instalaba,
  no salía en el menú Inicio ni en "Aplicaciones instaladas" y no se podía
  anclar con comodidad.
- Su aspecto era el de WinForms por defecto.

Se rehace con las mismas funciones (comprobar, instalar/actualizar por addon y
todo, exportar errores, ruta del juego configurable) y las mismas
restricciones de [[normas]] y de seguridad que la tarea original, más la
actualización de la propia app.

## Diseño

### Tecnología

- **Rust + Slint** (renderizador por software y backend winit: sin GPU ni
  .NET). Revisa el descarte de Rust de la tarea original ("interfaz de Windows
  pobre o compilación cruzada"): Slint permite una interfaz propia y se compila
  para Windows desde Linux con `x86_64-pc-windows-gnu` y mingw.
- Licencia de Slint: la gratuita (Royalty-free 2.0), que pide atribución: el
  "Acerca de" muestra `AboutSlint`.
- Crates de la app: `slint`, `ureq` (HTTPS con rustls), `zip`, `serde_json`,
  `chrono`, `sha2`, `dirs`, `rfd` (elegir carpeta). Fijados en `Cargo.lock` y
  compilados con `--locked`; el compilador, en `rust-toolchain.toml`.
- `src/core/`: la lógica sin interfaz, portada de C# con sus 77 comprobaciones
  como `cargo test` (agrupadas en tests por módulo). Diferencias con C#: los
  plurales del informe concuerdan ("1 vez"), y versions.json se escribe en orden
  alfabético.
- `src/main.rs`: la ventana y el trabajo en hilos aparte; `src/chrome.rs`: la
  ventana sin marco; `src/system.rs`: juego abierto (`tasklist`, sin consola),
  abrir el Explorador y lanzar la actualización; `src/settings.rs`: la ruta del
  juego en `%APPDATA%\wow-addons\AddonUpdater.json` (mismo fichero que C#, así
  que la ruta guardada se conserva).

### Aspecto: tema separado y fácil de cambiar

- Recuerda a WoW Forever a partir de capturas del usuario (paneles oscuros con
  textura, marcos de bronce, títulos dorados, medallón redondo arriba a la
  izquierda, cabeceras de sección, barras como las de habilidades y
  reputación, botones rojos con borde dorado, cerrar en rojo con aspa dorada).
- **Nada de recursos del juego ni de Blizzard.** Icono y textura propios
  (`ui/assets/icon.svg` y su `.ico`/`.png`; `panel-texture.png` generada con
  ImageMagick). Fuentes OFL: Marcellus (textos) y Archivo Narrow (números:
  Marcellus dibuja el 0 como una O), con sus licencias junto a ellas.
- `ui/theme.slint`: un `global Theme` con todos los colores, degradados,
  fuentes, tamaños, espaciados e imágenes. **Para cambiar el aspecto se toca
  solo `ui/theme.slint` y `ui/assets/`.**
- `ui/components/`: piezas (marco, panel, medallón, barra de ventana, botón,
  casilla, barra, fila de addon) que solo leen de `Theme`.
- `tests/theme_tokens.rs` falla si aparece un color, degradado, imagen o fuente
  escritos fuera de `theme.slint`.

### Ventana sin marco

- Barra de título propia con minimizar, maximizar y cerrar; se arrastra desde
  la barra, doble clic maximiza y los bordes cambian el tamaño.
- Escollo resuelto: al mover o redimensionar, el sistema se queda el ratón y la
  app no ve soltar el botón; Slint seguía mandando todos los clics a la barra y
  todo arrastraba. `src/chrome.rs` le envía el "botón soltado" tras empezar.
- Escollo resuelto: una propiedad `maximized` y un callback `close` propios
  tapaban los de la ventana de Slint; se llaman `is-maximized` y `close-window`.
- `tests/ui_window_bar.rs` pulsa los tres botones en la ventana real con el
  backend de pruebas de Slint y comprueba que no arrastran.
- En Windows, una ventana sin marco puede no tener Aero Snap: se mira en la
  prueba.

### Instalación (NSIS) y publicación

- `installer/AddonUpdater.nsi`: instalación por usuario en
  `%LOCALAPPDATA%\Programs\wow-addons AddonUpdater`, sin administrador; acceso
  en el menú Inicio, opcional en el Escritorio; entrada "wow-addons Instalador"
  con desinstalador en "Aplicaciones instaladas" (desinstalar conserva la
  configuración). Sin firma de código: SmartScreen avisará la primera vez.
- `installer/build-windows.sh`: compila el `.exe` (subsistema GUI, icono, solo
  DLL de Windows), genera `AddonUpdater-Setup.exe` y `app.json`
  (`version`, `setup`, `sha256`). Lo usa el CI; en local, dentro de Docker con
  `installer/Dockerfile` (mismo Ubuntu y paquetes que el CI).
- `ci.yml`: el job **Instalador** pasa clippy y `cargo test` y compila para
  Windows; **Publicar instalador** regenera la release `instalador` con
  `AddonUpdater-Setup.exe` y `app.json` si cambia `tools/addon-updater`.

### Actualización automática

- Al abrir, la app lee `app.json` de la release `instalador`. Si su versión es
  mayor (`release::is_newer`), muestra una franja dorada con "Actualizar
  instalador".
- Descarga `AddonUpdater-Setup.exe` a una carpeta temporal, comprueba su SHA-256
  con el de `app.json` (si no coincide, lo borra y no lo ejecuta), lo lanza con
  `/S /UPDATE` y se cierra. La instalación espera a que la app se cierre, la
  sustituye y la vuelve a abrir. La carpeta temporal se borra al siguiente
  arranque.
- **Convención: cada cambio de la app que deba llegar al usuario sube
  `version` en `Cargo.toml`**; sin eso no se ofrece la actualización.

## Criterios de finalización

- El usuario instala la app con `AddonUpdater-Setup.exe`, la abre desde el menú
  Inicio, actualiza un addon y exporta un registro de errores en el PC de juego.
- La app se actualiza sola al publicar una versión mayor.
- Cambiar el tema solo exige tocar `ui/theme.slint` y `ui/assets/`.
- CI en verde y comprobaciones de seguridad de la bóveda en verde.

## Prueba en el PC de juego

1. No hace falta desinstalar nada: el `AddonUpdater.exe` antiguo se borra a mano
   cuando la nueva funcione.
2. Descarga `AddonUpdater-Setup.exe` de la release `instalador` y ábrelo. Si
   SmartScreen avisa: "Más información" → "Ejecutar de todas formas".
3. Deja marcado "Programa" (y, si quieres, "Acceso directo en el Escritorio"),
   instala y deja marcado "Abrir el instalador de addons".
4. Comprueba: icono propio, sin la barra de Windows; minimizar, maximizar,
   cerrar, arrastrar desde la barra, doble clic en la barra y cambiar el tamaño
   desde un borde. Prueba a arrastrar la ventana al borde de la pantalla
   (Aero Snap) y di si se acopla.
5. La carpeta del juego debe salir sola (la guardada por la versión anterior).
   Actualiza o instala un addon: debe pasar a "Al día".
6. Abre el juego y pulsa "Actualizar" en un addon: debe salir el aviso de juego
   abierto y no tocar nada.
7. Con el juego cerrado, "Exportar errores": sale el `.txt` en el Escritorio y
   "Mostrar el fichero" lo señala en el Explorador.
8. Menú Inicio: busca "wow-addons Instalador" y ánclalo. En Configuración →
   Aplicaciones → Aplicaciones instaladas debe aparecer con su icono.
9. Actualización automática: cuando se publique una versión mayor, al abrir la
   app sale la franja dorada; "Actualizar instalador" la cierra y la vuelve a
   abrir ya actualizada.
10. Cuenta en una frase qué viste; trae al PC de desarrollo las capturas que
    hagan falta (no se suben al repo).

## Verificación

- 2026-12-09, PC de desarrollo (Linux), en `tools/addon-updater` con
  `CARGO_TARGET_DIR` en `/tmp` y `RUSTFLAGS=-Dwarnings`: `cargo clippy
  --all-targets` limpio; `cargo test`: 26 de la lógica, 1 de la barra de
  ventana y 2 del tema, todos OK.
- `cargo test --test live_release -- --ignored`: descarga e instala (dos veces)
  cada addon de la release `latest` real en una carpeta de juego falsa: OK.
- La app real (`cargo run`) abre en Linux, lee la release (RaidStyleFrames
  0.7.0, RosterReport 0.3.0) y, sin carpeta, pide Examinar.
- Docker (`installer/Dockerfile`, Ubuntu 24.04 + mingw + NSIS, Rust 1.99.1):
  `installer/build-windows.sh` genera `AddonUpdater.exe` (10,8 MB, subsistema
  GUI, con icono, solo DLL del sistema) y `AddonUpdater-Setup.exe` (5,1 MB) con
  su `app.json`.
- 2026-12-09, push de `95ab748`: Verificar, Fugas y Publicar en verde (la
  release `latest` apunta a ese commit con sus `.zip` y `versions.json`), pero
  **Instalador falló**: la compilación de Linux de Slint necesita
  `libfontconfig-dev` (pkg-config fontconfig), que el runner no trae y este PC
  sí. Publicar instalador no corrió: la release `instalador` sigue con el
  `AddonUpdater.exe` de C# 0.1.1. Arreglo: `libfontconfig-dev` en el job y en
  `installer/Dockerfile`; el job completo (clippy, pruebas y compilación para
  Windows) pasa en Docker con Ubuntu 24.04.
- 2026-12-09, push de `2d19269`: Instalador volvió a fallar, esta vez al
  instalar paquetes: el índice de apt del runner estaba desfasado y daba 404
  en `uuid-dev` (dependencia de `libfontconfig-dev`). Arreglo: `apt-get update`
  antes de instalar, en Instalador y en Publicar instalador.
- 2026-12-09, push de `bfba995`: todo en verde, pero Publicar instalador no
  publicó: comparaba con el push anterior, que no tocaba `tools/addon-updater`,
  y el que sí lo tocaba había fallado. Se lanzó el CI a mano. Arreglo: los dos
  jobs de publicación comparan con el commit de su release (`latest` o
  `instalador`), así que una publicación fallida se repite en el siguiente push.
- 2026-12-09, CI lanzado a mano sobre `bfba995`: Publicar instalador borró la
  release `instalador` y al crearla dio HTTP 403 (probablemente porque `main`
  ya era `42ba44b`, con otro `ci.yml`, y el token del CI no puede crear una
  etiqueta en un commit cuyo workflow no coincide). El push de `42ba44b` la
  publicó solo, al no existir ya la release: CI entero en verde, release
  `instalador` con `AddonUpdater-Setup.exe` (5,2 MB) y `app.json` (0.2.0).
- 2026-12-09, prueba del usuario en el PC de juego con 0.2.0: "funciona
  perfecto" (instalación, menú Inicio, ventana, instalar addons, bloqueo con el
  juego abierto y exportar errores).
- La actualización automática quedó pendiente: solo se podía probar cuando se
  publicara una versión posterior (0.2.1 o la que toque).
- 2026-12-12: la 0.3.0 ([[Addons externos en el instalador]]) es esa versión
  posterior; su prueba en el PC de juego empieza por la actualización
  automática.
- 2026-12-28, prueba del usuario en el PC de juego: el instalador se actualizó
  correctamente a la 0.5.0. CI del commit publicado (`6cb4bf2`), en verde.

## Resultado

AddonUpdater publicado en la release `instalador` y probado en el PC de juego:
instalación, uso y actualización automática. Los cambios posteriores van en sus
propias tareas ([[Addons externos en el instalador]]).
