import 'package:flutter/material.dart';

/// Colour tokens for the Paper Diorama design system. See DESIGN.md §1.
///
/// Paper-diorama names (`sky`, `paper1`–`paper3`, `ink`, `clay`, `pine`,
/// `marigold`, `danger`) are the source of truth. Older names (`primary`,
/// `canvas`, `body`, `muted`, `hairline`, …) remain as aliases so existing
/// call sites pick up the new palette without edits.
///
/// Every text/background pair passes WCAG AA; see
/// `test/core/theme/contrast_test.dart`.
abstract final class AppSemanticColors {
  // ── Paper layers and ink (light) ───────────────────────────────────────
  static const Color sky = Color(0xFFE4EBE3);
  static const Color paper1 = Color(0xFFEDF1EA);
  static const Color paper2 = Color(0xFFFDFCFA);
  static const Color paper3 = Color(0xFFFFFFFF);

  /// One step deeper than [paper1]: pressed rows, disabled fills, tracks.
  static const Color paperDeep = Color(0xFFDFE6DC);
  static const Color ink = Color(0xFF23201C);
  static const Color body = Color(0xFF4A443D);
  static const Color muted = Color(0xFF6B6359);

  // ── Brand (light) ──────────────────────────────────────────────────────
  static const Color clay = Color(0xFFA94A2B);
  static const Color clayPress = Color(0xFF8C3B20);
  static const Color claySoft = Color(0xFFF6E6DE);
  static const Color onClay = Color(0xFFFFFFFF);
  static const Color pine = Color(0xFF2E5B48);
  static const Color pineSoft = Color(0xFFD3E2D8);
  static const Color onPine = Color(0xFFFFFFFF);
  static const Color marigold = Color(0xFFE0A034);
  static const Color danger = Color(0xFFB3261E);
  static const Color dangerSoft = Color(0xFFF6DAD7);
  static const Color warningInk = Color(0xFF7E5208);
  static const Color warningSoftBg = Color(0xFFF7E8C8);

  // ── Borders ────────────────────────────────────────────────────────────
  static const Color hairline = Color(0xFFD5DBD1);

  // ── Dark (night diorama on pine-black) ─────────────────────────────────
  static const Color darkSky = Color(0xFF121814);
  static const Color darkPaper1 = Color(0xFF19211C);
  static const Color darkPaper2Surface = Color(0xFF222A24);
  static const Color darkPaper3 = Color(0xFF2A332C);
  static const Color darkPaperDeep = Color(0xFF2F3931);
  static const Color darkInk = Color(0xFFF1EDE6);
  static const Color darkBody = Color(0xFFCBC4B9);
  static const Color darkMuted = Color(0xFFA39C91);
  static const Color darkHairline = Color(0xFF3A4539);
  static const Color darkClay = Color(0xFFE27E5A);
  static const Color darkClayPress = Color(0xFFC9694A);
  static const Color darkClaySoft = Color(0xFF3A2A23);
  static const Color darkOnClay = Color(0xFF1A120E);
  static const Color darkPine = Color(0xFF86B9A0);
  static const Color darkPineSoft = Color(0xFF22352C);
  static const Color darkMarigold = Color(0xFFE8B458);
  static const Color darkDanger = Color(0xFFF2A097);
  static const Color darkDangerSoft = Color(0xFF3B2220);
  static const Color darkWarningInk = Color(0xFFE8B458);
  static const Color darkWarningSoftBg = Color(0xFF352B19);

  // ── Aliases: brand ─────────────────────────────────────────────────────
  static const Color accent = clay;

  // ── Aliases: surfaces ──────────────────────────────────────────────────
  static const Color darkSurface = darkPaper2Surface;
  static const Color darkSurfaceElevated = darkPaper3;

  // ── Scrim ──────────────────────────────────────────────────────────────
  static const Color scrim = Color(0xFF0D100E);
  static Color get scrim50 => scrim.withValues(alpha: 0.5);

