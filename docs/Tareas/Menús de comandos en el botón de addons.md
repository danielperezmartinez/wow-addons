---
Nombre: Menús de comandos en el botón de addons
Estado: Hecha
Resumen: La entrada de cada addon en el menú de addons del minimapa abre un menú propio, con título, secciones y separadores, que ejecuta los mismos comandos que /rsf y /roster, para no tener que recordarlos. RaidStyleFrames 0.7.0 y RosterReport 0.3.0; en RaidStyleFrames 0.7.1 "Ver errores" abre una ventana para copiar el registro.
Decisiones: 2026-12-09, idea del usuario. Un menú por addon (sin código compartido entre addons). Textos de los menús en español. RosterReport pasa de abrir la ventana de exportar a abrir su menú, con "Olvidar personaje" y confirmación. Diseño aprobado por el usuario. 2026-12-09: a petición del usuario, /rsf errors abre una ventana copiable con el registro completo, como la de exportar de RosterReport.
Bloqueada: []
Fecha de creación: 2026-12-09T00:00:00+01:00
Última modificación: 2026-12-28T17:31:12+01:00
---

# Menús de comandos en el botón de addons

## Objetivo

El usuario no recuerda los comandos de chat de los addons. Cada addon ofrece sus
comandos como opciones de un menú, organizado por addon y por sección.

## ¿Lo cubre el juego?

En parte. El menú de addons del minimapa (`## AddonCompartmentFunc` en el
`.toc`) existe en Forever y funciona (RosterReport 0.2.0), pero es una lista
plana: una fila por addon, sin cabeceras ni separadores ni varias filas por
addon. Lo que se hace al pulsar la fila lo decide el addon, y el sistema de
menús del juego (`MenuUtil`) admite títulos, separadores y submenús.
Comprobado por el usuario en Forever el 2026-12-09:
`/dump MenuUtil ~= nil, MenuUtil and MenuUtil.CreateContextMenu ~= nil` →
`true, true`.

## Diseño

- Al pulsar la fila del addon se abre, en el siguiente fotograma (para no
  cerrarse junto con el menú de addons), un menú contextual con
  `MenuUtil.CreateContextMenu`: título con el nombre del addon, títulos de
  sección, separadores y submenús.
- Cada opción llama al mismo manejador que su comando de chat; los comandos
  siguen funcionando igual. Ayuda emergente por opción: qué hace y su comando.
- Si `MenuUtil` faltara, el clic ejecuta la acción de siempre (estado en
  RaidStyleFrames, ventana de exportar en RosterReport).
- RaidStyleFrames: Diagnóstico (estado de los marcos, listar piezas ▸ jugador,
  mascota, objetivo, objetivo del objetivo) · Errores (ver, borrar, provocar
  error de prueba). Desde la 0.7.1, "Ver errores" (`/rsf errors`) abre una
  ventana con el registro completo (versión, mensajes, veces, fechas, si fue en
  combate y la pila), seleccionado para copiar con Ctrl+C; en el chat solo queda
  una línea con el número de errores. La ventana es de solo lectura y se cierra
  con Esc. Nuevas entradas en el `.toc`: `IconTexture` y
  `AddonCompartmentFunc*`.
- RosterReport: Datos (ventana de exportar, estado de los personajes, olvidar
  personaje ▸ lista de los demás personajes, con confirmación) · Diagnóstico
  (información técnica).

## Criterios de finalización

- Los dos menús se abren desde el menú de addons, con sus secciones, y cada
  opción hace lo mismo que su comando, también en combate y sin errores.
- CI en verde y lista de comprobación de [[normas]] repasada.

## Verificación

- `luac5.1 -p addons/*/*.lua`: OK (2026-12-09).
- Simulación local con un `MenuUtil` falso (fuera del repo): los dos menús se
  construyen con sus títulos, separadores y submenús; cada opción ejecuta su
  comando; "Olvidar personaje" no lista el personaje actual, pide confirmación y
  solo entonces ejecuta `forget`; sin otros personajes sale una opción
  desactivada; sin datos cargados, el clic en RosterReport no hace nada.
- Lista de comprobación de [[normas]]: repasada (2026-12-09). Solo interfaz
  propia; las opciones ejecutan los mismos comandos de siempre.
- CI del commit `6e1706d`: todo en verde; `latest` apunta a ese commit y
  `versions.json` da RaidStyleFrames 0.7.0 y RosterReport 0.3.0 (2026-12-09).
- Prueba en el juego del usuario (2026-12-09): los dos menús funcionan bien.
- 0.7.1 (ventana de errores): `luac5.1` OK y simulación local con API falsa: la
  ventana muestra el registro, el más reciente primero (2026-12-09). Lista de
  comprobación de [[normas]] repasada: solo interfaz propia, solo texto ya
  guardado.
- CI del commit `486f10f`: Verificar, Fugas y Publicar en verde; `latest` apunta
  a ese commit y `versions.json` da RaidStyleFrames 0.7.1 (2026-12-09).
- Prueba en el juego del usuario (2026-12-09, fuera de combate): la ventana se
  abre con el registro y el texto copiado llega entero (versión, build, error de
  prueba con su pila). Quedó pendiente repetirlo tras un combate.
- 2026-12-28: el usuario confirma que los menús le salen en el juego con los
  comandos de los addons y, preguntado por la prueba tras un combate, da la tarea
  por cerrada.

## Resultado

Menús publicados en RaidStyleFrames 0.7.0 y RosterReport 0.3.0, y la ventana para
copiar los errores en RaidStyleFrames 0.7.1. En uso en el juego.
