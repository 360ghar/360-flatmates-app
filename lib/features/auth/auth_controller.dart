import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart'
    show GoogleSignInException, GoogleSignInExceptionCode;
import 'package:supabase_flutter/supabase_flutter.dart'
    show
        AuthChangeEvent,
        AuthException,
        AuthRetryableFetchException,
        AuthSessionMissingException;

import '../../core/domain/wire_enums.dart';
import '../../core/errors/app_failure.dart';
import '../../core/notifications/notification_service.dart';
import '../../core/providers.dart';
import '../../core/providers/mutable_notifier.dart';
import '../../core/storage/app_preferences.dart';
import '../discover/application/property_listing_seed_store.dart';
import '../listings/listings_repository.dart';
import 'data/auth_repository.dart';
import 'domain/auth_state.dart';
import 'identifier.dart';
import 'last_auth_method.dart';

export 'domain/auth_state.dart';

/// Identifier held between auth steps (phone/email) while the user verifies OTP.
final pendingPhoneProvider =
    NotifierProvider<MutableNotifier<String?>, String?>(
      () => MutableNotifier(null),
    );

/// One-shot signal that a freshly signed-in Google account has no phone yet,
/// so the router should route into the skippable `/add-phone` step. Cleared
/// when the user adds a phone or skips.
final addPhonePromptProvider = NotifierProvider<MutableNotifier<bool>, bool>(
  () => MutableNotifier(false),
);

/// Supabase auth events. A provider so tests can inject a stream.
final supabaseAuthEventsProvider = Provider<Stream<AuthChangeEvent>>(
  (ref) => ref.watch(authRepositoryProvider).authEvents,
);

class AuthController extends Notifier<AuthState> {
  StreamSubscription<String?>? _tokenSubscription;

  /// Whether the identifier resolved by the last [checkIdentifierStatus] call
  /// already has a password. Drives the mandatory set-password step after an
  /// OTP verify: an unknown identifier (signup) or a known-but-passwordless
  /// account must set a password before entering the app. Defaults to true so
  /// flows that bypass the state-machine never force a spurious step.
  bool _resolvedHasPassword = true;

  @override
  AuthState build() {
    _watchTokenClears();
    _watchSupabaseSignOut();
    Future<void>.microtask(checkSession);
    return const AuthState(status: AuthStatus.checking);
  }

  AuthRepository get _repository => ref.read(authRepositoryProvider);
  LastAuthMethodStore get _lastMethod => ref.read(lastAuthMethodStoreProvider);
  AppPreferences get _prefs => ref.read(appPreferencesProvider);

  Future<void> _setPendingPasswordSetup(bool value) async {
    if (value) {
      await _prefs.setBool(PrefKeys.pendingPasswordSetup, true);
    } else {
      await _prefs.remove(PrefKeys.pendingPasswordSetup);
    }
  }

  /// Whether Supabase still holds a *usable* session.
  ///
  /// An already-expired session does not count. `AuthTokenProvider` clears
  /// token storage (which emits `null` on the stream below) when a refresh is
  /// rejected, and Supabase does not reliably drop `currentSession` in that
  /// case — treating the dead session as live would strand the user on
  /// `authenticated` with no route back to login.
  bool get _hasLiveSession {
    try {
      final session = _repository.currentSession;
      return session != null && !session.isExpired;
    } catch (e) {
      // Supabase not initialised (tests, config error): no live session.
      debugPrint('AuthController._hasLiveSession: $e');
      return false;
    }
  }

