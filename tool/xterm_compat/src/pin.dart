// Fail-closed pinning of the sources the snapshots are read from.
//
// pub verifies an archive's sha256 only when it downloads it; the extracted
// copy in the pub cache is user-writable and never re-checked. So before the
// analyzer reads it, the snapshot step checks that (1) the workspace lock pins
// the package from pub.dev at the version and archive sha256 below, (2) the
// package config resolves it to that version's directory, and (3) the tree of
// `lib/` files hashes to the value below, computed once from a freshly
// downloaded archive whose sha256 matched (1).

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

/// One published package, pinned by its archive and by the files in it.
final class PackagePin {
  const PackagePin(
    this.name,
    this.version, {
    required this.archiveSha256,
    required this.libSha256,
  });

  final String name;
  final String version;

  /// sha256 of the archive on pub.dev, as in the workspace's pubspec.lock.
  final String archiveSha256;

  /// [libTreeSha256] of the archive's `lib/`, computed after checking the
  /// archive against [archiveSha256].
  final String libSha256;

  Map<String, Object?> toJson() => {
    'version': version,
    'archiveSha256': archiveSha256,
    'libSha256': libSha256,
  };
}

/// Computed on 2026-11-11 from
/// https://pub.dev/api/archives/xterm-4.0.0.tar.gz (77 files).
const xtermPin = PackagePin(
  'xterm',
  '4.0.0',
  archiveSha256:
      '168dfedca77cba33fdb6f52e2cd001e9fde216e398e89335c19b524bb22da3a2',
  libSha256: 'c59d9d0d2146f6a4a10ef33f296fc3968fcf5d0546b3aea443df1451bd16c929',
);

/// Computed on 2026-12-25 from
/// https://pub.dev/api/archives/xterm2-5.6.0.tar.gz (39 files).
const xterm2Pin = PackagePin(
  'xterm2',
  '5.6.0',
  archiveSha256:
      '712b3a75685fee29a7f536f8cff51dc2558c279a804ab4e4ca94a7fa02b1f7d4',
  libSha256: '016eff6dbebeb6511b6aa80ac427bdc069d24e4175f968bd34f203723122e90b',
);

/// xterm2's terminal, which its `core.dart` re-exports. Computed on
/// 2026-12-25 from https://pub.dev/api/archives/xterm2_core-1.1.0.tar.gz (51
/// files).
const xterm2CorePin = PackagePin(
  'xterm2_core',
  '1.1.0',
  archiveSha256:
      '36bb8b0db005ec9e187a5e9f79bb82a8159343579a6b4dea734cabe7c0eeecea',
  libSha256: '22cf0cf6e01f2d4e4b3c8c237b6a1fd16337682984c93c2ba4af08875cb58395',
);

/// A pin did not match: the snapshot must not be taken.
final class PinError implements Exception {
  PinError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Checks the entry of [pin]'s package in a pubspec.lock: hosted on pub.dev
/// at the pinned version and archive sha256. Throws [PinError] otherwise.
void checkLock(String lock, PackagePin pin) {
  final lines = const LineSplitter().convert(lock);
  final start = lines.indexOf('  ${pin.name}:');
  if (start < 0) throw PinError('pubspec.lock has no ${pin.name} entry');
  final stanza = <String, String>{};
  for (final line in lines.skip(start + 1)) {
    if (!line.startsWith('    ')) break;
    final match = RegExp(r'^\s+(\w+): "?([^"]*)"?$').firstMatch(line);
    if (match != null) stanza[match[1]!] = match[2]!;
  }
  void expectField(String key, String value) {
    if (stanza[key] != value) {
      throw PinError(
        'pubspec.lock: ${pin.name} $key is "${stanza[key]}", expected '
        '"$value"',
      );
    }
  }

  expectField('source', 'hosted');
  expectField('url', 'https://pub.dev');
  expectField('version', pin.version);
  expectField('sha256', pin.archiveSha256);
}

/// The directory the package config resolves [pin]'s package to. Throws
/// [PinError] unless it is a `<name>-<version>` directory.
Directory packageRoot(File packageConfig, PackagePin pin) {
  final json = jsonDecode(packageConfig.readAsStringSync());
  final packages = (json as Map<String, Object?>)['packages']! as List<Object?>;
  for (final p in packages.cast<Map<String, Object?>>()) {
    if (p['name'] != pin.name) continue;
    final root = packageConfig.uri.resolve(p['rootUri']! as String);
    final path = root.toFilePath().replaceAll(RegExp(r'[/\\]+$'), '');
    if (!path.endsWith('${pin.name}-${pin.version}')) {
      throw PinError('package config resolves ${pin.name} to $path');
    }
    return Directory(path);
  }
  throw PinError('${packageConfig.path} has no ${pin.name} package (run deps)');
}

/// sha256 over the sorted listing `<sha256 of file>  lib/<path>\n` of every
/// file under [lib] (the same as `find lib -type f | LC_ALL=C sort` hashed
/// with sha256sum). Links are refused rather than followed.
String libTreeSha256(Directory lib) {
  final files = <String, File>{};
  for (final entity in lib.listSync(recursive: true, followLinks: false)) {
    if (entity is Link) throw PinError('unexpected link ${entity.path}');
    if (entity is! File) continue;
    final rel = entity.path
        .substring(lib.path.length)
        .replaceAll(r'\', '/')
        .replaceFirst(RegExp('^/+'), '');
    files['lib/$rel'] = entity;
  }
  if (files.isEmpty) throw PinError('${lib.path} has no files');
  final names = files.keys.toList()..sort(_byteOrder);
  final listing = StringBuffer();
  for (final name in names) {
    listing.write('${sha256.convert(files[name]!.readAsBytesSync())}  $name\n');
  }
  return sha256.convert(utf8.encode(listing.toString())).toString();
}

/// `LC_ALL=C sort` order: by UTF-8 bytes.
int _byteOrder(String a, String b) {
  final x = utf8.encode(a), y = utf8.encode(b);
  for (var i = 0; i < x.length && i < y.length; i++) {
    if (x[i] != y[i]) return x[i] - y[i];
  }
  return x.length - y.length;
}

/// Runs every check of [pin] against the workspace at [root] and returns the
/// package's directory. Throws [PinError] on the first mismatch.
Directory verifyPackage(String root, PackagePin pin) {
  checkLock(File('$root/pubspec.lock').readAsStringSync(), pin);
  final dir = packageRoot(File('$root/.dart_tool/package_config.json'), pin);
  final actual = libTreeSha256(Directory('${dir.path}/lib'));
  if (actual != pin.libSha256) {
    throw PinError(
      '${dir.path}/lib hashes to $actual, expected ${pin.libSha256}: the pub '
      'cache copy of ${pin.name} differs from the published archive. Run '
      '`dart pub cache repair` (or delete that directory and `mise run deps`) '
      'and retry.',
    );
  }
  return dir;
}
