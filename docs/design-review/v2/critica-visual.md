# Crítica de diseño visual de «Espacio» (v2)

Base: las capturas de `shots/before` (claro y oscuro, datos de ejemplo) y el código de `Sources/StorageAutopilot/`. No se ha modificado código. Las medidas van en puntos (las capturas son @2x; ventana de 940 × 680 pt). Las franjas amarillas del widget y los iconos cruzados de «Aplicaciones» (GarageBand con icono de Mail) son del entorno de captura y no se juzgan.

Severidad: **Crítica** (rompe la comprensión o la confianza), **Alta**, **Media**, **Baja**.

## Veredicto

La app ha pasado de un tablero de colores a una columna limpia y prudente. Ahora el problema es el contrario: **es anónima**. Fondo gris, anillo, título, botón azul del sistema: podría ser cualquier panel de Ajustes. Falta una idea visual propia que explique el producto (qué ocupa, qué se puede recuperar sin riesgo, qué queda), la composición queda colgada arriba con un tercio de ventana muerto, y cada vista habla un dialecto distinto (héroe centrado, tarjetas, formulario agrupado, hoja modal). Hoy es un prototipo correcto, no una app de premio.

Lo que hay que conservar: una sola pantalla, una sola acción, textos humanos, riesgo agrupado, «Nada se borra sin tu permiso», controles nativos.

---

## Problemas transversales

