import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flatmates_app/core/providers.dart';
import 'package:flatmates_app/features/discover/domain/property_listing.dart';
import 'package:flatmates_app/features/listings/application/manage_listings_actions_controller.dart';
import 'package:flatmates_app/features/listings/listings_repository.dart';
import 'package:flatmates_app/features/listings/my_listings_controller.dart';

import '../../helpers/test_helpers.dart';

class _FakeListingsRepository implements ListingsRepository {
  _FakeListingsRepository(this._shouldFail);
  final bool _shouldFail;
  bool failList = false;
  List<PropertyListing> rows = const [];
  int togglePauseCalls = 0;
  int? lastListingId;
  bool? lastPaused;

  @override
  Future<void> togglePause(int listingId, {required bool paused}) async {
    togglePauseCalls++;
    lastListingId = listingId;
    lastPaused = paused;
    if (_shouldFail) throw Exception('Network error');
  }

  @override
  Future<({int? id, PropertyListing? listing})> createListing(
    ListingCreateRequest request,
  ) async => (id: 1, listing: null);

  @override
  Future<({int? id, PropertyListing? listing})> updateListing(
    int listingId,
    ListingCreateRequest request,
  ) async => (id: listingId, listing: null);

  @override
  Future<({List<PropertyListing> items, String? nextCursor, bool hasMore})>
  fetchMyListingsPage({String? cursor, int limit = 20}) async {
    if (failList) throw Exception('Network error');
    return (items: rows, nextCursor: null, hasMore: false);
  }

  @override
  Future<List<PropertyListing>> fetchMyListings({int limit = 20}) async =>
      <PropertyListing>[];

  @override
  Future<void> cacheOwnerListing(PropertyListing listing) async {}

  @override
  Future<void> clearOwnerListingsCache() async {}

  @override
  Future<PropertyListing> confirmListing(
    int listingId, {
    PropertyListing? fallback,
  }) async {
    return fallback ??
        PropertyListing(
          id: listingId,
          ownerId: 1,
          propertyType: 'flatmate',
          title: 'Confirmed',
          description: null,
          city: null,
          state: null,
          locality: null,
          subLocality: null,
          latitude: null,
          longitude: null,
          monthlyRent: 0,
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
          isAvailable: false,
        );
  }
}

void main() {
  group('ManageListingsActionsController.togglePause', () {
    test('flips pause state optimistically when currently not paused', () async {
      final fakeRepo = _FakeListingsRepository(false);
      final container = ProviderContainer(
        overrides: [
          appConfigProvider.overrideWithValue(fakeAppConfig()),
          listingsRepositoryProvider.overrideWithValue(fakeRepo),
          manageListingsActionsControllerProvider.overrideWith(
            () => ManageListingsActionsController(),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(
        manageListingsActionsControllerProvider.notifier,
      );

      // Currently not paused → should optimistically set paused = true.
      await notifier.togglePause(5, currentlyPaused: false);

      final state = container.read(manageListingsActionsControllerProvider);
      // After success, optimistic override is cleared.
      expect(state.optimisticPaused.containsKey(5), isFalse);
      expect(state.pausingIds.contains(5), isFalse);
      expect(fakeRepo.togglePauseCalls, 1);
      expect(fakeRepo.lastListingId, 5);
      // currentlyPaused=false → repo.togglePause(paused: false) means "set to live"
      // per the repository's inverted semantics.
      expect(fakeRepo.lastPaused, false);
    });

    test('flips pause state optimistically when currently paused', () async {
      final fakeRepo = _FakeListingsRepository(false);
      final container = ProviderContainer(
        overrides: [
          appConfigProvider.overrideWithValue(fakeAppConfig()),
          listingsRepositoryProvider.overrideWithValue(fakeRepo),
          manageListingsActionsControllerProvider.overrideWith(
            () => ManageListingsActionsController(),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(
        manageListingsActionsControllerProvider.notifier,
      );

      // Currently paused → should optimistically set paused = false (resume).
      await notifier.togglePause(7, currentlyPaused: true);

      final state = container.read(manageListingsActionsControllerProvider);
      expect(state.optimisticPaused.containsKey(7), isFalse);
      expect(fakeRepo.togglePauseCalls, 1);
      expect(fakeRepo.lastListingId, 7);
      expect(fakeRepo.lastPaused, true);
    });

    test('shows the new status until the list is read again', () async {
      final fakeRepo = _FakeListingsRepository(false);
      final live = (await fakeRepo.confirmListing(5)).copyWith(status: 'live');
      fakeRepo.rows = [live];
      final container = ProviderContainer(
        overrides: [
          appConfigProvider.overrideWithValue(fakeAppConfig()),
          listingsRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
      addTearDown(container.dispose);
      container.read(myListingsListControllerProvider);
      await pumpEventQueue();

      fakeRepo.failList = true;
      await container
          .read(manageListingsActionsControllerProvider.notifier)
          .togglePause(5, currentlyPaused: false);

      // What the page shows: the override if there is one, else the row.
      bool shownPaused() {
        final row = container
            .read(myListingsListControllerProvider)
            .value!
            .items
            .single;
        return container
            .read(manageListingsActionsControllerProvider)
            .isPaused(5, fromListing: row.isPaused);
      }

      expect(shownPaused(), isTrue);
      expect(
        container.read(manageListingsActionsControllerProvider).pausingIds,
        isEmpty,
      );

      // Resumed on another device.
      fakeRepo.failList = false;
      await container.read(myListingsListControllerProvider.notifier).refresh();
      expect(shownPaused(), isFalse);
    });

    test('rolls back on failure', () async {
      final fakeRepo = _FakeListingsRepository(true);
      final container = ProviderContainer(
        overrides: [
          appConfigProvider.overrideWithValue(fakeAppConfig()),
          listingsRepositoryProvider.overrideWithValue(fakeRepo),
          manageListingsActionsControllerProvider.overrideWith(
            () => ManageListingsActionsController(),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(
        manageListingsActionsControllerProvider.notifier,
      );

      // The toggle should throw because the repo fails.
      await expectLater(
        notifier.togglePause(10, currentlyPaused: false),
        throwsA(isA<Exception>()),
      );

      final state = container.read(manageListingsActionsControllerProvider);
      // Optimistic override should be rolled back (removed).
      expect(state.optimisticPaused.containsKey(10), isFalse);
      // pausingIds should also be cleared in finally.
      expect(state.pausingIds.contains(10), isFalse);
      expect(fakeRepo.togglePauseCalls, 1);
    });
  });
}
