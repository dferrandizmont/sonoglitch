import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../../ambient/light_service.dart';
import '../../camera/still_source.dart';
import '../../export/export_quality.dart';

/// Decodes [bytes] scaled to [width] x [height]; the image is the caller's.
typedef ImportDecoder = Future<ui.Image> Function(
  Uint8List bytes,
  int width,
  int height,
);

/// The chosen photo could not be read or decoded.
class ImportException implements Exception {
  const ImportException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() => 'ImportException: $message';
}

/// The longest side of the preview of the import screen, in pixels.
const int importPreviewSide = 1024;

/// The longest side of the picture the brightness is measured on.
const int importLuminanceSide = 64;

/// JPEG decodes downsampled natively, so very large phone photos (up to about
/// 200 MP) still fit in memory.
const int _maxJpegSourcePixels = 210000000;

/// Other formats (PNG, WebP lossless, GIF…) are decoded at full size before
/// they are scaled down, so their source is kept much smaller.
const int _maxOtherSourcePixels = 50000000;

/// The pixel limit for a source, from its leading bytes.
int maxSourcePixelsFor(Uint8List bytes) {
  final isJpeg =
      bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF;
  return isJpeg ? _maxJpegSourcePixels : _maxOtherSourcePixels;
}

/// The largest size that keeps the aspect ratio, never upscales and stays
/// within [maxSide] and [maxPixels].
///
/// The cap of pixels is the one of every export, so a photo of any size is
/// decoded downsampled and the memory of the import stays bounded.
(int, int) fitWithin(
  int width,
  int height, {
  int? maxSide,
  int maxPixels = ExportPlan.maxPixels,
}) {
  if (width <= 0 || height <= 0) {
    throw ArgumentError('The size of the picture must be positive');
  }
  var scale = 1.0;
  if (maxSide != null) {
    scale = math.min(scale, maxSide / math.max(width, height));
  }
  scale = math.min(scale, math.sqrt(maxPixels / (width * height)));
  var fittedWidth = math.max(1, (width * scale).floor());
  var fittedHeight = math.max(1, (height * scale).floor());
  // Flooring both sides keeps the product under the cap; the loop only
  // guards the rounding of very thin pictures.
  while (fittedWidth * fittedHeight > maxPixels) {
    if (fittedWidth >= fittedHeight && fittedWidth > 1) {
      fittedWidth--;
    } else if (fittedHeight > 1) {
      fittedHeight--;
    } else {
      break;
    }
  }
  return (fittedWidth, fittedHeight);
}

/// Decodes an image file at the requested size, upright.
///
/// The codec applies the EXIF orientation while it decodes, and it decodes
/// scaled (never upscaled), so a huge photo is not held in memory at its full
/// size. The size is clamped to the cap of pixels of the exports.
Future<ui.Image> decodeImportedBytes(
  Uint8List bytes,
  int width,
  int height,
) async {
  final (targetWidth, targetHeight) = fitWithin(width, height);
  final codec = await ui.instantiateImageCodec(
    bytes,
    targetWidth: targetWidth,
    targetHeight: targetHeight,
    allowUpscaling: false,
  );
  try {
    final frame = await codec.getNextFrame();
    return frame.image;
  } finally {
    codec.dispose();
  }
}

/// The mean brightness (0..255, gamma encoded like the luma of the camera
/// frames) of straight RGBA pixels. Transparent pixels count as black.
double meanLumaOfRgba(Uint8List rgba) {
  final pixels = rgba.length ~/ 4;
  if (pixels == 0) return 0;
  var sum = 0.0;
  for (var offset = 0; offset + 3 < rgba.length; offset += 4) {
    final luma =
        0.2126 * rgba[offset] +
        0.7152 * rgba[offset + 1] +
        0.0722 * rgba[offset + 2];
    sum += luma * rgba[offset + 3] / 255;
  }
  return sum / pixels;
}

/// The mean brightness of [image], 0..255, computed from its pixels.
Future<double> meanLuma(ui.Image image) async {
  final data = await image.toByteData(
    format: ui.ImageByteFormat.rawStraightRgba,
  );
  if (data == null) throw const ImportException('The pixels were not readable');
  return meanLumaOfRgba(
    data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
  );
}

Future<double> _sampleLuma(ui.Image preview) async {
  final (width, height) = fitWithin(
    preview.width,
    preview.height,
    maxSide: importLuminanceSide,
  );
  if (width == preview.width && height == preview.height) {
    return meanLuma(preview);
  }
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawImageRect(
    preview,
    ui.Rect.fromLTWH(0, 0, preview.width.toDouble(), preview.height.toDouble()),
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..filterQuality = ui.FilterQuality.medium,
  );
  final picture = recorder.endRecording();
  try {
    final sample = await picture.toImage(width, height);
    try {
      return await meanLuma(sample);
    } finally {
      sample.dispose();
    }
  } finally {
    picture.dispose();
  }
}

/// A photo of the gallery, ready to be given an effect.
///
/// It holds the compressed original in memory for the session, a bounded
/// preview and the brightness the Light control starts at. Nothing is written
/// to disk and the original file is never touched.
class ImportedPhoto {
  /// Wraps a source that is already known; [load] is the usual way in.
  ImportedPhoto({
    required this.source,
    required this.preview,
    required this.initialLight,
  });

  /// The compressed original, decoded on demand at the size of the export.
  final StillSource source;

  /// A copy of at most [importPreviewSide] pixels; owned by this photo.
  final ui.Image preview;

  /// The Light control at the start: the brightness of the photo, 0..1.
  ///
  /// It uses the same curve as the light of the camera frames.
  final double initialLight;

  /// Reads the photo from its file [bytes].
  ///
  /// Throws an [ImportException] when they are not a picture that can be
  /// decoded.
  static Future<ImportedPhoto> load(
    Uint8List bytes, {
    ImportDecoder decode = decodeImportedBytes,
  }) async {
    final StillSource source;
    try {
      // The codec reports the size of the picture upright, so no axes are
      // swapped here.
      source = await EncodedStill.read(
        bytes,
        decode,
        maxSourcePixels: maxSourcePixelsFor(bytes),
        maxDecodePixels: ExportPlan.maxPixels,
      );
    } catch (error) {
      throw ImportException('The file is not a picture', error);
    }
    ui.Image? preview;
    try {
      final (previewWidth, previewHeight) = fitWithin(
        source.width,
        source.height,
        maxSide: importPreviewSide,
      );
      preview = await source.decode(previewWidth, previewHeight);
      final light = LightService.mapLuma(await _sampleLuma(preview));
      final photo = ImportedPhoto(
        source: source,
        preview: preview,
        initialLight: light,
      );
      preview = null;
      return photo;
    } catch (error) {
      if (error is ImportException) rethrow;
      throw ImportException('The picture could not be decoded', error);
    } finally {
      preview?.dispose();
    }
  }

  /// Releases the preview.
  void dispose() => preview.dispose();
}
