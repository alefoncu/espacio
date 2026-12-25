# Crítica de textos de «Espacio»

Perspectiva: usuario no técnico que abre la app por primera vez y redactor de interfaz en español. Basada en las capturas y en el código. No he ejecutado la app, así que los estados de error, vacío, barra de menús y widget se juzgan solo por el código.

## 1. Veredicto

La app transmite cautela, pero la explica como un informe de auditoría: «cobertura», «acreditar», «lote», «evidencia», «revalidar», y muros de texto justo en los momentos de decidir. Lo más grave no es el estilo: varios textos **contradicen lo que va a pasar** (el aviso de la limpieza, «Análisis terminado» sobre un análisis parcial) o **invitan a borrar algo valioso** (la fototeca). Con un vocabulario fijo, una frase por idea y el detalle plegado, la app parecería mucho más segura sin cambiar nada del motor.

### Reglas y vocabulario propuestos

| Hoy conviven | Usar siempre |
|---|---|
| limpieza, limpieza inteligente, optimizar, operaciones, acciones, ejecución | **limpiar / limpieza** |
| eliminar, retirar, quitar, borrar | **borrar** (definitivo) / **mover a la Papelera** (recuperable) |
| aplazados, conservados, deferred | **se han dejado como estaban** |
| decisiones, lote, revisión | **cosas por revisar** |
| Disponible, Libre, libres | **Libre** |
| cachés, datos que se regeneran solos, regenerables | **archivos temporales que se vuelven a crear solos** |

Reglas: una o dos líneas por explicación; nada de rutas completas salvo que se pidan; singular y plural correctos; si hay un problema, decir qué pasa, si mis archivos están bien y qué hago.

Nota de implementación: `Resources/en.lproj/Localizable.strings` usa el texto español como clave. Cada cambio de texto de la app de Mac obliga a actualizar su clave, o el inglés mostrará español.

---

## 2. Vista por vista

### 2.1 Inicio (01, 14)

**Me gusta**
- «15,29 GB libres», enorme: se entiende en un segundo.
- «Listo cuando quieras» y «Analizar y limpiar»: tono tranquilo y una acción clara.
- «Nada se elimina sin tu aprobación»: la promesa correcta.

**No me gusta**
- **Crítico.** Captura 14: check verde, «Análisis terminado» y debajo «Análisis parcial: el Mac tenía poca memoria… repítelo» (`App.swift:423`, `:469`; `Model.swift:88`). ¿Ha ido bien o mal? Además el botón principal es «Ver análisis…», no repetir ni liberar.
  - «Análisis terminado» → **«He revisado solo una parte»** (icono ámbar)
  - «Análisis parcial: el Mac tenía poca memoria disponible. Cierra apps pesadas y repítelo.» → **«Tu Mac iba justo de memoria. Cierra las apps que no uses y vuelve a analizar.»**
  - `Model.swift:87` «alcanzó el límite de elementos por análisis» → **«hay demasiados archivos para revisarlos de una vez»**
  - `Model.swift:90` «límites de trabajo o recursos del Mac» → **«tu Mac estaba muy ocupado»**
- **Alto.** «Decisiones pendientes · 2 por revisar; tu selección se ha guardado» (`App.swift:562-563`). Caduca a los 5 minutos (`:275-277`) y no se dice.
  - → **«Tienes 2 cosas por revisar»** / **«Guardado durante 5 minutos»**
