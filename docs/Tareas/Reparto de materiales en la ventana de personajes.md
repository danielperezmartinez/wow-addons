---
Nombre: Reparto de materiales en la ventana de personajes
Estado: Hecha
Resumen: Vista «Reparto» en la ventana de RosterReport. El usuario pega un texto corto que prepara el agente de su wiki personal y ve, por personaje, qué recoger del correo, qué enviar a quién, qué vender y qué misiones entregar, con lo ya enviado detectado solo. RosterReport 0.9.0 escrito y probado en simulación local; publicado y probado en el juego.
Decisiones: 2026-12-28 - el usuario pide ver en el juego el reparto que calcula su wiki y saber qué ha enviado ya. El addon solo muestra; no adjunta objetos ni rellena el correo. 2026-12-28 - aprueba el diseño, el formato y la imagen previa.
Bloqueada: []
Fecha de creación: 2026-12-28T17:16:58+01:00
Última modificación: 2026-12-28T17:50:19+01:00
---

# Reparto de materiales en la ventana de personajes

## Objetivo

La wiki personal del usuario decide qué material va a cada personaje a partir de los
datos de RosterReport ([[Inventario de los personajes]]). Hoy ese reparto se lee fuera
del juego. Se quiere verlo en la ventana de [[Ventana de inventarios por personaje]],
con lo pendiente y lo hecho.

## ¿Lo cubre el juego?

**No, según lo encontrado, y los addons publicados lo cubren a medias** (búsqueda en
internet del 2026-12-28; según sus páginas, sin probarlos):

