# Espacio · Crítica de UX (v2)

Fecha: 25-12-2026. Perfiles: **novato** (solo quiere espacio) y **avanzado/desarrollador**.
Base: las 36 capturas de `shots/before` (claro y oscuro) y lectura de `HomeScreen.swift`, `App.swift`, `Experience.swift`, `InsightSheets.swift`, `StorageAssessmentSheet.swift`, `ResultsPolicy.swift`, `SmartCleaning.swift`, `ReviewedCleaning.swift` y el widget. No se ha ejecutado la app ni se ha modificado código: los bugs salen de leer el código y conviene reproducirlos antes de arreglarlos.

Severidad: **C** crítica (pérdida de datos o rompe la confianza) · **A** alta · **M** media · **B** baja.

---

## 0. Veredicto

La base es buena: una pantalla, un botón, grupos por riesgo, «Nada se borra sin tu permiso» y textos en primera persona. Lo que hace que no convenza:

1. **La pantalla de inicio es un marcador de disco, no un asistente.** La mitad de la ventana es un anillo, debajo queda un 30 % vacío y el objetivo («liberar unos 21,45 GB») está enterrado en texto gris.
2. **El objetivo desaparece justo cuando importa.** Resultados y final no dicen si con esto llegas, cuánto falta ni qué hacer con el resto.
3. **Los resultados son una tabla de técnico.** Cuatro tarjetas abiertas, con casillas, notas, «i», «Ninguno», chevrones y caducidad. El novato necesita una cifra y un botón; el detalle debe estar plegado.
4. **Hay tres sitios para «qué ocupa»** (Lo que más ocupa, informe «Qué ocupa sitio», mapa/hojas de carpeta) y ninguno permite actuar sobre lo grande, que es donde está el espacio.
5. **Algunas promesas no se cumplen en el código** (ver §12): datos de simulador tratados como «recuperables», Papelera vaciada sin ver qué hay, «vuelve a analizar» que descarta, permiso que parpadea.

### Las 10 cosas que arreglar primero

| # | Sev. | Qué | Dónde |
|---|---|---|---|
| 1 | C | Borrar un simulador con datos es irreversible, pero va en «Ocupa más…» («recuperarlo cuesta tiempo o descargas»), sin confirmación y marcable con «Todos» | §5, B1 |
| 2 | C | «Vaciar la Papelera» borra lo que haya **en el momento de ejecutar**, sin enseñar qué es | B2 |
| 3 | A | Esc / «No borrar nada» tira el análisis entero | B3 |
| 4 | A | Con menos de 10 GB libres solo se hace un análisis parcial y no se dice | B4 |
| 5 | A | Al abrir aparece «Falta un permiso» aunque esté concedido | B5 |
| 6 | A | El mensaje «…vuelve a abrir la app» se queda pegado tras conceder el permiso | B6 |
| 7 | A | Resultados sin meta: no se ve si llegas a los GB recomendados | §5 |
| 8 | A | «Lo que más ocupa» no permite actuar (ni apps ni archivos grandes) | §8 |
| 9 | A | Limpieza bloqueada se presenta como «No hay nada seguro que limpiar» | B7 |
| 10 | M | Esc desde Historial u otra vista cancela el análisis en curso | B8 |

---

## 1. Flujo propuesto (una sola acción por pantalla)

| Momento | Titular | Botón único | Secundario (texto) |
|---|---|---|---|
| Primer uso | «Libera espacio sin perder nada» | **Dar acceso** | «Ver qué mira Espacio» |
| Listo | «Te faltan 21 GB para ir holgado» | **Buscar espacio** | Última limpieza |
| Analizando | «Ya puedes recuperar 1,1 GB» (cifra viva) | Detener | — |
| Resultado | «Puedes recuperar 1,1 GB ahora» + barra de meta | **Liberar 1,1 GB** | «Ver y elegir» · «Hay 5 GB más que decides tú» |
| Final | «Ahora tienes 16,4 GB libres» | **Listo** (o «Seguir: faltan 20 GB») | Qué se ha borrado |