- **Alto.** `App.swift:277` «Las decisiones aplazadas han caducado para garantizar que siguen siendo válidas. Analiza de nuevo.» → **«Ha pasado un rato y tus archivos pueden haber cambiado. Vuelve a analizar.»**
- **Medio.** «Busca datos que se regeneran solos y archivos que puedes revisar.» (`App.swift:471`) → **«Busco lo que puedes borrar sin perder nada tuyo. Tú decides antes de borrar.»** (Es cierto para el análisis; la hoja siguiente debe marcar lo que no vuelve.)
- **Medio.** «Primero se revisan los datos que las apps regeneran solas.» (`App.swift:584`) → dejar solo **«Nada se borra sin tu permiso.»**
- **Medio.** «Última limpieza +710,5 MB» (`App.swift:579`): el «+» no dice de qué → **«710,5 MB liberados»**. «Espacio recuperado» → **«Liberado en total»**.
- **Bajo.** «Listo» bajo «Limpieza» (`App.swift:501`) repite la tarjeta. Quitar el subtítulo en reposo. «Completado» → nada.
- **Bajo.** «Espacio justo» (`DesignSystem.swift:214`) no dice si preocuparse → **«Te queda poco margen»**. «Espacio holgado» → **«Vas bien de espacio»**.

### 2.2 Analizando y limpiando (09, 10)

**Me gusta**: «Analizando tu Mac», la carpeta actual en palabras humanas («Caché de aplicaciones»), el porcentaje y «Detener».

**No me gusta**
- **Alto.** Mensajes internos (`Intelligence.swift:4`, `App.swift:185`, `:299`, `:309`):
  - «Entendiendo tu Mac…» → **«Preparando el análisis…»**
  - «Entendiendo el crecimiento…» → **«Comparando con la última vez…»**
  - «Datos del sistema» (fase) → **«Midiendo tus archivos…»**
  - «Preparando la opción más segura…» → **«Preparando tu lista…»**
  - «Verificando las decisiones…» → **«Haciendo las últimas comprobaciones…»**
  - «Revalidando y optimizando…» → **«Comprobando y limpiando…»**
  - «Optimizando: 3 de 10 elementos» → **«Limpiando 3 de 10»**
- **Bajo.** «23.750 elementos revisados» → **«23.750 archivos revisados»**.

### 2.3 Hoja «Limpieza inteligente» (11)

**Me gusta**: cifra en el botón («Liberar 1,13 GB»), aviso rojo de la Papelera, casillas sin marcar en lo delicado.

**No me gusta**
- **Crítico.** El pie es **falso para parte de la lista** (`CleaningReviewSheet.swift:21`): «Eliminación directa… Las apps lo reconstruyen cuando lo necesitan». En la misma lista están «Vaciar la Papelera» y pueden estar simuladores con datos, que «se pierden» (`SmartCleaning.swift:328`).
  - → **«Se borra del todo, sin pasar por la Papelera. Lo marcado en rojo no se puede recuperar.»** Si la selección incluye algo irreversible, mostrar: **«Has marcado cosas que no vuelven.»**
- **Crítico.** «Tus documentos, proyectos y ajustes no se tocan» (`ReviewedCleaning.swift:27`), pero «Vaciar la Papelera» borra documentos tirados a ella. Separar esa fila bajo **«No se puede recuperar»**.
- **Alto.** Muro de cuatro líneas y primera persona técnica (`ReviewedCleaning.swift:27`):
  - «Cachés, compilaciones, simuladores inservibles y registros antiguos que se regeneran solos. He descartado lo que usan apps abiertas…»
  - → título **«Esto es lo que puedo borrar»**, texto **«Casi todo se vuelve a crear solo. He dejado fuera lo que están usando tus apps abiertas.»**
- **Alto.** `SmartCleaning.swift:268` (Docker) → **«Imágenes que ahora no usa nada. Tendrás que volver a descargarlas si las necesitas (con Internet).»** Quitar «No viene marcado»: ya se ve.
- **Medio.** `SmartCleaning.swift:235` → **«Borra para siempre lo que ya tiraste. No se puede deshacer.»**
- **Medio.** `SmartCleaning.swift:207` → **«Se vuelve a descargar cuando haga falta (con Internet).»** `:153` → **«Se vuelve a crear cuando abras la app.»** `:252` → **«Ya no puede arrancar: su versión de iOS no está instalada.»** `:361` → **«Anotaciones técnicas de hace más de un mes. No suelen hacer falta.»**
- **Alto.** Tres botones ambiguos, «Revisar más tarde / Conservar / Liberar» (`CleaningReviewSheet.swift:111-114`). «Conservar» descarta la hoja sin explicarlo.
  - → **«Ahora no»** (guarda) / **«No borrar nada»** / **«Liberar 1,13 GB»**. Ayuda de `:112` → **«Guarda tu selección durante 5 minutos.»**
