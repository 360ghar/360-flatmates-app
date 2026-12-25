import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flatmates_app/core/theme/app_shadows.dart';

const BoxShadow _probe = BoxShadow(blurRadius: 1);

void main() {
  group('AppShadows.e1/e2/e3 stay locally growable', () {
    test('each call returns a fresh list', () {
      for (final shadows in <List<BoxShadow> Function(Brightness)>[
        AppShadows.e1,
        AppShadows.e2,
        AppShadows.e3,
      ]) {
        final first = shadows(Brightness.light);
        final second = shadows(Brightness.light);

        expect(identical(first, second), isFalse);
        expect(first, second);

        // A caller may grow its own copy without affecting the next caller.
        first.add(_probe);
        expect(first, hasLength(3));
        expect(shadows(Brightness.light), hasLength(2));
      }
    });

    test('the light and dark lists differ', () {
      expect(
        AppShadows.e2(Brightness.light),
        isNot(AppShadows.e2(Brightness.dark)),
      );
    });
  });
}
