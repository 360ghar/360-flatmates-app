import 'package:flatmates_app/features/auth/identifier.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/random_check.dart';

void main() {
  test('a number typed with another country code is not made Indian', () async {
    // Ten digits in all is the length that looks like an Indian number.
    expect(normalizeIdentifier('+49 30 123456'), '+49 30 123456');
    expect(normalizeIdentifier('(+49) 30 123456'), '(+49) 30 123456');
    // Contact apps put marks around a number that keep it left to right.
    const pasted = '\u202A+49 30 123456\u202C';
    expect(normalizeIdentifier(pasted), pasted);

    await checkRandom(3000, (random) async {
      final code = random.pick(['1', '33', '44', '49', '65', '966', '971']);
      final typed =
          '${random.pick(['', '(', '\u202A', '\u2068('])}+$code ${[for (var i = 0; i < 4 + random.nextInt(9); i++) random.nextInt(10)].join()}';
      expect(normalizeIdentifier(typed), typed);
    });
  });

  test('an Indian number keeps its value in the same spellings', () {
    for (final typed in [
      '(+91) 98765 43210',
      '\u202A+91 98765 43210\u202C',
      '\u202A98765 43210\u202C',
    ]) {
      expect(normalizeIdentifier(typed), '+919876543210');
    }
  });

  test('a short number after +91 is not completed with a second 91', () {
    expect(normalizeIdentifier('+91 98765432'), '+91 98765432');
  });
}
