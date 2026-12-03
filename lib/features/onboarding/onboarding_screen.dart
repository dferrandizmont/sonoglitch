import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/app_theme.dart';
import '../demo/demo_screen.dart';
import '../result/result_style_stills.dart';
import 'permission_gateway.dart';

/// The first screen of the app.
///
/// It explains the idea in one sentence, says that the audio is never
/// recorded, and asks for the camera and the microphone. When both
/// permissions are already granted the screen is skipped.
///
/// Under the permission button there is a demo that needs no permission: it
/// shows the effect on a sample picture with simulated readings, and leaves
/// for the permission flow when the person chooses to use the camera.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    super.key,
    required this.permissions,
    required this.onContinue,
    this.demoStills,
    this.demoSceneBuilder,
  });

  /// How the permissions are asked for.
  final PermissionGateway permissions;

  /// Called when the app can continue to the viewfinder.
  ///
  /// It says whether the microphone was granted: without it the noise stays
  /// at zero.
  final void Function(bool microphoneGranted) onContinue;

  /// Draws the demo; the shaders of the app by default. For tests.
  final StyleStills? demoStills;

  /// Makes the sample picture of the demo; drawn by code by default.
  final Future<ui.Image> Function()? demoSceneBuilder;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen>
    with WidgetsBindingObserver {
  bool _checking = true;
  bool _busy = false;
  bool _cameraGranted = false;
  bool _microphoneGranted = false;
  bool _cameraPermanentlyDenied = false;
  bool _requested = false;
  int _requestId = 0;
  bool _leftForeground = false;
  bool _foreground = true;
  bool _continued = false;
  bool _demoOpen = false;
  bool _autoContinue = true;
  int _checkId = 0;
  Future<void>? _permissionCheck;
  Timer? _recoveryTimer;
  Timer? _requestTimeoutTimer;

  bool get _canContinue => _cameraGranted && (_microphoneGranted || _requested);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    _cancelRecoveryTimer();
    _cancelRequestTimeoutTimer();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      final requestId = _requestId;
      final recover = _busy && _leftForeground;
      _leftForeground = false;
      unawaited(_check());
      if (recover) {
        // Give a dismissed system dialog time to deliver its result.
        _cancelRecoveryTimer();
        _recoveryTimer = Timer(const Duration(seconds: 1), () {
          _recoveryTimer = null;
          if (!mounted || !_foreground || !_busy || requestId != _requestId) {
            return;
          }
          _cancelRequestTimeoutTimer();
          setState(() {
            _requestId++;
            _busy = false;
          });
        });
      }
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _foreground = false;
      _cancelRecoveryTimer();
      if (_busy) _leftForeground = true;
    }
  }

  Future<void> _check() => _permissionCheck = _readPermissions(++_checkId);

  Future<void> _readPermissions(int checkId) async {
    bool camera;
    bool microphone;
    try {
      camera = await widget.permissions.isGranted(AppPermission.camera);
      if (!mounted || checkId != _checkId) return;
      microphone = await widget.permissions.isGranted(AppPermission.microphone);
    } catch (_) {
      camera = false;
      microphone = false;
    }
    if (!mounted || checkId != _checkId) return;
    final bothGranted = camera && microphone;
    setState(() {
      _cameraGranted = camera;
      _microphoneGranted = microphone;
      if (camera) _cameraPermanentlyDenied = false;
      _checking = false;
      if (bothGranted) {
        _busy = false;
        _requestId++;
      }
    });
    if (bothGranted && _autoContinue) _continue(true);
  }

  Future<void> _request() async {
    if (_busy || _checking || !_foreground) return;
    _autoContinue = true;
    setState(() => _busy = true);
    final requestId = ++_requestId;
    try {
      final camera = await _requestWithTimeout(AppPermission.camera);
      if (!mounted || requestId != _requestId) return;
      final microphone = await _requestWithTimeout(AppPermission.microphone);
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _requested = true;
        _cameraGranted = camera.granted;
        _microphoneGranted = microphone.granted;
        _cameraPermanentlyDenied = camera.permanentlyDenied;
      });
      if (camera.granted && microphone.granted) {
        _continue(true);
      }
    } catch (_) {
      if (mounted && requestId == _requestId) {
        unawaited(_check());
      }
    } finally {
      if (mounted && requestId == _requestId) {
        _cancelRecoveryTimer();
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _openSettings() async {
    _autoContinue = true;
    await widget.permissions.openSettings();
    if (!mounted) return;
    await _check();
  }

  /// Opens the demo. It asks for nothing: it only shows the effect.
  ///
  /// When the person leaves it with "Use the camera" the permissions are
  /// asked for, exactly as the main button does. A camera that was refused for
  /// good keeps its settings button instead.
  Future<void> _openDemo() async {
    if (_busy || _checking || _demoOpen) return;
    _demoOpen = true;
    // Permission checks can update onboarding while the demo is open. The
    // person chooses when to start the camera, including after going Back.
    _autoContinue = false;
    try {
      final useCamera = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => DemoScreen(
            styleStills: widget.demoStills,
            sceneBuilder: widget.demoSceneBuilder,
          ),
        ),
      );
      if (!mounted || useCamera != true) return;

      // A resume can start another check just as the demo is dismissed.
      Future<void>? check;
      do {
        check = _permissionCheck;
        await check;
      } while (mounted && check != _permissionCheck);
      if (!mounted || _cameraPermanentlyDenied) return;
      _continueWithPermissions();
    } finally {
      _demoOpen = false;
    }
  }

  void _continueWithPermissions() {
    if (_canContinue) {
      _continue(_microphoneGranted);
    } else {
      unawaited(_request());
    }
  }

  void _continue(bool microphoneGranted) {
    if (!mounted || _continued) return;
    _continued = true;
    _cancelRecoveryTimer();
    _cancelRequestTimeoutTimer();
    widget.onContinue(microphoneGranted);
  }

  void _cancelRecoveryTimer() {
    _recoveryTimer?.cancel();
    _recoveryTimer = null;
  }

  Future<PermissionResult> _requestWithTimeout(AppPermission permission) {
    _cancelRequestTimeoutTimer();
    final request = widget.permissions.request(permission);
    final result = Completer<PermissionResult>();
    final timer = Timer(const Duration(seconds: 20), () {
      if (!result.isCompleted) {
        result.completeError(TimeoutException('Permission request timed out'));
      }
    });
    _requestTimeoutTimer = timer;
    request.then(
      (value) {
        if (!result.isCompleted) result.complete(value);
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!result.isCompleted) result.completeError(error, stackTrace);
      },
    );
    return result.future.whenComplete(() {
      if (identical(_requestTimeoutTimer, timer)) {
        _cancelRequestTimeoutTimer();
      }
    });
  }

  void _cancelRequestTimeoutTimer() {
    _requestTimeoutTimer?.cancel();
    _requestTimeoutTimer = null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppTheme.spaceLg),
          child: _checking
              ? const Center(child: CircularProgressIndicator())
              : LayoutBuilder(
                  builder: (context, constraints) => SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight,
                      ),
                      child: IntrinsicHeight(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Spacer(),
                            Semantics(
                              header: true,
                              child: Text(
                                l10n.onboardingHeadline,
                                style: theme.textTheme.headlineMedium,
                              ),
                            ),
                            const SizedBox(height: AppTheme.spaceMd),
                            Text(
                              l10n.onboardingIdea,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: AppTheme.textSecondary,
                                height: AppTheme.body.height,
                              ),
                            ),
                            const SizedBox(height: AppTheme.spaceLg),
                            Container(
                              padding: const EdgeInsets.all(AppTheme.spaceMd),
                              decoration: BoxDecoration(
                                color: AppTheme.surface,
                                borderRadius: BorderRadius.circular(
                                  AppTheme.radiusMd,
                                ),
                                border: Border.all(color: AppTheme.outline),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Icon(
                                    Icons.mic_off_outlined,
                                    color: AppTheme.accent,
                                    size: AppTheme.overlayIconSize,
                                  ),
                                  const SizedBox(width: AppTheme.spaceSm),
                                  Expanded(
                                    child: Text(
                                      l10n.onboardingPrivacy,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: AppTheme.textPrimary,
                                            height: AppTheme.body.height,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Spacer(),
                            if (_cameraPermanentlyDenied) ...[
                              Semantics(
                                liveRegion: true,
                                child: Text(
                                  l10n.onboardingPermanentlyDenied,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: AppTheme.danger,
                                  ),
                                ),
                              ),
                              const SizedBox(height: AppTheme.spaceSm),
                              _PrimaryButton(
                                label: l10n.onboardingOpenSettings,
                                icon: Icons.settings_outlined,
                                onPressed: _openSettings,
                              ),
                            ] else if (!_canContinue) ...[
                              if (_requested && !_cameraGranted) ...[
                                Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    l10n.onboardingCameraDenied,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: AppTheme.danger,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: AppTheme.spaceSm),
                              ],
                              _PrimaryButton(
                                label: l10n.onboardingGrant,
                                icon: Icons.photo_camera_outlined,
                                busy: _busy,
                                onPressed: _request,
                              ),
                            ] else ...[
                              if (!_microphoneGranted) ...[
                                Text(
                                  l10n.onboardingMicrophoneDeniedNotice,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: AppTheme.textSecondary,
                                    height: AppTheme.bodySmall.height,
                                  ),
                                ),
                                const SizedBox(height: AppTheme.spaceSm),
                              ],
                              _PrimaryButton(
                                label: _microphoneGranted
                                    ? l10n.onboardingContinue
                                    : l10n.onboardingSkip,
                                icon: Icons.arrow_forward,
                                busy: _busy,
                                onPressed: _continueWithPermissions,
                              ),
                            ],
                            const SizedBox(height: AppTheme.spaceSm),
                            _DemoButton(
                              label: l10n.onboardingDemo,
                              hint: l10n.onboardingDemoHint,
                              onPressed: _busy ? null : _openDemo,
                            ),
                            const SizedBox(height: AppTheme.spaceSm),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

/// The secondary button under the permission button: it opens the demo.
class _DemoButton extends StatelessWidget {
  const _DemoButton({
    required this.label,
    required this.hint,
    required this.onPressed,
  });

  final String label;
  final String hint;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppTheme.spaceSm),
    child: SizedBox(
      width: double.infinity,
      child: MergeSemantics(
        child: Semantics(
          hint: hint,
          child: OutlinedButton.icon(
            key: const ValueKey('onboarding-demo'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(
                AppTheme.touchTarget,
                AppTheme.touchTarget,
              ),
              tapTargetSize: MaterialTapTargetSize.padded,
              padding: const EdgeInsets.symmetric(
                horizontal: AppTheme.spaceMd,
                vertical: AppTheme.spaceSm,
              ),
            ),
            onPressed: onPressed,
            icon: const Icon(Icons.play_circle_outline),
            label: Text(label, textAlign: TextAlign.center),
          ),
        ),
      ),
    ),
  );
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.busy = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final button = SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          minimumSize: const Size(AppTheme.touchTarget, AppTheme.touchTarget),
          visualDensity: VisualDensity.standard,
          tapTargetSize: MaterialTapTargetSize.padded,
          padding: const EdgeInsets.symmetric(
            horizontal: AppTheme.spaceMd,
            vertical: AppTheme.spaceSm,
          ),
        ),
        onPressed: busy ? null : onPressed,
        icon: busy
            ? const SizedBox(
                width: AppTheme.spaceMd,
                height: AppTheme.spaceMd,
                child: CircularProgressIndicator(
                  strokeWidth: AppTheme.ringStrokeWidth,
                ),
              )
            : Icon(icon),
        label: Text(label, textAlign: TextAlign.center),
      ),
    );
    if (!MediaQuery.disableAnimationsOf(context)) return button;
    // Preserve the global appearance while skipping the state transition.
    return FilledButtonTheme(
      data: FilledButtonThemeData(
        style: FilledButtonTheme.of(context).style
            ?.copyWith(animationDuration: Duration.zero),
      ),
      child: button,
    );
  }
}
