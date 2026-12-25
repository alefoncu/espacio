# Crítica de accesibilidad y visualización de datos — Espacio

**Método.** Los contrastes marcados «medido» salen de los píxeles de las capturas (±0,3 por el antialias y el cristal). Los marcados «calculado» usan los colores nominales del sistema; **el modo oscuro y los estados sin captura se juzgan solo por código, no observados**. Referencia: 4,5:1 para texto normal y 3:1 para texto grande y elementos gráficos.

## 1. Veredicto

La base es buena (controles nativos, VoiceOver pensado, veredicto con símbolo además de color), pero el aspecto «vivo» se paga en legibilidad: casi todo el texto secundario queda por debajo de 4,5:1 y, con la ventana sin foco, dos botones principales de navegación desaparecen (1,35–1,5:1).
La visualización de datos es el punto más débil: la gráfica de historial dibuja datos que no existen, las barras de la hoja de carpeta no son comparables entre sí y el blanco significa «libre» en el anillo y «usado» en la barra de la misma tarjeta.
Para una app cuya promesa es claridad y confianza, hay que quitar decoración (cristal teñido, degradados, anillo repetido) y corregir las cuatro gráficas antes de tocar nada más.

## 2. Por vista

### Inicio (01, 14)

**Me gusta**
- La cifra libre grande en SF Rounded y el veredicto «símbolo + texto» (DesignSystem.swift:274): no depende del color.
- Una sola frase de VoiceOver para la tarjeta del disco (DesignSystem.swift:239-248).
- El pie «Nada se elimina sin tu aprobación».

**No me gusta**
- **Crítico** — El blanco significa dos cosas opuestas. En el anillo, el arco blanco es **lo libre** (DesignSystem.swift:251). En la barra, el tramo blanco es **lo usado** (281-282, leyenda «Usado» blanca). De un vistazo se lee «casi lleno el disco, casi vacío el anillo».
- **Alto** — El anillo exagera: con un 6,2 % libre pinta cerca de un 11 %, porque los extremos `.round` suman un grosor entero (18 pt sobre unos 446 pt de circunferencia) (DesignSystem.swift:185-187).
- **Alto** — Contraste en la tarjeta (medido): «Capacidad», «Disponible» y leyenda 3,3–3,7:1; «libres» 2,8:1; píldora «Espacio justo» **2,1:1**; pista del anillo 1,5:1. La causa es `soft = .white.opacity(0.75)` sobre azul claro, con dos capas de brillo encima (235-237).
- **Alto** — Fichas de herramientas (medido): subtítulo morado 2,8:1; «Historial» 2,1:1 y su subtítulo **1,8:1**. Calculado en oscuro: blanco sobre naranja 2,1:1.
- **Alto** — Con un 6 % libre la tarjeta sigue azul «tranquila»: el umbral de color son 10 GB (`low`) y «justo» (<15 %) no cambia el color (206-216).
- **Medio** — «15,29 GB» aparece tres veces en la ventana (anillo, leyenda, pie de la barra lateral).
- **Medio** — Texto secundario (medido): títulos y notas de `StatTile` 3,0:1; «63,02 GB» en verde **2,35:1**; subtítulo de la tarjeta de limpieza 3,4:1; cabecera «Espacio» 2,0:1; pie lateral 3,0:1.
- **Medio** — `StatTile` se eleva al pasar el ratón (357) pero no se puede pulsar: afordancia falsa.
- **Bajo** — «+710,5 MB» bajo «Última limpieza»: el «+» no dice qué aumenta.

### Ventana sin foco (01-inactive, 10)

**Me gusta**
- La tarjeta del disco conserva color y legibilidad.

