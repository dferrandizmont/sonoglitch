import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:sonoglitch/features/import/photo_picker.dart';

/// A picker that gives what the test tells it to, and counts the calls.
class FakePhotoPicker implements PhotoPicker {
  FakePhotoPicker({this.bytes, this.error, this.recoveredBytes});

  /// What the person "chose"; null means they cancelled.
  Uint8List? bytes;

  /// When set, the picker fails with it.
  Object? error;

  int calls = 0;
  final Uint8List? recoveredBytes;
  int recoveryCalls = 0;

  /// When set, the picker waits for it, like a person who is still choosing.
  Completer<void>? gate;

  @override
  Future<Uint8List?> pick() async {
    calls++;
    await gate?.future;
    final failure = error;
    if (failure != null) throw failure;
    return bytes;
  }

  @override
  Future<Uint8List?> recover() async {
    recoveryCalls++;
    return recoveredBytes;
  }
}

/// A PNG of one flat colour, the way a gallery would hand one over.
Future<Uint8List> solidPng(
  int width,
  int height,
  ui.Color color, {
  ui.Color? rightHalf,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = color,
  );
  if (rightHalf != null) {
    canvas.drawRect(
      ui.Rect.fromLTWH(width / 2, 0, width / 2, height.toDouble()),
      ui.Paint()..color = rightHalf,
    );
  }
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(width, height);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}
