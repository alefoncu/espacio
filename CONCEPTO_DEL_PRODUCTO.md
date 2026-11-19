# Espacio para macOS

Documento de concepto y criterios del producto. Actualizado el 9 de octubre de 2026.

## Propósito

Espacio es una aplicación nativa para Mac que entiende cómo se ocupa el almacenamiento, identifica por qué se está llenando y propone o ejecuta la acción menos destructiva que permita recuperar espacio útil.

El usuario no tiene que conocer las carpetas del sistema, interpretar miles de archivos ni decidir qué cachés son seguras. La aplicación hace ese trabajo por detrás. Su objetivo es recuperar el espacio necesario con el mínimo riesgo y la mínima intervención del usuario, conservando los datos que tienen valor.

**Un botón por fuera. Un sistema completo de inteligencia de almacenamiento por dentro.**

## Experiencia de uso

La pantalla principal tiene una única acción: **LIMPIAR**. Muestra el espacio libre y la capacidad del disco, con un estado sencillo cuando falta espacio. No tiene una barra lateral, pestañas permanentes ni un catálogo de herramientas que el usuario deba configurar para empezar.

Al pulsar el botón, la aplicación:

1. Comprueba sus capacidades reales de acceso y el estado del disco.
2. Analiza el almacenamiento accesible del Mac y su contexto.
3. Identifica oportunidades y descarta las que no entiende suficientemente.
4. Calcula cuánto espacio conviene recuperar y elige las acciones con menor riesgo.
5. Ejecuta las acciones autorizadas que cumplan todas las comprobaciones.
6. Agrupa las decisiones ambiguas para que el usuario responda solo cuando sea necesario.
7. Mide el cambio real del espacio libre después de las operaciones y se detiene al alcanzar el objetivo.

El progreso utiliza conceptos humanos: temporales, cachés, aplicaciones, desarrollo, duplicados, iCloud, copias de seguridad y datos del sistema. El resultado distingue análisis, archivos trasladados a la Papelera y espacio realmente liberado. No anuncia una limpieza realizada cuando solo ha examinado archivos.

## Alcance: revisar todo lo que se pueda analizar legítimamente

El análisis debe cubrir todo el almacenamiento local relevante y accesible del volumen principal, incluyendo ubicaciones conocidas y consumidores inesperados. No puede terminar habitualmente al encontrar unas descargas pequeñas o una sola caché: esos hallazgos son parte del análisis, no sustituyen la comprensión del Mac.

Debe considerar los archivos del usuario, Descargas, Escritorio, Documentos, medios, aplicaciones, Library, Application Support, Containers, Group Containers, cachés, temporales, registros, datos de desarrollo, gestores de paquetes, Docker, máquinas virtuales, modelos de IA, software creativo, copias de dispositivos, Papelera y contenido local de proveedores cloud.

«Revisar todo» significa buscar y explicar con la cobertura más amplia que macOS permita. No significa leer el contenido de cada documento, descargar archivos que solo existen en la nube, atravesar enlaces, borrar datos protegidos o gestionar los archivos de otras personas. Las ubicaciones sensibles se pueden contabilizar mediante metadatos cuando proceda, manteniendo su protección.

El motor debe representar claramente lo analizado, lo omitido por seguridad, lo inaccesible, lo desconocido y los límites de trabajo alcanzados. Si el análisis se interrumpe o queda limitado, debe indicar que es parcial y permitir continuar o completar la cobertura. Una denegación de acceso nunca se interpreta como una carpeta vacía o cero bytes.

El destino de optimización predeterminado es el volumen Data principal. Unidades externas y de red requieren inclusión explícita. No se modifica el volumen System sellado, las áreas protegidas del sistema ni el almacenamiento de Time Machine mediante manipulación directa.

## Qué debe detectar y recomendar

