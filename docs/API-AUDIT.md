# APIs y privacidad

Comprobadas en documentación Apple y headers públicos del SDK macOS 27 del Xcode instalado. No se manipulan bases de datos privadas ni se invocan nombres de APIs inventados.

| Uso | API pública / documentación |
| --- | --- |
| Capacidades de lectura y metadata | Foundation FileManager/URLResourceValues; POSIX opendir/readdir/lstat/fstat/openat/renameat |
| Identidad y hashes con descriptor | Darwin open O_NOFOLLOW, fstat, read; CryptoKit SHA256 |
| Tipología de volúmenes | Foundation mountedVolumeURLs; DiskArbitration DASessionCreate/DADiskCreateFromVolumePath/DADiskCopyDescription/DADiskCopyWholeDisk |
| Discovery | Foundation NSMetadataQuery, CoreServices FSEventStreamCreate/SetDispatchQueue/Start/Stop/Invalidate |
| Nube clásica | Foundation URL ubiquitous resource keys y evictUbiquitousItem; no coordinación externa redundante |
| File Provider | NSFileProviderManager.getIdentifierForUserVisibleFile: restringido a dominios accesibles. No es acceso universal a proveedores de terceros |
| Red/recursos | Network NWPathMonitor, IOKit Power Sources, ProcessInfo thermal/low-power, Dispatch memory pressure |
| Snapshots | `/usr/bin/tmutil listlocalsnapshots /`, comando de lectura documentado en el man de Apple instalado. No hay uso de shell ni comandos de borrado |
| Distribución | Hardened Runtime y firma Apple Development local estable. No hay entitlements de sandbox ni helper root |
| Acceso total al disco en Ajustes | NSWorkspace.open con `x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles`, destino documentado por Apple DTS para macOS 13+. Apertura solamente; permiso manual y verificación de capacidades al regresar |

Validación local 2026-10-08, macOS 27.0.1: pulsar «Dar acceso completo» en la app instalada abrió una ventana de Ajustes titulada «Acceso total al disco», con «Privacidad y seguridad» seleccionado y Respiro en la lista. No se activó el permiso durante la prueba. El destino también se comprobó en el header público `EndpointSecurity/ESClient.h` del SDK instalado; la app no enlaza EndpointSecurity ni solicita sus entitlements.

Privacidad: DiskSpace `85F4.1` para mostrar capacidad, FileTimestamp `3B52.1` para metadata de archivos cuyo acceso concede explícitamente el usuario. No hay UserDefaults, acceso a boot time, tracking, telemetría ni transmisión de derivados. Antes de distribuir se debe volver a auditar el binario y el manifiesto, especialmente si se habilitan APIs/operaciones nuevas.

Fuentes:
- https://developer.apple.com/forums/thread/791996 (destino de Acceso total al disco citado por Apple DTS desde el SDK)
- https://developer.apple.com/documentation/foundation/urlresourcevalues
- https://developer.apple.com/documentation/diskarbitration/dadiskcopydescription(_:)
- https://developer.apple.com/documentation/foundation/nsmetadataquery
- https://developer.apple.com/documentation/coreservices/1443980-fseventstreamcreate
- https://developer.apple.com/documentation/foundation/filemanager/evictubiquitousitem(at:)
- https://developer.apple.com/documentation/fileprovider/nsfileprovidermanager/getidentifierforuservisiblefile(at:completionhandler:)
- https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox
- https://developer.apple.com/documentation/servicemanagement/smappservice
- https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype
- https://support.apple.com/en-ie/102154

Ejecución revisada v0.3: Foundation `trashItem(at:resultingItemURL:)`; `NSFileCoordinator.coordinate(writingItemAt:options:error:byAccessor:)` y notificaciones de movimiento; Darwin `renameatx_np` con `RENAME_EXCL`, `openat`/`fstatat`/`unlinkat`; Security `SecStaticCodeCreateWithPath`/`SecRequirementCreateWithString`/`SecStaticCodeCheckValidity`; libproc `proc_listpids`/`proc_name`/`proc_listpidspath`, presentes en headers públicos del SDK. Libproc ofrece una observación de actividad, no un bloqueo universal contra escrituras futuras. El traslado privado, la revisión explícita y la identidad se verifican separadamente.

La identidad estable sigue TN3127, sin inventar un requisito que acepte cualquier app con el mismo nombre: https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements

