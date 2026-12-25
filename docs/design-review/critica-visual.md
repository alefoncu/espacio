# Crítica visual de «Espacio»

Dirección de diseño visual: HIG, Liquid Glass (macOS 26+), tipografía, color, ritmo, jerarquía y consistencia. Se basa en las capturas 01–15 (modo claro) y en el código. El modo oscuro, la limpieza terminada, el menú de barra, los widgets y los estados de error o sin acceso se juzgan solo por código.

Rutas: `App.swift`, `DesignSystem.swift`, `InsightSheets.swift`, etc. están en `Sources/StorageAutopilot/`; el widget en `Sources/StorageWidget/`.

## 1. Veredicto

La base es buena (controles nativos, buena voz en los textos de seguridad, cifras rounded), pero la pantalla principal es un tablero de tarjetas de colores que compiten entre sí, donde la única acción prometida es un botón pequeño en la segunda tarjeta. Tras analizar, la app no dice cuánto puede liberar y pinta de verde un análisis incompleto, que es lo que más daña la confianza. El resto son formularios de Ajustes llenos de párrafos, rutas y frases repetidas: falta una jerarquía común (una cifra, una frase, una acción) y una sola plantilla de hoja.

## 2. Vista por vista

### 2.1 Barra lateral y marco de ventana

**Me gusta**
- `NavigationSplitView` nativo, iconos al estilo Ajustes, ⌘1/2/3 (01).
- El pie con el disco es útil fuera de la pantalla principal (02–06).

**No me gusta**
- **Alto.** En Inicio, el espacio libre aparece tres veces: anillo, «Disponible» y pie lateral (01). Ocultar el pie cuando `selection == .overview`.
- **Medio.** `CONCEPTO_DEL_PRODUCTO.md` pide una pantalla principal sin barra lateral ni catálogo de herramientas, y hay barra lateral **y** además tarjetas «Herramientas» con los mismos destinos. Como mínimo sobran las tarjetas; quitar o no la barra es decisión de producto.
- **Bajo.** La cabecera de sección «Espacio» repite el nombre de la app (`App.swift:668`).
- **Medio.** El subtítulo «Listo / Completado» es global y no informa en Historial ni en «Lo que más ocupa»; en 02 dice «Listo» mientras gira un indicador de medición (`App.swift:680`).

### 2.2 Inicio (01, 14)

**Me gusta**
- La cifra grande de espacio libre en SF Rounded y el icono real del volumen.
- El veredicto combina símbolo y texto, no solo color.
- La nota «Nada se elimina sin tu aprobación».
- Ancho máximo de 820 pt, que evita que se estire.

**No me gusta**
- **Crítico. La acción principal no domina.** «Analizar y limpiar» es un botón de ~120 × 28 pt arrinconado a la derecha de la segunda tarjeta. La tarjeta azul del disco (~205 pt de alto) y las dos tarjetas morada y naranja pesan mucho más (01; `App.swift:556-587`).
- **Crítico. El color no significa nada.** En una pantalla conviven azul→índigo, azul claro, morado, naranja, verde y, tras analizar, turquesa y otro verde (14). El naranja es a la vez «Historial», aviso y poco espacio; `docs/VISUAL-DESIGN.md` reserva el naranja para avisos.
- **Alto. Ventana sin foco ilegible.** Las tarjetas «Lo que más ocupa» e «Historial» se vuelven gris claro con texto blanco (01-inactive, 10). El cristal pierde el tinte y no hay relleno debajo (`DesignSystem.swift:134-136, 327`); el hero sí lo tiene y aguanta.
- **Alto. Dos gráficos con lecturas opuestas.** El anillo representa lo **libre** (6 %, parece un spinner o un fallo, con una sombra que lo convierte en una «pastilla») y la barra contigua representa lo **usado** (94 %) (`DesignSystem.swift:251, 279-285`).
- **Medio.** La cápsula de cristal «Espacio justo» parece un botón (`DesignSystem.swift:274-277`). Además, «justo» sigue en azul: el estado solo cambia de color por debajo del umbral.
- **Medio.** «Listo cuando quieras» es el titular más destacado y no aporta información (`App.swift:425`).
- **Medio.** «Actividad» presume de 63,02 GB acumulados (cuatro veces el espacio libre actual) y «+710,5 MB» en azul como si fuera un enlace (01).
- **Medio.** Radios y márgenes sin sistema: 8, 10, 14, 18, 20, 22 y 26 pt; paddings 16/18/20/22/24; separaciones 14/18 más `padding(.top, 6/8)`.
- **Medio.** «Analizar y limpiar» y «Ver análisis…» se ven como rectángulos redondeados y «Detener» como cápsula (01, 14, 09), aunque el código pide cápsula en los tres (`App.swift:527, 532`).

