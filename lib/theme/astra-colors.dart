import 'package:flutter/material.dart';

/// The product palette. Widgets read colors from here (or from the matching
/// [ColorScheme] roles) instead of hard-coding light values, so every page
/// follows the light, dark, black, system and banner themes.
@immutable
class AstraColors extends ThemeExtension<AstraColors> {
  const AstraColors({
    required this.background,
    required this.card,
    required this.ink,
    required this.muted,
    required this.line,
    required this.border,
    required this.track,
    required this.onTrack,
    required this.pad,
    required this.key,
    required this.accent,
    required this.onAccent,
    required this.accentSoft,
    required this.accentMid,
    required this.hero,
    required this.onHero,
    required this.heroSoft,
    required this.heroFill,
    required this.iconPlate,
    required this.chart,
    required this.chartOther,
  });

  final Color background, card, ink, muted, line, border;

  /// Segmented control and progress tracks, and the raised part on top.
  final Color track, onTrack;

  /// Keypad tray and its number keys.
  final Color pad, key;

  final Color accent, onAccent, accentSoft, accentMid;

  /// The one highlighted card of a page.
  final Color hero, onHero, heroSoft, heroFill;

  /// Plate behind a sticker. Transparent in light themes; stickers have dark
  /// outlines that would vanish on a dark card.
  final Color iconPlate;

  /// Categorical colors, in fixed order. Validated for color blindness against
  /// both card colors; do not reorder or cycle.
  final List<Color> chart;
  final Color chartOther;

  static const lightChart = [
    Color(0xFF3D84C2),
    Color(0xFFE8793A),
    Color(0xFF7E6BC9),
    Color(0xFFE27A9E),
    Color(0xFF3F7F3A),
    Color(0xFFE0A526),
    Color(0xFF22A79A),
  ];
  static const darkChart = [
    Color(0xFF4A93D0),
    Color(0xFFD97430),
    Color(0xFF8B78D6),
    Color(0xFFDE6F9A),
    Color(0xFF458A3E),
    Color(0xFFC09022),
    Color(0xFF22A79A),
  ];

  static AstraColors of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<AstraColors>() ??
        AstraColors.fromScheme(theme.colorScheme, brand: false);
  }

  /// Derives the palette from [s]. [brand] uses the product's own yellow and
  /// key colors; other schemes (system or banner colors) stay in their hue.
  factory AstraColors.fromScheme(ColorScheme s, {required bool brand}) {
    final dark = s.brightness == Brightness.dark;
    Color pick(Color light, Color night, Color other) =>
        !brand ? other : (dark ? night : light);
    return AstraColors(
      background: s.surface,
      card: s.surfaceContainerLow,
      ink: s.onSurface,
      muted: s.onSurfaceVariant,
      line: s.outlineVariant,
      border: s.outline,
      track: s.surfaceContainerHighest,
      onTrack: dark ? s.outline : s.surfaceContainerLowest,
      pad: s.surfaceContainer,
      key: dark ? s.surfaceContainerHighest : s.surfaceContainerLowest,
      accent: s.primary,
      onAccent: s.onPrimary,
      accentSoft: s.primaryContainer,
      accentMid: pick(
        const Color(0xFFB9D6E4),
        const Color(0xFF3F6577),
        Color.lerp(s.primaryContainer, s.primary, .35)!,
      ),
      hero: pick(
        const Color(0xFFFFCB63),
        const Color(0xFF4A3819),
        s.primaryContainer,
      ),
      onHero: pick(
        const Color(0xFF4A362F),
        const Color(0xFFFFE3AE),
        s.onPrimaryContainer,
      ),
      heroSoft: pick(
        const Color(0xFFFFF1D2),
        const Color(0xFF6B532A),
        s.onPrimaryContainer.withValues(alpha: .18),
      ),
      heroFill: pick(
        const Color(0xFF4A362F),
        const Color(0xFFFFCB63),
        s.onPrimaryContainer,
      ),
      iconPlate: dark ? const Color(0xFFF8EEE4) : Colors.transparent,
      chart: dark ? darkChart : lightChart,
      chartOther: dark ? const Color(0xFF7D6C62) : const Color(0xFFB5A79D),
    );
  }

  /// The default color scheme of the product, for [brightness].
  static ColorScheme scheme(Brightness brightness) {
    if (brightness == Brightness.dark) {
      return ColorScheme.fromSeed(
        seedColor: const Color(0xFF17698F),
        brightness: brightness,
      ).copyWith(
        primary: const Color(0xFF7CC4EA),
        onPrimary: const Color(0xFF12242E),
        primaryContainer: const Color(0xFF23363F),
        onPrimaryContainer: const Color(0xFFF8EEE4),
        surface: const Color(0xFF1E1714),
        onSurface: const Color(0xFFF8EEE4),
        onSurfaceVariant: const Color(0xFFC6B3A7),
        surfaceContainerLowest: const Color(0xFF1A1411),
        surfaceContainerLow: const Color(0xFF2A211D),
        surfaceContainer: const Color(0xFF261D19),
        surfaceContainerHigh: const Color(0xFF312722),
        surfaceContainerHighest: const Color(0xFF382D27),
        outline: const Color(0xFF6B584D),
        outlineVariant: const Color(0xFF3E322C),
        error: const Color(0xFFFF9F8E),
        surfaceTint: Colors.transparent,
      );
    }
    return ColorScheme.fromSeed(
      seedColor: const Color(0xFF17698F),
      brightness: brightness,
    ).copyWith(
      primary: const Color(0xFF17698F),
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFFE3F3FB),
      onPrimaryContainer: const Color(0xFF4A362F),
      surface: const Color(0xFFFFFCF7),
      onSurface: const Color(0xFF4A362F),
      onSurfaceVariant: const Color(0xFF7A645B),
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: Colors.white,
      surfaceContainer: const Color(0xFFF6EEE3),
      surfaceContainerHigh: const Color(0xFFFBF5EC),
      surfaceContainerHighest: const Color(0xFFEFE6DC),
      outline: const Color(0xFFD9CBBE),
      outlineVariant: const Color(0xFFEFE6DC),
      error: const Color(0xFFA33A2B),
      surfaceTint: Colors.transparent,
    );
  }

  @override
  AstraColors copyWith() => this;

  @override
  AstraColors lerp(AstraColors? other, double t) =>
      other == null || t < .5 ? this : other;
}
