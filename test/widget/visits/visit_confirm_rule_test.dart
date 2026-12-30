import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates_app/core/domain/wire_enums.dart';
import 'package:flatmates_app/core/utils/cursor_list_controller.dart';
import 'package:flatmates_app/features/chats/application/messages_controller.dart';
import 'package:flatmates_app/features/chats/chats_repository.dart';
import 'package:flatmates_app/features/chats/presentation/widgets/message_list.dart';
import 'package:flatmates_app/features/visits/application/visits_list_controller.dart';
import 'package:flatmates_app/features/visits/visits_page.dart';
import 'package:flatmates_app/features/visits/visits_repository.dart';

import '../../helpers/test_helpers.dart';

const _me = 1; // FakeBootstrapController's profile
const _peer = 2;
const _confirm = 'Confirm visit';

/// The two people of a meet, seen from the signed-in user.
enum _Role {
  asked(_me, _peer),
  wasAsked(_peer, _me);

  const _Role(this.requester, this.counterparty);
  final int requester;
  final int counterparty;
}

VisitItem _meet(
  String status,
  _Role role, {
  String context = 'flatmate_meet',
}) => VisitItem.fromJson({
  'id': 7,
  'status': status,
  'scheduled_date': DateTime.now()
      .add(const Duration(days: 2))
      .toUtc()
      .toIso8601String(),
  'visit_context': context,
  'user_id': role.requester,
  'counterparty_user_id': role.counterparty,
  'property': {'title': 'Flat 7'},
});

/// The server's rule (`ensure_may_confirm_meet`): an open meet waits for the
/// one of the two who did not propose the time.
bool _serverLetsMeConfirm(String status, _Role role) => switch (status) {
  'requested' => role == _Role.wasAsked,
  'reschedule_suggested' => role == _Role.asked,
  _ => false,
};

/// The server's rule (`proposed_meet_status`) for a new time from [actor].
String _statusAfterNewTime(int actor, _Role role) =>
    actor == role.requester ? 'requested' : 'reschedule_suggested';

class _FakeVisitsListController extends VisitsListController {
  _FakeVisitsListController(this._items);

  final List<VisitItem> _items;

  @override
  AsyncValue<CursorListState<VisitItem>> build() =>
      AsyncValue.data(CursorListState<VisitItem>(items: _items));
}

Future<void> _pumpVisitsPage(WidgetTester tester, VisitItem visit) async {
  await tester.pumpWidget(
    KeyedSubtree(
      key: UniqueKey(),
      child: testableWidget(
        overrides: [
          visitsListControllerProvider.overrideWith(
            () => _FakeVisitsListController([visit]),
          ),
        ],
        child: const VisitsPage(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  expect(find.text('Flat 7'), findsOneWidget);
}

/// The thread with the request card, which the person who asked sent.
Future<void> _pumpThread(WidgetTester tester, VisitItem visit) async {
  final state = MessagesState(
    hasMoreOlder: false,
    messages: [
      ChatMessage(
        id: 100,
        conversationId: 10,
        senderId: visit.requesterUserId!,
        messageType: MessageType.text,
        body: 'Visit requested',
        createdAt: DateTime(2025, 5, 15, 14),
        metadata: const {'visit_id': 7, 'status': 'requested'},
      ),
    ],
  );
  await tester.pumpWidget(
    KeyedSubtree(
      key: UniqueKey(),
      child: testableWidget(
        child: Scaffold(
          body: MessageList(
            messagesState: state,
            currentUserId: _me,
            conversation: const ConversationSummaryModel(
              id: 10,
              peer: ChatPeer(id: _peer, fullName: 'Priya'),
            ),
            visitsAsync: AsyncValue.data([visit]),
            onConfirmVisit: (_) {},
            onRescheduleVisit: (_) {},
            conversationId: 10,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  expect(find.text('Schedule visit'), findsOneWidget);
}

void main() {
  for (final (place, pump) in [
    ('visits page', _pumpVisitsPage),
    ('chat thread', _pumpThread),
  ]) {
    testWidgets('$place: Confirm shows for the one the meet waits for', (
      tester,
    ) async {
      for (final status in VisitStatus.values) {
        for (final role in _Role.values) {
          await pump(tester, _meet(status.wire, role));
          expect(
            find.text(_confirm),
            _serverLetsMeConfirm(status.wire, role)
                ? findsOneWidget
                : findsNothing,
            reason: '${status.wire}, I am ${role.name}',
          );
        }
      }
    });

    testWidgets('$place: a new time hands Confirm to the other person', (
      tester,
    ) async {
      for (final role in _Role.values) {
        var visit = _meet('confirmed', role);
        // Back and forth, and the same person twice.
        for (final actor in [_me, _peer, _peer, _me, _me]) {
          visit = visit.withServerState(
            _meet(_statusAfterNewTime(actor, role), role),
          );
          await pump(tester, visit);
          expect(
            find.text(_confirm),
            actor == _peer ? findsOneWidget : findsNothing,
            reason: 'user $actor moved the meet, I am ${role.name}',
          );
        }
      }
    });
  }

  test('a meet waits for nobody the server does not name', () {
    for (final status in VisitStatus.values) {
      final meet = _meet(status.wire, _Role.asked);
      expect(meet.waitsFor(3), isFalse, reason: 'a stranger, ${status.wire}');
      expect(meet.waitsFor(null), isFalse, reason: 'no user, ${status.wire}');
    }
    final noPeer = VisitItem(
      id: 7,
      propertyTitle: 'Flat 7',
      status: VisitStatus.requested,
      scheduledDate: DateTime(2030),
      visitContext: VisitContext.flatmateMeet,
      requesterUserId: _me,
    );
    expect(noPeer.waitsFor(null), isFalse);
  });

  test('a property tour keeps its rule: not the one who asked', () {
    bool waits(String status, _Role role) =>
        _meet(status, role, context: 'property_tour').waitsFor(_me);
    expect(waits('requested', _Role.asked), isFalse);
    expect(waits('requested', _Role.wasAsked), isTrue);
    // The server does not say who moved a tour, and lets both confirm.
    expect(waits('reschedule_suggested', _Role.asked), isTrue);
    expect(waits('reschedule_suggested', _Role.wasAsked), isTrue);
    expect(waits('confirmed', _Role.wasAsked), isFalse);
  });
}