Regla: el botón azul es siempre el siguiente paso; todo lo demás es enlace.

---

## 2. Primer uso y permiso

### Introducción (`onboarding-*`)
**Me gusta:** tres pasos cortos, promesa de privacidad, aclara que el permiso lo da el usuario.

**No me gusta**
- (M) Tres pantallas genéricas antes de ver nada; «Qué mira Espacio» no dice el beneficio.
- (M) «cachés y restos», «telemetría»: jerga.
- (M) En el paso 3 el botón por defecto (Intro) es «Empezar» y «Abrir Ajustes…» es secundario: lo normal será saltarse el permiso y aterrizar en «Falta un permiso».
- (M) `LowSpaceMonitor.start()` pide permiso de notificaciones al arrancar (`App.swift` ~809 y ~891), encima de la introducción y sin contexto.
- (B) «Puedes deshacerlo con ⌘Z» no es cierto si después se vacía la Papelera.

**Propuesta:** una sola pantalla con tres líneas (qué hace / qué no toca / por qué pide acceso) y un botón «Dar acceso». Pedir notificaciones después de la primera limpieza («¿Te aviso si vuelve a llenarse?»).

### Permiso (`access-*`)
**Me gusta:** candado, ruta exacta, comprobación automática al volver, promesa al pie.

**No me gusta**
- (A) El anillo de 15,3 GB sigue siendo el protagonista; el permiso, que es la tarea, queda en letra gris.
- (M) «Para mirar el disco completo» no explica qué gana ni qué pasa si no.
- (M) La ruta en prosa con «›» se lee mal; no hay dibujo del interruptor ni aviso de que macOS puede pedir cerrar y reabrir.
- (M) Los botones de la barra siguen activos y llevan a otra pantalla que vuelve a pedir lo mismo.
- (B) Cada 2 s `refresh()` pone `checkingAccess` y deshabilita «Abrir Ajustes…»: parpadeo del botón.

**Propuesta:** icono grande de candado y tres pasos numerados:
> **Dame permiso para mirar tu disco**
> 1. Pulsa «Abrir Ajustes».
> 2. Activa **Espacio** en la lista.
> 3. Vuelve aquí. Me doy cuenta solo.
>
> Sin este permiso no puedo ver casi nada de lo que ocupa. Mirar no borra.

---

## 3. Inicio (`idle-*`, `low-*`)

**Me gusta:** cifra libre grande y legible; veredicto en palabras además de color; la última limpieza como enlace; buen modo oscuro.

**No me gusta**
- (A) El anillo confunde: lo coloreado es lo **usado** y la cifra del centro es lo **libre**. Un novato ve un anillo naranja casi completo y no sabe si es bueno.
- (A) La meta está escondida y con precisión falsa («21,45 GB», «30,55 GB»).
- (M) «Qué se puede quitar sin riesgo» promete más de lo que hay (luego aparecen cosas irreversibles).
- (M) Orden flojo: anillo → veredicto → párrafo → botón → historial → garantía. Seis bloques centrados con el mismo peso.
- (M) La barra de herramientas compite con dos botones con texto; parecen deshabilitados (gris claro).
- (M) `explanation` muestra `model.message` si no está vacío: tras «No borrar nada», un deshacer o abrir Ajustes, se pierde la recomendación.
- (B) «libres de 245 GB» y la meta del 15 % no se explican. «Analizar mi Mac» no dice cuánto tarda.

**Propuesta:** sustituir el anillo por una **barra de disco** horizontal (usado · recuperable · libre) con una marca en la meta. Titular por estado:
- Holgado: «Vas bien: 80 GB libres» (botón menos prominente).
- Justo: «Vas justo. Intenta liberar unos 21 GB».
- Crítico: «Tu Mac está casi lleno: quedan 6,2 GB».

Bajo el botón: «Solo mira. Tarda unos minutos.»

---

## 4. Analizando / limpiando (`working-*`)

**Me gusta:** porcentaje, «Ya he encontrado 1,13 GB» (lo mejor de la app), «Detener» visible.