### 2.3 Analizando (09, 10)

**Me gusta**
- Nombre humano de la zona («Caché de aplicaciones»), contador, porcentaje y «Detener» visible.
- El progreso ocurre en el mismo sitio donde se pulsó.

**No me gusta**
- **Alto.** El estado más importante del momento sigue siendo secundario: el hero estático (que no cambia) ocupa el primer puesto y abajo siguen tarjetas, actividad y nota.
- **Medio.** No muestra lo encontrado hasta ahora («2,1 GB recuperables…»), que es lo que sostiene la espera.
- **Medio.** La tarjeta crece ~50 pt al empezar y empuja toda la página (01 frente a 09).
- **Bajo.** El tiempo restante desaparece tras 20 s sin avance (`App.swift:439`); mejor sustituirlo por «Calculando…» para que no salte la línea.

### 2.4 Análisis terminado (14)

**Me gusta**
- La causa de la parcialidad está explicada en lenguaje llano y con remedio.
- Las decisiones aplazadas se conservan y se ofrecen.

**No me gusta**
- **Crítico. Verde y check para un análisis parcial.** «Análisis terminado» ✓ sobre «Análisis parcial: … repítelo» (14; `App.swift:476-482`: `complete` ignora `report.truncated`). El botón ofrecido tampoco es repetirlo.
- **Crítico. Falta la recompensa.** No hay ninguna cifra de «puedes liberar X». El botón azul lleva a un informe («Ver análisis…», `App.swift:432`), no a liberar espacio.
- **Alto.** «Decisiones pendientes» es un bloque turquesa gigante, sin bytes, más llamativo que el resultado (14; `App.swift:561-564`).
- **Alto (código).** Si la limpieza gana 0 bytes, el titular es «0 KB de espacio libre ganado» con check verde (`App.swift:421`).
- **Alto (código).** Tras detener, el botón dice «Continuar» pero llama a `scan()`, que empieza de cero (`App.swift:365, 431`).

### 2.5 Sin acceso, error y detenido (solo código)

**Me gusta**
- Candado y pausa distinguibles; los textos aseguran que los archivos se conservan.
- En «Lo que más ocupa», `ContentUnavailableView` con botón (`InsightSheets.swift:289-300`).

**No me gusta**
- **Alto.** «Sin acceso» es la misma tarjeta pequeña que el estado normal, sin pasos ni ilustración, rodeada de hero y tarjetas que no sirven sin permiso. Debe ocupar la pantalla.
- **Medio.** El error genérico («No puedo completar el análisis con seguridad») no dice la causa ni qué hacer (`App.swift:257`).

### 2.6 Lo que más ocupa: Carpetas y mapa (02)

**Me gusta**
- El treemap da una lectura inmediata y abre carpetas.
- Iconos reales del Finder y explicación humana de qué es cada carpeta.

