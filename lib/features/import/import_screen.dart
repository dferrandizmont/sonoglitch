import 'package:flutter/material.dart';

import '../../debug/debug_log.dart';
import '../../effects/style_definition.dart';
import '../../l10n/app_localizations.dart';
import '../../routes.dart';
import '../../theme/app_theme.dart';
import '../../theme/glitch_loader.dart';
import '../../theme/micro_label.dart';
import '../result/result_selector_chip.dart';
import '../result/result_style_stills.dart';
import '../settings/app_settings.dart';
import 'import_editor.dart';
import 'imported_photo.dart';

/// Where a photo of the gallery gets its effect.
///
/// The three controls mean what they mean in the viewfinder. They are set by
/// hand, starting at the brightness of the photo for the light and at zero for
/// the noise and the movement, and the preview follows them. Apply fixes the
/// values like a shutter and opens the result, which exports exactly what was
/// fixed.
class ImportScreen extends StatefulWidget {
  const ImportScreen({
    super.key,
    required this.photo,
    required this.settings,
    required this.log,
    this.styleStills,
    this.styleId,
  });

  /// The photo. The screen owns it and releases it when it closes.
  final ImportedPhoto photo;

  /// The switches; the quality of the export comes from them.
  final AppSettings settings;

  /// The logger.
  final DebugLog log;

  /// Draws the photo in the styles; the shaders of the app by default.
  ///
  /// Exposed for platform-free tests, which cannot compile shaders.
  final StyleStills? styleStills;

  /// The style the screen starts with; the first of the app by default.
  final String? styleId;

  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends State<ImportScreen> {
  late final StyleStills _stills;
  late final bool _ownsStills;
  late final ImportEditor _editor;
  bool _applying = false;

  /// The most of the body that the controls may take before they scroll.
  static const double _controlsShare = 0.62;

  @override
  void initState() {
    super.initState();
    _ownsStills = widget.styleStills == null;
    _stills = widget.styleStills ?? ShaderStyleStills();
    _editor = ImportEditor(
      photo: widget.photo,
      stills: _stills,
      log: widget.log,
      styleId: widget.styleId,
    );
  }

  @override
  void dispose() {
    _editor.dispose();
    if (_ownsStills) _stills.dispose();
    widget.photo.dispose();
    super.dispose();
  }

  Future<void> _apply() async {
    if (_applying || !_editor.canApply) return;
    setState(() => _applying = true);
    try {
      final result = _editor.freeze(quality: widget.settings.exportQuality);
      await Navigator.of(context).pushNamed(Routes.result, arguments: result);
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Text(l10n.importTitle),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: ListenableBuilder(
        listenable: _editor,
        builder: (context, _) => LayoutBuilder(
          builder: (context, constraints) => Column(
            children: [
              // The controls take what they need, up to a share of the
              // screen, and the photo gets the rest.
              Expanded(
                child: _Preview(
                  editor: _editor,
                  label: l10n.importPreviewLabel,
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: constraints.maxHeight * _controlsShare,
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppTheme.spaceMd,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: AppTheme.spaceSm),
                      Text(
                        l10n.importHint,
                        key: const ValueKey('import-hint'),
                        style: AppTheme.bodySmall,
                      ),
                      const SizedBox(height: AppTheme.spaceXs),
                      ImportLevelSlider(
                        key: const ValueKey('import-noise'),
                        label: l10n.levelNoise,
                        color: AppTheme.accent,
                        value: _editor.noise,
                        onChanged: _editor.setNoise,
                      ),
                      ImportLevelSlider(
                        key: const ValueKey('import-light'),
                        label: l10n.levelLight,
                        color: AppTheme.warm,
                        value: _editor.light,
                        onChanged: _editor.setLight,
                      ),
                      ImportLevelSlider(
                        key: const ValueKey('import-motion'),
                        label: l10n.levelMotion,
                        color: AppTheme.signalCyan,
                        value: _editor.motion,
                        onChanged: _editor.setMotion,
                      ),
                      const SizedBox(height: AppTheme.spaceSm),
                      MicroLabel(l10n.resultStyleLabel, header: true),
                      const SizedBox(height: AppTheme.spaceXs),
                      _StyleChips(
                        selectedId: _editor.style.id,
                        onSelect: _editor.selectStyle,
                      ),
                      const SizedBox(height: AppTheme.spaceMd),
                    ],
                  ),
                ),
              ),
              _ApplyBar(
                label: l10n.importApply,
                onPressed: _applying || !_editor.canApply ? null : _apply,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The photo with the effect; the plain photo until the first one is drawn.
class _Preview extends StatelessWidget {
  const _Preview({required this.editor, required this.label});

  final ImportEditor editor;
  final String label;

  @override
  Widget build(BuildContext context) {
    if (editor.renderFailed) {
      final l10n = AppLocalizations.of(context);
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppTheme.spaceSm),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  l10n.importPreviewFailed,
                  textAlign: TextAlign.center,
                ),
              ),
              TextButton(
                onPressed: editor.retryPreview,
                child: Text(l10n.importPreviewRetry),
              ),
            ],
          ),
        ),
      );
    }
    final drawn = editor.drawn;
    return Padding(
      padding: const EdgeInsets.all(AppTheme.spaceSm),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Semantics(
            image: true,
            label: label,
            child: RawImage(
              key: const ValueKey('import-preview'),
              image: drawn ?? editor.photo.preview,
              fit: BoxFit.contain,
              width: double.infinity,
              height: double.infinity,
              filterQuality: FilterQuality.medium,
            ),
          ),
          if (editor.rendering)
            IgnorePointer(
              child: Container(
                padding: const EdgeInsets.all(AppTheme.spaceMd),
                decoration: BoxDecoration(
                  color: AppTheme.background.withValues(alpha: .82),
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                ),
                child: const GlitchLoader(),
              ),
            ),
        ],
      ),
    );
  }
}