1. **Alta. Sin identidad.** Tres marcas distintas: icono (disco azul pastel con destello), app (anillo naranja y botón azul del sistema) y widget (anillo azul-índigo sobre velo azul). `docs/VISUAL-DESIGN.md` describe además un icono de anillo que no es el del repositorio (`AppIcon-respiro-preview.png` muestra un disco).
2. **Alta. El anillo no cuenta nada útil.** Un arco casi cerrado de un solo color con la cifra de lo *libre* dentro: se pinta lo usado y se rotula lo libre. No muestra lo único que distingue a la app: cuánto es recuperable.
3. **Alta. Lienzo sin componer.** En inicio, el contenido acaba hacia y≈470–520 pt de 680 y deja 150–200 pt vacíos abajo; el anillo casi toca la barra (32 pt).
4. **Alta. Barra de herramientas apagada.** «Lo que más ocupa» e «Historial» se ven grises, como desactivados, en dos cápsulas pegadas con bordes casi invisibles.
5. **Alta. Contraste en claro.** Texto verde de estado sobre gris ≈1,9:1 (analizando); naranja de 11 pt ≈1,9:1 (Aplicaciones). Ambos por debajo de 4,5:1.
6. **Media. Dos formas de botón.** El principal sale como rectángulo redondeado (se pide `.capsule` en `HomeScreen.swift`), «Detener» y «No borrar nada» como cápsulas. Conviven en el mismo pie (Resultados) y en «Limpieza hecha».
7. **Media. Oscuro plano.** Fondo gris medio (~#333534), barra más clara que el contenido y tarjetas que no se separan del fondo. Sin profundidad.
8. **Media. Tipografía sin escala.** Cifras de 40, 44, 32, 30 y ~24 pt según la vista; títulos de 17, 22 y 30 pt; texto explicativo de 12–13 pt gris que carga con casi toda la información.

---

## Vista por vista

### 1. Inicio: justo (`idle`)

**Me gusta**
- Una sola columna y una sola acción; el botón de 236 pt domina.
- La cifra en SF Rounded Bold es lo primero que se lee.
- Veredicto con símbolo y palabras, no solo color.
- «Última limpieza» y la promesa de seguridad son discretas y útiles.

**No me gusta**
- **Alta.** Anillo genérico de 232 pt: 40 % del alto útil para un único dato.
- **Alta.** El 94 % del anillo está naranja: domina la pantalla y compite con el botón azul (naranja contra azul, máxima vibración).
- **Media.** Cinco elementos centrados apilados (veredicto, párrafo, botón, historial, candado) con separaciones casi iguales (22 pt): todo parece igual de importante.
- **Media.** «21,45 GB»: precisión falsa junto a «unos»; y la frase parte dejando «sin riesgo.» huérfano.
- **Baja.** Título de ventana «Espacio» a la izquierda que repite lo obvio y descentra la composición.

**Propuesta**
- Bloque héroe centrado verticalmente, ancho 560 pt: arriba veredicto (13 pt semibold, cápsula sin borde con fondo del estado al 12 %), cifra 56 pt rounded + «GB libres» 20 pt, «de 245 GB» 13 pt.
- Sustituir el anillo por un **medidor «Aire»** (ver Dirección): barra gruesa 560 × 28 pt, radio 8, con usado (neutro), recuperable (menta, rayado suave antes de analizar o ausente) y libre (hueco). Si se quiere conservar el anillo por marca, 208 pt, trazo 22 pt, puntas redondeadas, tres segmentos y separación de 2 pt.
- Botón cápsula 260 × 40 pt a 24 pt del bloque. Pie anclado abajo (16 pt): candado a la izquierda, «Última limpieza» a la derecha.

### 2. Inicio: poco espacio (`low`)

**Me gusta**
- El rojo y el triángulo cambian el tono sin gritar en el texto.

**No me gusta**
- **Alta.** Se distingue de «justo» casi solo por el tono del mismo anillo; la urgencia no cambia la composición.
- **Media.** Anillo rojo al 97 %: parece un error de la app.
- **Media.** Rojo se usa aquí y para «No se puede deshacer»: dos significados.

**Propuesta**
- Coral/rojo solo en el veredicto y en el tramo libre (marcarlo con un contorno), usado en neutro. Frase orientada a la acción: «Libera unos 31 GB para ir holgado». Botón igual.

### 3. Sin permiso (`access`)

**Me gusta**
- Explica la ruta exacta y ofrece un botón directo.

**No me gusta**
- **Alta.** Es el inicio con otro título: el anillo gigante roba atención a lo único que hay que hacer.
- **Alta.** La ruta de Ajustes es un párrafo gris centrado; no se puede seguir de un vistazo.
- **Media.** Candado naranja + anillo naranja: el aviso de permiso y el de disco se confunden.

**Propuesta**
- Pantalla propia: icono de la app 72 pt con candado, título 22 pt, 3 pasos numerados en una tarjeta de 440 pt (filas de 40 pt: «Abre Ajustes», «Activa Espacio» con un interruptor dibujado, «Vuelve aquí»). Espacio libre como línea pequeña al pie.

### 4. Analizando (`working`)

**Me gusta**
- Porcentaje grande, zona actual, contador, «Detener» y hallazgo parcial. Es la vista con mejor relato.

**No me gusta**
- **Alta.** «Ya he encontrado 1,13 GB» (la recompensa) va en tercer plano, en verde claro ilegible en modo claro.
- **Media.** «42 %» y «analizando» repiten el título «Analizando tu Mac».
- **Media.** Arco azul con extremos rectos y degradado apenas visible; sin vida.
- **Media.** Seis líneas centradas de pesos parecidos.

**Propuesta**
- La cifra central pasa a ser lo encontrado («1,13 GB recuperables», contando hacia arriba); el porcentaje es el propio arco (puntas redondeadas) y un 13 pt debajo.
- Una línea «Explorando carpetas · 122.500 elementos» con ancho fijo y cifras tabulares. «Detener» como botón secundario de la misma altura que el principal.

### 5. Resultados (`results`)

**Me gusta**
- La mejor vista: titular claro, grupos por riesgo, consecuencia en una línea, tamaños alineados, pie fijo.
- Lo personal y lo irreversible vienen sin marcar.

**No me gusta**
- **Crítica.** Titular «Puedes liberar 1,13 GB» fijo mientras el pie puede decir «6,23 GB marcados» y «Liberar 6,08 GB» (ver `confirm`): tres cifras sin explicación.
- **Alta.** El grupo irreversible queda cortado bajo el pie; lo más peligroso es lo que menos se ve. No hay mapa del total.
- **Alta.** Casilla fuera de la rejilla: se alinea ~30 pt a la izquierda del texto del grupo y los separadores arrancan en otra x; los separadores además tocan el borde derecho de la tarjeta.
- **Alta.** Primario deshabilitado (gris, casi invisible en oscuro) sin motivo visible. En la captura es efecto del modo de ejemplo (`executionBlocked`), pero en uso real ocurre con un registro a medias y `ResultsView` no muestra `model.message`.
- **Media.** Cabecera de grupo y filas tienen el mismo peso; «Ninguno» flota como enlace; chevrones y botones ⓘ añaden ruido.
- **Baja.** «No borrar nada» suena a advertencia; «Cancelar» o «Ahora no».

**Propuesta**
- Cabecera: «6,08 GB» (44 pt) que sigue a la selección, más barra apilada de 12 pt con los 4 grupos y leyenda con cifras.
- Rejilla fija: casilla 16 pt en x=16, icono de app 28 pt en x=44, texto en x=84, tamaño con columna de 90 pt. Filas de 52 pt. Separadores de x=84 a x−16.
- Grupo irreversible plegado pero siempre visible como fila-resumen encima del pie; borde rojo al 30 % solo cuando está abierto o marcado.
- Banner junto al pie explicando cualquier bloqueo.

### 6. Confirmación (`confirm`)

**Me gusta**
- Cifra y origen en la pregunta; rojo solo en la acción destructiva; «Cancelar» del mismo ancho.

**No me gusta**
- **Alta.** El botón «Borrar para siempre y liberar el resto» es largo y mezcla dos acciones; «el resto» no se cuantifica.
- **Media.** Rojo sobre rosa (~3:1) en la acción más grave; no hay icono de advertencia ni opción de continuar sin vaciar la Papelera.

**Propuesta**
- Hoja propia de 360 pt: icono Papelera 48 pt, «¿Borrar para siempre 1,19 GB?», dos líneas-resumen («Se borra para siempre · 1,19 GB», «Se libera además · 4,89 GB»), botones «Cancelar» (predeterminado), «Conservar la Papelera y liberar 4,89 GB» y «Borrar todo» (rojo sólido, texto blanco).

### 7. Limpieza hecha (`done`)

**Me gusta**
- «Has ganado 1,09 GB» y el nuevo libre: claro y celebratorio sin exceso.

**No me gusta**
- **Crítica (verificar).** `done-light.png` no muestra esta vista, sino «Falta un permiso» con «—» y el disco sin medir. Parece un fallo de captura; hay que repetirla antes de dar el modo claro por bueno.
- **Alta.** Momento de recompensa sin recompensa visual: un check plano de 56 pt y 55 % de la ventana vacía. No se ve el antes y el después.
- **Media.** El desplegable en una tarjeta alta y casi vacía; «Ver historial» (cápsula) y «Listo» (rectángulo) no hacen pareja.
- **Baja.** «1,09» frente a «1,13» prometidos sin explicación.

**Propuesta**
- Medidor «Aire» animado: el tramo menta se convierte en hueco libre. Debajo «15,3 → 16,39 GB libres».
- Lista abierta (máx. 3 filas + «y 2 más») sin tarjeta envolvente. Botones de 36 pt, ambos cápsula.

### 8. Proceso interrumpido (`failed`)

**Me gusta**
- «Tus archivos están intactos» y el detalle técnico plegado.

**No me gusta**
- **Alta.** El anillo naranja del disco parece ser el error.
- **Media.** «Detalle técnico» está alineado a la izquierda de la columna, descolgado del eje central.
- **Media.** Título genérico y frase que parte mal.

**Propuesta**
- Plantilla de estado común: símbolo 40 pt en círculo de 72 pt, título 22 pt, frase de máx. 380 pt, botón, detalle centrado. Medidor reducido a una línea al pie. Título: «No he terminado el análisis».

### 9. Análisis detenido (`stopped`)

**Me gusta**
- Tono neutro (pausa gris), correcto.

**No me gusta**
- **Media.** «Análisis detenido» aparece en el título y otra vez al empezar el párrafo.
- **Media.** Indistinguible del inicio.

**Propuesta**
- Misma plantilla de estado; texto: «No se ha borrado nada. Puedes empezar de nuevo cuando quieras.»

### 10. Sin nada / incompleto (`nothing`)

**Me gusta**
- Ya no pinta de verde un análisis parcial; explica la causa y el remedio.

**No me gusta**
- **Media.** Dos enlaces azules pegados al botón (10 pt) crean tres acciones de peso similar.
- **Media.** «Ver lo que más ocupa» duplica la barra; «informe» abre una hoja que repite lo mismo.

**Propuesta**
- Un solo enlace «Ver qué ocupa sitio», a 16 pt. Para «nada que limpiar» de verdad, ilustración del medidor en calma y sin botón principal azul.

### 11. Lo que más ocupa: Carpetas (`consumers`)

**Me gusta**
- El mapa da lectura inmediata y ya no tiene piezas mudas; iconos reales, explicaciones humanas, barras comparativas.

**No me gusta**
- **Alta.** El mapa es un muro de azul saturado (#2A5DC4) y morado: siete bloques iguales; el color no informa de lo que importa (se puede limpiar / no se toca).
- **Alta.** El selector segmentado metido en una tarjeta, más el aviso, gasta ~170 pt antes del contenido.
- **Media.** «Xcode y simula…» truncado; «Pictures», «Documents», «Downloads» en inglés.
- **Media.** Leyenda que parece dos enlaces; fila resaltada sin motivo aparente; botones «Abrir/Ir a Limpieza» de 18 pt.
- **Media.** El mapa y la lista repiten los mismos datos.

**Propuesta**
- Segmentado en la barra de herramientas (centrado, 320 pt), sin tarjeta. Aviso como subtítulo.
- Mapa de 220 pt, bloques en una rampa de un solo matiz (cobalto 100→40 %) y menta para lo recuperable; texto oscuro sobre tonos claros; etiquetas pequeñas pasan a «Otros».
- Filas de 56 pt, nombres localizados, barra de 4 pt bajo el nombre, tamaño 13 pt semibold en color primario, acciones al pasar el ratón.

### 12. Aplicaciones (`apps`)

**Me gusta**
- Lista limpia, ordenada, con el consejo de desinstalación solo donde procede.

**No me gusta**
- **Alta.** El consejo largo en naranja y repetido convierte la lista en avisos; contraste insuficiente.
- **Media.** Barra azul idéntica en todo; 320 pt de hueco inferior; «Abrir» invita a lo contrario de liberar.

**Propuesta**
- Etiqueta «Sin abrir 14 meses» (11 pt, texto #8F5300 sobre ámbar al 14 %). El «arrástrala a la Papelera» una sola vez arriba. Acción principal «Mostrar en Finder».

### 13. Archivos grandes (`files`)

**Me gusta**
- Nombre, fecha, barra y tamaño: ficha mínima y clara.

**No me gusta**
- **Alta.** Todos son el mismo documento en blanco: parece un estado de carga.
- **Media.** Sin carpeta de origen; 620 pt de separación visual entre nombre y barra.

**Propuesta**
- Miniaturas de Quick Look 32 pt; subtítulo «Películas · hace 6 meses»; barra junto al tamaño; pie «Solo archivos de más de 500 MB».

### 14. Historial (`history`)

**Me gusta**
- Tres cifras de cabecera; la línea ya es recta y deja huecos sin inventar datos; umbral visible.

**No me gusta**
- **Alta.** El gráfico parece de hoja de cálculo: rejilla densa, verticales discontinuas, puntos en todo, sin área ni valor actual, sin marcar las limpiezas (el salto del 18 dic queda sin explicar).
- **Alta.** La leyenda habla de «la barra, el mínimo y el máximo» y no se ven barras.
- **Media.** Selector de periodo a todo lo ancho (680 pt) dentro de la tarjeta.
- **Media.** «Qué ha crecido» son dos textos sin barra; queda cortado.

**Propuesta**
- Cifras sin caja (40/28/28 pt). Selector compacto de 200 pt a la derecha del título. Línea de 2 pt con área al 12 %, solo rejilla horizontal (3 líneas), punto final rotulado, marcas menta en cada limpieza con «+13,9 GB». Unidades en el eje.

### 15. Informe «Qué ocupa sitio» (`assessment`)

**Me gusta**
- Barras horizontales legibles y alineadas; dice que no borra nada.

**No me gusta**
- **Alta.** Duplica «Lo que más ocupa» con otro título, otra taxonomía y otro formato (modal).
- **Media.** Lupa con destello como cabecera (suena a IA); siete barras azules; contenido cortado contra el pie.

**Propuesta**
- Fusionar como cuarta pestaña «Resumen» (o cabecera de Carpetas) con una barra apilada tipo Almacenamiento de Ajustes; duplicados como pestaña o sección. Eliminar la hoja.

### 16. Ajustes (`settings`)

**Me gusta**
- Nativo, agrupado y corto. No hay que «diseñarlo».

**No me gusta**
- **Media.** Pies a 13 pt en color primario: pesan como los ajustes.
- **Media.** Botones sueltos como filas; «0» y botón desactivado sin utilidad.
- **Baja.** «Respuesta» mezcla háptica con Dock y barra de menús; título «Espacio» en vez de «Ajustes».

**Propuesta**
- Pies 11 pt secundarios. Secciones «General», «Avisos», «Sensaciones». Ocultar «elementos ocultos» si es 0. (La captura muestra Ajustes en una ventana grande; comprobar la ventana real de 500 pt.)

### 17. Introducción (`onboarding`)

**Me gusta**
- Tres pasos, honesta, omitible.

**No me gusta**
- **Alta.** El primer contacto es un círculo azul con lupa: plantilla genérica, sin icono ni marca.
- **Media.** Texto centrado de tres líneas; «Omitir» y «Continuar» separados 390 pt; «Continuar» sale blanco/gris, no como primario.

**Propuesta**
- Paso 1 con el icono de la app 96 pt y «Haz sitio sin miedo». Paso 2 con los cuatro niveles de riesgo dibujados. Paso 3 con el mismo esquema de pasos de `access`. Botón cápsula 260 pt centrado; «Omitir» debajo.

### 18. Widget (`widget`)

**Me gusta**
- La pieza con más personalidad: cifra clara, unidad pequeña, buenos tres tamaños.

**No me gusta**
- **Alta.** «Espacio justo» en azul aquí y naranja en la app: dos semáforos.
- **Media.** El mediano dice tres veces lo mismo (anillo, barra, «Usado/Libre») y va apretado.
- **Media.** «Nada se elimina sin tu aprobación» frente a «Nada se borra sin tu permiso».
- **Baja.** Barra usada con degradado azul-violeta y tramo libre minúsculo separado.

**Propuesta**
- Mismos colores de estado que la app. Mediano: cifra 34 pt a la izquierda, medidor «Aire» abajo a lo ancho, una línea «1,13 GB recuperables». Sin leyenda.

---

## Dirección de diseño: «Aire»

**Idea:** Espacio enseña el aire que le queda a tu Mac y el que puedes devolverle sin perder nada. Una sola pieza gráfica lo cuenta en toda la app: el **medidor Aire** de tres materias.

| Materia | Significado | Dibujo |
|---|---|---|
| Lleno | ocupado y que se queda | neutro denso (tinta al 22–28 %) |
| Recuperable | se regenera solo | menta, sólida |
| Aire | libre | hueco con contorno; se ensancha al limpiar |

Aparece en inicio, análisis, resultados, hecho, widget e icono de barra. La animación característica: al limpiar, la menta se vacía y pasa a ser aire (0,6 s; sin movimiento con Reducir movimiento).

**Color** (contraste calculado sobre el fondo de cada modo, todos ≥4,5:1)

| Papel | Claro | Oscuro |
|---|---|---|
| Fondo | #F6F7F9 | #17191E |
| Superficie | #FFFFFF | #21242B |
| Texto / secundario | #171A21 / #5C6270 | #F2F4F8 / #A7AEBC |
| Marca y acción | #2F55D4 (texto blanco 6,2:1) | #8AA2FF (texto #10131A 7,7:1) |
| Recuperable / éxito | #0B7A5C | #4FD6AE |
| Aviso | #8F5300 | #FFB454 |
| Irreversible y poco espacio | #C0232C | #FF7A7A |

Reglas: el color de estado solo en veredicto y símbolo, nunca en toda la masa del gráfico; rojo sólido solo en botones que destruyen. Esto introduce color de marca y abandona «solo colores del sistema» (`VISUAL-DESIGN.md`): es una decisión consciente que hay que validar con el dueño, y con Aumentar contraste se vuelve a colores del sistema.

**Tipografía:** SF Pro; cifras en SF Rounded. Escala única: 56 (héroe), 34 (cifra de vista), 22 (título), 15 semibold (sección), 13 (cuerpo), 11 (nota). Cifras tabulares.

**Rejilla:** base 8 pt; columna de 640 pt; márgenes 32; radios 8 (controles), 14 (tarjetas), cápsula (botones). Botón principal 40 pt de alto. Contenido centrado en vertical y pie anclado.

**Superficie:** tarjetas blancas sin borde con sombra muy suave en claro; en oscuro, superficie más clara y borde blanco al 8 %. Liquid Glass solo en barra y pie.

---

## Las 10 mejoras de mayor impacto

1. **Medidor «Aire»** de tres segmentos en lugar del anillo monocolor, en todas las vistas y el widget.
2. **Una sola cifra verdadera** en resultados: el titular sigue a la selección, con desglose por riesgo.
3. **Recompensa visible**: durante el análisis manda «GB recuperables»; al terminar, animación de antes y después.
4. **Paleta propia y semántica** (marca, menta, ámbar, rojo) unificada en app, widget e icono.
5. **Composición**: héroe centrado, columna de 640 pt, pie anclado, sin un tercio muerto.
6. **Plantilla única de estado** (permiso, error, detenido, incompleto) distinta del inicio; permiso con 3 pasos.
7. **Rejilla de resultados**: columnas fijas, filas de 52 pt, irreversible siempre visible y motivo de cualquier bloqueo.
8. **«Lo que más ocupa»**: segmentado en la barra, mapa calmado que distingue lo recuperable, informe modal fusionado.
9. **Historial legible**: gráfico con área, limpiezas anotadas, selector compacto y leyenda que coincida con lo dibujado.
10. **Acabado**: botones cápsula de dos alturas, barra de herramientas que no parezca desactivada, contrastes ≥4,5:1, escala tipográfica única y primer uso con marca.

## Pendiente de verificar antes de cerrar
- Repetir `done-light.png` (muestra otra vista).
- Comprobar en la app real el estado del botón «Liberar» y la ventana de Ajustes.
- No hay captura de: duplicados desplegados, hoja de carpeta, barra de menús, pasos 2 y 3 de la introducción, «holgado» (espacio de sobra).
