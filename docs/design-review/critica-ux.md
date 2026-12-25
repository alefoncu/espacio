# Crítica de producto y UX — Espacio (macOS)

Rol: diseño de producto / UX. Fecha: 25-12-2026. Base: las 16 capturas reales y lectura del código. No he ejecutado la app ni modificado código. Lo marcado «(código)» es lectura de código, no observado en pantalla.

Rutas: `App.swift`, `CleaningReviewSheet.swift`, `InsightSheets.swift`, etc. están en `Sources/StorageAutopilot/`.

## 1. Veredicto

La app tiene un motor prudente y honesto, pero la interfaz no está organizada alrededor de la pregunta del usuario («¿cuánto puedo liberar y qué pierdo?»): después de analizar no muestra ninguna cifra, encadena hojas modales y termina en «Análisis terminado». La portada es un panel de indicadores (disco repetido tres veces, navegación repetida dos, estadísticas repetidas) donde la acción principal es una tarjeta más, en contra de lo que dice `CONCEPTO_DEL_PRODUCTO.md` («una única acción… sin barra lateral… ni catálogo de herramientas»). Para funcionar «como se quiere» hay que rehacer el flujo (una pantalla de resultados única, sin cadena de hojas) y corregir varias trampas de confianza; retocar tarjetas no basta.

**Conflicto a decidir por el dueño:** `CONCEPTO_DEL_PRODUCTO.md` prohíbe barra lateral y catálogo; `docs/VISUAL-DESIGN.md` los prescribe. Recomiendo seguir el concepto (§ 3).

## Recorrido actual analizar → revisar → limpiar → resultado

| Paso | Qué ocurre | Clics |
|---|---|---|
| 1 | «Analizar y limpiar» | 1 |
| 2 | Espera de minutos, sin hallazgos parciales | 0 |
| 3 | Hoja «Limpieza inteligente» (aparece sola) | 1 |
| 4 | Hoja siguiente (npm, objetos, instaladores, Descargas…), una por tipo, sin «1 de N» | 1 por hoja |
| 5 | Si algo fue a la Papelera: otra hoja para borrarlo | 1–2 |
| 6 | Hoja «Entendiendo tu almacenamiento» (informativa) | 1 («Continuar») |
| 7 | Para saber qué se limpió: buscar el mosaico «Qué se ha limpiado» | 1 |

Caso normal: 5–7 clics y 3 o más modales. Objetivo: **2 clics** (Analizar → Liberar X GB) y el resultado a la vista.

## 2. Vista por vista

### 2.1 Inicio en reposo (01)

**Me gusta**
- La cifra de espacio libre con veredicto en palabras se entiende en un segundo.
- El pie «Nada se elimina sin tu aprobación» resume bien la promesa.

**No me gusta**
- **Alto.** La acción principal es la segunda tarjeta, con un botón pequeño a la derecha. La tarjeta azul saturada (no accionable) se lleva toda la atención.
- **Alto.** Redundancia: el disco aparece 3 veces (anillo, barra con leyenda, pie de barra lateral); «Lo que más ocupa» e «Historial» 2 veces (barra lateral y «Herramientas»); 63,02 GB y 23 limpiezas se repiten en Historial.
- **Medio.** Tres formas de decir «no pasa nada»: título «Limpieza», subtítulo «Listo», tarjeta «Listo cuando quieras».
- **Medio.** «Analizar y limpiar» promete limpiar; en realidad analiza y pregunta.
- **Medio.** 15,29 GB de 245 (6 %) se rotula «Espacio justo» en azul tranquilo; no dice cuánto convendría liberar, que el concepto pide (§ Experiencia, punto 4).
- **Medio (01-inactive).** Sin foco, «Herramientas» queda como dos bloques grises con texto blanco casi ilegible.

### 2.2 Analizando (09, 10)

**Me gusta**
- Porcentaje, número de elementos, ubicación actual, tiempo restante estimado solo si es fiable, y «Detener» con Esc.

**No me gusta**
- **Alto.** No aparece nada de lo encontrado mientras corre. Con 122.500 elementos revisados no sé si hay 100 MB o 10 GB.
- **Medio.** El resto de la portada (mosaicos, estadísticas) sigue igual y compite con el progreso. El anillo superior no participa.
- **Medio (código).** «Detener» con 90 % hecho descarta todo y el botón pasa a «Continuar» (`App.swift:431`), pero «Continuar» llama a `scan()` desde cero (`App.swift:361-367`). Etiqueta falsa.
- **Alto (código).** `.onDisappear { model.shutdown() }` (`App.swift:714`) cancela al cerrar la ventana, aunque la app sigue viva en la barra de menús (`App.swift:880`). Cerrar la ventana a mitad de una limpieza la cancela.

