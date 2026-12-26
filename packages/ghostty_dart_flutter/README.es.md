<!-- source: README.md@5b1fee2b8616c2da9e668dbb6d37994d2c586e9d -->
[English](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/packages/ghostty_dart_flutter/README.md) | **Español**

# ghostty_dart_flutter

[![pub package](https://img.shields.io/pub/v/ghostty_dart_flutter.svg)](https://pub.dev/packages/ghostty_dart_flutter)
[![pub points](https://img.shields.io/pub/points/ghostty_dart_flutter)](https://pub.dev/packages/ghostty_dart_flutter/score)
[![CI](https://github.com/AlonsoMCarlos/ghostty_dart/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/AlonsoMCarlos/ghostty_dart/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/packages/ghostty_dart_flutter/LICENSE)

Un *widget* de terminal para Flutter sobre
[`ghostty_dart`](https://pub.dev/packages/ghostty_dart), los *bindings* de
Dart para [libghostty-vt](https://lib.ghostty.org/vt/) 1.x, el motor de
emulación de terminal de [Ghostty](https://ghostty.org). Conéctalo a una
pty, un *socket* o un canal SSH: dibuja la pantalla y envía al programa las
teclas, el texto, el ratón y los toques del usuario.

> [!NOTE]
> **No oficial.** Es un proyecto independiente, sin afiliación, respaldo
> ni patrocinio del proyecto Ghostty ni de Hack Club. «Ghostty» es una
> marca de sus respectivos titulares y aquí solo se usa para describir la
> base sobre la que se construye este paquete.

![VtTerminalView mostrando salida ANSI y truecolor, estilos de texto, subrayados ondulados y caracteres de dibujo de cajas](https://raw.githubusercontent.com/AlonsoMCarlos/ghostty_dart/main/packages/ghostty_dart_flutter/doc/screenshot.png)

La [aplicación de demostración](https://github.com/AlonsoMCarlos/ghostty_dart/tree/main/apps/demo)
ejecuta tu shell en Linux, macOS y Windows.
**[Pruébala en el navegador](https://alonsomcarlos.github.io/ghostty_dart/)**, con una pequeña shell simulada.

- **El motor de terminal de Ghostty.** El análisis de la salida, la
  pantalla, el historial (*scrollback*), la codificación de teclas (la
  heredada, el protocolo de teclado de Kitty y los registros de tecla de
  Windows), los informes de ratón, la selección y la protección al pegar
  vienen de libghostty-vt 1.x, el mismo código que ejecuta la aplicación
  Ghostty.
- **Solo dibuja lo que cambia, sin maquetar texto.** La vista vuelve a
  grabar únicamente las filas que el terminal marca como modificadas,
  dibujando sus glifos desde un atlas de glifos con una llamada a
  `drawRawAtlas` por fila, y conserva el resto (y el contenido de fila
  mostrado hace poco) como imágenes en caché. Un terminal inactivo no
  vuelve a grabar nada.
- **No le roba las teclas a la shell.** Ctrl+V y Ctrl+A llegan al programa;
  copiar y pegar siguen la convención de los terminales de tu plataforma.
  Incluye composición con IME, teclados en pantalla (con una barra de
  teclas para Esc, Ctrl, Alt, Tab y flechas), seguimiento del ratón que se
  puede saltar con Mayús y texto para lectores de pantalla.

## Plataformas

| Plataforma | Estado | Pruebas |
|---|---|---|
| Linux | ✅ | Pruebas de *widgets* y *goldens* en CI; compilación de la demo en CI |
| macOS | ✅ | Pruebas de *widgets* en CI (los *goldens* son solo de Linux) |
| Windows | ✅ | Pruebas de *widgets*, y de teclas a través de una consola real (ConPTY), en CI (los *goldens* son solo de Linux) |
| Android | ✅ | CI: el emulador con Android 7.0 y 16 (desplazamiento y selección táctiles, teclado en pantalla y rotación). A mano en un móvil arm64 con Android 16: lo mismo, y el zoom |
| iOS | ⚠️ | En la CI, en el simulador con iOS 26: táctil, teclado en pantalla y giro; aún no se ha probado en un dispositivo |
| Web (compilada a JavaScript y a WebAssembly) | ✅ | Pruebas de *widgets* en Chrome en CI (los *goldens* son solo de Linux); aún sin probar en el navegador de un móvil |

La biblioteca nativa la proporciona el *build hook* de `ghostty_dart` (por
defecto, un binario precompilado y fijado por sha256); consulta su
[tabla de plataformas](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/packages/ghostty_dart/README.es.md#plataformas).

## Inicio rápido

```sh
flutter pub add ghostty_dart_flutter
```

El controlador no depende de ninguna pty: escribe en él la salida del
programa y envía lo que emite (`onOutput`) a la entrada del programa.

```dart
import 'package:flutter/widgets.dart';
import 'package:ghostty_dart_flutter/ghostty_dart_flutter.dart';

final controller = VtTerminalController(
  onOutput: (bytes) => connection.add(bytes), // keys, pastes, replies
  onResize: (cols, rows, pixelWidth, pixelHeight) =>
      connection.resize(rows: rows, cols: cols), // tell the pty the new size
);
connection.listen(controller.writeBytes); // the program's output (Uint8List)

Widget build(BuildContext context) => VtTerminalView(
  controller: controller,
  autofocus: true,
  textStyle: const TextStyle(fontFamily: 'JetBrains Mono', fontSize: 14),
);
// When done: controller.dispose(). The view never disposes it.
```

- [`example/lib/main.dart`](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/packages/ghostty_dart_flutter/example/lib/main.dart)
  es una aplicación completa con un eco local en lugar de una shell, así
  que funciona sin pty.
- [`apps/demo`](https://github.com/AlonsoMCarlos/ghostty_dart/tree/main/apps/demo)
  conecta tu shell real mediante
  [`flutter_pty2`](https://pub.dev/packages/flutter_pty2) (bytes de
  entrada y salida, escrituras que no bloquean, un `close()` real), con
  cambio de tamaño, título y reinicio al salir. `ghostty_dart_flutter` no
  depende de ningún paquete de pty. flutter_pty2 es joven (cuatro versiones
  mayores en 2026, pocos usuarios) y compila su propio código C en tu
  máquina mediante un build hook, así que necesita clang (Linux), Xcode
  (macOS) o Visual Studio (Windows); fija su versión y revísalo como
  cualquier otra dependencia nativa. El README de la demo enumera lo que
  comprobamos y lo que queda pendiente.

Incluye una fuente monoespaciada en tu aplicación: Flutter no tiene una
familia monoespaciada portable, y las celdas se miden con la fuente que
indiques. En la web es imprescindible, porque allí Flutter no puede usar las
fuentes instaladas en el equipo.

**En la web**, carga libghostty-vt antes de crear un controlador. El módulo
viaja con tu compilación web como un recurso, así que no hay nada que servir
ni configurar, y en las plataformas nativas la llamada solo comprueba la
biblioteca:

```dart
Future<void> main() async {
  await ensureVtInitialized();
  runApp(const MyApp());
}
```

**En pantallas táctiles**, arrastrar desplaza el texto con la inercia de la
plataforma, y una pulsación larga selecciona una palabra, con tiradores para
ajustar la selección (`selectionControls:` acepta los de tu aplicación).
Dentro de un `InteractiveViewer`, pasa su escala en `zoom:` al terminar el
pellizco y el texto se mantiene nítido. Con `onTerminalScroll:` la aplicación
puede hacerse cargo de un desplazamiento, por ejemplo para paginar un
historial remoto.

En las plataformas nativas, las imágenes enviadas con el [protocolo de gráficos de Kitty](https://sw.kovidgoyal.net/kitty/graphics-protocol/)
(`kitten icat`, `timg`, las vistas previas de los gestores de archivos) se
dibujan en la cuadrícula, animaciones incluidas. La mayoría de las
herramientas envía PNG, que libghostty-vt decodifica a través de un punto
de enganche global del proceso; instala el decodificador incluido una vez
al arrancar:

```dart
import 'package:ghostty_dart/ghostty_dart.dart' show setVtPngDecoder;

void main() {
  setVtPngDecoder(decodeVtPng); // Dart puro; rechaza la entrada malformada
  runApp(const MyApp());
}
```

Pasa el tamaño de la ventana en píxeles al redimensionar tu pty
(`pixelWidth` y `pixelHeight` en `onResize`): las herramientas de imágenes
lo leen para ajustar su salida. Las imágenes ocupan hasta 10 MB por
pantalla de forma predeterminada; `VtTerminalController(imageStorageLimit: 0)`
las desactiva.

## Migrar desde xterm

[`ghostty_dart_xterm`](https://pub.dev/packages/ghostty_dart_xterm) replica la API
pública de [`xterm`](https://pub.dev/packages/xterm) 4.0.0 sobre este widget,
así que la mayoría de las aplicaciones migran cambiando el import; su
[`COMPATIBILITY.md`](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/packages/ghostty_dart_xterm/COMPATIBILITY.md) enumera cada miembro que difiere y su
[guía de migración](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/packages/ghostty_dart_xterm/MIGRATING_FROM_XTERM.es.md) explica cada diferencia.
Para usar este widget directamente, las formas se parecen:

| `xterm` 4.0.0 | `ghostty_dart_flutter` |
|---|---|
| `Terminal` + `TerminalView(terminal)` | `VtTerminalController` + `VtTerminalView(controller: ...)` |
| `terminal.write(String)` | `controller.write(String)` o `controller.writeBytes(Uint8List)` |
| `terminal.onOutput` (`String`) | `onOutput` (`Uint8List`, ya en UTF-8) |
| `terminal.onResize(w, h, pw, ph)` | `onResize(cols, rows, pixelWidth, pixelHeight)` |
| `TerminalView(theme: ...)` | `controller.theme = VtTerminalTheme(...)` |

Comportamiento que difiere a propósito:

- **Ctrl+V y Ctrl+A van a la shell.** xterm 4.0.0 los asocia a pegar y a
  seleccionar todo. Aquí se copia con Ctrl+Mayús+C o Ctrl+Insert, se pega
  con Ctrl+Mayús+V o Mayús+Insert, y con Cmd+C y Cmd+V en las plataformas
  de Apple, como en la mayoría de los terminales de escritorio. Pasa
  `shortcuts:` para cambiarlos.
- **Los pegados inseguros se retienen.** El texto con un salto de línea
  pegado en un programa sin *bracketed paste* solo se pega si
  `onUnsafePaste` devuelve `true`.
- **El historial se limita en bytes** (10 MiB por defecto), no en líneas;
  también está disponible `scrollbackMaxLines`.

## Benchmarks

Tiempos de fotograma frente a `xterm` 4.0.0 y `xterm2` 5.6.0, con los
mismos flujos de bytes en una rejilla de 200 × 60, medidos el 24 de
diciembre de 2026 en una sola máquina virtual en la nube (AMD Ryzen 5 3600,
6 vCPU, **sin GPU**: Xvfb con el rasterizador por software de Mesa),
Flutter 3.50.4, Impeller (OpenGL ES), relación de píxeles 2, modo
*profile*, 3 pasadas de 300 fotogramas. Tiempo medio de UI (construcción,
*layout* y pintado) por fotograma, más la escritura previa, en ms.
«(párrafos)» es esta misma vista con
`textRendering: VtTextRendering.paragraphs`:

| Escenario | ghostty_dart_flutter | (párrafos) | xterm 4.0.0 | xterm2 5.6.0 |
|---|---:|---:|---:|---:|
| inactivo (fotograma forzado, sin cambios) | 0,15 | 0,16 | 0,17 | 0,16 |
| 3 filas reescritas con texto nuevo por fotograma | **0,97** | 2,78 | 25,92 | 31,02 |
| salida que se desplaza (`cat`, 6 líneas por fotograma) | **1,29** | 1,95 | 7,12 | 7,70 |
| pantalla completa de texto nuevo por fotograma | **6,48** | 38,02 | 28,82 | 32,13 |
| tipo htop: cambia el 20 % de las celdas, en todas las filas, por fotograma | **6,46** | 41,66 | 27,48 | 32,25 |
| pantalla completa, 8 pantallas repetidas (reproducción de caché) | 2,95 | **2,88** | 29,86 | 34,27 |

- **Más rápido que ambos en todos los escenarios que cambian la pantalla:**
  unas 27 veces menos tiempo de UI que `xterm` 4.0.0 cuando cambian pocas
  filas (una shell, escribir en un editor), unas 5,5 veces con salida que
  se desplaza, unas 4,4 veces con una pantalla completa de texto nuevo,
  unas 4,3 veces con una pantalla tipo htop, y unas 10 veces cuando un
  programa alterna entre pantallas que ya dibujó. Solo se graban las filas
  que cambian, sus glifos salen de un atlas en lugar de maquetar texto y
  las filas se guardan en caché por contenido.
- **La memoria está acotada por vista:** las imágenes de fila en caché,
  las imágenes del atlas y el texto maquetado comparten `cacheBudget`
  (16 MiB por defecto; se libera cuando la vista se oculta, se desvincula
  o hay presión de memoria). Eso basta para las ocho pantallas de
  200 × 60 con muchos colores de la reproducción de caché, con margen.
- **El tiempo de rasterizado es mayor que con párrafos** en este
  rasterizador por software: unos 188–197 ms por fotograma con el atlas,
  156–166 ms con párrafos y 194–218 ms con los *widgets* de xterm (al
  desplazar: 152, 145 y 140–146 ms). Es rasterizado por software de una
  ventana de 3600 × 2200 px, donde cada glifo es un cuadrilátero con
  textura. Con GPU la relación se invierte: en un *runner* macOS de GitHub
  (Apple M1 virtual, Impeller sobre Metal, DPR 1 y fuente de 7 px, así que
  es solo orientativo), una pantalla completa nueva se rasterizó en 1,5 ms
  con el atlas, 5,0 ms con párrafos y 21–24 ms con los *widgets* de xterm.
  Si el tiempo de rasterizado importa en tu dispositivo, mide ambos
  caminos.
- **En un móvil** (Snapdragon 7 Gen 3, Android 16, 60 actualizaciones por
  segundo), una sesión de 200 × 60 ajustada al ancho tarda 12,6 ms de UI
  por pantalla completa de texto nuevo, frente a 49,3 de `xterm` 4.0.0 y
  57,0 de `xterm2` 5.6.0, que muestran 13 actualizaciones por segundo donde
  esta vista muestra 53. En una cuadrícula de 50 × 40 los tres dan abasto,
  con 8,3, 9,7 y 11,0 ms.

La tabla completa (p90, p99, peor caso, rasterizado, escritura), la
metodología y el comando están en
[`benchmarks/README.md`](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/benchmarks/README.md#frame-time-benchmark-widgets) (en inglés).

## Comparación

Datos a 24 de diciembre de 2026. Cada proyecto eligió un equilibrio
distinto y, en particular, `xterm` es hoy la opción madura y más usada.

| Paquete | Motor | Web | Estrategia de repintado | API de `xterm` 4.0.0 |
|---|---|---|---|---|
| `ghostty_dart_flutter` | libghostty-vt 1.1.0 (ABI en C estable), FFI y wasm | Sí | Solo filas modificadas, atlas de glifos con `drawRawAtlas` (párrafos por fila como opción), imágenes de fila en caché por contenido | Con [`ghostty_dart_xterm`](https://pub.dev/packages/ghostty_dart_xterm) |
| [`xterm`](https://pub.dev/packages/xterm) 4.0.0 | Dart puro | Sí | Toda la pantalla en cada cambio, un párrafo por celda | Es la API |
| [`xterm2`](https://pub.dev/packages/xterm2) 5.6.0 | Dart puro (`xterm2_core`) | Sí | Pinta celda a celda | La misma API (es un *fork*) |
| [`flterm`](https://pub.dev/packages/flterm) 0.0.6 (+ [`libghostty`](https://pub.dev/packages/libghostty) 0.0.13) | Un *commit* de libghostty-vt anterior a 1.0, FFI y wasm | Sí | Atlas de glifos con `drawRawAtlas` | No |

Lo que `ghostty_dart_flutter` **todavía no** hace: no dibuja imágenes en la
web, en iOS solo se ha probado en el simulador, y su propia API no es la
de xterm (para eso está el adaptador `ghostty_dart_xterm`). Si hoy
necesitas algo de eso, los paquetes anteriores ya lo ofrecen. `flterm` no
está en nuestro *benchmark* de fotogramas porque se basa en otra
libghostty-vt.

## Cadena de suministro

- **Una sola dependencia además de Flutter:** `ghostty_dart`, del mismo
  repositorio. Su *build hook* descarga una libghostty-vt precompilada
  para tu plataforma, la comprueba contra un sha256 fijado en su código
  fuente, hace fallar la compilación si no coincide y nunca ejecuta código
  descargado. Los binarios se compilan en la CI de este repositorio a
  partir del código fuente firmado de upstream, con atestaciones de
  procedencia; todos salvo los de Apple son reproducibles bit a bit.
- **Sin código propio en tiempo de compilación.** Este paquete no tiene
  *build hook* ni código nativo.
- El repositorio versiona sus *lockfiles*, fija sus GitHub Actions por
  *commit* y no adopta ninguna versión de una dependencia con menos de 3
  días. Los detalles están en la
  [política de seguridad](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/SECURITY.es.md).

## Documentación

- Guías (en inglés):
  - [Primeros pasos](https://pub.dev/documentation/ghostty_dart_flutter/latest/topics/getting-started-topic.html): instalación, tipografías y un primer terminal
  - [Conectar un programa](https://pub.dev/documentation/ghostty_dart_flutter/latest/topics/connecting-a-program-topic.html): una shell, SSH o cualquier otra cosa
  - [Aspecto](https://pub.dev/documentation/ghostty_dart_flutter/latest/topics/appearance-topic.html): tipografías, colores, cursor, zoom y accesibilidad
  - [Teclado y texto](https://pub.dev/documentation/ghostty_dart_flutter/latest/topics/keyboard-and-text-input-topic.html): atajos, teclados en pantalla y métodos de entrada
  - [Táctil, ratón y desplazamiento](https://pub.dev/documentation/ghostty_dart_flutter/latest/topics/touch-mouse-and-scrolling-topic.html): enlaces, menús e inercia
  - [Selección y portapapeles](https://pub.dev/documentation/ghostty_dart_flutter/latest/topics/selection-and-clipboard-topic.html): copiar, pegar con seguridad y buscar
  - [Tamaño y disposición](https://pub.dev/documentation/ghostty_dart_flutter/latest/topics/size-and-layout-topic.html): cuadrículas fijas, teclado en pantalla, pestañas y ventanas emergentes
  - [Imágenes](https://pub.dev/documentation/ghostty_dart_flutter/latest/topics/images-topic.html): el protocolo gráfico de Kitty
  - [Rendimiento](https://pub.dev/documentation/ghostty_dart_flutter/latest/topics/performance-topic.html): salida rápida y memoria
- [Referencia de la API](https://pub.dev/documentation/ghostty_dart_flutter/latest/) (en inglés)
- [`ghostty_dart`](https://pub.dev/packages/ghostty_dart), para la API del
  terminal que hay detrás de `controller.terminal` y las opciones del
  *build hook*
- [Registro de cambios](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/packages/ghostty_dart_flutter/CHANGELOG.md) (en inglés)
- [Cómo contribuir](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/CONTRIBUTING.es.md)
  y [política de seguridad](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/SECURITY.es.md)
- [*Issues*](https://github.com/AlonsoMCarlos/ghostty_dart/issues)

## Licencia

Este paquete tiene licencia MIT (consulta
[LICENSE](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/packages/ghostty_dart_flutter/LICENSE)).
La biblioteca libghostty-vt que proporciona `ghostty_dart` contiene además
código con otras licencias (la propia libghostty-vt es MIT, Copyright (c)
2024 Mitchell Hashimoto, Ghostty contributors). `ghostty_dart` incluye todos
los avisos en su archivo
[NOTICES](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/packages/ghostty_dart/NOTICES),
y Flutter los añade a la página de licencias de tu aplicación
(`LicenseRegistry`, `showLicensePage`) sin ningún paso adicional.
