import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates_app/features/chats/match_qna_nudge.dart';
import 'package:flatmates_app/features/shared/presentation/flatmates_bottom_sheet.dart';
import 'package:flatmates_app/l10n/gen/app_localizations.dart';

void main() {
  testWidgets('answer and skip are both in view when the questions scroll', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: FlatmatesBottomSheet(
                child: MatchQnANudge(onComplete: (_) async => true),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    for (final label in ['Answer questions', 'Skip for now']) {
      expect(find.text(label).hitTestable(), findsOneWidget, reason: label);
    }
  });
}
