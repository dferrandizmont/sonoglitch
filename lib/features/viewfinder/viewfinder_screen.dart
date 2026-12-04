import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../../ambient/ambient_controller.dart';
import '../../ambient/context_sensors.dart';
import '../../camera/camera_controls.dart';
import '../../camera/camera_service.dart';
import '../../camera/volume_keys.dart';
import '../../debug/capture_metrics.dart';
import '../../debug/debug_log.dart';
import '../../debug/device_summary.dart';
import '../../debug/diagnostic_exporter.dart';
import '../../effects/animation_clock.dart';
import '../../effects/effect_view.dart';
import '../../export/export_service.dart';
import '../../features/import/imported_photo.dart';
import '../../features/import/photo_importer.dart';
import '../../features/import/photo_picker.dart';
import '../../features/result/capture_result.dart';
import '../../features/result/result_screen.dart';
import '../../features/settings/app_settings.dart';
import '../../features/styles/smart_pick.dart';
import '../../features/styles/style_controller.dart';
import '../../features/styles/style_copy.dart';
import '../../features/styles/style_sheet.dart';
import '../../l10n/app_localizations.dart';
import '../../routes.dart';
import '../../theme/app_theme.dart';
import 'capture_flash.dart';
import 'first_run_hint.dart';
import 'level_legend.dart';
import 'viewfinder_controller.dart';
import 'viewfinder_controls.dart';
import 'viewfinder_countdown.dart';
import 'viewfinder_diagnostics.dart';
import 'viewfinder_gestures.dart';
import 'viewfinder_grid.dart';
import 'viewfinder_order.dart';
import 'viewfinder_shutter.dart';

/// The camera screen: the live picture with the effect applied.
class ViewfinderScreen extends StatefulWidget {
  const ViewfinderScreen({
    super.key,
    required this.camera,
    required this.ambient,
    required this.styles,
    required this.settings,
    required this.export,
    required this.log,
    required this.exporter,
    required this.device,
    required this.capture,
    this.animationClock,
    this.volumeKeys,
    this.contextSensors = const ContextSensors(),
    this.photoPicker,
  });

  final ContextSensors contextSensors;

  /// Opens the gallery to import a photo; the system picker by default.
  final PhotoPicker? photoPicker;

  /// The camera and the live frames.
  final CameraService camera;

  /// The merged ambient state.
  final AmbientController ambient;

  /// The styles and the renderer.
  final StyleController styles;

  /// The switches.
  final AppSettings settings;

  /// Used to write the pictures.
  final ExportService export;

  /// The logger.
  final DebugLog log;

  /// Used to share the logs.
  final DiagnosticExporter exporter;

  /// What is known about the device.
  final DeviceSummary device;

  /// The timings of the last capture.
  final CaptureMetrics capture;

  /// The clock of the preview animation.
  ///
  /// Injected so tests can assert on the time without sleeping on a real
  /// stopwatch. A production [StopwatchAnimationClock] is used when this is
  /// null.
  final AnimationClock? animationClock;

  /// Hardware shutter input; the platform implementation is owned by the screen.
  final VolumeKeys? volumeKeys;

  @override
  State<ViewfinderScreen> createState() => _ViewfinderScreenState();
}

