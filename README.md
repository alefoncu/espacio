# Espacio para macOS

Limpiador de disco para Mac: analiza qué ocupa el almacenamiento y libera espacio con el mínimo riesgo. No borra nada sin tu aprobación.

📄 **[Briefing de producto (PDF)](Espacio-Briefing-de-producto.pdf)**

El concepto, alcance y criterios del producto están definidos en [CONCEPTO_DEL_PRODUCTO.md](CONCEPTO_DEL_PRODUCTO.md).

App SwiftUI local con una sola acción principal: **LIMPIAR**. Versión 0.9.0 con análisis conservador y **ejecución real de lotes revisados**. El motor calcula el análisis, las oportunidades, las comprobaciones y el objetivo detrás de ese botón. Los casos ambiguos aparecen en decisiones agrupadas; nada desconocido se elimina automáticamente.

## Uso local

La app se instala en `~/Applications/Espacio.app`. El acceso se concede manualmente en Ajustes del Sistema → Privacidad y seguridad → Acceso total al disco. El motor verifica lecturas reales, por ubicación, cada sesión; una preferencia o checkbox nunca acredita acceso. La compilación usa una identidad Apple Development disponible en el llavero, conservando el identificador de la app. La firma ad hoc anterior cambiaba su identidad en cada compilación. Al migrar a la firma estable hay que volver a autorizar esta versión manualmente una vez; después las actualizaciones deben mantener un requisito de firma compatible.

La pantalla de acceso tiene una única acción. Home tiene una única acción; cambia a DETENER durante el análisis y a LISTO al terminar. Muestra el avance real del análisis (elementos revisados y fase actual), sin cifras inventadas. No hay barra lateral: «Lo que más ocupa» e «Historial» se abren desde la pantalla principal, son de solo lectura y no ejecutan limpiezas. Los diagnósticos solo están disponibles en builds DEBUG mediante el menú Ayuda y ⌥⌘D.

«Dar acceso completo» abre directamente la sección Acceso total al disco de Privacidad y seguridad, mediante el destino documentado por Apple. El permiso se activa manualmente; al volver se verifican de nuevo las lecturas reales.

## Motor integrado

El botón ya ejecuta el recorrido amplio antes de presentar lotes de limpieza: encontrar una caché no termina el análisis. La revisión agrupada muestra duplicados exactos de archivos locales en carpetas personales, temporales pendientes de verificar, instaladores antiguos, descargas antiguas, actividad antigua observada y grandes consumidores, con acceso a Finder. Los hallazgos no conceden permiso de borrado. La fecha de acceso no acredita la última apertura humana.

El recorrido tiene límites de recursos explícitos (2 millones de elementos; en emergencia, 100.000). La retención acotada prioriza hallazgos relevantes en vez de conservar solo el inicio del escaneo. Duplicados: presupuesto de hash de 512 MB, exclusión de proyectos, credenciales, paquetes, nube, enlaces y originales protegidos; coincidencias únicamente sugeridas y recuperación APFS desconocida. Se informa de cobertura, omisiones, errores y límites.

