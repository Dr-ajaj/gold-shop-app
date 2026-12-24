/// Makes a piece's photo small before it is saved and uploaded: longest side
/// [photoMaxSide], WebP at [photoQuality], the same on every platform.
///
/// * Android and Windows: decoded by Flutter, encoded by `webp_lossy` off the
///   main thread.
/// * Browsers: the browser's own encoder; Safari (iPhone) has none, so
///   `webp_lossy` does it there.
///
/// Only pixels are written: place, time and phone model stored inside the
/// original file are not kept.
library;

export 'photo_shrink_io.dart' if (dart.library.js_interop) 'photo_shrink_web.dart';
