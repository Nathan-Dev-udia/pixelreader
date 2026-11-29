import 'package:flutter/material.dart';

/// Famílias tipográficas disponíveis no leitor estilo Kindle.
enum ReaderFontFamily {
  serif('serif', 'Serifa', 'serif'),
  literaria('literaria', 'Literária', 'LiberationSerif'),
  classica('classica', 'Clássica', 'FreeSerif'),
  slab('slab', 'Slab', 'RobotoSlab'),
  sans('sans', 'Sem Serifa', 'sans-serif'),
  lato('lato', 'Lato', 'Lato'),
  mono('mono', 'Mono', 'monospace');

  const ReaderFontFamily(this.storageKey, this.label, this.cssFamily);

  final String storageKey;
  final String label;
  final String cssFamily;

  static ReaderFontFamily fromKey(String? key) {
    return ReaderFontFamily.values.firstWhere(
      (font) => font.storageKey == key,
      orElse: () => ReaderFontFamily.serif,
    );
  }
}

/// Preferências tipográficas e de layout aplicadas à leitura fluida (EPUB e PDF Reflow).
class ReaderTypographySettings {
  const ReaderTypographySettings({
    this.fontFamily = ReaderFontFamily.serif,
    this.fontSize = 18.0,
    this.lineHeight = 1.6,
    this.paragraphSpacing = 14.0,
    this.horizontalPadding = 24.0,
    this.justified = true,
    this.pageTurnAnimation = false,
  });

  static const ReaderTypographySettings defaults = ReaderTypographySettings();

  final ReaderFontFamily fontFamily;
  final double fontSize;
  final double lineHeight;
  final double paragraphSpacing;
  final double horizontalPadding;
  final bool justified;
  final bool pageTurnAnimation;

  /// Estilo base explícito para garantir medição e renderização idênticas
  /// (sem herdar `letterSpacing` do Material 3).
  TextStyle toBaseTextStyle({Color? color}) {
    return TextStyle(
      fontFamily: fontFamily.cssFamily,
      fontSize: fontSize,
      height: lineHeight,
      letterSpacing: 0.0,
      wordSpacing: 0.0,
      color: color,
    );
  }

  ReaderTypographySettings copyWith({
    ReaderFontFamily? fontFamily,
    double? fontSize,
    double? lineHeight,
    double? paragraphSpacing,
    double? horizontalPadding,
    bool? justified,
    bool? pageTurnAnimation,
  }) {
    return ReaderTypographySettings(
      fontFamily: fontFamily ?? this.fontFamily,
      fontSize: fontSize ?? this.fontSize,
      lineHeight: lineHeight ?? this.lineHeight,
      paragraphSpacing: paragraphSpacing ?? this.paragraphSpacing,
      horizontalPadding: horizontalPadding ?? this.horizontalPadding,
      justified: justified ?? this.justified,
      pageTurnAnimation: pageTurnAnimation ?? this.pageTurnAnimation,
    );
  }
}
