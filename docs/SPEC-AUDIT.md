# Auditoría de la especificación v6

Fecha: 2026-10-08. La implementación no se declara completa. Estado actual: lectura, Shadow/planner y ejecución explícitamente revisada de caché npm verificada, documentos/instaladores hacia Papelera, lote propio de Papelera y objetos intermedios Mach-O de Xcode. La automatización general sigue bloqueada. La autorización para desarrollar no sustituye la validación real previa a las etapas destructivas que exige la propia especificación.

| Apartados v6 | Estado aplicado | Límite o paso siguiente |
| --- | --- | --- |
| Producto, filosofía, 1, 9–15, 120–122 | Acciones diferenciadas; riesgo/confianza/recuperabilidad/importancia independientes; UNKNOWN conserva; NeverTouch prevalece | Sin regla segura validada no se ejecuta una mutación |
| 2–4, 8, 108 | Acceso manual FDA, apertura directa de su sección en Ajustes comprobada en macOS 27.0.1, probes reales por ubicación, manifiesto DiskSpace/FileTimestamp, comprobación por sesión | Concesión y persistencia tras recompilar verificadas con FDA activo; revocación y otros escenarios TCC pendientes |
| 5–7 | Proceso de usuario, Hardened Runtime, no App Sandbox, contrato semántico de preflight | No se eleva para estas operaciones; helper SMAppService no instalado. Firma Apple Development estable para este Mac; Developer ID/notarización externa pendientes |
| 13, 50–51, 78, 82–84 | Modelo amplio, metadatos/flags/identidades, fingerprint con nanosegundos; validación sin confiar en cache URL; enlaces excluidos | Pin/provider/backup/quota y cualquier dato no verificable siguen UNKNOWN. La ejecución revisada captura y revalida por descriptor; no se afirma eliminar toda carrera frente a otros procesos |
| 16–18, 29, 52 | Scanner streaming, Known Locations, Spotlight y FSEvents; inventario Bundle estándar y apps descubiertas | Spotlight no acredita cobertura; FSEvents invalida y recomienda rescan. Análisis incremental fusionado entre sesiones aún pendiente |
| 19–20, 32–34, 73, 80–81, 103–104 | Data local objetivo, DiskArbitration, no suma de volúmenes APFS; asignación vs tamaño lógico; otras cuentas/volúmenes protegidos; medición neta separada | Capacidad física de contenedor y bloques exclusivos/snapshots no se inventan |
| 21–25, 77, 91, 105–106 | Objetivo dinámico, contexto de memoria/crecimiento/workload, techo conservador, planner, stop y replanning; emergencia; preguntas agrupadas por perfil | Planner aún no selecciona limpiezas reales porque la recuperación segura no está acreditada |
| 26–28, 99, 118–119 | Clasificación propia de Datos del sistema, historia agregada local, crecimiento entre coberturas comparables, métricas con UNKNOWN | No se reproduce categoría privada de Apple. Causas atribuibles a apps y regeneración repetida necesitan historial y ejecución real validados |
| 30–37, 67–70, 92 | Hash escalonado y acotado de posibles instaladores en Descargas; copia canónica conservada; igualdad de bytes no basta; archivos personales excluidos | Duplicados genéricos/directorios/packages/backups/APFS exclusivos y montaje DMG quedan pendientes. Near duplicates opcional no implementado |
| 38–49 | Estados/adaptadores/errores explícitos, Foundation iCloud, File Provider restringido por API pública, deadline/cancelación, política de red/cuota, precondiciones de archivo | Archivado transaccional real y evicción real bloqueados. No se simula una prueba de upload/pin que no exista. Archive default SUGGEST |
| 53–66, 71, 74–75 | Base declarativa y señales conservadoras para Xcode, gestores, Docker, VM, IA, creación y backups; datos persistentes, saves de juegos y originales protegidos. Reglas específicas de navegadores/juegos pendientes | Los adaptadores especializados completos y verificación de propietarios/versiones/actividad están pendientes. No se trata conocimiento de ubicación como regla segura |
| 72–73 | Lista informativa de snapshots con tmutil documentado, sin shell ni borrado | Snapshots protegidos y recuperación desconocida |
| 76 | Papelera contabilizada aparte; ninguna promesa de liberar al mover | Vaciado general bloqueado; eliminación irreversible del lote propio solo tras segunda revisión explícita (0.4.0) |
| 85–90 | Actividad relacionada cuando inventario la confirma; journal y recovery conservador; sleep/wake; batería/thermal/memory; archivos propios limitados | Detección de todos los descriptores abiertos y pruebas reales de fallo eléctrico/estado energético pendientes |
| 93–98 | Metadatos primero; no textos privados/ML; preferencias explícitas; reglas locales versionadas; sin código descargado | Aprendizaje avanzado y actualizaciones firmadas opcionales no implementados |
| 100–102, 116–117 | Shadow y DryRun distintos, stage gate independiente, fixtures sintéticos, bloqueo de ejecución incluso con preferencias autopilot | Ejecución reversible revisada disponible para instaladores. La automatización general requiere validación adicional |
| 107–114 | Una ventana, un botón principal contextual, SwiftUI/SF Symbols/tipografía del sistema; progreso real; diagnósticos DEBUG | Shadow no anuncia GB liberados. La ejecución revisada informa el cambio neto medido y separa Papelera. Polish/animación no prioritarios |
| 115 | Suite sintética ampliada y pruebas de flujo completo | Matriz real de TCC, providers, volúmenes, sleep/wake y presión todavía no cubierta; ver TEST-MATRIX.md |

