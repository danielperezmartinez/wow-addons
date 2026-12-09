---
Nombre: Instalador y actualizador de addons
Estado: Planificando
Resumen: Aplicación sencilla para el PC de juego (Windows) que instala y actualiza los addons del repo desde la release latest de GitHub, con ruta configurable, botones de actualizar por addon y actualizar todo, y exportación de los registros de errores de los addons. Diseño pendiente con el usuario.
Decisiones: 2026-12-09. Idea del usuario; la lleva una sesión propia ("WoW addons: instalador").
Bloqueada: []
Fecha de creación: 2026-12-09T00:00:00+01:00
Última modificación: 2026-12-09T00:00:00+01:00
---

# Instalador y actualizador de addons

## Objetivo

Que el usuario no tenga que descargar y descomprimir los `.zip` a mano en el PC
de juego. Una aplicación pequeña que:

- Detecta los addons del repo instalados y su versión.
- Comprueba si hay versiones nuevas en la release `latest` de GitHub.
- Muestra un botón "Actualizar" por addon y otro "Actualizar todo".
- Tiene una pantalla de configuración con la ruta del juego (por defecto
  `…\World of Warcraft\_forever_\`) y un botón "Examinar".
- Exporta los registros de errores de los addons
  ([[Registro de errores en los addons]]) con un botón, para pasárselos al
  agente.

## ¿Lo cubre algo existente? (regla 6)

Por comprobar antes de diseñar:

- **WowUp** instala addons desde releases de GitHub. Ver si funciona con
  Forever (`_forever_`, Interface `16001`) y con un repo que publica varios
  addons en una misma release (un `.zip` por addon).
- CurseForge App: solo addons publicados en CurseForge.
- Ninguno exporta los registros de errores propios: es lo que justifica la app.

## Restricciones

- [[normas]]: ninguna herramienta externa interactúa con el juego en marcha. La
  app solo toca ficheros: instala o actualiza **con el juego cerrado** (si
  detecta el juego abierto, avisa y no escribe en `Interface\AddOns`) y lee los
  SavedVariables que el juego ya ha escrito (tras `/reload` o al salir).
- Secretos: la app no necesita ninguna clave. La release es pública: descarga
  por enlace directo (`releases/latest/download/<fichero>`), sin la API de
  GitHub ni token.
- Datos personales: los SavedVariables llevan el nombre de la cuenta y de los
  personajes; lo que exporte la app no se sube nunca al repo.
- Entorno ([[Entorno y flujo de trabajo]]): el desarrollo es en Linux y el
  juego en Windows, sin herramientas de desarrollo. El `.exe` lo tiene que
  compilar el CI (o un compilador que funcione en Linux) y publicarse en una
  release. Sin firma de código, Windows SmartScreen avisará la primera vez.
- El repo es público: nada de rutas personales, nombres de cuenta ni datos del
  entorno del usuario en el código, la documentación o los commits.

## Ideas de partida (por decidir con el usuario)

- **Versiones publicadas:** hoy la release `latest` se regenera en cada push y
  no dice la versión de cada addon. Propuesta: que el job `Publicar` de
  `.github/workflows/ci.yml` añada un `versions.json` generado desde el
  `## Version` de cada `.toc`, p. ej.
  `{"RaidStyleFrames": "0.4.6", "RosterReport": "0.2.1"}`. La versión instalada
  se lee del `.toc` en disco.
- **Exportación de errores:** buscar en
  `WTF\Account\*\SavedVariables\<Addon>.lua` la variable `<Addon>Errors` con el
  formato de [[Registro de errores en los addons]] y generar un fichero de texto
  o `.zip` para el agente. Opcional: incluir `Logs\taint.log`.
- Tecnología: por decidir (p. ej. .NET de un solo ejecutable, que se compila
  para Windows también desde Linux). Ubicación del código (carpeta en este repo o
  repo aparte): por decidir.

## Criterios de finalización

- El usuario instala la app en el PC de juego, actualiza un addon con ella y
  exporta un registro de errores.
- CI en verde, comprobaciones de seguridad de la bóveda en verde.

## Verificación

## Resultado
