import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../ambient/ambient_controller.dart';
import '../../camera/camera_controls.dart';
import '../../features/settings/self_timer.dart';
import '../../l10n/app_localizations.dart';
import '../../theme/app_theme.dart';
import '../../theme/fringe.dart';
import 'level_legend.dart';
import 'viewfinder_order.dart';

/// The meters and the button that opens the settings.
class ViewfinderTopRow extends StatelessWidget {
  const ViewfinderTopRow({
    super.key,
    required this.ambient,
    required this.onHelp,
    required this.onSettings,
    this.onImport,
  });
  final AmbientController ambient;
  final VoidCallback onHelp;
  final VoidCallback onSettings;

  /// Opens the picker of the gallery; null while an import cannot start
  /// (the button stays and looks unavailable).
  final VoidCallback? onImport;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      LevelLegend(
        key: const ValueKey('vf-meters'),
        ambient: ambient,
        onExplain: onHelp,
      ),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ViewfinderOverlayButton(
            key: const ValueKey('vf-import'),
            icon: Icons.photo_library_outlined,
            label: AppLocalizations.of(context).viewfinderImportTooltip,
            onPressed: onImport,
          ),
          const SizedBox(width: AppTheme.spaceXs),
          ViewfinderOverlayButton(
            key: const ValueKey('vf-settings'),
            icon: Icons.settings_outlined,
            label: AppLocalizations.of(context).viewfinderSettingsTooltip,
            onPressed: onSettings,
          ),
        ],
      ),
    ],
  );
}