Validación de persistencia, 2026-10-08: tras conceder acceso manualmente a la versión firmada con Apple Development, se cerró la app, se compiló e instaló un binario actualizado con la misma identidad y se volvió a abrir. La pantalla mostró LIMPIAR directamente; los probes de Mail, Mensajes y Safari siguieron COMPLETE. El registro histórico `access-status.json` no acredita permisos: cada arranque vuelve a ejecutar los probes. También se comprueba al activar la app y periódicamente mientras se necesita acceso.

Clasificación semántica de Xcode v0.3.1: no se leen bases de datos internas ni se ejecutan comandos de limpieza. Los nombres de contextos se usan como señales conservadoras. La preservación de archives/dSYM sigue [Building your app to include debugging information](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information). Dispositivos y runtimes se consideran datos gestionados; la vía de gestión documentada está en [Adding additional simulators](https://developer.apple.com/documentation/safari-developer-tools/adding-additional-simulators). Estas referencias no acreditan que una carpeta concreta sea desechable.

Corrección 0.4.0: las llamadas libproc de v0.3 fueron retiradas. El comentario del SDK indica explícitamente interfaces privadas, y [Apple DTS](https://developer.apple.com/forums/thread/837541) confirma el límite de soporte/estabilidad. La ejecución revisada usa la aplicación asociada de [NSWorkspace](https://developer.apple.com/documentation/appkit/nsworkspace/urlforapplication(toopen:)-7qkzf), Foundation para coordinación/Papelera y locks POSIX cooperativos, sin afirmar detección de todos los archivos abiertos. La selección irreversible se restringe al lote propio acreditado por el diario.

Rendimiento 0.4.0: se sustituye `volumeLocalizedFormatDescriptionKey` por `statfs` (declaración pública en `sys/mount.h` del SDK) para obtener el tipo de filesystem sin consultar el formato cifrado mediante servicios del sistema en cada archivo. No se consulta este dato en enlaces o placeholders dataless. Las revalidaciones antes de mutar siguen usando fingerprints frescos; un error de lectura no acredita permisos.

El unlink definitivo del lote revisado se realiza dentro de coordinación `.forDeleting`, que permite a los file presenters participantes acomodar la eliminación antes de revalidar y retirar el recurso. No se trata como prueba universal de que ningún proceso lo tiene abierto. Referencia: https://developer.apple.com/documentation/foundation/nsfilecoordinator/writingoptions/fordeleting

## Caché npm / CryptoKit — 2026-10-09

Fuentes primarias: https://docs.npmjs.com/cli/v11/commands/npm-cache/ y https://github.com/npm/cacache/blob/main/lib/content/path.js describen caché no persistente, limpieza e identificación content-v2/sha512. https://developer.apple.com/documentation/cryptokit/sha512 documenta hash incremental. La regla solo acepta ese formato, valida el digest completo, no interpreta documentos y no ejecuta shell ni código npm. No modifica índices ni dependencias. La eliminación de contenido cacheado es una operación local con aprobación explícita; la posibilidad de necesitar descargas futuras se comunica. No se afirma ausencia de todos los lectores por un flock: el bloqueo es consultivo y la operación solo afecta descargas regenerables.

## Recorrido amplio / Finder / temporales — 2026-10-09

APIs públicas verificadas: https://developer.apple.com/documentation/foundation/filemanager/temporarydirectory y https://developer.apple.com/documentation/appkit/nsworkspace/activatefileviewerselecting(_:) . La ubicación temporal se obtiene por Foundation; resolver el alias del sistema se usa únicamente para lectura del directorio temporal legítimo, nunca para autorizar mutaciones. Se mantienen exclusión de enlaces, placeholders y otros volúmenes. La señal atime es fecha de acceso POSIX, no historial de aperturas humanas: https://developer.apple.com/documentation/foundation/urlresourcevalues/contentaccessdate . No se añaden categorías de Required Reason API nuevas: tamaños y fechas permanecen en el manifiesto existente.

`realpath` se verifica en la declaración pública del SDK Darwin (`_stdlib.h`) para resolver exclusivamente la raíz temporal obtenida por Foundation. El lector conserva la ruta de entrada al consultar `lstat`: `standardizedFileURL` puede convertir `/private/var` en el alias `/var` y hacer que una raíz legítima parezca un escape mediante enlace. La URL canónica y los controles de identidad/enlaces siguen separados; no se debilitan las validaciones del ejecutor. Regresión cubierta mediante fixtures sintéticos.
