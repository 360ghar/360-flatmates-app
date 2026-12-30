import 'package:flatmates_app/features/auth/identifier.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/random_check.dart';

void main() {
  test('a number typed with another country code is not made Indian', () async {
    // Ten digits in all is the length that looks like an Indian number.
    expect(normalizeIdentifier('+49 30 123456'), '+49 30 123456');

    await checkRandom(3000, (random) async {
      final code = random.pick(['1', '33', '44', '49', '65', '966', '971']);
      final typed =
          '+$code ${[for (var i = 0; i < 4 + random.nextInt(9); i++) random.nextInt(10)].join()}';
      expect(normalizeIdentifier(typed), typed);
    });
  });

  test('a short number after +91 is not completed with a second 91', () {
    expect(normalizeIdentifier('+91 98765432'), '+91 98765432');
  });
}
