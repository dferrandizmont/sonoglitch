import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/app_theme.dart';
import '../../theme/fringe.dart';
import 'viewfinder_controls.dart';
import 'viewfinder_order.dart';

/// The digits of the self-timer, over the live picture.
///
/// It is drawn by the screen, so it is never part of the photo, and it takes
/// no touch: a pinch or a swipe goes through it to the preview. The digits
/// change with the chromatic fringe of the rest of the app; with reduced
/// motion they just change, and nothing scales or pulses.
class ViewfinderCountdown extends StatelessWidget {
  // The theme has no tokens for this overlay; keep them local, as the shutter
  // does with its own.
  static const _diameter = 132.0;
  static const _digitsSize = 64.0;
  static const _hintSize = 12.0;

  const ViewfinderCountdown({
    super.key,
    required this.remaining,
    required this.total,
  });

  /// The seconds that are left.
  final int remaining;

  /// The seconds the countdown started from.
  final int total;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // Touches go through to the preview.
    return IgnorePointer(
      child: Padding(
        // The hint wraps before it reaches the rail, on either side so the
        // digits stay centred, at any size of text.
        padding: const EdgeInsets.symmetric(
          horizontal: ViewfinderCameraRail.width + AppTheme.spaceSm,
        ),
        // A little above the middle, so the hint keeps clear of the controls
        // at the bottom on a short screen.
        child: Align(
          alignment: const Alignment(0, -0.25),
          // One label for the whole countdown: a screen reader says it when the
          // countdown starts and stays quiet at every tick.
          child: Semantics(
            key: const ValueKey('vf-countdown'),
            liveRegion: true,
            sortKey: ViewfinderOrder.countdown,
            label: l10n.viewfinderTimerCountdown(total),
            excludeSemantics: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: _diameter,
                  height: _diameter,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppTheme.scrim,
                    border: Border.all(
                      color: AppTheme.overlayEdge,
                      width: AppTheme.borderWidth,
                    ),
                  ),
                  child: FringeText(
                    '$remaining',
                    key: const ValueKey('vf-countdown-digits'),
                    value: remaining,
                    style: AppTheme.readout.copyWith(
                      fontSize: _digitsSize,
                      fontWeight: FontWeight.w300,
                      height: 1,
                    ),
                  ),
                ),
                const SizedBox(height: AppTheme.spaceSm),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppTheme.spaceSmMd,
                    vertical: AppTheme.spaceXs,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.scrimStrong,
                    borderRadius: BorderRadius.circular(AppTheme.radiusXs),
                  ),
                  child: Text(
                    l10n.viewfinderTimerCancelHint,
                    key: const ValueKey('vf-countdown-hint'),
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.bodySmall.copyWith(
                      color: AppTheme.textPrimary,
                      fontSize: _hintSize,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
