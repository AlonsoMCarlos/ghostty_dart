// The code of doc/images.md.
import 'package:flutter/widgets.dart';
// #region decoder
import 'package:ghostty_dart/ghostty_dart.dart' show setVtPngDecoder;
import 'package:ghostty_dart_flutter/ghostty_dart_flutter.dart';

void main() {
  setVtPngDecoder(decodeVtPng);
  runApp(const MyApp());
}
// #endregion decoder

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox();
}

VtTerminalController withoutImages() {
  // #region limit
  final controller = VtTerminalController(
    imageStorageLimit: 0, // no images; programs fall back to text
  );
  // #endregion limit
  return controller;
}
