import 'dart:async';
import 'dart:math';

import 'package:flatmates_app/app/account_scope.dart';
import 'package:flatmates_app/core/providers.dart';
import 'package:flatmates_app/features/bootstrap/bootstrap_controller.dart';
import 'package:flatmates_app/features/chats/application/chat_list_controllers.dart';
import 'package:flatmates_app/features/discover/application/discover_feed_controller.dart';
import 'package:flatmates_app/features/discover/application/listing_likes.dart';
import 'package:flatmates_app/features/discover/application/map_listings_controller.dart';
import 'package:flatmates_app/features/discover/discover_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/recording_api.dart';
import '../../helpers/test_helpers.dart';

typedef _Request = ({int id, bool liked, Completer<void> answer});

/// A server that holds the likes. A like waits until the test answers it.
class _Server extends DiscoverRepository {
  _Server(super.ref);

  final liked = <int, bool>{1: false, 2: false};
  final requests = <_Request>[];
  Completer<void>? listingGate;
  Completer<void>? listGate;
  String? nextCursor;

  PropertyListing _listing(int id) {
    final isLiked = liked[id] ?? false;
    return fakeListing(id).copyWith(liked: isLiked, likeCount: isLiked ? 1 : 0);
  }

  @override
  Future<({List<PropertyListing> items, int rawCount, String? nextCursor})>
  fetchListingsPage({
    String? cursor,
    int limit = 20,
    FlatmatesProfileModel? currentUser,
    DiscoverFilters? filters,
  }) async {
    final items = [for (final id in liked.keys) _listing(id)];
    final answer = (
      items: items,
      rawCount: items.length,
      nextCursor: cursor == null ? nextCursor : null,
    );
    await listGate?.future;
    return answer;
  }

  @override
  Future<PropertyListing> fetchListing(int propertyId) async {
    final answer = _listing(propertyId);
    await listingGate?.future;
    return answer;
  }

  @override
  Future<int?> setLiked(int propertyId, bool liked) async {
    final request = (id: propertyId, liked: liked, answer: Completer<void>());
    requests.add(request);
    await request.answer.future;
    this.liked[propertyId] = liked;
    return 42;
  }
}

PropertyListing fakeListing(int id) => PropertyListing(
  id: id,
  ownerId: 100 + id,
  propertyType: 'flatmate',
  title: 'Listing $id',
  description: null,
  city: 'Bangalore',
  state: null,
  locality: null,
  subLocality: null,
  latitude: null,
  longitude: null,
  monthlyRent: 20000,
  mainImageUrl: null,
  imageUrls: const [],
  areaSqft: null,
  bedrooms: null,
  bathrooms: null,
  features: const [],
  tags: const [],
  ownerName: null,
  availableFrom: null,
  genderPreference: null,
  sharingType: null,
  interestCount: 0,
  viewCount: 0,
  likeCount: 0,
  isAvailable: true,
);

