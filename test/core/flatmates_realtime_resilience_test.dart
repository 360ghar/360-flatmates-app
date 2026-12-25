import 'dart:async';
import 'dart:math';

import 'package:flatmates_app/core/network/flatmates_realtime_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../helpers/fake_supabase.dart';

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

    test('every wait is 1 to 60 seconds and never gets shorter', () {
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