**No me gusta**
- **Crítico** — Las fichas «Lo que más ocupa» e «Historial» pasan a gris con texto blanco: **título 1,5:1, subtítulo 1,35:1**. Parecen deshabilitadas o vacías. Es el `glassEffect` teñido sin fondo propio (DesignSystem.swift:134-136), que pierde el tinte en ventanas no activas. «Decisiones pendientes» usa el mismo componente.
- **Bajo** — La barra de progreso en gris (2,1:1) y «Detener» atenuado son comportamiento del sistema, pero el porcentaje debería seguir leyéndose con claridad.

### Analizando / limpiando (09, 10)

**Me gusta**
- Fase, elementos revisados, porcentaje y «Detener» en una sola tarjeta.
- Se oculta el tiempo restante cuando la estimación no es fiable (App.swift:429-443).

**No me gusta**
- **Medio** — Las fases no son visibles: no se sabe cuánto queda por fases, y el icono cambiante es la única pista.
- **Medio** — Todo lo que hay debajo (fichas, actividad) sigue igual de saturado y compite con el progreso.
- **Bajo** — `.symbolEffect(.bounce, value: complete)` no respeta Reducir movimiento (App.swift:521).

### Carpetas y mapa de tamaños (02)

**Me gusta**
- El mapa responde de inmediato a «qué es lo gordo», con `.help` y etiqueta accesible por pieza.
- Símbolos extra con «Diferenciar sin color» (InsightSheets.swift:159-165).
- Cada fila explica qué es la carpeta y si Espacio la borra.

**No me gusta**
- **Alto** — Contraste en las piezas (medido): blanco sobre azul 2,6–3,0:1 y sobre morado 2,9:1, en `.caption2`. La opacidad baja hasta 0,5 según el puesto (InsightSheets.swift:149), así que las pequeñas son aún peores.
- **Alto** — 8 de las 14 piezas no tienen texto y solo se identifican con el ratón. No hay total, ni pieza «Resto», ni relación con los 230 GB usados.
- **Medio** — Dos piezas se llaman «Claude» (15,39 y 5,7 GB) sin nada que las distinga.
- **Medio** — La intensidad del color repite lo que ya dice el área y parece una segunda variable.
- **Medio** — Rutas en `.tertiary` + `caption2`: **1,87:1** (calculado en oscuro: 2,3:1). Muestran `/Users/nombre-muy-largo/…` entero en lugar de `~/…`.
- **Bajo** — El selector segmentado y el aviso ocupan una caja propia antes del dato.
- **Bajo** — La partición binaria (57-77) produce tiras muy alargadas; un algoritmo «squarified» se lee mejor.

### Aplicaciones (03)

**Me gusta**
- Iconos reales y tamaños alineados a la derecha con cifras tabulares.

**No me gusta**
- **Alto** — Nada de barras: es la vista de «qué ocupa» y no permite comparar.
- **Medio** — La misma frase de Spotlight repetida en seis filas es ruido. Ponerla una vez en el pie y mostrar solo lo que distingue («Abierta recientemente»).
- **Medio** — El botón de Finder es un glifo de lupa de unos 13 pt y en gris: parece «buscar» y la diana es pequeña.

### Archivos grandes (04)

**Me gusta**
- El título dice el umbral («más de 500 MB»).

**No me gusta**
- **Medio** — Una sola fila en un lienzo vacío: no dice qué carpetas se miraron (solo aparece cuando hay cero, InsightSheets.swift:343).
- **Bajo** — «Modificado el 25 dic» en una fototeca no aporta decisión.

### Historial: gráfica (05)

**Me gusta**
- Swift Charts, umbral rotulado, punto final, selección con cursor y animación que respeta Reducir movimiento.

