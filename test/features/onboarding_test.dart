import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonoglitch/features/onboarding/onboarding_screen.dart';
import 'package:sonoglitch/features/onboarding/permission_gateway.dart';
import 'package:sonoglitch/l10n/app_localizations.dart';
import 'package:sonoglitch/theme/app_theme.dart';

/// A permission gateway the test drives by hand.
class FakePermissionGateway implements PermissionGateway {
  FakePermissionGateway({
    this.cameraGranted = false,
    this.microphoneGranted = false,
    this.cameraPermanentlyDenied = false,
  });

  bool cameraGranted;
  bool microphoneGranted;
  bool cameraPermanentlyDenied;

  final List<AppPermission> requested = [];
  int settingsOpened = 0;
  Future<bool> Function(AppPermission)? checkOverride;
  Future<PermissionResult> Function(AppPermission)? requestOverride;

  @override
  Future<bool> isGranted(AppPermission permission) async =>
      checkOverride != null
      ? await checkOverride!(permission)
      : switch (permission) {
          AppPermission.camera => cameraGranted,
          AppPermission.microphone => microphoneGranted,
        };

  @override
  Future<PermissionResult> request(AppPermission permission) async {
    requested.add(permission);
    if (requestOverride != null) return requestOverride!(permission);
    final granted = switch (permission) {
      AppPermission.camera => cameraGranted,
      AppPermission.microphone => microphoneGranted,
    };
    return PermissionResult(
      permission: permission,
      granted: granted,
      permanentlyDenied:
          permission == AppPermission.camera && cameraPermanentlyDenied,
    );
  }

  @override
  Future<bool> openSettings() async {
    settingsOpened++;
    return true;
  }
}

Future<void> pumpOnboarding(
  WidgetTester tester,
  FakePermissionGateway gateway, {
  required void Function(bool microphoneGranted) onContinue,
  double textScale = 1,
  Locale? locale,
  bool settle = true,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark(),
      locale: locale,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: true,
        ),
        child: child!,
      ),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: OnboardingScreen(permissions: gateway, onContinue: onContinue),
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

