import 'dart:async';
import 'dart:math';

import 'package:flatmates_app/core/providers.dart';
import 'package:flatmates_app/features/bootstrap/bootstrap_controller.dart';
import 'package:flatmates_app/features/discover/application/discover_feed_controller.dart';
import 'package:flatmates_app/features/discover/data/property_listing_dto.dart';
import 'package:flatmates_app/features/discover/discover_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_helpers.dart';

/// Serves [pages] of bedroom counts. A test hides rows by filtering on
/// bedrooms in the app, which the server here ignores unless [filteredPages]
/// has pages for that filter.
class _PagedRepository extends DiscoverRepository {
  _PagedRepository(super.ref);

  List<List<int>> pages = [];
  final filteredPages = <int, List<List<int>>>{};
  final requests = <({DiscoverFilters? filters, String? cursor})>[];

  /// When set, requests wait here until the test answers them.
  List<Completer<void>>? gate;
  bool failing = false;

  @override
  Future<({List<PropertyListing> items, int rawCount, String? nextCursor})>
  fetchListingsPage({
    String? cursor,
    int limit = 20,
    FlatmatesProfileModel? currentUser,
    DiscoverFilters? filters,
  }) async {
    requests.add((filters: filters, cursor: cursor));
    final index = int.parse(cursor ?? '0');
    final pages = filteredPages[filters?.bedrooms] ?? this.pages;
    if (gate case final waiting?) {
      final answer = Completer<void>();
      waiting.add(answer);
      await answer.future;
    }
    if (failing) throw StateError('offline');
    final rows = index < pages.length ? pages[index] : <int>[];
    return (
      items: [
        for (final (i, bedrooms) in rows.indexed)
          PropertyListingDto.fromJson({
            'id': index * 100 + i,
            'owner_id': 999,
            'title': 'Home',
            'bedrooms': bedrooms,
          }),
      ],
      rawCount: rows.length,
      nextCursor: index + 1 < pages.length ? '${index + 1}' : null,
    );
  }
}