  void _watchTokenClears() {
    _tokenSubscription = ref
        .read(authTokenStorageProvider)
        .changes
        .listen(
          (token) {
            // Only treat a null token as a real logout when there is genuinely
            // no live session. A stale/async null can be buffered on this
            // broadcast stream (e.g. from an unauthenticated startup request
            // that cleared the session) and delivered AFTER a fresh login has
            // set `authenticated` — without the session guard it would clobber
            // the just-authenticated state and bounce the user back to login.
            // A fresh login's session is not expired, so the guard still
            // protects it.
            if (token == null &&
                state.isLoggedIn &&
                state.status != AuthStatus.submitting &&
                !_hasLiveSession) {
              unawaited(_clearOwnerScopedData());
              state = const AuthState(status: AuthStatus.unauthenticated);
            }
          },
          onError: (error) {
            debugPrint('AuthController._watchTokenClears stream error: $error');
            if (state.status != AuthStatus.submitting && !_hasLiveSession) {
              unawaited(_clearOwnerScopedData());
              state = const AuthState(status: AuthStatus.unauthenticated);
            }
          },
        );

    ref.onDispose(() {
      _tokenSubscription?.cancel();
    });
  }

  /// Server-side sign-out or a revoked refresh token arrives as a Supabase
  /// `signedOut` event. Without this, the app would only notice on the next
  /// failed request.
  void _watchSupabaseSignOut() {
    final sub = ref
        .read(supabaseAuthEventsProvider)
        .listen(
          (event) {
            if (event != AuthChangeEvent.signedOut) return;
            final busy = state.status == AuthStatus.submitting;
            if (!state.isLoggedIn || busy) return;
            if (_hasLiveSession) return;
            unawaited(_clearOwnerScopedData());
            state = const AuthState(status: AuthStatus.unauthenticated);
          },
          onError: (Object error) {
            debugPrint('AuthController._watchSupabaseSignOut error: $error');
          },
        );
    ref.onDispose(sub.cancel);
  }

  Future<void> checkSession() async {
    try {
      final session = _repository.currentSession;
      if (session == null) {
        state = const AuthState(status: AuthStatus.unauthenticated);
        return;
      }
      final needsPassword = _prefs.getBool(PrefKeys.pendingPasswordSetup);
      state = AuthState(
        status: AuthStatus.authenticated,
        phone: _repository.currentPhone,
        sessionAuthenticated: true,
        needsPassword: needsPassword,
      );
    } catch (e) {
      debugPrint('AuthController.checkSession failed: $e');
      state = const AuthState(status: AuthStatus.unauthenticated);
    }
  }

  void clearError() {
    if (state.status == AuthStatus.error) {
      state = state.copyWith(
        status: state.sessionAuthenticated
            ? AuthStatus.authenticated
            : AuthStatus.unauthenticated,
        errorMessage: null,
      );
    }
  }

  /// Updates the auth gate stage from the backend's `/users/me/auth-state`.
  /// Called by [BootstrapController] after bootstrap data is fetched. The
  /// router reads [AuthState.authStage] to route profile-completion and
  /// onboarding screens.
  ///
  /// No-ops when the stage and missing fields are unchanged. Riverpod's
  /// `Notifier` notifies on every assignment regardless of value equality, so
  /// without this guard a repeated identical stage would re-emit and ripple
  /// through every auth-state listener on each bootstrap refresh.
  void updateGateStage(
    AuthStage stage, {
    List<String> missingFields = const [],
  }) {
    final next = state.copyWith(
      authStage: stage,
      missingProfileFields: missingFields,
    );
    if (next == state) return;
    state = next;
  }

