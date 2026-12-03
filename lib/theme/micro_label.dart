import 'package:flutter/material.dart';

import 'app_theme.dart';

/// Uppercase instrument label, with optional role colour and size overrides.
class MicroLabel extends StatelessWidget {
  const MicroLabel(
    this.text, {
    super.key,
    this.color,
    this.fontSize,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
    this.textAlign,
    this.header = false,
  });

  final String text;
  final Color? color;
  final double? fontSize;
  final int? maxLines;
  final TextOverflow overflow;
  final TextAlign? textAlign;

  /// Whether the label titles a group of controls, so a screen reader can
  /// jump from title to title.
  final bool header;

  // The screen reader says the words as they were written, not the capitals
  // that the screen shows.
  @override
  Widget build(BuildContext context) => Semantics(
    header: header,
    label: text,
    excludeSemantics: true,
    child: Text(
      text.toUpperCase(),
      style: AppTheme.micro.copyWith(color: color, fontSize: fontSize),
      maxLines: maxLines,
      overflow: overflow,
      textAlign: textAlign,
    ),
  );
}
