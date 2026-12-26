# Crítica HIG macOS 26/27 y accesibilidad — Espacio (v2)

Base: capturas `shots/before` (claro y oscuro) y lectura de `Sources/StorageAutopilot` y `Sources/StorageWidget`. No se ha modificado código ni probado la app en vivo (ni VoiceOver ni teclado reales).

Severidad: **P0** grave (confunde, pierde trabajo o no se puede leer) · **P1** importante · **P2** pulido.
Contrastes: medidos sobre los píxeles de las capturas, aproximados. Mínimo para texto normal: 4,5:1.

## 0. Diagnóstico: por qué no convence

1. **Es una sola columna centrada con un anillo gigante.** Inicio, acceso, fallo, detenido e incompleto son casi la misma imagen: cambia un título de 17 pt. El anillo (232 pt) repite un dato que no cambia mientras el problema real queda en letra pequeña gris.
2. **Las cifras no cuentan una historia.** «Libera unos 21,45 GB» → «Puedes liberar 1,13 GB» → «6 marcados · 6,23 GB» → botón «Liberar 6,08 GB» → diálogo «1,19 GB». Nunca se dice cuánto quedará libre ni si se alcanza el objetivo.
3. **Tres lenguajes de datos** (tarjetas propias en resultados, `Form` de Ajustes en consumo e historial, hoja de informe) para el mismo asunto.
4. **Apenas hay identidad ni material.** Grises planos, azul de sistema y formularios. Los botones mezclan cápsula y rectángulo.

### Dirección propuesta
- **Componente de disco único: barra de almacenamiento segmentada** (como Ajustes › General › Almacenamiento): Usado por categoría · Liberable (rayado) · Libre, con marca en el 15 %. Con Swift Charts (`BarMark` apilado, `.chartForegroundStyleScale`) y leyenda con símbolo y texto. Sirve en inicio, resultados (se actualiza al marcar), hecho (antes/después), widget y menú.
- **Inicio en dos zonas:** arriba veredicto + cifra + barra + acción; abajo 2–3 filas útiles (lo que más ocupa, última limpieza, qué ha crecido). Se rellena el 25–40 % inferior hoy vacío.
- **Liquid Glass solo en la capa de control** (toolbar, barra inferior de resultados), no en el contenido. En macOS 26+: `safeAreaBar(edge: .bottom)`, `GlassEffectContainer`, `ToolbarSpacer`, `.scrollEdgeEffectStyle(.soft, for: .top)`, siempre tras `#available`.
- **Una sola forma de botón:** `.borderedProminent`/`.glassProminent` con `.buttonBorderShape(.capsule)` y `.controlSize(.large)` en toda la app.
- **Estados sin anillo** (acceso, fallo, detenido): `ContentUnavailableView { Label(…) } description: {…} actions: {…}`.

## 1. Transversal

### Me gusta
- Colores semánticos, SF Pro, modo oscuro correcto, cifras con `monospacedDigit()`.
- Una ventana y una tarea principal; ⌘1/2/3; menú del Dock; anuncios a VoiceOver al terminar (`AccessibilityNotification.Announcement`); menú contextual y `accessibilityAction` en filas.
- Tono honesto y orientado a la consecuencia («Las páginas cargarán algo más despacio»).

### No me gusta
| Sev. | Problema | Propuesta |
|---|---|---|
| P0 | `.secondary` en 11–12 pt queda en ≈3,85:1 en claro (notas, pies, «libres de 245 GB»). | Texto informativo ≥ `.callout`; con `@Environment(\.colorSchemeContrast)` subir a `.primary.opacity(0.75)`. Reservar `.secondary` para metadatos prescindibles. |
| P0 | Texto coloreado como mensaje: verde 1,9:1, naranja 2,0:1, rojo 3,5:1 (claro). | Texto en `.primary`; el color solo en el icono SF Symbol (`Label` con `.foregroundStyle` en el icono). |
| P1 | No hay orden de menú para Analizar, Detener, Liberar ni Medir de nuevo. | `CommandMenu("Disco")` con `keyboardShortcut("r")`, `"."`, `.delete`; estado con `.disabled` vía `FocusedValue`. |
| P1 | ⌘Z sustituye todo `.undoRedo` (desaparece Rehacer; el ítem está siempre activo). | `UndoManager` + `registerUndo` con `setActionName`; o desactivar el ítem cuando no haya lote. |
| P1 | Objetivos de clic pequeños: chevron 20×20, ⓘ y carpeta ≈16 pt. | `.frame(width: 28, height: 28).contentShape(Rectangle())`. |
| P2 | Botones de la toolbar con texto e icono gris tenue: parecen desactivados (≈4:1 en oscuro) y compiten con el título. | Solo icono con `.help`, `ToolbarItemGroup(placement: .primaryAction)`, sin fondo propio; `.navigationSubtitle` con el estado. |
| P2 | Títulos sin rasgo de encabezado; tamaños fijos `.system(size: 30/32/40)`. | `.accessibilityAddTraits(.isHeader)`; `.largeTitle.weight(.bold)` con `.fontDesign(.rounded)`. |
| P2 | `.animation(.smooth…)` y `offset` de pestañas en `ConsumersView` no respetan Reducir movimiento. | `animation(reduceMotion ? nil : …)`. |
| P2 | `docs/VISUAL-DESIGN.md` describe tarjetas, degradados e iOS que ya no existen. | Reescribir con la dirección que se apruebe. |

