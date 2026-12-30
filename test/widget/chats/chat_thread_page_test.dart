import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates_app/core/domain/wire_enums.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flatmates_app/features/chats/application/messages_controller.dart';
import 'package:flatmates_app/features/chats/chat_thread_page.dart';
import 'package:flatmates_app/features/chats/chats_repository.dart';
import 'package:flatmates_app/features/chats/presentation/widgets/chat_pre_message_area.dart';
import 'package:flatmates_app/features/chats/presentation/widgets/chat_qna_answers_card.dart';
import 'package:flatmates_app/features/shared/presentation/flatmates_bottom_sheet.dart';
import 'package:flatmates_app/features/swipe/match_qna_nudge.dart';
import 'package:flatmates_app/features/visits/visits_repository.dart';

import '../../helpers/test_helpers.dart';

class _FakeMessagesController extends MessagesController {
  final MessagesState _state;

  _FakeMessagesController(this._state);

  @override
  MessagesState build(int conversationId) => _state;

  @override
  Future<void> loadOlder() async {}

  @override
  Future<void> markAsRead() async {}

  @override
  Future<void> refetchLatest() async {}
}

/// Serves a new match and records its Q&A answers, like the backend.
class _QnARepository extends ChatsRepository {
  _QnARepository(
    super.ref, {
    this.matchedAt,
    this.status = ConversationStatus.active,
  });

  final DateTime? matchedAt;
  final ConversationStatus status;
  bool answered = false;

  @override
  Future<void> submitQnA(int conversationId, Map<String, String> answers) =>
      Future.sync(() => answered = true);

