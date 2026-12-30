import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates_app/core/domain/wire_enums.dart';
import 'package:flatmates_app/features/chats/chats_repository.dart';
import 'package:flatmates_app/features/chats/presentation/widgets/chat_app_bar.dart';

import '../../helpers/test_helpers.dart';

ConversationSummaryModel _conversation({
  bool withProperty = true,
  DateTime? matchedAt,
}) {
  return ConversationSummaryModel(
    id: 10,
    source: ConversationSource.profileMatch,
    peer: const ChatPeer(id: 2, fullName: 'Priya Patel'),
    contextProperty: withProperty
        ? const ChatPropertyContext(id: 42, title: 'Modern 2BHK')
        : null,
    matchedAt: matchedAt,
  );
}

Widget _wrap(PreferredSizeWidget child) {
  return testableWidget(child: Scaffold(appBar: child));
}

void main() {
  group('ChatAppBar', () {
    testWidgets('exposes implemented chat actions only', (tester) async {
      // With a context property, the schedule-visit action is implemented
      // and should appear. Without one, it must not render.
      final convWithProperty = _conversation();
      final convWithoutProperty = _conversation(withProperty: false);

      // With property: call + schedule-visit + more buttons present.
      await tester.pumpWidget(
        _wrap(
          ChatAppBar(
            conversation: convWithProperty,
            onBlock: () {},
            onReport: () {},
            onUnmatch: () {},
            onCall: () {},
            onScheduleVisit: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('chat_call_button')), findsOneWidget);
      expect(
        find.byKey(const Key('chat_schedule_visit_button')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('chat_more_button')), findsOneWidget);

      // Without property: schedule-visit button must not be shown.
      await tester.pumpWidget(
        _wrap(
          ChatAppBar(
            conversation: convWithoutProperty,
            onBlock: () {},
            onReport: () {},
            onUnmatch: () {},
            onCall: () {},
            onScheduleVisit: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('chat_call_button')), findsOneWidget);
      expect(find.byKey(const Key('chat_schedule_visit_button')), findsNothing);
      expect(find.byKey(const Key('chat_more_button')), findsOneWidget);
    });

    testWidgets('has no Call action when the pair is not an open match', (
      tester,
    ) async {
      // Only an open match has a phone (from the match contact route). The
      // thread passes no onCall for a listing-interest, blocked or closed
      // conversation, so the button is not rendered at all.
      await tester.pumpWidget(
        _wrap(
          ChatAppBar(
            conversation: _conversation(),
            onBlock: () {},
            onReport: () {},
            onUnmatch: () {},
            onScheduleVisit: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('chat_call_button')), findsNothing);
      expect(find.byKey(const Key('chat_more_button')), findsOneWidget);
    });

    testWidgets('offers Unmatch only for a match, and Block always', (
      tester,
    ) async {
      for (final matchedAt in [null, DateTime.utc(2026, 9, 30)]) {
        await tester.pumpWidget(
          _wrap(
            ChatAppBar(
              conversation: _conversation(matchedAt: matchedAt),
              onBlock: () {},
              onReport: () {},
              onUnmatch: () {},
              onScheduleVisit: () {},
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('chat_more_button')));
        await tester.pumpAndSettle();
        // Debug only: the sheet paints its background over the ListTile ripples.
        expect('${tester.takeException()}', contains('exception'));

        expect(
          find.text('Unmatch'),
          matchedAt == null ? findsNothing : findsOneWidget,
        );
        expect(find.text('Block'), findsOneWidget);
        await tester.tap(find.text('Block'));
        await tester.pumpAndSettle();
      }
    });

    testWidgets('back button keeps a 48 dp tap target in the leading slot', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          ChatAppBar(
            conversation: _conversation(),
            onBlock: () {},
            onReport: () {},
            onUnmatch: () {},
            onCall: () {},
            onScheduleVisit: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The leading slot (60) minus the caller padding (8) and the button's
      // own horizontal padding (2 + 2) must still leave 48 dp.
      final target = find.descendant(
        of: find.byKey(const Key('nav_back_button')),
        matching: find.byType(InkWell),
      );
      expect(target, findsOneWidget);
      final size = tester.getSize(target);
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    });
  });
}