void main() {
  late ProviderContainer container;
  late _PagedRepository repository;

  setUp(() {
    container = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(fakeAppConfig()),
        bootstrapControllerProvider.overrideWith(FakeBootstrapController.new),
        discoverRepositoryProvider.overrideWith(
          (ref) => repository = _PagedRepository(ref),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(discoverRepositoryProvider);
  });

  DiscoverFeedController feed() =>
      container.read(discoverFeedControllerProvider.notifier);
  DiscoverFeedState state() => container.read(discoverFeedControllerProvider);
  List<int> visible() =>
      container.read(filteredListingsProvider).map((l) => l.id).toList();

  Future<void> start() async {
    await container.read(bootstrapControllerProvider.future);
    feed();
    await pumpEventQueue();
  }

  test('a page the filters hide completely does not end the feed', () async {
    repository.pages = [
      [2, 2],
      [2],
      [1, 2],
      [2],
      [1],
    ];
    await start();
    feed().updateBedrooms(1);
    await pumpEventQueue();
    expect(visible(), [200]);

    await feed().loadMore();
    expect(visible(), [200, 400]);
    expect(state().hasMore, isFalse);
  });

  test('paging past hidden rows is bounded', () async {
    repository.pages = List.generate(1000, (_) => [2]);
    await start();
    repository.requests.clear();
    feed().updateBedrooms(1);
    await pumpEventQueue();
    expect(state().isLoading, isFalse);
    expect(state().hasMore, isTrue);
    expect(repository.requests.length, inInclusiveRange(2, 10));
  });

  test('a refresh during a load waits for one fresh page', () async {
    repository.pages = [
      [1],
    ];
    repository.gate = [];
    await start();
    var refreshed = false;
    unawaited(feed().refresh().then((_) => refreshed = true));
    await pumpEventQueue();
    expect(repository.requests, hasLength(1));

    repository.gate![0].complete();
    await pumpEventQueue();
    expect(refreshed, isFalse);
    expect(repository.requests, hasLength(2));

    repository.gate![1].complete();
    await pumpEventQueue();
    expect(refreshed, isTrue);
    expect(repository.requests, hasLength(2));
    expect(visible(), [0]);
  });

  test('a failed refresh from before a filter change shows no error', () async {
    repository.pages = [
      [1],
    ];
    await start();
    repository.gate = [];
    unawaited(feed().refresh());
    await pumpEventQueue();
    feed().updateBedrooms(1);
    repository.failing = true;
    repository.gate![0].complete();
    await Future<void>.delayed(Duration.zero);
    expect(state().hasError, isFalse);
  });

  test('a first page from before a filter change is not shown', () async {
    repository
      ..pages = [
        [3],
      ]
      ..filteredPages[2] = [
        [2, 2],
      ]
      ..gate = [];
    await start();
    feed().updateFilters(const DiscoverFilters(bedrooms: 2));

    repository.gate![0].complete();
    await pumpEventQueue();
    expect(state().listings, isEmpty);
    expect(state().isLoading, isTrue);

    repository.gate![1].complete();
    await pumpEventQueue();
    expect(state().listings.map((l) => l.id), [0, 1]);
    expect(state().isLoading, isFalse);
  });

  for (final fails in [false, true]) {
    test('a next page from before a filter change is dropped when it '
        '${fails ? 'fails' : 'answers'} late', () async {
      repository
        ..pages = [
          [3],
          [3],
        ]
        ..filteredPages[2] = [
          [2, 2],
          [2],
        ];
      await start();
      repository.gate = [];
      unawaited(feed().loadMore());
      feed().updateFilters(const DiscoverFilters(bedrooms: 2));
      await pumpEventQueue();
      expect(repository.requests, hasLength(3));

      repository.gate![1].complete();
      await pumpEventQueue();
      repository.failing = fails;
      repository.gate![0].complete();
      await pumpEventQueue();
      expect(state().listings.map((l) => l.id), [0, 1]);
      expect(state().hasMore, isTrue);
      expect(state().hasError, isFalse);
    });
  }

  test('any order of taps ends on the rows of the last filter', () async {
    for (var run = 0; run < 150; run++) {
      final seed = Random().nextInt(1 << 30);
      final random = Random(seed);
      repository
        ..pages = List.generate(
          1 + random.nextInt(4),
          (_) => List.generate(random.nextInt(3), (_) => 1 + random.nextInt(2)),
        )
        ..gate = [];
      container.read(discoverFiltersProvider.notifier).set(null);
      container.invalidate(discoverFeedControllerProvider);
      feed();
      int? bedrooms;
      for (var step = 0; step < 12; step++) {
        switch (random.nextInt(6)) {
          case 0:
            unawaited(feed().refresh());
          case 1:
            unawaited(feed().loadMore());
          case 2:
            bedrooms = [null, 1, 2][random.nextInt(3)];
            feed().updateBedrooms(bedrooms);
          case 3:
            repository.failing = random.nextBool();
          default:
            final open = repository.gate!.where((g) => !g.isCompleted).toList();
            if (open.isNotEmpty) open[random.nextInt(open.length)].complete();
            await pumpEventQueue(times: random.nextInt(4));
        }
      }
      repository
        ..failing = false
        ..gate!.where((g) => !g.isCompleted).forEach((g) => g.complete())
        ..gate = null;
      await pumpEventQueue();
      final reason = 'seed $seed run $run';
      expect(state().isLoading, isFalse, reason: reason);
      expect(state().isRefreshing, isFalse, reason: reason);
      expect(state().isLoadingMore, isFalse, reason: reason);

      if (state().hasError) await feed().refresh();
      while (state().hasMore) {
        await feed().loadMore();
      }
      expect(visible(), [
        for (final (p, page) in repository.pages.indexed)
          for (final (i, count) in page.indexed)
            if (bedrooms == null || count == bedrooms) p * 100 + i,
      ], reason: reason);
    }
  });
}
