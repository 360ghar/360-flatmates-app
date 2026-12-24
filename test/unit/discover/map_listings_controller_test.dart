import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates_app/features/bootstrap/bootstrap_controller.dart';
import 'package:flatmates_app/features/discover/application/listing_likes.dart';
import 'package:flatmates_app/features/discover/application/map_listings_controller.dart';
import 'package:flatmates_app/features/discover/discover_repository.dart';

import '../../helpers/test_helpers.dart';

PropertyListing _listing({bool? liked}) => PropertyListing(
  id: 1,
  ownerId: 2,
  propertyType: 'flatmate',
  title: 'Listing',
  description: 'A flat',
  city: 'Bangalore',
  state: 'Karnataka',
  locality: 'Koramangala',
  subLocality: '5th Block',
  latitude: 12.9352,
  longitude: 77.6245,
  monthlyRent: 24000,
  mainImageUrl: 'https://example.com/photo.jpg',
  imageUrls: const ['https://example.com/photo.jpg'],
  areaSqft: 1200,
  bedrooms: 2,
  bathrooms: 2,
  features: const ['wifi'],
  tags: const [],
  ownerName: 'Owner',
  availableFrom: null,
  genderPreference: 'any',
  sharingType: 'private_room',
  interestCount: 0,
  viewCount: 0,
  likeCount: 0,
  isAvailable: true,
  liked: liked,
);

/// Repository whose like POST blocks until [likeGate] completes and then
/// always fails, so the optimistic flip and the rollback are both observable.
class _GatedFailingLikeRepository extends DiscoverRepository {
  _GatedFailingLikeRepository(super.ref);

  final Completer<void> likeGate = Completer<void>();
  int setLikedCalls = 0;

  @override
  Future<({List<PropertyListing> items, int rawCount, String? nextCursor})>
  fetchListingsPage({
    String? cursor,
    int limit = 20,
    FlatmatesProfileModel? currentUser,
    DiscoverFilters? filters,
  }) async => (items: [_listing()], rawCount: 1, nextCursor: null);

  @override
  Future<int?> setLiked(int propertyId, bool liked) async {
    setLikedCalls++;
    await likeGate.future;
    throw StateError('like POST failed');
  }
}

void main() {
  test('a failed like toggle restores liked: null (unknown)', () async {
    late _GatedFailingLikeRepository repository;
    final container = ProviderContainer(
      overrides: [
        bootstrapControllerProvider.overrideWith(
          () => FakeBootstrapController(),
        ),
        discoverRepositoryProvider.overrideWith((ref) {
          repository = _GatedFailingLikeRepository(ref);
          return repository;
        }),
      ],
    );
    addTearDown(container.dispose);

    // Let the controller's initial load land.
    container.read(mapListingsProvider);
    await Future<void>.delayed(Duration.zero);

    final listing = container.read(mapListingsProvider).listings.single;
    expect(listing.liked, isNull);

    final toggle = container.read(listingLikesProvider).toggle(listing);
    final expectation = expectLater(toggle, throwsA(isA<StateError>()));
    await Future<void>.delayed(Duration.zero);

    // Optimistic flip is visible while the request is in flight.
    expect(container.read(mapListingsProvider).listings.single.liked, isTrue);

    repository.likeGate.complete();
    await expectation;

    // Rollback must restore `null`, not leave the optimistic `true` behind.
    expect(container.read(mapListingsProvider).listings.single.liked, isNull);
    expect(repository.setLikedCalls, 1);
  });

  test('the map follows next_cursor until the area has no more rows', () async {
    final requested = <String?>[];
    final container = ProviderContainer(
      overrides: [
        bootstrapControllerProvider.overrideWith(
          () => FakeBootstrapController(),
        ),
        discoverRepositoryProvider.overrideWith(
          (ref) => _PagedRepository(ref, requested),
        ),
      ],
    );
    addTearDown(container.dispose);

    container.read(mapListingsProvider);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    // Page 1 (no cursor), then each cursor the server returned, in order.
    expect(requested, [null, 'c1', 'c2']);
    expect(container.read(mapListingsProvider).listings.map((l) => l.id), [
      1,
      2,
      3,
    ]);
  });

  test('the map applies the shared filter selection unchanged', () async {
    final container = ProviderContainer(
      overrides: [
        bootstrapControllerProvider.overrideWith(
          () => FakeBootstrapController(),
        ),
        discoverRepositoryProvider.overrideWith(
          (ref) => _PagedRepository(ref, []),
        ),
      ],
    );
    addTearDown(container.dispose);
    const shared = DiscoverFilters(
      furnishing: ['furnished'],
      kitchenType: ['modular'],
      ventilationType: ['good'],
      amenities: ['gym'],
      windowsMin: 2,
      hasLift: true,
      drinking: 'never',
      ageMin: 21,
      ageMax: 35,
      latitude: 12.9,
      longitude: 77.6,
    );
    container.read(discoverFiltersProvider.notifier).set(shared);

    expect(container.read(mapListingsProvider).filters, same(shared));
  });

  test('a filter change during a load discards the older response', () async {
    late _GatedFilterRepository repository;
    final container = ProviderContainer(
      overrides: [
        bootstrapControllerProvider.overrideWith(
          () => FakeBootstrapController(),
        ),
        discoverRepositoryProvider.overrideWith(
          (ref) => repository = _GatedFilterRepository(ref),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(mapListingsProvider, (_, _) {});
    await pumpEventQueue();
    expect(repository.requests, hasLength(1));

    container
        .read(discoverFiltersProvider.notifier)
        .set(const DiscoverFilters(pets: 'yes'));
    await pumpEventQueue();
    repository.requests[0].response.complete([_listing()]);
    await pumpEventQueue();

    expect(repository.requests, hasLength(2));
    expect(repository.requests[1].filters?.pets, 'yes');
    repository.requests[1].response.complete([_listing().copyWith(id: 2)]);
    await pumpEventQueue();
    expect(container.read(mapListingsProvider).listings.map((l) => l.id), [2]);
  });
}

/// Keeps every page request open until the test answers it.
class _GatedFilterRepository extends DiscoverRepository {
  _GatedFilterRepository(super.ref);

  final requests =
      <
        ({DiscoverFilters? filters, Completer<List<PropertyListing>> response})
      >[];

  @override
  Future<({List<PropertyListing> items, int rawCount, String? nextCursor})>
  fetchListingsPage({
    String? cursor,
    int limit = 20,
    FlatmatesProfileModel? currentUser,
    DiscoverFilters? filters,
  }) async {
    final response = Completer<List<PropertyListing>>();
    requests.add((filters: filters, response: response));
    final items = await response.future;
    return (items: items, rawCount: items.length, nextCursor: null);
  }
}

/// Serves three pages of one listing each: `c1` and `c2` are the cursors.
class _PagedRepository extends DiscoverRepository {
  _PagedRepository(super.ref, this.requested);

  final List<String?> requested;

  @override
  Future<({List<PropertyListing> items, int rawCount, String? nextCursor})>
  fetchListingsPage({
    String? cursor,
    int limit = 20,
    FlatmatesProfileModel? currentUser,
    DiscoverFilters? filters,
  }) async {
    requested.add(cursor);
    final index = switch (cursor) {
      null => 1,
      'c1' => 2,
      _ => 3,
    };
    return (
      items: [_listing().copyWith(id: index)],
      rawCount: 1,
      nextCursor: switch (index) {
        1 => 'c1',
        2 => 'c2',
        _ => null,
      },
    );
  }
}