**No me gusta**
- **Crítico** — **Inventa datos.** `.interpolationMethod(.monotone)` sobre muestras irregulares (InsightSheets.swift:389-391) dibuja curvas suaves entre lecturas separadas por días, y la recta del 30 nov al 14 dic es un hueco sin mediciones, presentado como «2 GB estables».
- **Alto** — El pie dice «cada 5 minutos» (441), pero `ActivityLog.record` descarta lecturas durante 30 min si el cambio es menor de 200 MB (StorageCore/Activity.swift:32).
- **Alto** — Ilegible: unas 23 reglas verticales discontinuas, casi iguales a la rejilla del eje X, tapan la serie (la regla, además, a 1,4:1).
- **Alto** — Sin selector de periodo: 2 meses comprimidos, con picos de ida y vuelta imposibles de leer.
- **Medio** — Rótulo «Aviso a 10 GB» pisado por la curva; naranja sobre gris 1,9:1 (calculado).
- **Medio** — Toda la serie cambia a naranja según el estado **actual** (370): repinta el pasado.
- **Medio** — Accesibilidad: una etiqueta y un valor para todo el contenedor (420-421); sin resumen de mínimo/máximo, sin descriptor de gráfica y sin exploración con teclado.
- **Medio** — La máscara de entrada (416) recorta lo que sobresalga del marco, incluida la anotación superior de selección (deducido del código).

### Historial: cifras y lista (05, 06)

**Me gusta**
- «Tu mes» en tono de progreso y `DisclosureGroup` con el detalle.

**No me gusta**
- **Alto** — Verde del sistema sobre gris: **1,87:1** en «+3,08 GB» y en las 23 filas.
- **Medio** — «+0 KB» en verde celebra limpiezas que no liberaron nada.
- **Medio** — Lista plana, sin agrupar por mes ni barra de magnitud: 1,1 MB y 12 GB pesan igual a la vista.
- **Bajo** — Las cifras de arriba van en una tarjeta dentro de otra caja de `Form`.

### Hoja de carpeta (15)

**Me gusta**
- Navegación por niveles, «Solo lectura» visible y barra por elemento.

**No me gusta**
- **Crítico (dato)** — Las pistas tienen longitudes distintas porque se quedan con el ancho sobrante del texto del tamaño (InsightSheets.swift:211-221): «12,2 GB» deja una pista más corta que la de «1,2 GB». Las barras **no se pueden comparar**.
- **Alto** — Pista a 1,08:1: no se ve el 100 %.
- **Medio** — Sin porcentaje ni total de la carpeta, y el total usado para la proporción es solo el de los 40 listados.
- **Medio** — Medir puede tardar 12 s con un indicador indeterminado; el corte por tiempo o por 60.000 elementos (99, 114) no se avisa, así que se muestran tamaños parciales como exactos.

### Revisión de limpieza inteligente y de Descargas (11, 12)

**Me gusta**
- Irreversible en rojo y sin marcar; el botón dice cuánto libera; «Conservar» con Esc.

**No me gusta**
- **Alto** — Rutas a **1,9:1**, justo el dato que permite decidir antes de borrar.
- **Alto** — Aviso irreversible en rojo a 3,4:1 en `caption` y sin símbolo (CleaningReviewSheet.swift:82-83): con daltonismo es una frase más.
- **Medio** — Con un solo archivo, las filas alternas vacías (12) parecen contenido cargando.
- **Medio** — No hay proporción: no se ve que lo seleccionado (1,13 GB) es una fracción de lo ofrecido ni qué pasaría con el espacio libre.
- **Bajo** — La lista corta el cuarto elemento sin indicar que hay 12.

### Informe de análisis (13)

**Me gusta**
- Honestidad sobre la cobertura y «Mostrar en Finder» sin borrar.

**No me gusta**
- **Alto** — Un párrafo de seis líneas en `secondary` (3,95:1) es lo primero que se ve.
- **Alto** — La distribución por categorías, el único dato visual de la hoja, está escondida en un `DisclosureGroup` como lista de texto (StorageAssessmentSheet.swift:25-31).

### Ajustes e introducción (07, 08)

**Me gusta**
- Formulario estándar; introducción breve con «Omitir» y Esc/Intro nativos.

