/// How fast the effect follows the room.
///
/// It stretches or shrinks the time the live signals (sound, movement and
/// light) take to rise and to fall. It never changes how strong the effect
/// is: that is what the intensity setting is for.
enum SensorResponse {
  /// The effect follows the room twice as fast.
  fast(0.5),

  /// The response the app has always had.
  normal(1),

  /// The effect follows the room twice as slowly.
  slow(2);

  const SensorResponse(this.timeScale);

  /// Multiplier of the smoothing time constants.
  final double timeScale;

  /// The response stored under [name], normal when it is unknown.
  static SensorResponse fromName(String? name) => SensorResponse.values
      .firstWhere((value) => value.name == name, orElse: () => normal);
}