  /// Returns a resolvable key for [resolveAuthError] in the presentation layer.
  ///
  /// Prefixes AppFailure labels with `failure:` so the UI can map them back
  /// to localized user messages. Maps Supabase [AuthException] (OTP errors)
  /// and [StateError] (missing session) to specific keys so the user sees a
  /// meaningful message instead of the generic "Something went wrong".
  ///
  /// Pass [authOp] to disambiguate Supabase [AuthException]s by operation:
  /// `'password'` (wrong password on sign-in) → `invalid_credentials`,
  /// `'verify'` (OTP verify) → `otp_invalid`, any other → `auth`. For
  /// `'social'` (Google, Apple) every unexpected error is an `auth` failure.
  String _userSafeMessage(Object error, {String? authOp}) {
    // Every auth catch routes through here, so this one log covers them all.
    debugPrint('AuthController${authOp == null ? '' : '.$authOp'}: $error');
    if (error is AppFailure) {
      // 5xx detail is never shown (English-only, may leak internals); the
      // label below resolves to the localized server error.
      final detail = switch (error) {
        AuthExpiredFailure(:final serverMessage) ||
        PermissionFailure(:final serverMessage) ||
        NotFoundFailure(:final serverMessage) ||
        ConflictFailure(:final serverMessage) ||
        RateLimitFailure(:final serverMessage) ||
        UnknownFailure(:final serverMessage) => serverMessage,
        _ => null,
      };
      if (detail != null) return 'failure:${error.label}|$detail';
      return 'failure:${error.label}';
    }
    if (error is AuthException) {
      if (error.statusCode == '429' || error.code == 'too_many_requests') {
        return 'failure:rate_limit';
      }
      if (error is AuthRetryableFetchException) {
        // No status: the request never reached the server.
        return error.statusCode == null ? 'failure:network' : 'failure:server';
      }
      if (error is AuthSessionMissingException) {
        return 'failure:auth_session_missing';
      }
      return switch (error.code) {
        'weak_password' ||
        'same_password' ||
        'phone_exists' => 'failure:${error.code}',
        // Only a sign-in can have a wrong password, and only a verify can
        // have a wrong code.
        _ when authOp == 'password' => 'failure:invalid_credentials',
        _ when authOp == 'verify' => 'failure:otp_invalid',
        _ => 'failure:auth',
      };
    }

    if (error is StateError) {
      final msg = error.message.toLowerCase();
      if (msg.contains('session missing') || msg.contains('no current user')) {
        return 'failure:auth_session_missing';
      }
      return 'failure:unknown';
    }
    if (authOp == 'social') return 'failure:auth';
    debugPrint(
      'AuthController._userSafeMessage: unhandled ${error.runtimeType}: $error',
    );
    return 'failure:unknown';
  }

  /// Runs one auth step: shows it as submitting, then lets [step] do the work
  /// and set the next state. Returns false when it failed (the message is on
  /// the state) or when the user closed the Google or Apple sheet.
  Future<bool> _submit(
    Future<void> Function() step, {
    String? authOp,
    String? phone,
    String? identifier,
    AuthChannel? channel,
  }) async {
    state = state.copyWith(
      status: AuthStatus.submitting,
      errorMessage: null,
      phone: phone ?? state.phone,
      identifier: identifier ?? state.identifier,
      channel: channel ?? state.channel,
    );
    try {
      await step();
      return true;
    } catch (error) {
      final cancelled =
          error is AppleSignInCancelled ||
          (error is GoogleSignInException &&
              error.code == GoogleSignInExceptionCode.canceled);
      state = cancelled
          ? state.copyWith(status: AuthStatus.unauthenticated)
          : state.copyWith(
              status: AuthStatus.error,
              errorMessage: _userSafeMessage(error, authOp: authOp),
            );
      return false;
    }
  }

  /// The end of every sign-in: remembers [method] locally and on the backend,
  /// drops the pending set-password step and enters the app.
  Future<void> _enterApp(
    AuthMethod method, {
    String? identifier,
    String? phone,
  }) async {
    await _lastMethod.write(method, identifier: identifier);
    await _repository.recordLastMethod(method);
    await _setPendingPasswordSetup(false);
    state = AuthState(
      status: AuthStatus.authenticated,
      phone: phone ?? _repository.currentPhone,
      sessionAuthenticated: true,
    );
  }

  // ---------------------------------------------------------------------------
  // State-machine: identifier → status
  // ---------------------------------------------------------------------------

