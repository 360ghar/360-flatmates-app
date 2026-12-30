import 'dart:math';

import 'package:flatmates_app/features/bootstrap/bootstrap_controller.dart';
import 'package:flatmates_app/features/chats/application/messages_controller.dart';
import 'package:flatmates_app/features/chats/chats_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/random_check.dart';
import '../../helpers/test_helpers.dart';

/// A thread on a server that gives [pageSize] messages a time, newest first
/// page, ordered by id like the backend. An answer can fail, and can be late
/// and so older than one that was asked for after it.
class _Server extends ChatsRepository {
  _Server(super.ref, this.random);

  static const pageSize = 3;

  final Random random;
  final rows = <ChatMessage>[];
  bool reliable = false;

  /// Only the newest page arrives.
  bool olderPagesFail = false;
  int readMarks = 0;

  void receive(int count, {int from = 1}) {
    for (var i = 0; i < count; i++) {
      rows.add(
        ChatMessage(
          id: rows.length + 1,
          conversationId: 10,
          senderId: from, // 1 is the user, from another device
          body: 'text',
          // Many share one second.
          createdAt: DateTime(2026).add(Duration(seconds: rows.length ~/ 4)),
        ),
      );
    }
  }

  @override
  Future<MessagesPage> fetchMessages(
    int conversationId, {
    String? cursor,
    int limit = 50,
  }) async {
    if (olderPagesFail && cursor != null) throw StateError('offline');
    final before = cursor == null ? rows.length + 1 : int.parse(cursor);
    final older = rows.where((m) => m.id < before).toList();
    final page = older.sublist(max(0, older.length - pageSize));
    final hasMore = older.length > pageSize;
    if (!reliable) {
      for (var turn = random.nextInt(4); turn > 0; turn--) {
        await Future<void>.delayed(Duration.zero);
      }
      if (random.nextInt(5) == 0) throw StateError('offline');
    }
    return MessagesPage(
      messages: page,
      hasMore: hasMore,
      nextCursor: hasMore ? '${page.first.id}' : null,
    );
  }

  @override
  Future<void> markMessagesAsRead(int conversationId) async => readMarks++;

  @override
  Future<
    ({List<ConversationSummaryModel> items, String? nextCursor, bool hasMore})
  >
  fetchConversationsPage({String? cursor, int limit = 20}) async => (
    items: const <ConversationSummaryModel>[],
    nextCursor: null,
    hasMore: false,
  );
}

void main() {
  // An open thread listens to the network state, which is a plugin.
  TestWidgetsFlutterBinding.ensureInitialized();

  /// An open thread on a reliable [_Server] with [count] messages.
  Future<(_Server, MessagesController, List<int> Function())> openThread(
    int count,
  ) async {
    late _Server server;
    final container = ProviderContainer(
      overrides: [
        bootstrapControllerProvider.overrideWith(FakeBootstrapController.new),
        chatsRepositoryProvider.overrideWith(
          (ref) => server = _Server(ref, Random(0))..reliable = true,
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(bootstrapControllerProvider.future);
    container.read(chatsRepositoryProvider);
    server.receive(count, from: 2);
    final provider = messagesControllerProvider(10);
    container.listen(provider, (_, _) {});
    await pumpEventQueue();
    return (
      server,
      container.read(provider.notifier),
      () => container.read(provider).messages.map((m) => m.id).toList(),
    );
  }

  test('only a new message from the other person marks as read', () async {
    final (server, thread, _) = await openThread(2);
    Future<int> marksAfterRefetch() async {
      server.readMarks = 0;
      await thread.refetchLatest();
      await pumpEventQueue();
      return server.readMarks;
    }

    expect(server.readMarks, 0, reason: 'the page marks the first load');
    expect(await marksAfterRefetch(), 0, reason: 'nothing new');
    server.receive(1);
    expect(await marksAfterRefetch(), 0, reason: 'an own message');
    server.receive(2, from: 2);
    expect(await marksAfterRefetch(), 1);
    expect(await marksAfterRefetch(), 0, reason: 'already marked');
    server.receive(5, from: 2); // more than one page
    expect(await marksAfterRefetch(), 1);
  });

  test('the newest messages show when the page before them fails', () async {
    final (server, thread, shown) = await openThread(2);
    server
      ..receive(8, from: 2)
      ..olderPagesFail = true;
    await thread.refetchLatest();
    expect(shown(), [1, 2, 8, 9, 10]);

    server.receive(1, from: 2);
    await thread.refetchLatest();
    expect(shown(), [1, 2, 8, 9, 10, 11]);

    server.olderPagesFail = false;
    await thread.refetchLatest();
    expect(shown(), [for (var id = 1; id <= 11; id++) id]);
  });

  test('scrolling to the top shows every message once, in order', () async {
    await checkRandom(150, (random) async {
      late _Server server;
      final container = ProviderContainer(
        overrides: [
          bootstrapControllerProvider.overrideWith(FakeBootstrapController.new),
          chatsRepositoryProvider.overrideWith(
            (ref) => server = _Server(ref, random),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(chatsRepositoryProvider);
      server.receive(random.nextInt(12));
      final provider = messagesControllerProvider(10);
      container.listen(provider, (_, next) {
        final ids = next.messages.map((m) => m.id).toList();
        expect(
          ids,
          [
            ...{...ids},
          ]..sort(),
          reason: 'twice or out of order',
        );
      });
      final thread = container.read(provider.notifier);

      final running = <Future<void>>[];
      for (var step = 0; step < 10; step++) {
        switch (random.nextInt(4)) {
          case 0:
            server.receive(random.nextInt(9));
          case 1:
            running.add(thread.refetchLatest());
          case 2:
            running.add(thread.loadOlder());
          default:
            await Future<void>.delayed(Duration.zero);
        }
      }
      await Future.wait(running);
      await pumpEventQueue();

      server.reliable = true;
      await thread.refetchLatest();
      for (var i = 0; container.read(provider).hasMoreOlder; i++) {
        if (i > 100) fail('never reaches the top');
        await thread.loadOlder();
      }
      expect(
        container.read(provider).messages.map((m) => m.id),
        server.rows.map((m) => m.id),
      );
    });
  });
}
