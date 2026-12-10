---
Nombre: Inventario de los personajes
Estado: En curso
Resumen: Addon RosterReport. Apunta por personaje (nombre completo, clase, nivel, oro, profesiones, monedas, reputaciones y misiones) lo que lleva en bolsas, banco, correo y equipo, con ID, nombre esES y cantidad, para que la wiki personal del usuario ayude a repartir materiales entre personajes. SavedVariables y una ventana de exportar con lo mismo en JSON (0.5.0; antes, una tabla TSV), igual al que da el conversor de scripts/ a partir del archivo. 0.4.0 (formato v3, monedas y reputaciones) probada en el juego con un personaje; 0.5.0 pendiente de la prueba. 0.6.0 (formato v4): misiones del registro con el progreso de sus objetivos y los ID de las completadas; publicada y probada en el juego con un personaje (24 misiones de 24 y 274 completadas). 0.6.1 quita el aviso de cabeceras plegadas en las misiones (no esconden nada).
Decisiones: 2026-12-09. El juego no lo cubre; hay addons publicados (Alts Forever y otros), pero el usuario quiere uno propio, mínimo y con formato bajo nuestro control. Extras aprobados: oro, profesiones con nivel y equipo puesto. Formato validado por la sesión de la wiki (usa el SavedVariables mediante scripts/rosterreport-json.lua; v sube con cada cambio de formato). Publicación por push directo a main con OK por push, sin PR. Antes de publicar, el usuario cambió el nombre provisional (demasiado parecido al de otro addon) por RosterReport, con comandos /roster y /rosterreport. 2026-12-09: a petición de la sesión de la wiki, 0.4.0 añade monedas (sobre todo Favor de mercader, 3402) y todas las reputaciones (formato v3); solo se leen las filas que el juego lista, sin desplegar ni plegar las cabeceras del jugador. 2026-12-09, norma del proyecto recordada por el usuario: la ventana muestra lo mismo que el archivo, para no tener que buscarlo; 0.5.0 cambia la tabla TSV por el JSON completo. 2026-12-10, petición del usuario: 0.6.0 (formato v4) apunta las misiones del registro con el progreso de cada objetivo y las completadas solo como ID (la wiki traduce los ID a nombres por su cuenta).
Bloqueada: []
Fecha de creación: 2026-12-09T00:00:00+01:00
Última modificación: 2026-12-10T13:30:00+01:00
---

# Inventario de los personajes

## Objetivo

El usuario reparte materiales entre sus personajes (cada uno con sus profesiones)
y quiere que su wiki personal sepa qué tiene cada uno en bolsas, banco y correo
para ayudarle a organizarlos. El addon solo **apunta** lo que ve; no mueve
objetos ni envía correo.

## ¿Lo cubre el juego?

**No de forma nativa; sí con addons publicados.**

- Búsqueda en internet (2026-12-09): Forever no tiene banco de banda ni búsqueda
  de objetos entre personajes; para pasar objetos entre personajes solo está el
  correo (Icy Veins: el banco de cuenta "podría llegar", sin confirmar).
- Addons publicados para Forever que lo hacen: Alts Forever (código abierto,
  1.16.1 del 2026-12-06; exporta una lista de objetos y puede guardar nombres en
  su SavedVariables), AltBank, Amber Bank, ForeverInventory, Bindle.
- Se hace uno propio a petición del usuario. Alts Forever sirve de **referencia
  técnica** (no de dependencia): usa `C_Container` con `Enum.BagIndex`
  (`Backpack`, `Bag_1..4`, `ReagentBag`, `Keyring`, `CharacterBankTab_1..9`, donde
  la pestaña 1 es el banco y las demás sus bolsas), lee el banco solo abierto
  (`BANKFRAME_OPENED` o el gestor de interacción con `Banker`), el buzón con
  `GetInboxItem` y el nombre completo con los dos valores de `UnitName`.
  Su registro de cambios cuenta que en la beta de Forever los SavedVariables no se
  cargaban; Blizzard lo arregló en la build 70009.

## Diseño (aprobado el 2026-12-09)

Addon `addons/RosterReport/`, SavedVariables de cuenta `RosterReportDB`:

