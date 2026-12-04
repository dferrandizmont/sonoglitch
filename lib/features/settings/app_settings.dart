import 'package:flutter/foundation.dart';

import '../../app_config.dart';
import '../../ambient/sensor_response.dart';
import '../../ambient/signal_intensity.dart';
import '../../export/export_file_type.dart';
import '../../export/export_layout.dart';
import '../../export/export_quality.dart';
import 'preferences_store.dart';
import 'self_timer.dart';

/// The settings of the app, kept in the shared preferences.
///
/// The values are loaded once at start up and written back on every change.
class AppSettings extends ChangeNotifier {
  AppSettings({required this.store});

  /// Key of the watermark switch.
  static const String watermarkKey = 'settings.watermark';

  /// Key of the diagnostics switch.
  static const String diagnosticsKey = 'settings.diagnostics';

  /// Key of the flag that says the tip of the viewfinder was dismissed.
  static const String tipsSeenKey = 'settings.tipsSeen';

  /// Key of the flag that says the burst tip was dismissed or used.
  static const String burstTipSeenKey = 'settings.burstTipSeen';

  /// Key of the switch that keeps the moment mode armed.
  static const String momentKeepArmedKey = 'settings.momentKeepArmed';

  /// Where the values are stored.
  final PreferencesStore store;

  static const volumeButtonsKey = 'settings.volumeButtons';
  bool _volumeButtonsEnabled = true;
  bool get volumeButtonsEnabled => _volumeButtonsEnabled;

  Future<void> setVolumeButtonsEnabled(bool value) async {
    if (_volumeButtonsEnabled == value) return;
    _volumeButtonsEnabled = value;
    notifyListeners();
    await store.setBool(volumeButtonsKey, value);
  }

  static const exportQualityKey = 'settings.exportQuality';
  ExportQuality _exportQuality = ExportQuality.high;
  ExportQuality get exportQuality => _exportQuality;

  Future<void> setExportQuality(ExportQuality value) async {
    if (_exportQuality == value) return;
    _exportQuality = value;
    notifyListeners();
    await store.setString(exportQualityKey, value.name);
  }

  /// Key of the layout of the export.
  static const exportLayoutKey = 'settings.exportLayout';
  ExportLayout _exportLayout = ExportLayout.full;
  ExportLayout get exportLayout => _exportLayout;

  /// Remembers the layout of the export.
  ///
  /// The layout is chosen in the result screen and it is remembered here, so
  /// the next photo starts with the layout the user left.
  Future<void> setExportLayout(ExportLayout value) async {
    if (_exportLayout == value) return;
    _exportLayout = value;
    notifyListeners();
    await store.setString(exportLayoutKey, value.name);
  }

  /// Key of the readings that the sound strip and the poster print.
  static const exportReadingsModeKey = 'settings.exportReadingsMode';
  ExportReadingsMode _exportReadingsMode = ExportReadingsMode.full;
  ExportReadingsMode get exportReadingsMode => _exportReadingsMode;

  /// Remembers which readings the export prints.
  Future<void> setExportReadingsMode(ExportReadingsMode value) async {
    if (_exportReadingsMode == value) return;
    _exportReadingsMode = value;
    notifyListeners();
    await store.setString(exportReadingsModeKey, value.name);
  }

  /// Key of the type of the file that is written.
  static const fileTypeKey = 'settings.fileType';
  ExportFileType _fileType = ExportFileType.png;
  ExportFileType get fileType => _fileType;

  /// Remembers the type of the file that is written.
  Future<void> setFileType(ExportFileType value) async {
    if (_fileType == value) return;
    _fileType = value;
    notifyListeners();
    await store.setString(fileTypeKey, value.name);
  }

  static const intensityKey = 'settings.intensity';
  SignalIntensity _intensity = SignalIntensity.normal;
  SignalIntensity get intensity => _intensity;

  Future<void> setIntensity(SignalIntensity value) async {
    if (_intensity == value) return;
    _intensity = value;
    notifyListeners();
    await store.setString(intensityKey, value.name);
  }

  /// Key of how fast the effect follows the room.
  static const sensorResponseKey = 'settings.sensorResponse';
  SensorResponse _sensorResponse = SensorResponse.normal;

  /// How fast the live signals follow the room, normal by default.
  ///
  /// It changes the time the signals take, never how strong the effect is.
  SensorResponse get sensorResponse => _sensorResponse;

  /// Remembers how fast the effect follows the room.
  Future<void> setSensorResponse(SensorResponse value) async {
    if (_sensorResponse == value) return;
    _sensorResponse = value;
    notifyListeners();
    await store.setString(sensorResponseKey, value.name);
  }

  static const contextLineKey = 'settings.contextLine';
  bool _contextLineEnabled = false;
  bool get contextLineEnabled => _contextLineEnabled;

  Future<void> setContextLineEnabled(bool value) async {
    if (_contextLineEnabled == value) return;
    _contextLineEnabled = value;
    notifyListeners();
    await store.setBool(contextLineKey, value);
  }

  /// Key of the switch that shows the rule-of-thirds grid.
  static const gridKey = 'settings.grid';
  bool _gridEnabled = false;

  /// Whether the viewfinder shows the rule-of-thirds grid.
  ///
  /// The grid only helps to frame: it is never part of the photo.
  bool get gridEnabled => _gridEnabled;

  /// Shows or hides the grid of the viewfinder.
  Future<void> setGridEnabled(bool value) async {
    if (_gridEnabled == value) return;
    _gridEnabled = value;
    notifyListeners();
    await store.setBool(gridKey, value);
  }

