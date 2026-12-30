import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/analytics/analytics_service.dart';
import '../core/app_config/app_config_service.dart';
import '../core/app_config/force_update_page.dart';
import '../core/app_config/optional_update_dialog.dart';
import '../core/app_config/patch_service.dart';
import '../core/campaign_touch.dart';
import '../core/deep_links/deep_link_service.dart';
import '../core/errors/app_failure.dart';
import '../core/network/connectivity_monitor.dart';
import '../core/network/realtime_providers.dart';
import '../core/providers.dart';
import '../core/notifications/notification_service.dart';
import '../core/theme/app_theme.dart';
import '../features/auth/auth_controller.dart';
import '../features/bootstrap/bootstrap_controller.dart';
import '../core/utils/cursor_list_controller.dart';
import '../features/chats/application/chat_list_controllers.dart';
import '../features/notifications/notifications_list_controller.dart';
import '../features/visits/application/visits_list_controller.dart';
import '../features/notifications/notification_route_resolver.dart';
import '../features/settings/settings_controller.dart';
import '../l10n/gen/app_localizations.dart';
import 'realtime_event_router.dart';
import 'account_scope.dart';
import 'router/app_router.dart';

class App extends ConsumerStatefulWidget {
  const App({super.key});

  @override
  ConsumerState<App> createState() => _AppState();
}

class _AppState extends ConsumerState<App> with WidgetsBindingObserver {
  CampaignTouch? _campaign;
  DeepLinkService? _deepLinkService;
  bool _appConfigChecked = false;
  bool _patchCheckInFlight = false;

  // Built once: with a new theme object MaterialApp fades every widget from the
  // old theme to the new one, frame by frame, even when both look the same.
  final _lightTheme = AppTheme.build(brightness: Brightness.light);
  final _darkTheme = AppTheme.build(brightness: Brightness.dark);

