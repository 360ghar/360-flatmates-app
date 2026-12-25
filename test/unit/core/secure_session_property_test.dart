import 'dart:math';

import 'package:flatmates_app/core/storage/secure_session_storage.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// Platform interface of a transitive dependency, used only for the fake below.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import '../../helpers/random_check.dart';

/// What the platform refuses at the moment.
class _Faults {
  bool keychainRead = false;
  bool keychainWrite = false;
  bool keychainDelete = false;
  bool prefsRemove = false;
  bool prefsWrite = false;

  void shuffle(Random random, {required bool prefsMayRefuseWrites}) {
    keychainRead = random.nextInt(3) == 0;
    keychainWrite = random.nextInt(3) == 0;
    keychainDelete = random.nextInt(3) == 0;
    prefsRemove = random.nextInt(3) == 0;
    prefsWrite = prefsMayRefuseWrites && random.nextInt(3) == 0;
  }

  void clear() => keychainRead = keychainWrite = keychainDelete = prefsRemove =
      prefsWrite = false;
}

class _Keychain extends FlutterSecureStorage {
  _Keychain(this.faults);

  final _Faults faults;
  final values = <String, String>{};

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => faults.keychainRead ? throw StateError('read') : values[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      faults.keychainWrite ? throw StateError('write') : values[key] = value!;

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      faults.keychainDelete ? throw StateError('delete') : values.remove(key);
}

class _Prefs extends InMemorySharedPreferencesStore {
  _Prefs(this.faults) : super.empty();

  final _Faults faults;

  @override
  Future<bool> remove(String key) async =>
      !faults.prefsRemove && await super.remove(key);

  @override
  Future<bool> setValue(String type, String key, Object value) async =>
      !faults.prefsWrite && await super.setValue(type, key, value);
}

void main() {
  const key = 'sb-abc-auth-token';

  /// Random saves, sign-outs and app restarts while the platform refuses some
  /// of the reads, writes and deletes.
  Future<void> run(Random random, {required bool prefsMayRefuseWrites}) async {
    final faults = _Faults();
    final keychain = _Keychain(faults);
    final realPrefs = SharedPreferencesStorePlatform.instance;
    addTearDown(() => SharedPreferencesStorePlatform.instance = realPrefs);
    SharedPreferencesStorePlatform.instance = _Prefs(faults);

    Future<SecureSessionStorage> start() async {
      SharedPreferences.resetStatic();
      final storage = SecureSessionStorage(
        persistSessionKey: key,
        secure: keychain,
      );
      await storage.initialize();
      return storage;
    }

    var storage = await start();
    String? latest;
    var signedOutSince = <String>{};
    for (var step = 0; step < 12; step++) {
      faults.shuffle(random, prefsMayRefuseWrites: prefsMayRefuseWrites);
      switch (random.nextInt(4)) {
        case 0 || 1:
          latest = 'session $step';
          await storage.persistSession(latest);
        case 2:
          try {
            await storage.removePersistedSession();
            signedOutSince = {for (var i = 0; i <= step; i++) 'session $i'};
          } on StateError {
            // Told the caller that the sign-out may not outlive a restart,
            // so nothing is promised until the next one.
            signedOutSince = {};
          }
          latest = null;
          expect(await storage.accessToken(), isNull, reason: 'signed out');
        default:
          storage = await start();
      }
      final read = await storage.accessToken();
      expect(signedOutSince, isNot(contains(read)), reason: 'came back');
      if (prefsMayRefuseWrites) continue;
      // Preferences take writes, so every save has a home.
      expect(read, faults.keychainRead ? anyOf(isNull, latest) : latest);
      faults.clear();
      expect(await storage.accessToken(), latest);
    }
  }

  test('a saved session survives restarts, whatever the keychain does', () {
    return checkRandom(400, (r) => run(r, prefsMayRefuseWrites: false));
  });

  test('a session that was signed out never comes back', () {
    return checkRandom(400, (r) => run(r, prefsMayRefuseWrites: true));
  });
}