**No me gusta**
- **Alto.** 8 de las 14 piezas están mudas (sin nombre ni cifra) y hay dos «Claude» indistinguibles. La opacidad hasta 0,5 debilita el contraste del texto blanco (`InsightSheets.swift:149-158`). Agrupar las pequeñas en «Otros».
- **Alto.** Filas de ~70 pt con nombre, dos líneas de nota y la ruta completa en gris casi invisible; solo caben cuatro. El tamaño, el dato clave, va en gris secundario y sin barra comparativa (`InsightSheets.swift:267-281`).
- **Medio.** El selector segmentado y el aviso viven dentro de una caja de formulario (una tarjeta que envuelve un control) y gastan ~190 pt antes del contenido.
- **Medio.** La leyenda coloreada parece dos enlaces (`InsightSheets.swift:320-323`).
- **Medio.** La lupa (`magnifyingglass.circle.fill`) se lee como «buscar», no como «Mostrar en Finder».

### 2.7 Aplicaciones (03)

**Me gusta**
- Lista ordenada por tamaño, con icono.

**No me gusta**
- **Alto.** «Spotlight no tiene registro de cuándo la abriste por última vez» se repite en casi todas las filas: es ruido, jerga y hace parecer que la app falla. Sin dato, no mostrar nada.
- **Medio.** La ruta `/Applications/X.app` no aporta nada.

### 2.8 Archivos grandes (04)

**Me gusta**
- Una fila clara, con fecha.

**No me gusta**
- **Alto.** La fototeca entera aparece como «archivo» con «Archivo tuyo: decide tú si lo conservas». Es una biblioteca protegida; la frase invita a borrarla (`InsightSheets.swift:338-339`). Poner candado, «Biblioteca de Fotos · gestiónala desde Fotos».
- **Bajo.** Una sola fila y el 70 % vacío, sin explicar qué se ha revisado ni el umbral.

### 2.9 Historial (05, 06)

**Me gusta**
- Gráfica con umbral y selección con cursor; la idea de «Tu mes»; cada limpieza se despliega.

**No me gusta**
- **Crítico. La gráfica inventa datos.** `.monotone` sobre muestras irregulares dibuja curvas suaves durante días sin registro (26 nov–14 dic) y formas de «aleta» que no ocurrieron (05; `InsightSheets.swift:386-391`). Usar líneas rectas o escalonadas y cortar la serie en los huecos.
- **Alto.** ~23 líneas verticales discontinuas tapan la serie y necesitan un párrafo para explicarse (`InsightSheets.swift:399-401, 441`).
- **Alto.** 23 filas iguales «fecha … +X» en verde negrita, incluidas tres «+0 KB» celebradas en verde (06; `InsightSheets.swift:468`). Sin agrupar por mes ni resumen de qué se limpió.
- **Medio.** Las dos estadísticas son tarjetas de cristal dentro de una caja de formulario: tarjeta en tarjeta (05; `InsightSheets.swift:426-433`).
- **Medio.** Pies de sección alineados a la derecha en varias líneas, difíciles de leer (05, 07).

### 2.10 Ajustes (07)

**Me gusta**
- Es la vista más nativa: agrupada, corta y con controles correctos.

**No me gusta**
- **Medio.** Pies multilínea alineados a la derecha.
- **Medio.** «El widget de escritorio usa siempre 10 GB» confiesa una incoherencia (`StorageWidget.swift:15`); hay que arreglarla, no anunciarla.
- **Bajo.** Dock y barra de menús están bajo «Respuesta»; son «General». «Elementos ocultos: 0» con botón desactivado puede ocultarse.

### 2.11 Introducción (08)

**Me gusta**
- Tres pasos, texto honesto, permiso explicado y omitible.

**No me gusta**
- **Medio.** Círculo dentro de círculo dentro de círculo: `magnifyingglass.circle.fill` sobre otro `Circle` (`Experience.swift:218, 228-231`). Usar `magnifyingglass`.
- **Bajo.** No hay «Atrás» ni se usa el icono de la app en la primera página.

### 2.12 Revisión «Limpieza inteligente» (11)

**Me gusta**
- Recuento y bytes seleccionados en vivo; el botón dice «Liberar 1,13 GB».
- Lo arriesgado viene desmarcado y la Papelera avisa en rojo.

