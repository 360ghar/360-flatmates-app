import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates_app/features/chats/match_qna_nudge.dart';
import 'package:flatmates_app/features/shared/presentation/flatmates_bottom_sheet.dart';
import 'package:flatmates_app/l10n/gen/app_localizations.dart';

/// Opens the sheet on a phone of [size]: over the whole page as the chat does,
/// or above the bottom tabs as the Inbox does after a match.
Future<void> _openSheet(
  WidgetTester tester,
  Size size, {
  double textScale = 1,
  bool overTabs = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final page = Builder(
    builder: (context) => TextButton(
      onPressed: () => FlatmatesBottomSheet.show<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => MatchQnANudge(onComplete: (_) async => true),
      ),
      child: const Text('open'),
    ),
  );
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: overTabs
              ? Navigator(
                  onGenerateRoute: (_) =>
                      MaterialPageRoute<void>(builder: (_) => page),
                )
              : page,
          bottomNavigationBar: overTabs ? const SizedBox(height: 90) : null,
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

  for (final (size, keyboard, textScale, overTabs) in [
    (const Size(320, 568), 253.0, 1.0, false),
    (const Size(320, 568), 253.0, 1.0, true),
    (const Size(320, 568), 253.0, 2.0, false),
    (const Size(360, 640), 270.0, 1.0, false),
    (const Size(844, 390), 200.0, 1.0, false),
  ]) {
    testWidgets('the keyboard leaves room for the field being typed in: '
        '${size.width.round()}x${size.height.round()}, text ${textScale}x'
        '${overTabs ? ', above the tabs' : ''}', (tester) async {
      await _openSheet(tester, size, textScale: textScale, overTabs: overTabs);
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
