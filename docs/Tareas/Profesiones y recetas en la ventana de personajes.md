---
Nombre: Profesiones y recetas en la ventana de personajes
Estado: Hecha
Resumen: RosterReport 0.8.0 (formato v5) apunta las recetas que sabe cada personaje, con sus materiales, y la ventana de personajes gana una vista Profesiones - nivel de cada profesión, sus recetas y, al pasar el ratón, cuántos materiales hay entre todos los personajes. Publicada y probada en el juego.
Decisiones: 2026-12-24 - el usuario pide ver las profesiones y las recetas en la ventana. Son las que cada personaje ya sabe hacer. Las que faltan por aprender y dónde conseguirlas quedan fuera (necesitan una base de datos y ya lo hace Profession Tooltip). El usuario aprueba el diseño y que se programe sin preview.
Bloqueada: []
Fecha de creación: 2026-12-24T11:24:42+01:00
Última modificación: 2026-12-28T11:57:01+01:00
---

# Profesiones y recetas en la ventana de personajes

## Objetivo

Ver desde cualquier personaje qué profesiones y recetas tienen los demás, y si entre
todos hay materiales para hacerlas. Amplía [[Ventana de inventarios por personaje]].

## ¿Lo cubre el juego?

No se ha encontrado nada nativo. Hay addons publicados para Forever que leen las
recetas (búsqueda del 2026-12-24): Profession Tooltip (lansman/profession-tooltip) y
wow-forever-buddy. Sirven de **referencia técnica**, no de dependencia: los dos usan
`C_TradeSkillUI` con la ventana de la profesión abierta.

## Diseño

- **Lectura**: con `TRADE_SKILL_SHOW`, `TRADE_SKILL_LIST_UPDATE` y
  `TRADE_SKILL_DATA_SOURCE_CHANGED`, fuera de combate y solo en la ventana propia (ni
  enlazada, ni de hermandad, ni de PNJ): `GetBaseProfessionInfo`, `GetAllRecipeIDs`,
  `GetRecipeInfo` (`learned`) y `GetRecipeSchematic` (objeto que hace y materiales
  básicos). Los materiales de cada receta se leen una vez por sesión.
- **Formato v5** (`RosterReportDB`):
  ```lua
  chars[...].professions = { { name, rank, max, id = <línea de habilidad> } }
  chars[...].recipes = { [línea] = { name, seen = <epoch>, known = { recipeID, ... },
                                     unlisted = <true, si no casa con sus profesiones> } }
  recipes = { [recipeID] = { name, item = <ID, si hace un objeto>, makes = <si no es 1>,
                             icon = <si no hace objeto>, reagents = { { id, count }, ... } } }
  ```
  `items` incluye ahora también los objetos que hacen o piden las recetas, aunque
  nadie los tenga. `known` y `reagents` salen siempre como listas en el JSON. La
  ventana de exportar y `scripts/rosterreport-json.lua` siguen dando lo mismo.
- Si el personaje olvida una profesión, se borran sus recetas; una lista de
  profesiones vacía no borra nada (puede no estar lista).
- **Ventana**: botones Inventario y Profesiones (se recuerda la última vista). Cada
  profesión, con su barra de nivel, número de recetas y fecha; un clic la pliega. Sin
  leer, dice cómo leerla. Las recetas van por nombre, en dos columnas.
- **Al pasar el ratón** por una receta: descripción del objeto, materiales con el total
  entre todos y quién los tiene (bolsas, banco y correo), cuántas veces se puede hacer
  y quién tiene ya el objeto.
- **Buscador**: en esta vista busca recetas y cuenta en cada pestaña las que coinciden.

## Criterios de finalización

- Guía de prueba correcta en el juego, sin errores de Lua.
- CI en verde y lista de comprobación de [[normas]] repasada.
- La sesión de la wiki sabe que el formato pasa a v5.

## Guía de prueba en el juego

1. Con el juego cerrado, actualiza RosterReport a la 0.8.0 con el instalador.
2. Abre la ventana con tu tecla y pulsa **Profesiones**: salen los niveles de todos.
3. Abre la ventana de una profesión del personaje (por ejemplo, Costura), espera un
   segundo y ciérrala: sus recetas aparecen en la ventana de personajes.
4. Pasa el ratón por una receta: salen los materiales y cuántos hay entre todos.
   Prueba también una de Encantamiento.
5. Escribe parte del nombre de una receta en el buscador.
6. Repite el paso 3 con cada profesión y cada personaje.
7. Si algo falla, con la ventana de la profesión abierta escribe `/roster debug` y
   apunta la línea `recipe API`.

## Verificación

- 2026-12-24, PC de desarrollo: `luac5.1 -p addons/*/*.lua scripts/*.lua` en verde.
  Simulación con API falsa (fuera del repo) sobre una copia de los datos reales v4,
  desde la carga del addon: ventana enlazada y combate no apuntan nada; al salir de
  combate sí; receta sin aprender descartada; materiales leídos una sola vez; ventana
  cerrada no borra; material aún sin nombre que se carga después; plegar, buscar,
  olvidar personaje y olvidar profesión. El JSON de la ventana de exportar es idéntico
  al del conversor.
- Lista de comprobación de [[normas]] repasada: solo lectura con la API del juego, nada
  en combate, ningún secreto guardado, no fabrica nada, sin mensajes.
- CI de `e49f42b`: Verificar, Fugas y Publicar en verde (2026-12-24).
- 2026-12-28, prueba del usuario en el juego: «funciona perfecto» (sin detalle paso a
  paso ni la salida de `/roster debug`).
- Aviso a la sesión de la wiki de que el formato pasa a v5: sin confirmar; el usuario da
  la tarea por hecha.

## Resultado

RosterReport 0.8.0 publicado: vista Profesiones con el nivel, las recetas de cada
personaje y los materiales que hay entre todos. Formato v5.
