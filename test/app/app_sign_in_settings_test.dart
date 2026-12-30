import 'package:flatmates_app/app/app.dart';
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

import '../helpers/recording_api.dart';
import '../helpers/test_helpers.dart';

void main() {
  testWidgets('signing in reads the settings of the account once', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final api = RecordingApi(
      (request) => request.path == '/users/privacy-settings'
          ? ok({'hide_last_name': true})
          : ok(<String, Object?>{}),
    );
    final router = GoRouter(
      routes: [GoRoute(path: '/', builder: (_, _) => const SizedBox())],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appConfigProvider.overrideWithValue(fakeAppConfig()),
          appPreferencesProvider.overrideWithValue(await testAppPreferences),
          apiClientProvider.overrideWithValue(api.client),
          appRouterProvider.overrideWithValue(router),
          authControllerProvider.overrideWith(FakeAuthController.new),
          bootstrapControllerProvider.overrideWith(FakeBootstrapController.new),
          connectivityProvider.overrideWith((_) => Stream.value(true)),
        ],
        child: const App(),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(App)),
    );
    Iterable<Object> reads(String path) => api.to('GET', path);
    expect(reads('/users/notification-settings'), isEmpty);
    expect(reads('/users/privacy-settings'), isEmpty);

    await container
        .read(authControllerProvider.notifier)
        .verifyOtp(phone: '', otp: '');
    await tester.pumpAndSettle();
    expect(reads('/users/notification-settings'), hasLength(1));
    expect(reads('/users/privacy-settings'), hasLength(1));
    expect(container.read(settingsControllerProvider).hideLastName, isTrue);
  });
}