## 2. Introducción
**Me gusta:** tres pasos, privacidad y permiso explicados antes de pedirlo, «Omitir».
**No me gusta**
- P1 · Sin «Atrás»; puntos no pulsables; «Omitir» salta la explicación del permiso. → Botón «Atrás», o una sola hoja con tres filas icono+título+texto (patrón «Bienvenida» de Apple) y un «Continuar».
- P2 · Icono genérico (círculo azul con lupa): no presenta la app. → `Image(nsImage: NSApp.applicationIconImage)` y `.symbolEffect` discreto por paso.
- P2 · Párrafo centrado gris de 3 líneas. → Alinear a la izquierda dentro de las filas.

## 3. Inicio (holgado / justo / poco espacio)
**Me gusta:** cifra libre muy legible; veredicto con símbolo de forma distinta (no solo color); un botón claro; «Nada se borra sin tu permiso»; el anillo tiene etiqueta y valor para VoiceOver.
**No me gusta**
- P1 · El color del anillo pinta lo **usado** y la cifra es lo **libre**: casi todo naranja/rojo alrededor de «libre» se lee al revés. → Barra segmentada (§0).
- P1 · «Justo» y «poco» solo difieren en tono e icono; la pantalla es idéntica. → En «poco», titular con la consecuencia («Faltan 30 GB para trabajar con holgura») y tinte en la tarjeta de estado.
- P1 · «unos 21,45 GB»: falsa precisión. → «unos 21 GB».
- P2 · «Última limpieza» parece texto, no botón (`.plain` + `.secondary`). → Fila dentro de `GroupBox` con chevron y `rowHover`.
- P2 · Gran vacío inferior.

## 4. Analizando / limpiando
**Me gusta:** porcentaje grande, hallazgo anticipado, contador, «Detener» con Esc.
**No me gusta**
- P0 · «Ya he encontrado…» en verde: 1,93:1 en claro. → `.primary` + icono verde.
- P1 · «42 % analizando» + «Analizando tu Mac» + «Explorando carpetas…»: tres veces lo mismo. → Título, `ProgressView(value:)` lineal con `currentValueLabel` (carpeta y tiempo restante).
- P2 · Sin fases ni sensación de avance cuando el porcentaje se para. → Lista de fases con `checkmark`/`ProgressView`, y las categorías encontradas apareciendo en la barra segmentada.

## 5. Resultados (la pantalla clave)
**Me gusta:** agrupar por riesgo; solo lo regenerable viene marcado; consecuencia por fila; sin «Todos» en lo irreversible; validez de la lista; barra inferior fija.
**No me gusta**
- P0 · **Cifras contradictorias:** pie «6 marcados · 6,23 GB», botón «Liberar 6,08 GB» (las descargas no liberan), titular fijo «1,13 GB». → Una sola fuente: titular vivo «Liberarás 6,08 GB · quedarán 21,4 GB» y debajo «+148 MB a la Papelera»; `.contentTransition(.numericText())`.
- P0 · **Esc = «No borrar nada»** y `discardResults()` elimina resultados, informe y análisis: un toque pierde minutos de trabajo. → Quitar `.keyboardShortcut(.cancelAction)`; renombrar «Descartar análisis» o conservar el resultado y poder volver a él.
- P1 · Intro lanza «Liberar» sin confirmación para lo regenerable. → Confirmación breve con recuento, o quitar `.defaultAction`.
- P1 · Rejilla desalineada: casilla a la izquierda de la columna del icono de grupo; los `Divider` sangrados no coinciden con el texto. → `List` + `Section(isExpanded:)`, o columnas fijas (casilla 20 · icono 24 · texto).
- P1 · No hay casilla de grupo con estado mixto; «Ninguno/Todos» es un enlace ambiguo; la cabecera no pliega al pulsarla. → `Toggle(sources: …, isOn: \.isOn)` en la cabecera; `DisclosureGroup`.
- P1 · Teclado: filas con `keys: false`; no hay flechas, ni barra espaciadora para Vista previa. → `List(selection:)`, `.onKeyPress(.space)`, `quickLookPreview`.
- P1 · La cuarta categoría queda cortada tras la barra; no hay resumen. → Barra segmentada con las 4 categorías arriba, pulsable para saltar (`ScrollViewReader`).
- P2 · Explicaciones `lineLimit(1)` en 11–12 pt. → `lineLimit(2)`.
- P2 · `executionBlocked` deshabilita «Liberar» sin explicación visible (en las capturas es efecto de los datos de ejemplo). → Mostrar `message` como aviso en `ResultsView`.

