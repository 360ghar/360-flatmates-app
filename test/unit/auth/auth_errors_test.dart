import 'package:flatmates_app/core/providers.dart';
import 'package:flatmates_app/core/storage/secure_kv_store.dart';
import 'package:flatmates_app/features/auth/auth_controller.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fake_supabase.dart';
import '../../helpers/recording_api.dart';
import '../../helpers/test_helpers.dart';

const _phone = '+910000000000';

void main() {
  late FakeSupabase supabase;
  late RecordingApi api;
  late AuthController auth;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    resetTestAppPreferences();
    supabase = FakeSupabase();
    await supabase.start();
    api = RecordingApi(
      (_) => ok({}),
      overrides: [
        appPreferencesProvider.overrideWithValue(await testAppPreferences),
        secureStoreProvider.overrideWithValue(const SecureKvStore()),
      ],
    );
    auth = api.container.read(authControllerProvider.notifier);
    await Future<void>.delayed(Duration.zero);
  });

  String? message() => api.container.read(authControllerProvider).errorMessage;

  final sends = <String, Future<void> Function()>{
    'phone OTP': () => auth.requestOtp(_phone),
    'email OTP': () => auth.sendEmailOtp('a@example.com'),
    'add-phone OTP': () async {
      await auth.verifyOtp(phone: _phone, otp: '123456');
      await auth.requestAddPhoneOtp(_phone);
    },
    'new password': () async {
      await auth.verifyOtp(phone: _phone, otp: '123456');
      await auth.setPasswordAfterSignup('NewPass123');
    },
  };

  for (final MapEntry(key: name, value: run) in sends.entries) {
    test('a refused $name does not blame the code', () async {
      supabase.respond = (call, _) => call == 'POST verify'
          ? null
          : FakeSupabase.error(422, 'validation_failed');
      await run();
      expect(message(), 'failure:auth');
    });
  }

  test('a wrong code still says the code is wrong', () async {
    supabase.respond = (_, _) => FakeSupabase.error(403, 'otp_expired');
    await auth.verifyOtp(phone: _phone, otp: '123456');
    expect(message(), 'failure:otp_invalid');
    await auth.verifyEmailOtp(email: 'a@example.com', otp: '123456');
    expect(message(), 'failure:otp_invalid');
  });

  test('refusals the user can act on get their own message', () async {
    for (final code in ['weak_password', 'same_password', 'phone_exists']) {
      supabase.respond = (call, _) =>
          call == 'PUT user' ? FakeSupabase.error(422, code) : null;
      await auth.verifyOtp(phone: _phone, otp: '123456');
      code == 'phone_exists'
          ? await auth.requestAddPhoneOtp(_phone)
          : await auth.setPasswordAfterSignup('NewPass123');
      expect(message(), 'failure:$code');
    }
  });

  test('no connection never reads as a wrong password or code', () async {
    supabase.respond = (_, _) => throw http.ClientException('offline');
    await auth.signInWithPassword(phone: _phone, password: 'Pass1234');
    expect(message(), 'failure:network');
    await auth.verifyOtp(phone: _phone, otp: '123456');
    expect(message(), 'failure:network');

    supabase.respond = (_, _) => http.Response('{}', 503);
    await auth.signInWithPassword(phone: _phone, password: 'Pass1234');
    expect(message(), 'failure:server');
  });
}
