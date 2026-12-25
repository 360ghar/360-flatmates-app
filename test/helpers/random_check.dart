import 'dart:math';

import 'package:flutter/foundation.dart';

/// Runs [check] [runs] times, each time with a new random source. A failing run
/// prints its seed; pass that seed to repeat only that run.
Future<void> checkRandom(
  int runs,
  Future<void> Function(Random random) check, {
  int? seed,
}) async {
  final first = seed ?? DateTime.now().microsecondsSinceEpoch;
  for (var run = first; run < first + (seed == null ? runs : 1); run++) {
    try {
      await check(Random(run));
    } catch (_) {
      debugPrint('checkRandom: failed with seed $run');
      rethrow;
    }
  }
}

extension RandomPick on Random {
  T pick<T>(List<T> values) => values[nextInt(values.length)];

  /// A string of up to [max] characters, each one taken from [alphabet].
  String text(List<String> alphabet, int max) =>
      List.generate(nextInt(max + 1), (_) => pick(alphabet)).join();
}
