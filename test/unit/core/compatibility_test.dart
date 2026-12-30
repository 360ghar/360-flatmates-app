import 'package:flutter_test/flutter_test.dart';

import 'package:flatmates_app/core/compatibility/compatibility_engine.dart';

void main() {
  group('CompatibilityEngine', () {
    test('exact match on all dimensions yields 100%', () {
      final user = <String, String>{
        'sleep_schedule': 'flexible',
        'cleanliness': 'tidy',
        'food_habits': 'vegetarian',
        'smoking': 'never',
        'drinking': 'never',
        'guests_policy': 'occasional_ok',
        'work_style': 'hybrid',
      };
      final result = CompatibilityEngine.calculate(user: user, peer: user);
      expect(result.percentage, 100.0);
      expect(result.dimensions, hasLength(7));
      for (final dim in result.dimensions) {
        expect(dim.score, 100.0);
        expect(dim.isMatch, isTrue);
      }
    });

    // Regression for #17: scores are already 0–100 and weights sum to ~1.0,
    // so percentage must not multiply by 100 again (which clamped mixed
    // results to 100%).
    test('mixed dimensions yield weighted average under 100%', () {
      final user = <String, String>{
        'sleep_schedule': 'early_bird',
        'cleanliness': 'tidy',
        'food_habits': 'vegetarian',
        'smoking': 'never',
        'drinking': 'never',
        'guests_policy': 'occasional_ok',
        'work_style': 'hybrid',
      };
      // Opposite sleep only; all other dimensions match defaults/user values.
      final peer = <String, String>{
        'sleep_schedule': 'night_owl',
        'cleanliness': 'tidy',
        'food_habits': 'vegetarian',
        'smoking': 'never',
        'drinking': 'never',
        'guests_policy': 'occasional_ok',
        'work_style': 'hybrid',
      };

      final result = CompatibilityEngine.calculate(user: user, peer: peer);

      // sleep=0 (w=0.20); remaining six dimensions at 100 → weighted avg = 80.
      expect(result.percentage, closeTo(80.0, 0.001));
      expect(result.percentage, greaterThan(0));
      expect(result.percentage, lessThan(100));
    });

    test('opposite sleep schedule yields lower sleep score', () {
      final result = CompatibilityEngine.calculate(
        user: {'sleep_schedule': 'early_bird'},
        peer: {'sleep_schedule': 'night_owl'},
      );
      final sleepDim = result.dimensions.firstWhere(
        (d) => d.key == 'sleep_schedule',
      );
      expect(sleepDim.score, 0.0);
      expect(sleepDim.isMatch, isFalse);
    });

    test('strict veg + non-veg yields low food score', () {
      final result = CompatibilityEngine.calculate(
        user: {'food_habits': 'vegetarian'},
        peer: {'food_habits': 'non_vegetarian'},
      );
      final foodDim = result.dimensions.firstWhere(
        (d) => d.key == 'food_habits',
      );
      expect(foodDim.score, 0.0);
      expect(foodDim.isMatch, isFalse);
    });

    test('vegan + non-veg also yields low food score', () {
      final result = CompatibilityEngine.calculate(
        user: {'food_habits': 'vegan'},
        peer: {'food_habits': 'non_vegetarian'},
      );
      final foodDim = result.dimensions.firstWhere(
        (d) => d.key == 'food_habits',
      );
      expect(foodDim.score, 0.0);
    });

    test('two different non-strict diets score 80', () {
      final result = CompatibilityEngine.calculate(
        user: {'food_habits': 'non_vegetarian'},
        peer: {'food_habits': 'eggetarian'},
      );
      final foodDim = result.dimensions.firstWhere(
        (d) => d.key == 'food_habits',
      );
      expect(foodDim.score, 80.0);
    });

    test('same food habits yields 100 food score', () {
      final result = CompatibilityEngine.calculate(
        user: {'food_habits': 'vegetarian'},
        peer: {'food_habits': 'vegetarian'},
      );
      final foodDim = result.dimensions.firstWhere(
        (d) => d.key == 'food_habits',
      );
      expect(foodDim.score, 100.0);
    });

    test('vegetarian and vegan are compatible (both strict)', () {
      final result = CompatibilityEngine.calculate(
        user: {'food_habits': 'vegetarian'},
        peer: {'food_habits': 'vegan'},
      );
      final foodDim = result.dimensions.firstWhere(
        (d) => d.key == 'food_habits',
      );
      expect(foodDim.score, 100.0);
    });

    test('no_preference food yields 70 with a stated diet', () {
      final result = CompatibilityEngine.calculate(
        user: {'food_habits': 'no_preference'},
        peer: {'food_habits': 'non_vegetarian'},
      );
      final foodDim = result.dimensions.firstWhere(
        (d) => d.key == 'food_habits',
      );
      expect(foodDim.score, 70.0);
    });

    test('weights are correctly applied', () {
      // All dimensions match → 100%
      final fullMatch = CompatibilityEngine.calculate(
        user: {
          'sleep_schedule': 'flexible',
          'cleanliness': 'tidy',
          'food_habits': 'vegetarian',
          'smoking': 'never',
          'drinking': 'never',
          'guests_policy': 'occasional_ok',
          'work_style': 'hybrid',
        },
        peer: {
          'sleep_schedule': 'flexible',
          'cleanliness': 'tidy',
          'food_habits': 'vegetarian',
          'smoking': 'never',
          'drinking': 'never',
          'guests_policy': 'occasional_ok',
          'work_style': 'hybrid',
        },
      );
      expect(fullMatch.percentage, 100.0);

      // 0.20 + 0.20 + 0.15 + 0.10 + 0.10 + 0.15 + 0.10 = 1.0
      final totalWeight = fullMatch.dimensions.fold<double>(
        0.0,
        (sum, dim) => sum + dim.weight,
      );
      expect(totalWeight, closeTo(1.0, 0.001));
    });

    test('a question only one person answered does not count', () {
      final result = CompatibilityEngine.calculate(
        user: {'sleep_schedule': 'early_bird', 'cleanliness': 'tidy'},
        peer: {'sleep_schedule': 'early_bird'},
      );
      expect(result.dimensions.map((d) => d.key), ['sleep_schedule']);
      expect(result.percentage, 100.0);
    });

    test('nothing in common gives no score', () {
      final result = CompatibilityEngine.calculate(
        user: {'cleanliness': 'tidy'},
        peer: <String, String>{},
      );
      expect(result.percentage, isNull);
      expect(result.dimensions, isEmpty);
      expect(result.topMatchChips, isEmpty);
    });

    test('wfh + office yields lower work style score', () {
      final result = CompatibilityEngine.calculate(
        user: {'work_style': 'wfh'},
        peer: {'work_style': 'office'},
      );
      final workDim = result.dimensions.firstWhere(
        (d) => d.key == 'work_style',
      );
      expect(workDim.score, 70.0);
      expect(workDim.isMatch, isTrue);
    });

    test('topMatchChips limits to at most 3', () {
      final result = CompatibilityEngine.calculate(
        user: {
          'sleep_schedule': 'flexible',
          'cleanliness': 'tidy',
          'food_habits': 'vegetarian',
          'smoking': 'never',
          'drinking': 'never',
          'guests_policy': 'occasional_ok',
          'work_style': 'hybrid',
        },
        peer: {
          'sleep_schedule': 'flexible',
          'cleanliness': 'tidy',
          'food_habits': 'vegetarian',
          'smoking': 'never',
          'drinking': 'never',
          'guests_policy': 'occasional_ok',
          'work_style': 'hybrid',
        },
      );
      expect(result.topMatchChips.length, lessThanOrEqualTo(3));
    });

    test('topMatchChips contains only matching dimensions', () {
      final result = CompatibilityEngine.calculate(
        user: {'sleep_schedule': 'early_bird'},
        peer: {'sleep_schedule': 'night_owl'},
      );
      // Sleep doesn't match, so it should not be in chips.
      expect(
        result.topMatchChips,
        isNot(contains(CompatSummaryKey.sleepHabits)),
      );
    });

    test('cleanliness one-step gap yields 50 score', () {
      final result = CompatibilityEngine.calculate(
        user: {'cleanliness': 'tidy'},
        peer: {'cleanliness': 'minimal'},
      );
      final dim = result.dimensions.firstWhere((d) => d.key == 'cleanliness');
      expect(dim.score, 50.0);
      expect(dim.isMatch, isFalse);
    });

    test('guests policy one-step gap yields 60 score', () {
      final result = CompatibilityEngine.calculate(
        user: {'guests_policy': 'occasional_ok'},
        peer: {'guests_policy': 'no_overnight_guests'},
      );
      final dim = result.dimensions.firstWhere((d) => d.key == 'guests_policy');
      expect(dim.score, 60.0);
    });

    test('smoking and drinking score as separate dimensions', () {
      final result = CompatibilityEngine.calculate(
        user: {'smoking': 'never', 'drinking': 'regularly'},
        peer: {'smoking': 'never', 'drinking': 'regularly'},
      );
      final smokingDim = result.dimensions.firstWhere(
        (d) => d.key == 'smoking',
      );
      final drinkingDim = result.dimensions.firstWhere(
        (d) => d.key == 'drinking',
      );
      expect(smokingDim.score, 100.0);
      expect(drinkingDim.score, 100.0);
      expect(smokingDim.weight, 0.10);
      expect(drinkingDim.weight, 0.10);
    });

    test('smoking adjacent values yield 70 and extremes yield 40', () {
      final adjacent = CompatibilityEngine.calculate(
        user: {'smoking': 'never'},
        peer: {'smoking': 'occasionally'},
      );
      final adjacentDim = adjacent.dimensions.firstWhere(
        (d) => d.key == 'smoking',
      );
      expect(adjacentDim.score, 70.0);

      final extreme = CompatibilityEngine.calculate(
        user: {'smoking': 'never'},
        peer: {'smoking': 'regularly'},
      );
      final extremeDim = extreme.dimensions.firstWhere(
        (d) => d.key == 'smoking',
      );
      expect(extremeDim.score, 40.0);
    });

    test('percentage is clamped between 0 and 100', () {
      final result = CompatibilityEngine.calculate(
        user: {'sleep_schedule': 'early_bird'},
        peer: {'sleep_schedule': 'night_owl'},
      );
      expect(result.percentage, greaterThanOrEqualTo(0));
      expect(result.percentage, lessThanOrEqualTo(100));
    });
  });
}
