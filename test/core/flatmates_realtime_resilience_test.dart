import 'dart:async';
import 'dart:math';

import 'package:flatmates_app/core/network/flatmates_realtime_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../helpers/fake_supabase.dart';

/// Lets the fake clock run until [done], at most ten minutes.
Future<void> _runUntil(WidgetTester tester, bool Function() done) async {
  for (var i = 0; !done(); i++) {
    if (i == 6000) fail('no new attempt in ten minutes');
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  test('a token that arrives late never joins the channel', () async {
    SharedPreferences.setMockInitialValues({});
    await FakeSupabase().start();
    final client = Supabase.instance.client;
    final seed = DateTime.now().microsecondsSinceEpoch;
    final random = Random(seed);
    for (var run = 0; run < 20; run++) {
      final service = FlatmatesRealtimeService();
      final pending = <String, Completer<String?>>{};
      var attempts = 0;
      void signIn() => service.connect(
        channelName: 'flatmates:user:1',
        tokenRefresher: () =>
            (pending['token-$run-${++attempts}'] = Completer()).future,
      );
      signIn();
      final steps = <int>[];
      for (var step = 0; step < 8; step++) {
        steps.add(random.nextInt(3));
        switch (steps.last) {
          case 0: // The network drops and comes back.
            service.setNetworkAvailable(false);
            service.setNetworkAvailable(true);
          case 1: // Sign out and in.
            service.disconnect();
            signIn();
          case 2 when pending.isNotEmpty: // Any of the tokens arrives.
            final token = pending.keys.elementAt(
              random.nextInt(pending.length),
            );
            pending.remove(token)!.complete(token);
        }
        await pumpEventQueue();
        final reason = 'seed $seed, run $run, steps $steps';
        expect(client.getChannels().length, lessThan(2), reason: reason);
        if (client.getChannels().isNotEmpty) {
          expect(
            client.realtime.accessToken,
            'token-$run-$attempts',
            reason: reason,
          );
        }
      }
      service.dispose();
      await pumpEventQueue();
    }
  });

  testWidgets('failed attempts wait longer, up to a minute', (tester) async {
    for (final (error, waits) in [
      (null, [1, 2, 4, 8, 16, 32, 60, 60]),
      ('SocketException: Failed host lookup', [5, 10, 20, 40, 60, 60]),
    ]) {
      final service = FlatmatesRealtimeService();
      final attempts = <DateTime>[];
      service.connect(
        channelName: 'flatmates:user:1',
        tokenRefresher: () async {
          attempts.add(tester.binding.clock.now());
          return error == null ? null : throw StateError(error);
        },
      );
      List<int> gaps() => [
        for (var i = 1; i < attempts.length; i++)
          attempts[i].difference(attempts[i - 1]).inSeconds,
      ];
      await _runUntil(tester, () => attempts.length > waits.length);
      expect(gaps(), waits, reason: '$error');

      // The network comes back: one attempt at once, then from the start.
      service.setNetworkAvailable(false);
      await tester.pump(const Duration(minutes: 5));
      expect(attempts.length, waits.length + 1, reason: 'tries while offline');
      attempts.clear();
      service.setNetworkAvailable(true);
      await _runUntil(tester, () => attempts.length == 3);
      expect(gaps(), waits.take(2), reason: '$error, back online');
      service.dispose();
    }
  });

  testWidgets('a joined channel starts the wait again', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(FakeSupabase().start);
    final client = Supabase.instance.client;
    final service = FlatmatesRealtimeService();
    final attempts = <DateTime>[];
    String? token;
    service.connect(
      channelName: 'flatmates:user:1',
      tokenRefresher: () async {
        attempts.add(tester.binding.clock.now());
        return token;
      },
    );
    await _runUntil(tester, () => attempts.length == 5);
    token = 'token';
    await _runUntil(tester, () => client.getChannels().isNotEmpty);
    final channel = client.getChannels().single;
    // ignore: invalid_use_of_internal_member
    channel.joinPush.trigger('ok', {});
    await tester.pump();

    final before = attempts.length;
    channel.trigger('phx_error', 'closed by the server');
    final lost = tester.binding.clock.now();
    await _runUntil(tester, () => attempts.length > before);
    expect(attempts.last.difference(lost), const Duration(seconds: 1));
    service.dispose();
    await tester.pump(const Duration(minutes: 1));
  });

  group('isFlatmatesRealtimeNetworkError', () {
    test('detects failed host lookup / SocketException', () {
      expect(
        isFlatmatesRealtimeNetworkError(
          'WebSocketChannelException: SocketException: Failed host lookup: '
          "'zthcndwkvhstjgusovqw.supabase.co' "
          '(OS Error: nodename nor servname provided, or not known, errno = 8)',
        ),
        isTrue,
      );
    });

    test('returns false for null and non-network messages', () {
      expect(isFlatmatesRealtimeNetworkError(null), isFalse);
      expect(isFlatmatesRealtimeNetworkError('JWT expired'), isFalse);
      expect(isFlatmatesRealtimeNetworkError('Unauthorized'), isFalse);
    });
  });

  group('realtime reconnect delay helpers', () {
    test('network errors floor wait at min delay', () {
      expect(
        realtimeReconnectWaitSeconds(
          currentDelaySeconds: 1,
          isNetworkError: true,
        ),
        kRealtimeNetworkErrorMinDelaySeconds,
      );
      expect(
        realtimeReconnectWaitSeconds(
          currentDelaySeconds: 10,
          isNetworkError: true,
        ),
        10,
      );
    });

    test('doubles delay and caps at max', () {
      expect(
        nextRealtimeReconnectDelaySeconds(
          currentDelaySeconds: 5,
          isNetworkError: true,
        ),
        10,
      );
      expect(
        nextRealtimeReconnectDelaySeconds(
          currentDelaySeconds: 40,
          isNetworkError: true,
        ),
        kRealtimeMaxReconnectDelaySeconds,
      );
      expect(
        nextRealtimeReconnectDelaySeconds(
          currentDelaySeconds: 1,
          isNetworkError: false,
        ),
        2,
      );
    });

    test('the next wait is 1 to 60 seconds and not shorter than this one', () {
      for (var now = 0; now <= kRealtimeMaxReconnectDelaySeconds; now++) {
        for (final isNetworkError in [false, true]) {
          final wait = realtimeReconnectWaitSeconds(
            currentDelaySeconds: now,
            isNetworkError: isNetworkError,
          );
          final next = nextRealtimeReconnectDelaySeconds(
            currentDelaySeconds: now,
            isNetworkError: isNetworkError,
          );
          expect(wait, inInclusiveRange(1, kRealtimeMaxReconnectDelaySeconds));
          expect(
            next,
            inInclusiveRange(wait, kRealtimeMaxReconnectDelaySeconds),
          );
        }
      }
    });
  });

  group('FlatmatesRealtimeService network pause', () {
    test('setNetworkAvailable(false) keeps channel config without opening', () {
      final service = FlatmatesRealtimeService();
      addTearDown(service.dispose);

      service.setNetworkAvailable(false);
      service.connect(
        channelName: 'flatmates:user:1',
        tokenRefresher: () async => 'token',
      );

      expect(service.channelName, 'flatmates:user:1');
      expect(service.isNetworkAvailable, isFalse);
      expect(service.isConnecting, isFalse);
      expect(service.hasPendingReconnect, isFalse);
    });

    test('offline cancels pending reconnect timer state', () {
      final service = FlatmatesRealtimeService();
      addTearDown(service.dispose);

      // Offline before connect — no timer should be armed.
      service.setNetworkAvailable(false);
      service.connect(
        channelName: 'flatmates:user:99',
        tokenRefresher: () async => null,
      );
      expect(service.hasPendingReconnect, isFalse);

      service.setNetworkAvailable(true);
      // Still offline path already false; going online with null token would
      // schedule reconnect if Supabase were not required — without Supabase
      // init, open path may throw. Pause again to ensure no crash.
      service.setNetworkAvailable(false);
      expect(service.isNetworkAvailable, isFalse);
      expect(service.hasPendingReconnect, isFalse);
    });

    test('connect is idempotent for same channel while offline', () {
      final service = FlatmatesRealtimeService();
      addTearDown(service.dispose);

      service.setNetworkAvailable(false);
      service.connect(
        channelName: 'flatmates:user:1',
        tokenRefresher: () async => 'a',
      );
      service.connect(
        channelName: 'flatmates:user:1',
        tokenRefresher: () async => 'b',
      );

      expect(service.channelName, 'flatmates:user:1');
      expect(service.isConnecting, isFalse);
    });
  });
}