  @override
  Future<ConversationSummaryModel> fetchConversation(int id) async =>
      ConversationSummaryModel(
        id: id,
        source: ConversationSource.profileMatch,
        peer: const ChatPeer(id: 2, fullName: 'Priya Patel'),
        matchedAt: matchedAt,
        status: status,
        qna: answered
            ? const ConversationQnAState(
                currentUser: ConversationQnAAnswer(userId: 1, q2: '3'),
              )
            : null,
      );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    resetTestAppPreferences();
  });

  group('ChatThreadPage', () {
    testWidgets(
      'renders message input and app bar when conversation is loaded',
      (tester) async {
        const conversation = ConversationSummaryModel(
          id: 10,
          source: ConversationSource.profileMatch,
          peer: ChatPeer(id: 2, fullName: 'Priya Patel'),
          contextProperty: ChatPropertyContext(id: 42, title: 'Modern 2BHK'),
        );

        final fakeMessagesState = MessagesState(
          messages: [
            ChatMessage(
              id: 100,
              conversationId: 10,
              senderId: 2,
              body: 'Hello!',
              createdAt: DateTime(2025, 5, 15, 14, 30),
            ),
          ],
          hasMoreOlder: false,
        );

        final widget = await testableWidgetAsync(
          overrides: [
            messagesControllerProvider.overrideWith(
              () => _FakeMessagesController(fakeMessagesState),
            ),
            visitsProvider.overrideWith((ref) async => const <VisitItem>[]),
          ],
          child: const ChatThreadPage(
            conversationId: 10,
            conversation: conversation,
          ),
        );

        await tester.pumpWidget(widget);
        // Use pump instead of pumpAndSettle to avoid timing out on
        // continuous animations (FlatmatesAvatar shimmer, etc.).
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // The app bar with the peer name should be visible.
        expect(find.text('Priya Patel'), findsWidgets);
        // The message input should be rendered.
        expect(find.byKey(const Key('chat_message_input')), findsOneWidget);
        // The existing message should be visible.
        expect(find.text('Hello!'), findsOneWidget);

        // Pump with a longer duration to let the ModeTooltipController's
        // scheduled timer fire so no timers are pending at test end.
        await tester.pump(const Duration(seconds: 5));
        await tester.pump(const Duration(milliseconds: 100));
      },
    );

    testWidgets('answers of both people do not hide the conversation', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const answer = ConversationQnAAnswer(
        userId: 1,
        q1: 'Quiet mornings',
        q2: '3',
        q3: 'Shared groceries',
      );
      await tester.pumpWidget(
        await testableWidgetAsync(
          overrides: [
            messagesControllerProvider.overrideWith(
              () => _FakeMessagesController(
                MessagesState(
                  messages: [
                    for (var i = 0; i < 3; i++)
                      ChatMessage(
                        id: 100 + i,
                        conversationId: 10,
                        senderId: 2,
                        body: 'Message $i',
                        createdAt: DateTime(2025, 5, 15, 14, 30 + i),
                      ),
                  ],
                  hasMoreOlder: false,
                ),
              ),
            ),
            visitsProvider.overrideWith((ref) async => const <VisitItem>[]),
          ],
          child: const ChatThreadPage(
            conversationId: 10,
            conversation: ConversationSummaryModel(
              id: 10,
              source: ConversationSource.profileMatch,
              peer: ChatPeer(id: 2, fullName: 'Priya Patel'),
              qna: ConversationQnAState(
                currentUser: answer,
                peer: answer,
                bothAnswered: true,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Both answered'), findsOneWidget);
      expect(find.text('Quiet mornings'), findsNothing);
      final card = find.byType(ChatQnAAnswersCard);
      expect(tester.getSize(card).height, lessThan(80));

      await tester.tap(find.text('Both answered'));
      await tester.pump();
      expect(find.text('Quiet mornings'), findsNWidgets(2));
      expect(tester.getSize(card).height, lessThan(844 / 2));

      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 100));
    });

    // An ended match keeps its date: only the status says that it is over.
    for (final (name, matchedAt, status) in [
      ('a chat without a match', null, ConversationStatus.active),
      ('an ended match', DateTime.utc(2026, 9, 30), ConversationStatus.closed),
    ]) {
      testWidgets('$name is not asked the match questions', (tester) async {
        await tester.pumpWidget(
          await testableWidgetAsync(
            overrides: [
              messagesControllerProvider.overrideWith(
                () => _FakeMessagesController(const MessagesState()),
              ),
              visitsProvider.overrideWith((ref) async => const <VisitItem>[]),
              chatsRepositoryProvider.overrideWith(
                (ref) =>
                    _QnARepository(ref, matchedAt: matchedAt, status: status),
              ),
            ],
            child: const ChatThreadPage(conversationId: 10, conversation: null),
          ),
        );
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('Priya Patel'), findsWidgets);
        expect(find.byType(ChatQnANudgeCard), findsNothing);

        await tester.pump(const Duration(seconds: 5));
        await tester.pump(const Duration(milliseconds: 100));
      });
    }

    testWidgets(
      'answers saved in the match sheet take the nudge off the open thread',
      (tester) async {
        await tester.pumpWidget(
          await testableWidgetAsync(
            overrides: [
              messagesControllerProvider.overrideWith(
                () => _FakeMessagesController(const MessagesState()),
              ),
              visitsProvider.overrideWith((ref) async => const <VisitItem>[]),
              chatsRepositoryProvider.overrideWith(
                (ref) =>
                    _QnARepository(ref, matchedAt: DateTime.utc(2026, 9, 30)),
              ),
            ],
            // Opened from the match celebration: only the id is known.
            child: const ChatThreadPage(conversationId: 10, conversation: null),
          ),
        );
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byType(ChatQnANudgeCard), findsOneWidget);
        expect(find.byType(ChatQnAAnswersCard), findsNothing);

        unawaited(
          FlatmatesBottomSheet.show<void>(
            context: tester.element(find.byType(ChatThreadPage)),
            isScrollControlled: true,
            builder: (_) => const MatchQnANudgeSheet(conversationId: 10),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        final submit = find.byIcon(Icons.check_rounded);
        await tester.ensureVisible(submit);
        await tester.pump();
        await tester.tap(submit);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();

        expect(find.byType(MatchQnANudgeSheet), findsNothing);
        expect(find.byType(ChatQnANudgeCard), findsNothing);
        expect(find.byType(ChatQnAAnswersCard), findsOneWidget);

        await tester.pump(const Duration(seconds: 5));
        await tester.pump(const Duration(milliseconds: 100));
      },
    );
  });
}
