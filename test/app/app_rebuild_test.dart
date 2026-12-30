import 'package:flatmates_app/app/app.dart';
import 'package:flatmates_app/app/realtime_event_router.dart';
import 'package:flatmates_app/app/router/app_router.dart';
import 'package:flatmates_app/core/network/connectivity_monitor.dart';
import 'package:flatmates_app/core/providers.dart';
import 'package:flatmates_app/features/auth/auth_controller.dart';
import 'package:flatmates_app/features/bootstrap/bootstrap_controller.dart';
import 'package:flatmates_app/features/settings/settings_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/test_helpers.dart';

void main() {
  testWidgets(
    'a settings change repaints the app only for theme and language',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      var builds = 0;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Builder(
              builder: (context) {
                Theme.of(context);
                builds++;
                return const SizedBox();
              },
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appConfigProvider.overrideWithValue(fakeAppConfig()),
            appPreferencesProvider.overrideWithValue(await testAppPreferences),
            appRouterProvider.overrideWithValue(router),
            authControllerProvider.overrideWith(FakeAuthController.new),
            bootstrapControllerProvider.overrideWith(
              FakeBootstrapController.new,
            ),
            connectivityProvider.overrideWith((_) => Stream.value(true)),
            flatmatesRealtimeEventRouterProvider.overrideWithValue(null),
            settingsControllerProvider.overrideWith(FakeSettingsController.new),
          ],
          child: const App(),
        ),
      );
      await tester.pumpAndSettle();
      builds = 0;

      final settings = ProviderScope.containerOf(
        tester.element(find.byType(SizedBox).first),
      ).read(settingsControllerProvider.notifier);
      await settings.updateNotifPromotions(true);
      expect(await tester.pumpAndSettle(), 1);
      expect(builds, 0);

      await settings.updateThemeMode(ThemeMode.dark);
      await tester.pumpAndSettle();
      expect(builds, greaterThan(0));

      // Any other rebuild of the app leaves the pages alone.
      builds = 0;
      tester.element(find.byType(App)).markNeedsBuild();
      expect(await tester.pumpAndSettle(), 1);
      expect(builds, 0);
    },
  );
}
