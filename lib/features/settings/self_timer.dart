/// The delay between pressing the shutter and taking the photo.
enum SelfTimer {
  /// The photo is taken as soon as the shutter is pressed.
  off(0),

  /// The photo is taken three seconds after the shutter is pressed.
  threeSeconds(3),

  /// The photo is taken ten seconds after the shutter is pressed.
  tenSeconds(10);

  const SelfTimer(this.seconds);

  /// The length of the countdown, zero when the timer is off.
  final int seconds;

  /// Whether the shutter starts a countdown.
  bool get isOn => seconds > 0;

  /// What a tap on the timer button selects: off, 3 s, 10 s and off again.
  SelfTimer get next => switch (this) {
    SelfTimer.off => SelfTimer.threeSeconds,
    SelfTimer.threeSeconds => SelfTimer.tenSeconds,
    SelfTimer.tenSeconds => SelfTimer.off,
  };

  /// The timer stored under [name], off when it is unknown.
  static SelfTimer fromName(String? name) => SelfTimer.values.firstWhere(
    (value) => value.name == name,
    orElse: () => SelfTimer.off,
  );
}