```lua
RosterReportDB = {
  v = 2,
  chars = {
    ["Nombre Apellido"] = {
      class = "PALADIN", className = "<nombre de clase esES>", level = 24,
      faction = "Horde", money = 123456,
      professions = { { name = "<profesión>", rank = 75, max = 150 } },
      seen = { bags = <epoch>, bank = <epoch>, mail = <epoch>, equip = <epoch>,
               mailSent = <epoch> },  -- v2
      bags = { [itemID] = cantidad }, bank = {...}, mail = {...}, equip = {...},
      -- v3 (0.4.0); seen.currencies y seen.reputations con su fecha
      currencies = { [currencyID] = { name = "Favor de mercader", quantity = 135,
                                      max = <tope, si tiene>, accountWide = <true, si lo es> } },
      reputations = { [factionID] = { name = "<facción esES>", rank = 5, rankName = "Amistoso",
                      value = 1200, max = 6000, standing = 4200, header = "<grupo>",
                      atWar = <true, si>, accountWide = <true, si> } },
    },
  },
  items = { [itemID] = { name = "<nombre esES>", quality = 1, classID = 7, subclassID = 5 } },
}
```

- Totales por objeto y sitio, sin ranuras. Nombre sacado del enlace del objeto o
  de `GetInboxItem`; `classID/subclassID` de `C_Item.GetItemInfoInstant`.
- Bolsas: al entrar y cuando cambian. Banco: solo con el banco abierto (cerrado no
  se toca lo guardado). Correo: con el buzón abierto. Equipo: al entrar y al
  cambiarlo. Ficha: al entrar, al subir de nivel, al cambiar el oro y las
  habilidades.
- En combate no se lee nada; se deja para `PLAYER_REGEN_ENABLED`. Ningún valor
  secreto se guarda.
- Correo entre personajes propios (0.2.0): al enviar algo a otro personaje de la
  cuenta ya registrado, sus objetos se suman al correo del destinatario
  (`seen.mailSent`, formato v2) sin esperar a que abra el buzón. Solo cuenta lo que
  envía el jugador a sus propios personajes; los demás destinatarios se ignoran y
  no se guarda nada de ellos. Lo que llegue de otros (jugadores, subasta) sigue
  necesitando abrir el buzón. El banco solo cambia con el banco abierto, así que
  basta abrirlo una vez por personaje.
- Botón: entrada en el menú de addons del minimapa (`AddonCompartmentFunc`) que
  abre o cierra la ventana de exportar.
- Llegada a este PC: la ventana `/roster export` (o el botón del menú de addons)
  muestra todo `RosterReportDB` en JSON, el mismo que da
  `scripts/rosterreport-json.lua` a partir del archivo (mismas claves, orden y
  valores), sin sangría y con un valor por línea; el usuario lo copia y lo trae como
  texto (0.5.0). El archivo sigue sirviendo: vuelve a mano a `results/` y el
  conversor lo pasa a JSON. Hasta la 0.4.0 la ventana daba una tabla TSV con menos
  datos.
- Comandos: `/roster` (estado), `/roster export`, `/roster forget <Nombre
  Apellido>`, `/roster debug` (sonda: bolsas, pestañas, cartas, profesiones, monedas y
  reputaciones).
- Monedas y reputaciones (0.4.0, formato v3, a petición de la sesión de la wiki):
  al entrar y con `CURRENCY_DISPLAY_UPDATE` / `UPDATE_FACTION`. Monedas con
  `C_CurrencyInfo.GetCurrencyListSize`/`GetCurrencyListInfo` (ID de `currencyID` o del
  enlace) y, además, `GetCurrencyInfo(3402)` (Favor de mercader) aunque su fila esté
  oculta. Reputaciones con `C_Reputation.GetNumFactions`/`GetFactionDataByIndex`
  (o `GetFactionInfo` si no existe): `rank` es la reacción (1 Odiado … 8 Exaltado),
  `value`/`max` el progreso dentro del rango, `standing` el total, `rankName` el
  texto del juego (va con el género del personaje: para cálculos, `rank`). El addon
  **no despliega ni pliega cabeceras** (no cambia nada de la interfaz del jugador):
  lo que quede bajo una cabecera plegada no se apunta hasta que se despliegue;
  `/roster` y `/roster debug` cuentan las cabeceras plegadas. Una lista vacía
  mientras había monedas guardadas no borra lo guardado (pestaña aún no lista).
  Un personaje sin entrar con 0.4.0 no tiene las claves nuevas.