### 2.3 Inicio tras analizar (14)

**Me gusta**
- La causa del análisis parcial está explicada en lenguaje llano.

**No me gusta**
- **Crítico.** No hay ni una cifra de lo que se puede liberar. Es el momento de máximo interés y la pantalla solo dice «Análisis terminado».
- **Crítico.** El texto dice «Cierra apps pesadas y repítelo» y no hay botón para repetir: el único es «Ver análisis…». `primaryAction()` abre la hoja siempre que exista `assessment` (`App.swift:364`); para reanalizar hay que abrirla y pulsar «Analizar de nuevo». Sigue así incluso después de limpiar.
- **Alto.** Check verde de éxito para un análisis parcial.
- **Alto (código).** Al haber análisis parcial, el subtítulo oculta cuántas decisiones hay (`App.swift:469`).
- **Alto.** «Decisiones pendientes · tu selección se ha guardado»: caduca a los 5 minutos (`App.swift:273-279`) sin avisarlo antes. No dice cuántos GB representa.
- **Medio.** El mosaico turquesa introduce un cuarto color protagonista.

### 2.4 Hoja «Limpieza inteligente» (11)

**Me gusta**
- Cada fila dice qué es, consecuencia y ruta. Lo irreversible va en rojo y sin marcar.
- El botón lleva la cifra: «Liberar 1,13 GB».

**No me gusta**
- **Crítico.** «Seleccionar todo» marca también «Vaciar la Papelera» e imágenes de Docker (`CleaningReviewSheet.swift:25-27`), y «Liberar» ejecuta sin confirmación (`:35`). Dos clics borran la Papelera para siempre.
- **Crítico (confianza).** La cabecera dice «se regeneran solos… tus documentos no se tocan» y el pie «las apps lo reconstruyen», pero la lista incluye «Vaciar la Papelera» (`Sources/StorageCore/SmartCleaning.swift:235`), que contiene documentos y no se regenera.
- **Crítico (código).** Si pasan 5 minutos leyendo y pulso «Liberar», la hoja se cierra y empieza un reanálisis completo sin explicación; se pierde la selección (`App.swift:295-297`).
- **Alto.** Tres salidas confusas: «Revisar más tarde», «Conservar», «Liberar». «Conservar» descarta la revisión y es la tecla Esc (`:113`): un Esc reflejo tira el trabajo de minutos.
- **Alto.** 12 elementos y solo caben 4; no hay agrupación por «seguro» / «con coste» / «irreversible» ni se ven los preseleccionados juntos.
- **Medio.** Los dos elementos grandes (3,76 y 1,19 GB) están desmarcados y encabezan la lista; el total marcado (1,13 GB) parece pobre sin explicar «y 4,95 GB más si decides».
- **Bajo.** Ruta completa en todas las filas: ruido.

### 2.5 Hoja «Descargas para revisar» (12)

**Me gusta**
- Nada preseleccionado; avisa de que la Papelera todavía no libera espacio.

**No me gusta**
- **Alto.** Interrumpe para decidir sobre un archivo de **4 KB**. Hace falta un umbral mínimo.
- **Alto.** Ese archivo es, por su nombre, de códigos de recuperación de una cuenta, y se ofrece para la Papelera sin advertencia. Los nombres que sugieren credenciales deben excluirse (NeverTouch).
- **Alto.** Aquí hay 1 descarga; la hoja siguiente dice «Descargas para revisar · 6» (13). Dos listas con el mismo nombre y distinto contenido.
- **Medio.** Franjas alternas vacías que parecen filas sin cargar; texto de cabecera de 4 líneas; icono de papelera azul.

### 2.6 Informe «Entendiendo tu almacenamiento» (13)

**Me gusta**
- Honesto sobre cobertura; no convierte hallazgos en permiso de borrado.

**No me gusta**
- **Crítico (arquitectura).** Es una tercera modal, informativa, que salta sola tras las decisiones. No permite actuar salvo «Mostrar en Finder» y termina en «Continuar», que no continúa a nada.
- **Alto.** Abre con un párrafo de auditoría («544 unidades protegidas… acotada por recursos, presupuesto o errores») en vez de una conclusión.
- **Alto.** Duplica «Lo que más ocupa» (grandes consumidores) y la hoja de Descargas.
- **Medio.** Cada hallazgo repite dos párrafos genéricos; el primero que se ve es `$RL4TPLV.exe` (un resto de Windows), sin explicar qué es.
- **Medio.** La distribución por categorías, lo más útil, está plegada.

