import 'dart:async';
import 'dart:io';

import 'package:flatmates_app/core/domain/wire_enums.dart';
import 'package:flatmates_app/core/errors/app_failure.dart';
import 'package:flatmates_app/core/network/realtime_providers.dart';
import 'package:flatmates_app/core/storage/image_upload_service.dart';
import 'package:flatmates_app/features/chats/chat_thread_page.dart';
import 'package:flatmates_app/features/chats/chats_repository.dart';
import 'package:flatmates_app/features/chats/presentation/chat_peer_profile_page.dart';
import 'package:flatmates_app/features/chats/presentation/widgets/chat_pre_message_area.dart';
import 'package:flatmates_app/features/visits/visits_repository.dart';
import 'package:flatmates_app/l10n/gen/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/test_helpers.dart';

ConversationSummaryModel _chat(String? status) =>
    ConversationSummaryModel.fromJson({
      'id': 10,
      'source': 'profile_match',
      'status': status,
      'peer': {'id': 2, 'full_name': 'Priya Patel'},
      'context_property': {'id': 42, 'title': 'Modern 2BHK'},
    });

/// The server: it refuses a message in any chat that is not active, as
/// `send_message` does.
class _Server extends ChatsRepository {
  _Server(super.ref, this.status, {this.empty = false});

  String status;
  final bool empty;

  @override
  Future<ConversationSummaryModel> fetchConversation(int id) async =>
      _chat(status);

  @override
  Future<MessagesPage> fetchMessages(
    int conversationId, {
    String? cursor,
    int limit = 50,
  }) async => MessagesPage(
    messages: [
      if (!empty)
        ChatMessage(
          id: 100,
          conversationId: 10,
          senderId: 2,
          body: 'Hello!',
          createdAt: DateTime(2026, 5, 15, 14, 30),
        ),
    ],
    hasMore: false,
  );

  @override
  Future<int?> sendMessage({
    required int conversationId,
    String? body,
    String? attachmentUrl,
    MessageType messageType = MessageType.text,
    Map<String, dynamic>? metadata,
  }) async {
    if (status == 'active') return 101;
    throw const ValidationFailure(
      fieldMessages: {'detail': 'Conversation is not active'},
    );
  }

  @override
  Future<void> markMessagesAsRead(int conversationId) async {}
}

class _PhotoService extends Fake implements ImageUploadService {
  @override
  Future<List<File>> pickImages({int limit = 10}) async => [File('photo.jpg')];

  @override
  Future<UploadResult> uploadChatPhoto(
    File file, {
    UploadProgressCallback? onProgress,
  }) async => const UploadSuccess('https://example.com/photo.jpg');
}

late _Server _server;

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Lets the mode tooltip and the toast finish, so no timer is left.
Future<void> _finish(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 6));
  await tester.pump(const Duration(seconds: 1));
}

Future<AppLocalizations> _open(
  WidgetTester tester, {
  required String serverStatus,
  required ConversationSummaryModel? conversation,
  bool empty = false,
  Stream<FlatmatesRealtimeEvent> events = const Stream.empty(),
}) async {
  await tester.pumpWidget(
    await testableWidgetAsync(
      overrides: [
        chatsRepositoryProvider.overrideWith(
          (ref) => _server = _Server(ref, serverStatus, empty: empty),
        ),
        visitsProvider.overrideWith((ref) async => const <VisitItem>[]),
        imageUploadServiceProvider.overrideWithValue(_PhotoService()),
        flatmatesRealtimeEventProvider.overrideWith((ref) => events),
      ],
      child: ChatThreadPage(conversationId: 10, conversation: conversation),
    ),
  );
  await _settle(tester);
  return AppLocalizations.of(tester.element(find.byType(ChatThreadPage)));
}

void _expectOpen() {
  expect(find.byKey(const Key('chat_message_input')), findsOneWidget);
  expect(find.byKey(const Key('chat_schedule_visit_button')), findsOneWidget);
  expect(find.byKey(const Key('chat_closed_notice')), findsNothing);
}

