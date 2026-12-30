import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates_app/l10n/gen/app_localizations.dart';

void main() {
  for (final locale in AppLocalizations.supportedLocales) {
    test('the listing help names the menu row and the button ($locale)', () {
      final text = lookupAppLocalizations(locale);
      expect(text.helpFaqListingBody, contains(text.manageListingsTitle));
      expect(text.helpFaqListingBody, contains(text.postListingTitle));
    });
  }
}
