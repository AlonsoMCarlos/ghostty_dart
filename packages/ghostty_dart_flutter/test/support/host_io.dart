import 'dart:io';
import 'dart:typed_data';

/// Whether [path] exists.
bool fileExists(String path) => File(path).existsSync();

/// The bytes of [path], relative to the package root.
Future<Uint8List> readFile(String path) => File(path).readAsBytes();

/// Nothing to do: loaded fonts are always used.
void allowLoadedFonts() {}

/// The environment variable [name].
String? environmentVariable(String name) => Platform.environment[name];

/// Whether libghostty-vt was built for macOS.
bool get isMacOSBuild => Platform.isMacOS;
