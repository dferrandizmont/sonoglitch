import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonoglitch/ambient/ambient_config.dart';
import 'package:sonoglitch/ambient/ambient_controller.dart';
import 'package:sonoglitch/ambient/light_service.dart';
import 'package:sonoglitch/ambient/motion_service.dart';
import 'package:sonoglitch/ambient/noise_service.dart';
import 'package:sonoglitch/ambient/sensor_response.dart';
import 'package:sonoglitch/ambient/signal_intensity.dart';
import 'package:sonoglitch/ambient/smoothed_value.dart';
import 'package:sonoglitch/ambient/spectrum_service.dart';
import 'package:sonoglitch/ambient/spectrum_source.dart';
import 'package:sonoglitch/features/viewfinder/moment_detector.dart';

import '../support/fakes.dart';

/// A clock the test moves by hand.
class _Clock {
  int micros = 0;
  int call() => micros;
  void advance(Duration duration) => micros += duration.inMicroseconds;
}

const _step = Duration(milliseconds: 20);

NoiseService _noise(_Clock clock) => NoiseService(
  decibelStream: const Stream<double>.empty(),
  clock: clock.call,
);

MotionService _motion(_Clock clock) => MotionService(
  samples: const Stream<AccelSample>.empty(),
  gyroSamples: const Stream<AccelSample>.empty(),
  gravitySamples: const Stream<AccelSample>.empty(),
  clock: clock.call,
);

/// The level of a noise service after a quiet second and a loud one.
({double level, double? burst}) _noiseAfterJump(SensorResponse? response) {
  final clock = _Clock();
  final noise = _noise(clock);
  if (response != null) noise.setResponse(response);
  for (var i = 0; i < 50; i++) {
    noise.addReading(40);
    clock.advance(_step);
  }
  // Two readings of a clap: short enough for the smoothing to matter.
  for (var i = 0; i < 3; i++) {
    noise.addReading(85);
    clock.advance(_step);
  }
  return (level: noise.level, burst: noise.burst);
}

