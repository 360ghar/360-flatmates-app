import 'dart:async';
import 'dart:math';

import 'package:flatmates_app/core/utils/cursor_list_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Keeps every page request open until the test answers it.
class _GatedController extends CursorListController<int> {
  final requests = <Completer<List<int>>>[];
  final cursors = <String?>[];
  String? nextCursor;

  @override
  Future<({List<int> items, String? nextCursor, bool hasMore})> fetchPage({
    String? cursor,
  }) async {
    final request = Completer<List<int>>();
    requests.add(request);
    cursors.add(cursor);
    return (
      items: await request.future,
      nextCursor: nextCursor,
      hasMore: nextCursor != null,
    );
  }

  @override
  int itemKey(int item) => item;
}

final _provider =
    NotifierProvider<_GatedController, AsyncValue<CursorListState<int>>>(
      _GatedController.new,
    );

void main() {
  late ProviderContainer container;
  late _GatedController controller;

  List<int>? items() => container.read(_provider).valueOrNull?.items;

  Future<void> answer(int request, List<int> rows) async {
    controller.requests[request].complete(rows);
    await pumpEventQueue();
  }

  setUp(() {
    container = ProviderContainer();
    addTearDown(container.dispose);
  });

  test('an invalidate during a load discards the older response', () async {
    controller = container.read(_provider.notifier);
    await pumpEventQueue();
    container.invalidate(_provider);
    expect(container.read(_provider).isLoading, isTrue);
    await pumpEventQueue();

    await answer(0, [1]);
    expect(items(), isNull, reason: 'the older response must not be shown');
    expect(controller.requests, hasLength(2));

    await answer(1, [2]);
    expect(items(), [2]);
  });

  test('an invalidate drops the pending optimistic rows', () async {
    controller = container.read(_provider.notifier);
    await pumpEventQueue();
    await answer(0, [1]);
    controller.upsertOptimistically(7);

    container.invalidate(_provider);
    container.read(_provider);
    await pumpEventQueue();
    await answer(1, [2]);

    expect(items(), [2]);
  });

  test('an invalidate drops the cursor of the older rows', () async {
    controller = container.read(_provider.notifier)..nextCursor = 'older';
    await pumpEventQueue();
    await answer(0, [1]);

    container.invalidate(_provider);
    container.read(_provider);
    await pumpEventQueue();
    controller.requests[1].completeError(StateError('offline'));
    await pumpEventQueue();
    controller.upsertOptimistically(7);
    unawaited(controller.loadMore());
    await pumpEventQueue();

    expect(controller.cursors, [null, null, null]);
  });

  test('a failed refresh keeps the changes made while it ran', () async {
    controller = container.read(_provider.notifier);
    await pumpEventQueue();
    await answer(0, [1, 2]);
    final refresh = controller.refresh();
    controller
      ..removeOptimistically(1)
      ..upsertOptimistically(3);

    controller.requests[1].completeError(StateError('offline'));
    await refresh;

    expect(items(), [3, 2]);
    expect(container.read(_provider).valueOrNull?.hasError, isTrue);
  });

  test('an upsert before the first load does not skip that load', () async {
    controller = container.read(_provider.notifier);
    controller.upsertOptimistically(5);
    await pumpEventQueue();

    expect(controller.requests, hasLength(1));
    await answer(0, [1, 2]);
    expect(items(), [5, 1, 2]);
  });

  test('a refresh right after an invalidate fetches once', () async {
    controller = container.read(_provider.notifier);
    await pumpEventQueue();
    await answer(0, [1]);
    container.invalidate(_provider);
    unawaited(controller.refresh());
    await pumpEventQueue();
    await answer(1, [2]);

    expect(items(), [2]);
    expect(controller.requests, hasLength(2));
  });

  // Any order of reloads, optimistic edits, account switches (an invalidate)
  // and slow or failed answers. Rows are numbered account * 100 + n.
  test('random orders never show the rows of an earlier account', () async {
    final seed = Random().nextInt(1 << 32);
    final random = Random(seed);
    for (var run = 0; run < 200; run++) {
      final container = ProviderContainer();
      final controller = container.read(_provider.notifier);
      final sentBy = <int>[];
      var account = 1;
      var answered = 0;
      final pending = <int>{};

      Future<void> answerNext({required bool fail}) async {
        await pumpEventQueue();
        while (sentBy.length < controller.requests.length) {
          sentBy.add(account);
        }
        if (answered == controller.requests.length) return;
        final request = controller.requests[answered];
        final base = sentBy[answered++] * 100;
        fail
            ? request.completeError(StateError('offline'))
            : request.complete([base + 1, base + 2]);
        await pumpEventQueue();
        while (sentBy.length < controller.requests.length) {
          sentBy.add(account);
        }
      }

      for (var step = 0; step < 12; step++) {
        final row = account * 100 + 50 + random.nextInt(3);
        switch (random.nextInt(7)) {
          case 0:
            unawaited(controller.refresh());
          case 1:
            controller.upsertOptimistically(row);
            pending.add(row);
          case 2:
            controller.removeOptimistically(row);
            pending.remove(row);
          case 3:
            await answerNext(fail: false);
          case 4:
            await answerNext(fail: true);
          case 5:
            await pumpEventQueue();
          case 6:
            // Requests sent so far carry the token of the old account.
            await pumpEventQueue();
            while (sentBy.length < controller.requests.length) {
              sentBy.add(account);
            }
            account++;
            pending.clear();
            container.invalidate(_provider);
            if (random.nextBool()) container.read(_provider);
        }
        final shown = container.read(_provider).valueOrNull?.items ?? [];
        expect(
          shown.where((row) => row ~/ 100 != account),
          isEmpty,
          reason: 'seed $seed run $run step $step',
        );
      }

      unawaited(controller.refresh());
      await pumpEventQueue();
      while (answered < controller.requests.length) {
        await answerNext(fail: false);
      }
      final base = account * 100;
      expect(
        container.read(_provider).valueOrNull?.items.toSet(),
        {base + 1, base + 2, ...pending},
        reason: 'seed $seed run $run',
      );
      container.dispose();
    }
  });
}
