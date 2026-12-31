# wow-addons

Addons propios para **WoW Forever** (cliente moderno, API de Midnight con *secret values*).
Solo API del juego: nada de lectores de memoria ni automatización de entradas.

## Estructura

```
addons/<Addon>/      un addon por carpeta (.toc + .lua), se enlaza tal cual en Interface/AddOns
scripts/link.sh      crea/quita/comprueba los symlinks en Interface/AddOns
scripts/pull-sv.sh   copia los SavedVariables de un addon a results/ para analizarlos
tools/addon-updater/ instalador para Windows (Rust + Slint): instala y actualiza los addons y exporta sus errores
docs/                bóveda de Obsidian: reglas, tareas, seguridad, notas de la API (empieza en docs/README.md)
.githooks/           hooks de gitleaks (activar una vez por clon: git config core.hooksPath .githooks)
```

Normas obligatorias (anti-baneo): [docs/normas.md](docs/normas.md).

Addons:

- `RaidStyleFrames` — aspecto de marco de banda para los marcos de jugador, mascota, objetivo y objetivo del objetivo. Solo visual. `/rsf`.
- `RosterReport` — anota lo que cada personaje lleva en bolsas, banco, correo y equipo, y sus profesiones y recetas, para verlo desde cualquier otro (ventana con una pestaña por personaje, con tecla asignable) y para usarlo fuera del juego. También muestra un reparto de materiales pegado como texto, con lo ya enviado. Solo lectura. `/roster`.
- `BuffTools` — segunda caja de bufos ordenada por categorías, con una franja propia para los que elijas e iconos apagados opcionales para los que faltan. Puede ocultar la del juego. Solo muestra. `/bufos`.
- `AuctionTools` — precio de la subasta en el tooltip de los objetos; se actualiza al visitar a un subastador. También una ventana, con tecla asignable, para buscar desde cualquier sitio los precios ya leídos. Solo lectura. `/subasta`.

## Enlazar con el juego

El juego está en otro PC con **Windows** sin herramientas de desarrollo; aquí (Linux) se escribe y se
comprueba la sintaxis.

**Instalar en el PC de juego (solo navegador):** cada push a `main` que toque `addons/` ejecuta
`.github/workflows/ci.yml`, que, si pasan la sintaxis (`Verificar`) y la revisión de fugas (`Fugas`), publica un
`.zip` por addon en la release
[`latest`](https://github.com/danielperezmartinez/wow-addons/releases/latest). Descárgalo y descomprímelo en
`World of Warcraft\<carpeta>\Interface\AddOns`. También se puede lanzar a mano desde la pestaña Actions.

**Instalador (Windows):** `AddonUpdater-Setup.exe` de la release
[`instalador`](https://github.com/danielperezmartinez/wow-addons/releases/tag/instalador). Se instala solo para tu
usuario (sin administrador), con acceso en el menú Inicio y desinstalador en "Aplicaciones instaladas", y después se
actualiza solo. Eliges la carpeta `World of Warcraft\_forever_`, y tiene "Actualizar" por addon, "Actualizar todo"
y "Exportar errores" (un `.txt` en el Escritorio). Con el juego abierto no toca `Interface\AddOns`. El aspecto
está en `tools/addon-updater/ui/theme.slint` (y `ui/assets/`). En Linux:
`cd tools/addon-updater && cargo test` y `cargo run --example preview` (la ventana con datos de ejemplo); el `.exe`
y su instalación los genera `installer/build-windows.sh` (en el CI, o en local con `installer/Dockerfile`).

**Windows con clon del repo** (opcional; junctions, no hace falta administrador):

1. Opcional: crea `.wow-addons-path` en la raíz del clon con la ruta de `Interface\AddOns`, una por línea.
   Sin él se usan `C:\Program Files (x86)\World of Warcraft\_retail_` y `\_forever_` si existen.
2. `powershell -ExecutionPolicy Bypass -File scripts\link.ps1` (enlaza todos); `... link.ps1 status`;
   `... link.ps1 unlink <Addon>`. Resultados: `scripts\pull-sv.ps1 <Addon>`.

**Linux/Wine** (si algún día se juega aquí): igual con `scripts/link.sh` y `scripts/pull-sv.sh` (symlinks;
Wine los sigue). `.wow-addons-path` es obligatorio. Ejecútalos desde el checkout principal.

## .toc

- Interface de Forever: `16001`. Midnight (retail): `120105` (12.1.5). Un mismo `.toc` puede listar varios: `## Interface: 16001, 120105`.
- Sufijos: `_Forever.toc` (alias de `_Camelot.toc`) solo Forever; `_Standard.toc` solo Midnight; `_Mainline.toc` ambos.
  Ver [docs/notas-api-midnight.md](docs/notas-api-midnight.md).

## Editor

VS Code con las extensiones recomendadas (`.vscode/extensions.json`): **WoW API** de Ketho (`ketho.wow-api`, trae
las anotaciones de la API) y Lua de LuaLS. `.luarc.json` fija Lua 5.1 y los globales propios.
Comprobación rápida de sintaxis sin juego: `luac5.1 -p addons/*/*.lua`.
