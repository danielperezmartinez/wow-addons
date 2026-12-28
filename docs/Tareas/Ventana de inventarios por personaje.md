---
Nombre: Ventana de inventarios por personaje
Estado: Hecha
Resumen: Ventana de RosterReport (0.7.0) para ver desde cualquier personaje lo que tienen los demás en bolsas, banco y correo - una pestaña lateral por personaje (se reordenan arrastrando), buscador en todos, quién más tiene cada objeto y tecla asignable en el menú de atajos del juego. Escrita y probada en simulación local; publicada y probada en el juego. 0.8.1 añade el botón «Copiar reporte», que abre la ventana de exportar; publicada y probada en el juego.
Decisiones: 2026-12-23 - el usuario pide ver los objetos de sus personajes desde otros. Se amplía RosterReport en vez de crear otro addon, porque ya guarda esos datos y los addons no dependen unos de otros. El usuario quiere una ventana con una pestaña por personaje, tecla asignable y el aspecto común; ve una preview con dos variantes y elige la B (pestañas a un lado), con buscador. Pide poder reordenar las pestañas. 2026-12-28 - pide un botón en la ventana que abra la de copiar el reporte.
Bloqueada: []
Fecha de creación: 2026-12-23T23:30:54+01:00
Última modificación: 2026-12-28T11:57:01+01:00
---

# Ventana de inventarios por personaje

## Objetivo

Consultar dentro del juego, con cualquier personaje, qué tienen los demás en las
bolsas, el banco y el correo. Usa los datos que ya apunta RosterReport
([[Inventario de los personajes]]).

## ¿Lo cubre el juego?

**No, según lo encontrado; sí con addons publicados** (Syndicator con Baganator,
BagSync, AltBank; búsqueda del 2026-12-23 y la del 2026-12-09 en
[[Inventario de los personajes]]). El usuario prefiere ampliar el suyo.

## Diseño

- `Window.lua` (ventana), `Theme.lua` y `media/` (copia del aspecto común) y
  `Bindings.xml` (la tecla).
- **Pestañas** a un lado: nombre en color de clase, clase y nivel. Se arrastran para
  cambiar el orden. Los personajes sin colocar van al final, por nivel.
- **Contenido**: secciones Bolsas, Banco y Correo con la fecha en que se vieron; cada
  objeto sale una vez con su cantidad total (no por huecos, porque así se guarda). Si
  el banco o el buzón no se han leído nunca, dice cómo leerlos.
- **Al pasar el ratón**: el tooltip del juego más qué personajes tienen el objeto,
  dónde y el total. Solo en los objetos de esta ventana, no en los demás tooltips.
- **Buscador** en todos los personajes, sin distinguir mayúsculas ni acentos: resalta
  lo que coincide y cuenta en cada pestaña cuántos objetos distintos coinciden.
- **Abrir y cerrar**: tecla asignable (sin tecla puesta de fábrica, para no pisar
  ninguna), `/roster window`, el menú de addons del minimapa y Esc para cerrar.
- **Copiar reporte** (0.8.1): botón a la izquierda de la barra del título. Abre la
  ventana de exportar, la misma de `/roster export`, con el texto ya seleccionado. Si
  ya estaba abierta, actualiza el texto y lo vuelve a seleccionar.
- **Ajustes** (orden de pestañas y posición) en un SavedVariables aparte,
  `RosterReportUI`. El formato de `RosterReportDB` sigue en v4 y la exportación a la
  wiki no cambia: `RosterReportUI` no son datos para usar fuera del juego y no
  sale en la ventana de exportar.
- Solo lectura; `OnUpdate` únicamente mientras se arrastra una pestaña (20 veces por
  segundo).

## Criterios de finalización

- Pasos de la guía de prueba correctos en el juego y sin errores de Lua.
- CI en verde y lista de comprobación de [[normas]] repasada.

## Guía de prueba en el juego

1. Con el juego cerrado, actualiza RosterReport a la 0.7.0 con el instalador. El
   juego tiene que arrancar de cero: `/reload` no carga ficheros nuevos.
2. Abre el menú del juego → Opciones → Atajos de teclado, busca «RosterReport» (en
   la parte de addons) y ponle una tecla a «Inventario de tus personajes».
3. Pulsa la tecla: se abre la ventana. Púlsala otra vez: se cierra. Ábrela y
   ciérrala también con Esc.
4. Haz clic en cada pestaña: deben salir los objetos con sus iconos y la fecha.
5. Pasa el ratón por un objeto: debajo de su descripción salen los personajes que lo
   tienen y el total.
6. Escribe `lino` en el buscador: se resaltan los objetos que coinciden.
7. Arrastra una pestaña a otro sitio, mueve la ventana por el título y escribe
   `/reload`: el orden y la posición se conservan.
8. Abre la ventana en combate.
9. (0.8.1) Pulsa «Copiar reporte», arriba a la izquierda: se abre delante la ventana de
   exportar con el texto seleccionado. Pulsa Ctrl+C y pégalo en un Bloc de notas. Esc
   cierra la de exportar.

## Verificación

- 2026-12-23, PC de desarrollo: `luac5.1 -p addons/*/*.lua` en verde. Simulación con
  API falsa (fuera del repo) sobre una copia de los datos reales, seis personajes:
  abrir y cerrar, cambiar de pestaña, número de objetos, tooltip con total, arrastrar
  (también más allá de los extremos y cerrando la ventana a mitad), búsqueda con
  acentos y símbolos, y olvidar el personaje que se está viendo. La ventana dibujada
  desde la simulación coincide con la preview.
- Lista de comprobación de [[normas]] repasada: solo muestra datos ya guardados de
  los personajes propios; no toca secretos; no mueve objetos ni actúa; sin mensajes.
- CI de `a5b7f66`: Verificar, Fugas y Publicar en verde; `latest` apunta a ese commit y
  `versions.json` da RosterReport 0.7.0 (2026-12-23).
- 2026-12-23, prueba del usuario en el juego con la 0.7.0: «funciona perfecto» (sin detalle
  paso a paso ni errores señalados).
- El instalador tardó unos minutos en ofrecer la 0.7.0: justo después de publicar, la
  dirección de descarga de GitHub aún servía el `versions.json` anterior (0.6.1)
  aunque la release ya tenía el nuevo. Se resolvió solo.
- 0.8.1 (2026-12-28, PC de desarrollo): `luac5.1 -p addons/*/*.lua` en verde y simulación
  con API falsa y datos inventados: el botón abre la ventana de exportar con el JSON
  seleccionado, también al pulsarlo otra vez. Lista de [[normas]] repasada: solo interfaz
  propia y datos ya guardados.
- CI de `12cbb5c`: Verificar, Fugas y Publicar en verde; `latest` apunta a ese commit y
  `versions.json` da RosterReport 0.8.1 (2026-12-28).
- 2026-12-28, prueba del usuario en el juego con la 0.8.1: «funciona bien» (sin detalle
  paso a paso).

## Resultado

RosterReport 0.7.0 publicado, con la ventana de inventarios: pestañas reordenables,
buscador, quién más tiene cada objeto y tecla asignable. La 0.8.1 añade el botón
«Copiar reporte».
