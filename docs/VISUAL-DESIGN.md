# Dirección visual de Espacio: «Aire»

Una pantalla, una respuesta, un botón. El origen son las críticas de `docs/design-review/v2/`.

## El disco se cuenta con tres materiales

Una barra horizontal (`DiskMeter`) con lo **ocupado** (gris neutro), lo **liberable** (menta) y lo **libre** (hueco con borde de marca). La misma barra en Inicio, Resultados, Hecho, los estados intermedios y el widget. Sustituye al anillo.

## Color

| Uso | Claro | Oscuro |
| --- | --- | --- |
| Fondo | `#F6F7F9` | `#17191E` |
| Superficie | `#FFFFFF` | `#21242B` |
| Texto | `#171A21` | `#F2F4F8` |
| Texto secundario | `#5C6270` | `#A7AEBC` |
| Marca (acción principal) | `#2F55D4` | `#8AA2FF` |
| Liberable / seguro | `#0B7A5C` | `#4FD6AE` |
| Aviso | `#8F5300` | `#FFB454` |
| Irreversible | `#C0232C` | `#FF7A7A` |
| Ocupado | `#B9BEC9` | `#4A505E` |

El color de estado va en iconos, fichas y barras; el texto se lee en color primario o secundario. Son colores propios, no los del sistema: es una decisión deliberada para que app y widget digan lo mismo. Definidos en `AppTheme` (`DesignSystem.swift`) y `WidgetPalette`.

## Estructura de cada pantalla (`Screen`)

- Columna centrada de 640 pt que solo se desplaza si no cabe.
- Barra inferior fija (`ActionBar`): una frase de confianza a la izquierda y los botones a la derecha. La acción principal está siempre en el mismo sitio.
- Botones cápsula (`PillButtonStyle`): principal, secundario y destructivo. El destructivo solo aparece cuando lo marcado no se puede recuperar.
- Cifras protagonistas en SF Rounded (`Figure`), con dígitos tabulares.

## Riesgo en Resultados

Cuatro grupos: «Seguro: se vuelve a crear solo» (abierto y marcado), «Cuesta recuperarlo», «Tus descargas» y «Se pierde para siempre». El último incluye la Papelera y los simuladores con datos: no tiene «marcar todo», y la confirmación enumera lo que desaparece y ofrece conservarlo.

## Movimiento y accesibilidad

`feedback` (0,22 s) para pulsaciones y `transition` (0,3 s) para cambios de contenido; Reducir movimiento los desactiva. Aumentar contraste refuerza bordes. Intro ejecuta la acción principal; Esc vuelve atrás o detiene el trabajo, nunca descarta resultados.

## Widget

Veredicto, cifra libre y la misma barra en los tres tamaños; el grande añade «Buscar espacio», «Tu disco» e «Historial».

## Icono

Anillo blanco abierto con un pequeño círculo que sale por la abertura sobre una baldosa azul. `scripts/generate-icon.swift` lo dibuja y `scripts/generate-icon.sh` genera `Resources/AppIcon.icns`.

## Primero la lista, después el análisis

La búsqueda enseña lo que se puede limpiar en cuanto lo tiene. El análisis profundo (duplicados y crecimiento) sigue detrás sin tocar la lista, y con menos espacio libre que el umbral de aviso se deja para cuando se pida.

## Cuando limpiar no basta

Si ni marcando todo se llega a ir holgado, `RestSection` enseña dónde está el resto. Los textos salen de `Remedy` (`StorageCore`): pasos comprobados, qué se pierde y, si no hay forma oficial, se dice. Esa lista no borra nada.