- **Crítico.** Pasados 5 minutos, pulsar «Liberar» no borra nada: cierra la hoja y vuelve a analizar sin decir por qué (`App.swift:295-297`). Mostrar antes: **«Ha pasado un rato. Vuelvo a comprobarlo todo antes de borrar nada.»**
- **Medio.** La ruta completa bajo cada fila (`:86`) triplica el ruido. Moverla a la ayuda emergente o a «Ver ubicación».
- **Bajo.** «10 de 12 seleccionados» → **«10 de 12 marcados»**; con 1, «0 de 1 marcado».

### 2.4 Hoja «Descargas para revisar» y otras revisiones (12)

**Me gusta**: nada marcado por defecto; aclara que la Papelera no libera espacio.

**No me gusta**
- **Alto.** Siete líneas entre cabecera y pie para un archivo de 4 KB (`ReviewedCleaning.swift:35`, `CleaningReviewSheet.swift:22`).
  - Cabecera → **«Marca solo lo que ya no necesites. No he marcado nada.»**
  - Pie → **«Van a la Papelera y puedes recuperarlos. El espacio se libera al vaciarla.»**
- **Alto.** El archivo de la captura parece contener códigos de recuperación y no hay aviso. Si el nombre incluye «recovery», «password», «clave» o «backup»: **«Parece importante: ábrelo antes de decidir.»**
- **Medio.** `ReviewedCleaning.swift:29` (npm) → **«Descargas de programación de hace más de dos semanas. Tus proyectos no cambian. Para volver a instalarlas necesitarás Internet y alguna antigua podría no estar.»**
- **Medio.** `:31` → **«Archivos intermedios de Xcode. Se borran del todo y se crean de nuevo al compilar, aunque no puedo asegurar que todos tus proyectos compilen.»**
- **Medio.** `:33` → **«Instaladores descargados. Marca los que ya no quieras; van a la Papelera.»** `:37` → **«Lo que acabas de mover a la Papelera. Al borrarlo ganas el espacio, pero no podrás recuperarlo. El resto de la Papelera no se toca.»**
- **Bajo.** `:21` «Eliminar definitivamente el lote revisado» → **«¿Borrar del todo lo que has movido?»**

### 2.5 Informe «Entendiendo tu almacenamiento» (13)

**Me gusta**: deja claro que aquí no se borra; botón «Mostrar en Finder».

**No me gusta**
- **Crítico.** Es la peor pantalla de la app. El primer bloque es ilegible (`Assessment.swift:33-38`):
  - «467.712 elementos examinados. El recorrido quedó limitado o interrumpido; falta completar la cobertura. 544 unidades protegidas, paquetes, nube o volúmenes excluidos del recorrido individual… no acredita ausencia de otras copias.»
  - → **«He revisado 467.712 archivos, pero no todo.»** + desplegable «Qué ha quedado fuera»: **«544 carpetas protegidas o en la nube no se han abierto.»** **«Puede haber más copias repetidas.»**
  - `:35` → **«No he podido leer 12 carpetas.»** `:37` → **«Solo muestro lo más grande.»**
