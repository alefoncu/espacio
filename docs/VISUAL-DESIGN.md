# Dirección visual de Espacio

Interfaz 100 % nativa de macOS, con el lenguaje de Ajustes del Sistema y Utilidad de Discos.

## Estructura

- Ventana con barra de título unificada y `NavigationSplitView`: barra lateral (Limpieza · Lo que más ocupa · Historial), atajos ⌘1, ⌘2 y ⌘3 en el menú Visualización.
- El subtítulo de la ventana muestra el estado (Listo, Analizando…, Completado…).
- Pantalla Limpieza con carácter de app de Apple (Fitness, Tiempo, widgets): tarjeta principal con anillo de espacio libre y cifra en SF Rounded, veredicto honesto (holgado / justo < 15 % / poco < 10 GB), tarjeta de limpieza con símbolo animado (pulse al analizar, bounce al terminar) y botón cápsula, tarjetas de herramientas y de actividad.
- Barra lateral con iconos de color en cuadrado redondeado, como Ajustes del Sistema (azul Limpieza, morado Lo que más ocupa, naranja Historial).
- Resto de secciones en formularios agrupados (`Form` con `.formStyle(.grouped)`), `LabeledContent`, `DisclosureGroup` y `ContentUnavailableView`.
- Resumen del disco con el icono real del volumen y una barra Usado / Disponible como en Ajustes › General › Almacenamiento.
- Decisiones en hojas estándar: cabecera con SF Symbol, lista con casillas y filas alternas, barra inferior con botón por defecto (`.borderedProminent`) y Cancelar (Esc).

## Sistema

Los tokens de `Sources/StorageAutopilot/DesignSystem.swift` apuntan a colores semánticos del sistema: fondo de ventana, etiquetas primaria/secundaria, separadores y el color de acento elegido por el usuario. Rojo solo para acciones irreversibles; naranja para avisos (poco espacio, falta de acceso). Tipografía SF Pro con estilos de texto del sistema; cifras tabulares.

## Movimiento y accesibilidad

Animaciones del sistema (0,25 s) y transiciones de SF Symbols; Reducir movimiento las desactiva. Controles nativos con etiquetas de accesibilidad y atajos de teclado (Intro para la acción principal, Esc para detener o conservar).

## Icono

Anillo blanco abierto con un pequeño círculo que sale por la abertura («respiro»: espacio que vuelve a haber) sobre una baldosa azul claro-a-cobalto con luz suave arriba. Mismo motivo que el anillo de espacio libre de la app. `scripts/generate-icon.swift` lo dibuja con Core Graphics: baldosa de 824 pt con retícula de Apple en el lienzo de 1024 para macOS (maestro `Resources/Brand/AppIcon-respiro.png`) y cuadrado opaco a sangre para iOS. `scripts/generate-icon.sh` genera `Resources/AppIcon.icns` y `iOS/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png`.

## Color y carácter

Tarjeta principal con degradado vivo (azul-índigo; naranja-rojo si queda poco espacio) y contenido en blanco, como Fitness o Tiempo. Herramientas como tarjetas de color con glifo blanco, estilo Atajos, con elevación al pasar el ratón. El resto sigue con superficies nativas neutras y resumen del disco en la barra lateral.

## Liquid Glass

En macOS 26 o posterior las tarjetas (`widget`, `colorGlass`), la cápsula del veredicto, el resumen de la barra lateral y los botones principales usan `glassEffect` y los estilos `.glass` / `.glassProminent`; las tarjetas de herramientas son interactivas. Detrás, `AmbientBackdrop` aporta campos de color que el cristal refracta. En macOS 14 y 15 se mantienen las superficies con degradado y borde fino (`#available`).

## Widget de escritorio

`Sources/StorageWidget` es una extensión de WidgetKit («Espacio libre») empaquetada por `scripts/build-app.sh` en `Contents/PlugIns/StorageWidget.appex` (sandbox activado, firmada con la misma identidad). Lee la capacidad del volumen directamente, sin compartir datos con la app, y se actualiza cada 15 minutos o cuando la app mide el disco.

- **Pequeño:** anillo de espacio libre con la cifra y el veredicto.
- **Mediano:** anillo, volumen, veredicto, barra Usado / Libre.
- **Grande:** lo anterior más accesos directos a Analizar y limpiar, Lo que más ocupa e Historial.

