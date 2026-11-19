# Validación de seguridad — 2026-10-08

Los tests utilizan exclusivamente fixtures sintéticos independientes. Las escrituras y eliminaciones del teardown solo afectan esos fixtures. No hay tests destructivos contra datos del usuario.

## Automatizado

Última ejecución (2026-11-19, `swift test`): **145 pruebas, 0 fallos**. Las 100 pruebas del 2026-10-08 se han ampliado desde entonces. Los tests de planificación y presión usan dependencias de capacidad/recursos controladas para que el estado del Mac no cambie el resultado de los fixtures.

- Identidad y contenido modificado, incluido mismo tamaño; reemplazo por enlace; archivo movido o eliminado.
- Symlinks, escapes y bucles; enlaces duros y solapamiento de raíces.
- Archivos dispersos y clones APFS; bytes físicos recuperables sin garantías inventadas.
- Bibliotecas como unidades semánticas; proyectos, dependencias, documentos originales, otros usuarios y zonas sensibles.
- Permisos POSIX denegados; acceso desconocido o ausente sin conversión a cero.
- Duplicados SHA-256 de tamaño compatible; contenido diferente; igualdad en contextos personales excluida; límite de I/O; modo emergencia.
- Estados de nube no verificados, pin, conflictos, cambios pendientes, offline y cuota; conservación del original sin pruebas remotas.
- Políticas de aprendizaje sin aprobación, futuro macOS sin validar, techo de rollout que no puede activar una preferencia.
- Diario con interrupciones sin repetición ciega; historial limitado; falta de espacio; escrituras atómicas; enlaces y hard links en archivos propios.
- Eventos perdidos; recálculo del objetivo; espacio cambiado por otros procesos; Papelera separada de espacio libre real.
- Nombres Unicode, emoji, normalización y nombres largos; archivos vacíos; retención de diagnósticos independiente del conteo agregado.
- Ejecución completa del motor en fixtures sin mutar archivos de origen; respuestas asíncronas con finalización única.

## Validación real necesaria antes de aumentar el rollout

TCC/FDA se conceden y revocan manualmente en la app firmada. Un test de chmod no equivale a TCC. Apple no ofrece un interruptor de test que conceda FDA legítimamente.

Faltan ensayos controlados de: volúmenes de solo lectura, externos, desmontaje y red; casos case-sensitive; aliases Finder; resource forks y compresión del sistema; archivos inmutables y abiertos por otras aplicaciones; proveedor real offline/conflictos/cuota; sleep/wake; batería y presión térmica/memoria; interrupción real de proceso y fallo eléctrico. Deben usar volúmenes y cuentas de prueba, sin activar borrado de datos personales.

No se declara un falso positivo de cero probado en la máquina real. En esta compilación no hay ejecución de borrado autorizada: `productionMutationValidated = false`, y las versiones/reglas automáticas validadas están vacías. Es una barrera independiente del botón y de las preferencias.

## Ejecución revisada v0.3

Dieciocho pruebas adicionales usan exclusivamente fixtures dedicados para borrado MH_OBJECT, movimiento a Papelera simulada, rollback, recursos cambiados, objetivo alcanzado, enlaces, copia canónica, nube/tags/bloqueo, actividad, revisión caducada, fallo del diario, interrupción, restauración sin sobrescritura, acceso requerido, deshacer, cancelación y movimiento del padre durante la ejecución. No se vacía la Papelera real ni se borran archivos personales.

Firma: se comprobó que una copia de fixture con binario de firma cambiado por modificación de Info.plist y nueva firma Apple Development satisface el requisito de identidad de la app anterior. No se sustituyó por un requisito basado solamente en el nombre de la app.

Validación macOS 27.0.1: destino directo de Acceso total al disco, detección real de su concesión y conservación de acceso tras cierre, nueva compilación/instalación con firma compatible y reapertura, comprobados. Concesión manual por el usuario; no se manipuló TCC. Revocación y providers externos siguen pendientes.

## Revisión 0.3.1

