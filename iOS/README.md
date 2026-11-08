# Espacio para iPhone

App SwiftUI (iOS 17+, Liquid Glass en iOS 26+) con el mismo concepto que la de macOS: una acción principal, **LIMPIAR**, y revisión explícita antes de quitar nada. No está instalada en ningún iPhone; solo se ha probado en el simulador (iPhone 18 Pro, iOS 27).

## Qué puede liberar (límites de iOS)
- Copias exactas de fotos y vídeos (mismo tipo, tamaño y duración, confirmadas con SHA-256 del original; se conserva el favorito o el más antiguo).
- Capturas de pantalla no favoritas y vídeos pesados (umbral 100 MB).
- Archivos grandes (≥ 25 MB) de una carpeta de Archivos elegida por el usuario.
- Temporales y cachés de la propia app.
- Nada se preselecciona. Fotos pide confirmación del sistema y mueve a «Eliminados recientemente» (30 días): el espacio vuelve al vaciarlo. La app mide y muestra el cambio real.

No puede tocar cachés de otras apps ni «Datos del sistema»: iOS aísla cada app. Pantalla «Qué puede hacer» lo explica.

## Espacio recuperado (lo que iOS permite)
- Copias exactas (SHA-256), fotos muy parecidas (Vision + miniatura 16×16), capturas, grabaciones y vídeos pesados: siempre con revisión y «Conservar todo».
- **Optimizar**: capturas/fotos PNG → HEIC y vídeos ≥1080p → HEVC más ligero; la copia se guarda con la misma fecha y lugar antes de ofrecer el original.
- **iCloud Drive**: en una carpeta elegida, quita la descarga local (el archivo sigue en iCloud; no se borra).
- **iCloud Fotos**: distingue lo que ocupa espacio en el iPhone de lo que vive solo en iCloud y no lo propone para borrar.
- El espacio de Fotos solo vuelve al vaciar «Eliminados recientemente»: la app lo recuerda y abre Fotos.

## Widgets y Dynamic Island
- Widget «Espacio libre» (`Widget/`, código compartido en `Shared/`): pequeño, mediano, grande (con accesos a Limpiar, Lo que más ocupa e Historial) y de pantalla bloqueada (circular, rectangular, en línea). Se actualiza cada 15 min y cuando la app mide el disco.
- Live Activity con Dynamic Island (compacta, mínima y expandida) mientras corre LIMPIAR; pasa a «Revisar» y termina al acabar.
- Esquema `storageautopilot://clean | review | consumers | history`. Con `-widgetGallery YES` (DEBUG) la app dibuja los widgets a tamaño real.

## Compilar
```sh
cd iOS && xcodegen generate
xcodebuild -project StorageAutopilotiOS.xcodeproj -scheme StorageAutopilot -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build
```
Argumentos de prueba: `-largeVideoMB <n>` y, solo en DEBUG, `-autoClean YES`.

## Pruebas
```sh
xcodebuild -project StorageAutopilotiOS.xcodeproj -scheme StorageAutopilot -destination 'platform=iOS Simulator,name=iPhone 18 Pro' test
```
`Tests/` cubre el escáner de carpetas, la capacidad, el historial y la selección. `UITests/` recorre LIMPIAR → revisión → mover en el simulador (borra fotos de prueba del simulador; vuelve a añadirlas con `xcrun simctl addmedia`).

## Pendiente / notas
- Tamaños de recursos de Fotos mediante las claves KVC `fileSize` y `locallyAvailable` (PhotoKit no tiene API pública de tamaño); revisar antes de una distribución en App Store.
- Sin probar aún: el diálogo de borrado de Fotos y el selector de carpeta (requieren toques en el simulador). Sin aviso de poco espacio ni widget todavía.
