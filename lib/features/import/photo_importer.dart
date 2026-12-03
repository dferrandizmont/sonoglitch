import 'dart:typed_data';

import '../../debug/debug_log.dart';
import 'imported_photo.dart';
import 'photo_picker.dart';

/// The way from the button to a photo that is ready to get the effect: ask the
/// picker, read the chosen file and measure it.
///
/// It does not depend on the camera, so any screen can start an import.
class PhotoImporter {
  PhotoImporter({
    required this.picker,
    required this.log,
    this.decode = decodeImportedBytes,
  });

  final PhotoPicker picker;
  final DebugLog log;
  final ImportDecoder decode;

  /// Opens the picker and returns the photo, or null when the person
  /// cancelled. Throws an [ImportException] when the picker fails or the
  /// chosen file is not a picture that can be decoded.
  ///
  /// The caller owns the photo and has to dispose it.
  Future<ImportedPhoto?> pick() => _open(picker.pick);

  /// Opens a pending Android selection through the same import flow.
  Future<ImportedPhoto?> recover() => _open(picker.recover);

  Future<ImportedPhoto?> _open(Future<Uint8List?> Function() read) async {
    final Uint8List? bytes;
    try {
      bytes = await read();
    } on ImportException {
      log.warning('import', 'the photo could not be read');
      rethrow;
    } catch (_) {
      log.error('import', 'the picker failed');
      throw const ImportException('The picker failed');
    }
    if (bytes == null) return null;
    try {
      return await ImportedPhoto.load(bytes, decode: decode);
    } on ImportException {
      log.warning('import', 'the photo could not be decoded');
      rethrow;
    }
  }
}