- Capacidades diferenciadas; acceso denegado y ausente representados explícitamente.
- Identidad POSIX, volumen, fechas con nanosegundos, tamaño lógico/asignado, enlaces, sparse, flags, bloqueo, tipo, etiquetas y metadatos de nube.
- Escaneo directo y streaming del Data accesible; límite de recursos y cancelación; otros usuarios y volúmenes externos protegidos.
- NeverTouch para sistemas, credenciales, bases de datos, proyectos, dependencias, backups, VMs, bibliotecas y originales creativos. Paquetes medidos como unidades mediante metadatos; nunca se proponen sus archivos internos.
- Base declarativa versionada de ubicaciones de desarrollo, gestores de paquetes, Docker, VMs, modelos de IA, creación, backups, contenedores y nube. Ubicación y tamaño no autorizan borrar.
- Inventario de apps por Bundle, incluyendo apps descubiertas fuera de la carpeta estándar. Ausencia en el inventario nunca significa desinstalación verificada.
- Topología pública Foundation/DiskArbitration sin sumar capacidades APFS compartidas. Capacidad del contenedor APFS desconocida cuando no hay dato público fiable.
- SnapshotAnalyzer solo informativo mediante el `tmutil listlocalsnapshots /` documentado por Apple. No se ejecuta shell, ni instrucciones de borrado de snapshots.
- Spotlight como pistas y FSEvents como invalidación de jerarquías. El scanner directo confirma; los eventos no autorizan mutaciones.
- Duplicados con filtro de tamaño, identidad, fingerprint parcial y SHA-256 completo acotado. Igualdad de contenido no acredita redundancia semántica. Los GB lógicos no se prometen como recuperación APFS.
- Clasificación propia de Datos del sistema, importancia, evidencia, confianza, riesgo y recuperabilidad independientes.
- Historial agregado local, crecimiento comparable, políticas explícitas y objetivo de espacio proporcional a capacidad, memoria, trabajo previsto y crecimiento.
- Planner dinámico, preguntas agrupadas por perfil y objetivo, DryRun revalidado y Shadow de la experiencia. Papelera y recuperación neta real separadas.
- Diario limitado y recuperación sin repetir acciones interrumpidas; archivos propios con permisos 0600 y escrituras por descriptores sin seguir symlinks.
- Adaptadores de nube con timeout/cancelación; red costosa, cuota desconocida, sincronización y pin sin pruebas bloquean el offload. Nunca hay fallback EVICT → DELETE.
- Suspensión/reactivación, batería, modo de bajo consumo y presión térmica/memoria considerados. Emergencia reduce escaneo y evita hashes grandes.
- Hardened Runtime, firma Apple Development local estable, fuera de App Sandbox, sin helper root ni entitlements innecesarios, y manifiesto de privacidad auditado.

## Ejecución disponible

- Caché npm: únicamente blobs SHA-512 del formato `~/.npm/_cacache/content-v2/sha512`, con contenido completo coincidente, antigüedad mínima de 14 días y aprobación agrupada. Se conserva `.npmrc`, índices, `_npx`, paquetes instalados y proyectos. Borrado real con diario, captura privada, nueva comprobación SHA-512 y rollback. Puede requerirse Internet para futuras instalaciones y paquetes históricos podrían no estar disponibles. Límite por lote: 256 archivos, 768 MiB de verificación y 128 MiB por archivo; la ocupación medida no es una promesa de bloques APFS exclusivos.

- Instaladores DMG/PKG/XIP directamente en Descargas: solo tras revisión explícita del lote y hacia la Papelera. La copia canónica reconocida por duplicados se conserva. Moverlos no libera espacio.
- Objetos Mach-O `MH_OBJECT` `.o` en el árbol exacto `DerivedData/<proyecto>/Build/Intermediates.noindex/...*.build/Objects-normal/<arquitectura>`: borrado real tras revisión explícita, sin prometer regeneración cuando se desconoce la disponibilidad de todas las fuentes y dependencias. Deben tener al menos 14 días, pertenecer al usuario, no tener tags/enlaces/bloqueos/nube/proyecto, y no estar activos. Se comprueba Xcode 27.0 firmado por Apple y macOS 27.0.1; versiones distintas conservan los objetos.
- Revalidación del recurso y metadatos actuales, acceso por operación, coordinación de la captura, traslado atómico a cuarentena privada, comprobación de identidad tras el traslado y eliminación por descriptor del padre privado. Fallos restauran sin reemplazar; cambios o ambigüedad aplazan.
- Diario antes de mutar; recuperación de operaciones interrumpidas sin repetir la limpieza. La cuarentena no se purga por antigüedad.
- Edición → Deshacer movimiento a la Papelera (⌘Z) restaura el último lote registrado a Descargas sin sobrescribir. Finder también permite recuperar los elementos; como se capturan primero en cuarentena, su opción «Volver a colocar» puede apuntar allí. Usa el comando de la app para recuperar la ruta original.
- Se vuelve a medir capacidad después de cada acción y se detiene el resto al llegar al objetivo. El resultado distingue cambio neto real y bytes movidos a la Papelera. No promete los bloques físicos asignados.

## Límites explícitos