| Hallazgo | Qué debe entender el motor | Recomendación posible |
| --- | --- | --- |
| Temporales y descargas incompletas | Origen, propietario, antigüedad, actividad, formato y regla específica | Limpiar solo si se acredita que son prescindibles; aplazar los activos; conservar los desconocidos |
| Cachés | Aplicación o herramienta propietaria, contenido regenerable, método compatible y coste de reconstrucción | Limpiar datos verificados cuando sea apropiado; explicar si harán falta Internet o reconstrucción |
| Duplicados exactos | Igualdad criptográfica, identidad del recurso, copia que se conserva y significado de cada ubicación | Recomendar copias redundantes; proteger las que forman parte de proyectos o copias de seguridad |
| Archivos obsoletos | Instalador y versión instalada, artefacto antiguo, copia sustituida o evidencia equivalente | Proponer retirada cuando la obsolescencia tenga evidencia; no inferirla únicamente por la fecha |
| Archivos posiblemente innecesarios | Procedencia, propietario, relaciones, preferencias explícitas y contexto | Presentar una decisión cuando la utilidad sea subjetiva; no etiquetar como basura por intuición |
| Archivos y carpetas de gran tamaño | Tamaño asignado, función, dependencias, estado cloud y alternativas | Mantener, archivar, descargar de nuevo, retirar copia local, comprimir cuando proceda o pedir una decisión |
| Archivos sin actividad reciente observada | Fechas disponibles y fiabilidad de esas señales | Recomendar revisión o archivo; no afirmar una fecha exacta de última apertura si no puede acreditarse |
| Datos que crecen repetidamente | Evolución de tamaños entre análisis comparables y aplicación relacionada | Explicar la causa y sugerir prevención, en lugar de limpiar una y otra vez sin resolver el origen |
| Papelera | Ocupación actual, procedencia y alcance autorizado | Distinguir traslado recuperable y eliminación definitiva; no vaciarla por sorpresa |
| Contenido cloud local | Sincronización completa, cambios pendientes, conflictos, pin y capacidad pública del proveedor | Retirar solo la copia local mediante evicción compatible; conservar si el estado es incierto |
| Copias de seguridad, bibliotecas, bases de datos y máquinas virtuales | Valor, integridad, contexto y mecanismo de gestión compatible | Proteger; ofrecer información o decisiones específicas, nunca eliminación por tamaño |

Las recomendaciones deben explicar qué es el elemento, por qué se propone una acción, cuánto ocupa, qué consecuencia tiene y cómo se puede recuperar. Los tamaños lógicos, los bytes asignados y el espacio físicamente recuperable son conceptos distintos.

## Inteligencia y evidencia

El motor combina exploración directa del sistema de archivos, ubicaciones conocidas, inventario de aplicaciones, metadatos de Spotlight, cambios de jerarquías mediante FSEvents e historial local agregado. Spotlight acelera descubrimientos; FSEvents ayuda a decidir qué volver a explorar. Ninguno sustituye la comprobación del recurso antes de modificarlo.

Cada candidato mantiene por separado su **confianza**, **riesgo**, **recuperabilidad** e **importancia**, además de identidad, ubicación canónica, volumen, tamaños, fechas, propietario, contexto, estado cloud, evidencias y advertencias. Conocer exactamente qué es un archivo no autoriza eliminarlo.

Los duplicados requieren comprobación de contenido y de contexto. Tener el mismo nombre no demuestra igualdad. Tener los mismos bytes no demuestra que una copia sobre: dos proyectos pueden necesitar el mismo recurso. Los hard links y clones APFS tampoco se cuentan como copias físicamente independientes sin evidencia.

La edad de un archivo no demuestra que sea inútil. Las fechas de acceso pueden ser incompletas o verse afectadas por procesos automáticos. La aplicación debe hablar de **actividad reciente observada**, reconocer la incertidumbre y evitar promesas de conocer cada apertura histórica.

Las reglas son específicas, declarativas, versionadas y verificables. Una ubicación conocida, una extensión o una predicción de aprendizaje automático no bastan para autorizar un borrado. Lo desconocido se conserva, se aplaza o se consulta.

## Acciones, de menor a mayor impacto

El motor debe elegir la acción que resuelva la necesidad de espacio con el menor coste para el usuario: conservar, ignorar, aplazar, mantener local, retirar una copia cloud local, archivar de forma transaccional, usar un mecanismo de desinstalación compatible, trasladar a la Papelera o eliminar datos verificados y prescindibles.

Archivar conserva el original hasta verificar el destino y confirmar la sincronización remota cuando corresponda. Un fallo conserva el origen. Un fallo de evicción cloud nunca se convierte en una eliminación. Borrar un archivo dentro de una carpeta sincronizada puede borrarlo también en la nube, por lo que no sustituye a retirar su copia local.

El objetivo de espacio libre se calcula según capacidad, presión del disco, memoria, cargas de trabajo y crecimiento observado. No se limpia todo lo potencialmente limpiable. Después de cada operación relevante se vuelve a medir, se revalida el plan y se detiene al conseguir espacio suficiente.

## Seguridad obligatoria

La prioridad es: **seguridad de los datos → corrección → reversibilidad → espacio recuperado → rendimiento → apariencia**. El objetivo de calidad es cero falsos positivos destructivos; ante incertidumbre se acepta dejar una oportunidad sin ejecutar.