  /// Resolves the identifier against `POST /auth/identifier-status`. Sets the
  /// resolved [AuthChannel] / verified flag on the state and returns the
  /// status so the UI can branch to login / otp / signup. Returns null on
  /// failure (state is set to error).
  Future<IdentifierStatus?> checkIdentifierStatus(String identifier) async {
    IdentifierStatus? status;
    await _submit(identifier: identifier, () async {
      final found = await _repository.checkIdentifierStatus(identifier);
      // Unknown identifier (signup) has no password; a known account reports
      // its own has_password. Remembered so the post-OTP step can be forced.
      _resolvedHasPassword = found.exists && found.hasPassword;
      state = state.copyWith(
        status: AuthStatus.unauthenticated,
        channel: found.channel,
        identifierVerified: found.verified,
        phone: found.channel == AuthChannel.phone ? identifier : state.phone,
      );
      status = found;
    });
    return status;
  }

  /// Runs the entry step for [identifier]: resolves its status, sends an OTP
  /// when the next step needs one, and returns the route to open next.
  /// `route` is null when a step failed (the error is on the state).
  /// `unverified` is true for an existing account that is not verified.
  Future<({String? route, bool unverified})> startIdentifierFlow(
    String identifier,
  ) async {
    final status = await checkIdentifierStatus(identifier);
    if (status == null) return (route: null, unverified: false);
    ref.read(pendingPhoneProvider.notifier).set(identifier);

    final unverified = status.exists && !status.verified;
    final encoded = Uri.encodeComponent(identifier);
    // A channel this build does not know: read it off what the user typed.
    final isEmail = status.channel == null
        ? looksLikeEmail(identifier)
        : status.channel == AuthChannel.email;
    final query = isEmail ? 'email=$encoded' : 'phone=$encoded';

    // A verified account with a password logs in with the password screen. A
    // next step this build does not know (null) falls through to OTP.
    if (status.nextStep == IdentifierNextStep.password) {
      return (route: '/login?$query', unverified: unverified);
    }

    // Everything else is OTP-first. Unknown identifiers sign up; unverified
    // accounts also allow creation, because some GoTrue versions reject a
    // login-only OTP for unconfirmed accounts. shouldCreateUser=true never
    // duplicates an existing account.
    final allowCreate = !status.exists || !status.verified;
    if (isEmail) {
      final sent = await sendEmailOtp(identifier, isSignup: allowCreate);
      return (route: sent ? '/otp?$query' : null, unverified: unverified);
    }
    await requestOtp(identifier, shouldCreateUser: allowCreate);
    final failed = state.status == AuthStatus.error;
    return (route: failed ? null : '/otp?$query', unverified: unverified);
  }

  // ---------------------------------------------------------------------------
  // Google and Apple
  // ---------------------------------------------------------------------------

  /// Starts Google sign-in through the native ID-token flow only.
  Future<bool> signInWithGoogle() =>
      _signInWithSocial(AuthMethod.google, _repository.signInWithGoogle);

  Future<bool> signInWithApple() =>
      _signInWithSocial(AuthMethod.apple, _repository.signInWithApple);

  Future<bool> _signInWithSocial(
    AuthMethod method,
    Future<void> Function() signIn,
  ) => _submit(authOp: 'social', () async {
    await signIn();
    // Passwordless: prompt for a phone after the required backend gates pass.
    if (!_repository.hasPhone) {
      ref.read(addPhonePromptProvider.notifier).set(true);
    }
    await _enterApp(method, identifier: _repository.currentEmail);
  });

  // ---------------------------------------------------------------------------
  // Phone OTP + password
  // ---------------------------------------------------------------------------

  /// Sends an SMS OTP. [shouldCreateUser] is `false` for the login/resend
  /// path (default) so a mistyped number isn't silently registered; signup
  /// passes `true`.
  Future<void> requestOtp(String phone, {bool shouldCreateUser = false}) =>
      _submit(phone: phone, () async {
        await _repository.requestOtp(phone, shouldCreateUser: shouldCreateUser);
        _otpSent(phone, AuthChannel.phone);
      });

  void _otpSent(String identifier, AuthChannel channel) {
    state = state.copyWith(
      status: AuthStatus.otpSent,
      identifier: identifier,
      channel: channel,
    );
  }

