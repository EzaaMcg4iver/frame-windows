import 'package:flutter/material.dart';

/// Tema Frame ngikut sistem Music Windows: Palette ThemeExtension,
/// satu helper teks ts(), token layout bernama. Warna mono brand kit,
/// muted abu Music (#6B6B76 / #A3A3AF).
class T extends ThemeExtension<T> {
  final bool dark;
  const T(this.dark);

  Color get bg => dark ? const Color(0xFF0E0E12) : const Color(0xFFFAFAFC);
  Color get card => dark ? const Color(0xFF1C1C22) : const Color(0xFFFFFFFF);
  Color get container =>
      dark ? const Color(0xFF2C2C35) : const Color(0xFFF0F0F4);
  Color get barBorder =>
      dark ? const Color(0xFF2C2C35) : const Color(0xFFE4E4EA);
  Color get borderHover =>
      dark ? const Color(0xFF3A3A46) : const Color(0xFFC9C9D4);
  Color get activeBg =>
      dark ? const Color(0xFFFFFFFF) : const Color(0xFF111114);
  Color get activeText =>
      dark ? const Color(0xFF111114) : const Color(0xFFFFFFFF);
  Color get text => dark ? const Color(0xFFF4F4F6) : const Color(0xFF111114);
  Color get muted => dark ? const Color(0xFFA3A3AF) : const Color(0xFF6B6B76);
  Color get disabledText =>
      dark ? const Color(0xFF6B6B76) : const Color(0xFFA3A3AF);
  Color get disabledBg => card;
  Color get btn => card;
  Color get btnBorder => barBorder;
  Color get chip => card;
  Color get chipText => text;
  Color get track => container;
  Color get fill => text;
  Color get emptyBg => container;
  Color get timeBox => card;
  Color get divider => barBorder;
  Color get lab => text;

  ThemeData material() {
    final base = dark ? ThemeData.dark() : ThemeData.light();
    return base.copyWith(
      scaffoldBackgroundColor: bg,
      canvasColor: bg,
      cardColor: card,
      dividerColor: barBorder,
      colorScheme: base.colorScheme.copyWith(
        primary: activeBg,
        onPrimary: activeText,
        secondary: activeBg,
        surface: card,
        onSurface: text,
        surfaceContainerHighest: container,
        outline: barBorder,
      ),
      textTheme: base.textTheme.apply(
        fontFamily: 'Inter',
        fontFamilyFallback: kFontFallback,
        bodyColor: text,
        displayColor: text,
      ),
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      extensions: [this],
    );
  }

  @override
  T copyWith({bool? dark}) => T(dark ?? this.dark);

  @override
  T lerp(ThemeExtension<T>? other, double t) {
    if (other is! T) return this;
    return t < 0.5 ? this : other;
  }
}

/// Token layout Music: page pad 20, section gap 16. Radius
/// disamain patokan button Open/Copy/Clear: card+kontrol 16,
/// kecil 12, nav pill 999. Ukuran: action header semua page +
/// primary 40 (kBtnHeight), small 36,
/// chip 34, nav 48 (pill Music), icon nav 22.
const kPagePad = 20.0;
const kSectionGap = 16.0;
const kCardRadius = 16.0;
const kControlRadius = 16.0;
const kSmallRadius = 12.0;
const kBtnHeight = 40.0;
const kBtnSmallHeight = 36.0;
const kChipHeight = 34.0;
const kNavHeight = 46.0;
const kIconNav = 22.0;
const kIconBtn = 17.0;

const kFontFallback = ['Segoe UI', 'Arial', 'sans-serif'];
const tabular = [FontFeature.tabularFigures()];

/// Satu helper teks buat semua UI (sistem Music) — ora ada
/// TextStyle inline di page. Skala terkunci: 11 / 12.5 / 13 /
/// 14 / 30 (judul row 13, nav+judul kosong 14, judul page+stat 30).
/// Weight cuma Inter Regular (w400) + Medium (w500).
TextStyle ts(T t, double size,
    {FontWeight weight = FontWeight.w400,
    Color? color,
    bool tab = false,
    double? height,
    double? letterSpacing,
    String fontFamily = 'Inter',
    List<String>? fontFamilyFallback,
    List<Shadow>? shadows}) {
  return TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback ?? kFontFallback,
    fontSize: size,
    fontWeight: weight,
    color: color ?? t.text,
    height: height,
    letterSpacing: letterSpacing,
    fontFeatures: tab ? tabular : null,
    shadows: shadows,
  );
}
