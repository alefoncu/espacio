# Briefing de Espacio

Actualizado el 19 de noviembre de 2026. Basado en el análisis del código, la documentación (`README.md`, `CONCEPTO_DEL_PRODUCTO.md`, `docs/`) y la app instalada.

## 1. Resumen ejecutivo

**Espacio** es una app nativa de macOS (SwiftUI) que entiende cómo se ocupa el disco del Mac, explica por qué se llena y recupera espacio con la acción menos destructiva posible. De cara al usuario tiene **un solo botón, LIMPIAR**; por dentro hay un motor de análisis, planificación y ejecución con una política de seguridad muy conservadora.

Principio rector: *seguridad de los datos → corrección → reversibilidad → espacio recuperado → rendimiento → apariencia.* Ante la duda, la app no borra: conserva, aplaza o pregunta.

Existe además una versión para iPhone (SwiftUI, iOS 17+) con el mismo concepto, aún sin instalar en ningún dispositivo (solo probada en simulador).

| Dato | Valor |
| --- | --- |
| Nombre visible | Espacio (antes «Respiro» y «Storage Autopilot») |
| Versión instalada | 0.8.0 (build 9) según `Info.plist` |
| Bundle ID | `local.storageautopilot.mac` |
| Instalación | `~/Applications/Espacio.app` |
| Plataforma | macOS 14+ (Liquid Glass en macOS 26+), Swift 6, SwiftPM |
| Firma | Apple Development estable (Team `C9R2YXEK6Z`), Hardened Runtime, fuera de App Sandbox, sin helper root |
| Repositorio | `github.com/alefoncu/espacio` (rama `main`) |
| Idiomas | Español (origen) e inglés (`en.lproj`) |

## 2. Qué hace la app

1. **Comprueba el acceso real** (Acceso total al disco concedido manualmente; se verifica con lecturas reales por ubicación en cada sesión, nunca con un booleano guardado).
2. **Analiza** el volumen Data con cobertura amplia: caches, temporales, registros, Descargas, DerivedData, herramientas de desarrollo, Docker/VMs, modelos de IA, software creativo, nube local, etc. Con límites explícitos de recursos (2 M de elementos; 100.000 en emergencia).
3. **Clasifica** cada candidato con confianza, riesgo, recuperabilidad e importancia por separado.
4. **Propone lotes** agrupados y nunca preseleccionados (caché npm verificada, instaladores y descargas antiguas, simuladores de Xcode, imágenes de Docker sin usar, cachés de desarrollo…).
5. **Ejecuta solo tras revisión explícita**, con diario, captura privada, revalidación y rollback.
6. **Mide el cambio real** de espacio libre y lo distingue de lo movido a la Papelera.

### Pantallas y funciones de la interfaz
- **Limpieza** (Home): tarjeta con anillo de espacio libre, veredicto (holgado / justo / poco) y botón único que pasa a DETENER y LISTO.
- **Lo que más ocupa**: ranking de solo lectura, mapa de espacio (treemap), pestaña de apps «sin abrir desde hace N meses» y archivos >500 MB, con acceso a Finder y Quick Look.
- **Historial**: gráfica de espacio libre (medición cada 5 min con la app abierta) y registro de cada limpieza con lo quitado y el aumento medido.
- **Ajustes** (⌘,): inicio de sesión, umbral de aviso (5–50 GB), háptica, sonido, insignia del Dock, extra de barra de menús.
- **Aviso de poco espacio**: notificación con menos de 10 GB libres, indicando cuánto se puede recuperar sin tocar archivos personales.
- **Extras de plataforma**: Touch Bar nativa (AppKit), widget de escritorio WidgetKit (pequeño/mediano/grande), App Intents (Atajos y Spotlight; solo lectura o abrir la app), menú del Dock, esquema de URL `storageautopilot://scan|consumers|history|overview`, ⌘Z para deshacer el último movimiento a la Papelera.
- **Accesibilidad**: VoiceOver, Reducir transparencia/movimiento, Aumentar contraste, Diferenciar sin color, navegación por teclado.

## 3. Estado de las capacidades de ejecución

Capacidades de borrado/traslado **disponibles hoy**, siempre con aprobación explícita y reversibilidad cuando es posible:

- Caché npm (blobs SHA-512 verificados, ≥14 días, lote máx. 256 archivos).
- Instaladores DMG/PKG/XIP y documentos admitidos de Descargas → Papelera, con segunda revisión para eliminar definitivamente solo el lote propio (vaciar la Papelera es una decisión aparte, irreversible y nunca preseleccionada).
- Objetos de compilación Mach-O de Xcode (limitados; en producción aplazados mientras no haya comprobación de actividad con API pública).
- Desde 0.8.0: purga de cuarentena de cachés de solo lectura, simuladores de Xcode (`simctl delete`), imágenes Docker sin usar en Colima, y más cachés regenerables (pub, Expo, Android, CocoaPods, Xcode docs). Desde 0.9.0: Bun, Yarn, Cargo, rustup, Conda, Unity, Adobe, Maven, NuGet.

**Bloqueado por código** (no solo por interfaz): automatización general (`RolloutPolicy.productionMutationValidated = false`), archivado transaccional real, evicción real de nube (nunca hay fallback EVICT → DELETE) y Autopilot posterior.

## 4. Arquitectura

```
Package.swift (SwiftPM, tools 6.0, macOS 14)
├─ StorageCore        (librería, ~3.600 líneas)  Motor sin UI
├─ StorageAutopilot   (ejecutable, ~2.800 líneas) App SwiftUI/AppKit
├─ StorageWidget      (ejecutable, ~270 líneas)  Extensión WidgetKit
└─ StorageCoreTests   (~1.600 líneas)            Suite con fixtures sintéticos
iOS/                  App iPhone independiente (XcodeGen), widget y Live Activity
scripts/              build-app.sh, generate-icon, check-touchbar
docs/                 ADR-001, SPEC-AUDIT, API-AUDIT, TEST-MATRIX, VISUAL-DESIGN
Resources/            Info.plist, iconos (Respiro.icon), localización, privacidad
```

### Módulos clave de `StorageCore`
| Área | Archivos |
| --- | --- |
| Acceso y capacidades | `Access`, `Topology`, `Filesystem`, `Safety` (NeverTouch) |
| Descubrimiento y escaneo | `Scanner`, `Discovery`, `Knowledge`, `XcodeAnalysis`, `PackageMeasurement`, `CandidateRetention` |
| Inteligencia y planificación | `Intelligence`, `Assessment`, `Planning`, `Metrics`, `History`, `Snapshots` |
| Duplicados y consumidores | `Duplicates`, `LargestConsumers` |
| Nube | `Cloud` (adaptadores con timeout y cancelación) |
| Ejecución | `ReviewedCleaning` (el más grande, 558 líneas), `SmartCleaning`, `NpmCache`, `Journal` |
| Recursos del sistema | `ResourceMonitor`, `Activity`, `AsyncDeadline`, `SafeArithmetic` |
| Reglas declarativas | `Rules/Knowledge.json` (ubicaciones conocidas), `Rules/Policy.json` (políticas y gates) |

### Decisiones técnicas importantes
- **Fuera de App Sandbox** y como usuario normal; Full Disk Access concedido a mano. No se toca TCC, SIP ni FileVault. Detalle en `docs/ADR-001.md`.
- **Firma estable** para que los permisos sobrevivan a las recompilaciones (la firma ad hoc anterior los perdía).
- **Solo APIs públicas**: se retiró libproc; la actividad de apps se observa con NSWorkspace y bloqueos POSIX, sin pretender probar ausencia universal de descriptores abiertos.
- **Reglas locales y versionadas**, sin descargar código, sin ML, sin telemetría ni subidas.
- **Ejecución transaccional**: diario previo → revalidación de identidad/volumen/flags → traslado atómico a cuarentena privada → comprobación → eliminación por descriptor; los fallos restauran sin sobrescribir. Recuperación de interrupciones sin repetir.
- **Adaptación al sistema**: batería, modo de bajo consumo, presión térmica y de memoria reducen o pausan el trabajo; los hashes se acotan (512 MB).

## 5. Compilar, probar y desplegar

```sh
./scripts/build-app.sh                         # compila, empaqueta, firma e instala en ~/Applications
swift test --scratch-path /tmp/storage-autopilot-v2
./scripts/check-touchbar.sh
```

`build-app.sh` compila en release, genera metadatos de App Intents, empaqueta el widget, firma, verifica y **sustituye el bundle instalado** (se niega si la app está abierta). Usa un directorio temporal para evitar que los atributos de iCloud Drive invaliden la firma. Si macOS pide renovar el permiso tras recompilar, lo concede el usuario manualmente.