**No me gusta**
- (M) El hallazgo está en verde pequeño bajo «Explorando carpetas…»; debe ser el protagonista.
- (M) «122.500 elementos revisados» no informa al novato; el tiempo restante salta de línea vacía a texto.
- (M) Sin etapas: el porcentaje sale de saltos fijos por fase (`overallFraction`) y puede quedarse quieto mucho rato.
- (M) Detener tira todo lo encontrado, también el 1,13 GB ya localizado.
- (A) La misma pantalla se usa para comprobar la lista y para deshacer, con título «Analizando tu Mac» (B9).
- (B) Limpiando se duplica «3 de 6 elementos» y «Limpiando: 3 de 6».

**Propuesta:** titular «Ya puedes recuperar 1,1 GB»; debajo tres pasos con marca (Cachés y temporales · Tus carpetas · Comprobando). «Detener y ver lo encontrado». Al limpiar: «Borrando caché de Spotify… (1 de 3)» y «No cierres Espacio».

---

## 5. Resultados (`results-*`)

**Me gusta:** agrupar por consecuencia; solo lo seguro viene marcado; cada fila explica qué pasa; pie fijo; el grupo irreversible no tiene «Todos».

**No me gusta**
- (C) Los **simuladores con datos** caen en «Ocupa más, pero decides tú», cuya nota dice «Recuperarlo cuesta tiempo o descargas». El propio motor dice «Al borrarlo se pierden» (`SmartCleaning.swift` ~320-332, los marca `.regenerable`). Sin confirmación y con «Todos».
- (A) Sin meta: el inicio pide 21 GB y aquí hay 1,13 sin decir «te faltarán 20».
- (A) «No borrar nada» es el botón secundario y Esc: descarta el análisis. Parece tranquilizador y es destructivo para el trabajo hecho.
- (A) El titular queda fijo en 1,13 GB aunque marques 6,23 GB; abajo conviven «6 marcados · 6,23 GB» y «Liberar 6,08 GB» sin explicar los 148 MB.
- (A) El grupo más peligroso queda cortado bajo el pie: desde la primera vista no se sabe qué contiene.
- (M) Todo abierto; la suma de cada tarjeta es el total del grupo, no lo marcado.
- (M) «Ninguno»/«Todos» como enlace flotante: mejor una casilla de tres estados en la cabecera.
- (M) En ningún sitio se dice claramente que las cachés **no van a la Papelera**, se borran.
- (M) «Lista comprobada; vale hasta las 20:41»: mete prisa y no sirve. Comprobar en silencio al pulsar.
- (M) Filas sin icono de la app; la «i» es el único camino a la ruta y la vista previa. Para el desarrollador falta ruta visible, ordenar y «Siempre conservar esto».
- (M) «Qué más ocupa sitio (informe completo)» queda al final del scroll y lleva a una tercera vista de lo mismo.
- (B) «Puedes liberar» cuando aún no se ha liberado nada está bien; «Hay 4,95 GB más si decides tú» debería ser un enlace que baje a esos grupos.

**Propuesta**
- Cabecera: **«Puedes recuperar 1,1 GB ahora»** + «Se borra solo lo que las apps vuelven a crear. Tus archivos no se tocan.» + barra de meta «Tendrás 16,4 GB · para ir holgado faltan 20 GB».
- Tres bloques plegables: **Seguro (marcado)** · **Con coste (tú decides)** · **Se pierde para siempre** (simuladores con datos, Papelera, compilaciones). El tercero, con confirmación que enumere los elementos.
- El titular y la barra cambian al marcar.
- Pie: «Liberar 6,1 GB» y debajo «y mover 148 MB a la Papelera». Secundario: «Ahora no» (vuelve al inicio **conservando** los resultados).

---

## 6. Confirmación (`confirm-*`)

**Me gusta:** hoja nativa, cifra concreta, verbo explícito, Cancelar claro.

