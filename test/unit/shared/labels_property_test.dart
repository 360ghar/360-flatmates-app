import 'package:flatmates_app/features/auth/identifier.dart';
import 'package:flatmates_app/features/listings/listings_repository.dart';
import 'package:flatmates_app/features/shared/presentation/flatmates_avatar.dart';
import 'package:flatmates_app/features/shared/presentation/flatmates_labels.dart';
import 'package:flatmates_app/features/shared/presentation/visit_date_picker_bounds.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/random_check.dart';

/// Whether [text] can be drawn: Flutter refuses a string that holds half of a
/// two-unit character.
bool _isWellFormed(String text) =>
    !text.runes.any((rune) => rune >= 0xD800 && rune <= 0xDFFF);

void main() {
  test('initials of any name are not empty and can be drawn', () async {
    const alphabet = [
      'a',
      'R',
      ' ',
      '\t',
      '.',
      'र',
      'ि',
      '👩‍💻',
      '😀',
      '𝓐',
      'é',
    ];
    await checkRandom(2000, (random) async {
      final name = random.text(alphabet, 6);
      final initials = initialsFromName(name);
      expect(initials.trim(), isNotEmpty, reason: '"$name"');
      expect(_isWellFormed(initials), isTrue, reason: '"$name"');
    });
  });

  test('a short count never shows a ".0" or a thousand thousands', () {
    for (var count = 0; count < 2100000; count += 7) {
      final text = compactCount(count);
      if (text.contains('.0') || RegExp(r'^\d{4}').hasMatch(text)) {
        fail('$count reads as $text');
      }
      final shown =
          double.parse(text.replaceAll(RegExp('[kM]'), '')) *
          (text.endsWith('M') ? 1e6 : (text.endsWith('k') ? 1e3 : 1));
      if ((shown - count).abs() > count * 0.05) fail('$count reads as $text');
    }
  });

  test('every spelling of a phone number gives the same identifier', () async {
    await checkRandom(2000, (random) async {
      final digits = [
        random.pick([6, 7, 8, 9]),
        for (var i = 0; i < 9; i++) random.nextInt(10),
      ].join();
      final spaced = [
        for (final digit in digits.split(''))
          '$digit${random.text(const [' ', '-'], 1)}',
      ].join();
      final typed =
          '${random.pick(['', '0', '91', '+91', '+91 ', '0091', '+91-0'.substring(0, 4)])}'
          '$spaced${random.text(const [' '], 2)}';
      expect(normalizeIdentifier(typed), '+91$digits', reason: '"$typed"');
      expect(normalizeIdentifier('+91$digits'), '+91$digits');
    });
  });

  test('normalizing twice changes nothing, and an email is kept', () async {
    const alphabet = ['0', '9', '1', '+', ' ', '-', '@', '.', 'a'];
    await checkRandom(5000, (random) async {
      final typed = random.text(alphabet, 16);
      final once = normalizeIdentifier(typed);
      expect(normalizeIdentifier(once), once, reason: '"$typed"');
      if (looksLikeEmail(typed)) expect(once, typed.trim());
    });
  });

  // These hold in every time zone; CI runs them in one with summer time.
  test('a date picker always gets first <= initial <= last', () async {
    await checkRandom(5000, (random) async {
      final now = DateTime(
        2026,
      ).add(Duration(minutes: random.nextInt(3 * 366 * 1440)));
      final preferred = random.nextInt(4) == 0
          ? null
          : now.add(Duration(minutes: random.nextInt(800 * 1440) - 400 * 1440));
      final window = random.nextInt(200) + 1;
      final bounds = visitDatePickerBounds(
        now: random.nextBool() ? now.toUtc() : now,
        preferred: random.nextBool() ? preferred?.toUtc() : preferred,
        windowDays: window,
      );
      expect(bounds.first, DateTime(now.year, now.month, now.day));
      expect(bounds.last, DateTime(now.year, now.month, now.day + window));
      expect(bounds.initial.isBefore(bounds.first), isFalse);
      expect(bounds.initial.isAfter(bounds.last), isFalse);
      for (final date in [bounds.first, bounds.initial, bounds.last]) {
        expect(date, DateTime(date.year, date.month, date.day));
      }
    });
  });

  test('a picked date is stored and read back as the same day', () {
    for (var i = 0; i < 2 * 366; i++) {
      final day = DateTime(2027, 1, 1 + i);
      final late = DateTime(2027, 1, 1 + i, 23, 30);
      for (final picked in [day, day.toUtc(), late, late.toUtc()]) {
        final sent = ListingCreateRequest.dateOnly(picked);
        expect(DateTime.parse(sent), day);
      }
    }
  });
}