**No me gusta**
- **Crítico. Lo seleccionado casi no se ve.** Las dos primeras filas, las mayores, están desmarcadas; de 12 elementos caben menos de 4 y el cuarto se corta. El usuario aprueba 10 cosas habiendo visto 2 (11; `CleaningReviewSheet.swift:75-102`). Separar en dos secciones.
- **Alto.** El pie dice «Las apps lo reconstruyen cuando lo necesitan» para todo el lote, incluida «Vaciar la Papelera», que no se reconstruye (`CleaningReviewSheet.swift:21`).
- **Medio.** Cabecera de tres líneas, motivos de hasta tres líneas y ruta en `.tertiary`: un muro de texto. «He descartado…» cambia a primera persona.
- **Bajo.** La cebra del `List` se lee como filas seleccionadas.

### 2.13 Revisión de Descargas (12)

**Me gusta**
- Nada marcado por defecto; el botón desactivado es coherente; explica que la Papelera no libera espacio.

**No me gusta**
- **Alto.** Un archivo de códigos de recuperación se ofrece como una descarga más, sin advertencia. Los nombres que parezcan credenciales deben excluirse o llevar candado y aviso.
- **Alto.** Una fila real y cinco franjas vacías de relleno en 280 pt: parece contenido sin cargar (`CleaningReviewSheet.swift:102`). Ajustar la altura al número de filas.
- **Medio.** Cabecera de tres líneas que repite el pie; «Seleccionar todo» y «0 de 1 · 0 KB» sobran con un elemento. El icono de papelera predispone a borrar.

### 2.14 Informe de análisis (13)

**Me gusta**
- Honestidad («grande o antiguo no demuestra que sea basura») y acceso a Finder.

**No me gusta**
- **Crítico. Lo primero es un párrafo técnico**: «unidades protegidas», «presupuesto», «recorrido limitado». Ninguna cifra destacada ni resumen (13; `StorageAssessmentSheet.swift:23-24`).
- **Alto.** Cada hallazgo ocupa ~260 pt (motivo, recomendación, «Ubicación», enlace): se ve uno. La recomendación, en texto primario, pesa más que el nombre (`:41-60`).
- **Alto.** La distribución por categorías, lo más útil, está plegada.
- **Medio.** «Entendiendo tu almacenamiento» suena a que aún trabaja; «Continuar» no dice adónde.

### 2.15 Hoja de carpeta (15)

**Me gusta**
- La mejor vista de la app: una fila, un dato, barra y cifra; navegación nivel a nivel y «Solo lectura».

**No me gusta**
- **Alto.** Las barras tienen longitudes de pista distintas porque la columna de tamaño no es fija, así que no se pueden comparar (15; `InsightSheets.swift:214-219`).
- **Alto (código).** «Está vacía o no se puede leer» mezcla dos estados, contra el concepto de producto; y una medición cortada por los 12 s o 60 000 archivos se muestra como exacta, sin «≥» (`InsightSheets.swift:92-123, 205`).
- **Medio.** Falta el total de la carpeta en la cabecera; la ruta completa ocupa el subtítulo.
- **Medio.** Ancho 560 frente a 600 y 660 de las otras hojas, y otro estilo de icono de cabecera.

### 2.16 «Qué se ha limpiado» (solo código)

**Me gusta**
- Enseña lo medido frente a lo declarado por las herramientas y el detalle ordenado.

**No me gusta**
- **Alto.** El logro es un subtítulo `.callout`, seguido de un párrafo sobre APFS; no hay cifra protagonista (`InsightSheets.swift:16-21`).
- **Alto.** No se presenta solo al terminar: hay que pulsar una tarjeta verde entre las «Herramientas» (`App.swift:569-571`; nada pone `showCleaned = true` al acabar).
- **Bajo.** Cierra con «OK»; otras hojas usan «Cerrar», «Continuar» o «Listo».

### 2.17 Menú de la barra (solo código)

**Me gusta**
- Menú nativo breve con la acción principal arriba.

**No me gusta**
- **Medio.** Sin veredicto ni icono distinto con poco espacio; la cifra es un texto desactivado (`Experience.swift:262-297`). Añadir «Queda poco espacio» y `exclamationmark.triangle` en la etiqueta.