**No me gusta**
- (C) No dice **qué** hay en la Papelera ni deja abrirla.
- (M) «liberar el resto» es ambiguo: ¿qué resto, cuánto, va a la Papelera?
- (M) Solo salta con la Papelera; no con simuladores, imágenes de Docker o compilaciones.

**Propuesta**
> **¿Borrar para siempre 1,19 GB?**
> • Papelera: 43 elementos, el más grande «video.mov» [Ver]
> • Simulador «iPhone 17»: apps y datos de prueba
>
> Además se liberan 4,9 GB de cachés. Esto no se puede deshacer.
> [Borrar y liberar 6,1 GB] [Cancelar] · [Dejar la Papelera y liberar solo 4,9 GB]

---

## 7. Final y otros estados

### Hecho (`done-dark`)
**Me gusta:** la mejor pantalla: resultado medido, honestidad si macOS no refleja el espacio, Deshacer.
**No me gusta:** (A) no cierra contra la meta ni propone el siguiente paso; (M) «Has ganado» es raro para espacio; (M) si el botón prometía 1,13 y salen 1,09, explicar «medido por macOS»; (B) «Ver historial» (cápsula) y «Listo» (rectángulo) con estilos distintos; (B) ⌘Z no se anuncia junto a «Deshacer».
**Propuesta:** «**Has liberado 1,1 GB** · Ahora tienes 16,4 GB libres» + barra antes/después + «Aún faltan 20 GB: hay 5 GB que decides tú [Revisar]».
`done-light.png` no muestra «Hecho» sino la pantalla de permiso con «Consultando el disco…»: coincide con B5; repetir la captura.

### Fallo (`failed-*`)
**Me gusta:** «Tus archivos están intactos», detalle técnico plegado.
**No me gusta:** (M) «Proceso interrumpido» es frío; (M) no dice la causa ni qué cambiar antes de reintentar; (B) «Detalle técnico» queda desalineado a la izquierda del eje central.
**Texto:** «**No he podido terminar** · No se ha borrado nada. Si se repite, reinicia el Mac.» + «Copiar detalle».

### Detenido (`stopped-*`)
**Me gusta:** simple. **No me gusta:** (M) repite «Análisis detenido» en título y texto; (M) no ofrece lo ya encontrado. **Texto:** «**Has detenido el análisis** · No se ha borrado nada.» + «Ver lo encontrado (1,1 GB)».

### Nada / incompleto (`nothing-*`)
**Me gusta:** explica la causa y ofrece alternativas. **No me gusta:** (M) «Cierra apps pesadas» sin decir cuáles; (M) «Ver informe» no se entiende; (A) con el disco justo, «no hay nada seguro» es un callejón: llevar a archivos grandes con la cifra. **Texto:** «**No hay nada que borrar con seguridad** · Pero hay 7 GB en archivos grandes tuyos. [Verlos]».

---

## 8. Lo que más ocupa (`consumers-*`, `apps-*`, `files-*`)

**Me gusta:** «Solo información», explicaciones por elemento, «Abrir Claude», «≥» honesto, mapa visual, vista de apps sin usar.

**No me gusta**
- (A) Es un museo: con el disco lleno no puedes hacer nada. «desinstálala arrastrándola a la Papelera» con un botón «**Abrir**» al lado (lo contrario). Los archivos grandes solo tienen un icono de carpeta.
- (A) «Ir a Limpieza» lleva al inicio sin analizar ni señalar el elemento (`App.swift:568`): callejón, y el texto promete que la limpieza lo ofrecerá.
- (M) Mapa: solo dos colores; «Xcode y simula…» truncado; «Claude», «.colima» no dicen nada al novato. En la carpeta, la barra y el número repiten el mapa.
- (M) Mezcla idiomas y niveles: «Pictures», «Documents», «Downloads», «.colima», «CoreSimulator» (datos de ejemplo; comprobar que el motor real use el nombre localizado).
- (M) «No la abres desde hace 14 meses» afirma más de lo que se sabe; usar «No consta que la hayas abierto».
- (M) Naranja para una sugerencia parece error.
- (M) Sin total ni «resto sin explicar»: el desarrollador no puede cuadrar 229 GB.
- (B) Selector segmentado metido en una tarjeta; actualizar es solo un icono.