Esta versión no equivale al producto v6 final. Los analizadores especializados todavía clasifican conservadoramente; no acreditan limpieza segura de cada ecosistema. La autorización automática general sigue bloqueada; la ejecución nueva exige revisión explícita de los lotes estrechos descritos arriba y vuelve a verificar sus precondiciones. El helper es un contrato de preflight, no un servicio privilegiado instalado. Las operaciones irreversibles generales, el archivado real, la evicción real y el Autopilot posterior siguen bloqueados por código, no solo por interfaz. Desde 0.8.0, «Vaciar la Papelera» se ofrece como decisión aparte (irreversible, nunca preseleccionada) y solo se ejecuta tras la aprobación explícita del usuario. El borrado definitivo está disponible para objetos de compilación verificables, lotes propios de Papelera y descargas de la caché npm con aprobación explícita.

No se usa ML, no se descargan reglas y no se analizan contenidos personales. El hashing se limita a candidatos de instaladores en Descargas. No se accede a bases Apple privadas ni se intenta evadir TCC/SIP/FileVault. No hay subidas, telemetría ni fingerprints externos.

La cobertura es parcial por diseño: zonas sensibles omitidas, proveedores, paquetes con límite y permisos desconocidos. Los tamaños asignados no equivalen a bloques físicos exclusivos. No se inventa una equivalencia con System Data de Apple ni porcentajes de precisión sin validación.

## Compilar y comprobar

```sh
./scripts/build-app.sh
swift test --scratch-path /tmp/storage-autopilot-v2
./scripts/check-touchbar.sh
```

Requiere Swift 6, SDK actual de macOS y macOS 14+. El bundle incluye las reglas y Hardened Runtime; distribución externa necesita Developer ID y notarización. La firma Apple Development local no se presenta como Developer ID ni como notarización. No se debilitan requisitos de firma ni se cambian permisos de macOS por código.

La Touch Bar usa controles AppKit nativos: navegación con selección visible, acción contextual, progreso y selección de archivos mediante un popover. Las pestañas de «Lo que más ocupa» se sincronizan con la ventana. Las barras principales se pueden personalizar desde View → Customize Touch Bar; las revisiones conservan siempre sus acciones de aprobación. La comprobación aislada de Touch Bar verifica callbacks, selección vacía, actualizaciones, foco y restauración de barras sin analizar ni limpiar datos reales.

El script imprime la ruta del bundle firmado, generado en un directorio temporal local para evitar que los atributos de sincronización de Escritorio invaliden la firma.

La suite incluye pruebas sintéticas de ejecución, restauración, cambio de recurso, diario inseguro, revisión caducada, interrupción y acceso ausente, además de las pruebas de inteligencia. Consulta `docs/TEST-MATRIX.md` y `docs/SPEC-AUDIT.md` para el estado de la matriz y de los requisitos. La validación real con FDA y proveedores sigue pendiente. No se ha probado un borrado sobre datos reales del usuario; todos los tests destructivos usan fixtures dedicados. No se afirma que la matriz v6 esté completa.

### Actualización local 0.3.1

El análisis prioriza ubicaciones útiles antes de recorrer el resto del disco y evita contar dos veces raíces solapadas. Xcode se clasifica por contexto: índices, módulos, productos, intermedios, dependencias, dispositivos y archivos de distribución. Las dependencias, archivos y datos del simulador se conservan; el analizador no crea autorización automática de borrado.

El diario conserva toda cuarentena sin resolver aunque rote su historial. Identidades repetidas o estados inciertos bloquean ejecución. Una restauración comprobada deja de bloquear; nunca se sobrescribe un original nuevo para restaurar uno anterior.

La detección de proyectos incluye los ancestros de una carpeta analizada directamente. El ejecutor comprueba otra vez ese contexto tras capturar el recurso: si aparecen marcadores de proyecto, conserva o restaura el archivo.

### Rendimiento adaptativo

Los análisis y lotes iniciados por el usuario usan prioridad `userInitiated`; las comprobaciones auxiliares mantienen prioridad `utility`. La búsqueda de ubicaciones prepara un índice por análisis y consulta los padres de cada ruta, conservando la coincidencia más específica. El inventario de propietarios también se indexa una vez.