### 2.18 Widgets del Mac (solo código)

**Me gusta**
- Colores semánticos, claro/oscuro, `widgetAccentable`; el pequeño es claro y el grande tiene accesos útiles.

**No me gusta**
- **Medio.** Umbral fijo de 10 GB (`StorageWidget.swift:15`).
- **Medio.** El mediano apila volumen, cápsula, barra, leyenda y sugerencia: riesgo de recorte, sin verificar (`:163-195`). Quitar capacidad o leyenda.
- **Medio.** Otro lenguaje que la app (fondo de ventana con velo frente a hero saturado). Prefiero el del widget: llevarlo a la app.

## 3. Las 10 mejoras prioritarias (en orden)

### 1. Inicio con un solo héroe
Fundir `StorageMeter` y `cleaningCard` en una columna centrada (máx. 560 pt), sin fondo saturado:
- Anillo de 220 pt, línea de 16, que represente lo **usado**; dentro, cifra libre a 48 pt `.bold` rounded y «libres de 245 GB».
- Debajo, veredicto como `Label` sin cápsula, coloreado solo si es aviso.
- Botón `.glassProminent`, `.controlSize(.extraLarge)` (con `#available`), ancho 280 pt, «Analizar y limpiar».
- Una línea `.footnote`: «Nada se elimina sin tu aprobación».
- Eliminar las tarjetas «Herramientas», la barra usado/disponible y «Actividad»; dejar una fila: «Última limpieza: 710,5 MB · la semana pasada ›».
- Espaciado vertical: 24 entre bloques, 8 dentro.

### 2. Estado «resultado» con cifra y acción
Mismo héroe tras analizar: «Puedes liberar **1,13 GB**» (48 pt) y botón «Revisar y liberar…». Debajo, lista agrupada de hasta tres filas: «Sin riesgo · 1,13 GB», «Requiere tu decisión · 4,95 GB (2)», «Informe completo ›». Sustituye la tarjeta turquesa. Calcular las cifras a partir de `reviews` y `pendingReviews`.

### 3. Estados honestos
- Parcial: `exclamationmark.circle.fill` naranja, «Análisis incompleto», botón secundario «Repetir análisis». Añadir `report?.truncated` a `symbol`, `headline` y `actionTitle`.
- 0 bytes: icono neutro, «No se ha ganado espacio» y el motivo.
- Detenido: «Analizar de nuevo», no «Continuar».
- Historial: «+0 KB» → «Sin cambio» en `.secondary`.
- Carpeta: distinguir `vacía` / `sin permiso` (con `lock.fill`) y marcar «≥» si se cortó.

### 4. Reglas de color
- Acento: acciones y selección. Verde: ganancia **medida**. Naranja: aviso. Rojo: irreversible o crítico.
- Color de categoría solo en los iconos de la barra lateral y en el treemap.
- `AmbientBackdrop` solo en Inicio, opacidad máx. 0,10.
- Cristal solo en controles y elementos flotantes; el contenido va sobre `.background.secondary` (esto arregla además la ventana sin foco). Si se conserva algún `ColorGlass`, poner relleno opaco debajo.

### 5. Hoja de revisión que se entienda de un vistazo
- Ancho 600, alto `min(filas × 44 + cabeceras, 440)`.
- Secciones «Se liberará (10) · 1,13 GB» primero y «Decide tú (2) · 4,95 GB» después.
- Fila de 44 pt: casilla, nombre, una línea de consecuencia («Se vuelve a descargar»), tamaño a la derecha en primario. Ruta y explicación larga en `.help` y en un botón `info.circle` con popover.
- Cabecera de una línea; el pie cambia según lo marcado (rojo si incluye algo irreversible).
- Nombres que coincidan con patrones de credenciales (recovery, password, key, `.pem`): excluir o marcar con candado.