### 2.7 «Qué se ha limpiado» y resultado (código)

**Me gusta**
- Separa el cambio neto medido de lo que dice cada herramienta.

**No me gusta**
- **Crítico.** No se presenta solo. Al terminar la ejecución, `presentNextReview()` abre encima la siguiente hoja o el informe (`App.swift:346`, `282-289`). El logro queda tapado y el detalle escondido en un mosaico (`App.swift:569-571`) que desaparece al reanalizar.
- **Alto.** No hay botón «Deshacer». La restauración de la Papelera solo existe en menú/⌘Z (`App.swift:923-927`).
- **Alto.** Si no se gana espacio, el titular es «0 KB de espacio libre ganado» (`App.swift:421`); lo movido a la Papelera queda en el subtítulo.
- **Bajo.** «según cada herramienta» es jerga interna (`InsightSheets.swift:19`).

### 2.8 Lo que más ocupa: carpetas y mapa (02)

**Me gusta**
- Explica en cada carpeta qué es y quién la gestiona. El mapa da una imagen inmediata.

**No me gusta**
- **Alto.** Callejón sin salida: 15 GB de Claude y 11 GB de Colima, y solo una lupa. Para Colima el texto dice que «la limpieza ofrece borrar imágenes» pero no hay enlace a ello.
- **Alto.** Dos piezas llamadas «Claude» sin distinguir; 9 de 14 piezas sin rótulo; no hay total ni relación con los 230 GB usados.
- **Medio.** El mapa mezcla apps y carpetas, y la lista «Carpetas» no incluye apps.
- **Medio.** El aviso «Solo es información…» ocupa una tarjeta propia junto al selector, en las tres pestañas.
- **Medio.** El subtítulo de ventana dice «Listo»/«Completado» (estado de la limpieza) mientras aquí se está midiendo (`App.swift:680`).
- **Medio.** No indica cuándo se midió.

### 2.9 Aplicaciones (03)

**Me gusta**
- Icono, nombre y tamaño ordenados.

**No me gusta**
- **Alto.** «Spotlight no tiene registro de cuándo la abriste» repetido en casi todas las filas. Si no hay dato, no se escribe.
- **Medio.** No hay «Desinstalar» ni indicación de cómo; no separa datos asociados de cada app.
- **Bajo.** Filas de ~85 pt: caben 7 apps.

### 2.10 Archivos grandes (04)

**Me gusta**
- Umbral declarado en el título.

**No me gusta**
- **Alto.** El único resultado es la fototeca de Fotos, descrita como «Archivo tuyo: decide tú si lo conservas». Es inútil y arriesgado: debería decir «Se gestiona desde Fotos» y ofrecer «Abrir Fotos» y la opción de optimizar almacenamiento.
- **Medio.** Pantalla vacía en un 70 %; no merece pestaña propia: cabe como filtro.

### 2.11 Hoja de carpeta (15)

**Me gusta**
- Navegación nivel a nivel, barras proporcionales, «Solo lectura» visible. Es la mejor vista de la app.

**No me gusta**
- **Medio.** Es una modal para explorar; debería ser navegación en la misma ventana con migas.
- **Medio.** `vm_bundles`, `Partitions`: sin explicación de qué son.
- **Bajo.** Sin vista previa ni menú contextual en las filas (código, `InsightSheets.swift:207-224`).

### 2.12 Historial (05, 06)

**Me gusta**
- Umbral de aviso dibujado; fechas y cantidad por limpieza, desplegables.

**No me gusta**
- **Alto.** La curva `.monotone` (`InsightSheets.swift:389-391`) inventa descensos suaves donde la app estaba cerrada (tramo 25 nov – 14 dic) y, con más de 20 líneas discontinuas, no se lee.
- **Alto.** «+0 KB» en verde: intentos sin resultado presentados como éxito.
- **Medio.** 23 filas planas, sin agrupar por mes; solo fecha, sin decir qué se limpió.
- **Medio.** Cuatro bloques de cifras redundantes («Recuperado», «Limpiezas», «Tu mes»). El frase «Buen ritmo…» no aporta.
- **Medio.** No responde a lo importante: **qué está llenando el disco** (el concepto lo pide: crecimiento repetido).
- **Bajo (código).** El total aquí suma negativos (`InsightSheets.swift:367`) y el de Inicio no (`App.swift:576`): pueden discrepar.