**No me gusta**
- **Medio** — Pie de Ajustes alineado a la derecha y centrado a la vez: difícil de leer.
- **Medio** — «El widget usa siempre 10 GB» es una incoherencia contada al usuario en lugar de arreglada.
- **Bajo** — Puntos de paso inactivos casi invisibles (`secondary.opacity(0.3)`).

### «Qué se ha limpiado» (solo código, InsightSheets.swift:9-49)

**Me gusta**
- Separa lo que dice cada herramienta del cambio medido.

**No me gusta**
- **Alto** — El resultado, el momento de recompensa, es texto: falta un antes/después.
- **Medio** — Con 0 o negativo sigue mostrando `checkmark.seal.fill` y «aumento neto».

### Estados sin acceso, error, detenido, vacío (solo código)

**Me gusta**
- `ContentUnavailableView` con acción en «Lo que más ocupa».

**No me gusta**
- **Alto** — El subtítulo se corta a 3 líneas (App.swift:526); el mensaje de recuperación incluye una ruta (176) y puede perder justo dónde está el archivo.
- **Medio** — Sin acceso no hay pasos numerados dentro de la tarjeta.
- **Medio** — Historial vacío: una línea gris dentro de una caja; sin ilustración ni acción.

### Barra de menús y Dock (solo código)

**Me gusta**
- Menú corto; insignia solo con poco espacio.

**No me gusta**
- **Medio** — Con poco espacio el icono de la barra sigue siendo `internaldrive` sin aviso (Experience.swift:287-297).
- **Bajo** — Muestra «0 %» mientras el progreso es indeterminado.

### Widget de macOS (solo código)

**Me gusta**
- `widgetAccentable`, veredicto con símbolo y sin depender de la app.

**No me gusta**
- **Alto** — Veredicto en el color de estado sobre fondo teñido (calculado): claro, azul 2,4–2,8:1 y **naranja 1,5–1,7:1**, a 11–12 pt, justo en el estado de alarma.
- **Medio** — Anillo con la misma exageración por los extremos redondos; umbral fijo de 10 GB (StorageWidget.swift:15).

### Reducir movimiento y transparencia (transversal)

**Me gusta**
- Opaco con borde para Reducir transparencia y Aumentar contraste (DesignSystem.swift:91-99, 128-133); anillo, entradas y destellos se desactivan.

**No me gusta**
- **Medio** — Quedan sin condicionar: escala de `ShortcutTile` (333-334), `PressableStyle` (407), pestañas de «Lo que más ocupa» (InsightSheets.swift:309, 346, 348), `AmbientBackdrop` (370), `contentTransition(.numericText())`.
- **Medio** — El modo opaco con `brightness(-0.12)` deja el blanco sobre naranja en torno a 3:1: sigue sin llegar.

## 3. Diez mejoras prioritarias

### 1. Fichas sin cristal teñido (arregla ventana sin foco, contraste y ruido)
Superficie neutra con el color solo en el icono:
```swift
HStack(spacing: 12) {
    SettingsIcon(symbol: symbol, color: color, size: 36)
    VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.headline)
        Text(subtitle).font(.callout).foregroundStyle(.secondary)
    }
    Spacer()
    Image(systemName: "chevron.right").foregroundStyle(.secondary)
}
.padding(14).card()
```
Regla general: ningún texto sobre `glassEffect(.tint:)` sin un relleno sólido debajo. Probar siempre con la ventana inactiva (`@Environment(\.controlActiveState)`).