class _ViewfinderScreenState extends State<ViewfinderScreen>
    with WidgetsBindingObserver, TickerProviderStateMixin
    implements ViewfinderHost {
  late final ViewfinderController _controller;
  late final PhotoImporter _importer;

  /// The preview, the chosen style and the switches.
  late final Listenable _listenable;

  /// The flash that confirms the shot.
  ///
  /// It goes from white to transparent in a fraction of a second, so it
  /// never gets in the way of the preview.
  late final AnimationController _flash;

  /// The pulse of the ring around the shutter.
  ///
  /// It only runs while the moment mode is armed, so the camera is quiet
  /// when nothing is waiting for a peak.
  late final AnimationController _pulse;

  late final DebugTapGesture _tapGesture;

  Timer? _styleFeedbackTimer;
  String? _styleFeedback;
  String? _styleFeedbackStyleId;

  final _swipe = StyleSwipeGesture();
  final _pinch = PinchZoomGesture();
  int _pointersDown = 0;

  /// Whether a photo of the gallery is being picked or opened.
  bool _importing = false;

  /// Whether the zoom was just changed, so its readout stands out.
  bool _zoomHighlighted = false;
  Timer? _zoomHighlightTimer;

  @override
  void initState() {
    super.initState();
    final clock = widget.animationClock ?? StopwatchAnimationClock();
    WidgetsBinding.instance.addObserver(this);
    _flash = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 120),
    );
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    );
    _controller = ViewfinderController(
      camera: widget.camera,
      ambient: widget.ambient,
      styles: widget.styles,
      settings: widget.settings,
      capture: widget.capture,
      log: widget.log,
      host: this,
      clock: clock,
      contextSensors: widget.contextSensors,
      volumeKeys: widget.volumeKeys,
    )..initialize();
    _listenable = Listenable.merge([
      widget.camera.frame,
      widget.styles,
      widget.settings,
    ]);
    widget.styles.addListener(_invalidateStyleFeedback);
    _tapGesture = DebugTapGesture(
      onTripleTap: () => widget.settings.setDiagnosticsEnabled(
        !widget.settings.diagnosticsEnabled,
      ),
    );
    _importer = PhotoImporter(
      picker: widget.photoPicker ?? GalleryPhotoPicker(),
      log: widget.log,
    );
    _importing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_openImport(_importer.recover));
    });
  }

  @override
  void dispose() {
    _styleFeedbackTimer?.cancel();
    _zoomHighlightTimer?.cancel();
    _tapGesture.dispose();
    _controller.dispose();
    widget.styles.removeListener(_invalidateStyleFeedback);
    _flash.dispose();
    _pulse.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The status of the route tells whether another screen covers the
    // viewfinder. Asking for it here also makes the screen rebuild when the
    // status changes.
    _controller.didChangeVisibility(ModalRoute.isCurrentOf(context) ?? true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _controller.didChangeAppLifecycleState(state);
  }

  @override
  bool get routeIsCurrent => ModalRoute.of(context)?.isCurrent ?? true;

  @override
  String get cameraErrorMessage =>
      AppLocalizations.of(context).viewfinderCameraError;

  /// Whether the last press on the shutter asked for a burst; the screen
  /// only draws the burst while the camera is also capturing.
  bool _burstRequested = false;

  void _pressShutter() {
    _burstRequested = false;
    _controller.pressShutter();
  }

  void _pressBurst() {
    _burstRequested = true;
    // The first burst is the answer to the tip: it never shows again.
    unawaited(widget.settings.setBurstTipSeen(true));
    _controller.pressBurst();
  }

  @override
  void notify() {
    if (mounted) setState(() {});
  }

  @override
  void flashCapture() {
    _flash.duration = AppTheme.motionDuration(context, AppTheme.pressDuration);
    _flash.reverse(from: 1);
  }

  @override
  void syncMomentPulse(bool armed) {
    if (armed && !MediaQuery.disableAnimationsOf(context)) {
      if (!_pulse.isAnimating) _pulse.repeat(reverse: true);
    } else {
      _pulse.stop();
    }
  }

  @override
  Future<void> pushResult(CaptureResult result) async {
    await Navigator.of(context).pushNamed(Routes.result, arguments: result);
  }

  @override
  Future<void> pushBurstResult(
    List<CaptureResult> results, {
    required bool incomplete,
  }) async {
    Future<void>? closingWork;
    final route = MaterialPageRoute<void>(
      settings: const RouteSettings(name: Routes.result),
      builder: (context) => ResultScreen(
        result: results.first,
        burst: results,
        burstIncomplete: incomplete,
        export: widget.export,
        settings: widget.settings,
        log: widget.log,
        capture: widget.capture,
        onClosing: (work) => closingWork = work,
      ),
    );
    await Navigator.of(context).push(route);
    // The originals belong to the result through its reverse transition and
    // any reads that were already in flight when the screen was disposed.
    await route.completed;
    await closingWork;
  }

  void _onTap() => _tapGesture.register();

  // The raw pointers decide the swipe and the scale recognizer reads the
  // pinch. A swipe is measured from where the first finger went down and it
  // counts only when the last finger lifts and no second finger ever landed:
  // the recognizer may end its one-finger segment when a second finger lands,
  // which is too early to tell a swipe from the start of a pinch.
  void _pointerDown(PointerDownEvent event) {
    _pointersDown++;
    if (_pointersDown == 1) {
      _swipe.start(event.position);
      _pinch.start();
    } else {
      _swipe.markMultiTouch();
    }
  }

  void _pointerMove(PointerMoveEvent event) {
    if (_pointersDown == 1) _swipe.update(event.position);
  }

  void _pointerUp(PointerUpEvent event) {
    if (_pointersDown == 0) return;
    _pointersDown--;
    if (_pointersDown > 0) return;
    _swipe.update(event.position);
    final offset = _swipe.end(MediaQuery.sizeOf(context).width);
    if (offset != null) _selectRelative(offset);
  }

  void _pointerCancel(PointerCancelEvent event) {
    if (_pointersDown == 0) return;
    _pointersDown--;
    // The system took the gesture: it is not a swipe.
    _swipe.markMultiTouch();
  }

  void _startGesture(ScaleStartDetails details) => _tapGesture.cancel();

  void _updateGesture(ScaleUpdateDetails details) {
    final controls = widget.camera.controls.value;
    if (!controls.zoomAvailable) return;
    final zoom = _pinch.update(
      pointerCount: details.pointerCount,
      scale: details.scale,
      currentZoom: controls.zoom,
    );
    if (zoom == null) return;
    _controller.setZoom(zoom);
    _highlightZoom();
  }

  /// Makes the zoom readout stand out for a moment.
  void _highlightZoom() {
    _zoomHighlightTimer?.cancel();
    if (!_zoomHighlighted) setState(() => _zoomHighlighted = true);
    _zoomHighlightTimer = Timer(
      MediaQuery.disableAnimationsOf(context)
          ? AppTheme.styleFeedbackReducedDuration
          : AppTheme.styleFeedbackDuration,
      () {
        if (mounted) setState(() => _zoomHighlighted = false);
      },
    );
  }

  void _cycleZoom() {
    _controller.cycleZoom();
    _highlightZoom();
  }

  void _cycleTimer() {
    unawaited(widget.settings.setSelfTimer(widget.settings.selfTimer.next));
    unawaited(_selectionHaptic());
  }

  Future<void> _selectionHaptic() async {
    try {
      await HapticFeedback.selectionClick();
    } catch (error) {
      widget.log.warning('style', 'the haptic feedback did not work: $error');
    }
  }

  void _showStyleFeedback(String message) {
    _styleFeedbackTimer?.cancel();
    _styleFeedbackStyleId = widget.styles.style.id;
    setState(() => _styleFeedback = message);
    _styleFeedbackTimer = Timer(
      MediaQuery.disableAnimationsOf(context)
          ? AppTheme.styleFeedbackReducedDuration
          : AppTheme.styleFeedbackDuration,
      () {
        if (mounted) setState(() => _styleFeedback = null);
      },
    );
  }

  void _invalidateStyleFeedback() {
    if (_styleFeedback == null ||
        _styleFeedbackStyleId == widget.styles.style.id) {
      return;
    }
    _styleFeedbackTimer?.cancel();
    setState(() => _styleFeedback = null);
  }

  void _selectRelative(int offset) {
    unawaited(widget.styles.selectRelative(offset));
    _showSelectionFeedback();
    unawaited(_selectionHaptic());
  }

  void _showSelectionFeedback() {
    final style = widget.styles.style;
    _showStyleFeedback(
      '${style.name} - ${styleDescription(AppLocalizations.of(context), style.id)}',
    );
  }

  void _openStyles() {
    // Sampling stops under the sheet. Match the scene at opening, using one
    // fresh reading for both the choice and its explanation, even if values
    // change while the sheet is open (for example through manual controls).
    widget.ambient.tick();
    final openingAmbient = widget.ambient.value;
    final actions = StyleSheetActions(
      styles: widget.styles,
      ambient: widget.ambient,
    );
    unawaited(
      showStyleSheet(
        context,
        styles: widget.styles.styles,
        selectedStyleId: widget.styles.style.id,
        onSelect: (id) {
          unawaited(
            widget.styles.select(
              widget.styles.styles.firstWhere((style) => style.id == id),
            ),
          );
        },
        onRandom: () {
          // Selection is synchronous; renderer loading may finish later.
          unawaited(actions.random());
          _showSelectionFeedback();
        },
        onMatch: () {
          unawaited(
            widget.styles.select(
              pickStyle(openingAmbient, widget.styles.styles),
            ),
          );
          _showStyleFeedback(
            stylePickReason(
              AppLocalizations.of(context),
              openingAmbient,
              widget.styles.style.name,
            ),
          );
        },
      ),
    );
  }

  void _openSettings() {
    Navigator.of(context).pushNamed(Routes.settings);
  }

  /// Opens the gallery and, when a photo is chosen, the screen where it gets
  /// its effect. It does not use the camera, so it works with the shutter
  /// busy or the camera stopped; cancelling the picker changes nothing.
  Future<void> _importPhoto() async {
    if (_importing) return;
    setState(() => _importing = true);
    await _openImport(_importer.pick);
  }

  Future<void> _openImport(Future<ImportedPhoto?> Function() open) async {
    try {
      final photo = await open();
      if (photo == null) return;
      if (!mounted || !routeIsCurrent) {
        photo.dispose();
        return;
      }
      // The screen of the import owns the photo from here on.
      await Navigator.of(context)
          .pushNamed(Routes.importPhoto, arguments: photo);
    } on ImportException {
      if (mounted && routeIsCurrent) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context).importFailed)),
        );
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  /// Opens the sheet that explains how the app works.
  void _showLegend() {
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        sheetAnimationStyle: AnimationStyle(
          duration: AppTheme.motionDuration(context, AppTheme.sheetDuration),
          reverseDuration: AppTheme.motionDuration(
            context,
            AppTheme.sheetDuration,
          ),
        ),
        backgroundColor: AppTheme.surface,
        isScrollControlled: true,
        constraints: BoxConstraints(
          maxHeight:
              MediaQuery.sizeOf(context).height *
              AppTheme.styleSheetMaxHeightFactor,
        ),
        builder: (_) => const HowItWorksSheet(),
      ),
    );
  }

  /// Hides the tip of the first run.
  ///
  /// The tip is remembered, so it only comes back when the settings ask
  /// for it.
  void _dismissTip() {
    unawaited(widget.settings.setTipsSeen(true));
  }

  /// The line that says what the camera is doing, with a gap on each side.
  ///
  /// While the burst tip is unseen the gaps grow to make a 48 high region (the
  /// space under the shutter gives the same back, so nothing else is
  /// squeezed). When the tip is the line shown, the region is the target that
  /// dismisses it, and one button for a screen reader.
  Widget _statusRegion(
    AppLocalizations l10n, {
    required bool room,
    required bool visible,
    required bool showing,
  }) {
    final gap = AnimatedContainer(
      duration: AppTheme.motionDuration(context, AppTheme.pressDuration),
      curve: AppTheme.motionCurve,
      height: room ? AppTheme.spaceSmMd : AppTheme.spaceSm,
    );
    final tip = l10n.burstHint(CameraService.burstLength);
    final region = Column(
      children: [
        gap,
        ViewfinderStatusSlot(
          capturing: _controller.capturing,
          armed: _controller.momentArmed,
          burst: _burstRequested,
          burstShot: _controller.burstShot,
          burstTotal: CameraService.burstLength,
          hint: visible ? tip : null,
          dismissible: true,
          error:
              _controller.cameraError ??
              (_controller.captureFailed ? l10n.viewfinderCaptureError : null),
        ),
        gap,
      ],
    );
    if (!showing) return region;
    void dismiss() => widget.settings.setBurstTipSeen(true);
    return Semantics(
      container: true,
      sortKey: ViewfinderOrder.status,
      button: true,
      label: tip,
      hint: l10n.viewfinderTipDismiss,
      onTap: dismiss,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: dismiss,
        child: region,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // The request ends with the capture, or with the countdown it started.
    if (!_controller.capturing && !_controller.counting) {
      _burstRequested = false;
    }
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // The swipe and the pinch have no gesture for a screen reader: the
          // style and the zoom have their own buttons, and the style also has
          // two actions on the picture, where the swipe happens.
          Semantics(
            container: true,
            sortKey: ViewfinderOrder.preview,
            label: l10n.viewfinderPreviewLabel,
            customSemanticsActions: {
              CustomSemanticsAction(label: l10n.viewfinderNextStyle): () =>
                  _selectRelative(1),
              CustomSemanticsAction(label: l10n.viewfinderPrevStyle): () =>
                  _selectRelative(-1),
            },
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: _pointerDown,
              onPointerMove: _pointerMove,
              onPointerUp: _pointerUp,
              onPointerCancel: _pointerCancel,
              child: GestureDetector(
                key: const ValueKey('style-preview'),
                behavior: HitTestBehavior.opaque,
                // The triple tap of the diagnostics is not an action to announce.
                excludeFromSemantics: true,
                onTap: _onTap,
                onScaleStart: _startGesture,
                onScaleUpdate: _updateGesture,
                child: ListenableBuilder(
                  listenable: _listenable,
                  builder: (context, _) {
                    final renderer = widget.styles.renderer;
                    final image = widget.camera.frame.value;
                    _controller.setPreviewReady(
                      renderer != null && image != null,
                    );
                    if (renderer == null || image == null) {
                      return const ColoredBox(color: AppTheme.background);
                    }
                    return RepaintBoundary(
                      child: EffectView(
                        renderer: renderer,
                        image: image,
                        ambient: widget.ambient,
                        animationClock: _controller.clock,
                        active: _controller.previewActivity,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          // Above the preview and below every control; it is drawn by the
          // screen, so it can never end up in the photo.
          Positioned.fill(
            child: ListenableBuilder(
              listenable: widget.settings,
              builder: (context, _) => widget.settings.gridEnabled
                  ? const ViewfinderGrid(key: ValueKey('vf-grid'))
                  : const SizedBox.shrink(),
            ),
          ),
          Positioned.fill(child: CaptureFlash(opacity: _flash)),
          if (_controller.counting)
            Positioned.fill(
              child: ViewfinderCountdown(
                remaining: _controller.countdownRemaining ?? 0,
                total: _controller.countdownTotal,
              ),
            ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppTheme.spaceSm),
              child: ListenableBuilder(
                listenable: Listenable.merge([widget.settings, widget.styles]),
                builder: (context, _) => LayoutBuilder(
                  builder: (context, constraints) {
                    // The first-run hint takes priority. Expanded shrinks the
                    // scrollable diagnostics before any essential controls.
                    // The hint steps aside while the countdown runs: it would
                    // cover the digits on a short screen. It is not dismissed.
                    final hintVisible =
                        widget.settings.isLoaded &&
                        !widget.settings.tipsSeen &&
                        !_controller.counting;
                    // The burst tip is its own, one-time line: people who
                    // dismissed the first-run tip still get to read it. Its
                    // room is kept for as long as it is unseen, whatever the
                    // line says at the moment, so nothing moves in between.
                    final burstTipRoom =
                        widget.settings.isLoaded &&
                        !widget.settings.burstTipSeen &&
                        _controller.burstEnabled;
                    final burstTipVisible =
                        burstTipRoom && !_controller.counting;
                    // The line is the tip only while nothing else is said.
                    final burstTipShowing =
                        burstTipVisible &&
                        !_controller.capturing &&
                        !_controller.momentArmed &&
                        _controller.cameraError == null &&
                        !_controller.captureFailed;
                    final diagnosticsVisible =
                        widget.settings.diagnosticsEnabled &&
                        !_controller.counting;
                    return Column(
                      children: [
                        const SizedBox(height: AppTheme.spaceSm),
                        Semantics(
                          container: true,
                          sortKey: ViewfinderOrder.topRow,
                          child: ViewfinderTopRow(
                            ambient: widget.ambient,
                            onHelp: _showLegend,
                            onSettings: _openSettings,
                            onImport:
                                _importing ||
                                    _controller.capturing ||
                                    _controller.counting
                                ? null
                                : _importPhoto,
                          ),
                        ),
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, middleConstraints) {
                              // Keep a diagnostics control reachable inside
                              // its margin, padding and border when enabled.
                              final diagnosticsSpace = diagnosticsVisible
                                  ? (AppTheme.touchTarget +
                                            2 *
                                                (AppTheme.safeMargin +
                                                    AppTheme.spaceSm +
                                                    AppTheme.borderWidth))
                                        .clamp(
                                          0.0,
                                          middleConstraints.maxHeight / 3,
                                        )
                                  : 0.0;
                              return ValueListenableBuilder<CameraControls>(
                                valueListenable: widget.camera.controls,
                                builder: (context, controls, _) {
                                  // The transient lines keep clear of the rail
                                  // on both sides, so they stay centred.
                                  const railClearance =
                                      ViewfinderCameraRail.width +
                                      AppTheme.spaceSm;
                                  return Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      Column(
                                        children: [
                                          Expanded(
                                            child: ClipRect(
                                              child: diagnosticsVisible
                                                  ? Semantics(
                                                      container: true,
                                                      sortKey: ViewfinderOrder
                                                          .diagnostics,
                                                      child:
                                                          ViewfinderDiagnostics(
                                                            ambient:
                                                                widget.ambient,
                                                            metrics: widget
                                                                .camera
                                                                .metrics,
                                                            styleId: widget
                                                                .styles
                                                                .style
                                                                .id,
                                                            timings: widget
                                                                .capture
                                                                .value,
                                                            device:
                                                                widget.device,
                                                            log: widget.log,
                                                            exporter:
                                                                widget.exporter,
                                                          ),
                                                    )
                                                  : const SizedBox.expand(),
                                            ),
                                          ),
                                          // Bound the tip and transient feedback together;
                                          // diagnostics yield space before the controls.
                                          Padding(
                                            padding: EdgeInsets.symmetric(
                                              horizontal: railClearance,
                                            ),
                                            child: ConstrainedBox(
                                              constraints: BoxConstraints(
                                                maxHeight:
                                                    middleConstraints
                                                        .maxHeight -
                                                    diagnosticsSpace,
                                              ),
                                              child: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  ViewfinderStyleFeedback(
                                                    message: _styleFeedback,
                                                    styleId:
                                                        widget.styles.style.id,
                                                  ),
                                                  if (hintVisible)
                                                    Flexible(
                                                      child: Semantics(
                                                        container: true,
                                                        sortKey: ViewfinderOrder
                                                            .hint,
                                                        child: Padding(
                                                          padding:
                                                              const EdgeInsets.symmetric(
                                                                horizontal:
                                                                    AppTheme
                                                                        .spaceSm,
                                                                vertical:
                                                                    AppTheme
                                                                        .spaceSm,
                                                              ),
                                                          child: FirstRunHint(
                                                            key: const ValueKey(
                                                              'vf-hint',
                                                            ),
                                                            onDismiss:
                                                                _dismissTip,
                                                            onHelp: _showLegend,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      Positioned(
                                        right: 0,
                                        bottom: 0,
                                        child: Semantics(
                                          container: true,
                                          sortKey: ViewfinderOrder.rail,
                                          child: ViewfinderCameraRail(
                                            controls: controls,
                                            busy: _controller.capturing,
                                            zoomHighlighted: _zoomHighlighted,
                                            timer: widget.settings.selfTimer,
                                            timerLocked:
                                                _controller.capturing ||
                                                _controller.counting,
                                            onTorch: _controller.toggleTorch,
                                            onZoom: _cycleZoom,
                                            onTimer: _cycleTimer,
                                          ),
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              );
                            },
                          ),
                        ),
                        Semantics(
                          container: true,
                          sortKey: ViewfinderOrder.styleBar,
                          child: ViewfinderStyleBar(
                            name: widget.styles.style.name,
                            styleId: widget.styles.style.id,
                            index: widget.styles.styles.indexWhere(
                              (style) => style.id == widget.styles.style.id,
                            ),
                            count: widget.styles.styles.length,
                            onPrevious: () => _selectRelative(-1),
                            onNext: () => _selectRelative(1),
                            onChoose: _openStyles,
                          ),
                        ),
                        _statusRegion(
                          l10n,
                          room: burstTipRoom,
                          visible: burstTipVisible,
                          showing: burstTipShowing,
                        ),
                        Semantics(
                          container: true,
                          sortKey: ViewfinderOrder.shutterRow,
                          child: ViewfinderShutterRow(
                            armed: _controller.momentArmed,
                            busy: _controller.capturing,
                            counting: _controller.counting,
                            burstActive:
                                _burstRequested && _controller.capturing,
                            burstShot: _controller.burstShot,
                            pulse: _pulse,
                            onAutoShot: _controller.toggleMoment,
                            onShutter: _pressShutter,
                            onBurst: _controller.burstEnabled
                                ? _pressBurst
                                : null,
                            onFlip: _controller.flip,
                            shutterLabel: l10n.viewfinderShutterTooltip,
                            cancelLabel: l10n.viewfinderTimerCancel,
                          ),
                        ),
                        AnimatedContainer(
                          duration: AppTheme.motionDuration(
                            context,
                            AppTheme.pressDuration,
                          ),
                          curve: AppTheme.motionCurve,
                          height: burstTipRoom
                              ? AppTheme.spaceSm
                              : AppTheme.spaceMd,
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
