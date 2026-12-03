import 'package:flutter/semantics.dart';

/// The order in which a screen reader walks the viewfinder.
///
/// The controls sit on top of the picture and the geometry order of the
/// platform mixes the rail, the style bar and the shutter row, so every group
/// says where it goes: what is announced first, then the top row, the tip, the
/// rail on the side, the style bar, the status line, the shutter row and,
/// last, the picture itself.
abstract final class ViewfinderOrder {
  /// The countdown: it is a live region and speaks on its own, but it comes
  /// first if the reader is moved to it.
  static const countdown = OrdinalSortKey(0);

  /// The meters, the import button and the settings button.
  static const topRow = OrdinalSortKey(1);

  /// The tip of the first run.
  static const hint = OrdinalSortKey(2);

  /// The line that names the style that was chosen.
  static const styleFeedback = OrdinalSortKey(3);

  /// The diagnostics panel.
  static const diagnostics = OrdinalSortKey(4);

  /// The torch, the zoom and the self-timer.
  static const rail = OrdinalSortKey(5);

  /// Previous style, the style name and next style.
  static const styleBar = OrdinalSortKey(6);

  /// What the camera is doing.
  static const status = OrdinalSortKey(7);

  /// The auto shot, the shutter and the flip.
  static const shutterRow = OrdinalSortKey(8);

  /// The live picture, with the actions that replace its swipe.
  static const preview = OrdinalSortKey(9);
}