**Regla del proyecto (`AGENTS.md`):** todo cambio debe llegar a `~/Applications/Espacio.app`: compilar, cerrar la instancia anterior, sustituir, verificar firma, reabrir y comprobar lo visible. No basta con dejar fuentes o un bundle en `build/`.

## 6. Calidad y pruebas

- Suite XCTest con **fixtures sintéticos**; ninguna prueba destructiva usa datos reales. Ejecución del 19 de noviembre de 2026: 145 pruebas, 0 fallos (`swift test`). La app de iPhone no se ha probado en este análisis.
- Cubre identidad y contenido cambiado, symlinks/hardlinks, sparse/clones APFS, paquetes como unidades, NeverTouch, acceso denegado vs ausente, nube, diario e interrupciones, duplicados, presión de recursos y restauración.
- iOS: tests de lógica y UITests del flujo LIMPIAR → revisión → mover.

## 7. Límites y deuda conocida

- **Validación real pendiente**: matriz TCC/FDA (revocación), proveedores cloud reales, volúmenes externos, sleep/wake, fallo eléctrico, presión térmica/memoria. Detalle en `docs/TEST-MATRIX.md`.
- **Cobertura parcial por diseño**: zonas sensibles omitidas, jerarquías protegidas, topes de recursos. En una pasada real (0.7.0) se examinaron 163.211 elementos y el informe quedó marcado como parcial.
- **Sin ejecutores especializados completos** para todos los ecosistemas; clasificar no equivale a autorizar el borrado.
- **No se promete** equivalencia con «Datos del sistema» de Apple ni bloques APFS exclusivos; los GB lógicos no se presentan como recuperación.
- **Distribución externa** exige Developer ID y notarización (hoy solo firma local Apple Development).
- **Pendientes técnicos**: archivado transaccional y evicción cloud reales, helper privilegiado vía SMAppService (no instalado), análisis incremental FSEvents entre sesiones, Control Center y sugerencia en el widget.
- **iPhone**: tamaños de PhotoKit vía claves KVC no públicas (revisar antes de App Store); diálogo de borrado de Fotos y selector de carpeta sin probar.

### Inconsistencias documentales detectadas
- El `README.md` abre diciendo «Versión 0.7.0», pero incluye secciones 0.8.0 y 0.9.0, y el `Info.plist` instalado indica 0.8.0 (build 9). Conviene unificar la versión.
- `CONCEPTO_DEL_PRODUCTO.md` y `docs/SPEC-AUDIT.md` describen el estado en 0.7.0; no reflejan aún los ejecutores de 0.8.0/0.9.0 (simuladores, Docker, nuevas cachés).
- `docs/VISUAL-DESIGN.md` describe la estructura con barra lateral (NavigationSplitView), mientras el README y el concepto hablan de una sola pantalla sin pestañas; la UI actual combina Home con «Lo que más ocupa» e Historial.
- `Policy.json` mantiene `safeCleaningRules: []` y `developmentStage: "shadow"`, de modo que las reglas de borrado de 0.8.0+ residen en código (`SmartCleaning`/`ReviewedCleaning`), no en la política declarativa.
- `docs/VISUAL-DESIGN.md` indica que App Intents no estaba implementado; ya existe `Intents.swift` y `build-app.sh` genera sus metadatos.

## 8. Mapa rápido para quien retome el proyecto

| Si quieres… | Mira en… |
| --- | --- |
| Entender el producto | `CONCEPTO_DEL_PRODUCTO.md` |
| Ver qué está implementado | `README.md`, `docs/SPEC-AUDIT.md` |
| Cambiar qué se puede limpiar | `Sources/StorageCore/SmartCleaning.swift`, `ReviewedCleaning.swift`, `Rules/Knowledge.json` |
| Tocar las protecciones | `Sources/StorageCore/Safety.swift` |
| Cambiar la UI | `Sources/StorageAutopilot/App.swift` (modelo y Home), `InsightSheets.swift`, `DesignSystem.swift` |
| Touch Bar / Atajos / Ajustes | `NativeTouchBar.swift`, `Intents.swift`, `Experience.swift` |
| Widget | `Sources/StorageWidget/StorageWidget.swift` |
| Empaquetar e instalar | `scripts/build-app.sh` |
| Pruebas | `Tests/StorageCoreTests/`, `docs/TEST-MATRIX.md` |
| App de iPhone | `iOS/README.md` |
