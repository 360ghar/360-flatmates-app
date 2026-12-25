import 'package:flutter/widgets.dart';

/// Type scale for the Paper Diorama design system. See DESIGN.md §2.
///
/// Display roles use Gambarino (bundled asset, one weight). Body and UI roles
/// use the platform font (SF Pro on iOS, Roboto on Android), so body styles
/// set no family.
///
/// `pubspec.yaml` registers the single Gambarino file under weights 400–800,
/// so a `copyWith(fontWeight: …)` on a display style never synthesises a
/// fake bold.
abstract final class AppTypography {
  static const String displayFamily = 'Gambarino';

  // ── Display (Gambarino 400) ────────────────────────────────────────────
  static const double displaySize = 40;
  static const double h1Size = 32;
  static const double h1Height = 1.19;
  static const double h2Size = 26;
  static const double h2Height = 1.23;
  static const double h3Size = 21;
  static const double h3Height = 1.24;
  static const FontWeight displayWeight = FontWeight.w400;

  // ── Body (platform font) ───────────────────────────────────────────────
  static const double titleSize = 17;
  static const double titleHeight = 1.29;
  static const FontWeight titleWeight = FontWeight.w600;
  static const double bodySize = 16;
  static const double bodyHeight = 1.5;
  static const double bodySmallSize = 14;
  static const double bodySmallHeight = 1.43;
  static const double labelSize = 14;
  static const double labelHeight = 1.29;
  static const FontWeight labelWeight = FontWeight.w600;
  static const double captionSize = 13;
  static const double captionHeight = 1.38;

  // ── Aliases for existing call sites ────────────────────────────────────
  static const double displayLgSize = h3Size;
  static const double displaySmSize = 20;
  static const double titleMdSize = titleSize;
  static const FontWeight titleMdWeight = titleWeight;
  static const double titleMdHeight = titleHeight;
  static const double titleMdLetterSpacing = 0;
  static const double captionSmSize = captionSize;
  static const double captionSmHeight = captionHeight;
  static const double badgeSize = 12;
  static const FontWeight badgeWeight = FontWeight.w600;
  static const double badgeHeight = 1.25;
  static const double microLabelSize = 12;
  static const double microLabelHeight = 1.33;
  static const double buttonMdSize = 16;
  static const FontWeight buttonMdWeight = FontWeight.w600;
  static const double buttonMdHeight = 1.25;
}
