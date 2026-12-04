import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Three native FFT band energies in dBFS. Audio samples never enter Dart.
typedef SpectrumBands = ({double bass, double mid, double treble});

/// One raw reading of the native spectrum, with its monotonic timestamp.
///
/// The timestamp is the monotonic clock of the pipeline, so the readings can
/// be ordered and aged without a wall clock.
typedef RawSpectrumReading = ({SpectrumBands bands, int timeMicros});

abstract interface class SpectrumSource {
  Stream<SpectrumBands> get bands;
}

class EventChannelSpectrumSource implements SpectrumSource {
  const EventChannelSpectrumSource();

  static const channel = EventChannel('sonoglitch/spectrum');

  // Both projections share one native listen. A canceled or closed session
  // gets a fresh EventChannel stream on the next listen, even if a service
  // holds on to its projection across viewfinder stops.
  static Stream<_MicrophoneReading>? _session;
  static final _readings = Stream<_MicrophoneReading>.multi((listener) {
    final subscription = (_session ??= _openSession()).listen(
      listener.add,
      onError: listener.addError,
      onDone: listener.close,
    );
    listener.onCancel = subscription.cancel;
  }, isBroadcast: true);

  @override
  Stream<SpectrumBands> get bands => _readings.map((reading) => reading.bands);

  Stream<double> get decibels => _readings.map((reading) => reading.decibels);

  static Stream<_MicrophoneReading> _openSession() {
    late final StreamSubscription<_MicrophoneReading> native;
    late final StreamController<_MicrophoneReading> controller;
    controller = StreamController.broadcast(
      onListen: () {
        native = channel
            .receiveBroadcastStream()
            .map(_parseReading)
            .listen(
              controller.add,
              onError: controller.addError,
              onDone: () {
                _session = null;
                unawaited(controller.close());
              },
            );
      },
      onCancel: () {
        if (controller.isClosed) return;
        _session = null;
        unawaited(native.cancel());
      },
    );
    return controller.stream;
  }

  static _MicrophoneReading _parseReading(Object? event) {
    // log10(0) is the loudness of a silent PCM interval.
    if (event case [num bass, num mid, num treble, num decibels]
        when bass.isFinite &&
            mid.isFinite &&
            treble.isFinite &&
            (decibels.isFinite || decibels == double.negativeInfinity)) {
      return (
        bands: (
          bass: bass.toDouble(),
          mid: mid.toDouble(),
          treble: treble.toDouble(),
        ),
        decibels: decibels.toDouble(),
      );
    }
    throw const FormatException('Expected three band energies and loudness');
  }
}

typedef _MicrophoneReading = ({SpectrumBands bands, double decibels});

class NoopSpectrumSource implements SpectrumSource {
  const NoopSpectrumSource();

  @override
  Stream<SpectrumBands> get bands => const Stream.empty();
}

SpectrumSource platformSpectrumSource() =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android
    ? const EventChannelSpectrumSource()
    : const NoopSpectrumSource();
