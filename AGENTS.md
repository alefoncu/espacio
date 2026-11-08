# Instrucciones del proyecto

## Entrega en la aplicación instalada

El usuario exige que todos los cambios se implementen directamente en la app que utiliza, ubicada en `~/Applications/Espacio.app`.

- No dar por terminado un cambio dejando únicamente fuentes, recursos, una vista previa o un bundle en `build/`.
- Compilar y empaquetar los cambios, actualizar la app instalada y verificar su firma.
- Cerrar la instancia anterior antes de sustituir el bundle, volver a abrir la app instalada y comprobar el resultado visible cuando el cambio afecte a la interfaz.
- Si hay una operación activa que no conviene interrumpir, esperar a que termine o explicar el bloqueo concreto antes de sustituirla.
- Conservar datos, configuración y permisos existentes. Si macOS exige renovar un permiso tras recompilar, indicarlo al usuario; no conceder permisos de privacidad automáticamente.
- Informar de cualquier bloqueo real que impida instalar o verificar el cambio. No presentar una compilación aislada como si ya estuviera aplicada a la app del usuario.

Esta instrucción persiste para futuras tareas en este proyecto.