## Decisiones que no se han debilitado

- `RolloutPolicy.productionMutationValidated` es `false`. Las preferencias no pueden modificarlo.
- Las listas de versiones y reglas automáticas validadas están vacías.
- `DryRunExecutor.execute` y `TransactionalArchiveEngine.execute` rechazan ejecución.
- `ICloudAdapter.evict` exige política y estados verificables. La política actual no lo permite; no existe fallback DELETE.
- File Provider externo conserva cuando no existe una capacidad pública adecuada.
- No se usa una cifra de GB atractiva para reducir las pruebas requeridas.

## Próximo paso necesario

FDA ya se ha observado concedido en la versión con firma estable. Falta completar la revisión del análisis real y validar los adaptadores siguientes. Revisar evidencias de candidatos antes de crear reglas automáticas versionadas. Mientras no se pueda demostrar identidad, regenerabilidad, propietario y estado compatible, se conserva el recurso. Esta barrera proviene de v6 §§100–102 y 117, no de una solicitud arbitraria de confirmación.

## Avance v0.3

ReviewedCleaningEngine incorpora ejecución real con consentimiento agrupado, revalidación, diario, captura privada, rollback sin sobrescritura, recuperación de interrupciones y restauración del último lote de instaladores. La regla definitiva es deliberadamente estrecha: objetos de compilación verificables; no carpetas enteras de caché. El gate `productionMutationValidated = false` sigue aplicándose al Autopilot automático, no se ha convertido una preferencia en permiso de borrado. La firma estable corrige la pérdida de identidad entre recompilaciones ad hoc. El alcance y los límites exactos están en README.

Esto no completa los adaptadores específicos, archivo/evicción real, helper privilegiado, contabilidad exclusiva APFS ni la matriz real de TCC/proveedores/volúmenes. No se presentan esas capacidades como realizadas.

## Revisión v0.3.1 — 2026-10-08

- §§14, 50 y 57: se comprueban marcadores de proyecto en los ancestros de cada raíz prioritaria y otra vez antes de ejecutar. Si aparece un proyecto durante la captura privada, se restaura el original.
- §§17 y 91: se exploran primero cachés, registros, DerivedData y Descargas antes del recorrido amplio. Las jerarquías solapadas se excluyen para no duplicar sus tamaños ni consumo de presupuesto. Solo ENOENT elimina una ubicación opcional de la lista; denegaciones quedan visibles.
- §57: analizador semántico de Xcode integrado en el scanner. Separa índices, caché de módulos, productos, intermedios, SourcePackages, DeviceSupport, dispositivos y runtimes. Archivos de distribución, símbolos y datos personales del simulador quedan protegidos. Ninguna clasificación nueva autoriza borrado.
- §§86–87: operaciones pendientes con cuarentena sobreviven a la rotación del diario. IDs repetidos invalidan el diario. Una ausencia no se interpreta como éxito; tras una restauración comprobada se elimina la referencia pendiente.
- §§27–28: una jerarquía omitida impide declarar completo un registro histórico y atribuir crecimiento usando cobertura incompleta.

