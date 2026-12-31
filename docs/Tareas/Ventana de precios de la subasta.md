---
Nombre: Ventana de precios de la subasta
Estado: En curso
Resumen: Ventana de AuctionTools (0.3.0) para buscar por nombre, desde cualquier sitio, los precios ya leídos en la subasta. Tecla asignable y aspecto común. Escrita y probada en simulación local; falta publicarla y probarla en el juego.
Decisiones: 2026-12-31. El usuario pide consultar precios desde cualquier sitio, solo con lecturas ya hechas, con tecla asignable como la de RosterReport y el aspecto común. Aprueba ampliar AuctionTools con el diseño propuesto. Queda para otra versión, si interesa, una casilla de cantidad.
Bloqueada: []
Fecha de creación: 2026-12-31T09:50:48+01:00
Última modificación: 2026-12-31T09:50:48+01:00
---

# Ventana de precios de la subasta

## Objetivo

Saber cuánto cuesta un objeto en la subasta sin estar en ella ni tener el objeto a
mano, con los precios que ya guarda [[Precio de subasta en el tooltip|AuctionTools]].

## ¿Lo cubre el juego?

No se ha encontrado nada nativo (búsqueda del 2026-12-31 y la de
[[Precio de subasta en el tooltip]]). Lo hacen addons, también con lecturas propias:
[Forever Price Checkin](https://www.curseforge.com/wow/addons/forever-price-checkin)
(comandos de chat) y
[Auctionator MobileCart](https://www.curseforge.com/wow/addons/auctionator-mobilecart).
Se amplía AuctionTools, que ya tiene los datos.

## Diseño

- **Ventana** (`Window.lua`): buscador por nombre (varias palabras, sin distinguir
  mayúsculas ni acentos), selector de facción o neutral, y por objeto el icono, el
  nombre, el precio por unidad y la antigüedad. Atenuado si tiene más de 3 días.
  Como mucho 100 filas. Al pie, la última lectura completa y cuántos objetos hay.
- **También busca** con Mayús+clic en un objeto (con el cursor en el buscador) o
  soltándolo encima. En un montón, Mayús+clic abre además la ventana de dividir del
  juego: no se cierra desde el addon para no contaminar (*taint*) los botones de las
  bolsas.
- **Abrir y cerrar**: tecla asignable (`Bindings.xml`, sin tecla de fábrica),
  `/subasta window`, el menú de addons y Esc. Al abrir, el cursor va al buscador,
  salvo en combate, para no quitarle las teclas al jugador.
- **Nombres** (`Names.lua`): los resultados de la subasta solo traen el número del
  objeto. El nombre y la calidad se piden al juego (`C_Item.RequestLoadItemDataByID`),
  como mucho 50 por segundo, nunca en combate, y se guardan. Si cambia el idioma del
  cliente se vuelven a pedir; los de objetos sin precio se borran.
- **Sufijos aleatorios** («del oso»): una sola fila, «desde» el más barato.
- La ventana no pide nada a la subasta. `AuctionToolsDB` sigue en formato 1, con
  campos nuevos (`names`, `quality`, `locale`, `window`).

## Criterios de finalización

- Pasos de la guía de prueba correctos en el juego y sin errores de Lua.
- CI en verde y lista de comprobación de [[normas]] repasada.

## Guía de prueba en el juego

1. Con el juego cerrado, actualiza AuctionTools a la 0.3.0 con el instalador. El
   juego tiene que arrancar de cero: `/reload` no carga ficheros nuevos.
2. Menú del juego → Opciones → Atajos de teclado, busca «AuctionTools» y ponle una
   tecla a «Consultar precios de la subasta».
3. Lejos de la subasta, pulsa la tecla. Abajo a la derecha sale «Cargando nombres:
   faltan…» y el número baja. Anota cuánto tarda en desaparecer.
4. Escribe `lino`: salen los objetos con su precio y antigüedad. Compara uno con su
   tooltip: el precio debe ser el mismo.
5. Arrastra un objeto de la bolsa al buscador: busca ese objeto, que vuelve a la bolsa.
   Prueba también Mayús+clic en un objeto suelto.
6. Pulsa «Neutral» y vuelve a tu facción.
7. Mueve la ventana por el título, ciérrala con Esc, escribe `/reload` y ábrela: sigue
   en su sitio y ya no carga nombres. La tecla también la cierra si el cursor no está
   en el buscador (Intro lo suelta).
8. Pégale a un muñeco y ábrela **en combate**: se abre y puedes seguir moviéndote.
9. Abre la subasta y deja que lea: la barra de estado funciona como antes.

## Verificación

- 2026-12-31, PC de desarrollo: `luac5.1 -p addons/*/*.lua` OK. Simulación con API
  falsa (fuera del repo), partiendo de datos de la 0.2.0: carga de nombres (y pausa en
  combate), búsqueda, límite de filas, sufijos, arrastrar, Mayús+clic, mercado neutral,
  apertura en combate y limpieza de nombres: OK.
- API comprobada en el código de la interfaz (Gethe/wow-ui-source, rama `forever`).
- Lista de comprobación de [[normas]] repasada: solo muestra datos ya guardados; no
  compra, puja ni publica; no toca secretos; sin mensajes; temporizadores solo con la
  ventana abierta o mientras faltan nombres.
- Pendiente: CI, publicación y prueba en el juego (cuánto tardan los nombres y si
  llegan todos).

## Resultado

<Se rellena al completar.>
