import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flatmates_app/core/network/connectivity_monitor.dart';
import 'package:flatmates_app/core/network/flatmates_realtime_service.dart';
import 'package:flatmates_app/app/realtime_event_router.dart';
import 'package:flatmates_app/features/bootstrap/bootstrap_controller.dart';
import 'package:flatmates_app/features/chats/application/chat_list_controllers.dart';
import 'package:flatmates_app/features/chats/application/messages_controller.dart';

import '../../helpers/recording_api.dart';
import '../../helpers/test_helpers.dart';

/// A test-only provider that exposes its [Ref] so tests can call
/// [routeFlatmatesRealtimeEvent] with a real ref.
final _testRefProvider = Provider<Ref>((ref) => ref);

void main() {
  late ProviderContainer container;
  late Ref ref;

  setUp(() {
    container = ProviderContainer(overrides: []);
    addTearDown(container.dispose);
    ref = container.read(_testRefProvider);
  });

  group('routeFlatmatesRealtimeEvent', () {
    test('flatmate_new_match refreshes conversations and like tabs', () {
      const event = FlatmatesRealtimeEvent(
        type: 'new_notification',
        data: {'type_key': 'flatmate_new_match'},
      );
      expect(() => routeFlatmatesRealtimeEvent(ref, event), returnsNormally);
    });

    test('new_message event invalidates messages seed', () {
      const event = FlatmatesRealtimeEvent(
        type: 'new_message',
        data: {'conversation_id': 99},
      );
      expect(() => routeFlatmatesRealtimeEvent(ref, event), returnsNormally);
    });

    test('new_match events refresh conversations and like tabs', () {
      const event = FlatmatesRealtimeEvent(type: 'new_match', data: {});
      expect(() => routeFlatmatesRealtimeEvent(ref, event), returnsNormally);
    });

    test('generic notifications refresh notifications only', () {
      const event = FlatmatesRealtimeEvent(
        type: 'new_notification',
        data: {'type_key': 'some_other_type'},
      );
      expect(() => routeFlatmatesRealtimeEvent(ref, event), returnsNormally);
    });

    test('visit_updated refreshes visits providers', () {
      const event = FlatmatesRealtimeEvent(type: 'visit_updated', data: {});
      expect(() => routeFlatmatesRealtimeEvent(ref, event), returnsNormally);
    });

    test('conversation_updated refreshes conversation state', () {
      const event = FlatmatesRealtimeEvent(
        type: 'conversation_updated',
        data: {'conversation_id': 7},
      );
      expect(() => routeFlatmatesRealtimeEvent(ref, event), returnsNormally);
    });

    test('listing_status_changed is handled without error', () {
      const event = FlatmatesRealtimeEvent(
        type: 'listing_status_changed',
        data: {},
      );
      expect(() => routeFlatmatesRealtimeEvent(ref, event), returnsNormally);
    });

    test('unhandled event type does not throw', () {
      const event = FlatmatesRealtimeEvent(
        type: 'unknown_event_type',
        data: {},
      );
      expect(() => routeFlatmatesRealtimeEvent(ref, event), returnsNormally);
    });

    test('extracts conversation ids from nested data payload', () {
      const event = FlatmatesRealtimeEvent(
        type: 'new_message',
        data: {
          'data': {'conversation_id': 55},
        },
      );
      expect(() => routeFlatmatesRealtimeEvent(ref, event), returnsNormally);
    });
  });

  test('an event keeps the rows on screen while the list reloads', () async {
    final api = RecordingApi(
      (_) => ok({
        'items': [
          {
            'id': 1,
            'peer': {'id': 2, 'full_name': 'Priya'},
          },
        ],
        'next_cursor': null,
        'has_more': false,
      }),
    );
    api.container.read(conversationsListControllerProvider);
    await pumpEventQueue();

    routeFlatmatesRealtimeEvent(
      api.container.read(_testRefProvider),
      const FlatmatesRealtimeEvent(type: 'new_message', data: {}),
    );

    expect(
      api.container
          .read(conversationsListControllerProvider)
          .valueOrNull
          ?.items,
      hasLength(1),
    );
    await pumpEventQueue();
    expect(api.to('GET', '/flatmates/conversations'), hasLength(2));
  });

  test(
    'one new message reads the open thread and the list twice at most',
    () async {
      final api = RecordingApi(
        (request) => ok({
          'items': [
            if (request.path.endsWith('/messages'))
              {'id': 5, 'conversation_id': 7, 'sender_id': 0, 'body': 'Hi'},
          ],
          'next_cursor': null,
          'has_more': false,
        }),
        overrides: [
          bootstrapControllerProvider.overrideWith(FakeBootstrapController.new),
        ],
      );
      api.container
        ..read(conversationsListControllerProvider)
        ..listen(messagesControllerProvider(7), (_, _) {});
      await pumpEventQueue();
      api.requests.clear();

      // What the backend sends to the receiver of one message.
      for (final event in const [
        FlatmatesRealtimeEvent(
          type: 'new_message',
          data: {'conversation_id': 7, 'message_id': 6},
        ),
        FlatmatesRealtimeEvent(
          type: 'conversation_updated',
          data: {'conversation_id': 7},
        ),
        FlatmatesRealtimeEvent(
          type: 'new_notification',
          data: {
            'type_key': 'flatmate_new_message',
            'route': '/flatmates/chat/7',
          },
        ),
      ]) {
        routeFlatmatesRealtimeEvent(
          api.container.read(_testRefProvider),
          event,
        );
      }
      await pumpEventQueue();
      expect(
        api.to('GET', '/flatmates/conversations/7/messages'),
        hasLength(2),
      );
      expect(api.to('GET', '/flatmates/conversations'), hasLength(2));
    },
  );

  testWidgets('a thread read that hangs does not hide the next messages', (
    tester,
  ) async {
    var newest = 5;
    var hang = false;
    var markedAsRead = 0;
    final stuck = Completer<FakeAnswer>();
    FakeAnswer thread() => ok({
      'items': [
        // The backend sends the newest message first.
        for (var id = newest; id >= 1; id--)
          {
            'id': id,
            'conversation_id': 7,
            'sender_id': 0,
            'body': '$id',
            'created_at': '2026-12-01T10:00:00Z',
          },
      ],
      'next_cursor': null,
      'has_more': false,
    });
    final api = RecordingApi(
      (request) {
        if (request.method == 'POST') {
          markedAsRead++;
          return ok(null);
        }
        if (!request.path.endsWith('/messages')) {
          return ok({'items': [], 'next_cursor': null, 'has_more': false});
        }
        if (!hang) return thread();
        hang = false;
        return stuck.future;
      },
      overrides: [
        bootstrapControllerProvider.overrideWith(FakeBootstrapController.new),
      ],
    );
    final open = api.container.listen(messagesControllerProvider(7), (_, _) {});
    List<int> shown() => [for (final m in open.read().messages) m.id];
    await tester.pump(Duration.zero);
    expect(shown(), [1, 2, 3, 4, 5]);

    // The phone changes network: the read for message 6 gets no answer.
    hang = true;
    for (newest = 6; ; newest++) {
      routeFlatmatesRealtimeEvent(
        api.container.read(_testRefProvider),
        const FlatmatesRealtimeEvent(
          type: 'new_message',
          data: {'conversation_id': 7},
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      if (newest == 8) break;
    }
    expect(shown(), [1, 2, 3, 4, 5]);

    await tester.pump(const Duration(seconds: 5));
    await tester.pump(Duration.zero);
    expect(shown(), [1, 2, 3, 4, 5, 6, 7, 8]);
    expect(markedAsRead, 1);

    // The late answer still counts: it can hold a message no event told of.
    newest = 9;
    stuck.complete(thread());
    await tester.pump(Duration.zero);
    expect(shown().last, 9);
    expect(markedAsRead, 2);
  });

  test('back online, the open thread is read again', () async {
    final online = StreamController<bool>();
    addTearDown(online.close);
    final api = RecordingApi(
      (_) => ok({'items': [], 'next_cursor': null, 'has_more': false}),
      overrides: [
        bootstrapControllerProvider.overrideWith(FakeBootstrapController.new),
        connectivityProvider.overrideWith((_) => online.stream),
      ],
    );
    api.container.listen(messagesControllerProvider(7), (_, _) {});
    online.add(true);
    await pumpEventQueue();
    Iterable<Object> reads() =>
        api.to('GET', '/flatmates/conversations/7/messages');
    expect(reads(), hasLength(1));

    online.add(false);
    await pumpEventQueue();
    expect(reads(), hasLength(1));

    // No event told of the messages that came while the phone was offline.
    online.add(true);
    await pumpEventQueue();
    expect(reads(), hasLength(2));
  });
}