## 6. Confirmación irreversible
**Me gusta:** `confirmationDialog` nativo, rol destructivo, cantidad en el título.
**No me gusta**
- P1 · «Borrar para siempre y liberar el resto» mezcla dos acciones y no enumera qué se vacía. → `.alert` con «Se vaciarán 1,19 GB de la Papelera (N elementos). Además se liberarán 4,89 GB.»; botones «Borrar y liberar», «Liberar sin vaciar la Papelera», «Cancelar». Añadir `.dialogIcon` / `.dialogSeverity(.critical)`.
- P2 · El botón destructivo se ve en ≈2:1 en la captura; es estilo del sistema (probablemente por ventana inactiva). Comprobar en vivo con Aumentar contraste.

## 7. Terminado
**Me gusta:** «Has ganado 1,09 GB» y el nuevo total; «Deshacer» junto a lo movido; detalle plegado.
**No me gusta**
- P1 · La captura `done-light` muestra «Falta un permiso», anillo «—» y toolbar apagada, no «Hecho». Puede ser del capturador o un parpadeo real de `.access` mientras `checkingAccess`: reproducir. → No devolver `.access` hasta terminar la comprobación; mostrar un estado neutro.
- P2 · Una tarjeta grande para una sola línea plegada; «Ver historial» (cápsula) y «Listo» (rectángulo) no casan. → Lista abierta si ≤ 5 elementos; forma única.
- P2 · Sin antes/después. → Barra segmentada animada; `.symbolEffect(.bounce, value:)` (respetando Reducir movimiento).

## 8. Nada / incompleto, fallo, detenido, permiso
**Me gusta:** causa concreta y salida; «Tus archivos están intactos»; el permiso explica la ruta.
**No me gusta**
- P1 · El anillo de 232 pt domina un estado de error y empuja el mensaje abajo. → `ContentUnavailableView`.
- P1 · Permiso: la ruta va en un párrafo gris. → Pasos numerados 1-2-3 y «Esperando el permiso…» con `ProgressView().controlSize(.small)`.
- P2 · «Detalle técnico» queda alineado a la izquierda en una pantalla centrada. → Centrarlo u `Button("Copiar detalle")`.
- P2 · «Análisis detenido» repetido como título y cuerpo. → Cuerpo: «Tus archivos se han conservado.»
- P2 · Enlaces «Ver lo que más ocupa / Ver informe» con dos destinos casi iguales (ver §10).

## 9. Lo que más ocupa (Carpetas, Apps, Archivos)
**Me gusta:** treemap con foco de teclado, etiqueta, pista y refuerzo con Diferenciar sin color; detalle al pasar/enfocar; «Solo lectura»; fechas y «hace 14 meses».
**No me gusta**
- P0 · Aviso naranja de apps sin usar: 2,0:1 y tres líneas. → Columna «Última apertura» en `.primary` + icono `clock.badge.exclamationmark` naranja.
- P1 · `Form` agrupado para datos tabulares: sin ordenar, seleccionar ni buscar; la barra y los botones cambian de columna entre pestañas. → `Table(rows, selection:, sortOrder:)` con columnas Nombre · Tamaño · Uso; `.searchable`; `.contextMenu(forSelectionType:primaryAction:)`; `quickLookPreview`.
- P1 · Selector segmentado encerrado en una tarjeta. → `ToolbarItem(placement: .principal) { Picker(…).pickerStyle(.segmented) }`.
- P1 · Treemap: apps vs carpetas solo por color (≈1,2:1 entre morado y azul); leyenda en texto de color 3,0–3,7:1 y con otro morado que las teselas; solo 8 elementos, sin «Resto», así que las proporciones no son del disco; «Xcode y simula…» junto a «Xcode». → Símbolo siempre visible; leyenda `.primary` con cuadrado del mismo color; tesela «Otros»; `minimumScaleFactor`.
- P2 · El resaltado de hover en acento parece una selección. → `Color.primary.opacity(0.05)`; la selección, la de `Table`.
- P2 · Acciones con anchos y verbos dispares («Abrir», «Abrir Claude», «Ir a Limpieza»). → Menú `…` + acción primaria por doble clic.
- Nota: los iconos cruzados (GarageBand con el de Mail) son de los datos de ejemplo.