void main() {
  late RecordingApi api;
  late ProviderContainer container;
  late _Server server;

  void start() {
    api = RecordingApi(
      (_) => ok({'items': <dynamic>[], 'next_cursor': null, 'has_more': false}),
      overrides: [
        bootstrapControllerProvider.overrideWith(FakeBootstrapController.new),
        discoverRepositoryProvider.overrideWith((ref) => server = _Server(ref)),
        appPreferencesProvider.overrideWith(
          (ref) => throw UnimplementedError(),
        ),
      ],
    );
    container = api.container;
    container.read(discoverRepositoryProvider);
  }

  bool? inFeed(int id) => container
      .read(discoverFeedControllerProvider)
      .listings
      .firstWhere((l) => l.id == id)
      .liked;
  bool? onMap(int id) => container
      .read(mapListingsProvider)
      .listings
      .firstWhere((l) => l.id == id)
      .liked;
  PropertyListing? details(int id) =>
      container.read(propertyListingProvider(id)).valueOrNull;

  Future<void> openAll() async {
    container
      ..read(discoverFeedControllerProvider)
      ..read(mapListingsProvider)
      ..read(propertyListingProvider(1))
      ..read(propertyListingProvider(2));
    await pumpEventQueue();
  }

  test('a like shows on the feed, the map and the details at once', () async {
    start();
    await openAll();

    final tap = container.read(listingLikesProvider).toggle(details(1)!);
    expect([inFeed(1), onMap(1), details(1)!.liked], [true, true, true]);
    expect(details(1)!.likeCount, 1);
    server.requests.single.answer.complete();

    expect((await tap)?.conversationId, 42);
    expect([inFeed(1), onMap(1), details(1)!.liked], [true, true, true]);
    expect(inFeed(2), isFalse);
  });

  test('a like from one surface does not load the others', () async {
    start();
    final tap = container.read(listingLikesProvider).toggle(fakeListing(1));
    server.requests.single.answer.complete();
    await tap;

    expect(container.exists(mapListingsProvider), isFalse);
    expect(container.exists(discoverFeedControllerProvider), isFalse);
    expect(container.exists(outgoingLikesListControllerProvider), isFalse);
    expect(api.requests, isEmpty);
  });

  test('a second tap is dropped while the first is in flight', () async {
    start();
    await openAll();
    final likes = container.read(listingLikesProvider);
    final first = likes.toggle(details(1)!);
    expect(await likes.toggle(details(1)!), isNull);

    expect(details(1)!.liked, isTrue);
    expect(details(1)!.likeCount, 1);
    server.requests.single.answer.complete();
    await first;
  });

  test('contact waits for the running like, then asks again', () async {
    start();
    await openAll();
    final likes = container.read(listingLikesProvider);
    final seen = details(1)!;
    final tap = likes.toggle(seen);
    final contact = likes.ensureLiked(seen);
    server.requests.single.answer.complete();
    await tap;
    await pumpEventQueue();
    server.requests.last.answer.completeError(StateError('offline'));
    await expectLater(contact, throwsStateError);

    expect(server.requests.map((r) => r.liked), [true, true]);
    expect(details(1)!.liked, isTrue, reason: 'the first like is stored');
    expect(details(1)!.likeCount, 1);
  });

  test('a failed like keeps the feed that loaded meanwhile', () async {
    start();
    await openAll();
    final failed = expectLater(
      container.read(listingLikesProvider).toggle(details(1)!),
      throwsStateError,
    );
    server.liked[3] = false;
    await container.read(discoverFeedControllerProvider.notifier).refresh();
    server.requests.single.answer.completeError(StateError('offline'));
    await failed;

    final feed = container.read(discoverFeedControllerProvider).listings;
    expect(feed.map((l) => l.id), [1, 2, 3]);
    expect(inFeed(1), isFalse);
  });

  test('a like made while the lists load wins over their answer', () async {
    for (final action in ['reload', 'load more']) {
      start();
      server.nextCursor = 'page 2';
      await openAll();
      final feed = container.read(discoverFeedControllerProvider.notifier);
      server.listGate = Completer<void>();
      unawaited(action == 'reload' ? feed.refresh() : feed.loadMore());
      unawaited(container.read(mapListingsProvider.notifier).load());
      final tap = container.read(listingLikesProvider).toggle(details(1)!);
      server.requests.single.answer.complete();
      await tap;
      server.listGate!.complete();
      await pumpEventQueue();

      final rows = [
        ...container.read(discoverFeedControllerProvider).listings,
        ...container.read(mapListingsProvider).listings,
      ].where((l) => l.id == 1);
      expect(rows.map((l) => l.liked), everyElement(isTrue), reason: action);
      expect(inFeed(2), isFalse);
    }
  });

  test('an answer after sign-out stays out of the next account', () async {
    start();
    container.read(outgoingLikesListControllerProvider);
    await openAll();
    final tap = container.read(listingLikesProvider).toggle(details(1)!);
    resetAccountScopedProviders(container);
    container.read(outgoingLikesListControllerProvider);
    await pumpEventQueue();
    server.requests.single.answer.complete();
    await tap;
    await pumpEventQueue();

    expect(
      container.read(outgoingLikesListControllerProvider).valueOrNull?.items,
      isEmpty,
    );
  });

  // Any order of taps, reloads and answers, on two listings.
  test('random orders end with every heart as the server has it', () async {
    final seed = Random().nextInt(1 << 32);
    final random = Random(seed);
    for (var run = 0; run < 100; run++) {
      start();
      await openAll();
      final likes = container.read(listingLikesProvider);
      final open = <_Request>[];
      var seen = 0;

      Future<void> answerOne() async {
        while (seen < server.requests.length) {
          open.add(server.requests[seen++]);
        }
        if (open.isEmpty) return;
        final request = open.removeAt(random.nextInt(open.length));
        random.nextInt(3) == 0
            ? request.answer.completeError(StateError('offline'))
            : request.answer.complete();
        await pumpEventQueue();
      }

      for (var step = 0; step < 15; step++) {
        final id = 1 + random.nextInt(2);
        switch (random.nextInt(6)) {
          case 0 || 1:
            unawaited(
              likes
                  .toggle(details(id)!)
                  .then<void>((_) {}, onError: (Object _) {}),
            );
          case 2 || 3:
            await answerOne();
          case 4:
            // An answer read before the likes that follow lands later.
            if (server.listingGate == null) {
              server.listingGate = Completer<void>();
              unawaited(
                container
                    .read(propertyListingProvider(id).notifier)
                    .refetchFromNetwork(),
              );
            } else {
              server.listingGate!.complete();
              server.listingGate = null;
              await pumpEventQueue();
            }
          case 5:
            if (server.listGate == null) {
              server.listGate = Completer<void>();
              unawaited(
                container
                    .read(discoverFeedControllerProvider.notifier)
                    .refresh(),
              );
              unawaited(container.read(mapListingsProvider.notifier).load());
            } else {
              server.listGate!.complete();
              server.listGate = null;
              await pumpEventQueue();
            }
        }
      }
      server.listingGate?.complete();
      server.listingGate = null;
      server.listGate?.complete();
      server.listGate = null;
      await pumpEventQueue();
      while (open.isNotEmpty || seen < server.requests.length) {
        await answerOne();
      }

      for (final id in [1, 2]) {
        final truth = server.liked[id]!;
        final reason = 'seed $seed run $run listing $id';
        expect(inFeed(id), truth, reason: reason);
        expect(onMap(id), truth, reason: reason);
        expect(details(id)!.liked, truth, reason: reason);
        expect(details(id)!.likeCount, truth ? 1 : 0, reason: reason);
      }
    }
  });
}
