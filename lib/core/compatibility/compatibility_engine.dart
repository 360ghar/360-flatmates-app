import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../l10n/gen/app_localizations.dart';
import '../theme/app_semantic_colors.dart';

/// Stable localization keys stored in [CompatibilityDimension.summary].
///
/// The engine has no [BuildContext], so it records a key rather than display
/// text. Render sites resolve the key via [compatSummaryLabel], which has a
/// locale. Server-provided compatibility (chats) carries free-text summaries
/// instead; those are not keys and fall through untranslated.
abstract final class CompatSummaryKey {
  static const sleepHabits = 'compat.sleepHabits';
  static const cleanliness = 'compat.cleanliness';
  static const flexibleFood = 'compat.flexibleFood';
  static const foodMatch = 'compat.foodMatch';
  static const foodDiffer = 'compat.foodDiffer';
  static const lifestyleAligned = 'compat.lifestyleAligned';
  static const lifestyleMixed = 'compat.lifestyleMixed';
  static const lifestyleDiffer = 'compat.lifestyleDiffer';
  static const guestPolicy = 'compat.guestPolicy';
  static const workStyle = 'compat.workStyle';
  static const workDiffer = 'compat.workDiffer';
}

/// Resolves a [CompatibilityDimension.summary] to a localized label.
///
/// Engine-produced summaries are [CompatSummaryKey] values and get translated.
/// Anything unrecognized (e.g. a server free-text summary) passes through
/// unchanged so backend-driven breakdowns still render their own text.
String compatSummaryLabel(AppLocalizations locale, String summary) {
  switch (summary) {
    case CompatSummaryKey.sleepHabits:
      return locale.compatSleepHabits;
    case CompatSummaryKey.cleanliness:
      return locale.compatCleanliness;
    case CompatSummaryKey.flexibleFood:
      return locale.compatFlexibleFood;
    case CompatSummaryKey.foodMatch:
      return locale.compatFoodMatch;
    case CompatSummaryKey.foodDiffer:
      return locale.compatFoodDiffer;
    case CompatSummaryKey.lifestyleAligned:
      return locale.compatLifestyleAligned;
    case CompatSummaryKey.lifestyleMixed:
      return locale.compatLifestyleMixed;
    case CompatSummaryKey.lifestyleDiffer:
      return locale.compatLifestyleDiffer;
    case CompatSummaryKey.guestPolicy:
      return locale.compatGuestPolicy;
    case CompatSummaryKey.workStyle:
      return locale.compatWorkStyle;
    case CompatSummaryKey.workDiffer:
      return locale.compatWorkDiffer;
    default:
      return summary;
  }
}

/// Colour for a match score: pine (70+), warning ink (40+), danger. Every
/// colour passes AA as text on paper in [brightness].
Color compatibilityScoreColor(
  double percentage, {
  required Brightness brightness,
}) {
  if (percentage >= 70) return AppSemanticColors.pineFor(brightness);
  if (percentage >= 40) return AppSemanticColors.warningInkFor(brightness);
  return AppSemanticColors.dangerFor(brightness);
}

/// The score to write out, null when it would read "0%". The product rule is to
/// never show 0% (docs/core_app_shell_redesign.md, Match scores).
double? shownScore(double? percentage) =>
    percentage == null || percentage < 1 ? null : percentage;

class CompatibilityDimension {
  const CompatibilityDimension({
    required this.key,
    required this.weight,
    required this.userValue,
    required this.peerValue,
    required this.score,
    required this.isMatch,
    required this.summary,
  });

  final String key;
  final double weight;
  final String userValue;
  final String peerValue;
  final double score;
  final bool isMatch;
  final String summary;
}

class CompatibilityResult {
  const CompatibilityResult({
    required this.percentage,
    required this.dimensions,
    required this.topMatchChips,
  });

  /// Null when the two answered no question in common.
  final double? percentage;
  final List<CompatibilityDimension> dimensions;
  final List<String> topMatchChips;
}

/// Same scoring as `calculate_compatibility` in the backend
/// (`app/services/flatmates/compatibility.py`). The golden test runs the
/// backend's cases through this class.
class CompatibilityEngine {
  const CompatibilityEngine._();

  static const _matchThreshold = 60;

  static const _weights = {
    'sleep_schedule': 0.20,
    'cleanliness': 0.20,
    'food_habits': 0.15,
    'smoking': 0.10,
    'drinking': 0.10,
    'guests_policy': 0.15,
    'work_style': 0.10,
  };