- **Alto.** Título y subtítulo (`StorageAssessmentSheet.swift:19-20`) → **«Qué ocupa tu disco»** / **«Aquí no se borra nada. Son sugerencias para que las mires tú.»**
- **Alto.** Cada hallazgo tiene motivo, recomendación y aviso (`Assessment.swift:89`): «Revisar, conservar o sugerir archivo. No se considera innecesaria…». «Sugerir archivo» no significa nada. Una línea por hallazgo:
  - `:52-53` → **«Copias idénticas. Mira dónde está cada una antes de borrar.»**
  - `:67` (gran tamaño) → **«Ocupa mucho. Eso no significa que sobre.»**; protegido → **«Gestiónalo desde su app.»**
  - `:71` y `:83` → **«Parece temporal, pero no sé si sigue en uso.»**
  - `:87` → **«Instalador de hace más de 3 meses. La app parece instalada ya.»** / sin app: **«…¿Aún lo necesitas?»**
  - `:89` → **«Descargado hace más de 6 meses. ¿Lo sigues necesitando?»**
  - `:93` → **«Sin cambios en 6 meses.»**
  - `:96` → **«Anotaciones técnicas de hace más de un mes.»**
- **Alto.** `StorageAssessmentSheet.swift:76` «Continuar» → **«Cerrar»** (no continúa nada).
- **Medio.** `:29` «Clasificación propia… bloques compartidos APFS…» → **«Las cifras son aproximadas y no suman todo el disco.»** `:25` → **«Por tipo de archivo»**. `:34` → **«No tengo sugerencias con lo que he revisado.»** `:48` «2 copias · ninguna eliminación automática» → **«2 copias»**. `:14` → **«Este archivo ha cambiado. Vuelve a analizar.»**
- **Medio.** Categorías (`Model.swift:9`): «Contenedores» → **«Datos de apps»**, «Gestores de paquetes» → **«Herramientas de programación»**, «Administrado por macOS» → **«Lo gestiona macOS»**.
- **Medio.** Nombres como `$RL4TPLV.exe` necesitan contexto: **«Programa de Windows · no funciona en Mac»** (por la extensión).

### 2.6 Lo que más ocupa: Carpetas, Aplicaciones, Archivos (02, 03, 04)

**Me gusta**: «Solo es información: nada de esta lista se borra desde aquí» y las notas por carpeta («Se gestiona desde la app de Claude»).

**No me gusta**
- **Crítico.** La fototeca entera aparece con «Archivo tuyo: decide tú si lo conservas» y arriba «Para quitar algo, usa Finder» (`InsightSheets.swift:339`, `:311`). Alguien puede borrar todas sus fotos.
  - Para `.photoslibrary`: nombre **«Tus fotos (app Fotos)»**, nota en naranja **«No la borres: perderías las fotos que contiene. Libera espacio desde la app Fotos.»** Igual para bibliotecas de Música, iMovie y máquinas virtuales.
- **Alto.** La misma frase en seis filas seguidas (captura 03, `LargestConsumers.swift:98`): «Spotlight no tiene registro de cuándo la abriste». No mostrar nada, o **«Sin fecha de último uso»**.
- **Medio.** `:100` → **«Si no la usas, arrástrala a la Papelera.»**
- **Medio.** `:103` → **«Lo usa la app Claude. Gestiónalo desde ella.»** `:104` → **«Docker (herramienta de programación). La limpieza solo borra lo que no se usa.»** `:111` → **«Mensajes y archivos de esta app. Libera espacio desde sus ajustes.»** `:115` → **«Carpeta oculta de una herramienta de programación. No la borres si no la conoces.»**
- **Medio.** «Pictures», «Downloads», «.colima» en una app en español (`LargestConsumers.swift:81-84`). Usar el nombre del Finder: **«Imágenes», «Descargas»**.
- **Medio.** «≥ 3 GB» (`InsightSheets.swift:284`) → **«más de 3 GB»**.
- **Bajo.** `:179` → **«Pulsa una carpeta para abrirla. Las apps se abren en el Finder.»** `:328` → **«No hay carpetas grandes.»** `:343` → **«No tienes archivos de más de 500 MB en tus carpetas.»**
- **Bajo.** `:298-299` «Disponible al terminar la limpieza» / «cuando acabe el proceso en curso» → **«Espera a que termine la limpieza».**

### 2.7 Hoja de carpeta (15)

**Me gusta**: barras comparativas, «Mostrar en Finder», «Cerrar».

