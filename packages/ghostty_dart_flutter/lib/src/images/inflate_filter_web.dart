/// Stands in for `dart:io`'s inflater on the web, where libghostty-vt has no
/// Kitty graphics and so never asks for an image to be decoded.
library;

/// The part of `RawZLibFilter` the PNG decoder uses.
abstract interface class InflateFilter {
  /// Adds compressed data.
  void process(List<int> data, int start, int end);

  /// The next inflated bytes, or `null` when there are none yet.
  List<int>? processed({bool flush = true, bool end = false});
}

/// Always throws, which makes the decoder reject the image.
InflateFilter createInflateFilter() =>
    throw UnsupportedError('No zlib inflater on the web');
