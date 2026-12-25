/// The zlib inflater of the PNG decoder: `dart:io`'s.
library;

import 'dart:io';

/// An incremental zlib inflater.
typedef InflateFilter = RawZLibFilter;

/// Creates an [InflateFilter].
InflateFilter createInflateFilter() => RawZLibFilter.inflateFilter();