/// One of the three controls: its name, a slider and its value as a percent.
///
/// The dot and the track use the colour the control has in the meters of the
/// viewfinder and in the readings of the result.
class ImportLevelSlider extends StatefulWidget {
  const ImportLevelSlider({
    super.key,
    required this.label,
    required this.color,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final Color color;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  State<ImportLevelSlider> createState() => _ImportLevelSliderState();
}

class _ImportLevelSliderState extends State<ImportLevelSlider> {
  /// The width of the name, shrunk with its text when a language needs more.
  static const double _nameWidth = 88;

  /// The focus of the slider: the node that a reader sees says when it has it.
  final _focus = FocusNode(debugLabel: 'import level slider');

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  String get label => widget.label;
  double get value => widget.value;
  Color get color => widget.color;
  ValueChanged<double> get onChanged => widget.onChanged;

  /// What a screen reader adds or takes away with one step.
  ///
  /// The slider moves by one percent, which is right for a finger and too
  /// slow for a swipe: a hundred swipes to cross the range.
  static const double _readerStep = 0.05;

  /// The value one reader step away, on the grid of the slider.
  double _stepped(double delta) =>
      ((value + delta) * 100).round().clamp(0, 100) / 100;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    String percent(double level) =>
        l10n.importLevelValue((level * 100).round());
    final valueStyle = AppTheme.readoutSmall.copyWith(
      color: AppTheme.textSecondary,
    );
    // One node says the name, the value and the two steps: the name and the
    // percent that the row also draws would be read a second time.
    return ListenableBuilder(
      listenable: _focus,
      builder: (context, child) => Semantics(
        container: true,
        slider: true,
        // The slider below keeps its keyboard focus, but its own node is hidden:
        // this one says when the slider has it.
        focusable: true,
        focused: _focus.hasFocus,
        onFocus: _focus.requestFocus,
        label: label,
        value: percent(value),
        increasedValue: percent(_stepped(_readerStep)),
        decreasedValue: percent(_stepped(-_readerStep)),
        onIncrease: value >= 1 ? null : () => onChanged(_stepped(_readerStep)),
        onDecrease: value <= 0 ? null : () => onChanged(_stepped(-_readerStep)),
        excludeSemantics: true,
        child: child,
      ),
      child: SizedBox(
        height: AppTheme.touchTarget,
        child: Row(
          children: [
            SizedBox.square(
              dimension: AppTheme.spaceXs,
              child: ColoredBox(color: color),
            ),
            const SizedBox(width: AppTheme.spaceSm),
            SizedBox(
              width: _nameWidth,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: MicroLabel(label),
              ),
            ),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: AppTheme.meterBarThickness,
                  activeTrackColor: color,
                  inactiveTrackColor: AppTheme.edge,
                  thumbColor: color,
                  overlayColor: color.withValues(alpha: .16),
                  trackShape: const RectangularSliderTrackShape(),
                  tickMarkShape: SliderTickMarkShape.noTickMark,
                  valueIndicatorShape: SliderComponentShape.noOverlay,
                ),
                child: Slider(
                  focusNode: _focus,
                  value: value,
                  divisions: 100,
                  onChanged: onChanged,
                  semanticFormatterCallback: percent,
                ),
              ),
            ),
            // The column is as wide as the longest value, `100 %` in Spanish, at
            // the size of the text: the slider never moves while it is dragged
            // and the value is never cut.
            Padding(
              padding: const EdgeInsets.only(left: AppTheme.spaceSm),
              child: Stack(
                alignment: AlignmentDirectional.centerEnd,
                children: [
                  Visibility(
                    visible: false,
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: Text(
                      percent(1),
                      maxLines: 1,
                      softWrap: false,
                      style: valueStyle,
                    ),
                  ),
                  Text(
                    percent(value),
                    maxLines: 1,
                    softWrap: false,
                    textAlign: TextAlign.end,
                    style: valueStyle,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The styles of the app as a row of chips; the photo is drawn at once.
class _StyleChips extends StatelessWidget {
  const _StyleChips({required this.selectedId, required this.onSelect});

  final String selectedId;
  final ValueChanged<StyleDefinition> onSelect;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    key: const ValueKey('import-styles'),
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (var index = 0; index < kStyles.length; index++) ...[
          if (index > 0)
            const SizedBox(width: AppTheme.spaceSm - AppTheme.space2xs),
          ResultSelectorChip(
            key: ValueKey('import-style-${kStyles[index].id}'),
            label: kStyles[index].name,
            selected: kStyles[index].id == selectedId,
            onTap: () => onSelect(kStyles[index]),
          ),
        ],
      ],
    ),
  );
}

/// The bar with the one button that fixes the values and makes the photo.
class _ApplyBar extends StatelessWidget {
  const _ApplyBar({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      border: Border(
        top: BorderSide(color: AppTheme.outline, width: AppTheme.borderWidth),
      ),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(AppTheme.spaceMd),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton(
            key: const ValueKey('import-apply'),
            onPressed: onPressed,
            style: FilledButton.styleFrom(
              minimumSize: const Size.square(AppTheme.touchTarget),
              tapTargetSize: MaterialTapTargetSize.padded,
            ),
            child: Text(label),
          ),
        ),
      ),
    ),
  );
}
