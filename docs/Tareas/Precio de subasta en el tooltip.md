---
Nombre: Precio de subasta en el tooltip
Estado: Hecha
Resumen: Addon AuctionTools - el tooltip de los objetos muestra su precio más bajo en la subasta y hace cuánto se vio. Los precios se actualizan solos al visitar a un subastador. Una barra en la ventana de la subasta dice si la lectura ha terminado. 0.2.0 publicada y probada en el juego.
Decisiones: 2026-12-23. El usuario pide un addon propio (no instalar los publicados) solo con el precio en el tooltip, actualizado al visitar al subastador, y con un nombre genérico de subasta porque probablemente crezca con más funciones. Tras probar la 0.1.0 no sabía si la lectura había terminado - aprueba una barra de estado con botón "Leer de nuevo", sin sonido y con el aspecto común ([[README#7. Un mismo aspecto en todo]]).
Bloqueada: []
Fecha de creación: 2026-12-23T00:00:00+01:00
Última modificación: 2026-12-23T10:33:01+01:00
---

# Precio de subasta en el tooltip

## Objetivo

Ver en el tooltip de cualquier objeto cuánto cuesta en la subasta, sin instalar
un addon de subasta completo.

## ¿Lo cubre el juego?

No se ha encontrado nada que lo cubra.

- **Código de la interfaz** (Gethe/wow-ui-source, rama `forever`, 1.60.1.71619):
  el tooltip solo añade el precio de venta al vendedor
  (`GameTooltip_OnTooltipAddMoney`); no hay ninguna línea con precio de subasta.
- **Internet**: ninguna fuente menciona una opción del juego. Lo hacen addons:
  Auctionator (funciona en Forever, con precios de tus propios escaneos),
  [Forever Price Checkin](https://www.curseforge.com/wow/addons/forever-price-checkin)
  (escanea al abrir la subasta) y
  [AuctionGoblin](https://www.curseforge.com/wow/addons/auctiongoblin) (trae los
  precios dentro del addon).

## Diseño

- `addons/AuctionTools`, independiente. `/subasta` o `/auctiontools` (`scan`,
  `auto`, `status`) y menú en el botón de addons.
- **Lectura**: al abrir la subasta, si la última actualización completa tiene más
  de 15 minutos, hace una búsqueda vacía con `C_AuctionHouse.SendBrowseQuery` (la
  misma función que usa la ventana del juego) y pide páginas hasta el final. Cada
  resultado trae el precio mínimo del objeto. Espera al límite de peticiones del
  juego.
- **Por qué no `ReplicateItems`** (volcado completo): su límite es de una vez cada
  15 minutos, devuelve cada subasta por separado y no se sabe si funciona en
  Forever.
- **Si el jugador busca algo durante la actualización**, esta se detiene y le cede
  el paso. Los precios de sus propias búsquedas también se guardan.
- **Efecto visible**: mientras se actualiza, la lista de la subasta enseña todos
  los objetos, y si hay favoritos su lista inicial queda sustituida. No se tocan
  los marcos de Blizzard para ocultarlo.
- **Mercados**: se guardan por reino y facción, y aparte la subasta neutral (sale
  como "Subasta neutral"). El subastador es neutral si no es de ninguna facción.
- **Sufijos aleatorios** ("del oso"): precio propio si se conoce; si no, "desde"
  el de la variante más barata.
- **Tooltip**: precio por unidad y antigüedad. Sin precio conocido, sin línea.
- **0.2.0, barra de estado** sobre la ventana de la subasta: leyendo (con el
  número de objetos), al día, incompleta (con el motivo y "Leer de nuevo"),
  antigua o sin leer. El juego no da el total: el avance se estima con la última
  lectura completa. Leer de nuevo empieza de cero, porque otra búsqueda sustituye
  a la del addon, y no lo hace solo para no borrar los resultados del jugador. El
  chat solo avisa si se cierra la subasta a medias. Cuelga de
  `AuctionHouseFrame` sin modificarlo.
- SavedVariables `AuctionToolsDB`: solo precio y fecha por objeto; se borra lo no
  visto en 30 días. Sin datos de vendedores.

## Criterios de finalización

- Al visitar a un subastador se actualizan los precios y el tooltip los enseña en
  bolsas, enlaces del chat y en la propia subasta, sin errores de Lua.
- Una búsqueda del jugador durante la actualización funciona con normalidad.
- CI en verde y lista de comprobación de [[normas]] repasada.

## Verificación

- `luac5.1 -p addons/*/*.lua`: OK (2026-12-23).
- Simulación local con API falsa (fuera del repo): varias páginas, sufijos,
  subida de precio, interrupción por búsqueda, cierre a medias, falta de
  respuesta, mercado neutral, intervalo, limpieza y menú: OK (2026-12-23).
- Lista de comprobación de [[normas]] repasada: solo API del juego; solo lee (no
  compra, puja, publica ni cancela); no evalúa valores secretos; sin mensajes a
  otros jugadores; el temporizador solo existe durante la actualización.
- 0.1.0: CI del commit `1a14494` en verde; `latest` apunta a ese commit y
  `versions.json` da AuctionTools 0.1.0 (2026-12-23).
- Prueba en el juego del usuario (2026-12-23, en curso): los objetos que salían sin
  precio era porque la lectura no había terminado.
- 0.2.0: `luac5.1` OK, simulación local de todos los estados de la barra y lista de
  [[normas]] repasada (solo interfaz propia; un temporizador de 20 s con la subasta
  abierta) (2026-12-23).
- 0.2.0: CI del commit `0980fb7`: Verificar, Fugas y Publicar en verde; `latest`
  apunta a ese commit y `versions.json` da AuctionTools 0.2.0 (2026-12-23).
- 0.2.0: prueba en el juego del usuario (2026-12-23): "va bien"; da la tarea por
  completada. No detalló qué casos probó.
- Sin confirmar (si falla algo de esto, se reabre la tarea): que la
  búsqueda vacía devuelve toda la subasta, cuánto tarda, qué da `GetRealmName`,
  que el subastador neutral se detecta y que el sufijo del enlace coincide con el
  de la subasta.

## Resultado

AuctionTools 0.2.0: el tooltip de los objetos muestra su precio más bajo en la
subasta y hace cuánto se vio. Los precios se leen al abrir la subasta y una barra
en su ventana, con el aspecto común, dice si la lectura ha terminado.
