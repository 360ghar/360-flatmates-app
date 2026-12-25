import 'dart:convert';
import 'dart:io';

import 'package:flatmates_app/core/compatibility/compatibility_engine.dart';
import 'package:flutter_test/flutter_test.dart';

/// The fixture is a copy of `tests/fixtures/flatmates_compatibility_golden.json`
/// in the backend repo, written there by `scripts/gen_compatibility_golden.py`.
void main() {
  final golden =
      jsonDecode(
            File(
              'test/fixtures/flatmates_compatibility_golden.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;

  for (final raw in golden['cases'] as List) {
    final testCase = raw as Map<String, dynamic>;
    test('same score as the backend: ${testCase['name']}', () {
      final expected = testCase['expected'] as Map<String, dynamic>;
      final result = CompatibilityEngine.calculate(
        user: (testCase['user'] as Map).cast(),
        peer: (testCase['peer'] as Map).cast(),
      );

      expect(result.percentage, expected['percentage'] ?? 0);

      // The backend also lists the questions nobody can compare.
      final compared = (expected['dimensions'] as List)
          .cast<Map<String, dynamic>>()
          .where((d) => d['user_value'] != null && d['peer_value'] != null)
          .toList();
      expect(
        [
          for (final d in result.dimensions)
            [d.key, d.weight, d.userValue, d.peerValue, d.score, d.isMatch],
        ],
        [
          for (final d in compared)
            [
              d['name'],
              d['weight'],
              d['user_value'],
              d['peer_value'],
              d['score'],
              d['match'],
            ],
        ],
      );

      // The backend's chips are labels, ours are translation keys.
      final chipKeys = [
        for (final label in expected['top_match_chips'] as List)
          (label as String).toLowerCase().replaceAll(' ', '_'),
      ];
      expect(result.topMatchChips, [
        for (final key in chipKeys)
          result.dimensions.singleWhere((d) => d.key == key).summary,
      ]);
    });
  }
}