void main() {
  group('SensorResponse', () {
    test('maps the three options to 0.5x, 1x and 2x', () {
      expect(SensorResponse.fast.timeScale, 0.5);
      expect(SensorResponse.normal.timeScale, 1);
      expect(SensorResponse.slow.timeScale, 2);
    });

    test('falls back to normal for an unknown name', () {
      expect(SensorResponse.fromName(null), SensorResponse.normal);
      expect(SensorResponse.fromName('turbo'), SensorResponse.normal);
      for (final value in SensorResponse.values) {
        expect(SensorResponse.fromName(value.name), value);
      }
    });
  });

  group('SmoothedValue time scale', () {
    double run(SmoothedValue value, int frameMillis, int totalMillis) {
      for (var t = 0; t < totalMillis; t += frameMillis) {
        value.update(1, Duration(milliseconds: frameMillis));
      }
      return value.value;
    }

    test('1x is bit for bit the recurrence of the release branch', () {
      const attack = Duration(milliseconds: 150);
      const release = Duration(milliseconds: 400);
      final scaled = SmoothedValue(attack: attack, release: release)
        ..timeScale = SensorResponse.normal.timeScale;
      // The expected values come from the recurrence as it was before the
      // time scale existed, written out here and not taken from the class.
      var expected = 0.0;
      final targets = [1.0, 0.2, 0.9, 0.0, 0.5, 1.0, 0.3];
      var rising = 0;
      var falling = 0;
      for (var i = 0; i < 200; i++) {
        final target = targets[i % targets.length];
        final micros = 7000 + (i * 977) % 30000;
        final tau = target >= expected ? attack : release;
        target >= expected ? rising++ : falling++;
        expected +=
            (target - expected) * (1 - math.exp(-micros / tau.inMicroseconds));
        expect(
          scaled.update(target, Duration(microseconds: micros)),
          expected,
          reason: 'sample $i',
        );
      }
      expect(rising, greaterThan(20));
      expect(falling, greaterThan(20));
    });

    test('fast and slow scale the time constant of both directions', () {
      const attack = Duration(milliseconds: 100);
      const release = Duration(milliseconds: 400);
      for (final response in SensorResponse.values) {
        final scaled = SmoothedValue(attack: attack, release: release)
          ..timeScale = response.timeScale;
        final reference = SmoothedValue(
          attack: Duration(
            microseconds: (attack.inMicroseconds * response.timeScale).round(),
          ),
          release: Duration(
            microseconds: (release.inMicroseconds * response.timeScale).round(),
          ),
        );
        for (final target in [1.0, 0.0, 1.0, 0.25]) {
          expect(
            scaled.update(target, const Duration(milliseconds: 50)),
            closeTo(
              reference.update(target, const Duration(milliseconds: 50)),
              1e-12,
            ),
            reason: '${response.name} towards $target',
          );
        }
      }
    });

    test('a slower response takes twice as long to cover the same part', () {
      final normal = SmoothedValue(attack: const Duration(milliseconds: 100));
      final slow = SmoothedValue(attack: const Duration(milliseconds: 100))
        ..timeScale = 2;
      final fast = SmoothedValue(attack: const Duration(milliseconds: 100))
        ..timeScale = 0.5;
      // One time constant of the normal smoother: 1 - 1/e.
      final target = 1 - math.exp(-1);
      expect(run(normal, 10, 100), closeTo(target, 1e-9));
      expect(run(slow, 10, 200), closeTo(target, 1e-9));
      expect(run(fast, 10, 50), closeTo(target, 1e-9));
    });

    test('does not depend on the frame rate', () {
      for (final response in SensorResponse.values) {
        double at(int frameMillis) => run(
          SmoothedValue(attack: const Duration(milliseconds: 150))
            ..timeScale = response.timeScale,
          frameMillis,
          600,
        );
        expect(at(10), closeTo(at(30), 1e-9), reason: response.name);
        expect(at(10), closeTo(at(60), 1e-9), reason: response.name);
      }
    });

    test('rejects a scale that is not positive or not finite', () {
      final value = SmoothedValue();
      expect(() => value.timeScale = 0, throwsArgumentError);
      expect(() => value.timeScale = -1, throwsArgumentError);
      expect(() => value.timeScale = double.nan, throwsArgumentError);
      expect(() => value.timeScale = double.infinity, throwsArgumentError);
    });
  });

  group('NoiseService', () {
    test('normal is identical to a service that was never touched', () {
      final untouched = _noiseAfterJump(null);
      final normal = _noiseAfterJump(SensorResponse.normal);
      expect(normal.level, untouched.level);
      expect(normal.burst, untouched.burst);
    });

    test('fast rises further than normal and slow less in the same time', () {
      final fast = _noiseAfterJump(SensorResponse.fast).level;
      final normal = _noiseAfterJump(SensorResponse.normal).level;
      final slow = _noiseAfterJump(SensorResponse.slow).level;
      expect(fast, greaterThan(normal));
      expect(normal, greaterThan(slow));
    });

    test('never touches the burst that the moment mode reads', () {
      final normal = _noiseAfterJump(SensorResponse.normal).burst;
      expect(_noiseAfterJump(SensorResponse.fast).burst, normal);
      expect(_noiseAfterJump(SensorResponse.slow).burst, normal);
    });

    test('settles at the same level whatever the response', () {
      double settled(SensorResponse response) {
        final clock = _Clock();
        final noise = _noise(clock)..setResponse(response);
        for (var i = 0; i < 1500; i++) {
          noise.addReading(75);
          clock.advance(_step);
        }
        return noise.level;
      }

      final normal = settled(SensorResponse.normal);
      expect(settled(SensorResponse.fast), closeTo(normal, 1e-6));
      expect(settled(SensorResponse.slow), closeTo(normal, 1e-6));
    });
  });

  group('LightService', () {
    double lightAfter(SensorResponse response) {
      final clock = _Clock();
      final light = LightService(
        ambientLight: FakeAmbientLightSource(),
        clock: clock.call,
      )..setResponse(response);
      light.addLuma(0);
      clock.advance(_step);
      for (var i = 0; i < 5; i++) {
        light.addLuma(255);
        clock.advance(_step);
      }
      return light.level;
    }

    test('follows the response, not the strength', () {
      expect(
        lightAfter(SensorResponse.fast),
        greaterThan(lightAfter(SensorResponse.normal)),
      );
      expect(
        lightAfter(SensorResponse.normal),
        greaterThan(lightAfter(SensorResponse.slow)),
      );
    });
  });

  group('MotionService', () {
    ({double level, double scene, double gyro}) afterShake(
      SensorResponse? response,
    ) {
      final clock = _Clock();
      final motion = _motion(clock);
      if (response != null) motion.setResponse(response);
      for (var i = 0; i < 5; i++) {
        motion.addSample(const AccelSample(8, 0, 0));
        motion.addGyroSample(const AccelSample(0, 1.5, 0));
        clock.advance(_step);
      }
      return (
        level: motion.level,
        scene: motion.sceneLevel,
        gyro: motion.gyroLevel,
      );
    }

    test('normal is identical to a service that was never touched', () {
      final untouched = afterShake(null);
      final normal = afterShake(SensorResponse.normal);
      expect(normal.level, untouched.level);
      expect(normal.gyro, untouched.gyro);
      expect(normal.scene, untouched.scene);
    });

    test('fast reaches further and slow less than normal', () {
      final fast = afterShake(SensorResponse.fast);
      final normal = afterShake(SensorResponse.normal);
      final slow = afterShake(SensorResponse.slow);
      expect(fast.gyro, greaterThan(normal.gyro));
      expect(normal.gyro, greaterThan(slow.gyro));
      expect(fast.level, greaterThanOrEqualTo(normal.level));
      expect(normal.level, greaterThan(slow.level));
    });

    test('the scene movement of the moment mode keeps its own time', () {
      List<double> frame(int shift) => [
        for (var y = 0; y < 24; y++)
          for (var x = 0; x < 32; x++)
            128 +
                100 *
                    math.sin((x - shift) * 1.3) *
                    math.cos(y * 0.9 + (x - shift) * 0.2),
      ];
      ({double scene, double level}) run(SensorResponse response) {
        final clock = _Clock();
        final motion = _motion(clock)..setResponse(response);
        for (var i = 0; i < 6; i++) {
          motion.addSceneFrame(Uint8List(0), 32, 24, lumaGrid: frame(i));
          clock.advance(const Duration(milliseconds: 33));
        }
        return (scene: motion.sceneLevel, level: motion.level);
      }

      final fast = run(SensorResponse.fast);
      final normal = run(SensorResponse.normal);
      final slow = run(SensorResponse.slow);
      expect(normal.scene, greaterThan(0));
      expect(fast.scene, normal.scene);
      expect(slow.scene, normal.scene);
      // Only the level that drives the effect follows the response.
      expect(fast.level, greaterThan(normal.level));
      expect(normal.level, greaterThan(slow.level));
    });
  });

  group('AmbientController', () {
    test('passes the response to every live signal and not to the rest', () {
      final clock = _Clock();
      final noise = _noise(clock);
      final motion = _motion(clock);
      final light = LightService(ambientLight: FakeAmbientLightSource());
      final spectrum = SpectrumService(source: const NoopSpectrumSource());
      final ambient = AmbientController(
        noise: noise,
        motion: motion,
        light: light,
        spectrum: spectrum,
      );
      addTearDown(ambient.dispose);
      expect(ambient.sensorResponse, SensorResponse.normal);

      ambient.setSensorResponse(SensorResponse.slow);
      expect(ambient.sensorResponse, SensorResponse.slow);
      expect(noise.smoother.timeScale, 2);
      expect(light.smoother.timeScale, 2);
      expect(motion.magnitude.timeScale, 2);
      expect(motion.directionX.timeScale, 2);
      expect(motion.directionY.timeScale, 2);

      ambient.setSensorResponse(SensorResponse.fast);
      expect(noise.smoother.timeScale, 0.5);
      expect(light.smoother.timeScale, 0.5);

      ambient.setSensorResponse(SensorResponse.normal);
      expect(noise.smoother.timeScale, 1);
      expect(motion.magnitude.timeScale, 1);
    });

    test('the response does not change the strength of the effect', () {
      for (final response in SensorResponse.values) {
        final clock = _Clock();
        final noise = _noise(clock);
        final ambient = AmbientController(
          noise: noise,
          motion: _motion(clock),
          light: LightService(ambientLight: FakeAmbientLightSource()),
          spectrum: SpectrumService(source: const NoopSpectrumSource()),
        );
        addTearDown(ambient.dispose);
        ambient.setSensorResponse(response);
        for (var i = 0; i < 1500; i++) {
          noise.addReading(75);
          clock.advance(_step);
        }
        ambient.tick();
        expect(
          ambient.value.noise,
          closeTo(ambient.intensity.apply(noise.level), 1e-12),
        );
        expect(ambient.value.noise, greaterThan(0.9), reason: response.name);
      }
    });
  });

  group('SpectrumService', () {
    double bassAfter(SensorResponse response) {
      var micros = 0;
      final spectrum = SpectrumService(
        source: const NoopSpectrumSource(),
        clock: () => micros,
        warmup: Duration.zero,
      )..setResponse(response);
      for (var i = 0; i < 30; i++) {
        micros += 50000;
        spectrum.addReading((bass: -80.0, mid: -80.0, treble: -80.0));
      }
      for (var i = 0; i < 2; i++) {
        micros += 50000;
        spectrum.addReading((bass: -10.0, mid: -80.0, treble: -80.0));
      }
      return spectrum.bass;
    }

    test('fast rises faster than normal and slow slower', () {
      expect(
        bassAfter(SensorResponse.fast),
        greaterThan(bassAfter(SensorResponse.normal)),
      );
      expect(
        bassAfter(SensorResponse.normal),
        greaterThan(bassAfter(SensorResponse.slow)),
      );
    });
  });

  group('Auto shot', () {
    /// The sample at which the moment mode fires, or null, and the first
    /// sample at which the noise the effect uses reaches the threshold.
    ({int? shot, int? noiseCrossing}) replay(SensorResponse response) {
      final clock = _Clock();
      final noise = _noise(clock);
      final ambient = AmbientController(
        noise: noise,
        motion: _motion(clock),
        light: LightService(ambientLight: FakeAmbientLightSource()),
        spectrum: SpectrumService(source: const NoopSpectrumSource()),
        clock: clock.call,
      )..setSensorResponse(response);
      addTearDown(ambient.dispose);
      final detector = MomentDetector(clock: clock.call)..arm();
      int? shot;
      int? noiseCrossing;
      // Two quiet seconds, then a sound that is loud but not a clap: the
      // level is what crosses the threshold, not the burst.
      for (var i = 0; i < 200; i++) {
        noise.addReading(i < 100 ? 62 : 72);
        clock.advance(_step);
        ambient.tick();
        final state = ambient.value;
        if (noiseCrossing == null && state.noise >= 0.85) noiseCrossing = i;
        if (detector.add(state) && shot == null) shot = i;
      }
      return (shot: shot, noiseCrossing: noiseCrossing);
    }

    test(
      'fires for the same sound at the same moment whatever the response',
      () {
        final fast = replay(SensorResponse.fast);
        final normal = replay(SensorResponse.normal);
        final slow = replay(SensorResponse.slow);
        expect(normal.shot, isNotNull);
        expect(fast.shot, normal.shot);
        expect(slow.shot, normal.shot);
        // The test would not notice a leak if the level of the effect did not
        // reach the threshold at different moments.
        expect(fast.noiseCrossing, isNot(equals(slow.noiseCrossing)));
      },
    );

    test('keeps the intensity of the level it reads', () {
      final clock = _Clock();
      final noise = _noise(clock);
      final ambient = AmbientController(
        noise: noise,
        motion: _motion(clock),
        light: LightService(ambientLight: FakeAmbientLightSource()),
        spectrum: SpectrumService(source: const NoopSpectrumSource()),
        clock: clock.call,
      )..setIntensity(SignalIntensity.extreme);
      addTearDown(ambient.dispose);
      for (var i = 0; i < 100; i++) {
        noise.addReading(68);
        clock.advance(_step);
      }
      ambient.tick();
      expect(
        ambient.value.detectionNoise,
        SignalIntensity.extreme.apply(noise.detectionLevel),
      );
    });
  });

  group('MotionService continuity', () {
    test('switching the response during the decay does not jump', () {
      final clock = _Clock();
      final motion = _motion(clock)..setResponse(SensorResponse.fast);
      motion.addGyroSample(const AccelSample(0, 1.5, 0));
      final base = motion.gyroLevel;
      expect(base, greaterThan(0));
      const stale = AmbientConfig.motionStaleAfter;
      const release = AmbientConfig.motionRelease;
      // 500 ms into the decay, at the fast rate (half the release).
      clock.advance(stale + const Duration(milliseconds: 500));
      final before = motion.gyroLevel;
      expect(
        before,
        closeTo(
          base * math.exp(-500000 / (release.inMicroseconds * 0.5)),
          1e-12,
        ),
      );
      motion.setResponse(SensorResponse.slow);
      expect(motion.gyroLevel, closeTo(before, 1e-12), reason: 'no jump');
      // The next 500 ms run at the slow rate (twice the release).
      clock.advance(const Duration(milliseconds: 500));
      expect(
        motion.gyroLevel,
        closeTo(
          before * math.exp(-500000 / (release.inMicroseconds * 2.0)),
          1e-12,
        ),
      );
    });

    test('a level that never changed response decays as it always did', () {
      final clock = _Clock();
      final motion = _motion(clock);
      motion.addGyroSample(const AccelSample(0, 1.5, 0));
      final base = motion.gyroLevel;
      clock.advance(const Duration(milliseconds: 1300));
      expect(
        motion.gyroLevel,
        base *
            math.exp(
              -(1300000 - AmbientConfig.motionStaleAfter.inMicroseconds) /
                  AmbientConfig.motionRelease.inMicroseconds,
            ),
      );
    });
  });

  group('the detection level of the noise', () {
    test('starts where an injected smoother starts and then agrees at 1x', () {
      final clock = _Clock();
      final noise = NoiseService(
        decibelStream: const Stream<double>.empty(),
        smoother: SmoothedValue(
          initialValue: 0.4,
          attack: AmbientConfig.timeConstant(AmbientConfig.noiseAttack),
          release: AmbientConfig.timeConstant(AmbientConfig.noiseRelease),
        ),
        clock: clock.call,
      );
      expect(noise.level, 0.4);
      expect(noise.detectionLevel, 0.4);
      for (var i = 0; i < 100; i++) {
        noise.addReading(i < 50 ? 50 : 74);
        clock.advance(_step);
        expect(noise.detectionLevel, noise.level, reason: 'sample $i');
      }
    });
  });

  group('MotionService history of the response', () {
    /// Switches the response [count] times while one level decays and
    /// returns the levels it read after every switch and every pause.
    List<double> decay(int count, {required bool continuous}) {
      final clock = _Clock();
      final motion = _motion(clock);
      motion.addGyroSample(const AccelSample(0, 1.5, 0));
      final base = motion.gyroLevel;
      clock.advance(AmbientConfig.motionStaleAfter);
      var previous = motion.gyroLevel;
      expect(previous, base);
      final levels = <double>[previous];
      for (var i = 0; i < count; i++) {
        motion.setResponse(
          i.isEven ? SensorResponse.fast : SensorResponse.slow,
        );
        if (continuous) {
          expect(
            motion.gyroLevel,
            closeTo(previous, 1e-12),
            reason: 'switch $i',
          );
        }
        expect(
          motion.gyroLevel,
          lessThanOrEqualTo(previous + 1e-12),
          reason: 'switch $i',
        );
        clock.advance(const Duration(microseconds: 1000));
        final level = motion.gyroLevel;
        expect(level, lessThanOrEqualTo(previous), reason: 'step $i');
        expect(level, greaterThanOrEqualTo(0));
        previous = level;
        levels.add(level);
      }
      expect(previous, lessThan(base));
      return levels;
    }

    test('a decay with many changes is continuous and never grows', () {
      decay(900, continuous: true);
    });

    test('a decay that crosses the history limit never grows', () {
      decay(1300, continuous: false);
    });

    test('changes made while fresh samples arrive keep the same decay', () {
      // With a sample before every change the steps are dropped as they
      // become useless; the level after the last sample must still decay as
      // if the history had been kept.
      final clock = _Clock();
      final motion = _motion(clock);
      for (var i = 0; i < 3000; i++) {
        motion.setResponse(
          i.isEven ? SensorResponse.fast : SensorResponse.slow,
        );
        motion.addGyroSample(const AccelSample(0, 1.5, 0));
        clock.advance(const Duration(milliseconds: 20));
      }
      motion.setResponse(SensorResponse.normal);
      final base = motion.gyroLevel;
      clock.advance(
        AmbientConfig.motionStaleAfter + const Duration(milliseconds: 500),
      );
      expect(
        motion.gyroLevel,
        closeTo(
          base * math.exp(-520000 / AmbientConfig.motionRelease.inMicroseconds),
          1e-9,
        ),
      );
    });
  });
}