  /// Text and icons on a [scrim] over a photo. The scrim stays dark in both
  /// themes (DESIGN.md §10), so this stays white.
  static const Color onScrim = Color(0xFFFFFFFF);

  // ── Categorical ─────────────────────────────────────────────────────────
  // One palette: every tag and chip tints from the clay or pine family (or
  // marigold for warnings). No off-palette blues, teals or purples.
  static const Color greenSoft = pineSoft;
  static const Color greenInk = Color(0xFF1F4636);

  /// Text on clay-soft fills.
  static const Color clayInk = Color(0xFF6E2E18);
  static const Color greenSoftDark = darkPineSoft;

  /// Solid paper overlays for map chrome (no blur).
  static const Color frostOverlayLight = Color(0xF0FDFCFA);
  static const Color frostOverlayDark = Color(0xF0121814);

  // ── Brightness helpers ─────────────────────────────────────────────────
  static bool _dark(Brightness b) => b == Brightness.dark;

  static Color skyFor(Brightness b) => _dark(b) ? darkSky : sky;
  static Color paper1For(Brightness b) => _dark(b) ? darkPaper1 : paper1;
  static Color paper2For(Brightness b) => _dark(b) ? darkPaper2Surface : paper2;
  static Color paper3For(Brightness b) => _dark(b) ? darkPaper3 : paper3;
  static Color paperDeepFor(Brightness b) =>
      _dark(b) ? darkPaperDeep : paperDeep;
  static Color clayFor(Brightness b) => _dark(b) ? darkClay : clay;
  static Color clayPressFor(Brightness b) =>
      _dark(b) ? darkClayPress : clayPress;
  static Color onClayFor(Brightness b) => _dark(b) ? darkOnClay : onClay;
  static Color pineFor(Brightness b) => _dark(b) ? darkPine : pine;
  static Color pineSoftFor(Brightness b) => _dark(b) ? darkPineSoft : pineSoft;
  static Color marigoldFor(Brightness b) => _dark(b) ? darkMarigold : marigold;
  static Color dangerFor(Brightness b) => _dark(b) ? darkDanger : danger;
  static Color warningInkFor(Brightness b) =>
      _dark(b) ? darkWarningInk : warningInk;

  static Color textPrimaryFor(Brightness b) => _dark(b) ? darkInk : ink;
  static Color textSecondaryFor(Brightness b) => _dark(b) ? darkBody : body;
  static Color textTertiaryFor(Brightness b) => _dark(b) ? darkMuted : muted;

  /// Card and sheet surface (layer 2).
  static Color surfaceFor(Brightness b) => paper2For(b);

  /// Section and band surface (layer 1).
  static Color secondarySurfaceFor(Brightness b) => paper1For(b);
  static Color disabledSurfaceFor(Brightness b) => paperDeepFor(b);
  static Color coralSoftFor(Brightness b) => _dark(b) ? darkClaySoft : claySoft;
  static Color successSoftFor(Brightness b) =>
      _dark(b) ? darkPineSoft : pineSoft;
  static Color warningSoftFor(Brightness b) =>
      _dark(b) ? darkWarningSoftBg : warningSoftBg;
  static Color errorSoftFor(Brightness b) =>
      _dark(b) ? darkDangerSoft : dangerSoft;
  static Color greenSoftFor(Brightness b) =>
      _dark(b) ? greenSoftDark : greenSoft;

  /// Ink on soft green chips (match chips, meta tags).
  static Color greenInkFor(Brightness b) => _dark(b) ? darkPine : greenInk;

  /// Ink on clay-soft fills.
  static Color clayInkFor(Brightness b) => _dark(b) ? darkClay : clayInk;

  /// Text and icons on a `pine` fill.
  static Color onPineFor(Brightness b) => _dark(b) ? darkOnClay : onPine;
  static Color hairlineFor(Brightness b) => _dark(b) ? darkHairline : hairline;
}
