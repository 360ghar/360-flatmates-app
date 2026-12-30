import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../contract/api_fixtures.dart';
import '../../helpers/recording_api.dart';
import '../../helpers/test_helpers.dart';
import 'package:flatmates_app/core/providers.dart';
import 'package:flatmates_app/features/auth/auth_controller.dart';
import 'package:flatmates_app/features/bootstrap/bootstrap_controller.dart';
import 'package:flatmates_app/features/listings/create_listing_page.dart';
import 'package:flatmates_app/l10n/gen/app_localizations.dart';

Future<Widget> _routedTestWidget({
  required Widget child,
  List<Override> overrides = const [],
  String initialLocation = '/page',
}) async {
  final prefs = await testAppPreferences;
  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(path: '/alone', builder: (_, _) => child),
      GoRoute(
        path: '/discover',
        builder: (_, _) => const Scaffold(body: Text('home feed')),
      ),
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(body: Text('host')),
        routes: [GoRoute(path: 'page', builder: (_, _) => child)],
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      appConfigProvider.overrideWithValue(fakeAppConfig()),
      appPreferencesProvider.overrideWithValue(prefs),
      authControllerProvider.overrideWith(() => FakeAuthController()),
      bootstrapControllerProvider.overrideWith(() => FakeBootstrapController()),
      ...overrides,
    ],
    child: MaterialApp.router(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      routerConfig: router,
    ),
  );
}

/// The listing the edit form loads, complete enough to pass the steps before
/// the flat step.
Map<String, dynamic> _storedListing() => {
  ...apiFixture('properties', 'detail'),
  'image_urls': [
    'https://cdn.example.com/a.jpg',
    'https://cdn.example.com/b.jpg',
  ],
};

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    resetTestAppPreferences();
  });

  group('CreateListingPage', () {
    testWidgets(
      'both Backs open the home feed when a push tap opened the page',
      (tester) async {
        final backs = {
          'header': () => tester.tap(find.byTooltip('Back')),
          'system': () => tester.binding.handlePopRoute(),
        };
        for (final MapEntry(key: name, value: back) in backs.entries) {
          final widget = await _routedTestWidget(
            child: CreateListingPage(key: ValueKey(name)),
            initialLocation: '/alone',
          );
          await tester.pumpWidget(
            KeyedSubtree(key: ValueKey(name), child: widget),
          );
          await tester.pumpAndSettle();
          expect(find.byType(CreateListingPage), findsOneWidget);

          await back();
          await tester.pumpAndSettle();

          expect(find.text('home feed'), findsOneWidget, reason: name);
        }
      },
    );

    testWidgets('renders society, city, locality inputs on step 0', (
      tester,
    ) async {
      final widget = await _routedTestWidget(child: const CreateListingPage());
      await tester.pumpWidget(widget);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('listing_society_input')), findsOneWidget);
      expect(find.byKey(const Key('listing_city_input')), findsOneWidget);
      expect(find.byKey(const Key('listing_locality_input')), findsOneWidget);
    });

    testWidgets('next button is present', (tester) async {
      final widget = await _routedTestWidget(child: const CreateListingPage());
      await tester.pumpWidget(widget);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('listing_next_button')), findsOneWidget);
    });

    testWidgets('back button is not present on step 0', (tester) async {
      final widget = await _routedTestWidget(child: const CreateListingPage());
      await tester.pumpWidget(widget);
      await tester.pumpAndSettle();

      // On step 0, the back button should not be present.
      expect(find.byKey(const Key('listing_back_button')), findsNothing);
    });

    testWidgets('a floor the server refuses is shown at its field', (
      tester,
    ) async {
      // Tall enough to build every field of a step at once.
      tester.view.physicalSize = const Size(1200, 6000);
      addTearDown(tester.view.reset);
      final recorder = RecordingApi((_) => ok(_storedListing()));
      await tester.pumpWidget(
        await _routedTestWidget(
          child: const CreateListingPage(listingId: 42),
          overrides: [apiClientProvider.overrideWithValue(recorder.client)],
        ),
      );
      await tester.pumpAndSettle();
      Future<void> next() async {
        await tester.tap(find.byKey(const Key('listing_next_button')));
        await tester.pumpAndSettle();
      }

      for (var step = 0; step < 4; step++) {
        await next();
      }
      final floor = find.widgetWithText(TextFormField, 'Floor');
      final totalFloors = find.widgetWithText(TextFormField, 'Total floors');

      await tester.enterText(floor, '-6');
      await tester.enterText(totalFloors, '201');
      await next();
      expect(floor, findsOneWidget, reason: 'stays on the flat step');
      expect(find.text('Use -5 to 200'), findsOneWidget);
      expect(find.text('Use 0 to 200'), findsOneWidget);

      await tester.enterText(floor, '-1');
      await tester.enterText(totalFloors, '4');
      await next();
      expect(floor, findsNothing);
      expect(find.byKey(const Key('listing_rent_input')), findsOneWidget);
    });
  });
}
