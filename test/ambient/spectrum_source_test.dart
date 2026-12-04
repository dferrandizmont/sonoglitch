import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonoglitch/ambient/noise_service.dart';
import 'package:sonoglitch/ambient/spectrum_source.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('sonoglitch/spectrum');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <String>[];
  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  Future<void> event(Object value) async {
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeSuccessEnvelope(value),
      (_) {},
    );
    await Future<void>.delayed(Duration.zero);
  }

  test(
    'channel carries three band scalars and loudness on one native listen',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final noise = NoiseService();
      noise.start();
      final readings = <SpectrumBands>[];
      final subscription = const EventChannelSpectrumSource().bands.listen(
        readings.add,
      );
      await Future<void>.delayed(Duration.zero);
      expect(calls, ['listen']);
      await event(Float64List.fromList([-10, -30.5, -60, 63.5]));
      expect(readings, [(bass: -10, mid: -30.5, treble: -60)]);
      expect(noise.rawDb, 63.5);

      await subscription.cancel();
      expect(calls, ['listen']);
      await event([-120, -120, -120, double.negativeInfinity]);
      expect(noise.rawDb, 0);
      noise.stop();
      await Future<void>.delayed(Duration.zero);
      expect(calls, ['listen', 'cancel']);

      noise.start();
      await Future<void>.delayed(Duration.zero);
      await event([-20, -40, -60, 72]);
      expect(noise.rawDb, 72);
      noise.stop();
      await Future<void>.delayed(Duration.zero);
      expect(calls, ['listen', 'cancel', 'listen', 'cancel']);
    },
  );

  test('both projections reject malformed readings', () async {
    const source = EventChannelSpectrumSource();
    final bandErrors = <Object>[];
    final loudnessErrors = <Object>[];
    final bands = source.bands.listen(
      (_) => fail('Malformed input must not produce bands'),
      onError: bandErrors.add,
    );
    final loudness = source.decibels.listen(
      (_) => fail('Malformed input must not produce loudness'),
      onError: loudnessErrors.add,
    );
    final invalid = [
      [1, 2, 3],
      [1, 2, double.nan, 60],
      [1, 2, double.negativeInfinity, 60],
      [1, 2, 3, double.nan],
      [1, 2, 3, double.infinity],
      'audio',
    ];
    for (final value in invalid) {
      await event(value);
    }
    expect(bandErrors, hasLength(invalid.length));
    expect(bandErrors, everyElement(isFormatException));
    expect(loudnessErrors, bandErrors);
    await bands.cancel();
    await loudness.cancel();
  });

  test(
    'NoiseService restarts after the microphone becomes unavailable',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final noise = NoiseService();
      addTearDown(noise.stop);
      noise.start();
      await event([-10, -20, -30, 65]);
      expect(noise.isListening, isTrue);
      expect(noise.rawDb, 65);

      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeErrorEnvelope(code: 'unavailable'),
        (_) {},
      );
      await Future<void>.delayed(Duration.zero);
      expect(noise.rawDb, isNull);
      expect(noise.isListening, isTrue);

      await messenger.handlePlatformMessage(channel.name, null, (_) {});
      await Future<void>.delayed(Duration.zero);
      expect(noise.isListening, isFalse);
      expect(calls, ['listen', 'cancel']);

      noise.start();
      await event([-15, -25, -35, 72]);
      expect(noise.isListening, isTrue);
      expect(noise.rawDb, 72);
      expect(calls, ['listen', 'cancel', 'listen']);
    },
  );

  test(
    'native microphone termination closes both projections and permits restart',
    () async {
      const source = EventChannelSpectrumSource();
      final bands = source.bands;
      final decibels = source.decibels;
      final bandErrors = <Object>[];
      final loudnessErrors = <Object>[];
      final bandsDone = Completer<void>();
      final loudnessDone = Completer<void>();
      bands.listen(
        (_) => fail('Unavailable input must not produce a band'),
        onError: bandErrors.add,
        onDone: bandsDone.complete,
      );
      decibels.listen(
        (_) => fail('Unavailable input must not produce loudness'),
        onError: loudnessErrors.add,
        onDone: loudnessDone.complete,
      );
      await Future<void>.delayed(Duration.zero);
      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeErrorEnvelope(code: 'unavailable'),
        (_) {},
      );
      await messenger.handlePlatformMessage(channel.name, null, (_) {});
      await Future.wait([bandsDone.future, loudnessDone.future]);
      expect((bandErrors.single as PlatformException).code, 'unavailable');
      expect(loudnessErrors, bandErrors);
      expect(calls, ['listen', 'cancel']);

      final nextBands = bands.first;
      final nextDb = decibels.first;
      await event([-10, -20, -30, 60]);
      expect(await nextBands, (bass: -10, mid: -20, treble: -30));
      expect(await nextDb, 60);
      expect(calls, ['listen', 'cancel', 'listen', 'cancel']);
    },
  );

  test('no-op source opens no native input', () async {
    expect(await const NoopSpectrumSource().bands.toList(), isEmpty);
    expect(calls, isEmpty);
  });
}
