import 'package:flatmates_app/core/config/endpoints.dart';
import 'package:flatmates_app/core/providers.dart';
import 'package:flatmates_app/core/storage/secure_kv_store.dart';
import 'package:flatmates_app/features/auth/auth_controller.dart';
import 'package:flatmates_app/core/domain/wire_enums.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fake_supabase.dart';
import '../../helpers/recording_api.dart';
import '../../helpers/test_helpers.dart';

const _phone = '+910000000000';
const _email = 'a@example.com';

void main() {
  late RecordingApi api;
  late AuthController auth;
  late bool hasPassword;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    resetTestAppPreferences();
    await FakeSupabase().start();
    api = RecordingApi(
      (request) => ok(
        request.path == FlatmatesEndpoints.identifierStatus
            ? {
                'exists': true,
                'verified': true,
                'has_password': hasPassword,
                'channel': 'phone',
                'next_step': 'otp',
              }
            : {},
      ),
      overrides: [
        appPreferencesProvider.overrideWithValue(await testAppPreferences),
        secureStoreProvider.overrideWithValue(const SecureKvStore()),
      ],
    );
    auth = api.container.read(authControllerProvider.notifier);
    await Future<void>.delayed(Duration.zero);
  });

  final ways = <AuthMethod, Future<bool> Function()>{
    AuthMethod.phonePassword: () =>
        auth.signInWithPassword(phone: _phone, password: 'Pass1234'),
    AuthMethod.emailPassword: () =>
        auth.signInWithEmailPassword(email: _email, password: 'Pass1234'),
    AuthMethod.phoneOtp: () => auth.verifyOtp(phone: _phone, otp: '123456'),
    AuthMethod.emailOtp: () =>
        auth.verifyEmailOtp(email: _email, otp: '123456'),
  };

  for (final MapEntry(key: method, value: signIn) in ways.entries) {
    test('${method.name} saves the session and enters the app', () async {
      hasPassword = true;
      await auth.checkIdentifierStatus(_phone);
      expect(await signIn(), isTrue);

      final state = api.container.read(authControllerProvider);
      expect(state.status, AuthStatus.authenticated);
      expect(state.isLoggedIn, isTrue);
      expect(state.needsPassword, isFalse);
      expect(
        await api.container.read(authTokenStorageProvider).read(),
        isNotEmpty,
      );
      expect(api.to('GET', FlatmatesEndpoints.me), hasLength(1));
      expect(api.to('POST', FlatmatesEndpoints.lastMethod).single.data, {
        'method': method.wire,
      });
    });
  }

  test('an OTP sign-in without a password must set one first', () async {
    hasPassword = false;
    await auth.checkIdentifierStatus(_phone);
    await auth.verifyOtp(phone: _phone, otp: '123456');
    AuthState state() => api.container.read(authControllerProvider);
    expect(state().needsPassword, isTrue);
    expect(state().isLoggedIn, isTrue);
    expect(api.to('POST', FlatmatesEndpoints.lastMethod), isEmpty);

    expect(await auth.setPasswordAfterSignup('NewPass123'), isTrue);
    expect(state().needsPassword, isFalse);
    expect(state().phone, _phone);
    expect(api.to('POST', FlatmatesEndpoints.lastMethod).single.data, {
      'method': AuthMethod.phonePassword.wire,
    });
  });
}