### 2. Tarjeta del disco: un solo gráfico y un solo significado
Quitar el anillo en la app. Cifra de 44 pt con «libres de 245,08 GB», veredicto y una barra de 14 pt donde **el color es lo usado y el gris lo libre**, igual que la barra lateral y Ajustes del Sistema.
```swift
Chart {
    BarMark(x: .value("Usado", usedGB)).foregroundStyle(tone)
    BarMark(x: .value("Libre", freeGB)).foregroundStyle(Color(nsColor: .quaternaryLabelColor))
}
.chartXScale(domain: 0...totalGB)
.chartXAxis(.hidden).chartYAxis(.hidden).chartLegend(.hidden)
.chartPlotStyle { $0.clipShape(Capsule()) }
.frame(height: 14)
```
Fondo `.card()`, texto `.primary`/`.secondary`. Tres niveles: `.accentColor` (≥15 %), `.orange` (<15 %), `.red` (< umbral), siempre con símbolo y texto. En oscuro funciona sin código aparte.

Si se quiere conservar el degradado: fondo de `#0A5FD0` a `#3A36B8` (blanco 5,9–8,8:1), `soft` a 0,9, y quitar el brillo radial.

### 3. Gráfica de historial honesta
Agregar por día (mínimo, máximo y último), sin interpolar y cortando los huecos:
```swift
Picker("Periodo", selection: $days) { Text("7 días").tag(7); Text("30 días").tag(30); Text("120 días").tag(120) }
    .pickerStyle(.segmented)
Chart {
    ForEach(daily) { d in
        BarMark(x: .value("Día", d.day, unit: .day),
                yStart: .value("Mínimo", d.minGB), yEnd: .value("Máximo", d.maxGB), width: .ratio(0.5))
            .foregroundStyle(Color.accentColor.opacity(0.3))
        LineMark(x: .value("Día", d.day, unit: .day), y: .value("GB libres", d.lastGB),
                 series: .value("Tramo", d.segment))   // nuevo tramo si faltan días
            .foregroundStyle(Color.accentColor)
        PointMark(x: .value("Día", d.day, unit: .day), y: .value("GB libres", d.lastGB))
            .accessibilityLabel(d.day.formatted(date: .long, time: .omitted))
            .accessibilityValue("\(d.lastGB.formatted()) GB libres")
    }
    RuleMark(y: .value("Umbral", threshold))
        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 4])).foregroundStyle(.orange)
}
.chartYScale(domain: 0...maxGB)
.chartXSelection(value: $selectedDate)
.frame(height: 220)
```
Debajo, con el mismo `chartXScale`, una segunda gráfica de 60 pt con `BarMark` de GB recuperados por día; sustituye a las 23 reglas. Texto del umbral en el pie, no sobre la curva. Frase-resumen encima: «Mínimo 0,3 GB el 26 nov; ahora 15,3 GB». Quitar la máscara y corregir «cada 5 minutos».

### 4. Barras comparables en la hoja de carpeta
```swift
Grid(horizontalSpacing: 10) {
    GridRow {
        icon.frame(width: 20)
        VStack(alignment: .leading) { name; ShareBar(fraction: fraction) }   // flexible
        Text(size).monospacedDigit().frame(width: 84, alignment: .trailing)
        Text(fraction, format: .percent.precision(.fractionLength(0))).frame(width: 40, alignment: .trailing)
        chevron.opacity(entry.drillable ? 1 : 0).frame(width: 10)
    }
}
```
Las columnas fijas deben ser iguales en todas las filas (cada fila de `List` necesita los mismos `frame`). `ShareBar`: 6 pt, pista `quaternaryLabelColor` con borde `separatorColor`. Total en la cabecera y «≥» cuando la medida se corte.

### 5. Token de texto legible y colores de cifra
- Rutas: `.secondary` + `.caption`, abreviadas con `(path as NSString).abbreviatingWithTildeInPath`. Nunca `.tertiary` para información.
- Cifras positivas en `.primary` con `arrow.down.circle.fill` verde al lado. Si hace falta verde en texto: color de catálogo `#1D7A33` claro / `#30D158` oscuro (4,65:1 sobre gris).
- `StatTile` y notas: título `.primary`, nota `.secondary`; quitar `hoverLift`.
- «+0 KB» → «Sin cambio» en `.secondary`.
- Irreversible: `Label("No se puede deshacer…", systemImage: "exclamationmark.triangle.fill")`, `.callout.weight(.semibold)`.