- Misiones (0.6.0, formato v4, a petición del usuario el 2026-12-10):
  ```lua
  quests = { [questID] = { title = "<nombre esES>", level = 4, header = "<zona>",
             complete = <true, si lista para entregar>, failed = <true, si>,
             daily = <true, si>, weekly = <true, si>,
             objectives = { { text = "Peones despertados: 2/5", type = "event",
                              have = 2, need = 5, done = false } } } },
  questsDone = { 788, 789, ... },   -- ID ordenados, sin nombres
  seen = { quests = <epoch>, questsDone = <epoch> },
  ```
  Registro con `C_QuestLog.GetNumQuestLogEntries`/`GetInfo`, `IsComplete`/`IsFailed` y
  `GetQuestObjectives`; si no existen, `GetQuestLogTitle` y `GetQuestLogLeaderBoard`
  (`have`/`need` sacados del "2/5" del texto). Se salta lo marcado `isHidden`.
  Completadas con `C_QuestLog.GetAllCompletedQuestIDs` (o `GetQuestsCompleted`): el juego
  no da sus nombres. Se leen al entrar, con `QUEST_LOG_UPDATE` (registro) y
  `QUEST_TURNED_IN` (la misión entregada se apunta en el acto aunque la lista completa
  tarde en incluirla). A diferencia de monedas y reputaciones, las cabeceras plegadas no
  esconden nada: `C_QuestLog.GetInfo` lista todas las misiones (probado en el juego), así
  que desde la 0.6.1 no se avisa de cabeceras plegadas en las misiones. Un registro vacío antes del primer
  `QUEST_LOG_UPDATE`, o una lista de completadas vacía, no borran lo guardado.
  `objectives` y `questsDone` salen siempre como listas en el JSON.

## Criterios de finalización

- Bolsas, banco, correo, equipo, oro y profesiones de al menos dos personajes
  aparecen en `results/RosterReport.lua` tras la prueba del usuario, con nombres en
  español.
- `scripts/rosterreport-json.lua` lo convierte y la wiki confirma que lo consume.
- Comprobaciones del repo en verde y lista de [[normas]] repasada.

## Guía de prueba en el juego

1. Descarga `RosterReport.zip` de la release `latest` y descomprímelo en
   `World of Warcraft\_forever_\Interface\AddOns` (debe quedar
   `…\AddOns\RosterReport\RosterReport.toc`).
2. Entra con un personaje y escribe `/roster debug`. Apunta lo que salga
   (bolsas encontradas, ranuras, profesiones).
3. Escribe `/roster`: debe salir tu personaje con nombre y apellido, clase,
   nivel y la fecha de las bolsas.
4. Ve al banco, ábrelo, ciérralo y escribe `/roster`: ahora debe salir también
   la fecha del banco.
5. Abre el buzón (mejor con alguna carta con objetos) y escribe `/roster`: sale
   la fecha del correo.
6. Escribe `/roster export`: se abre una ventana con texto ya seleccionado
   (desde la 0.5.0, el JSON con todos los datos). Pulsa Ctrl+C, pégalo en un Bloc
   de notas y mira si los nombres salen en español. Cierra la ventana con la X o
   Esc.
7. Cambia a otro personaje y repite los pasos 2 a 5.
8. (0.4.0) Con cada personaje: abre la ventana de monedas y la de reputación
   (`C`, pestañas «Monedas» y «Reputación») y despliega cualquier cabecera
   plegada; escribe `/roster debug` y apunta las líneas `C_CurrencyInfo`,
   `currency 3402` y `reputation via …` con sus `faction`.
9. (0.6.0) Con cada personaje: abre el registro de misiones (`L`) y despliega las
   zonas plegadas; escribe `/roster debug` y apunta las líneas `quest API`,
   `quest log`, las `quest …` y `completed quests`. Entrega una misión y escribe
   `/roster`: `questsDone` debe subir en uno.
10. Con el último personaje, abre la ventana de exportar, pulsa Ctrl+C y trae el
   texto al PC de desarrollo. No hace falta buscar el archivo. Cuéntame en una
   frase qué viste y si salió algún error.

## Verificación