  Future<bool> signInWithPassword({
    required String phone,
    required String password,
  }) => _submit(authOp: 'password', phone: phone, () async {
    await _repository.signInWithPassword(phone: phone, password: password);
    await _enterApp(AuthMethod.phonePassword, identifier: phone, phone: phone);
  });

  /// Password login for the **email** channel (verified email with a password;
  /// `next_step == password`). Records `last_auth_method = email_password`.
  Future<bool> signInWithEmailPassword({
    required String email,
    required String password,
  }) => _submit(
    authOp: 'password',
    identifier: email,
    channel: AuthChannel.email,
    () async {
      await _repository.signInWithEmailPassword(
        email: email,
        password: password,
      );
      await _enterApp(AuthMethod.emailPassword, identifier: email);
    },
  );

  Future<bool> verifyOtp({required String phone, required String otp}) =>
      _submit(authOp: 'verify', phone: phone, () async {
        await _repository.verifyOtp(phone: phone, otp: otp);
        _resolvedHasPassword
            ? await _enterApp(
                AuthMethod.phoneOtp,
                identifier: phone,
                phone: phone,
              )
            : await _requirePassword(phone, AuthChannel.phone, phone: phone);
      });

  /// Requirement 6: passwordless OTP account must set a password before
  /// entering the app. Defer last_auth_method until the password is set.
  /// Persist so a cold restart mid-gate still requires the step.
  Future<void> _requirePassword(
    String identifier,
    AuthChannel channel, {
    String? phone,
  }) async {
    await _setPendingPasswordSetup(true);
    state = AuthState(
      status: AuthStatus.authenticated,
      phone: phone,
      channel: channel,
      identifier: identifier,
      needsPassword: true,
      sessionAuthenticated: true,
    );
  }

  // ---------------------------------------------------------------------------
  // Email OTP
  // ---------------------------------------------------------------------------

  /// Sends a 6-digit email OTP. [isSignup] controls whether the user may be
  /// created (unknown identifier) or must already exist (re-verification).
  Future<bool> sendEmailOtp(String email, {bool isSignup = true}) =>
      _submit(identifier: email, channel: AuthChannel.email, () async {
        await _repository.sendEmailOtp(email, shouldCreateUser: isSignup);
        _otpSent(email, AuthChannel.email);
      });

  Future<bool> verifyEmailOtp({required String email, required String otp}) =>
      _submit(
        authOp: 'verify',
        identifier: email,
        channel: AuthChannel.email,
        () async {
          await _repository.verifyEmailOtp(email: email, otp: otp);
          _resolvedHasPassword
              ? await _enterApp(AuthMethod.emailOtp, identifier: email)
              : await _requirePassword(
                  email,
                  AuthChannel.email,
                  phone: _repository.currentPhone,
                );
        },
      );

  // ---------------------------------------------------------------------------
  // Post-Google add-phone
  // ---------------------------------------------------------------------------

  /// Requests an SMS OTP for a phone being added to the current account.
  Future<bool> requestAddPhoneOtp(String phone) =>
      _submit(phone: phone, () async {
        await _repository.sendAddPhoneOtp(phone);
        _otpSent(phone, AuthChannel.phone);
      });

  /// Verifies the add-phone OTP and links the phone to the current account.
  Future<bool> addAndVerifyPhone({
    required String phone,
    required String otp,
  }) => _submit(authOp: 'verify', phone: phone, () async {
    await _repository.verifyAddPhoneOtp(phone: phone, otp: otp);
    ref.read(addPhonePromptProvider.notifier).set(false);
    state = AuthState(
      status: AuthStatus.authenticated,
      phone: phone,
      sessionAuthenticated: true,
    );
  });

  /// Skips the post-Google add-phone step; keeps `last_auth_method = google`.
  void skipAddPhone() {
    ref.read(addPhonePromptProvider.notifier).set(false);
  }

  // ---------------------------------------------------------------------------
  // Set password after OTP (mandatory; skipped only for Google/Apple)
  // ---------------------------------------------------------------------------