**Propuesta:** una sola vista «Tu disco» (fusionando el informe): barra por categorías que sume el total, lista ordenada con una acción por fila: **Mover a la Papelera** (archivos y apps del usuario, con confirmación y deshacer), **Gestionar en Fotos/Claude…**, **Añadir a la limpieza**. El mapa, como alternativa «Mapa».

## 9. Informe «Qué ocupa sitio» (`assessment-*`)

**Me gusta:** categorías claras, duplicados exactos, «Hasta dónde he podido mirar».
**No me gusta:** (M) duplica «Lo que más ocupa» con otro nombre y otra clasificación; (M) «Analizar de nuevo» dentro de un informe descarta los resultados de detrás (B3); (M) duplicados sin acción y sin decir cuánto sobra; (B) «Resto», «Contenedores» no se entienden; (B) usa `.file` y el resto `.decimal`.
**Propuesta:** eliminar la hoja y llevar su contenido a «Tu disco».

## 10. Historial (`history-*`)

**Me gusta:** tres cifras claras; la subida tras limpiar se ve; huecos honestos; umbral marcado.
**No me gusta:** (M) el pie habla de «la barra, el mínimo y el máximo» que no se ven; (M) eje sin unidad en los valores y línea naranja sin etiqueta; (M) «Qué ha crecido» (lo más útil) queda bajo el pliegue y sin acción; (B) «este mes» y «recuperado en total» sin explicar «medido»; (B) «Sin cambio» parece fallo.
**Propuesta:** orden: frase («Has recuperado 15 GB este mes; Desarrollo creció 6,4 GB») → qué ha crecido [Ver] → gráfica → limpiezas. Pie: «Un punto por día. Sin punto = Espacio no estaba abierto.»

## 11. Ajustes y widget

### Ajustes (`settings-*`)
**Me gusta:** nativo, corto, honesto sobre cuándo avisa.
**No me gusta:** (M) «Respuesta» no significa nada (mezcla háptica, Dock y barra de menús) → «Sonido y avisos» y «Dónde verlo»; (M) no hay estado del permiso ni de las notificaciones; (M) no se puede ver/gestionar lo excluido, solo «restaurar todo», y ocultar no excluye de la limpieza: el avanzado querrá «Nunca tocar»; (B) fallos de «Abrir al iniciar sesión» silenciados; (B) la opción duplicada en el menú de la app.

### Widget (`widget-*`)
**Me gusta:** limpio; cifra, veredicto y accesos directos.
**No me gusta:** (M) «Espacio justo» sale **azul** y en la app naranja; con poco espacio, naranja/rojo frente a rojo (`StorageWidget.swift:24-28`); (M) anillo, barra y leyenda repiten el mismo dato; (M) el mediano dice «Puedo liberar unos 1,13 GB» pero no es pulsable como acción evidente; (B) «Nada se elimina» aquí y «Nada se borra» en la app; (B) «Analizar y limpiar» (también Dock y barra de menús) solo analiza.

---

## 12. Bugs de comportamiento (lectura de código; reproducir)