/// The rail that names the style and steps through the styles.
class ViewfinderStyleBar extends StatelessWidget {
  const ViewfinderStyleBar({
    super.key,
    required this.name,
    required this.styleId,
    required this.index,
    required this.count,
    required this.onPrevious,
    required this.onNext,
    required this.onChoose,
  });
  final String name;
  final String styleId;
  final int index;
  final int count;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final radius = BorderRadius.circular(AppTheme.radiusSm);
    // With the largest text on a narrow screen the name, the position and the
    // arrows no longer fit on one line: the position goes under the name and
    // the bar grows, so the whole name is always shown.
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    final nameText = FittedBox(
      fit: BoxFit.scaleDown,
      child: FringeText(
        name.toUpperCase(),
        value: ValueKey(styleId),
        style: AppTheme.micro.copyWith(
          color: AppTheme.textPrimary,
          fontSize: AppTheme.styleNameFontSize,
        ),
      ),
    );
    final positionText = Text(
      '${(index + 1).toString().padLeft(2, '0')}/${count.toString().padLeft(2, '0')}',
      style: AppTheme.readoutSmall.copyWith(color: AppTheme.textSecondary),
      // The position repeats what the list already says: it grows with the
      // text, but not so much that the bar takes the room of the controls.
      textScaler: MediaQuery.textScalerOf(context)
          .clamp(maxScaleFactor: AppTheme.positionMaxTextScale),
    );
    const chooseIcon = Icon(
      Icons.unfold_more,
      size: AppTheme.meterIconSize,
      color: AppTheme.textSecondary,
    );
    return Center(
      child: Container(
        height: largeText ? null : AppTheme.styleBarHeight,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: AppTheme.scrimStrong,
          borderRadius: radius,
          // A foreground border does not subtract space from the 48 dp targets.
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(
            color: AppTheme.overlayEdge,
            width: AppTheme.borderWidth,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              key: const ValueKey('vf-style-prev'),
              dimension: AppTheme.touchTarget,
              child: ViewfinderPressTarget(
                label: l10n.viewfinderPrevStyle,
                onPressed: onPrevious,
                builder: (_, pressed) => _railFace(
                  pressed: pressed,
                  child: const Icon(
                    Icons.chevron_left,
                    size: AppTheme.overlayIconSize,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ),
            ),
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: AppTheme.touchTarget,
                  maxWidth: AppTheme.stylePillMaxWidth,
                ),
                child: ConstrainedBox(
                  key: const ValueKey('vf-style-bar'),
                  constraints: const BoxConstraints(
                    minHeight: AppTheme.styleBarHeight,
                  ),
                  child: ViewfinderPressTarget(
                    label: l10n.viewfinderStyleButton(name),
                    onPressed: onChoose,
                    builder: (_, pressed) => _railFace(
                      pressed: pressed,
                      child: largeText
                          ? Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppTheme.spaceSm,
                                vertical: AppTheme.space2xs,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  nameText,
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      positionText,
                                      const SizedBox(width: AppTheme.spaceXs),
                                      chooseIcon,
                                    ],
                                  ),
                                ],
                              ),
                            )
                          : SizedBox(
                              height: AppTheme.styleBarHeight,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Positioned.fill(
                                    top: AppTheme.spaceSmMd,
                                    bottom: AppTheme.spaceSmMd,
                                    child: const DecoratedBox(
                                      decoration: BoxDecoration(
                                        border: Border.symmetric(
                                          vertical: BorderSide(
                                            color: AppTheme.overlayEdge,
                                            width: AppTheme.borderWidth,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: AppTheme.spaceSmMd,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Flexible(child: nameText),
                                        const SizedBox(
                                          width:
                                              AppTheme.spaceXs +
                                              AppTheme.space2xs,
                                        ),
                                        positionText,
                                        const SizedBox(width: AppTheme.spaceXs),
                                        chooseIcon,
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox.square(
              key: const ValueKey('vf-style-next'),
              dimension: AppTheme.touchTarget,
              child: ViewfinderPressTarget(
                label: l10n.viewfinderNextStyle,
                onPressed: onNext,
                builder: (_, pressed) => _railFace(
                  pressed: pressed,
                  child: const Icon(
                    Icons.chevron_right,
                    size: AppTheme.overlayIconSize,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _railFace({required bool pressed, required Widget child}) =>
      ColoredBox(
        color: pressed ? AppTheme.pressedOverlay : Colors.transparent,
        child: Center(child: child),
      );
}

/// The line that says what the camera is doing.
class ViewfinderStatusSlot extends StatelessWidget {
  const ViewfinderStatusSlot({
    super.key,
    required this.capturing,
    required this.armed,
    this.error,
    this.burst = false,
    this.burstShot = 0,
    this.burstTotal = 4,
    this.dismissible = false,
    this.hint,
  });
  final bool capturing;
  final bool armed;

  /// Whether the photo being taken is a burst.
  final bool burst;

  /// The photo of the burst being taken, and how many there are.
  final int burstShot;
  final int burstTotal;

  /// Whether the tip, when it is the line shown, can be dismissed: it then
  /// carries a close mark. The screen owns the target and its semantics.
  final bool dismissible;

  /// A quiet tip for when nothing else is said; it is not announced.
  final String? hint;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final label =
        error ??
        (capturing
            ? (burst
                  ? (burstShot > 0
                        ? l10n.burstTakingCount(burstShot, burstTotal)
                        : l10n.burstTaking)
                  : l10n.viewfinderCapturing)
            : armed
            ? l10n.viewfinderMomentArmed
            : hint);
    final tip = error == null && !capturing && !armed && hint != null;
    return SizedBox(
      key: const ValueKey('vf-status'),
      height: AppTheme.statusSlotHeight,
      width: double.infinity,
      child: label == null
          ? null
          : Center(
              child: Semantics(
                liveRegion: !tip,
                sortKey: ViewfinderOrder.status,
                child: Container(
                  key: const ValueKey('vf-status-tag'),
                  height: AppTheme.statusSlotHeight,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppTheme.spaceSm,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.scrimStrong,
                    borderRadius: BorderRadius.circular(AppTheme.radiusXs),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (tip)
                        const Icon(
                          Icons.burst_mode_outlined,
                          size: AppTheme.buttonIconSize,
                          color: AppTheme.accent,
                        )
                      else
                        _StatusLed(
                          blinking: capturing && error == null,
                          color: error != null
                              ? AppTheme.danger
                              : capturing
                              ? AppTheme.warm
                              : AppTheme.accent,
                        ),
                      const SizedBox(
                        width: AppTheme.spaceXs + AppTheme.space2xs,
                      ),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.bodySmall.copyWith(
                            color: AppTheme.textPrimary,
                            fontSize: AppTheme.statusFontSize,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      if (tip && dismissible) ...[
                        const SizedBox(width: AppTheme.spaceSm),
                        const ExcludeSemantics(
                          child: Icon(
                            Icons.close,
                            size: AppTheme.legendIconSize,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

/// The capture LED has one on/off cycle per second; errors stay steadily lit.
class _StatusLed extends StatefulWidget {
  const _StatusLed({required this.color, required this.blinking});
  final Color color;
  final bool blinking;

  @override
  State<_StatusLed> createState() => _StatusLedState();
}

class _StatusLedState extends State<_StatusLed>
    with SingleTickerProviderStateMixin {
  late final AnimationController _blink = AnimationController(vsync: this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncBlink();
  }

  @override
  void didUpdateWidget(_StatusLed oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncBlink();
  }

  void _syncBlink() {
    final duration = AppTheme.motionDuration(
      context,
      const Duration(seconds: 1),
    );
    if (widget.blinking && duration != Duration.zero) {
      _blink.duration = duration;
      if (!_blink.isAnimating) _blink.repeat();
    } else {
      _blink.stop();
      _blink.value = 0;
    }
  }

  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _blink,
    child: SizedBox.square(
      key: const ValueKey('vf-status-led'),
      dimension: AppTheme.spaceXs + AppTheme.space2xs,
      child: ColoredBox(color: widget.color),
    ),
    builder: (_, child) =>
        Opacity(opacity: _blink.value < 0.5 ? 1 : 0, child: child),
  );
}

/// The transient line that names the style that was chosen.
class ViewfinderStyleFeedback extends StatelessWidget {
  const ViewfinderStyleFeedback({
    super.key,
    required this.message,
    required this.styleId,
  });

  /// The line to show, null when nothing was chosen recently.
  final String? message;

  /// The style that the line belongs to.
  final String styleId;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnimatedSwitcher(
      key: ValueKey(styleId),
      duration: AppTheme.motionDuration(
        context,
        AppTheme.feedbackTransitionDuration,
      ),
      child: message == null
          ? const SizedBox.shrink()
          : Semantics(
              key: ValueKey(message),
              liveRegion: true,
              sortKey: ViewfinderOrder.styleFeedback,
              child: Container(
                key: const ValueKey('style-feedback'),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppTheme.spaceSmMd,
                  vertical: AppTheme.spaceSm,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.scrimStrong,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                ),
                child: Text(
                  message!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.body.copyWith(fontWeight: FontWeight.w500),
                ),
              ),
            ),
    ),
  );
}

/// The torch, the zoom and the self-timer, stacked on the side of the
/// viewfinder.
///
/// The torch and the zoom only exist when the open camera has what they
/// drive: the front camera has no torch, and a camera that cannot zoom has no
/// zoom button. The self-timer belongs to the shutter, so every camera has it.
class ViewfinderCameraRail extends StatelessWidget {
  const ViewfinderCameraRail({
    super.key,
    required this.controls,
    required this.busy,
    required this.zoomHighlighted,
    required this.timer,
    required this.timerLocked,
    required this.onTorch,
    required this.onZoom,
    required this.onTimer,
  });

  /// What the open camera offers and how it is set.
  final CameraControls controls;

  /// Whether a photo is being taken, which locks the torch.
  final bool busy;

  /// Whether the zoom was just changed, so its readout stands out.
  final bool zoomHighlighted;

  /// The self-timer that the shutter uses.
  final SelfTimer timer;

  /// Whether the timer cannot be changed now: a photo is being taken or the
  /// countdown is running.
  final bool timerLocked;
  final VoidCallback onTorch;
  final VoidCallback onZoom;
  final VoidCallback onTimer;

  /// The width the rail takes, so the transient lines can keep clear of it.
  static const double width = AppTheme.touchTarget;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final buttons = <Widget>[
      if (controls.torchAvailable)
        Semantics(
          toggled: controls.torchOn,
          child: ViewfinderOverlayButton(
            key: const ValueKey('vf-torch'),
            icon: controls.torchOn ? Icons.flashlight_on : Icons.flashlight_off,
            label: l10n.viewfinderTorchTooltip,
            onPressed: busy ? null : onTorch,
            selected: controls.torchOn,
          ),
        ),
      if (controls.zoomAvailable)
        ViewfinderZoomButton(
          key: const ValueKey('vf-zoom'),
          zoom: controls.zoom,
          nextZoom: controls.nextQuickZoom,
          highlighted: zoomHighlighted,
          onPressed: onZoom,
        ),
      ViewfinderTimerButton(
        key: const ValueKey('vf-timer'),
        timer: timer,
        onPressed: timerLocked ? null : onTimer,
      ),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < buttons.length; i++) ...[
          if (i > 0) const SizedBox(height: AppTheme.spaceSm),
          buttons[i],
        ],
      ],
    );
  }
}

/// The words that name a self-timer setting inside a sentence.
String selfTimerName(AppLocalizations l10n, SelfTimer timer) => timer.isOn
    ? l10n.viewfinderTimerSeconds(timer.seconds)
    : l10n.viewfinderTimerOff;

/// The self-timer: an icon that says whether it is on, and its delay.
///
/// A tap steps through off, 3 s and 10 s. It is lit with the accent while a
/// delay is set, so it is not mistaken for the torch, which fills its square.
class ViewfinderTimerButton extends StatelessWidget {
  const ViewfinderTimerButton({
    super.key,
    required this.timer,
    required this.onPressed,
  });
  final SelfTimer timer;

  /// Null while the timer cannot be changed.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final side = AppTheme.touchTarget - AppTheme.spaceXs;
    final locked = onPressed == null;
    final color = locked
        ? AppTheme.textTertiary
        : timer.isOn
        ? AppTheme.accent
        : AppTheme.textPrimary;
    // The accent has 3.3:1 over a white scene: enough for the icon and the
    // border, not for the figure, which stays white.
    final textColor = locked ? AppTheme.textTertiary : AppTheme.textPrimary;
    return SizedBox.square(
      dimension: AppTheme.touchTarget,
      child: ViewfinderPressTarget(
        label: l10n.viewfinderTimerTooltip(
          selfTimerName(l10n, timer),
          selfTimerName(l10n, timer.next),
        ),
        onPressed: onPressed,
        builder: (context, pressed) => Center(
          child: AnimatedContainer(
            duration: AppTheme.motionDuration(context, AppTheme.pressDuration),
            curve: AppTheme.motionCurve,
            width: side,
            height: side,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppTheme.scrim,
              borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              border: Border.all(
                color: timer.isOn && !locked
                    ? AppTheme.accent
                    : AppTheme.overlayEdge,
                width: AppTheme.borderWidth,
              ),
            ),
            foregroundDecoration: pressed
                ? BoxDecoration(
                    color: AppTheme.pressedOverlay,
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  )
                : null,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.timer_outlined,
                    size: AppTheme.meterIconSize,
                    color: color,
                  ),
                  Text(
                    '${timer.seconds}s',
                    key: const ValueKey('vf-timer-value'),
                    maxLines: 1,
                    style: AppTheme.readoutSmall.copyWith(
                      color: textColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The readout of the zoom, and the way to change it without pinching.
///
/// It shows the zoom factor all the time, stands out while the zoom changes
/// and a tap on it jumps between 1× and 2×.
class ViewfinderZoomButton extends StatelessWidget {
  const ViewfinderZoomButton({
    super.key,
    required this.zoom,
    required this.nextZoom,
    required this.highlighted,
    required this.onPressed,
  });
  final double zoom;

  /// Where a tap takes the zoom, spoken in the label.
  final double nextZoom;
  final bool highlighted;
  final VoidCallback onPressed;

  /// The zoom as the user reads it, like 2.0× or 2,0×.
  static String format(BuildContext context, double zoom) {
    final number = NumberFormat.decimalPatternDigits(
      locale: Localizations.localeOf(context).toString(),
      decimalDigits: 1,
    ).format(zoom);
    return '$number×';
  }

  @override
  Widget build(BuildContext context) {
    final text = format(context, zoom);
    final side = AppTheme.touchTarget - AppTheme.spaceXs;
    return SizedBox.square(
      dimension: AppTheme.touchTarget,
      child: ViewfinderPressTarget(
        label: AppLocalizations.of(context)
            .viewfinderZoomTooltip(text, format(context, nextZoom)),
        onPressed: onPressed,
        builder: (context, pressed) => Center(
          child: AnimatedContainer(
            duration: AppTheme.motionDuration(context, AppTheme.pressDuration),
            curve: AppTheme.motionCurve,
            width: side,
            height: side,
            padding: const EdgeInsets.symmetric(horizontal: AppTheme.spaceXs),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppTheme.scrim,
              borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              border: Border.all(
                color: highlighted ? AppTheme.accent : AppTheme.overlayEdge,
                width: AppTheme.borderWidth,
              ),
            ),
            foregroundDecoration: pressed
                ? BoxDecoration(
                    color: AppTheme.pressedOverlay,
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  )
                : null,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                text,
                maxLines: 1,
                style: AppTheme.readout.copyWith(
                  fontSize: AppTheme.controlFontSize - 1,
                  // The border says "changed"; the accent is too pale as text
                  // over a white scene.
                  color: AppTheme.textPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A button of the overlay, over the live picture.
class ViewfinderOverlayButton extends StatelessWidget {
  const ViewfinderOverlayButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.selected = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool selected;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: AppTheme.touchTarget,
    child: ViewfinderPressTarget(
      label: label,
      onPressed: onPressed,
      builder: (context, pressed) => Center(
        child: AnimatedContainer(
          duration: AppTheme.motionDuration(context, AppTheme.pressDuration),
          curve: AppTheme.motionCurve,
          width: AppTheme.touchTarget - AppTheme.spaceXs,
          height: AppTheme.touchTarget - AppTheme.spaceXs,
          decoration: BoxDecoration(
            color: selected ? AppTheme.accent : AppTheme.scrim,
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
            border: selected
                ? null
                : Border.all(
                    color: AppTheme.overlayEdge,
                    width: AppTheme.borderWidth,
                  ),
          ),
          foregroundDecoration: pressed
              ? BoxDecoration(
                  color: AppTheme.pressedOverlay,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                )
              : null,
          child: Icon(
            icon,
            size: AppTheme.overlayIconSize,
            color: onPressed == null
                ? AppTheme.textTertiary
                : selected
                ? AppTheme.onAccent
                : AppTheme.textPrimary,
          ),
        ),
      ),
    ),
  );
}

/// Shared accessible hit area. Its visual child can be smaller than the target.
class ViewfinderPressTarget extends StatefulWidget {
  const ViewfinderPressTarget({
    super.key,
    required this.label,
    required this.onPressed,
    required this.builder,
    this.onLongPress,
    this.longPressAction,
    this.enabled,
    this.circularFocus = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final CustomSemanticsAction? longPressAction;
  final Widget Function(BuildContext context, bool pressed) builder;
  final bool? enabled;
  final bool circularFocus;

  @override
  State<ViewfinderPressTarget> createState() => _PressTargetState();
}

class _PressTargetState extends State<ViewfinderPressTarget> {
  bool _pressed = false;
  bool _focused = false;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) => FocusableActionDetector(
    enabled: widget.onPressed != null,
    includeFocusSemantics: false,
    onShowFocusHighlight: (value) {
      if (_focused != value) setState(() => _focused = value);
    },
    shortcuts: const {
      SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
      SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
      SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
    },
    actions: {
      ActivateIntent: CallbackAction<ActivateIntent>(
        onInvoke: (_) {
          widget.onPressed?.call();
          return null;
        },
      ),
    },
    child: Semantics(
      button: true,
      enabled: widget.enabled ?? (widget.onPressed == null ? false : null),
      label: widget.label,
      onTap: widget.onPressed,
      customSemanticsActions: switch ((
        widget.longPressAction,
        widget.onLongPress,
      )) {
        (final action?, final invoke?) => {action: invoke},
        _ => null,
      },
      excludeSemantics: true,
      child: Tooltip(
        message: widget.label,
        triggerMode: widget.onLongPress == null
            ? null
            : TooltipTriggerMode.manual,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: widget.onPressed,
          onLongPress: widget.onLongPress,
          onTapDown: widget.onPressed == null ? null : (_) => _setPressed(true),
          onTapUp: widget.onPressed == null ? null : (_) => _setPressed(false),
          onTapCancel: () => _setPressed(false),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              shape: widget.circularFocus
                  ? BoxShape.circle
                  : BoxShape.rectangle,
              borderRadius: widget.circularFocus
                  ? null
                  : BorderRadius.circular(AppTheme.radiusSm),
              color: _focused ? AppTheme.focusOverlay : null,
              border: _focused
                  ? Border.all(
                      color: AppTheme.accent,
                      width: AppTheme.borderWidth,
                    )
                  : null,
            ),
            child: widget.builder(context, _pressed),
          ),
        ),
      ),
    ),
  );
}
