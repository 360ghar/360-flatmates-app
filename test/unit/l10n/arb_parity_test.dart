import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, dynamic> arb(String language) =>
      jsonDecode(File('lib/l10n/arb/app_$language.arb').readAsStringSync())
          as Map<String, dynamic>;

  Map<String, String> texts(Map<String, dynamic> arb) => {
    for (final entry in arb.entries)
      if (!entry.key.startsWith('@')) entry.key: entry.value as String,
  };

  // Names inside braces: `{city}`, and the subject of `{count, plural, ...}`.
  Set<String> placeholders(String text) => {
    for (final match in RegExp(r'\{(\w+)\s*[,}]').allMatches(text))
      match.group(1)!,
  };

  test('English and Hindi have the same keys and the same placeholders', () {
    final en = texts(arb('en'));
    final hi = texts(arb('hi'));
    expect(hi.keys.toSet().difference(en.keys.toSet()), isEmpty);
    expect(en.keys.toSet().difference(hi.keys.toSet()), isEmpty);
    expect(
      [
        for (final key in en.keys)
          if (!setEquals(placeholders(en[key]!), placeholders(hi[key]!))) key,
      ],
      isEmpty,
      reason: 'a placeholder is missing in one language',
    );
    expect(
      [
        for (final key in en.keys)
          if (hi[key]!.trim().isEmpty || en[key]!.trim().isEmpty) key,
      ],
      isEmpty,
      reason: 'empty text',
    );
  });
}