### 6. Mapa de tamaños con contexto
- Relleno sólido, sin opacidad por puesto: carpetas `#0A5FD0`, apps `#8E2DB5` (blanco 5,9 y 6,6:1).
- Máximo 8 piezas más «Otros (N) · X GB» en gris; encabezado «63 GB en lo más grande, de 230 GB usados».
- Línea de detalle bajo el mapa que sigue al ratón **y al foco de teclado** (nombre, ruta `~/…`, tamaño, %).
- Nombres repetidos: «Claude — Application Support».
- Algoritmo «squarified», altura 260 pt. Swift Charts no tiene treemap: mantener la vista propia.

### 7. Barra de proporción en todas las listas
En Carpetas, Aplicaciones, Archivos grandes, revisión e historial, reutilizar `ShareBar` relativo al mayor de la lista, con la columna de tamaño de ancho fijo. La frase de Spotlight, una vez en el pie de la sección.

### 8. Informe de análisis: gráfico primero, letra pequeña después
```swift
Chart(categories) { c in
    BarMark(x: .value("GB", c.gb), y: .value("Categoría", c.name))
        .annotation(position: .trailing) { Text(c.sizeText).font(.caption) }
}
.chartXAxis(.hidden)
.chartYScale(domain: categories.map(\.name))   // ya ordenadas de mayor a menor
.frame(height: CGFloat(categories.count) * 26)
```
Máximo 6 categorías más «Otros». La cobertura, en una línea («Análisis parcial · 467.712 elementos») con `DisclosureGroup("Qué quedó fuera")`. Barras horizontales, no dona: se leen mejor y admiten nombres largos.

### 9. Antes y después en «Qué se ha limpiado» y en la revisión
Dos `BarMark` horizontales («Antes», «Después») con dominio `0...total` y la diferencia rotulada: «+3,1 GB libres». En la revisión, una línea viva: «Libres: 14,7 → 15,8 GB (estimado)». Si el cambio medido es ≤ 0, símbolo `info.circle` y «macOS aún no refleja espacio nuevo». Añadir `AccessibilityNotification.Announcement` al terminar análisis y limpieza.

### 10. Movimiento, estados sin dato y widgets
- Un único ayudante `AppTheme.motion(_ a: Animation, reduce: Bool) -> Animation?` en todos los puntos listados arriba.
- Sin lectura, «—» y «Sin datos», nunca «0 KB».
- Widget macOS: veredicto en `.primary` y color solo en el símbolo; anillo que descuente los extremos (`trim(to: max(0.001, f - grosor / circunferencia))`, rotando medio extremo).
- Un solo umbral compartido (App Group o el JSON que ya lee el widget).
- Barra de menús con poco espacio: `exclamationmark.triangle.fill`.
- Subtítulo de error sin `lineLimit(3)` y con botón «Mostrar en Finder» para la ruta.
- Verificación: Accessibility Inspector (auditoría) en claro, oscuro, ventana inactiva, Aumentar contraste y Reducir transparencia.

## 4. Qué NO hay que cambiar

- Navegación de tres secciones, `NavigationSplitView`, atajos y barra lateral con el resumen del disco.
- Un único botón principal por estado y «Detener» con Esc.
- Veredictos y avisos con símbolo además de color; los símbolos extra con «Diferenciar sin color».
- Las frases únicas de VoiceOver y las acciones de accesibilidad en filas (Experience.swift:134-136).
- Las alternativas opacas de Reducir transparencia / Aumentar contraste (ampliarlas, no quitarlas).
- Irreversible sin marcar por defecto, «Conservar» y «Revisar más tarde».
- Iconos reales de apps y carpetas, cifras tabulares, tono honesto sobre cobertura y medición.
- Swift Charts y la hoja de carpeta por niveles de solo lectura.