void main() {
  testWidgets('a request error leaves the button available', (tester) async {
    final gateway = FakePermissionGateway()
      ..requestOverride = (_) => Future.error(StateError('request failed'));
    await pumpOnboarding(tester, gateway, onContinue: (_) {});
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNotNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a timed out request allows retry and checks permissions', (
    tester,
  ) async {
    final pending = Completer<PermissionResult>();
    var checks = 0;
    final gateway = FakePermissionGateway()
      ..checkOverride = (_) async {
        checks++;
        return false;
      }
      ..requestOverride = (_) => pending.future;
    await pumpOnboarding(tester, gateway, onContinue: (_) {});
    await tester.tap(find.byType(FilledButton));
    await tester.pump();
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    await tester.pump(const Duration(seconds: 21));
    await tester.pump();
    expect(checks, 4);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNotNull,
    );
    await tester.tap(find.byType(FilledButton));
    await tester.pump();
    expect(gateway.requested.length, 2);
    await tester.pump(const Duration(seconds: 21));
    await tester.pump();
  });

  testWidgets('initial check hides the request button', (tester) async {
    final pending = Completer<bool>();
    final gateway = FakePermissionGateway()
      ..checkOverride = (_) => pending.future;
    await pumpOnboarding(tester, gateway, onContinue: (_) {}, settle: false);
    expect(find.byType(FilledButton), findsNothing);
    expect(gateway.requested, isEmpty);
    pending.complete(false);
    await tester.pumpAndSettle();
    expect(find.byType(FilledButton), findsOneWidget);
  });

  testWidgets('resume checks permissions and recovers a stuck request', (
    tester,
  ) async {
    final pending = Completer<PermissionResult>();
    var checks = 0;
    final gateway = FakePermissionGateway()
      ..checkOverride = (_) async {
        checks++;
        return false;
      }
      ..requestOverride = (_) => pending.future;
    await pumpOnboarding(tester, gateway, onContinue: (_) {});
    await tester.tap(find.byType(FilledButton));
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(gateway.requested, [AppPermission.camera]);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    await tester.pump(const Duration(seconds: 2));
    expect(checks, 4);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNotNull,
    );
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('double tap starts only one request', (tester) async {
    final pending = Completer<PermissionResult>();
    final gateway = FakePermissionGateway()
      ..requestOverride = (_) => pending.future;
    await pumpOnboarding(tester, gateway, onContinue: (_) {});
    await tester.tap(find.byType(FilledButton));
    await tester.tap(find.byType(FilledButton));
    await tester.pump();
    expect(gateway.requested, [AppPermission.camera]);
    await tester.pump(const Duration(seconds: 21));
    await tester.pump();
  });

  testWidgets('request and resume check continue only once', (tester) async {
    final microphoneRequest = Completer<PermissionResult>();
    var permissionsGranted = false;
    final gateway = FakePermissionGateway()
      ..checkOverride = (_) async {
        return permissionsGranted;
      }
      ..requestOverride = (permission) async {
        if (permission == AppPermission.camera) {
          return const PermissionResult(
            permission: AppPermission.camera,
            granted: true,
            permanentlyDenied: false,
          );
        }
        return microphoneRequest.future;
      };
    var continueCount = 0;
    await pumpOnboarding(tester, gateway, onContinue: (_) => continueCount++);
    expect(continueCount, 0);
    await tester.tap(find.byType(FilledButton));
    await tester.pump();
    expect(gateway.requested, [AppPermission.camera, AppPermission.microphone]);

    permissionsGranted = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(continueCount, 1);

    microphoneRequest.complete(
      const PermissionResult(
        permission: AppPermission.microphone,
        granted: true,
        permanentlyDenied: false,
      ),
    );
    await tester.pumpAndSettle();
    expect(continueCount, 1);
  });

  testWidgets('a new permission dialog cancels the previous recovery timer', (
    tester,
  ) async {
    final microphoneRequest = Completer<PermissionResult>();
    final gateway = FakePermissionGateway()
      ..checkOverride = (_) async {
        return false;
      }
      ..requestOverride = (permission) async {
        if (permission == AppPermission.camera) {
          return const PermissionResult(
            permission: AppPermission.camera,
            granted: true,
            permanentlyDenied: false,
          );
        }
        return microphoneRequest.future;
      };
    await pumpOnboarding(tester, gateway, onContinue: (_) {});
    await tester.tap(find.byType(FilledButton));
    await tester.pump();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 500));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 600));

    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    expect(gateway.requested, [AppPermission.camera, AppPermission.microphone]);
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNotNull,
    );
    microphoneRequest.complete(
      const PermissionResult(
        permission: AppPermission.microphone,
        granted: false,
        permanentlyDenied: false,
      ),
    );
    await tester.pumpAndSettle();
  });

  testWidgets('resume clears permanent denial after camera access is granted', (
    tester,
  ) async {
    final gateway = FakePermissionGateway(cameraPermanentlyDenied: true);
    await pumpOnboarding(tester, gateway, onContinue: (_) {});
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(find.text('Open system settings'), findsOneWidget);

    gateway.cameraGranted = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Open system settings'), findsNothing);
    expect(find.text('Continue without microphone'), findsOneWidget);
  });

  testWidgets('disposing cancels pending recovery and request timers', (
    tester,
  ) async {
    final pending = Completer<PermissionResult>();
    final gateway = FakePermissionGateway()
      ..checkOverride = (_) async {
        return false;
      }
      ..requestOverride = (_) => pending.future;
    await pumpOnboarding(tester, gateway, onContinue: (_) {});
    await tester.tap(find.byType(FilledButton));
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 300));
    // Teardown fails if a recovery or timeout timer is still pending.
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('first launch hides both warnings until a real denial', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    try {
      final gateway = FakePermissionGateway();
      await pumpOnboarding(
        tester,
        gateway,
        onContinue: (_) {},
        textScale: 2,
        locale: const Locale('es'),
      );
      final l10n = AppLocalizations.of(
        tester.element(find.byType(OnboardingScreen)),
      );
      expect(find.text(l10n.onboardingCameraDenied), findsNothing);
      expect(find.text(l10n.onboardingMicrophoneDeniedNotice), findsNothing);
      final button = find.byType(FilledButton);
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      expect(tester.getSize(button).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text(l10n.onboardingCameraDenied), findsOneWidget);
      gateway.cameraGranted = true;
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text(l10n.onboardingCameraDenied), findsNothing);
      expect(find.text(l10n.onboardingMicrophoneDeniedNotice), findsOneWidget);
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  for (final gatewayKind in [
    'request',
    'microphone refused',
    'camera refused permanently',
  ]) {
    testWidgets(
      'small onboarding remains scrollable and themed: $gatewayKind',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final gateway = FakePermissionGateway(
          cameraGranted: gatewayKind == 'microphone refused',
          cameraPermanentlyDenied: gatewayKind == 'camera refused permanently',
        );
        await pumpOnboarding(tester, gateway, onContinue: (_) {}, textScale: 2);
        final button = find.byType(FilledButton);
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        if (gatewayKind == 'camera refused permanently') {
          await tester.tap(button);
          await tester.pumpAndSettle();
          await tester.ensureVisible(button);
          await tester.pumpAndSettle();
          expect(find.text('Open system settings'), findsOneWidget);
        }
        expect(button.hitTestable(), findsOneWidget);
        expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
        expect(
          tester.widget<FilledButton>(button).style!.minimumSize!.resolve({}),
          const Size(48, 48),
        );
        final context = tester.element(button);
        expect(
          FilledButtonTheme.of(context).style!.animationDuration,
          Duration.zero,
        );
        final shape =
            Theme.of(context).filledButtonTheme.style!.shape!.resolve({})!
                as RoundedRectangleBorder;
        expect(shape.borderRadius, BorderRadius.circular(AppTheme.radiusSm));
        final headline = tester.widget<Text>(
          find.textContaining('A camera that lets'),
        );
        // Material merges the headline token with its typography defaults.
        expect(headline.style, Theme.of(context).textTheme.headlineMedium);
        final style = headline.style!;
        expect(style.color, AppTheme.headline.color);
        expect(style.fontFamily, AppTheme.headline.fontFamily);
        expect(style.fontSize, AppTheme.headline.fontSize);
        expect(style.fontWeight, AppTheme.headline.fontWeight);
        expect(style.letterSpacing, AppTheme.headline.letterSpacing);
        expect(style.height, AppTheme.headline.height);
        final privacy = find
            .ancestor(
              of: find.textContaining('never recorded'),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is Container && widget.decoration is BoxDecoration,
              ),
            )
            .first;
        expect(
          (tester.widget<Container>(privacy).decoration! as BoxDecoration)
              .borderRadius,
          BorderRadius.circular(AppTheme.radiusMd),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('explains the idea and that no audio is recorded', (
    tester,
  ) async {
    final gateway = FakePermissionGateway();
    await pumpOnboarding(tester, gateway, onContinue: (_) {});

    expect(find.textContaining('A camera that lets'), findsOneWidget);
    expect(find.textContaining('never recorded'), findsOneWidget);
  });

  testWidgets('is skipped when the permissions are already granted', (
    tester,
  ) async {
    final gateway = FakePermissionGateway(
      cameraGranted: true,
      microphoneGranted: true,
    );
    var continued = false;
    await pumpOnboarding(tester, gateway, onContinue: (_) => continued = true);

    expect(continued, isTrue);
    expect(find.byType(OnboardingScreen), findsOneWidget);
  });

  testWidgets('asks for the camera and the microphone', (tester) async {
    final gateway = FakePermissionGateway();
    var continued = false;
    await pumpOnboarding(tester, gateway, onContinue: (_) => continued = true);

    await tester.tap(find.text('Allow camera and microphone'));
    await tester.pumpAndSettle();

    expect(gateway.requested, contains(AppPermission.camera));
    expect(gateway.requested, contains(AppPermission.microphone));
    expect(continued, isFalse);
  });

  testWidgets('continues when the microphone is refused', (tester) async {
    final gateway = FakePermissionGateway(cameraGranted: true);
    var continued = false;
    await pumpOnboarding(tester, gateway, onContinue: (_) => continued = true);

    expect(find.textContaining('No microphone'), findsNothing);
    await tester.tap(find.text('Allow camera and microphone'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No microphone'), findsOneWidget);

    await tester.tap(find.text('Continue without microphone'));
    await tester.pumpAndSettle();

    expect(continued, isTrue);
  });

  testWidgets('offers the settings when the camera is refused for good', (
    tester,
  ) async {
    final gateway = FakePermissionGateway(cameraPermanentlyDenied: true);
    await pumpOnboarding(tester, gateway, onContinue: (_) {});

    // The first try asks the system, and the system refuses for good.
    await tester.tap(find.text('Allow camera and microphone'));
    await tester.pumpAndSettle();

    expect(find.text('Open system settings'), findsOneWidget);

    await tester.tap(find.text('Open system settings'));
    await tester.pumpAndSettle();

    expect(gateway.settingsOpened, 1);
  });
}
