import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/domain/wire_enums.dart';
import '../../core/providers.dart';
import '../../core/storage/app_preferences.dart';

/// Persisted record of the last auth method the user successfully signed in
/// with, used to pre-select / highlight that method on the auth-entry screen.
@immutable
class LastAuthRecord {
  const LastAuthRecord({required this.method});

  final AuthMethod method;
}

/// Masks an identifier for display (e.g. `+9198XXXXXX21`, `jo***@gmail.com`).
String maskIdentifier(String identifier) {
  final value = identifier.trim();
  if (value.isEmpty) return value;
  if (value.contains('@')) {
    final parts = value.split('@');
    final name = parts.first;
    final domain = parts.length > 1 ? parts[1] : '';
    final visible = name.length <= 2 ? name : name.substring(0, 2);
    return '$visible***@$domain';
  }
  // Phone: keep the country prefix and last 2 digits.
  if (value.length <= 4) return value;
  final head = value.startsWith('+')
      ? value.substring(0, 3)
      : value.substring(0, 2);
  final tail = value.substring(value.length - 2);
  return '$head${'*' * (value.length - head.length - 2)}$tail';
}

/// Reads/writes the last-used auth method via [AppPreferences].
final class LastAuthMethodStore {
  LastAuthMethodStore(this._prefs);

  final AppPreferences _prefs;

  LastAuthRecord? read() {
    final method = AuthMethod.fromJson(
      _prefs.getString(PrefKeys.lastAuthMethod),
    );
    if (method == null) return null;
    return LastAuthRecord(method: method);
  }

  Future<void> write(AuthMethod method) async {
    await _prefs.setString(PrefKeys.lastAuthMethod, method.wire);
  }
}

final lastAuthMethodStoreProvider = Provider<LastAuthMethodStore>(
  (ref) => LastAuthMethodStore(ref.watch(appPreferencesProvider)),
);

/// The last auth method the user signed in with, or null if none recorded.
final lastAuthMethodProvider = Provider<LastAuthRecord?>(
  (ref) => ref.watch(lastAuthMethodStoreProvider).read(),
);