**No me gusta**
- **Medio.** `vm_bundles`, `Partitions`, `Cache.noindex` sin explicación y la nota de la carpeta padre desaparece. Repetirla bajo el título y sustituir la ruta por **«Dentro de Application Support»**.
- **Bajo.** «Solo lectura» (`InsightSheets.swift:234`) → **«Aquí no se borra nada»**. «Está vacía o no se puede leer.» (`:205`) → **«No hay nada que mostrar. Puede que esté vacía o protegida.»**

### 2.8 Historial (05, 06)

**Me gusta**: «63,02 GB», «Tu mes», tono sin culpa.

**No me gusta**
- **Alto.** Filas «+0 KB» en verde (captura 06, `InsightSheets.swift:468`) parecen fallos celebrados → **«No liberó espacio»** en gris.
- **Medio.** Pie de gráfica de 40 palabras (`:441`) → **«Líneas azules: limpiezas. Naranja: aviso de poco espacio. Solo se anota con la app abierta.»**
- **Medio.** «Espacio libre desde que empezó el mes +12,79 GB» (`:452`) → **«Este mes tienes 12,79 GB más libres»** (o «menos»).
- **Bajo.** `:457` → **«Cuando limpies, verás aquí cuánto has ganado.»** `:472` «con esta versión» → **«Aún no has limpiado nada.»** `:438` → **«La gráfica aparecerá tras un rato de uso.»**

### 2.9 «Qué se ha limpiado» (sin captura)

**Me gusta**: separa lo medido de lo estimado.

**No me gusta**
- **Alto.** `InsightSheets.swift:18-19`: «X de aumento neto medido en tu disco» y «según cada herramienta… APFS… instantáneas».
  - → título **«Has ganado 1,1 GB»**; texto **«Borrados: 10. Sin tocar: 2. macOS a veces tarda en mostrar todo el espacio.»**
- **Medio.** `:34` → **«No se ha borrado nada.»** Botón «OK» (`:42`) → **«Listo»** (como en la Touch Bar).
- **Medio.** Notas (`SmartCleaning.swift:432`, `:456`; `ReviewedCleaning.swift:261-280`, `:342`): «Archivo aplazado: el contexto o la regla de seguridad ya no permiten esta operación.» → **«No he borrado «X»: ha cambiado.»**; app abierta → **«No he borrado «X»: cierra la app y vuelve a intentarlo.»**

### 2.10 Ajustes (07)

**Me gusta**: opciones claras; «no toca ningún archivo».

**No me gusta**
- **Medio.** «El widget de escritorio usa siempre 10 GB» (`Experience.swift:188`) suena a error → **«Solo aviso si la app está abierta. El widget avisa siempre a los 10 GB.»**
- **Bajo.** «Respuesta» (`:190`) → **«Sonido y avisos»**. «Háptica del trackpad» → **«Vibración del trackpad»**. «Listas e introducción» → **«Ayuda y listas»**.
- **Bajo.** `App.swift:870` «Abrir al iniciar sesión (avisos de poco espacio)» → **«Abrir al encender el Mac»**, igual en Ajustes.

### 2.11 Introducción (08)

**Me gusta**: tres pasos, «Omitir», el permiso explicado con honestidad.

**No me gusta**
- **Alto.** `Experience.swift:219`: «…cachés y restos… no hay subidas ni telemetría.»
  - → título **«Qué hace Espacio»**; **«Busco qué ocupa tu disco y qué puedes borrar. Nada sale de tu Mac.»**
- **Medio.** `:221` «…puedes deshacerlo con ⌘Z» no vale tras vaciar la Papelera → **«Nada se borra sin tu permiso. Lo que muevas a la Papelera puedes recuperarlo hasta que la vacíes.»** Título `:220` → **«Tú decides»**.
- **Medio.** `:223` → **«Para verlo todo, macOS pide que actives «Acceso total al disco» para Espacio. Pulsa Abrir Ajustes y enciende el interruptor. Puedes quitarlo cuando quieras.»**