  // Local notifications are initialized in bootstrap() before runApp().
  // NotificationService.initialize() is called after auth login (see ref.listen below).

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Deep link service is initialized after the first frame so that
    // GoRouter is available via the provider.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final router = ref.read(appRouterProvider);
      _campaign = ref.read(campaignTouchProvider);
      _campaign?.onCapture = () =>
          ref.read(apiClientProvider).recordCustomerSession();
      _deepLinkService = DeepLinkService(router: router, campaign: _campaign)
        ..init();
      NotificationService.onPendingRoute = _onNotificationTapped;
      // A tap that arrived before this frame is still pending.
      _onNotificationTapped();
      _checkAppConfig();
      unawaited(_checkShorebirdPatch());
      ref.read(analyticsServiceProvider).logAppOpen();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    NotificationService.onPendingRoute = null;
    _campaign?.onCapture = null;
    _deepLinkService?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // Shorebird downloads patches in the background while the app runs, so a
    // patch can land mid-session. Checked before the bootstrap guard below —
    // a pending patch is worth announcing regardless of login state.
    unawaited(_checkShorebirdPatch());
    _onNotificationTapped();
  }

  /// Navigates to a tapped notification's route once bootstrap is ready.
  /// If bootstrap is still loading, the bootstrap listener in [build]
  /// consumes the route when data arrives.
  void _onNotificationTapped() {
    if (!mounted) return;
    if (ref.read(bootstrapControllerProvider).valueOrNull == null) return;
    _navigateFromPendingNotification(ref.read(appRouterProvider));
  }

  Future<void> _checkAppConfig() async {
    if (_appConfigChecked) return;

    final configService = ref.read(appConfigServiceProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final result = await configService.checkForUpdates();

    if (!mounted || result == null) {
      // Version check failed — let the app continue normally.
      _appConfigChecked = true;
      return;
    }

    final status = await configService.resolveUpdateStatus(result);

    if (!mounted) {
      _appConfigChecked = true;
      return;
    }

    switch (status) {
      case AppUpdateStatus.forceUpdate:
        final downloadUrl = result.downloadUrl;
        if (downloadUrl == null || downloadUrl.isEmpty) {
          _appConfigChecked = true;
          return;
        }
        unawaited(analytics.logForceUpdateShown());
        _presentWithRootNavigator((navContext) {
          unawaited(
            Navigator.of(navContext).pushAndRemoveUntil(
              MaterialPageRoute(
                builder: (_) => ForceUpdatePage(updateUrl: downloadUrl),
              ),
              (_) => false,
            ),
          );
        });
      case AppUpdateStatus.optionalUpdate:
        final downloadUrl = result.downloadUrl;
        if (downloadUrl == null || downloadUrl.isEmpty) {
          _appConfigChecked = true;
          return;
        }
        unawaited(analytics.logOptionalUpdateShown());
        _presentWithRootNavigator((navContext) {
          unawaited(
            OptionalUpdateDialog.show(
              navContext,
              updateUrl: downloadUrl,
              message: result.releaseNotes ?? '',
              onDismiss: () {
                final version = result.latestVersion;
                if (version != null) {
                  configService.dismissOptionalUpdate(version);
                }
              },
            ),
          );
        });
      case AppUpdateStatus.upToDate:
        break;
    }

    _appConfigChecked = true;
  }

  /// Tells the user once when Shorebird has downloaded an OTA patch that is
  /// waiting on a restart.
  ///
  /// Shorebird applies patches on the next cold start, never to the running
  /// isolate — so a user who only ever backgrounds the app would otherwise sit
  /// on the unpatched build indefinitely. No-ops on any build without the
  /// updater (debug, `flutter run`, non-Shorebird release).
  Future<void> _checkShorebirdPatch() async {
    // The first-frame callback and a fast resume can overlap. Without this
    // guard both calls could clear shouldNudgeForPatch() before either marks
    // the patch as seen, and the user would get the same message twice.
    if (_patchCheckInFlight) return;
    _patchCheckInFlight = true;
    try {
      await _presentPatchNudgeIfPending();
    } finally {
      _patchCheckInFlight = false;
    }
  }

  Future<void> _presentPatchNudgeIfPending() async {
    final patches = ref.read(patchServiceProvider);
    final pending = await patches.pendingPatchNumber();
    if (pending == null) return;
    if (!patches.shouldNudgeForPatch(pending)) return;
    if (!mounted) return;

    // Mark before presenting: _presentWithRootNavigator may defer across
    // frames, and the nudge must not be re-armed by a resume in between.
    await patches.markPatchNudged(pending);
    if (!mounted) return;

    _presentWithRootNavigator((navContext) {
      final messenger = ScaffoldMessenger.maybeOf(navContext);
      if (messenger == null) {
        debugPrint('App._checkShorebirdPatch: no ScaffoldMessenger');
        return;
      }
      // Informational only — Flutter cannot restart itself, so offering an
      // action button here would be a control that does nothing.
      messenger.showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(navContext).patchReadyMessage),
          duration: const Duration(seconds: 6),
        ),
      );
      unawaited(ref.read(analyticsServiceProvider).logPatchReadyShown(pending));
    });
  }

  /// _AppState sits above [MaterialApp.router] — use the GoRouter root
  /// navigator so dialogs/pages have a valid [Navigator] ancestor.
  void _presentWithRootNavigator(
    void Function(BuildContext navContext) present,
  ) {
    void tryPresent([int attemptsLeft = 5]) {
      if (!mounted) return;
      final navContext = rootNavigatorKey.currentContext;
      if (navContext != null) {
        present(navContext);
        return;
      }
      if (attemptsLeft <= 0) {
        debugPrint('App._presentWithRootNavigator: root navigator unavailable');
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        tryPresent(attemptsLeft - 1);
      });
    }

    tryPresent();
  }

  @override
  Widget build(BuildContext context) {
    final (themeMode, language) = ref.watch(
      settingsControllerProvider.select((s) => (s.themeMode, s.locale)),
    );
    final router = ref.watch(appRouterProvider);

    // Activate Realtime event stream and provider invalidation router.
    ref.watch(flatmatesRealtimeEventRouterProvider);

    // Gate Realtime on device connectivity so DNS/host-lookup failures while
    // offline do not thrash reconnects (and resume cleanly when online).
    ref.listen<AsyncValue<bool>>(connectivityProvider, (previous, next) {
      final online = next.valueOrNull;
      if (online == null) return;
      final service = ref.read(flatmatesRealtimeServiceProvider);
      service.setNetworkAvailable(online);
      if (online && ref.read(authControllerProvider).isLoggedIn) {
        _connectRealtimeIfReady();
        if (previous?.valueOrNull == false) _refetchAfterReconnect();
      }
    });

    ref.listen<AsyncValue<BootstrapData?>>(bootstrapControllerProvider, (
      _,
      next,
    ) {
      final error = next.asError?.error;
      if (error is AuthExpiredFailure) {
        unawaited(
          ref.read(authControllerProvider.notifier).signOut().catchError((
            Object error,
            StackTrace stackTrace,
          ) {
            debugPrint('App.bootstrap auth-expired signOut failed: $error');
          }),
        );
      }

      // Connect Realtime once bootstrap has a profile id (channel name source).
      final data = next.valueOrNull;
      if (data != null && ref.read(authControllerProvider).isLoggedIn) {
        _connectRealtimeIfReady();
      }

      // Cold-start / late push deep-link: consume pending route whenever
      // bootstrap becomes ready (not a permanent one-shot).
      if (data != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _navigateFromPendingNotification(router);
        });
      }
    });

    // React only to the login/logout *transition*, not to every auth-state
    // emission. Bootstrap fetches /users/me/auth-state and calls
    // updateGateStage(), which re-emits AuthState — so an unguarded listener
    // here would re-refresh bootstrap on every fetch and loop infinitely
    // (each cycle also re-firing logLogin, notification init, and Realtime).
    ref.listen<AuthState>(authControllerProvider, (previous, next) {
      final wasLoggedIn = previous?.isLoggedIn ?? false;
      final isLoggedIn = next.isLoggedIn;
      final completedPasswordGate =
          wasLoggedIn &&
          isLoggedIn &&
          (previous?.needsPassword ?? false) &&
          !next.needsPassword;

      if (completedPasswordGate) {
        _refreshBootstrapAfterAuth('password-gate');
      } else if (isLoggedIn == wasLoggedIn &&
          isLoggedIn &&
          _bootstrapNeedsRefresh()) {
        _refreshBootstrapAfterAuth('auth-resume');
      }

      if (isLoggedIn == wasLoggedIn) return;

      if (isLoggedIn) {
        // The settings read the server values of the account that signed in.
        unawaited(ref.read(settingsControllerProvider.notifier).load());
        _logLoginSafely();
        _initializeNotificationsSafely();
        // Realtime needs the numeric profile id from bootstrap — connect
        // when bootstrap data is already present, otherwise bootstrap listener
        // above will connect once profile id is available.
        _connectRealtimeIfReady();
      } else {
        ref.read(notificationServiceProvider).dispose();
        ref.read(flatmatesRealtimeServiceProvider).disconnect();
        ref.read(pendingPhoneProvider.notifier).set(null);
        ref.read(addPhonePromptProvider.notifier).set(false);
        ref.read(bootstrapControllerProvider.notifier).clear();
        _clearAccountScopedStateAfterFrame();
      }
    });

    return MaterialApp.router(
      title: '360 FlatMates',
      debugShowCheckedModeBanner: false,
      theme: _lightTheme,
      darkTheme: _darkTheme,
      themeMode: themeMode,
      locale: language,
      routerConfig: router,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      // Text follows the user's size up to 2x. Beyond that, display type
      // breaks words mid-line and single-line controls truncate.
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        maxScaleFactor: 2,
        child: OfflineBanner(child: child ?? const SizedBox.shrink()),
      ),
    );
  }

  /// Back online: refetch the lists that realtime would have kept fresh, and
  /// bootstrap if it failed while offline.
  ///
  /// The lists are refreshed in place rather than invalidated: invalidation
  /// drops the rows the user is looking at, so a transient failure after
  /// reconnect left blank / error screens even though good data was on screen
  /// moments earlier. [refreshKeepingListFromWidget] keeps the current rows
  /// until the refetch lands and keeps them (plus the error) if it fails. A
  /// provider that was never read is skipped — its first read fetches anyway.
  void _refetchAfterReconnect() {
    unawaited(
      Future.wait<void>([
        refreshKeepingListFromWidget(ref, conversationsListControllerProvider),
        refreshKeepingListFromWidget(ref, incomingLikesListControllerProvider),
        refreshKeepingListFromWidget(ref, outgoingLikesListControllerProvider),
        refreshKeepingListFromWidget(ref, notificationsListControllerProvider),
        refreshKeepingListFromWidget(ref, visitsListControllerProvider),
      ]).catchError((Object error, StackTrace stackTrace) {
        debugPrint('App._refetchAfterReconnect failed: $error');
        return const <void>[];
      }),
    );
    if (ref.read(bootstrapControllerProvider).hasError) {
      _refreshBootstrapAfterAuth('reconnect');
    }
  }

  bool _bootstrapNeedsRefresh() {
    final bootstrap = ref.read(bootstrapControllerProvider);
    final auth = ref.read(authControllerProvider);
    return !bootstrap.isLoading &&
        (bootstrap.valueOrNull == null ||
            bootstrap.hasError ||
            auth.authStage == AuthStage.unknown);
  }

  void _refreshBootstrapAfterAuth(String source) {
    if (ref.read(bootstrapControllerProvider).isLoading) {
      return;
    }
    unawaited(
      ref.read(bootstrapControllerProvider.notifier).refresh().catchError((
        Object error,
        StackTrace stackTrace,
      ) {
        debugPrint('App.$source bootstrap refresh failed: $error');
      }),
    );
  }

  void _logLoginSafely() {
    try {
      unawaited(
        ref.read(analyticsServiceProvider).logLogin().catchError((
          Object error,
          StackTrace stackTrace,
        ) {
          debugPrint('App.login analytics failed: $error');
        }),
      );
    } catch (error) {
      debugPrint('App.login analytics failed: $error');
    }
  }

  void _initializeNotificationsSafely() {
    try {
      unawaited(
        ref.read(notificationServiceProvider).initialize().catchError((
          Object error,
          StackTrace stackTrace,
        ) {
          debugPrint('App.login notification init failed: $error');
        }),
      );
    } catch (error) {
      debugPrint('App.login notification init failed: $error');
    }
  }

  void _connectRealtimeIfReady() {
    try {
      final bootstrap = ref.read(bootstrapControllerProvider).valueOrNull;
      final profileId = bootstrap?.profile.id;
      if (profileId == null || profileId <= 0) return;

      final realtime =
          bootstrap?.realtime ??
          FlatmatesRealtimeConfig.fallbackForUser(profileId);
      if (realtime.channel.isEmpty) return;

      final online = ref.read(connectivityProvider).valueOrNull ?? true;
      final service = ref.read(flatmatesRealtimeServiceProvider);
      service.setNetworkAvailable(online);

      final tokenProvider = ref.read(authTokenProviderProvider);
      service.connect(
        channelName: realtime.channel,
        tokenRefresher: () => tokenProvider.getAccessToken(),
        privateChannel: realtime.privateChannel,
        events: realtime.events.isNotEmpty ? realtime.events : null,
      );
    } catch (error) {
      debugPrint('App.login Realtime connect failed: $error');
    }
  }

  /// Drops the signed-out account's data from memory and disk (see
  /// [clearAccountScopedState]). Runs after the frame: the router has left the
  /// signed-in screens by then, so the providers it invalidates have no
  /// listener to refetch them with no session.
  void _clearAccountScopedStateAfterFrame() {
    final container = ProviderScope.containerOf(context, listen: false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(
        clearAccountScopedState(container).catchError((Object error) {
          debugPrint('App.logout clear account state failed: $error');
        }),
      );
    });
  }

  void _navigateFromPendingNotification(GoRouter router) {
    final rawRoute = NotificationService.consumePendingRoute();
    if (rawRoute == null || rawRoute.isEmpty) return;

    final route = resolveNotificationRoute(route: rawRoute, type: rawRoute);
    if (route == null || route.isEmpty) return;

    final analytics = ref.read(analyticsServiceProvider);
    analytics.logNotificationOpened();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      router.go(route);
    });
  }
}
