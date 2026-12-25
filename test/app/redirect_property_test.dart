import 'package:flatmates_app/app/router/app_router.dart';
import 'package:flatmates_app/core/deep_links/deep_link_service.dart';
import 'package:flatmates_app/core/providers.dart';
import 'package:flatmates_app/core/storage/app_preferences.dart';
import 'package:flatmates_app/features/auth/auth_controller.dart';
import 'package:flatmates_app/features/bootstrap/bootstrap_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/test_helpers.dart';

class _Auth extends FakeAuthController {
  void show(AuthState next) => state = next;
}

class _Bootstrap extends FakeBootstrapController {
  @override
  Future<BootstrapData?> build() async => null;

  void show(BootstrapData? data) => state = AsyncValue.data(data);
}

class _Context extends Fake implements BuildContext {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // GoRouter gives up with an error page after 5 redirects in a row.
  const maxHops = 5;

  const signIn = {
    '/enter-phone',
    '/login',
    '/otp',
    '/forgot-password',
    '/reset-password',
  };

  /// Pages that only exist on the way in.
  const gates = {
    ...signIn,
    '/splash',
    '/set-password',
    '/complete-profile',
    '/onboarding',
    '/add-phone',
  };
  const legal = {'/terms-of-service', '/privacy-policy'};

  /// Every path of the route table, with a value for each parameter.
  List<String> allPaths(List<RouteBase> routes, [String parent = '']) => [
    for (final route in routes)
      if (route is GoRoute) ...[
        for (final path in [
          route.path.startsWith('/') ? route.path : '$parent/${route.path}',
        ]) ...[
          path.replaceAll(RegExp(r':\w+'), '7'),
          ...allPaths(route.routes, path),
        ],
      ] else
        ...allPaths(route.routes, parent),
  ];

  late ProviderContainer container;
  late AppPreferences prefs;
  late RouteConfiguration configuration;
  late _Auth auth;
  late _Bootstrap bootstrap;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    resetTestAppPreferences();
    prefs = await testAppPreferences;
    container = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(fakeAppConfig()),
        appPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_Auth.new),
        bootstrapControllerProvider.overrideWith(_Bootstrap.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(DeepLinkService.clearPendingDeepLink);
    configuration = container.read(appRouterProvider).configuration;
    auth = container.read(authControllerProvider.notifier) as _Auth;
    bootstrap =
        container.read(bootstrapControllerProvider.notifier) as _Bootstrap;
    await container.read(bootstrapControllerProvider.future);
  });

  /// The page the redirects of the app end on, and how many there were.
  ({String path, int hops}) follow(String start) {
    var path = start;
    var hops = 0;
    while (hops <= maxHops) {
      final to =
          configuration.topRedirect(
                _Context(),
                GoRouterState(
                  configuration,
                  uri: Uri.parse(path),
                  matchedLocation: path,
                  fullPath: path,
                  pathParameters: const {},
                  pageKey: const ValueKey('page'),
                ),
              )
              as String?;
      if (to == null || to == path) break;
      path = to;
      hops++;
    }
    return (path: path, hops: hops);
  }

  test('a link opened before sign-in waits for the missing fields', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.llfbandit.app_links/messages'),
          (call) async => 'https://the360ghar.com/flatmates/listing/7',
        );
    final links = DeepLinkService(router: container.read(appRouterProvider));
    addTearDown(links.dispose);

    final data = fakeBootstrapData();
    for (final (stage, name, page) in [
      (AuthStage.passwordSetup, 'Test User', '/set-password'),
      (AuthStage.profileCompletion, 'Test User', '/complete-profile'),
      (AuthStage.identifierVerification, '', '/complete-profile'),
    ]) {
      auth.show(
        AuthState(
          status: AuthStatus.authenticated,
          sessionAuthenticated: true,
          authStage: stage,
        ),
      );
      bootstrap.show(
        data.copyWith(profile: data.profile.copyWith(fullName: name)),
      );
      links.init();
      await pumpEventQueue();
      expect(follow('/splash').path, page);

      auth.show(
        const AuthState(
          status: AuthStatus.authenticated,
          authStage: AuthStage.active,
        ),
      );
      bootstrap.show(data);
      expect(follow('/splash').path, '/flat-details/7', reason: '$stage');
      links.dispose();
    }
  });

  test('no account state sends any page around in circles', () async {
    final paths = allPaths(configuration.routes);
    expect(paths, containsAll(['/splash', '/chats/7', '/profile/edit']));

    final base = fakeBootstrapData();
    final bootstraps = [
      null,
      for (final name in ['', 'Test User'])
        for (final onboarded in [false, true])
          for (final mode in ['co_hunter', 'room_poster'])
            for (final phone in [null, '+910000000000'])
              base.copyWith(
                profile: base.profile.copyWith(
                  fullName: name,
                  onboardingCompleted: onboarded,
                  mode: mode,
                  phone: phone,
                ),
              ),
    ];
    var states = 0;
    // The router tells only `checking` and `authenticated` from the rest.
    for (final status in [
      AuthStatus.checking,
      AuthStatus.submitting,
      AuthStatus.authenticated,
    ]) {
      for (final session in [false, true]) {
        for (final stage in AuthStage.values) {
          for (final needsPassword in [false, true]) {
            final authState = AuthState(
              status: status,
              sessionAuthenticated: session,
              authStage: stage,
              needsPassword: needsPassword,
            );
            auth.show(authState);
            for (final data in bootstraps) {
              bootstrap.show(data);
              for (final (doneHere, wantsPhone) in [
                (false, false),
                (true, false),
                (false, true),
                (true, true),
              ]) {
                container.read(addPhonePromptProvider.notifier).set(wantsPhone);
                doneHere
                    ? await prefs.setString(
                        PrefKeys.flatmatesOnboardingCompletedUserId,
                        '${base.profile.id}',
                      )
                    : await prefs.remove(
                        PrefKeys.flatmatesOnboardingCompletedUserId,
                      );
                states++;
                for (final start in paths) {
                  final (:path, :hops) = follow(start);
                  final where =
                      '$start -> $path with $authState, '
                      'profile ${data?.profile}, done here: $doneHere, '
                      'wants phone: $wantsPhone';
                  if (hops > maxHops) fail('goes in circles: $where');

                  // What the last page has to be.
                  final open = signIn.contains(path) || legal.contains(path);
                  if (status == AuthStatus.checking) {
                    if (path != '/splash') fail('still checking: $where');
                  } else if (!authState.isLoggedIn) {
                    if (!open) fail('a page without a session: $where');
                    if (legal.contains(start) && path != start) {
                      fail('the sign-in page links to it: $where');
                    }
                  } else if (needsPassword ||
                      stage == AuthStage.passwordSetup) {
                    if (path != '/set-password') fail('no password: $where');
                  } else if (data == null || stage == AuthStage.unknown) {
                    if (path != '/splash') fail('nothing loaded: $where');
                  } else if (path == '/splash') {
                    fail('stuck on the splash page: $where');
                  } else if (stage == AuthStage.profileCompletion) {
                    if (path != '/complete-profile' &&
                        path != '/profile/edit') {
                      fail('skipped the missing fields: $where');
                    }
                  } else if (stage == AuthStage.active && !wantsPhone) {
                    final entry = gates.contains(start) ? '/discover' : start;
                    if (path != entry) fail('expected $entry: $where');
                  } else if (stage == AuthStage.appOnboarding && !doneHere) {
                    if (start == '/discover' && path != start) {
                      fail('no way to look around: $where');
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
    expect(states, 3 * 2 * 6 * 2 * 17 * 4);
  });
}