- [Postmann](https://www.curseforge.com/wow/addons/postmann) (Forever, 1.5.1): pega
  listas de ID para crear grupos y tiene una cola de envíos. No menciona cantidades ni
  destinatarios en lo pegado, ni las bolsas y el banco de otros personajes.
- [Forever Mail Courier](https://www.curseforge.com/projects/1834692) (Forever, 1.0.1):
  reglas fijas por categoría y envío automático de todas las cartas. No menciona que se
  pueda importar una lista ni ver qué queda pendiente.

Ninguno muestra un plan hecho fuera, por remitente, con cantidades y progreso.

## Diseño (aprobado el 2026-12-28)

### Formato del texto

Una orden o un objeto por línea, en UTF-8. Nombres y cifras de ejemplo:

```
rosterplan 1
from Tordan Vega 1798464083
collect
12644 18
send Orsk Duran
2589 24
sell
6447 1
quest
1483
note Mirar si el huevo empieza una misión
end 10
```

- `from <nombre completo> <época>`: remitente y el `seen.bags` que tenía en los datos
  usados. Lo que sigue es suyo hasta el próximo `from`.
- `collect`, `send <nombre completo>` y `sell`: detrás, líneas `<itemID> <cantidad>`.
  `quest`: líneas `<questID>`. `note <texto>`: solo se muestra; `+ <texto>` la continúa,
  para que ninguna línea sea larga y no se parta al copiarla.
- `end <n>`: número de líneas entre la primera y esta. Detecta un pegado cortado.
- Se ignoran las líneas vacías y los espacios sobrantes, incluidos los no separables.
- El texto se analiza línea a línea; **nunca se ejecuta** (`loadstring` prohibido aquí).
- Un personaje desconocido, una orden desconocida o un `end` que no cuadra rechazan todo
  e indican la línea. Un `itemID` desconocido solo avisa.

### Pantalla

- Tercera vista, «Reparto», junto a Inventario y Profesiones; botón «Pegar reparto» al
  lado de «Copiar reporte». La ventana de pegar dice si el texto es correcto antes de
  usarlo. Un reparto nuevo sustituye al anterior.
- Una sección por acción y destinatario. Cada fila: icono, nombre, dónde está ahora,
  enviado / total y casilla. Si hay menos de lo que falta por enviar, se avisa en rojo.
- Cada pestaña lleva el número de tareas pendientes, o una marca si no queda ninguna.
- Clic en cualquier fila: marcarla o desmarcarla a mano.

### Cómo se da por hecho

- **Enviar**: se suma cada envío confirmado (`SendMail` y `MAIL_SEND_SUCCESS`, ya en uso)
  del mismo remitente, destinatario y objeto. Admite envíos parciales.
- **Recoger**: con el buzón leído después de pegar, el objeto ya no está en él. Queda
  hecho aunque luego llegue más. No cuenta mientras el buzón no haya cargado o el juego solo
  enseñe una parte.
- **Misión**: su ID está en `questsDone` o se entrega después de pegar.
- **Vender**: a mano. Que el objeto falte no dice si se vendió.
- **Envíos entre copiar el reporte y pegar el reparto**: el addon guarda siempre un
  registro de envíos a personajes propios (fecha, remitente, destinatario, objetos;
  máximo 30 días y 200 envíos). Al pegar cuentan los posteriores a la época del `from`.

### Ficheros

`Plan.lua` (formato, progreso y registro de envíos), `PlanPaste.lua` (ventana de pegar) y
la vista en `Window.lua`. También se abre con `/roster plan` y desde el menú de addons.

### Datos

- SavedVariables aparte, `RosterReportPlan` (reparto, marcas y registro de envíos).
  `RosterReportDB` y la exportación no cambian: esto no se usa fuera del juego.
- `pruneItems` no debe borrar los nombres de objetos que siguen en el reparto.

### En la wiki (otro repositorio)

Un script convierte los nombres de la nota del reparto en ID con los datos del addon, y
se detiene si un nombre no aparece, es ambiguo o la cantidad no existe. Prueba con una
nota real: 56 de 63 objetos con cantidad se convierten sin cambios; fallan los nombres
abreviados o con texto entre paréntesis. El texto resultante ocupa alrededor de 1 KB.

## Criterios de finalización

- El usuario aprueba el diseño y la imagen previa antes de programar.
- Pegar un reparto real funciona en el juego (sin probar aún en Forever en una ventana
  propia), con acentos en los nombres.
- Un envío parcial, uno completo, una recogida, una misión entregada y una marca a mano
  salen bien y se conservan tras `/reload`.
- Un envío hecho entre copiar y pegar se descuenta; uno anterior a copiar, no.
- CI en verde y lista de comprobación de [[normas]] repasada.

## Guía de prueba en el juego

1. Con el juego cerrado, actualiza RosterReport a la 0.9.0 con el instalador. El juego
   tiene que arrancar de cero: `/reload` no carga ficheros nuevos.
2. Abre la ventana de RosterReport, pulsa «Copiar reporte», Ctrl+C, y pide un reparto nuevo
   con esos datos.
3. Antes de pegarlo, envía a otro personaje tuyo una parte de un objeto que vaya a salir en
   el reparto.
4. Pulsa «Pegar reparto» y Ctrl+V. Debe decir «Correcto» y que descuenta un objeto. Pulsa
   «Usar reparto»: se abre la vista «Reparto».
5. Borra la última línea en un segundo pegado: debe decir que falta el final. Cancela.
6. Envía un objeto entero y otro a medias. Mira si suben las cantidades y se marca el
   completo.
7. Abre el buzón con algo de «Recoger el correo», recógelo y mira si se marca.
8. Entrega una misión de la lista y mira si se marca.
9. Haz clic en una fila de «Vender»: se marca. Otro clic: se desmarca.
10. Escribe `/reload`: todo sigue igual. Cambia de personaje y repite un envío.

## Verificación

- 2026-12-28: diseño repasado contra [[normas]]: solo interfaz propia y datos propios ya
  guardados, sin actuar por el jugador, sin mensajes de addon y sin datos de otros
  jugadores.
- 2026-12-28, PC de desarrollo, 0.9.0: `luac5.1 -p addons/*/*.lua` en verde. Simulación con
  API falsa (fuera del repo), 37 comprobaciones: textos mal copiados o incorrectos, envío
  antes y después de copiar, parcial, completo y fallido, buzón vacío al abrir, buzón
  incompleto, recogida, misión, marcas a mano, límites del registro y olvidar un personaje.
  La ventana dibujada desde el código coincide con la imagen previa. Un reparto real de 6
  personajes se convierte y se lee entero (4 KB con las notas).
- Lista de [[normas]] repasada con el código: solo API del juego; no envía ni adjunta; el
  texto pegado no se ejecuta; sin `OnUpdate`, mensajes ni datos de otros jugadores.
- CI de `ea057f5`: Verificar, Fugas y Publicar en verde; `latest` apunta a ese commit y
  `versions.json` da RosterReport 0.9.0 (2026-12-28).
- 2026-12-28, prueba del usuario en el juego con la 0.9.0: «el reparto fue bien» (sin detalle paso a
  paso ni errores señalados).

## Resultado

RosterReport 0.9.0 publicado, con la vista «Reparto»: se pega un texto preparado fuera del
juego y se ve, por personaje, qué recoger, enviar, vender y entregar, con lo hecho.
