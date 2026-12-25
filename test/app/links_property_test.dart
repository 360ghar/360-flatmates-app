import 'dart:math';

import 'package:flatmates_app/app/router/app_router.dart';
import 'package:flatmates_app/core/campaign_touch.dart';
import 'package:flatmates_app/core/deep_links/deep_link_service.dart';
import 'package:flatmates_app/core/providers.dart';
import 'package:flatmates_app/features/auth/auth_controller.dart';
import 'package:flatmates_app/features/bootstrap/bootstrap_controller.dart';
import 'package:flatmates_app/features/notifications/notification_route_resolver.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/random_check.dart';
import '../helpers/test_helpers.dart';

/// A link as a chat app, an email or a mistake can produce it.
String _link(Random random) {
  const pieces = [
    '/flatmates',
    '/listing',
    '/chat',
    '/visits',
    '/post',
    '/7',
    '/0',
    '/007', //
    '/99999999999999999999',
    '/',
    '//',
    '..',
    '%',
    '%zz',
    '%2F',
    ' ',
    '#',
    '?', //
    '?city=', 'Pune', '&', '=', ':', '@', 'é', '😀', 'utm_source=', 'ref=',
    'utm_campaign=', 'Diwali2026-10-20', 'Diwali2026-13-45', '9876500000',
    '98-76-50-00-00', '+91 98765 00000', 'someone@example.com', 'spring',
  ];
  final start = random.pick([
    '', '/', 'https://the360ghar.com', 'com.the360ghar.flatmates360:/', //
    'com.the360ghar.flatmates360://chat', 'javascript:', 'https://other.test',
  ]);
  return start + random.text(pieces, 7);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a link of any shape opens a page of the app or nothing', () async {
    SharedPreferences.setMockInitialValues({});
    resetTestAppPreferences();
    final prefs = await testAppPreferences;
    final container = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(fakeAppConfig()),
        appPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(FakeAuthController.new),
        bootstrapControllerProvider.overrideWith(FakeBootstrapController.new),
      ],
    );
    addTearDown(container.dispose);
    final routes = container.read(appRouterProvider).configuration;
    bool exists(String path) => !routes.findMatch(Uri.parse(path)).isError;
    expect(exists('/no-such-page'), isFalse);

    const types = [
      'new_match',
      'flatmate_new_match',
      'new_message',
      'flatmate_new_message', //
      'listing_approved', 'flatmate_listing_approved', 'visit_scheduled',
      'flatmate_visit_scheduled', 'visit_confirmed', 'flatmate_visit_confirmed',
      'something_new',
    ];
    var opened = 0;
    await checkRandom(5000, (random) async {
      final link = _link(random);
      final uri = Uri.tryParse(link);
      final fromLink = uri == null
          ? null
          : DeepLinkService.internalPathForUri(uri);
      final fromType = resolveNotificationRoute(
        type: random.pick(types),
        referenceId: random.nextBool() ? null : random.nextInt(1000),
      );
      for (final path in [fromLink, fromType]) {
        if (path == null) continue;
        opened++;
        expect(exists(path), isTrue, reason: '$link opens $path');
      }
      // The server names the page itself here: never throws, stays in the app.
      final route = resolveNotificationRoute(route: link, type: '');
      expect(route, anyOf(isNull, startsWith('/')), reason: link);
      if (route != null) routes.findMatch(Uri.parse(route));
    });
    expect(opened, greaterThan(1000));
  });

  test('campaign labels never carry a contact or a long number', () async {
    await checkRandom(5000, (random) async {
      final link = Uri.tryParse(_link(random));
      if (link == null) return;
      final touch = CampaignTouch()..capture(link);
      for (final MapEntry(:key, :value) in touch.take().entries) {
        expect(value.length, lessThanOrEqualTo(64), reason: '$link');
        expect(value, isNot(contains('@')), reason: '$link');
        final digits = value.replaceAll(RegExp(r'\D'), '').length;
        final dated = RegExp(r'^[A-Za-z_-]+20\d\d-\d\d-\d\d$').hasMatch(value);
        expect(
          digits < 7 || (key == 'campaign' && dated),
          isTrue,
          reason: '$link',
        );
      }
    });
  });
}