Mismo lenguaje que la app: degradado azul-índigo, naranja-rojo con menos de 10 GB. Los accesos usan el esquema `storageautopilot://scan | consumers | history | overview`, gestionado en `HomeView`.

## Movimiento

Un solo vocabulario en `AppTheme`: `feedback` (snappy, 0,22 s) para hover y pulsación, `transition` (smooth, 0,3 s) para cambios de contenido y `entrance` (muelle suave) para entradas. Los controles se elevan al pasar el cursor (`hoverLift`), las filas se resaltan (`rowHover`), las listas entran en cascada corta (máx. ~0,25 s) y las pestañas se funden. Al terminar una limpieza, un pequeño destello (`SparkleBurst`) sale del icono de estado. Todo se omite con Reducir movimiento.

## Revisión de fidelidad con Apple

- Colores solo del sistema (`.blue`, `.indigo`, `.orange`, `.red`, `.purple`, `.green`, `.gray`) o semánticos; sin valores RGB propios. El degradado del disco es azul→índigo y pasa a naranja→rojo con poco espacio.
- Tipografía SF estándar con estilos de texto del sistema; SF Rounded solo en las cifras grandes (espacio libre, estadísticas), como en Fitness.
- Símbolos SF coherentes con los de las apps de Apple: `internaldrive`, `chart.pie.fill`, `clock.arrow.circlepath`, `sparkles`, `checkmark.seal.fill`, `lock.shield`; iconos de barra lateral en cuadrado redondeado de color como Ajustes del Sistema.
- Fondo con un único resplandor del color de estado, sin mezclar tonos.

Los widgets se adaptan a claro y oscuro: fondo `windowBackgroundColor` con un velo del color de estado, texto primario/secundario del sistema y color solo en el anillo, la barra y el veredicto. Con escritorio tintado, esos elementos se marcan `widgetAccentable` y el sistema los recolorea. Se usan los márgenes estándar de WidgetKit.

## Inspiración Apple Design Awards (2024-2026)

- **Ajustes (⌘,)**: inicio de sesión, umbral de aviso (5-50 GB), háptica, sonido, insignia del Dock, extra de barra de menús y ocultos. Claves en `Prefs` (`Experience.swift`).
- **Accesibilidad**: VoiceOver con frase única en el anillo, gráfica y progreso; acciones de VoiceOver en filas; Reducir transparencia y Aumentar contraste sustituyen el cristal por superficies opacas; Diferenciar sin color añade símbolos (aviso en la barra lateral, apps/carpetas en el mapa); filas enfocables con teclado (espacio = vista previa, Intro = Finder, ⌘Y en la revisión).
- **Interacción**: Quick Look, menú contextual (vista previa, Finder, copiar ruta, Terminal, ocultar de la lista), arrastrar al Finder, mapa de tamaños (pulsar una carpeta abre una hoja con su contenido, nivel a nivel y de solo lectura; la exploración dentro del propio mapa cerraba la app por un fallo de maquetación de AppKit y se sustituyó por la hoja), introducción de 3 pasos en el primer uso, «Revisar más tarde» con selección guardada (caduca a los 5 min) y tiempo restante estimado.
- **Delight**: háptica y sonido «Glass» al terminar (desactivables), progreso en el icono del Dock, tono cálido en los textos.
- **Visuales**: gráfica de tendencia con color según estado, umbral, selección con cursor y animación de dibujo; resumen «Tu mes» orientado al progreso.
- **Localización**: `Resources/en.lproj/Localizable.strings` (español de origen). Los textos estáticos que genera `StorageCore` se traducen con `L()` (clave = texto en español); las frases con cifras siguen en español.
- **App Intents/Atajos**: implementados en `Intents.swift` (consultar espacio libre, analizar, abrir lo que más ocupa, abrir el historial; solo lectura o abren la app). `scripts/build-app.sh` genera sus metadatos con el procesador de Xcode; si falla, la app se instala sin Atajos.
- **No implementado**: Control Center y sugerencia en el widget (sin App Group no comparte datos con la app). Sustitutos: menú del Dock y extra de barra de menús.
