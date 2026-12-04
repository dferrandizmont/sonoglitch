import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../export/temporary_files.dart';

/// Originals owned by one burst until its result route closes.
class BurstCache {
  BurstCache({this.directory = getTemporaryDirectory});

  final Future<Directory> Function() directory;
  static int _sequence = 0;
  final _files = <File>{};
  bool _closed = false;

  Future<File> keep(String path) async {
    final cache = await directory();
    if (_closed) throw StateError('The burst cache is closed');
    final original = File(path);
    final target =
        '${cache.path}/$burstFilePrefix'
        '${DateTime.now().microsecondsSinceEpoch}_${_sequence++}.jpg';
    File file;
    try {
      file = await original.rename(target);
    } on FileSystemException {
      // Some platforms write camera files on a different volume.
      try {
        file = await original.copy(target);
      } catch (_) {
        await _delete(File(target));
        rethrow;
      }
    }
    if (_closed) {
      await _delete(file);
      throw StateError('The burst cache is closed');
    }
    _files.add(file);
    return file;
  }

  Future<void> discard(File file) async {
    if (_files.remove(file)) await _delete(file);
  }

  Future<void> dispose() async {
    _closed = true;
    final files = _files.toList();
    _files.clear();
    await Future.wait(files.map(_delete));
  }

  static Future<void> _delete(File file) async {
    try {
      await file.delete();
    } on FileSystemException {
      // The next launch can retry if the file is still present.
    }
  }
}
