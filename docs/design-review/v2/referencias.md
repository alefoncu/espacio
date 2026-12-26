# Referencias de interfaz para «Espacio»

Fecha: 25-12-2026. Objetivo: extraer patrones (no marca ni arte) para una app de una sola acción, ventana de unos 760 × 700, muy prudente con el borrado.

## Alcance y fiabilidad

- Fuente: texto de páginas oficiales, documentación y reseñas. **No he visto las capturas ni he probado esas apps**: sobre su aspecto solo afirmo lo que dice el texto. Antes de decidir detalles visuales conviene mirar las capturas en las URLs.
- «Qué hace bien» combina lo que dicen las fuentes con mi valoración; las propuestas son mías.
- La página de ayuda de «Cleanup» de CleanMyMac dio 404. No encontré ninguna utilidad de limpieza o disco para Mac con un Apple Design Award.

## 1. Referencias

### CleanMyMac (MacPaw)
- **Pantalla principal:** módulos en barra lateral; Smart Care reúne todo en un solo botón de análisis.
- **Resultados:** un mosaico por área con su cifra, casilla para omitirla, botón «Review» para el detalle y un «Run» final. Separa bien resumen y detalle.
- **Disco (Space Lens):** burbujas proporcionales al tamaño de carpetas y archivos.
- **A no copiar:** según su ayuda, todas las tareas vienen marcadas, y Cleanup preselecciona también la Papelera. Contradice nuestra prudencia. El catálogo de seis módulos contradice «una sola acción».
- Fuentes: [Smart Care](https://macpaw.com/support/cleanmymac/knowledgebase/smart-care), [Space Lens](https://macpaw.com/support/cleanmymac/knowledgebase/space-lens), [MacStories](https://www.macstories.net/reviews/macpaw-updates-cleanmymac-with-a-fresh-design-and-new-tools/)

### DaisyDisk
- **Disco:** gráfico radial (sunburst) con el tamaño de la carpeta actual en el centro. El ancho indica tamaño; carpetas en color y archivos en gris; lo diminuto se agrupa en un sector translúcido.
- **Exploración:** señalar previsualiza en la lista lateral, pulsar entra y pulsar el centro sube.
- **Honestidad:** muestra lo restringido y el «espacio oculto» como elementos propios; marca lo que ha cambiado fuera de la app.
- **Borrado:** se arrastra a un «colector» que se puede revisar y vaciar; nada se toca hasta pulsar Delete y hay 5 segundos para cancelar. Borra sin pasar por la Papelera y rechaza carpetas del sistema y la personal. Explica por qué el espacio puede no aparecer (instantáneas).
- **A no copiar:** su gráfico característico; en nuestra ventana además deja poco sitio a la lista.
- Fuentes: [Mapa](https://daisydiskapp.com/guide/4/en/UnderstandingSunburst/), [Borrado](https://daisydiskapp.com/guide/4/en/DeletingFiles/)

### GrandPerspective
- **Disco:** mapa de árbol (rectángulos proporcionales al área); color configurable por tipo, carpeta, antigüedad, etc.
- **Inspección:** Vista Rápida, Mostrar en Finder, búsqueda y filtros; volver a analizar para comparar.
- **A no copiar:** densidad para expertos; las reseñas lo tachan de anticuado o poco amable.
- Fuentes: [web oficial](https://grandperspectiv.sourceforge.net/), [comparativa (Nektony, competidor)](https://nektony.com/reviews/best-disk-space-analyzer-for-mac)

### OmniDiskSweeper
- **Hace bien:** lista de mayor a menor, sin adornos; se entiende al instante. Permite abrir o enviar a la Papelera.
- **A no copiar:** sin mapa ni explicación de qué es cada cosa ni del riesgo.
- Fuente: [Omni Group](https://www.omnigroup.com/more)

### Pearcleaner y AppCleaner
- **AppCleaner:** una ventana que es zona de arrastre; soltar, revisar archivos relacionados, borrar. Modelo de flujo mínimo en tres pasos.
- **Pearcleaner:** lista de apps en barra lateral con buscador, búsqueda de huérfanos, sensibilidad y exclusiones configurables. Las reseñas aconsejan revisar bien lo que encuentra.
- **Para nosotros:** la simplicidad de AppCleaner para el camino principal; la profundidad solo al pedir detalle.
- Fuentes: [AppCleaner](https://freemacsoft.net/appcleaner/), [Pearcleaner](https://github.com/alienator88/Pearcleaner), [comparativa (MacPaw, competidor)](https://cleanmymac.com/blog/pearcleaner-vs-appcleaner)

### Ajustes del Sistema › General › Almacenamiento
- **Hace bien:** vocabulario que el usuario ya conoce; barra por categorías, lista de categorías con detalle, recomendaciones como filas con una frase que dice la consecuencia.
- **Límite:** categorías como «Datos del Sistema» no explican qué contienen.
- Fuentes: [Recomendaciones](https://support.apple.com/guide/mac-help/sysp4ee93ca4/mac), [Liberar espacio](https://support.apple.com/102624), [Ajustes de almacenamiento](https://support.apple.com/guide/mac-help/mchl3d437fbc/mac)

### Otras
- **Hyperspace** (duplicados): dice cuánto recuperarías antes de pagar o actuar, agrupa en una ventana de revisión y comprueba antes y después. [Ficha](https://apps.apple.com/app/id6739505345)
- **Mole:** categorías ordenadas por seguridad, confirma antes de actuar. La reseña critica texto blanco ilegible sobre fondo claro y animación gratuita. [Reseña (OWC)](https://eshop.macsales.com/blog/98567-mole-brings-5-absolutely-clutch-mac-utilities-into-one-orbit/)
- **iStat Menus:** lectura compacta y detalle a un clic. [Web](https://bjango.com/mac/istatmenus/)
- **Apple Design Awards 2025:** no figura ninguna utilidad de sistema; sirven como listón general (p. ej. iA Writer, finalista en Interacción). [Lista](https://developer.apple.com/design/awards/2025/)
- **HIG, alertas:** reservar la alerta para lo que no se puede deshacer; incluir «Cancelar»; botones con verbo concreto. [Alerts](https://developer.apple.com/design/human-interface-guidelines/alerts)

## 2. Patrones a adoptar en Espacio

Parto del código actual (`HomeScreen.swift`, `InsightSheets.swift`): ya hay una sola ventana, anillo, cuatro grupos de riesgo, pantalla de resultado, mapa e historial. Se trata de afinar, no de rehacer.

### Reglas comunes
1. **Cada estado: una cifra, una frase y una acción prominente.** Lo demás, enlaces discretos.
2. **Mismo esqueleto** en todos los estados: cabecera (cifra), cuerpo desplazable, barra inferior fija. El botón principal no cambia de sitio.
3. **Color con un solo significado:** acento = acción; verde = hecho o regenerable; naranja = atención; rojo = irreversible. Siempre con texto o símbolo.
4. **Columna de contenido de unos 640-680 pt**, escala de espaciado 8/12/16/24/32 y un solo radio de tarjeta.
5. **Nunca fingir certeza:** «≥» para mínimos, «sin acceso» distinto de cero, parcial distinto de completo.

### Reposo
- Anillo (parte coloreada = usado), cifra libre, veredicto, objetivo («te vendría bien liberar X») y botón «Analizar mi Mac».
- Debajo, una línea con la última limpieza. «Lo que más ocupa» e «Historial», solo en la barra de herramientas.
- El concepto del producto dice «LIMPIAR»: como el primer paso solo analiza, mantener «Analizar mi Mac».

### Analizando
- El mismo anillo pasa a progreso, sin saltos de tamaño.
- Cifra acumulada encontrada como protagonista secundario y el lugar actual en palabras humanas.
- Lista corta de 3-4 etapas (cachés, desarrollo, Descargas, Papelera) con estado pendiente / en curso / hecho y su subtotal (Smart Care aporta la idea de áreas). Solo si el motor conoce de verdad esas etapas.
- «Detener» secundario con Esc. Sin animación decorativa.

### Resultados por grupos de riesgo
- **Cabecera:** «Puedes liberar X» (solo lo marcado por defecto) y una barra segmentada fina con los grupos, al estilo de la barra de Almacenamiento, con leyenda.
- **Grupos como resumen primero** (idea «Review» de CleanMyMac, sin hojas): «Se regenera solo» abierto con 3-5 filas; «Decides tú», «Descargas» y «Papelera» plegados con total y nº de elementos. Hoy todos se abren por defecto.
- **Nada arriesgado marcado.** Sin «Todos» en el grupo irreversible (ya es así: conservarlo). Casilla de grupo de tres estados en los demás.
- **Fila:** icono real, nombre, una consecuencia en lenguaje llano, barra proporcional discreta, tamaño alineado y botón de información con ruta, Vista Rápida y Finder.
- **Barra inferior como «colector»** (DaisyDisk): «N marcados · X», desglose «se libera ahora Y / a la Papelera Z» y botón con verbo y cifra. «No borrar nada» siempre visible.
- **Antes de actuar:** una sola confirmación y solo si hay algo irreversible, con lo que se borra, cuánto y botón «Borrar para siempre». Cancelar nunca destructivo.

### Hecho
- Cifra **medida**, no estimada, y comparación «antes → después» en una barra.
- Tres líneas separadas: liberado, en la Papelera (con «Deshacer») y omitido (con motivo).
- Si el espacio no aparece todavía, explicarlo (instantáneas), como hace DaisyDisk.
- Detalle plegado y botón «Listo». Sin confeti; un movimiento breve y respetando Reducir movimiento.

### Mapa de lo que más ocupa
- Conservar el mapa de árbol (cabe mejor en 760 pt que un radial) y **enlazarlo con la lista**: señalar en uno resalta en la otra.
- **Profundizar en la misma vista** con ruta de migas, no en una hoja (el proyecto anota un fallo de AppKit al intentarlo: resolverlo o probarlo antes).
- Bloque «Otros» para lo pequeño y bloques propios para «sin acceso» y «no medido», de modo que las cifras cuadren con el disco.
- Color por categoría (3-4, con los mismos nombres que en Ajustes) en lugar de solo app / carpeta; usar colores semánticos, no RGB fijos como ahora.
- Solo lectura, dicho una vez. Vista Rápida y Mostrar en Finder en cada elemento.

### Historial
- Una cifra principal («recuperado este mes») y dos secundarias.
- Gráfica de GB libres con marcas de cada limpieza sobre la línea, para ver si sirvió y cuándo se volvió a llenar.
- «Qué ha crecido» como filas con barra y acceso al mapa.
- Lista de limpiezas agrupada por mes, plegada; la explicación larga de la gráfica pasa a un botón de ayuda.

## 3. Lo que no adoptar
- Catálogo de módulos o barra lateral en la pantalla principal.
- Preselección amplia que incluya Papelera o datos personales.
- Puntuaciones de «salud», alarmas rojas sin motivo o urgencia artificial.
- Mascotas, ilustraciones 3D, planetas u otros adornos ajenos.
- Texto blanco sobre fondos claros o translúcidos sin comprobar contraste, también con la ventana sin foco.

## 4. Prioridad sugerida
1. Resultados: plegado por riesgo, barra segmentada y barra inferior con desglose.
2. Esqueleto y tokens comunes a todos los estados.
3. Mapa enlazado con la lista y con «Otros» / «sin acceso».
4. Analizando con etapas; Hecho con antes y después.
5. Historial con marcas de limpieza.