  /// Sets a password on the current account, satisfying the mandatory
  /// post-OTP set-password step (requirement 6). Records the password-based
  /// last_auth_method per channel and clears [AuthState.needsPassword]; a
  /// failure keeps it, so the user can retry the mandatory step.
  Future<bool> setPasswordAfterSignup(String password) => _submit(() async {
    await _repository.changePassword(password);
    await _enterWithPassword(
      state.channel,
      state.identifier ?? state.phone,
      phone: state.phone,
    );
  });

  Future<void> _enterWithPassword(
    AuthChannel? channel,
    String? identifier, {
    String? phone,
  }) async {
    _resolvedHasPassword = true;
    await _enterApp(
      channel == AuthChannel.email
          ? AuthMethod.emailPassword
          : AuthMethod.phonePassword,
      identifier: identifier,
      phone: phone,
    );
  }

  /// Changes the password of the signed-in account (Settings). Leaves
  /// [state] unchanged: the page shows its own progress, and an auth-state
  /// change would refresh the router mid-flow.
  Future<void> changePassword(String newPassword) =>
      _repository.changePassword(newPassword);

  /// Finishes a forgot-password reset while keeping the session created by
  /// the reset OTP verify: the OTP already proved identity, so the user stays
  /// signed in instead of re-entering the new password on the login screen.
  /// Records the password-based last_auth_method per channel and flips the
  /// router into the authenticated redirect chain.
  Future<void> completePasswordReset({
    required String identifier,
    required AuthChannel channel,
  }) => _enterWithPassword(channel, identifier);

  /// Drops per-owner seeds, listing disk cache, and profile-completion override.
  ///
  /// Invoked from explicit sign-out/delete and from token-driven logout so a
  /// subsequent account never inherits the previous owner's local data.
  Future<void> _clearOwnerScopedData() async {
    try {
      await _prefs.remove(PrefKeys.profileCompletionLocalUserId);
    } catch (e) {
      debugPrint(
        'AuthController._clearOwnerScopedData: profileCompletionLocalUserId: $e',
      );
    }
    ref.read(propertyListingSeedStoreProvider.notifier).clear();
    try {
      await ref.read(listingsRepositoryProvider).clearOwnerListingsCache();
    } catch (e) {
      debugPrint(
        'AuthController._clearOwnerScopedData: clearOwnerListingsCache: $e',
      );
    }
  }

  Future<void> signOut() async {
    // Clear owner-scoped cache while bootstrap may still hold the profile id.
    await _clearOwnerScopedData();
    try {
      await ref.read(notificationServiceProvider).clearToken();
    } catch (e) {
      debugPrint('AuthController.signOut: clearToken failed: $e');
    }
    try {
      await _repository.signOut();
    } catch (e) {
      debugPrint('AuthController.signOut: repository.signOut failed: $e');
    }
    try {
      await _setPendingPasswordSetup(false);
    } catch (e) {
      debugPrint(
        'AuthController.signOut: clear pendingPasswordSetup failed: $e',
      );
    }
    state = const AuthState(status: AuthStatus.unauthenticated);
  }

  Future<bool> deleteAccount() async {
    try {
      await ref.read(notificationServiceProvider).clearToken();
    } catch (e) {
      debugPrint('AuthController.deleteAccount: clearToken failed: $e');
    }
    try {
      await _repository.deleteAccount();
      try {
        await _setPendingPasswordSetup(false);
      } catch (e) {
        debugPrint(
          'AuthController.deleteAccount: clear pendingPasswordSetup failed: $e',
        );
      }
      await _clearOwnerScopedData();
      state = const AuthState(status: AuthStatus.unauthenticated);
      return true;
    } catch (e) {
      debugPrint('AuthController.deleteAccount: failed: $e');
      return false;
    }
  }
}

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(
    apiClient: ref.watch(apiClientProvider),
    tokenStorage: ref.watch(authTokenStorageProvider),
    config: ref.watch(appConfigProvider),
  ),
);

final authControllerProvider = NotifierProvider<AuthController, AuthState>(
  AuthController.new,
);