### 6. «Resultado del análisis» en lugar del informe
- Título «Resultado del análisis».
- Arriba: barra apilada por categorías (12 pt de alto) con leyenda.
- Cobertura en una línea: «467.712 elementos · parcial ⓘ», con el texto largo en popover.
- Hallazgos como filas de 44 pt (icono, nombre, motivo corto, tamaño); al expandir: recomendación, rutas, «Mostrar en Finder». Máximo 5 por grupo y «Ver todos».
- Botón «Cerrar» (o «Listo»).

### 7. Listas de «Lo que más ocupa» como la hoja de carpeta
- `Picker` segmentado en la barra de herramientas (`ToolbarItem(placement: .principal)`), fuera del `Form`.
- Aviso «solo lectura» como pie de una línea.
- Fila de 48 pt: icono 28, nombre + una nota opcional de una línea, barra de 120 pt relativa al mayor, tamaño `.body` primario en columna fija de 90 pt, `folder` en `hover` para Finder.
- Quitar rutas visibles (`.help(url.path)`) y la frase de Spotlight.
- Treemap: máximo 8 piezas + «Otros», altura 260, todas etiquetadas, sin degradar opacidad por debajo de 0,75.
- Fototeca y bibliotecas: `lock.shield` y «Se gestiona desde Fotos».

### 8. Historial legible
- `LineMark` con `.interpolationMethod(.stepEnd)` (o `.linear`) y `series:` distinta tras huecos de más de 30 min.
- Limpiezas como `PointMark` en el eje inferior en vez de `RuleMark`; leyenda con `.chartLegend`; selector 7 d / 30 d / Todo.
- Estadísticas sin cajas anidadas: tres cifras en una fila, fuera del `Form`.
- Limpiezas agrupadas por mes (`Section` con total), las 5 últimas visibles; cifra en primario y sin «+».
- Pies con `.frame(maxWidth: .infinity, alignment: .leading)` (también en Ajustes).

### 9. Una plantilla de hoja y un vocabulario
`SheetScaffold(symbol:title:subtitle:content:footer:)`: ancho 600, márgenes 20, icono 28 pt jerárquico, subtítulo de una o dos líneas, pie con `Divider` y botón principal a la derecha. Aplicarla a las cinco hojas. Verbos: «Cerrar» para lectura, «Cancelar» + verbo concreto para decidir. Una sola forma de botón. En la hoja de carpeta, columna de tamaño `.frame(width: 84, alignment: .trailing)` y total en la cabecera.

### 10. Cierre con recompensa y tokens
- Al terminar una limpieza, presentar `CleanedSummarySheet` automáticamente: cifra medida a 48 pt, «liberados», antes → después, lista debajo y APFS en un popover. Si es 0, versión neutra.
- En `AppTheme`: espaciado 4/8/16/24/32; radios 8 (fila), 12 (grupo), 20 (héroe); tipografías `figure` (48), `title2`, `body`, `callout`, `caption`, sin tamaños sueltos.
- Unificar el umbral de la app y el widget.

## 4. Lo que NO hay que cambiar

- La estructura nativa: `NavigationSplitView`, ventana unificada, atajos, menús del Dock y de la barra.
- SF Pro y SF Rounded para cifras grandes, con dígitos tabulares y transición numérica.
- El botón con la cifra concreta («Liberar 1,13 GB») y el recuento en vivo.
- La política visible: nada marcado por defecto en lo personal, rojo para lo irreversible, «Revisar más tarde», «Solo lectura».
- La voz honesta: causa de un análisis parcial, «antiguo no significa basura», aumento **medido** frente a estimado.
- La hoja de carpeta como patrón de lista (tras alinear las barras).
- El treemap con navegación, Quick Look, menú contextual y arrastre.
- Accesibilidad ya resuelta: Reducir movimiento y transparencia, Aumentar contraste, Diferenciar sin color, etiquetas de VoiceOver.
- La estructura de Ajustes, la brevedad de la introducción.

**Pendiente de verificar en la app:** modo oscuro, ventana mínima (680 × 480), Dynamic Type, estado de poco espacio, resumen tras limpiar, widgets y menú de barra. En las capturas 11–13 la ventana no tenía el foco, así que no juzgo el aspecto del botón principal de esas hojas.
