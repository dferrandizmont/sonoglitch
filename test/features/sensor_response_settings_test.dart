import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sonoglitch/ambient/ambient_controller.dart';
import 'package:sonoglitch/ambient/light_service.dart';
import 'package:sonoglitch/ambient/motion_service.dart';
import 'package:sonoglitch/ambient/noise_service.dart';
import 'package:sonoglitch/ambient/sensor_response.dart';
import 'package:sonoglitch/ambient/spectrum_service.dart';
import 'package:sonoglitch/ambient/spectrum_source.dart';
import 'package:sonoglitch/features/settings/app_settings.dart';
import 'package:sonoglitch/features/settings/preferences_store.dart';
import 'package:sonoglitch/features/settings/sensor_response_sync.dart';

import '../support/fakes.dart';
import '../support/harness.dart';

void main() {
  group('persistence', () {
    test(
      'Normal is the default, every option persists, bad values fall back',
      () async {
        final store = InMemoryPreferencesStore();
        final settings = AppSettings(store: store);
        await settings.load();
        expect(settings.sensorResponse, SensorResponse.normal);
        for (final response in SensorResponse.values) {
          await settings.setSensorResponse(response);
          final restored = AppSettings(store: store);
          await restored.load();
          expect(restored.sensorResponse, response);
        }
        await store.setString(AppSettings.sensorResponseKey, 'turbo');
        await settings.load();
        expect(settings.sensorResponse, SensorResponse.normal);
      },
    );

    test('persists through the SharedPreferences adapter', () async {
      SharedPreferences.setMockInitialValues({});
      final settings = AppSettings(store: SharedPreferencesStore());
      await settings.load();
      await settings.setSensorResponse(SensorResponse.slow);
      final restored = AppSettings(store: SharedPreferencesStore());
      await restored.load();
      expect(restored.sensorResponse, SensorResponse.slow);
      expect(
        (await SharedPreferences.getInstance()).getString(
          AppSettings.sensorResponseKey,
        ),
        'slow',
      );
    });

    test('does not touch the intensity', () async {
      final settings = AppSettings(store: InMemoryPreferencesStore());
      await settings.load();
      final intensity = settings.intensity;
      await settings.setSensorResponse(SensorResponse.fast);
      expect(settings.intensity, intensity);
    });
  });

  test('the ambient follows the setting, now and after every change', () async {
    final settings = AppSettings(store: InMemoryPreferencesStore());
    await settings.load();
    await settings.setSensorResponse(SensorResponse.slow);
    final ambient = AmbientController(
      noise: NoiseService(decibelStream: const Stream<double>.empty()),
      motion: MotionService(
        samples: const Stream<AccelSample>.empty(),
        gyroSamples: const Stream<AccelSample>.empty(),
        gravitySamples: const Stream<AccelSample>.empty(),
      ),
      light: LightService(ambientLight: FakeAmbientLightSource()),
      spectrum: SpectrumService(source: const NoopSpectrumSource()),
    );
    addTearDown(ambient.dispose);
    final stop = bindSensorResponse(settings, ambient);
    expect(ambient.sensorResponse, SensorResponse.slow);
    await settings.setSensorResponse(SensorResponse.fast);
    expect(ambient.sensorResponse, SensorResponse.fast);
    stop();
    await settings.setSensorResponse(SensorResponse.normal);
    expect(ambient.sensorResponse, SensorResponse.fast);
  });

  group('settings row', () {
    testWidgets('shows the explanation and changes the persisted setting', (
      tester,
    ) async {
      final store = InMemoryPreferencesStore();
      final settings = AppSettings(store: store);
      await settings.load();
      await pumpSettingsScreen(tester, settings);
      expect(find.text('Sensor response'), findsOneWidget);
      expect(
        find.text(
          'How fast the effect follows the room. '
          'It does not change how strong the effect is.',
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(DropdownButton<SensorResponse>),
          matching: find.text('Normal'),
        ),
        findsOneWidget,
      );
      await tester.ensureVisible(find.byType(DropdownButton<SensorResponse>));
      await tester.tap(find.byType(DropdownButton<SensorResponse>));
      await tester.pumpAndSettle();
      expect(find.text('Fast'), findsOneWidget);
      expect(find.text('Slow'), findsOneWidget);
      await tester.tap(find.text('Slow').last);
      await tester.pumpAndSettle();
      expect(settings.sensorResponse, SensorResponse.slow);
      expect(await store.getString(AppSettings.sensorResponseKey), 'slow');
    });

    testWidgets('opens from its own node at 360 dp and 2x text', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 740);
      addTearDown(tester.view.reset);
      final handle = tester.ensureSemantics();
      final settings = AppSettings(store: InMemoryPreferencesStore());
      await settings.load();
      await pumpSettingsScreen(
        tester,
        settings,
        mediaQuery: const MediaQueryData(
          size: Size(360, 740),
          textScaler: TextScaler.linear(2),
        ),
      );
      await tester.scrollUntilVisible(find.text('Sensor response'), 150);
      await tester.pumpAndSettle();
      expect(tester.view.physicalSize.width, 360);
      final field = find.byType(DropdownButton<SensorResponse>);
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(field).height,
        greaterThanOrEqualTo(48),
        reason: 'the field keeps a touch target',
      );

      // The node a screen reader announces: the title with the value.
      final node = find.semantics.byLabel(
        RegExp(r'Sensor response\s+Normal', dotAll: true),
      );
      expect(node.evaluate(), hasLength(1));
      final data = node.evaluate().single.getSemanticsData();
      expect(data.label, contains('does not change how strong'));
      expect(data.hasAction(SemanticsAction.tap), isTrue);

      // Activating it opens the menu with the three options.
      tester.semantics.tap(node);
      await tester.pumpAndSettle();
      expect(find.text('Fast'), findsOneWidget);
      expect(find.text('Slow'), findsOneWidget);
      await tester.tap(find.text('Slow').last);
      await tester.pumpAndSettle();
      expect(settings.sensorResponse, SensorResponse.slow);
      handle.dispose();
    });
  });

  test('the labels exist in English and Spanish, one line each', () {
    final english = jsonDecode(
      File('lib/l10n/app_en.arb').readAsStringSync(),
    ) as Map<String, Object?>;
    final spanish = jsonDecode(
      File('lib/l10n/app_es.arb').readAsStringSync(),
    ) as Map<String, Object?>;
    for (final key in [
      'sensorResponseTitle',
      'sensorResponseSubtitle',
      'sensorResponseFast',
      'sensorResponseNormal',
      'sensorResponseSlow',
    ]) {
      for (final arb in [english, spanish]) {
        expect(arb[key], isA<String>(), reason: key);
        expect(arb[key], isNot(contains('\n')), reason: key);
      }
    }
    expect(english['sensorResponseTitle'], 'Sensor response');
    expect(spanish['sensorResponseTitle'], 'Respuesta de los sensores');
    expect(spanish['sensorResponseFast'], 'Rápida');
    expect(spanish['sensorResponseNormal'], 'Normal');
    expect(spanish['sensorResponseSlow'], 'Lenta');
  });
}