void _expectClosed() {
  expect(find.byKey(const Key('chat_closed_notice')), findsOneWidget);
  expect(find.byKey(const Key('chat_message_input')), findsNothing);
  expect(find.byKey(const Key('chat_photo_button')), findsNothing);
  expect(find.byType(ChatIcebreakerRow), findsNothing);
  expect(find.byKey(const Key('chat_schedule_visit_button')), findsNothing);
  // Report and block still work on a closed chat.
  expect(find.byKey(const Key('chat_more_button')), findsOneWidget);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    resetTestAppPreferences();
  });

  for (final status in ['closed', 'blocked', 'archived']) {
    testWidgets(
      'a chat that is $status can be read but offers nothing refused',
      (tester) async {
        await _open(tester, serverStatus: status, conversation: _chat(status));

        expect(find.text('Hello!'), findsOneWidget);
        _expectClosed();
        await _finish(tester);
      },
    );
  }

  for (final status in ['active', null, 'a_later_status']) {
    testWidgets('a chat with status $status keeps the message box', (
      tester,
    ) async {
      await _open(tester, serverStatus: 'active', conversation: _chat(status));

      _expectOpen();
      await _finish(tester);
    });
  }

  testWidgets('an empty closed chat does not ask for a first message', (
    tester,
  ) async {
    final locale = await _open(
      tester,
      serverStatus: 'closed',
      conversation: null,
      empty: true,
    );

    _expectClosed();
    expect(find.text(locale.noMessagesYet), findsOneWidget);
    expect(find.text(locale.noMessagesYetHint), findsNothing);
    await _finish(tester);
  });

  // Opened from the list, and opened by a push that gave only the id.
  for (final conversation in [_chat('active'), null]) {
    final from = conversation == null ? 'a push' : 'the list';

    testWidgets('a refused message closes the chat opened from $from', (
      tester,
    ) async {
      await _open(tester, serverStatus: 'active', conversation: conversation);
      _expectOpen();

      _server.status = 'closed';
      await tester.enterText(
        find.byKey(const Key('chat_message_input')),
        'Is it free?',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('chat_send_button')));
      await _settle(tester);

      _expectClosed();
      await _finish(tester);
    });
  }

  testWidgets('a refused photo closes the open chat', (tester) async {
    await _open(tester, serverStatus: 'active', conversation: _chat('active'));

    _server.status = 'closed';
    await tester.tap(find.byKey(const Key('chat_photo_button')));
    await _settle(tester);

    _expectClosed();
    await _finish(tester);
  });

  // Both users liked each other again after a block: the server reopens the
  // same conversation.
  for (final conversation in [_chat('blocked'), null]) {
    final from = conversation == null ? 'a push' : 'the list';

    testWidgets('pull to refresh reopens the chat opened from $from', (
      tester,
    ) async {
      await _open(tester, serverStatus: 'blocked', conversation: conversation);
      _expectClosed();

      _server.status = 'active';
      await tester.fling(find.text('Hello!'), const Offset(0, 400), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await _settle(tester);

      _expectOpen();
      await _finish(tester);
    });
  }

  testWidgets('a new match reopens only its own chat', (tester) async {
    final events = StreamController<FlatmatesRealtimeEvent>.broadcast();
    addTearDown(events.close);
    await _open(
      tester,
      serverStatus: 'blocked',
      conversation: _chat('blocked'),
      events: events.stream,
    );
    _server.status = 'active';

    for (final (id, expectChat) in [(11, _expectClosed), (10, _expectOpen)]) {
      events.add(
        FlatmatesRealtimeEvent(
          type: 'new_match',
          data: {'conversation_id': id},
        ),
      );
      await _settle(tester);
      expectChat();
    }
    await _finish(tester);
  });

  // Only the peer answered the match questions. The server refuses answers
  // after the match has ended.
  for (final (status, asks) in [
    ('active', findsOneWidget),
    ('closed', findsNothing),
  ]) {
    testWidgets('the peer answers in a chat that is $status', (tester) async {
      final locale = await _open(
        tester,
        serverStatus: status,
        conversation: _chat(status).copyWith(
          qna: const ConversationQnAState(
            peer: ConversationQnAAnswer(userId: 2, q1: 'Quiet mornings'),
          ),
        ),
      );

      expect(find.text(locale.qnaAnswerCta), asks);
      expect(find.text(locale.qnaPeerAnsweredPrompt), asks);
      await tester.tap(find.byKey(const Key('chat_qna_answers')));
      await _settle(tester);
      expect(find.text('Quiet mornings'), findsOneWidget);
      await _finish(tester);
    });
  }

  for (final (status, visits) in [
    ('closed', findsNothing),
    (null, findsOneWidget),
  ]) {
    testWidgets('the peer page of a $status chat and Schedule visit', (
      tester,
    ) async {
      await tester.pumpWidget(
        await testableWidgetAsync(
          overrides: [
            peerProfileProvider.overrideWith((ref, id) async => null),
            peerCompatibilityProvider.overrideWith((ref, id) async => null),
          ],
          child: ChatPeerProfilePage(userId: 2, conversation: _chat(status)),
        ),
      );
      await _settle(tester);

      expect(find.byKey(const ValueKey('peer_action_visit')), visits);
      expect(find.byKey(const ValueKey('peer_action_report')), findsOneWidget);
    });
  }
}
