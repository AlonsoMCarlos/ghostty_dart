<!-- source: README.md@dc68f064ec65d07d34546b2d4ad5a9b34d1b2f9e -->
[English](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/packages/ghostty_dart/README.md) | **Español**

# ghostty_dart

[![pub package](https://img.shields.io/pub/v/ghostty_dart.svg)](https://pub.dev/packages/ghostty_dart)
[![pub points](https://img.shields.io/pub/points/ghostty_dart)](https://pub.dev/packages/ghostty_dart/score)
[![CI](https://github.com/AlonsoMCarlos/ghostty_dart/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/AlonsoMCarlos/ghostty_dart/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/packages/ghostty_dart/LICENSE)

*Bindings* de Dart para [libghostty-vt](https://lib.ghostty.org/vt/) 1.x, el
motor de emulación de terminal de [Ghostty](https://ghostty.org). Recibe los
bytes que un programa escribe en su pty y devuelve una pantalla emulada por
completo: celdas, estilos, colores, cursor, historial (*scrollback*), modos
y las respuestas que el programa espera.

> [!NOTE]
> **No oficial.** Es un proyecto independiente, sin afiliación, respaldo
> ni patrocinio del proyecto Ghostty ni de Hack Club. «Ghostty» es una
> marca de sus respectivos titulares y aquí solo se usa para describir la
> biblioteca a la que enlaza este paquete.

- **Toda la API en C de libghostty-vt 1.1, en Dart idiomático.** Estado y
  opciones del terminal, todos los *callbacks* (respuestas a la pty, campana,
  título, portapapeles…), un estado de renderizado por lotes, codificación
  de teclado y ratón (incluido el protocolo de teclado de Kitty), selección,
  búsqueda, formateo, instantáneas y gráficos de Kitty. Sin tipos de
  `dart:ffi` en la API pública y sin depender de Flutter.
- **Procesamiento de entrada rápido.** En nuestro *benchmark* consumió la
  salida de la pty entre 5,8 y 12,1 veces más rápido que el más rápido
  entre xterm 4.0.0 y xterm2_core (AOT, bloques de 64 KiB, de extremo a
  extremo), con menos crecimiento de memoria. Las cifras y sus salvedades
  están en [Benchmarks](#benchmarks).
- **Sin necesidad de compilar nada.** El *build hook* descarga un binario
  precompilado para tu plataforma de destino (12 en total), lo verifica
  contra un sha256 fijado en el código fuente del paquete y hace fallar la
  compilación ante cualquier discrepancia. Cada binario tiene una atestación de procedencia de
  compilación.

## Plataformas

| Plataforma | Binario precompilado | Pruebas |
|---|---|---|
| Linux x64, arm64 (glibc 2.28+) | ✅ | Batería de pruebas completa |
| macOS arm64, x64 (macOS 13+) | ✅ | Batería de pruebas completa |
| Windows x64, arm64 | ✅ | Batería de pruebas completa (arm64 sin garantías) |
| Android arm64, arm, x64 (API 24+) | ✅ | CI: comprobaciones de formato (símbolos exportados, dependencias, páginas de 16 KB), y x64 en el emulador con Android 7.0 y 16; arm64, además, a mano en un móvil |
| iOS arm64, simulador arm64 y x64 (iOS 14+) | ✅ | CI: comprobaciones de formato, y arm64 en el simulador con iOS 26 |
| Web (dart2js y dart2wasm) | Módulo WebAssembly, dentro del paquete | Batería de pruebas completa en Chrome; el analizador, también en Firefox y Safari |

La batería de pruebas completa se ejecuta en cada *pull request* en Linux
x64, macOS arm64 y Windows x64, y contra los binarios de cada *release* en
las seis plataformas de escritorio (se suman Linux arm64, macOS x64 y
Windows arm64).

## Inicio rápido

```sh
dart pub add ghostty_dart
```

```dart
import 'dart:convert';

import 'package:ghostty_dart/ghostty_dart.dart';

void main() {
  final terminal = VtTerminal(cols: 80, rows: 24);
  terminal.write(utf8.encode('Hello, \x1b[1;32mworld\x1b[0m!\r\n'));
  print(TerminalFormatter(terminal).formatText()); // Hello, world!
  terminal.dispose(); // also frees the formatter
}
```

**En la web**, sirve el módulo WebAssembly que incluye este paquete
(`package:ghostty_dart/assets/ghostty-vt.wasm`) y cárgalo antes que nada,
porque un navegador solo puede hacerlo de forma asíncrona. En las plataformas
nativas la llamada solo comprueba la versión de la biblioteca. En una
aplicación Flutter, `ensureVtInitialized()` de `ghostty_dart_flutter` se
encarga de todo.

```dart
Future<void> main() async {
  await loadVtLibrary(url: Uri.parse('ghostty-vt.wasm'));
  // ...
}
```

Dos funciones necesitan una plataforma nativa: los gráficos de Kitty, que
libghostty-vt deja fuera de su módulo WebAssembly, y `useVtStderrLogging`.

Para dibujar una pantalla, actualiza un `RenderState` una vez por fotograma
y recorre sus filas modificadas por tramos de estilo: así haces una llamada
de dibujo por tramo, no por celda:

```dart
final renderState = RenderState();
terminal.onWritePty = replies.add; // queue; send to the pty later
terminal.write(chunk); // a Uint8List read from the pty

renderState.update(terminal);
for (final row in renderState.dirtyRows) {
  for (var x = 0; x < row.length; x = row.styleRunEnd(x)) {
    final style = row.styleAt(x); // draw the run [x, styleRunEnd(x))
  }
}
renderState.markClean(); // frame drawn: clears the dirty flags
renderState.dispose();
```

Los objetos nativos pertenecen a sus envoltorios de Dart: llama a
`dispose()` cuando termines (un *finalizer* actúa como red de seguridad).
Un recorrido más largo, con efectos, renderizado ANSI, codificación de
teclas, selección, copia y búsqueda, está en
[`example/main.dart`](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/packages/ghostty_dart/example/main.dart).

**Para aplicaciones Flutter** hay dos paquetes construidos sobre este:
[`ghostty_dart_flutter`](https://pub.dev/packages/ghostty_dart_flutter), un
*widget* de terminal, y
[`ghostty_dart_xterm`](https://pub.dev/packages/ghostty_dart_xterm), un
adaptador con la API de `package:xterm` 4.0.0.

## Benchmarks

Rendimiento del procesamiento de entrada (análisis VT y actualización de la
pantalla y del historial) sobre los mismos flujos de bytes deterministas,
medido el 2026-12-24: AMD Ryzen 5 3600, Linux, Dart 3.14.4, libghostty-vt
1.1.0 ReleaseFast, AOT, bloques de 64 KiB y un terminal de 200×50 con
10 000 líneas de historial. Los motores xterm incluyen la decodificación
UTF-8, como hacen las aplicaciones que leen de una pty.

| Carga | ghostty_dart | xterm 4.0.0 | xterm2_core 1.1.0 | Aceleración frente al más rápido del resto |
|---|---:|---:|---:|---:|
| `ascii` | 276,4 MB/s | 12,1 MB/s | 23,6 MB/s | 11,7× |
| `sgr` | 128,2 MB/s | 14,7 MB/s | 22,2 MB/s | 5,8× |
| `unicode` | 203,1 MB/s | 25,8 MB/s | 8,4 MB/s | 7,9× |
| `tui` | 184,5 MB/s | 15,0 MB/s | 22,4 MB/s | 8,2× |
| `wrapped` | 726,8 MB/s | 14,7 MB/s | 59,9 MB/s | 12,1× |

La memoria residente creció entre +0,5 y +18,3 MiB con ghostty_dart, frente
a entre +1,5 y +91,7 MiB con los motores xterm, en las mismas cargas.

Salvedades, en resumen:

- Solo se mide el procesamiento de la entrada, no el pintado, la
  maquetación ni los *widgets*, así que estas cifras no predicen los
  fotogramas por segundo de una aplicación Flutter.
- Todos los motores guardan 10 000 líneas de historial, para que la
  comparación sea justa. El valor predeterminado de libghostty-vt es un
  límite por bytes que guarda mucho menos historial y es más rápido.
- En la carga `unicode` las pantallas difieren en la disposición de las
  celdas: libghostty-vt agrupa grafemas, mientras que los motores xterm dan
  a cada punto de código su propio ancho.
- Es una única máquina virtual compartida en la nube, así que cabe esperar
  un pequeño porcentaje de ruido, y las diferencias de RSS son aproximadas.
  Vuelve a ejecutarlo en tu hardware antes de citar una cifra.

**En la web**, el módulo procesó los mismos flujos entre 5 y 28 veces más
rápido que el más rápido de los dos motores xterm compilados a JavaScript,
en Chrome, Firefox y Safari
([*benchmark* web](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/benchmarks/README.md#web-benchmark)).

La metodología, las tablas JIT y de 4 KiB, las comprobaciones de corrección
y todas las salvedades están en
[`benchmarks/README.md`](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/benchmarks/README.md),
junto con la orden que las reproduce.

## Comparación

Datos a 24 de diciembre de 2026. Cada uno de estos proyectos optó por
compromisos distintos, y
`xterm`, en particular, es hoy la opción madura y más extendida.

| Paquete | Motor | *Widget* de Flutter | Web | API de `xterm` 4.0.0 |
|---|---|---|---|---|
| `ghostty_dart` | libghostty-vt 1.1.0 (ABI en C estable), FFI y wasm | En [`ghostty_dart_flutter`](https://pub.dev/packages/ghostty_dart_flutter) | Sí | En [`ghostty_dart_xterm`](https://pub.dev/packages/ghostty_dart_xterm) |
| [`xterm`](https://pub.dev/packages/xterm) 4.0.0 | Dart puro | Sí | Sí | Es la propia API |
| [`xterm2`](https://pub.dev/packages/xterm2) 5.6.0 | Dart puro (`xterm2_core`) | Sí | Sí | La misma API (es un *fork*) |
| [`libghostty`](https://pub.dev/packages/libghostty) 0.0.13 + [`flterm`](https://pub.dev/packages/flterm) 0.0.6 | Un *commit* de libghostty-vt anterior a 1.0, FFI y wasm | Sí (`flterm`) | Sí | No |

Por sí mismo, `ghostty_dart` no dibuja nada; para eso está el paquete del
*widget*.

## Cadena de suministro

El *build hook* se ejecuta en tu máquina, así que se le exige un estándar
estricto:

- **Fijado y verificado.** La fuente predeterminada, `prebuilt`, descarga el
  binario de tu plataforma desde la *release* de GitHub
  [`native-v1.1.0-r1`](https://github.com/AlonsoMCarlos/ghostty_dart/releases/tag/native-v1.1.0-r1)
  (con su `SHA256SUMS`) y lo comprueba contra el sha256 fijado en el código
  del paquete. Si no coincide, la compilación falla. El *hook* nunca
  ejecuta código descargado ni descarga nada que no esté fijado.
- **Compilado en CI a partir de código firmado.** La CI de este repositorio
  compila los binarios a partir del *tarball* oficial de libghostty-vt,
  tras comprobar su firma minisign y un sha256 fijado.
- **El módulo web es el oficial.** El paquete contiene el `ghostty-vt.wasm`
  firmado por libghostty-vt, byte a byte; no se descarga nada en ejecución.
- **Con atestación y reproducible.** Cada binario que compilamos lleva una atestación de
  procedencia de compilación, y todos salvo los de Apple son reproducibles
  bit a bit.

Para comprobar los binarios tú mismo (sumas de comprobación, atestaciones y
recompilación), sigue
[Cómo verificar los binarios precompilados](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/SECURITY.es.md#cómo-verificar-los-binarios-precompilados)
en la política de seguridad. Además, el repositorio versiona sus
*lockfiles* y no adopta ninguna versión de una dependencia publicada hace
menos de 3 días.

## Opciones del build hook

Se definen en `hooks: user_defines: ghostty_dart:` del `pubspec.yaml` raíz:

```yaml
hooks:
  user_defines:
    ghostty_dart:
      source: path    # prebuilt (default), path or system
      path: path/to/libghostty-vt.so.1.0.0
```

- `source: prebuilt` (predeterminada) descarga el binario fijado.
  `url_pattern` lo dirige a un espejo https; el sha256 fijado se sigue
  verificando.
- `source: path` usa un archivo de biblioteca, o un directorio que lo
  contenga, para compilar sin red o usar una biblioteca compilada por ti.
- `source: system` carga una libghostty-vt 1.x instalada en el sistema.

La referencia completa (variables de sustitución, tiempos de espera,
*proxies* y versiones mínimas de cada sistema operativo) está en el tema [Build hook options](https://pub.dev/documentation/ghostty_dart/latest/topics/build-hook-options-topic.html),
en inglés.

## Documentación

- Guías (en inglés):
  - [Fundamentos del terminal](https://pub.dev/documentation/ghostty_dart/latest/topics/terminal-basics-topic.html)
  - [Dibujar la pantalla](https://pub.dev/documentation/ghostty_dart/latest/topics/drawing-the-screen-topic.html)
  - [Codificar la entrada](https://pub.dev/documentation/ghostty_dart/latest/topics/encoding-input-topic.html)
  - [Selección y búsqueda](https://pub.dev/documentation/ghostty_dart/latest/topics/selection-and-search-topic.html)
  - [Estado y memoria](https://pub.dev/documentation/ghostty_dart/latest/topics/state-and-memory-topic.html)
  - [Sin un terminal](https://pub.dev/documentation/ghostty_dart/latest/topics/without-a-terminal-topic.html)
  - [Web](https://pub.dev/documentation/ghostty_dart/latest/topics/web-topic.html)
  - [Opciones del *build hook*](https://pub.dev/documentation/ghostty_dart/latest/topics/build-hook-options-topic.html)
- [Referencia de la API](https://pub.dev/documentation/ghostty_dart/latest/) (en inglés)
- [Registro de cambios](https://pub.dev/packages/ghostty_dart/changelog) (en inglés)
- [Cómo contribuir](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/CONTRIBUTING.es.md)
  y [política de seguridad](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/SECURITY.es.md)
- [Incidencias](https://github.com/AlonsoMCarlos/ghostty_dart/issues)

## Licencia

Este paquete se distribuye bajo la licencia MIT (consulta
[LICENSE](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/packages/ghostty_dart/LICENSE)).
La biblioteca libghostty-vt que proporciona el *build hook* contiene además
código con otras licencias: la propia libghostty-vt (MIT, Copyright (c) 2024
Mitchell Hashimoto, Ghostty contributors), simdutf, Highway, Wuffs, uucode
con datos de Unicode, la biblioteca estándar de Zig y, en los binarios de
Windows y Android, código de arranque del *runtime* de C (mingw-w64,
bionic). [NOTICES](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/packages/ghostty_dart/NOTICES)
contiene el texto de todas ellas. Las aplicaciones Flutter lo muestran en su
página de licencias (`LicenseRegistry`, `showLicensePage`) sin ningún paso
adicional. Un programa Dart que distribuya la biblioteca debe distribuir
`NOTICES` con ella.
