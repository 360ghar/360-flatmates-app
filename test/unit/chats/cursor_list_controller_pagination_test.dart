import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flatmates_app/features/chats/application/cursor_list_controller.dart';

/// Plain model with no `==`/`hashCode` override — exercises the
/// key-based pagination path independently of object identity.
class _PlainItem {
  const _PlainItem(this.id, this.label);
  final int id;
  final String label;
}

class _PlainListController extends CursorListController<_PlainItem> {
  final List<({List<_PlainItem> items, String? nextCursor, bool hasMore})>
  _pages = [];

  void addPage(
    List<_PlainItem> items, {
    String? nextCursor,
    bool hasMore = false,
  }) {
    _pages.add((items: items, nextCursor: nextCursor, hasMore: hasMore));
  }

  int _callIndex = 0;
  final cursors = <String?>[];
  bool offline = false;

  @override
  Future<({List<_PlainItem> items, String? nextCursor, bool hasMore})>
  fetchPage({String? cursor}) async {
    cursors.add(cursor);
    if (offline) throw StateError('offline');
    final page = _pages[_callIndex++];
    return page;
  }

  @override
  int itemKey(_PlainItem item) => item.id;
}

final _provider =
    NotifierProvider<
      _PlainListController,
      AsyncValue<CursorListState<_PlainItem>>
    >(_PlainListController.new);

void main() {
  test(
    'loadMore appends new items for a plain (no-value-equality) model',
    () async {
      final container = ProviderContainer(
        overrides: [
          _provider.overrideWith(() {
            final controller = _PlainListController();
            controller.addPage(
              const [_PlainItem(1, 'a'), _PlainItem(2, 'b')],
              nextCursor: 'cursor1',
              hasMore: true,
            );
            controller.addPage(const [_PlainItem(3, 'c'), _PlainItem(4, 'd')]);
            return controller;
          }),
        ],
      );
      addTearDown(container.dispose);

      // Trigger build + initial load.
      container.read(_provider);
      // Allow the microtask-driven load() to complete.
      await Future<void>.delayed(Duration.zero);

      final firstState = container.read(_provider).valueOrNull!;
      expect(firstState.items.map((e) => e.id), [1, 2]);

      // Load the second page.
      await container.read(_provider.notifier).loadMore();

      final secondState = container.read(_provider).valueOrNull!;
      expect(secondState.items.map((e) => e.id), [1, 2, 3, 4]);
      expect(secondState.hasMore, isFalse);
    },
  );

  test(
    'failed refresh preserves pagination, local edits and end of list',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final controller = container.read(_provider.notifier)
        ..addPage(
          const [_PlainItem(1, 'first')],
          nextCursor: 'second',
          hasMore: true,
        )
        ..addPage(const [_PlainItem(2, 'second')]);
      await Future<void>.delayed(Duration.zero);
      controller.offline = true;
      final refresh = controller.refresh();
      controller.upsertOptimistically(const _PlainItem(3, 'pending'));
      await refresh;
      expect(container.read(_provider).requireValue.items.map((e) => e.id), [
        3,
        1,
      ]);
      controller.offline = false;
      await controller.loadMore();
      expect(controller.cursors, [null, null, 'second']);
      expect(container.read(_provider).requireValue.items.map((e) => e.id), [
        3,
        1,
        2,
      ]);
      controller.offline = true;
      await controller.refresh();
      await controller.loadMore();
      expect(controller.cursors, [null, null, 'second', null]);
    },
  );

  test(
    'overlapping pages preserve order, replace stale rows and confirm each key once',
    () async {
      for (var overlap = 0; overlap <= 8; overlap++) {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        final first = List.generate(8, (i) => _PlainItem(i, 'cached'));
        final next = List.generate(
          8,
          (i) => _PlainItem(8 - overlap + i, 'server'),
        );
        final controller = container.read(_provider.notifier)
          ..addPage(first, nextCursor: 'next', hasMore: true)
          ..addPage([...next, ...next]);
        await Future<void>.delayed(Duration.zero);
        controller.upsertOptimistically(_PlainItem(next.last.id, 'pending'));
        await controller.loadMore();
        final rows = container.read(_provider).requireValue.items;
        expect(
          rows.map((e) => e.id),
          {
            next.last.id,
            ...first.map((e) => e.id),
            ...next.map((e) => e.id),
          }.toList(),
        );
        expect(
          rows.where((e) => e.id >= 8 - overlap).map((e) => e.label),
          everyElement('server'),
        );
        controller.addPage([]);
        await controller.refresh();
        expect(container.read(_provider).requireValue.items, isEmpty);
      }
    },
  );

  for (final operation in ['refresh', 'loadMore']) {
    test(
      '$operation respects removals and re-inserts of newly optimistic rows',
      () async {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        final response = List.generate(4, (id) => _PlainItem(id, 'server'));
        final controller = container.read(_provider.notifier)
          ..addPage(
            const [_PlainItem(0, 'cached')],
            nextCursor: 'next',
            hasMore: true,
          )
          ..addPage(response)
          ..addPage(response);
        await controller.load();
        final loading = operation == 'refresh'
            ? controller.refresh()
            : controller.loadMore();
        controller.upsertOptimistically(const _PlainItem(1, 'pending'));
        controller.removeOptimistically(const _PlainItem(1, 'removed'));
        controller.upsertOptimistically(const _PlainItem(2, 'pending'));
        controller.removeWhereOptimistically((row) => row.id == 2);
        controller.upsertOptimistically(const _PlainItem(2, 'restored'));
        await loading;
        expect(container.read(_provider).requireValue.items, [
          response[2],
          response[0],
          response[3],
        ]);
        await controller.refresh();
        expect(container.read(_provider).requireValue.items, response);
      },
    );

    test(
      '$operation cannot restore rows removed during the same request',
      () async {
        for (var mask = 0; mask < 16; mask++) {
          final container = ProviderContainer();
          addTearDown(container.dispose);
          final initial = List.generate(4, (id) => _PlainItem(id, 'cached'));
          final response = List.generate(5, (id) => _PlainItem(id, 'server'));
          final controller = container.read(_provider.notifier)
            ..addPage(initial, nextCursor: 'next', hasMore: true)
            ..addPage(response)
            ..addPage(response);
          await Future<void>.delayed(Duration.zero);
          final loading = operation == 'refresh'
              ? controller.refresh()
              : controller.loadMore();
          bool removed(_PlainItem row) => (mask & (1 << row.id)) != 0;
          controller.removeWhereOptimistically(removed);
          await loading;
          final rows = container.read(_provider).requireValue.items;
          expect(
            rows,
            response.where((row) => !removed(row)),
            reason: 'mask $mask',
          );
          await controller.refresh();
          expect(container.read(_provider).requireValue.items, response);
        }
      },
    );
  }
}