- 2026-12-09, PC de desarrollo: `luac5.1 -p addons/*/*.lua scripts/*.lua` en verde.
  Simulación fuera del juego con una API de WoW falsa y datos inventados (fuera del
  repo): nombre que tarda en traer el apellido, bolsas, banco (cerrado no borra lo
  guardado), correo, equipo, profesiones, `/roster`, `debug` y `export`; el
  fichero resultante pasa por `scripts/rosterreport-json.lua` sin errores.
- Lista de [[normas]] repasada: solo API del juego y lectura; ningún secreto se
  guarda (`issecretvalue` antes de cada valor); nada en combate; sin `OnUpdate` ni
  mensajes de addon; no se guarda el remitente del correo.
- 2026-12-09: push de `c7248af` a `main`; CI `Verificar`, `Fugas` y `Publicar` en
  verde; la release `latest` apunta a `c7248af` y trae `RosterReport.zip`.
- 2026-12-09, prueba del usuario en el juego con 0.1.0 y dos personajes (brujo 33,
  paladín 24): el fichero llegó a `results/` y `scripts/rosterreport-json.lua` lo
  convierte sin errores. Nombre completo, clase, nivel, facción, oro, profesiones
  (con las secundarias), bolsas, banco (49 y 51 objetos distintos en el brujo) y
  equipo correctos, con nombres en español y `classID`. El segundo personaje solo
  entró e hizo `/reload`: sus bolsas, equipo y ficha se guardaron igual, **no hace
  falta escribir ningún comando**; banco y correo solo se leen al abrirlos.
- Fallo encontrado: una ranura de equipo vacía devuelve el ID `0` y se guardaba
  como objeto sin nombre. Corregido en 0.1.1 (se descartan los ID `<= 0` y se
  limpian los ya guardados); probado con una simulación sobre los datos reales.
- 2026-12-09: la ventana `/roster export` funciona en el juego; el texto copiado
  trae los dos personajes completos con nombres en español (aún con la línea del
  ID `0`, de antes de la 0.1.1). Push de `d2eb95e` (0.1.1): CI en verde y release
  `latest` con el `.zip`.
- 0.2.0 (2026-12-09, a petición del usuario): correo entre personajes propios y
  botón en el menú de addons del minimapa. Probado con una simulación sobre los
  datos reales: destinatario por nombre o nombre completo (sin distinguir
  mayúsculas), un desconocido se ignora y un envío fallido no se apunta. El
  conversor lee ficheros v1 y v2.
- 2026-12-09, prueba del usuario con 0.2.0: el botón del menú de addons abre y
  cierra la ventana de exportar; el banco del segundo personaje se leyó (32
  objetos distintos); el ID `0` ya no aparece; el fichero es v2 y el conversor lo
  lee. Un correo a un personaje propio en el que aún no se había entrado con el
  addon se ignoró, como está previsto (solo se reconocen personajes ya
  registrados). Ningún error en el juego.
- 2026-12-09, prueba completa con 0.2.0 y los seis personajes (niveles 1 a 33):
  todos registrados con ficha, profesiones, bolsas y equipo; banco y buzón donde se
  abrieron. El correo entre personajes propios funciona: los objetos enviados
  aparecen en el correo del destinatario con su `seen.mailSent`. El export copiado
  del juego coincide fila a fila (personaje, sitio, objeto, cantidad y fecha) con
  el SavedVariables: los dos salen de los mismos datos. Los nombres con letras
  especiales se guardan tal cual.
- Fallo encontrado: la ranura de munición del cazador se guardaba como equipo con
  cantidad `0`. Corregido en 0.2.1: esa ranura no se cuenta (la munición está en
  las bolsas) y al cargar se limpian las cantidades `<= 0`. Probado con una
  simulación sobre los datos reales.
- Pendiente: un buzón con adjuntos de otros jugadores o de la subasta (los leídos
  hasta ahora estaban vacíos), y la 0.2.1 en el juego.
