import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates_app/features/chats/match_qna_nudge.dart';
import 'package:flatmates_app/features/shared/presentation/flatmates_bottom_sheet.dart';
import 'package:flatmates_app/l10n/gen/app_localizations.dart';

/// Opens the sheet the way the chat does, on a phone of [size].
Future<void> _openSheet(
  WidgetTester tester,
  Size size, {
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => FlatmatesBottomSheet.show<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) => MatchQnANudge(onComplete: (_) async => true),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('answer and skip are both in view when the questions scroll', (
    tester,
  ) async {
    await _openSheet(tester, const Size(390, 640));

    expect(tester.takeException(), isNull);
    for (final label in ['Answer questions', 'Skip for now']) {
      expect(find.text(label).hitTestable(), findsOneWidget, reason: label);
    }
  });

  for (final (size, keyboard, textScale) in [
    (const Size(320, 568), 253.0, 1.0),
    (const Size(320, 568), 253.0, 2.0),
    (const Size(360, 640), 270.0, 1.0),
    (const Size(844, 390), 200.0, 1.0),
  ]) {
    testWidgets('the keyboard leaves room for the field being typed in: '
        '${size.width.round()}x${size.height.round()}, text ${textScale}x', (
      tester,
    ) async {
      await _openSheet(tester, size, textScale: textScale);
      final field = find.byType(TextField).last;
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      await tester.tap(field);
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final form = find
          .descendant(
            of: find.byType(MatchQnANudge),
            matching: find.byType(SingleChildScrollView),
          )
          .first;
      final view = tester.getRect(form);
      final input = tester.getRect(
        find.descendant(of: field, matching: find.byType(EditableText)),
      );
      expect(input.top, greaterThanOrEqualTo(view.top));
      expect(input.bottom, lessThanOrEqualTo(view.bottom));
      expect(tester.testTextInput.isVisible, isTrue, reason: 'keeps focus');
      // The buttons do not take height from the questions; they follow them.
      expect(view.bottom, tester.getRect(find.byType(MatchQnANudge)).bottom);

      await tester.ensureVisible(find.text('Skip for now'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Skip for now'));
      await tester.pumpAndSettle();
      expect(find.byType(MatchQnANudge), findsNothing);
    });
  }
}