86 pruebas sintéticas pasan (2026-10-08). Se añaden retención de cuarentena frente a 260 registros, identidad duplicada del diario, interrupción antes del traslado, ausencia ambigua, clasificación contextual de Xcode, raíces prioritarias solapadas y cobertura histórica omitida. Regresión: terminar un archivo no debe hacer que el enumerador omita la siguiente carpeta. No se ejecutan pruebas destructivas sobre archivos reales del usuario.

Se comprueba además que una raíz prioritaria dentro de un repositorio queda protegida y que un marcador de proyecto aparecido después de la revisión, o tras la captura privada, impide la mutación.

## Limpieza 0.4.0

Se añaden selección parcial de documentos, restauración antes de aprobación irreversible, borrado real de un lote sintético sin tocar otros archivos de su Papelera, rechazo de selección desconocida/vacía, cambios en el archivo antes de purgar y exclusión de archivos sin procedencia registrada. No se ha eliminado ningún documento real en la validación de desarrollo.

La prueba de descubrimiento dirigido confirma que se preparan decisiones de Descargas sin recorrer proyectos personales ajenos y que el informe conserva su alcance parcial.

Descargas anidadas: revisión y restauración a su carpeta original, exclusión de archivos de bloqueo Office `~$` y protección cuando la subcarpeta contiene marcadores de proyecto.

Documento disperso real en fixture: bytes asignados frente a lógicos, selección explícita, traslado recuperable y restauración de tamaño. La condición no habilita reglas automáticas ni afecta las restricciones de instaladores/objetos.

## Caché npm — 2026-10-09

Fixtures sintéticos: eliminación real de blob verificado sin asociación a aplicación de documentos; hash incorrecto; antigüedad insuficiente; cambio después de aprobación; exclusión de configuración/índices/npx/dependencias; symlink/hardlink/locked/ignore; objetivo ya alcanzado; recuperación de captura interrumpida conserva original. No se ejecutan pruebas destructivas contra caché real del usuario. La validación real del Mac es lectura de metadatos/hash y presentación de lote, sin atribuir GB liberados antes de ejecutar.

Validación aplicada de 0.6.1: 109 pruebas, 0 fallos. Bundle instalado en ~/Applications/Respiro.app, firma estricta verificada y FDA observado COMPLETE tras reabrir. En el Mac real el flujo LIMPIAR presenta 256 blobs antiguos con SHA-512 verificado, 660 MB asignados, una aprobación agrupada y aviso de dependencia de Internet futura. No se ha confirmado esa eliminación desde el agente ni se atribuye espacio recuperado a este análisis.

## Revisión amplia 0.7.0

Fixtures nuevos: temporal/antigüedad/tamaño sin permiso de borrar; fechas de acceso desconocidas, futuras y recientes; original protegido visible; exclusión cloud/enlaces; duplicados de Documentos/Escritorio sin autorizar eliminación y sin estimar bloques exclusivos; proyecto medido sin hash/lectura de contenido; retención de hallazgo tardío y orden de heap; cobertura con errores y límites; hash incompleto informado; análisis amplio y duplicados bajo presión CRÍTICO; NeverTouch explícito antes de hashing. El Mac real se valida con análisis de lectura y presentación, sin aprobar eliminaciones.

Validación de compilación instalada, 2026-10-09: 127 pruebas pasan, 0 fallos. Incluye la ubicación temporal pública resuelta y un proyecto sintético protegido dentro de ella: se mide como unidad sin leer su contenido ni crear candidatos de borrado internos. Bundle 0.7.0 instalado y firma `codesign --verify --deep --strict` verificada. La app vuelve a abrir directamente en LIMPIAR, conservando el permiso previamente concedido.

Validación real de la app instalada: 163.211 elementos examinados; informe visible con 6 grandes consumidores, 6 descargas antiguas, 15 señales de ausencia de actividad reciente y 2 registros antiguos. El recorrido quedó parcial por el control de recursos, con 1 incidencia y 156 jerarquías protegidas/semánticas/excluidas. La interfaz muestra estos límites. No se ejecutó hashing de duplicados en esta pasada y no se afirma que no existan duplicados. Al continuar volvió a Home indicando «Análisis parcial», sin atribuir espacio liberado ni ejecutar borrados. Esta pasada no valida cobertura completa del Mac ni limpieza real de un lote; esas limitaciones permanecen pendientes.