| ID | Sev. | Bug | Referencia |
|---|---|---|---|
| B1 | C | Simulador con datos: `recoverability = .regenerable` → grupo «decide», sin confirmación, incluido en «Todos» | `SmartCleaning.swift` ~332; `HomeScreen.swift:407` |
| B2 | C | Papelera: `detach` lista el contenido **al ejecutar**; borra lo añadido después de revisar (también lo que Espacio movió antes, matando el ⌘Z) | `SmartCleaning.swift:235, 483-503` |
| B3 | A | «No borrar nada» = `cancelAction`: Esc pone `report = nil` y obliga a reanalizar | `HomeScreen.swift:371`; `App.swift:342` |
| B4 | A | Con < 10 GB (fijo, ignora el umbral de Ajustes) solo análisis dirigido; sin aviso, sin informe y sin opción de completar; puede acabar en «No hay nada seguro que limpiar» | `App.swift:248-264` |
| B5 | A | Estado inicial `accessReady = false` → se pinta «Falta un permiso» hasta que acaba `refresh()` | `App.swift:25, 313-314` |
| B6 | A | `permissions()` fija `message` («…vuelve a abrir la app», contradice «vuelve aquí») y nadie lo limpia al conceder: sustituye al texto del inicio | `App.swift:509`; `HomeScreen.swift:207, 216` |
| B7 | A | Con `executionBlocked`, `reviews = []` → título «No hay nada seguro que limpiar» (o «Análisis incompleto») sobre un mensaje de recuperación pendiente | `App.swift:302-305`; `HomeScreen.swift:189-191` |
| B8 | M | `onExitCommand` cancela el análisis con Esc desde cualquier vista, p. ej. al querer volver de Historial | `App.swift:670` |
| B9 | M | `refreshReviews()` y `undoTrash()` usan el estado `.working`: título «Analizando tu Mac»; no limpian `currentDirectory` ni `foundSoFar`, así que sale una carpeta antigua y «Ya he encontrado…» | `App.swift:355-376, 479`; `HomeScreen.swift:139, 209` |
| B10 | M | ⌘Z sin nada que deshacer (u otro contexto) pone `cleaningResult = nil` y saca de la pantalla «Hecho» | `App.swift:477-486, 929` |
| B11 | M | Escaneo lanzado desde notificación, widget, Dock o menú (`requestScan`) borra resultados y marcas sin preguntar | `App.swift:47-50, 227` |
| B12 | M | «Ir a Limpieza» solo cambia de sección; no analiza ni resalta | `App.swift:568` |
| B13 | B | Botón principal deshabilitado sin explicación cuando `executionBlocked` o mientras se recupera el diario | `HomeScreen.swift` pie de resultados |

Nota de capturas: en `results-*`, «Liberar 1,13 GB» sale gris porque en la vista previa `executionBlocked` se queda en `true`; no es un fallo de diseño, pero la captura no representa el botón real. Los iconos cruzados en `apps-*` son probablemente de los datos de ejemplo.

---

## 13. Microcopy

| Ahora | Propuesta |
|---|---|
| Falta un permiso | Dame permiso para mirar tu disco |
| Tu disco va justo | Vas justo de espacio |
| Te vendría bien liberar unos 21,45 GB… sin riesgo | Intenta liberar unos 21 GB. Primero miro; tú decides. |
| Analizar mi Mac | Buscar espacio |
| Proceso interrumpido | No he podido terminar |
| Se regenera solo | Seguro: se vuelve a crear solo |
| Ocupa más, pero decides tú | Cuesta recuperarlo |
| No se puede deshacer | Se pierde para siempre |
| Tus descargas | Tus descargas (van a la Papelera) |
| Compilaciones de Xcode | Xcode: archivos de compilación |
| No borrar nada | Ahora no |
| Borrar para siempre y liberar el resto | Borrar y liberar 6,1 GB |
| Has ganado 1,09 GB | Has liberado 1,09 GB |
| No se ha ganado espacio | macOS aún no muestra el espacio |
| Ver informe | Ver qué ocupa sitio |
| Lo que más ocupa / Qué ocupa sitio | Tu disco (un solo nombre) |
| Respuesta (Ajustes) | Sonido y avisos |
| Analizar y limpiar (Dock, menú, widget) | Buscar espacio |

## 14. Criterios de aceptación del rediseño

1. Un botón azul por pantalla y siempre es el siguiente paso.
2. Una sola cifra protagonista, redondeada, que cambia con la selección.
3. La meta se ve en inicio, resultados y final.
4. Todo lo irreversible va en un grupo propio y se confirma enumerándolo.
5. Nada que no sea borrar pierde trabajo (Esc, «Ahora no», notificaciones).
6. Ningún estado transitorio muestra un problema que no existe.
7. Un novato completa el flujo sin leer «caché», «DerivedData» ni rutas; el avanzado las tiene a un clic.
