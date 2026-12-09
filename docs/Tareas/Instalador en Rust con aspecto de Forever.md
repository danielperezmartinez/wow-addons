---
Nombre: Instalador en Rust con aspecto de Forever
Estado: Planificando
Resumen: Rehacer el instalador (tools/AddonUpdater) en Rust con interfaz Slint y un aspecto que recuerde a WoW Forever, con el tema separado del resto para poder cambiarlo fácilmente, y distribuirlo con un instalador NSIS de verdad (menú Inicio, icono, desinstalador). Sustituye a la versión C# WinForms.
Decisiones: 2026-12-09. El usuario aprueba Rust + Slint e instalador NSIS. Pide aspecto que recuerde a WoW Forever y que el aspecto se pueda cambiar fácilmente si Blizzard cambia el suyo.
Bloqueada: []
Fecha de creación: 2026-12-09T12:27:00+01:00
Última modificación: 2026-12-09T12:27:00+01:00
---

# Instalador en Rust con aspecto de Forever

## Objetivo

La versión C# ([[Instalador y actualizador de addons]]) funciona, pero:

- Es un `.exe` suelto, con el icono por defecto de Windows: no se instala, no
  sale en el menú Inicio ni en "Aplicaciones instaladas" y no se puede anclar
  con comodidad.
- Su aspecto es el de WinForms por defecto.

Se rehace con las mismas funciones (comprobar, instalar/actualizar por addon y
todo, exportar errores, ruta del juego configurable) y las mismas
restricciones de [[normas]] y de seguridad que la tarea original.

## Diseño

### Tecnología

- **Rust + Slint** para la interfaz. Revisa el descarte de Rust de la tarea
  original ("interfaz de Windows pobre o compilación cruzada"): Slint permite
  una interfaz propia y cuidada, y el target `x86_64-pc-windows-gnu` compila
  desde Linux. `.exe` de pocos MB, sin .NET.
- Licencia de Slint: GPLv3 o su licencia gratuita con atribución; ambas
  encajan con un repo público. Se elige al empezar.
- **Instalador NSIS** (`makensis`, funciona en Linux y en el CI de Ubuntu):
  instalación por usuario en `%LOCALAPPDATA%\Programs`, sin administrador,
  acceso en el menú Inicio (y opcional en el Escritorio), icono propio y entrada
  con desinstalador en "Aplicaciones instaladas". Sin firma de código:
  SmartScreen seguirá avisando la primera vez.
- La lógica (`LuaReader`, `versions.json`, `.toc`, instalación con copia de
  seguridad, exportación de errores) se porta con sus 77 comprobaciones como
  `cargo test`.

### Aspecto: tema separado y fácil de cambiar

- Objetivo visual: que **recuerde** a WoW Forever (paleta, tipografía,
  marcos, botones), a partir de capturas del usuario. Se aprueba con una maqueta
  antes de construirlo.
- **Nada de recursos del juego ni de Blizzard** (texturas, iconos, logos,
  fuentes con licencia como Friz Quadrata): el repo es público. Texturas e icono
  propios y fuentes con licencia libre (OFL).
- Estructura:
  - `ui/theme.slint`: un `global Theme` con todos los *tokens* (colores,
    tipografías, tamaños de letra, espaciados, radios, bordes, sombras y rutas
    de imágenes). Es **lo único que se toca para cambiar el aspecto**.
  - `ui/assets/`: texturas, icono y fuentes que el tema referencia.
  - `ui/components/`: piezas (botón, panel, fila de addon, barra de estado) que
    solo usan valores de `Theme`, nunca colores ni medidas sueltos.
  - `ui/main.slint`: la ventana, compuesta con esas piezas.
- Una comprobación (test o paso del CI) falla si aparece un color literal fuera
  de `theme.slint`, para que la separación no se degrade.

## Preguntas abiertas

- ¿Actualización de la propia app desde la release `instalador`, ya o después?
- ¿La lleva esta sesión o una sesión propia?
- Capturas de WoW Forever de referencia para la paleta y los marcos.

## Criterios de finalización

- El usuario instala la app con el instalador, la abre desde el menú Inicio,
  actualiza un addon y exporta un registro de errores en el PC de juego.
- Cambiar el tema solo exige tocar `ui/theme.slint` y `ui/assets/`.
- CI en verde y comprobaciones de seguridad de la bóveda en verde.

## Verificación

## Resultado
