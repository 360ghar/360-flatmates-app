import 'package:flatmates_app/core/review/review_prompter.dart';
import 'package:flatmates_app/core/storage/app_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/random_check.dart';

class _FakeReview implements InAppReview {
  int requests = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  bool available = true;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<void> requestReview() async => requests++;
}

void main() {
  late AppPreferences prefs;
  late _FakeReview review;
  var now = DateTime(2026, 10);

  ReviewPrompter build() =>
      ReviewPrompter(prefs, review: review, clock: () => now);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await AppPreferences.create();
    review = _FakeReview();
    now = DateTime(2026, 10);
  });

  test('first success does not prompt', () async {
    await build().onSuccess();
    expect(review.requests, 0);
  });

  test('second success prompts once', () async {
    final p = build();
    await p.onSuccess();
    await p.onSuccess();
    await p.onSuccess();
    expect(review.requests, 1);
  });

  test('prompts again only after the cooldown', () async {
    final p = build();
    await p.onSuccess();
    await p.onSuccess();
    now = now.add(const Duration(days: 119));
    await p.onSuccess();
    expect(review.requests, 1);
    now = now.add(const Duration(days: 2));
    await p.onSuccess();
    expect(review.requests, 2);
  });

  test('recordSuccess counts but does not ask; maybePrompt asks', () async {
    final p = build();
    await p.recordSuccess();
    await p.recordSuccess();
    expect(review.requests, 0);
    await p.maybePrompt();
    expect(review.requests, 1);
    await p.maybePrompt();
    expect(review.requests, 1);
  });

  test('does not record a prompt when the sheet is unavailable', () async {
    review.available = false;
    final p = build();
    await p.onSuccess();
    await p.onSuccess();
    expect(review.requests, 0);
    review.available = true;
    await p.onSuccess();
    expect(review.requests, 1);
  });

  test('overlapping successes ask once', () async {
    final p = build();
    await Future.wait([p.onSuccess(), p.onSuccess(), p.onSuccess()]);
    expect(review.requests, 1);
  });

  test('never asks early or twice within the cooldown', () async {
    await checkRandom(100, (random) async {
      SharedPreferences.setMockInitialValues({});
      prefs = await AppPreferences.create();
      review = _FakeReview();
      var successes = 0;
      final asked = <DateTime>[];
      var prompter = build();
      for (var step = 0; step < 15; step++) {
        now = now.add(Duration(days: random.nextInt(60)));
        review.available = random.nextInt(4) > 0;
        if (random.nextInt(4) == 0) prompter = build(); // the app restarted
        final before = review.requests;
        final together = random.nextInt(3) + 1;
        await Future.wait([
          for (var i = 0; i < together; i++) prompter.onSuccess(),
        ]);
        successes += together;
        final shown = review.requests - before;
        final due =
            successes >= 2 &&
            (asked.isEmpty || now.difference(asked.last).inDays >= 120);
        expect(shown, due && review.available ? 1 : 0);
        if (shown == 1) asked.add(now);
      }
    });
  });
}