### 2.12 Sin acceso, errores, detenido (código)

**Me gusta**: «Análisis detenido. Tus archivos se han conservado.» (`App.swift:256`) es el modelo a seguir.

**No me gusta**
- **Crítico.** `App.swift:176`: «…Archivo conservado en: /ruta/interna. La ejecución está bloqueada hasta recuperarlo.» Da miedo y no hay botón.
  - → **«Una limpieza se quedó a medias. Tu archivo está a salvo.»** + botón **«Mostrar el archivo»** + **«Devuélvelo a su sitio para volver a limpiar.»** (comprobar con el equipo el paso real de recuperación).
- **Crítico.** `:179` «El historial de operaciones requiere revisión; la ejecución permanece bloqueada.» y `:339` «Comprueba el diario…»: no existe ningún «diario» que el usuario pueda abrir.
  - → **«No puedo limpiar con seguridad ahora. Tus archivos están bien. Cierra Espacio y vuelve a abrirla.»** + «Ver detalle». Si reabrir no lo resuelve, hace falta una salida real.
- **Alto.** `:252` «No hay acciones suficientemente verificadas para ejecutar ahora.» → **«No he encontrado nada que pueda borrar con seguridad.»** Si está bloqueado (`:251`), no decir esto: explicar el bloqueo.
- **Alto.** `:252` «He preparado 1 decisiones agrupadas.» y `:254` → **«Tienes 1 cosa por revisar» / «2 cosas por revisar»**.
- **Medio.** `:335` «3 operaciones completadas · 1 aplazadas.» → **«Borrados: 3. Sin tocar: 1.»** `:464` → **«He dejado 1 sin tocar por seguridad.»**
- **Medio.** `:257` «No puedo completar el análisis con seguridad.» → **«El análisis ha fallado. No se ha borrado nada.»**
- **Medio.** `:316-317` → **«Tus archivos siguen en la Papelera. No he podido preparar el borrado; puedes vaciarla tú desde el Finder.»** `:356` → **«Recuperados 3 archivos en Descargas.» / «No hay nada que recuperar.»** `:357` → **«No he podido recuperarlos. Siguen en la Papelera.»** (verificar que sea así).
- **Medio.** `:110` → **«Ha cambiado el permiso. Vuelvo a comprobarlo.»** `:382` → **«Enciende Espacio en la lista y vuelve a abrir la app.»** `InsightSheets.swift:295` → **«Activa «Acceso total al disco» para ver tus carpetas.»**
- **Bajo.** «Proceso interrumpido/detenido» (`App.swift:416-417`) → **«Algo ha fallado» / «En pausa»**. «Continuar» tras detener vuelve a empezar (`:366`) → **«Analizar otra vez»**.

### 2.13 Barra de menús, Dock, notificación, atajos (código)

**Me gusta**: menú corto. Notificación que termina con «Nada se borra sin tu aprobación».

**No me gusta**
- **Medio.** `App.swift:845` «(hasta 4 GB si revisas más)» → título **«Te quedan 8 GB»**, cuerpo **«Puedo liberar unos 2 GB. Tú decides antes de borrar.»**
- **Bajo.** `:926` «Deshacer movimiento a la Papelera» → **«Recuperar de la Papelera»**.
- **Bajo.** `Experience.swift:267` «Analizando… 0 %» → sin porcentaje mientras sea 0.
- **Bajo.** `App.swift:636` «Apps / Archivos» frente a «Aplicaciones / Archivos grandes» en la ventana: unificar si caben.

### 2.14 Widget de Mac (código)

**Me gusta**: directo, «Nada se elimina sin tu aprobación».

**No me gusta**
- **Medio.** «Libre» (`StorageWidget.swift:162`) frente a «Disponible» (`DesignSystem.swift:288`) → **«Libre»** en ambos.
- **Bajo.** «Datos que se regeneran solos» (`:226`) → **«Ver qué puedo borrar»**. «Sin datos» (`:17`) → **«Abre Espacio»**.

