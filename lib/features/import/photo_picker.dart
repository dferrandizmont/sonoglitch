import 'dart:io';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
// `path` is already bundled by Flutter and the picker.
// ignore: depend_on_referenced_packages
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'imported_photo.dart';

const int _maxEncodedBytes = 100000000;

/// Asks the person for one photo of the gallery.
///
/// It is an interface so the import flow can be checked without a platform
/// picker. The photo is read into memory and nothing about the original file
/// is kept: the app never writes to it and never keeps its path.
abstract class PhotoPicker {
  /// The bytes of the chosen photo, or null when the person cancelled.
  ///
  /// Throws when the picker itself fails.
  Future<Uint8List?> pick();

  /// Recovers a gallery selection after Android recreated the app.
  Future<Uint8List?> recover();
}

/// The system picker: the Photo Picker of Android and PHPicker of iOS.
///
/// Both hand the app only the photo that was chosen, so neither needs a
/// storage or photo-library permission, and nothing is requested at runtime.
class GalleryPhotoPicker implements PhotoPicker {
  GalleryPhotoPicker({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;
  static final _pickerDirectory = RegExp(
    r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$',
  );

  @override
  Future<Uint8List?> pick() async {
    _useAndroidPhotoPicker();
    final file = await _picker.pickImage(
      source: ImageSource.gallery,
      // No access to the photo library for the location and the date.
      requestFullMetadata: false,
    );
    if (file == null) return null;
    return _readCopy(file);
  }

  @override
  Future<Uint8List?> recover() async {
    if (ImagePickerPlatform.instance is! ImagePickerAndroid) return null;
    final response = await _picker.retrieveLostData();
    final file = response.file;
    final files = response.files ?? [?file];
    final selected = response.type == RetrieveType.image && files.isNotEmpty
        ? files.last
        : null;
    try {
      final error = response.exception;
      if (error != null) throw error;
      if (selected == null) return null;
      return await _readCopy(selected);
    } finally {
      for (final copy in files) {
        if (copy.path != selected?.path || response.exception != null) {
          await _discardCopy(copy.path);
        }
      }
    }
  }

  Future<Uint8List> _readCopy(XFile file) async {
    try {
      if (await file.length() > _maxEncodedBytes) {
        throw const ImportException('The file exceeds the size limit');
      }
      return await file.readAsBytes();
    } finally {
      await _discardCopy(file.path);
    }
  }

  /// Android 16 and later always use the Photo Picker; this switches it on
  /// for the older versions too, instead of the documents browser.
  void _useAndroidPhotoPicker() {
    final platform = ImagePickerPlatform.instance;
    if (platform is ImagePickerAndroid) {
      platform.useAndroidPhotoPicker = true;
    }
  }

  /// Android stores copies in the app cache and iOS uses its temporary folder.
  /// A copy is eligible for deletion only inside one of those directories.
  Future<void> _discardCopy(String path) async {
    try {
      if (await FileSystemEntity.type(path, followLinks: false) !=
          FileSystemEntityType.file) {
        return;
      }
      final canonicalPath = await File(path).resolveSymbolicLinks();
      final roots = <String>[];
      for (final directory in [
        getTemporaryDirectory,
        () async => Directory.systemTemp,
      ]) {
        try {
          roots.add(await (await directory()).resolveSymbolicLinks());
        } catch (_) {
          // A missing root does not prevent checking the other one.
        }
      }
      if (!roots.any((root) => p.isWithin(root, canonicalPath))) return;

      final copy = File(canonicalPath);
      await copy.delete();
      final parent = copy.parent;
      if (_pickerDirectory.hasMatch(p.basename(parent.path)) &&
          roots.any((root) => p.equals(root, parent.parent.path))) {
        // A non-recursive removal succeeds only when the picker folder is empty.
        await parent.delete();
      }
    } catch (_) {
      // Best effort: the OS may reclaim temporary files we could not remove.
    }
  }
}