  /// Weighted average over the questions both people answered. A question that
  /// one of them left open is not in the result; with none in common the
  /// percentage is null, like the backend: no score yet, not 0%.
  static CompatibilityResult calculate({
    required Map<String, String?> user,
    required Map<String, String?> peer,
  }) {
    final dimensions = <CompatibilityDimension>[];
    double weightedSum = 0;
    double weightTotal = 0;
    for (final MapEntry(:key, value: weight) in _weights.entries) {
      final a = user[key];
      final b = peer[key];
      if (a == null || a.trim().isEmpty) continue;
      if (b == null || b.trim().isEmpty) continue;
      final score = _score(key, a, b);
      weightedSum += score * weight;
      weightTotal += weight;
      dimensions.add(
        CompatibilityDimension(
          key: key,
          weight: weight,
          userValue: a,
          peerValue: b,
          score: score,
          isMatch: score >= _matchThreshold,
          summary: _summaryKey(key, a, b, score),
        ),
      );
    }

    final byScore = dimensions.where((dim) => dim.isMatch).toList();
    mergeSort(byScore, compare: (a, b) => b.score.compareTo(a.score));

    return CompatibilityResult(
      percentage: weightTotal > 0
          ? _roundHalfToEven(weightedSum / weightTotal)
          : null,
      dimensions: dimensions,
      topMatchChips: [for (final dim in byScore.take(3)) dim.summary],
    );
  }

  /// Python's `round()`: a tie goes to the even number, so 82.5 is 82.
  static double _roundHalfToEven(double value) {
    final rounded = value.roundToDouble();
    return rounded - value == 0.5 && rounded % 2 != 0 ? rounded - 1 : rounded;
  }

  static double _score(String key, String a, String b) => switch (key) {
    'sleep_schedule' => _ordered(
      a,
      b,
      const ['early_bird', 'flexible', 'night_owl'],
      const [100, 50, 0],
    ),
    'cleanliness' => _ordered(
      a,
      b,
      const ['minimal', 'tidy', 'spotless'],
      const [100, 50, 0],
    ),
    'smoking' || 'drinking' => _ordered(
      a,
      b,
      const ['never', 'occasionally', 'regularly'],
      const [100, 70, 40],
    ),
    'guests_policy' => _ordered(
      a,
      b,
      const ['no_overnight_guests', 'occasional_ok', 'open_house'],
      const [100, 60, 20],
    ),
    'food_habits' => _food(a, b),
    _ => a == b ? 100 : 70, // work_style
  };

  /// [scores] is indexed by the distance between the two [values]. A value this
  /// build does not know scores 0.
  static double _ordered(
    String a,
    String b,
    List<String> values,
    List<double> scores,
  ) {
    final ai = values.indexOf(a);
    final bi = values.indexOf(b);
    return ai < 0 || bi < 0 ? 0 : scores[(ai - bi).abs()];
  }

  static double _food(String a, String b) {
    if (a == b) return 100;
    if (a == 'no_preference' || b == 'no_preference') return 70;
    const strict = {'vegetarian', 'vegan'};
    if (strict.contains(a) && strict.contains(b)) return 100;
    if (strict.contains(a) || strict.contains(b)) return 0;
    return 80;
  }

  static String _summaryKey(
    String key,
    String a,
    String b,
    double score,
  ) => switch (key) {
    'sleep_schedule' => CompatSummaryKey.sleepHabits,
    'cleanliness' => CompatSummaryKey.cleanliness,
    'food_habits' when a == 'no_preference' || b == 'no_preference' =>
      CompatSummaryKey.flexibleFood,
    'food_habits' when score >= _matchThreshold => CompatSummaryKey.foodMatch,
    'food_habits' => CompatSummaryKey.foodDiffer,
    'smoking' ||
    'drinking' when score >= 80 => CompatSummaryKey.lifestyleAligned,
    'smoking' || 'drinking' when score >= 50 => CompatSummaryKey.lifestyleMixed,
    'smoking' || 'drinking' => CompatSummaryKey.lifestyleDiffer,
    'guests_policy' => CompatSummaryKey.guestPolicy,
    _ when score == 100 => CompatSummaryKey.workStyle,
    _ => CompatSummaryKey.workDiffer,
  };
}
