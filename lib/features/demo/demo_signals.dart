import 'dart:math' as math;

/// What the demo shows: the three controls moving together, or one of them
/// alone while the other two stay where they are.
enum DemoMode { mixed, noise, light, motion }

/// The three simulated controls, each 0..1.
class DemoLevels {
  const DemoLevels({
    required this.noise,
    required this.light,
    required this.motion,
  });

  final double noise;
  final double light;
  final double motion;

  @override
  bool operator ==(Object other) =>
      other is DemoLevels &&
      other.noise == noise &&
      other.light == light &&
      other.motion == motion;

  @override
  int get hashCode => Object.hash(noise, light, motion);

  @override
  String toString() => 'DemoLevels($noise, $light, $motion)';
}

/// The seconds one control takes to go up and down in a single-control mode.
const double demoSweepSeconds = 6;

/// The levels of the demo, `seconds` after the mode was chosen.
///
/// Nothing is measured: the values are a slow oscillation, rounded to a whole
/// percent like the sliders of the import screen. With [still] (reduced
/// motion) they do not depend on the time at all.
DemoLevels demoLevels(DemoMode mode, double seconds, {bool still = false}) {
  // The quiet point of each control: no disturbance, a mid tone, no movement.
  const baseNoise = 0.0;
  const baseLight = 0.5;
  const baseMotion = 0.0;
  const stillFocus = 0.8;

  double level(double value) =>
      (value.clamp(0.0, 1.0) * 100).roundToDouble() / 100;
  // Goes from the middle up to 95 % and down to 5 %, then back.
  double sweep() =>
      0.5 + 0.45 * math.sin(2 * math.pi * seconds / demoSweepSeconds);
  double wave(double period, double phase, double centre, double amplitude) =>
      centre + amplitude * math.sin(2 * math.pi * seconds / period + phase);

  switch (mode) {
    case DemoMode.mixed:
      if (still) {
        return const DemoLevels(noise: 0.4, light: 0.5, motion: 0.4);
      }
      return DemoLevels(
        noise: level(wave(9, 0, 0.5, 0.38)),
        light: level(wave(13, 1.3, 0.5, 0.3)),
        motion: level(wave(7, 2.4, 0.45, 0.4)),
      );
    case DemoMode.noise:
      return DemoLevels(
        noise: level(still ? stillFocus : sweep()),
        light: baseLight,
        motion: baseMotion,
      );
    case DemoMode.light:
      return DemoLevels(
        noise: baseNoise,
        light: level(still ? stillFocus : sweep()),
        motion: baseMotion,
      );
    case DemoMode.motion:
      return DemoLevels(
        noise: baseNoise,
        light: baseLight,
        motion: level(still ? stillFocus : sweep()),
      );
  }
}
