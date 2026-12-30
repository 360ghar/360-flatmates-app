import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/test_helpers.dart';
import 'package:flatmates_app/core/providers.dart';
import 'package:flatmates_app/features/auth/auth_controller.dart';
import 'package:flatmates_app/features/bootstrap/bootstrap_controller.dart';
import 'package:flatmates_app/features/listings/manage_listing_page.dart';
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
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(body: Text('host')),
        routes: [GoRoute(path: 'page', builder: (_, _) => child)],
      ),
      GoRoute(path: '/alone', builder: (_, _) => child),
      GoRoute(
        path: '/discover',
        builder: (_, _) => const Scaffold(body: Text('home feed')),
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

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    resetTestAppPreferences();
  });

  group('ManageListingPage', () {
    testWidgets('renders new listing button', (tester) async {
      final widget = await _routedTestWidget(child: const ManageListingPage());
      await tester.pumpWidget(widget);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('manage_new_listing_button')),
        findsOneWidget,
      );
    });

    testWidgets('Back opens the home feed when a push tap opened the page', (
      tester,
    ) async {
      final widget = await _routedTestWidget(
        child: const ManageListingPage(),
        initialLocation: '/alone',
      );
      await tester.pumpWidget(widget);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      expect(find.text('home feed'), findsOneWidget);
    });
  });
}