Pendientes principales: archivado transaccional y evicción cloud reales; analizadores completos para gestores, Docker, IA y creación; políticas con consentimiento y aprendizaje; integración incremental FSEvents; contabilidad exclusiva APFS; prueba real de la matriz de fallos. Cerca de duplicados y ML son opcionales. No se activa limpieza automática por señales de ubicación.

## 0.4.0 — corrección de LIMPIAR sin candidatos

En este Mac no se encontraron instaladores en Descargas ni DerivedData; el flujo anterior no podía ofrecer operaciones. Se añade revisión de documentos y archivos admitidos en Descargas, selección vacía inicialmente, traslado nativo a Papelera y segunda selección irreversible limitada al lote registrado por la app. No se considera basura el contenido personal. No hay borrado automático de documentos ni vaciado general de Papelera. La medición distingue traslado y espacio neto.

Se retira libproc tras verificar el aviso del SDK y la explicación actual de Apple DTS. NSWorkspace y locks POSIX son observaciones conservadoras, no una prueba universal de descriptores abiertos. Objetos de compilación se aplazan en producción hasta disponer de evidencia pública adecuada.

El flujo 0.4.0 prioriza decisiones del análisis dirigido antes de la exploración profunda. Se registra su alcance parcial; no acredita cobertura completa ni confirma FSEvents como escaneados. El scanner completo sigue disponible cuando no hay oportunidades dirigidas.

## 0.6.1 — limpieza útil de caché npm (2026-10-09)

Se corrigió el flujo que priorizaba documentos diminutos de Descargas sin ejecutor de cachés. El análisis dirigido incluye primero blobs npm antiguos y verifica SHA-512; una aprobación agrupada autoriza su eliminación definitiva. No habilita automatización general ni eliminación de carpetas enteras. Se revalida antes y después de captura privada, se journaliza y se restaura en recuperación. Los lotes aplazados antes de mutar guardan diagnóstico local agregado. Home distingue análisis sin acciones y cambio neto de capacidad.

## 0.7.0 — revisión amplia y recomendaciones (2026-10-09)

Se elimina la salida anticipada al encontrar un lote de caché o Descargas. El recorrido completo conserva límites y protección explícitos; la retención usa un heap acotado y da prioridad a oportunidades tardías. Se añaden recomendaciones de duplicados exactos en carpetas personales, temporales por verificar, instaladores/descargas antiguos, grandes consumidores, registros antiguos y señales de actividad antigua; ninguna crea autorización destructiva. Se miden proyectos y unidades protegidas de Xcode como unidades semánticas mediante metadatos, sin candidatos internos. Temporales del usuario se leen mediante la ubicación pública de Foundation y se conservan bajo NeverTouch. El resumen visible incluye distribución propia, incidencias, omisiones y límites; una recomendación puede mostrarse en Finder tras revalidación. La automatización general, borrado genérico de temporales, obsolescencia acreditada de cualquier archivo, archivado y cloud offload reales siguen pendientes.

## 0.8.0–0.9.0 — ejecución ampliada y experiencia (2026-11-19)

Se añaden ejecutores revisados para simuladores de Xcode (`simctl`), imágenes de Docker sin usar en Colima y más cachés regenerables; purga de cuarentena con carpetas de solo lectura; historial, mapa de espacio, avisos de poco espacio, widget, Touch Bar y Atajos. Las decisiones siguen sin preseleccionarse y exigen revisión explícita. «Vaciar la Papelera» se ofrece desde 0.8.0 como decisión aparte, irreversible y no preseleccionada (la fila 76 anterior hablaba de vaciado bloqueado). `RolloutPolicy.productionMutationValidated` sigue en `false` y `Policy.json` mantiene `safeCleaningRules` vacío: estas reglas viven en código revisado, no en la política declarativa. Última suite: 145 pruebas, 0 fallos. Sigue pendiente la validación real de TCC (revocación), nube, volúmenes externos y reposo.
