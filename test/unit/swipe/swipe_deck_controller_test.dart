import 'dart:async';
import 'dart:math';

import 'package:flatmates_app/core/domain/wire_enums.dart';
import 'package:flatmates_app/core/providers.dart';
import 'package:flatmates_app/features/bootstrap/bootstrap_controller.dart';
import 'package:flatmates_app/features/chats/application/chat_list_controllers.dart';
import 'package:flatmates_app/features/discover/discover_repository.dart';
import 'package:flatmates_app/features/swipe/application/swipe_deck_controller.dart';
import 'package:flatmates_app/features/swipe/swipe_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/recording_api.dart';
import '../../helpers/test_helpers.dart';

/// Serves [pages] of profile ids. An empty page stands for one whose rows the
/// repository filtered out.
class _PagedRepository extends SwipeRepository {
  _PagedRepository(super.ref);

  List<List<int>> pages = [];
  int requests = 0;

  /// When set, requests wait here until the test answers them.
  List<Completer<void>>? gate;

  @override
  Future<({List<SwipeProfile> items, String? nextCursor, bool hasMore})>
  fetchSwipeProfilesPage({
    DiscoverFilters? filters,
    String? cursor,
    int limit = 20,
  }) async {
    requests++;
    if (gate case final waiting?) {
      final answer = Completer<void>();
      waiting.add(answer);
      await answer.future;
    }
    final index = int.parse(cursor ?? '0');
    final more = index + 1 < pages.length;
    return (
      items: [
        for (final id in pages[index])
          SwipeProfile.fromJson({'id': id, 'full_name': 'P$id'}),
      ],
      nextCursor: more ? '${index + 1}' : null,
      hasMore: more,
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
        swipeRepositoryProvider.overrideWith(
          (ref) => repository = _PagedRepository(ref),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(swipeRepositoryProvider);
  });

  SwipeDeckController deck() =>
      container.read(swipeDeckControllerProvider.notifier);
  SwipeDeckState state() => container.read(swipeDeckControllerProvider);
  List<int> ids() => state().profiles.map((p) => p.id).toList();

  test('a like reads again only the lists that are open', () async {
    final api = RecordingApi(
      (request) => switch (request.path) {
        '/flatmates/swipes' => ok({'did_match': true, 'conversation_id': 9}),
        _ => ok({'items': <Object>[], 'next_cursor': null, 'has_more': false}),
      },
      overrides: [
        bootstrapControllerProvider.overrideWith(FakeBootstrapController.new),
      ],
    );
    final swipes = api.container.read(swipeDeckControllerProvider.notifier);
    await pumpEventQueue();
    Future<Set<String>> pathsOfLike(int id) async {
      api.requests.clear();
      await swipes.persistSwipe(
        profile: SwipeProfile.fromJson({'id': id}),
        action: SwipeAction.like,
      );
      await pumpEventQueue();
      expect(
        api.requests.map((r) => r.path).toSet(),
        hasLength(api.requests.length),
      );
      return {for (final r in api.requests) r.path};
    }

    expect(await pathsOfLike(1), {'/flatmates/swipes'});

    api.container.read(outgoingLikesListControllerProvider);
    api.container.read(conversationsListControllerProvider);
    await pumpEventQueue();
    expect(await pathsOfLike(2), {
      '/flatmates/swipes',
      '/flatmates/outgoing-likes',
      '/flatmates/conversations',
    });
  });

  test('empty pages do not end the deck', () async {
    repository.pages = [
      [],
      [],
      [11],
      [],
      [12],
    ];
    deck();
    await pumpEventQueue();
    expect(ids(), [11]);
    await deck().loadMore();
    expect(ids(), [11, 12]);
    expect(state().hasMore, isFalse);
  });

  test('reading past empty pages is bounded', () async {
    repository.pages = List.generate(1000, (_) => []);
    deck();
    await pumpEventQueue();
    expect(state().isLoading, isFalse);
    expect(repository.requests, inInclusiveRange(2, 10));
  });

  test('a refresh during a load waits for a fresh deck', () async {
    repository
      ..pages = [
        [11],
      ]
      ..gate = [];
    deck();
    await pumpEventQueue();
    var refreshed = false;
    unawaited(deck().refresh().then((_) => refreshed = true));
    await pumpEventQueue();
    expect(refreshed, isFalse);

    repository.pages = [
      [12],
    ];
    repository.gate![0].complete();
    await pumpEventQueue();
    expect(refreshed, isFalse);
    repository.gate![1].complete();
    await pumpEventQueue();
    expect(refreshed, isTrue);
    expect(ids(), [12]);
  });

  test(
    'any order of swipes, pages and refreshes keeps the deck right',
    () async {
      for (var run = 0; run < 150; run++) {
        final seed = Random().nextInt(1 << 30);
        final random = Random(seed);
        var next = 1;
        repository
          ..pages = List.generate(
            1 + random.nextInt(4),
            (_) => List.generate(random.nextInt(3), (_) => next++),
          )
          ..gate = [];
        final swiped = <int>{};
        unawaited(deck().refresh());
        for (var step = 0; step < 14; step++) {
          switch (random.nextInt(6)) {
            case 0:
              swiped.clear();
              unawaited(deck().refresh());
            case 1:
              unawaited(deck().loadMore());
            case 2:
              if (state().currentProfile(null) case final top?) {
                swiped.add(top.id);
                deck().advanceAfterSwipe(top);
              }
            default:
              final open = repository.gate!
                  .where((g) => !g.isCompleted)
                  .toList();
              if (open.isNotEmpty) open[random.nextInt(open.length)].complete();
              await pumpEventQueue(times: random.nextInt(4));
          }
        }
        repository
          ..gate!.where((g) => !g.isCompleted).forEach((g) => g.complete())
          ..gate = null;
        await pumpEventQueue();
        while (state().hasMore) {
          await deck().loadMore();
        }
        final deckState = state();
        final reason = 'seed $seed run $run';
        expect(deckState.isLoading, isFalse, reason: reason);
        expect(deckState.isLoadingMore, isFalse, reason: reason);
        expect(
          ids().skip(deckState.currentIndex),
          [
            for (final page in repository.pages) ...page,
          ].where((id) => !swiped.contains(id)),
          reason: reason,
        );
      }
    },
  );
}