  /// Key of the self-timer of the shutter.
  static const selfTimerKey = 'settings.selfTimer';
  SelfTimer _selfTimer = SelfTimer.off;

  /// The delay of the manual shutter, off by default.
  ///
  /// It never applies to the auto shot, which already waits for its own
  /// moment.
  SelfTimer get selfTimer => _selfTimer;

  /// Remembers the self-timer chosen in the viewfinder.
  Future<void> setSelfTimer(SelfTimer value) async {
    if (_selfTimer == value) return;
    _selfTimer = value;
    notifyListeners();
    await store.setString(selfTimerKey, value.name);
  }

  bool _watermarkEnabled = true;
  bool _diagnosticsEnabled = false;
  bool _tipsSeen = false;
  bool _burstTipSeen = false;
  bool _momentKeepArmed = false;
  bool _loaded = false;

  /// Whether the exported picture carries the discreet signature.
  bool get watermarkEnabled => _watermarkEnabled;

  /// Whether the on screen diagnostics panel is shown.
  bool get diagnosticsEnabled => _diagnosticsEnabled;

  /// Whether the tip of the viewfinder was already dismissed.
  ///
  /// The tip is shown until it is dismissed, so it is shown again after the
  /// settings bring it back.
  bool get tipsSeen => _tipsSeen;

  /// Whether the one-time tip about the burst was dismissed, or the user
  /// already took a burst.
  ///
  /// It is separate from [tipsSeen]: people who dismissed the first tip
  /// before the burst existed still get to hear about it, once.
  bool get burstTipSeen => _burstTipSeen;

  /// Whether the moment mode stays armed after every photo.
  ///
  /// When it is off, the moment mode takes one photo at the peak and stops,
  /// so the camera never takes a photo on its own without the user asking
  /// for it again.
  bool get momentKeepArmed => _momentKeepArmed;

  /// Whether the values have been read from the store.
  bool get isLoaded => _loaded;

  /// Reads the values from the store.
  Future<void> load() async {
    _volumeButtonsEnabled = await store.getBool(
      volumeButtonsKey,
      defaultValue: true,
    );
    _watermarkEnabled = await store.getBool(watermarkKey, defaultValue: true);
    _contextLineEnabled = await store.getBool(
      contextLineKey,
      defaultValue: false,
    );
    _gridEnabled = await store.getBool(gridKey, defaultValue: false);
    // The panel is off by default, unless the build asks for it.
    _diagnosticsEnabled = await store.getBool(
      diagnosticsKey,
      defaultValue: AppConfig.debugBuild,
    );
    _tipsSeen = await store.getBool(tipsSeenKey, defaultValue: false);
    _burstTipSeen = await store.getBool(burstTipSeenKey, defaultValue: false);
    _momentKeepArmed = await store.getBool(
      momentKeepArmedKey,
      defaultValue: false,
    );
    _selfTimer = SelfTimer.fromName(await store.getString(selfTimerKey));
    final quality = await store.getString(exportQualityKey);
    _exportQuality = ExportQuality.values.firstWhere(
      (value) => value.name == quality,
      orElse: () => ExportQuality.high,
    );
    final layout = await store.getString(exportLayoutKey);
    _exportLayout = ExportLayout.values.firstWhere(
      (value) => value.name == layout,
      orElse: () => ExportLayout.full,
    );
    final readingsMode = await store.getString(exportReadingsModeKey);
    _exportReadingsMode = ExportReadingsMode.values.firstWhere(
      (value) => value.name == readingsMode,
      orElse: () => ExportReadingsMode.full,
    );
    final fileType = await store.getString(fileTypeKey);
    _fileType = ExportFileType.values.firstWhere(
      (value) => value.name == fileType,
      orElse: () => ExportFileType.png,
    );
    final intensity = await store.getString(intensityKey);
    _intensity = SignalIntensity.values.firstWhere(
      (value) => value.name == intensity,
      orElse: () => SignalIntensity.normal,
    );
    _sensorResponse = SensorResponse.fromName(
      await store.getString(sensorResponseKey),
    );
    _loaded = true;
    notifyListeners();
  }

  /// Turns the watermark on or off.
  Future<void> setWatermarkEnabled(bool value) async {
    if (_watermarkEnabled == value) return;
    _watermarkEnabled = value;
    notifyListeners();
    await store.setBool(watermarkKey, value);
  }

  /// Turns the diagnostics panel on or off.
  Future<void> setDiagnosticsEnabled(bool value) async {
    if (_diagnosticsEnabled == value) return;
    _diagnosticsEnabled = value;
    notifyListeners();
    await store.setBool(diagnosticsKey, value);
  }

  /// Remembers that the tip of the viewfinder was dismissed.
  Future<void> setTipsSeen(bool value) async {
    if (_tipsSeen == value) return;
    _tipsSeen = value;
    notifyListeners();
    await store.setBool(tipsSeenKey, value);
  }

  /// Remembers that the burst tip was dismissed or used.
  Future<void> setBurstTipSeen(bool value) async {
    if (_burstTipSeen == value) return;
    _burstTipSeen = value;
    notifyListeners();
    await store.setBool(burstTipSeenKey, value);
  }

  /// Shows the tips of the viewfinder again.
  Future<void> resetTips() async {
    await setTipsSeen(false);
    await setBurstTipSeen(false);
  }

  /// Keeps the moment mode armed after every photo, or stops it.
  Future<void> setMomentKeepArmed(bool value) async {
    if (_momentKeepArmed == value) return;
    _momentKeepArmed = value;
    notifyListeners();
    await store.setBool(momentKeepArmedKey, value);
  }
}
