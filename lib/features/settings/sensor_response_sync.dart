import 'package:flutter/foundation.dart';

import '../../ambient/ambient_controller.dart';
import 'app_settings.dart';

/// Keeps the sensor response of [ambient] equal to the one in [settings].
///
/// The current value is applied right away. The returned function stops the
/// synchronisation.
VoidCallback bindSensorResponse(
  AppSettings settings,
  AmbientController ambient,
) {
  void apply() => ambient.setSensorResponse(settings.sensorResponse);
  apply();
  settings.addListener(apply);
  return () => settings.removeListener(apply);
}