### 2.13 Ajustes (07)

**Me gusta**
- Corto, nativo y claro.

**No me gusta**
- **Medio.** El widget «usa siempre 10 GB» (`Experience.swift:188`) y el análisis rápido también tiene 10 GB fijos (`App.swift:197`): el ajuste no manda.
- **Bajo.** Falta estado del permiso de Acceso total al disco.
- **Bajo.** «Abrir al iniciar sesión» está duplicado en el menú de la app (`App.swift:866-876`).

### 2.14 Introducción (08)

**Me gusta**
- Tres ideas, texto directo, «Omitir».

**No me gusta**
- **Alto (código).** El permiso, imprescindible, va al final y «Empezar» no comprueba si se concedió (`Experience.swift:243-248`); no hay marca de «Concedido ✓» al volver.
- **Medio.** «Tus archivos personales solo se mueven a la Papelera» convive con «Vaciar la Papelera» en la limpieza.

### 2.15 Sin acceso, error, detenido, vacío (código)

**Me gusta**
- Cada estado tiene titular y botón propios; una denegación nunca se muestra como 0 bytes.

**No me gusta**
- **Alto.** Con ejecución bloqueada por recuperación pendiente, el mensaje explicativo se sustituye por «No hay acciones suficientemente verificadas» (`App.swift:176` → `251-252`).
- **Alto.** Con menos de 10 GB libres solo hay análisis rápido (`App.swift:197-214`); «Analizar de nuevo» repite lo mismo y el usuario no puede forzar el completo.
- **Medio.** Error: «No puedo completar el análisis con seguridad», sin causa ni detalle.
- **Medio.** Sin acceso: pide «volver a abrir la app» sin botón que la reabra.
- **Medio.** Vacío (nada que limpiar) usa el mismo check y botón que el éxito; debería mostrar qué ocupa más y llevar allí.

### 2.16 Menú de la barra y widget macOS (código)

**Me gusta**
- El menú da libre, progreso, Detener y accesos. El widget es legible y «Puedo liberar unos X» es justo el mensaje que le falta a la app.

**No me gusta**
- **Medio.** El menú no dice «hay X GB listos para liberar» ni «N decisiones pendientes», ni el último resultado.
- **Medio.** El widget pequeño/mediano abre «overview», no la revisión, aunque anuncie GB liberables.
- **Bajo.** El widget grande repite los tres destinos de la barra lateral.

## 3. Estructura de pantallas ideal

**Una ventana, una pantalla que cambia de estado.** Sin barra lateral; en la barra de herramientas, «Explorar» (⌘2) e «Historial» (⌘3) como destinos secundarios con botón Atrás; ⌘1 vuelve. Sin «Herramientas», sin «Actividad» en portada, sin hojas encadenadas.

```
REPOSO                        ANALIZANDO
      ( anillo 220 pt )             ( anillo = progreso )
       15,3 GB libres                Buscando en Cachés…
   Espacio justo · conviene       Encontrado: 4,9 GB
      liberar ~22 GB              ▸ Cachés 1,1  ▸ Docker 3,8
     [   Analizar   ]                    [ Detener ]
  Última limpieza: +710 MB ›

RESULTADOS
  Puedes liberar 1,13 GB  (+ 4,95 GB si decides)        Analizar de nuevo
  ▾ ☑ Seguro · se regenera solo            10 · 1,13 GB
  ▸ ☐ Con coste (se vuelve a descargar)     1 · 3,76 GB
  ▸ ☐ Tus archivos · van a la Papelera      1 · 4 KB
  ▸ ☐ Irreversible · Vaciar Papelera        1 · 1,19 GB
  ▸   Para que lo sepas (no se borra): Claude 15 GB, Fotos 11 GB ›
  ───────────────────────────────────────────────
  Nada se borra hasta que pulses.          [ Liberar 1,13 GB ]

HECHO
        ✓  Has ganado 1,09 GB
        Ahora tienes 16,4 GB libres
   10 elementos · ver detalle ▾
   2 quedan por decidir ›      [ Deshacer ]  [ Listo ]
```


## 4. Las 10 mejoras prioritarias