## 10. Hoja «Qué ocupa sitio»
**Me gusta:** barras ordenadas con valor; declara el alcance; duplicados con nº de copias; fila agrupada para VoiceOver.
**No me gusta**
- P1 · Duplica «Lo que más ocupa» con otras categorías, nombre y estilo. → Integrar como pestañas «Categorías» y «Duplicados» en esa vista y eliminar la hoja.
- P2 · La lista se corta bajo el pie y el icono de cabecera queda lavado. → Si se mantiene, `NavigationStack` con `.toolbar` (`.confirmationAction`) y sin icono jerárquico.

## 11. Historial
**Me gusta:** tres cifras resumen; huecos honestos; línea de umbral; selección en el gráfico; puntos con etiqueta y valor accesibles.
**No me gusta**
- P1 · La leyenda es un párrafo que explica una barra min–máx invisible aquí y una línea «naranja» (depende del color). → `.annotation` «Aviso 10 GB» en el `RuleMark`; `chartYAxisLabel("GB")`; leyenda breve.
- P1 · Sin resumen accesible de la tendencia. → `.accessibilityChartDescriptor(…)` (`AXChartDescriptorRepresentable`).
- P2 · No se marcan las limpiezas sobre la curva (el salto del día 18 no se explica). → `PointMark` con `.symbol(.diamond)` y anotación «−13 GB liberados».
- P2 · «Qué ha crecido» son filas planas. → Icono por categoría, barra y enlace a la carpeta.
- P2 · Segmentado a lo ancho de la tarjeta. → `.fixedSize()` en la cabecera de sección.

## 12. Ajustes
(Las capturas la muestran dentro de la ventana principal y con interruptores grises: artefacto de vista previa/ventana inactiva.)
**Me gusta:** `Settings` + `Form` agrupado, pies que explican, opciones reversibles.
**No me gusta**
- P2 · Pies en 13 pt y color primario, distintos del resto. → `.font(.footnote).foregroundStyle(.secondary)` (cuidando el contraste, §1).
- P2 · «Respuesta» agrupa Dock y barra de menús. → Secciones «Avisos», «Dónde verlo», «Sensaciones»; o `TabView` con `Tab` General/Avisos.
- P2 · Fallo de `SMAppService` silenciado (`catch {}`). → Mostrar aviso y enlace a Ítems de inicio (`openSystemSettingsLoginItems()`).
- P2 · «Abrir al iniciar sesión» duplicado en el menú de la app. → Dejarlo solo en Ajustes.

## 13. Widgets
**Me gusta:** tres familias coherentes, cifra clara, `widgetAccentable`, fondo con `containerBackground`, enlaces directos en el grande.
**No me gusta** (las franjas amarillas son del renderizador)
- P1 · «Espacio justo» es **azul** en el widget y **naranja** en la app. → Compartir `DiskStatus` entre ambos targets.
- P1 · Anillo sin etiqueta: VoiceOver lee cifra, unidad y «libres» sueltos y nada del porcentaje. → `.accessibilityElement(children: .ignore)` + `accessibilityLabel/Value`.
- P1 · Veredicto pequeño de 11 pt en color: 3,3:1 en claro. → Texto `.primary`, color solo en el símbolo.
- P2 · Mediano: cifra «libres» repetida en anillo y leyenda; 11 pt apretado. → Quitar leyenda «Libre»; anillo con `Gauge(…).gaugeStyle(.accessoryCircularCapacity)` o barra única.
- P2 · «Nada se elimina sin tu aprobación» ocupa sitio y difiere de la frase de la app. → Sustituir por «Actualizado hace…».
- P2 · Textos literales sin catálogo en varios puntos (veredictos como `String`). → `String(localized:)`.
- P2 · Comprobar el modo teñido/monocromo con `@Environment(\.widgetRenderingMode)`.

## 14. Barra de menús, Dock, Touch Bar (solo código)
- **Me gusta:** estado y acciones esenciales, «Detener» durante el proceso, iconos distintos con poco espacio.
- P2 · Menú plano sin barra de capacidad ni última limpieza. → Valorar `.menuBarExtraStyle(.window)` con la barra segmentada.

## 15. Orden recomendado
1. P0: contraste; cifras de resultados; Esc destructivo.
2. Barra segmentada + nuevo inicio + resultados en `List`.
3. «Lo que más ocupa» con `Table` y absorber la hoja de informe.
4. Estados con `ContentUnavailableView`, menú de comandos, objetivos de clic.
5. Widgets, historial, ajustes.

## Pendiente de verificar en vivo
VoiceOver, navegación con Acceso de teclado completo, Aumentar contraste, Reducir transparencia, ventana en su mínimo 600×480 (las filas de consumo tienen ≈400 pt fijos: riesgo de título truncado) y el parpadeo de `done-light`. Las capturas no muestran Liquid Glass real en la toolbar; confirmar en la app instalada.
