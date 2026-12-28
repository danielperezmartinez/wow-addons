---
Nombre: Reparto de materiales en la ventana de personajes
Estado: Planificando
Resumen: Vista «Reparto» en la ventana de RosterReport. El usuario pega un texto corto que prepara el agente de su wiki personal y ve, por personaje, qué recoger del correo, qué enviar a quién, qué vender y qué misiones entregar, con lo ya enviado detectado solo. Diseño, formato e imagen previa hechos; falta que el usuario los apruebe. Sin código.
Decisiones: 2026-12-28 - el usuario pide ver en el juego el reparto que calcula su wiki y saber qué ha enviado ya. El addon solo muestra; no adjunta objetos ni rellena el correo.
Bloqueada: []
Fecha de creación: 2026-12-28T17:16:58+01:00
Última modificación: 2026-12-28T17:16:58+01:00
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

## Diseño (pendiente de aprobar)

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
  `quest`: líneas `<questID>`. `note <texto>`: solo se muestra.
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
  hecho aunque luego llegue más.
- **Misión**: su ID está en `questsDone` o se entrega después de pegar.
- **Vender**: a mano. Que el objeto falte no dice si se vendió.
- **Envíos entre copiar el reporte y pegar el reparto**: el addon guarda siempre un
  registro de envíos a personajes propios (fecha, remitente, destinatario, objetos;
  máximo 30 días y 200 envíos). Al pegar cuentan los posteriores a la época del `from`.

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

## Verificación

- 2026-12-28: diseño repasado contra [[normas]]: solo interfaz propia y datos propios ya
  guardados, sin actuar por el jugador, sin mensajes de addon y sin datos de otros
  jugadores. Se repasa de nuevo con el código.

## Resultado

Pendiente.
