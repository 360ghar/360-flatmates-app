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

  void receive(int count) {
    for (var i = 0; i < count; i++) {
      rows.add(
        ChatMessage(
          id: rows.length + 1,
          conversationId: 10,
          senderId: 1, // the user, from another device: nothing to mark read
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
}

void main() {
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