No se añaden pausas cuando el estado térmico y la memoria son normales. Durante el escaneo, medición de paquetes y hashing se revisan las condiciones con una caché de medio segundo: calor serio/crítico o presión de memoria interrumpen esa tarea, conservando resultados parciales; bajo consumo o batería inferior al 15 % introducen pausas cortas. Los hashes comprueban recursos cada MiB. Se conservan los topes de 500.000 entradas examinadas (50.000 en emergencia), 25.000 candidatos retenidos, 10.000 entradas por paquete y 512 MB de lecturas para duplicados. Son límites de trabajo, no un porcentaje fijo de CPU ni una reserva fija de RAM.

### 0.4.0 — limpieza revisada de Descargas

Se ofrecen documentos y archivos admitidos en Descargas para selección explícita, sin selección inicial. Los elementos escogidos van a la Papelera. Una segunda revisión permite eliminar definitivamente **solo el lote movido por esta app**, nunca vaciar toda la Papelera. Se verifica el diario, identidad, volumen, proyecto, flags y cambios; cada archivo pasa por captura privada con restauración sin sobrescritura si falla antes de eliminar. La recuperación se mide por capacidad real.

La actividad utiliza NSWorkspace y bloqueos POSIX cooperativos. Si la aplicación asociada está abierta o no se reconoce, se aplaza. Esto no prueba ausencia universal de descriptores. Se han retirado las llamadas libproc: el propio SDK y Apple DTS las describen como interfaces privadas/inestables. Los objetos de Xcode quedan aplazados en producción mientras no exista una comprobación de actividad compatible con la política de APIs públicas; los fixtures conservan su ejecutor de prueba.

LIMPIAR hace primero un análisis dirigido con acceso real y capacidad actual. Si encuentra decisiones revisables y falta espacio, las muestra sin esperar al recorrido profundo. Esta observación parcial no marca completado el seguimiento FSEvents ni se presenta como cobertura de todo el Mac. Si no hay oportunidades dirigidas, continúa el análisis completo.

La revisión de Descargas incluye subcarpetas fuera de proyectos, con restauración a su ubicación original. Los archivos internos de bloqueo Office `~$` se excluyen. Compresión o dispersión no convierten un documento en basura: estos documentos solo pueden entrar en la selección explícita y se contabilizan por bytes asignados; las reglas de objetos de compilación e instaladores mantienen sus restricciones adicionales.

### 0.8.0 — liberar espacio de verdad

- La cuarentena de cachés ya se purga aunque contenga carpetas de solo lectura (antes `removeItem` fallaba en silencio y el espacio no volvía).
- Decisiones nuevas, nunca preseleccionadas: simuladores de Xcode con datos (`simctl delete`), imágenes de Docker sin usar en Colima (`docker image prune -a` + `fstrim`; contenedores y volúmenes intactos), y cachés de desarrollo escritas hace poco (se avisa).
- Más cachés regenerables: pub, Expo, Android, CocoaPods, documentación de Xcode.
- «Lo que más ocupa»: ranking de solo lectura con motivo y acceso a Finder. «Qué se ha limpiado»: desglose por elemento junto al cambio medido.
- Aviso de macOS cuando quedan menos de 10 GB libres (cada 5 min mientras la app esté abierta; la ventana puede cerrarse). Menú de la app → «Abrir al iniciar sesión» lo mantiene activo; está desactivado por defecto.

### 0.9.0 — siguiente nivel (solo avisar, nunca borrar solo)

- **Historial**: gráfica de espacio libre (se registra cada 5 min con la app abierta) y registro de cada limpieza con lo que quitó y el aumento medido.
- **Lo que más ocupa**: mapa de espacio (treemap), pestaña de aplicaciones con «sin abrir desde hace N meses» (según Spotlight) y archivos de más de 500 MB. Solo lectura.
- **Más ecosistemas**: Bun, Yarn, Cargo git, rustup, Conda, Unity, caché de medios de Adobe, Maven y NuGet (estos dos últimos y Conda, sin marcar).
- **Aviso inteligente**: con menos de 10 GB libres, la notificación indica cuántos GB se pueden recuperar sin tocar archivos personales. Nada se borra sin aprobación.