- NeverTouch prevalece sobre reglas, preferencias, aprendizaje y planner. Protege credenciales, comunicaciones, bibliotecas, bases de datos, fuentes, proyectos, medios originales, partidas, máquinas virtuales y copias irremplazables.
- Los paquetes y bibliotecas se tratan como unidades semánticas; no se borran archivos de su interior mediante reglas genéricas.
- Antes de cada mutación se comprueban de nuevo identidad, ruta canónica, volumen, tamaño, fechas, permisos, contexto, regla y estado cloud o de aplicación cuando sea necesario.
- Si el archivo cambia, se mueve, desaparece o queda en uso incompatible, se invalida la decisión anterior. No se ejecuta sobre una identidad incierta.
- Las operaciones se registran en un diario local. Una interrupción se recupera conservadoramente; nunca se repite un borrado a ciegas ni se sobrescribe un original para restaurar otro.
- Las pruebas destructivas utilizan exclusivamente fixtures sintéticos o entornos dedicados. No se usan los datos reales del usuario como banco de pruebas.
- El despliegue progresa por lectura, Shadow, operaciones reversibles y reglas verificadas. La automatización avanzada se habilita después de validar las etapas anteriores.

## Acceso, privacidad y recursos

El análisis amplio requiere Acceso total al disco concedido manualmente en macOS. La app abre directamente la sección correspondiente de Ajustes y verifica lecturas reales al regresar y en cada sesión. No guarda un booleano de preferencia como prueba de que macOS haya concedido acceso.

El proceso gráfico funciona como usuario normal. Full Disk Access no equivale a root. Si alguna función necesita elevación en el futuro, utilizará un helper mínimo con operaciones semánticas estrechas y validación independiente; nunca comandos o rutas arbitrarias.

Se utilizan APIs públicas y documentadas, Hardened Runtime y una identidad de firma estable. No se eluden TCC, SIP ni FileVault. Los permisos no se conceden automáticamente.

El análisis y el historial se procesan localmente, con inspección mínima de contenidos. Los archivos y sus huellas no se envían a servicios externos. Si el usuario autoriza un archivo cloud, solo se transfiere el contenido elegido al destino aprobado mediante el proveedor correspondiente.

El escaneo, la verificación de duplicados y las operaciones se adaptan a batería, presión térmica, memoria y espacio disponible. Los hashes se calculan de forma selectiva y acotada. La aplicación limita sus propios datos y archivos temporales para no agravar un disco lleno.

## Criterio de producto terminado

La aplicación debe ofrecer cobertura amplia, recomendaciones útiles y recuperación real de espacio mediante acciones justificadas. Debe poder explicar por qué actúa, por qué conserva algo y qué impide completar el análisis. El usuario no debería tener que revisar miles de nombres técnicos para obtener un resultado.

El resultado se evalúa por cobertura y precisión, datos del sistema explicados, oportunidades seguras, calidad de las decisiones, preguntas necesarias, rendimiento, estimaciones frente a medición real y causas de crecimiento. **Los GB borrados por sí solos no demuestran calidad.**

## Visión y estado de implementación

Este documento define el producto objetivo; no afirma que todas sus capacidades estén implementadas.

La versión 0.9.0 (antes 0.7.0) dispone de análisis conservador, reglas de protección, capacidades de acceso, modelos de almacenamiento, Shadow/planner y ejecución de determinados lotes revisados, incluida una regla estrecha para descargas antiguas de la caché npm verificadas mediante SHA-512. Eso no acredita todavía el análisis universal, todos los detectores especializados ni el Autopilot completo.

La versión 0.7.0 elimina el fin prematuro del análisis dirigido, prioriza hallazgos relevantes al agotar el presupuesto de retención y añade recomendaciones agrupadas de temporales, registros antiguos, descargas e instaladores antiguos, grandes consumidores y actividad antigua observada. La verificación de duplicados locales se amplía a carpetas personales, con presupuesto acotado y protección del contexto. La cobertura restante y los ejecutores especializados deben seguir ampliándose y validándose. Detectar una oportunidad y disponer de una operación segura para ejecutarla son avances distintos.

El seguimiento técnico detallado permanece en [la auditoría de la especificación](docs/SPEC-AUDIT.md), [la auditoría de APIs](docs/API-AUDIT.md) y [la matriz de pruebas](docs/TEST-MATRIX.md).

**Espacio debe ser el gestor que mejor entiende el Mac, recupera el espacio que hace falta y sabe cuándo dejar un archivo en paz.**

Desde 0.8.0 se añaden decisiones nuevas de ejecución revisada (simuladores de Xcode, imágenes de Docker sin usar, más cachés de desarrollo), un historial de espacio libre y limpiezas, el mapa de espacio, avisos de poco espacio y extras de plataforma (widget, Touch Bar, Atajos). Siguen sin implementarse la automatización general, el archivado real y la evicción de nube.
