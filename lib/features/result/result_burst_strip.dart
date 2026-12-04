import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/app_theme.dart';
import '../../theme/micro_label.dart';
import 'capture_result.dart';
import 'result_style_strip.dart';

/// A horizontal selector with reduced-size originals in shutter order.
class ResultBurstStrip extends StatefulWidget {
  const ResultBurstStrip({
    super.key,
    required this.frames,
    required this.selected,
    required this.onSelect,
    this.onLoading,
  });

  final List<CaptureResult> frames;
  final int selected;
  final ValueChanged<int>? onSelect;
  final ValueChanged<Future<void>>? onLoading;

  @override
  State<ResultBurstStrip> createState() => _ResultBurstStripState();
}

class _ResultBurstStripState extends State<ResultBurstStrip> {
  static const _decodeSide = 144;
  final _images = <int, ui.Image>{};

  /// Frames whose small preview could not be read.
  final _failed = <int>{};

  @override
  void initState() {
    super.initState();
    _startLoading();
  }

  @override
  void didUpdateWidget(ResultBurstStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.frames, widget.frames)) return;
    _clear();
    _startLoading();
  }

  void _startLoading() {
    final work = _load(widget.frames);
    widget.onLoading?.call(work);
    unawaited(work);
  }

  Future<void> _load(List<CaptureResult> frames) async {
    for (var index = 0; index < frames.length; index++) {
      if (!mounted || !identical(frames, widget.frames)) return;
      final source = frames[index].source!;
      final scale = math.min(
        1.0,
        _decodeSide / math.max(source.width, source.height),
      );
      final ui.Image image;
      try {
        image = await source.decode(
          math.max(1, (source.width * scale).round()),
          math.max(1, (source.height * scale).round()),
        );
      } catch (_) {
        // Keep the frame selectable even if its small preview cannot be read.
        if (mounted && identical(frames, widget.frames)) {
          setState(() => _failed.add(index));
        }
        continue;
      }
      if (!mounted || !identical(frames, widget.frames)) {
        image.dispose();
        return;
      }
      setState(() => _images[index] = image);
    }
  }

  void _clear() {
    for (final image in _images.values) {
      image.dispose();
    }
    _images.clear();
    _failed.clear();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: l10n.burstFramesLabel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppTheme.spaceMd),
            child: ExcludeSemantics(child: MicroLabel(l10n.burstFramesLabel)),
          ),
          const SizedBox(height: AppTheme.spaceXs),
          SingleChildScrollView(
            key: const ValueKey('res-burst-strip'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: AppTheme.spaceMd),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var index = 0; index < widget.frames.length; index++) ...[
                  if (index > 0)
                    const SizedBox(width: AppTheme.spaceSm - AppTheme.space2xs),
                  ResultStyleTile(
                    key: ValueKey('res-burst-$index'),
                    name: '${index + 1}',
                    semanticLabel: l10n.burstFrameLabel(
                      index + 1,
                      widget.frames.length,
                    ),
                    selected: widget.selected == index,
                    image: _images[index],
                    placeholderIcon: _failed.contains(index)
                        ? Icons.image_not_supported_outlined
                        : Icons.image_outlined,
                    showSelectedMark: true,
                    onTap: widget.onSelect == null
                        ? null
                        : () => widget.onSelect!(index),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppTheme.spaceMd),
        ],
      ),
    );
  }
}

/// The line that says that some photos of the burst are missing.
///
/// It is a quiet card, not an error: the photos that were taken can still be
/// saved. It is announced once when it appears.
class ResultBurstNotice extends StatelessWidget {
  const ResultBurstNotice({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppTheme.spaceMd,
      0,
      AppTheme.spaceMd,
      AppTheme.spaceSm,
    ),
    child: Semantics(
      container: true,
      liveRegion: true,
      label: message,
      excludeSemantics: true,
      child: DecoratedBox(
        key: const ValueKey('res-burst-notice'),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          border: Border.all(
            color: AppTheme.outline,
            width: AppTheme.borderWidth,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppTheme.spaceSm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: AppTheme.space2xs),
                child: Icon(
                  Icons.info_outline,
                  size: AppTheme.buttonIconSize,
                  color: AppTheme.warm,
                ),
              ),
              const SizedBox(width: AppTheme.spaceSm),
              Expanded(
                child: Text(
                  message,
                  style: AppTheme.bodySmall.copyWith(
                    color: AppTheme.textPrimary,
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