1. **Pantalla de resultados única (Crítico).** Nueva `ResultsView` en el área principal que sustituye a `CleaningReviewSheet` encadenadas y `StorageAssessmentSheet`. `List` con una `Section` plegable por riesgo (no por motor), cabecera con casilla tri-estado, número y GB; barra fija con `safeAreaInset(edge: .bottom)`. Título `.largeTitle.bold()`: «Puedes liberar X». En `AppModel`, `approveAll()` recorre `reviews` ejecutando `executeApproved` para cada una con selección, acumulando en `cleaningResult` (la suma ya existe en `App.swift:325-332`); el motor y sus aprobaciones por lote no cambian.
2. **Blindar lo irreversible (Crítico).** «Seleccionar todo» excluye `recoverability == .irreversible`; la Papelera va en su propia sección con texto «Vaciar la Papelera (no se puede deshacer)». Si está marcada, `confirmationDialog`: «¿Borrar definitivamente 1,19 GB de la Papelera?» con botón `role: .destructive`. Corregir cabecera y pie para que no digan «se regenera».
3. **Eliminar la caducidad visible (Crítico).** Si al pulsar han pasado 300 s, volver a descubrir solo las revisiones (`SmartCleaningEngine().review` y `discoverReviews(report)`), conservar la selección emparejando por `url.path`, y mostrar «He actualizado la lista; confirma de nuevo». Nunca lanzar `scan()` completo ni borrar pendientes en silencio.
4. **Resultado como destino (Crítico).** Estado `.done` en la pantalla principal (sin hoja): cifra `.system(size: 48, weight: .bold, design: .rounded)`, libre antes → después, detalle plegable (reutiliza `CleanedSummarySheet`), botón «Deshacer» si hay algo en la Papelera y «N decisiones por tomar». Si no se ganó espacio: «Movido a la Papelera: X. Vacíala para recuperar el espacio» con ese botón.
5. **Portada reducida a una acción (Alto).** Quitar `ShortcutTile`, «Actividad», `SidebarStorageFooter` y `NavigationSplitView`. `VStack(spacing: 24)` centrado, `maxWidth: 480`: anillo 220 pt sin degradado de fondo, veredicto + objetivo de liberación, botón cápsula `.controlSize(.extraLarge)` de ancho 260 «Analizar», una línea de última limpieza que abre Historial. Ventana por defecto 720×640.
6. **Botón principal coherente con el estado (Crítico).** `primaryAction` deja de priorizar `assessment` (`App.swift:364`): reposo «Analizar», resultados «Liberar X GB», parcial «Liberar X GB» + secundario «Repetir análisis», detenido «Analizar de nuevo» (no «Continuar»). Parcial = icono `exclamationmark.circle` naranja, nunca check verde.
7. **Hallazgos en vivo (Alto).** Publicar desde `scan()` un acumulado por categoría (la revisión regenerable puede calcularse primero, es la más rápida) y mostrar «Encontrado: X GB» bajo el progreso. Mover `shutdown()` fuera de `.onDisappear` a `applicationWillTerminate`.
8. **Explorar en lugar de «Lo que más ocupa» (Alto).** Una sola lista con migas (`NavigationStack`, reutilizando `FolderMeasure`), mapa arriba como resumen, filtro segmentado «Todo / Apps / Archivos». Filas de una línea + detalle solo si aporta; cada fila con su acción real: «Limpiar imágenes…», «Abrir Fotos», «Abrir Claude», «Desinstalar en Finder». Quitar el aviso repetido y la frase de Spotlight. Total: «Explicados 58 de 230 GB».
9. **Menos ruido y más verdad (Alto).** No pedir decisiones por debajo de 50 MB en total; excluir nombres de credenciales (`recovery`, `codes`, `password`, `.key`, `.pem`); una sola lista de Descargas. Historial: `.interpolationMethod(.stepEnd)` o puntos sin unir en huecos >1 h, marcas de limpieza como puntos, ocultar «+0», agrupar por mes, y añadir «Lo que más ha crecido».

Si hay que elegir un orden: 2, 3 y 6 son correcciones pequeñas y urgentes en Mac; 1, 4 y 5 son el rediseño.

## 5. Qué NO hay que cambiar

- El consentimiento explícito: nada se ejecuta sin un botón que diga cuánto.
- Lo de riesgo sin preseleccionar, y lo irreversible en rojo.
- La medición real del espacio antes/después y la distinción «Papelera ≠ espacio liberado».
- Las explicaciones por elemento (qué es, qué pasa si se borra), acortadas.
- La honestidad sobre cobertura parcial (pero en una línea con «Más información»).
- La cifra grande en SF Rounded y el veredicto con símbolo y texto, no solo color.
- La exploración de carpetas en solo lectura.
- Accesibilidad: VoiceOver, Reducir movimiento, atajos, Quick Look.