### 2.15 Mapa treemap

**Me gusta**: ayuda emergente con nombre y tamaño.

**No me gusta**
- **Medio.** Muchos bloques sin nombre (captura 02) y dos «Claude» iguales. Etiquetar **«Claude (datos)»** y agrupar los pequeños en **«Otros · 6 GB»**.
- **Bajo.** La leyenda parece un par de enlaces (azul y morado). Poner el texto en gris y color solo en el símbolo.

## 3. Las 10 mejoras prioritarias

1. **Proteger bibliotecas en «Archivos grandes».** En `ConsumersView`, función `protectedNote(for: url.pathExtension)`: para `photoslibrary`, `musiclibrary`, `imovielibrary`, `pvm`, `utm`, título humano, icono `lock.shield.fill`, nota `.orange` «No la borres: … usa la app Fotos».
2. **Pie de la hoja de limpieza según la selección.** `warning` calcula `review.candidates.contains { selected.contains($0.id) && $0.recoverability == .irreversible }`. Sí: `Label` rojo «Has marcado cosas que no vuelven»; no: «Se borra sin pasar por la Papelera». Dividir la `List` en `Section("Se vuelve a crear")` y `Section("No se puede recuperar")`, con confirmación (`confirmationDialog`) para la segunda.
3. **Resultado parcial honesto.** Si `report?.truncated == true`: símbolo `("exclamationmark", .orange)`, título «He revisado solo una parte», botón principal «Analizar otra vez»; «Ver análisis» como secundario `.buttonStyle(.link)`.
4. **Caducidad visible.** Antes de `scan()` en `approveCurrentReview`, fijar un mensaje que sobreviva al análisis o mostrar `alert("Ha pasado un rato", …)`: «Compruebo todo otra vez antes de borrar».
5. **Bloqueos con salida.** Tipo `BlockNotice(title, reassurance, actionTitle, action, detail)` en `cleaningCard`: máximo dos líneas, botón («Mostrar el archivo») y `DisclosureGroup("Detalle técnico")` con ruta y error. Nunca `localizedDescription` en el subtítulo.
6. **Rehacer el informe (13).** Arriba `Text("He revisado N archivos, pero no todo").font(.headline)` y `DisclosureGroup("Qué ha quedado fuera")`. Cada fila: nombre + tamaño + una frase `.callout` + `Menu("…")` para Finder y ubicación. Botón «Cerrar».
7. **Cabeceras de revisión de dos líneas.** `explanation` corta (≤ 90 caracteres) en `ReviewedCleaning.swift:27-37`; el resto en `DisclosureGroup("Más información")`. Quitar la ruta completa de las filas (`.help(c.url.path)`).
8. **Botones que digan la consecuencia.** «Ahora no» (`.link`, a la izquierda), «No borrar nada», «Liberar X» (`.borderedProminent`). En el informe, «Cerrar».
9. **Plurales y glosario.** Sustituir las frases con «1 decisiones», «1 aplazadas», «1 elementos» por `String(localized: "^[\(n) cosa](inflect: true) por revisar")` o catálogo de plurales; aplicar la tabla de vocabulario en fases, notas y avisos.

## 4. Qué no hay que cambiar

- La cifra grande de espacio libre y la tarjeta única de acción.
- «Listo cuando quieras», «Analizar y limpiar», «Lo que más ocupa», «Historial».
- La cifra dentro del botón («Liberar 1,13 GB»).
- Nada marcado por defecto en archivos personales ni en lo irreversible.
- El rojo y «No se puede deshacer» en «Vaciar la Papelera».
- «Solo es información: nada de esta lista se borra desde aquí».
- Las notas que dicen quién gestiona cada carpeta.
- «Ocultar un elemento solo lo quita de la lista; no toca ningún archivo».
- «Análisis detenido. Tus archivos se han conservado.»
- La distinción entre espacio medido y estimado (contada con palabras sencillas).