- 0.4.0 (2026-12-09, PC de desarrollo): `luac5.1 -p addons/*/*.lua scripts/*.lua`
  en verde. Simulación con API falsa (fuera del repo) sobre una copia del fichero
  real v2: migra a v3 sin tocar a los demás personajes; monedas con ID por campo y
  por enlace, valor secreto descartado, cabecera plegada contada, lista vacía que no
  borra lo guardado; reputaciones con `C_Reputation` y con `GetFactionInfo`
  (Exaltado sin `max`, cabecera con reputación propia incluida, rango en femenino);
  `/roster`, `debug`, `export` (filas `currency` y `reputation`) y el conversor a
  JSON sin errores. Lista de [[normas]] repasada: solo lectura con la API del juego,
  nada en combate, ningún secreto guardado, sin cambiar la interfaz del jugador.
  CI de `aaef7bd`: Verificar, Fugas y Publicar en verde; `latest` apunta a ese
  commit con RosterReport 0.4.0.
- 2026-12-09, primera prueba con 0.4.0 (texto de `/roster export`, un personaje):
  Favor de mercader `3402` = 75 y 13 reputaciones con rango y progreso, entre ellas
  Suministros y Logística de Durotar (`2587`, Neutral 2000/3000). Los otros
  personajes se leyeron antes de instalar la 0.4.0 y aún no traen las claves
  nuevas. La Autoridad Comercial de Azeroth no sale porque es de la Alianza.
  Pendiente: entrar con cada personaje y la salida de `/roster debug` (qué función
  de reputación existe).
- 0.5.0 (2026-12-09, PC de desarrollo): la ventana de exportar da el JSON completo.
  `luac5.1` en verde. Simulación con API falsa sobre una copia del fichero real: el
  JSON de la ventana es igual (mismos datos) al que da el conversor del fichero
  guardado, también tras pasar por un cuerpo HTML (líneas unidas con `<br>`,
  entidades HTML y una nota delante); 2193 líneas, la más larga de 62 caracteres,
  ninguna con sangría, 30 KB. Lista de [[normas]] repasada: solo interfaz propia y
  datos ya guardados. Pendiente: CI y prueba en el juego.
- 0.6.0 (2026-12-10, PC de desarrollo): `luac5.1 -p addons/*/*.lua scripts/*.lua` en
  verde. Simulación con API falsa (fuera del repo) sobre una copia del fichero real, con
  `C_QuestLog` y con las funciones antiguas: migra a v4; cabecera, misión completa y
  diaria, objetivos con progreso, misión oculta descartada (solo con `C_QuestLog`),
  cabecera plegada contada, misión entregada que la lista aún no trae se conserva;
  `/roster` y `debug` sin errores. El JSON de la ventana es idéntico, línea a línea, al
  del conversor sobre el fichero resultante; los demás personajes no cambian (salvo la
  limpieza ya conocida de la 0.2.1). Lista de [[normas]] repasada: solo lectura con la
  API del juego, nada en combate, ningún secreto guardado, sin desplegar cabeceras,
  `QUEST_LOG_UPDATE` agrupado con el temporizador de 0,5 s (sin trabajo por fotograma).
  CI de `6efe3ef`: Verificar, Fugas y Publicar en verde; `latest` apunta a ese commit
  con RosterReport 0.6.0.
- 2026-12-10, prueba del usuario con 0.6.0 (un personaje de nivel 30 y tantos;
  `/roster debug` en captura, guardada en `results/capturas/`): existen todas las
  funciones de `C_QuestLog` que usa el addon, así que no hace falta el camino antiguo.
  Registro: 38 filas, 24 misiones leídas con título esES, nivel, zona y objetivos con
  progreso (p. ej. `item 0/1`, `monster 0/14`). Completadas: 274 ID; al entregar una
  misión, `/roster` pasó a 275. Ningún error. Duda: las 14 cabeceras salen como
  plegadas, pero sus misiones se leen igual (14 + 24 = 38 filas), así que el aviso de
  "cabeceras plegadas" de las misiones confunde. El usuario confirmó que el registro
  del juego marca 24/40: se leen todas, también las de cabeceras plegadas.
- 0.6.1 (2026-12-10): fuera el aviso de cabeceras plegadas en las misiones (`/roster`
  ya no lo muestra; `/roster debug` cuenta las cabeceras sin más). `luac5.1` en verde;
  la simulación con API falsa da el mismo JSON en la ventana y en el conversor.
  Lista de [[normas]] repasada (sin cambios de comportamiento). CI de `8e83984`:
  Verificar, Fugas y Publicar en verde; `latest` apunta a ese commit con RosterReport 0.6.1.

## Resultado
