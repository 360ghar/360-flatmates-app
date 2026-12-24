import 'dart:math';

import 'package:flatmates_app/core/config/endpoints.dart';
import 'package:flatmates_app/core/errors/l10n_bridge.dart';
import 'package:flatmates_app/core/providers.dart';
import 'package:flatmates_app/core/storage/secure_kv_store.dart';
import 'package:flatmates_app/features/auth/auth_controller.dart';
import 'package:flatmates_app/features/auth/password_reset_controller.dart';
import 'package:flatmates_app/l10n/gen/app_localizations_hi.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import '../../helpers/fake_supabase.dart';
import '../../helpers/recording_api.dart';
import '../../helpers/test_helpers.dart';

const _phone = '+910000000000';

void main() {
  late RecordingApi api;
  late FakeSupabase supabase;
  late bool accountExists;

  /// The code of the last SMS. Null once it was used, as on the real server.
  String? code;
  late int sent;
  late bool supabaseUp;
  late bool backendUp;

  /// The status `GET /users/me` refuses the account with, when it does.
  int? refusal;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    resetTestAppPreferences();
    accountExists = supabaseUp = backendUp = true;
    code = null;
    refusal = null;
    sent = 0;
    supabase = FakeSupabase();
    supabase.respond = (call, body) {
      if (!supabaseUp) throw http.ClientException('offline');
      switch (call) {
        case 'POST otp':
          code = '${100000 + ++sent}';
        case 'POST verify':
          if (body['token'] != code) {
            return FakeSupabase.error(403, 'otp_expired', 'Token has expired');
          }
          code = null;
        case 'PUT user' when body['password'] == 'OldPass123':
          return FakeSupabase.error(422, 'same_password', 'Should differ');
      }
      return null;
    };
    await supabase.start();
    api = RecordingApi(
      (request) =>
          request.path == FlatmatesEndpoints.me &&
              (!backendUp || refusal != null)
          ? failure(refusal ?? 503, null)
          : ok({
              'exists': accountExists,
              'verified': true,
              'has_password': true,
              'channel': 'phone',
              'next_step': 'password',
            }),
      overrides: [
        appPreferencesProvider.overrideWithValue(await testAppPreferences),
        secureStoreProvider.overrideWithValue(const SecureKvStore()),
      ],
    );
    api.container.read(authControllerProvider);
    await Future<void>.delayed(Duration.zero);
  });

  PasswordResetController reset() =>
      api.container.read(passwordResetControllerProvider.notifier);

  /// Keeps the controller alive as the open page does. Call the result to
  /// leave the page.
  void Function() openPage() =>
      api.container.listen(passwordResetControllerProvider, (_, _) {}).close;

  Future<bool> submit(String otp, String password) =>
      reset().verifyOtpAndSetPassword(otp: otp, newPassword: password);

  String? hindiError() {
    final key = api.container
        .read(passwordResetControllerProvider)
        .errorMessage;
    return key == null ? null : resolveAuthError(key, AppLocalizationsHi());
  }

  test('a refused password can be corrected with the same code', () async {
    openPage();
    await reset().sendOtp(_phone);
    final otp = code!;
    expect(await submit(otp, 'OldPass123'), isFalse);
    expect(hindiError(), AppLocalizationsHi().errorSamePassword);
    expect(await submit(otp, 'NewPass123'), isTrue);
    expect(api.container.read(authControllerProvider).isLoggedIn, isTrue);
  });

  for (final status in [401, 403, 404]) {
    test('an account refused with $status never gets in', () async {
      for (final outageFirst in [false, true]) {
        final leave = openPage();
        await reset().sendOtp(_phone);
        final otp = code!;
        if (outageFirst) {
          backendUp = false;
          expect(await submit(otp, 'NewPass123'), isFalse);
          backendUp = true;
        }
        refusal = status;
        for (var tap = 0; tap < 2; tap++) {
          expect(await submit(otp, 'NewPass123'), isFalse);
          expect(Supabase.instance.client.auth.currentSession, isNull);
        }
        expect(supabase.calls, isNot(contains('PUT user')));
        expect(api.container.read(authControllerProvider).isLoggedIn, isFalse);
        refusal = null;
        leave();
        await pumpEventQueue();
      }
    });
  }

  test('every refusal is told in the language of the user', () async {
    openPage();
    accountExists = false;
    await reset().sendOtp(_phone);
    expect(hindiError(), AppLocalizationsHi().errorAccountNotFound);

    accountExists = true;
    await reset().sendOtp(_phone);
    expect(await submit('000000', 'NewPass123'), isFalse);
    expect(hindiError(), AppLocalizationsHi().errorOtpInvalid);

    supabaseUp = false;
    expect(await submit(code!, 'NewPass123'), isFalse);
    expect(hindiError(), AppLocalizationsHi().errorNetwork);
  });

  test('leaving after a refused password leaves no session behind', () async {
    for (final during in [false, true]) {
      final leave = openPage();
      await reset().sendOtp(_phone);
      final submitted = submit(code!, 'OldPass123');
      if (!during) await submitted;
      leave();
      await submitted;
      await pumpEventQueue();
      expect(Supabase.instance.client.auth.currentSession, isNull);
    }
  });

  test('the last code works until the password is changed', () async {
    for (var run = 0; run < 60; run++) {
      final seed = Random().nextInt(1 << 30);
      final random = Random(seed);
      final leave = openPage();
      supabaseUp = backendUp = true;
      await reset().sendOtp(_phone);
      for (var step = 0; step < 8; step++) {
        supabaseUp = random.nextInt(4) > 0;
        backendUp = random.nextInt(4) > 0;
        switch (random.nextInt(4)) {
          case 0:
            await reset().sendOtp(_phone);
          case 1:
            await submit('000000', 'OldPass123');
          default:
            await submit('${100000 + sent}', 'OldPass123');
        }
      }
      supabaseUp = backendUp = true;
      expect(
        await submit('${100000 + sent}', 'NewPass123'),
        isTrue,
        reason: 'seed $seed run $run: ${hindiError()}',
      );
      leave();
      await pumpEventQueue();
      expect(Supabase.instance.client.auth.currentSession, isNotNull);
      await api.container.read(authControllerProvider.notifier).signOut();
    }
  });
}
