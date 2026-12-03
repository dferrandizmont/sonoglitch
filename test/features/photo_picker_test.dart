import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:sonoglitch/debug/debug_log.dart';
import 'package:sonoglitch/features/import/imported_photo.dart';
import 'package:sonoglitch/features/import/photo_importer.dart';
import 'package:sonoglitch/features/import/photo_picker.dart';

class _AndroidPicker extends ImagePickerAndroid {
  XFile? picked;
  LostDataResponse? lost;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async => picked;

  @override
  Future<LostDataResponse> getLostData() async {
    final response = lost;
    lost = null;
    return response ?? LostDataResponse.empty();
  }
}

class _PickerFile extends XFile {
  _PickerFile(super.path, {this.reportedLength, this.failRead = false});

  final int? reportedLength;
  final bool failRead;
  int reads = 0;

  @override
  Future<int> length() async => reportedLength ?? await super.length();

  @override
  Future<Uint8List> readAsBytes() async {
    reads++;
    if (failRead) throw FileSystemException('Read failed', path);
    return super.readAsBytes();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory sandbox;
  late Directory cache;
  late Directory systemCopyDirectory;
  late _AndroidPicker platform;
  late GalleryPhotoPicker picker;

  setUp(() async {
    sandbox = await Directory.systemTemp.createTemp('sonoglitch_picker_');
    addTearDown(() => sandbox.delete(recursive: true));
    cache = await Directory('${sandbox.path}/cache').create();
    systemCopyDirectory = await Directory('${sandbox.path}/tmp').create();

    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => cache.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final previous = ImagePickerPlatform.instance;
    platform = _AndroidPicker();
    ImagePickerPlatform.instance = platform;
    addTearDown(() => ImagePickerPlatform.instance = previous);
    picker = GalleryPhotoPicker();
  });

  test('a successful read deletes the copy in the system temp root', () async {
    final file = File('${systemCopyDirectory.path}/photo.jpg');
    await file.writeAsBytes([1, 2, 3]);
    platform.picked = XFile(file.path);

    expect(await picker.pick(), [1, 2, 3]);
    expect(await file.exists(), isFalse);
    expect(await systemCopyDirectory.exists(), isTrue);
  });

  test('a failed read deletes the temp copy and keeps its filename out of diagnostics', () async {
    const filename = 'recognizable-family-photo.jpg';
    final file = File('${systemCopyDirectory.path}/$filename');
    await file.writeAsBytes([1]);
    platform.picked = _PickerFile(file.path, failRead: true);
    final log = DebugLog(directory: sandbox);
    await log.init();

    await expectLater(
      PhotoImporter(picker: picker, log: log).pick(),
      throwsA(isA<ImportException>()),
    );
    await log.flush();
    expect(await file.exists(), isFalse);
    expect(log.recentLines.single, endsWith('the picker failed'));
    expect(await log.readCurrentFile(), isNot(contains(filename)));
  });

  test('Android recovery reads the pending file and removes its empty cache folder', () async {
    final folder = await Directory(
      '${cache.path}/fa71dab2-6432-4c54-9ae3-b780900b7869',
    ).create();
    final file = File('${folder.path}/pending.jpg');
    await file.writeAsBytes([1, 2, 3]);
    final copy = XFile(file.path);
    platform.lost = LostDataResponse(
      file: copy,
      files: [copy],
      type: RetrieveType.image,
    );

    expect(await picker.recover(), [1, 2, 3]);
    expect(await picker.recover(), isNull);
    expect(await file.exists(), isFalse);
    expect(await folder.exists(), isFalse);
    expect(await cache.exists(), isTrue);
  });

  test(
    'cleanup leaves a picker folder that still contains another file',
    () async {
      final folder = await Directory(
        '${cache.path}/fa71dab2-6432-4c54-9ae3-b780900b7869',
      ).create();
      final file = File('${folder.path}/picked.jpg');
      final other = File('${folder.path}/other.jpg');
      await file.writeAsBytes([1]);
      await other.writeAsBytes([2]);
      platform.picked = XFile(file.path);

      expect(await picker.pick(), [1]);
      expect(await file.exists(), isFalse);
      expect(await other.readAsBytes(), [2]);
    },
  );

  test(
    'a file over 100 MB is rejected before reading and its copy is deleted',
    () async {
      final file = File('${systemCopyDirectory.path}/oversized.jpg');
      await file.writeAsBytes([1]);
      final copy = _PickerFile(file.path, reportedLength: 100000001);
      platform.picked = copy;

      await expectLater(picker.pick(), throwsA(isA<ImportException>()));
      expect(copy.reads, 0);
      expect(await file.exists(), isFalse);
    },
  );
}
