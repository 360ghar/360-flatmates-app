import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/location/location_data.dart';
import '../../bootstrap/bootstrap_controller.dart';
import '../discover_repository.dart';
import '../domain/listing_lifestyle.dart';
import 'move_in_filter.dart';

class DiscoverFeedState {
  const DiscoverFeedState({
    this.listings = const [],
    this.nextCursor,
    this.isLoading = false,
    this.isRefreshing = false,
    this.isLoadingMore = false,
    this.hasMore = true,
    this.error,
    this.filters = const DiscoverFilters(),
    this.isBroadened = false,
  });

  final List<PropertyListing> listings;
  final String? nextCursor;
  final bool isLoading;
  final bool isRefreshing;
  final bool isLoadingMore;
  final bool hasMore;
  final Object? error;
  final DiscoverFilters filters;

  /// True when the current page was fetched with a broader radius (or no geo
  /// filter) than the user's selected location because the user's radius
  /// returned zero listings. The UI shows a "showing listings beyond your
  /// area" hint when this is true.
  final bool isBroadened;

  bool get hasError => error != null;
  bool get isEmpty => listings.isEmpty && !isLoading;

  DiscoverFeedState copyWith({
    List<PropertyListing>? listings,
    String? nextCursor,
    bool setNextCursorNull = false,
    bool? isLoading,
    bool? isRefreshing,
    bool? isLoadingMore,
    bool? hasMore,
    Object? error,
    bool clearError = false,
    DiscoverFilters? filters,
    bool? isBroadened,
  }) {
    return DiscoverFeedState(
      listings: listings ?? this.listings,
      nextCursor: setNextCursorNull ? null : (nextCursor ?? this.nextCursor),
      isLoading: isLoading ?? this.isLoading,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      hasMore: hasMore ?? this.hasMore,
      error: clearError ? null : (error ?? this.error),
      filters: filters ?? this.filters,
      isBroadened: isBroadened ?? this.isBroadened,
    );
  }
}

typedef _FeedPage = ({
  List<PropertyListing> items,
  String? nextCursor,
  DiscoverFilters filters,
});

class DiscoverFeedController extends Notifier<DiscoverFeedState> {
  static const double defaultLocationRadiusKm = 10.0;

  /// When an initial geo-filtered load returns zero listings, the controller
  /// retries with progressively broader radii from this ladder before finally
  /// falling back to no geo filter. This keeps the feed useful for users who
  /// are not physically near any available listing.
  static const List<double> _broadenRadiusLadder = [50.0, 100.0];

  /// How many pages one load may read to get past rows that the filters in
  /// the app hide.
  static const int _maxPagesPerLoad = 5;

  // Bumped by every filter change, load and refresh. A request that
  // observes a different version after its `await` is stale and
  // discards its result.
  int _version = 0;

  /// The first-page load that is running, if any.
  Future<void>? _firstPageLoad;

  /// The likes made since the running request started. They are newer than its
  /// answer.
  final _likesSinceRequest = <int, bool?>{};

  /// Filters actually used for the last successful first-page fetch when
  /// radius was broadened (or geo dropped). Pagination must reuse these so
  /// the cursor stays coherent with the page that produced it.
  DiscoverFilters? _activeFetchFilters;

  @override
  DiscoverFeedState build() {
    final initialFilters =
        ref.read(discoverFiltersProvider) ?? const DiscoverFilters();
    Future.microtask(() {
      if (state.isLoading) load();
    });
    return DiscoverFeedState(isLoading: true, filters: initialFilters);
  }

  /// Loads the first page for the current filters.
  Future<void> load() {
    state = state.copyWith(
      isLoading: true,
      isLoadingMore: false,
      clearError: true,
    );
    return _restart();
  }

  /// Loads the first page again while the rows stay on screen.
  Future<void> refresh() {
    state = state.copyWith(
      isRefreshing: true,
      isLoadingMore: false,
      clearError: true,
    );
    return _restart();
  }

  /// Makes every running request stale. A first-page load that is running
  /// starts over by itself, so callers wait for that one.
  Future<void> _restart() {
    _version++;
    return _firstPageLoad ??= _loadFirstPage();
  }

  Future<void> _loadFirstPage() async {
    var version = _version;
    do {
      version = _version;
      try {
        final page = await _fetchFirstPage(version);
        if (version != _version) continue;
        _activeFetchFilters = page.filters;
        state = state.copyWith(
          listings: withLikes(page.items, _likesSinceRequest),
          nextCursor: page.nextCursor,
          setNextCursorNull: page.nextCursor == null,
          isLoading: false,
          isRefreshing: false,
          hasMore: page.nextCursor != null,
          isBroadened: !identical(page.filters, state.filters),
        );
      } catch (e) {
        debugPrint('DiscoverFeedController._loadFirstPage failed: $e');
        if (version != _version) continue;
        state = state.copyWith(isLoading: false, isRefreshing: false, error: e);
      }
    } while (version != _version);
    _firstPageLoad = null;
  }

  /// Reads the first page. When a search around a place finds nothing, tries
  /// broader radii and then no place at all. [filters] of the result are the
  /// ones that found the rows; the next pages must use them too.
  Future<_FeedPage> _fetchFirstPage(int version) async {
    final selected = state.filters;
    final result = await _fetchVisible(selected, null, version);
    if (!selected.hasGeoLocation) return result;

    final broader = [
      for (final radius in _broadenRadiusLadder)
        selected.copyWith(radiusKm: radius),
      selected.copyWith(
        clearLatitude: true,
        clearLongitude: true,
        clearRadiusKm: true,
      ),
    ];
    var page = result;
    for (final filters in broader) {
      if (page.items.isNotEmpty || version != _version) return page;
      page = await _fetchVisible(filters, null, version);
    }
    return page.items.isEmpty ? result : page;
  }

  /// Reads pages from [cursor] until one row passes the filters that the app
  /// applies itself, the feed ends, or [_maxPagesPerLoad] is reached. Without
  /// this, a page of hidden rows looks like the end of the feed.
  Future<_FeedPage> _fetchVisible(
    DiscoverFilters filters,
    String? cursor,
    int version,
  ) async {
    final profile = ref.read(bootstrapControllerProvider).valueOrNull?.profile;
    final items = <PropertyListing>[];
    _likesSinceRequest.clear();
    for (var pages = 1; ; pages++) {
      final page = await ref
          .read(discoverRepositoryProvider)
          .fetchListingsPage(
            currentUser: profile,
            filters: filters,
            cursor: cursor,
          );
      items.addAll(page.items);
      cursor = page.nextCursor;
      final visible = applyDiscoverListingFilters(
        items: page.items,
        filters: filters,
        currentUserId: profile?.id,
        profile: profile,
      );
      if (visible.isNotEmpty ||
          cursor == null ||
          pages == _maxPagesPerLoad ||
          version != _version) {
        return (items: items, nextCursor: cursor, filters: filters);
      }
    }
  }

  Future<void> loadMore() async {
    final cursor = state.nextCursor;
    if (state.isLoadingMore || cursor == null || _firstPageLoad != null) return;
    state = state.copyWith(isLoadingMore: true, clearError: true);
    final version = _version;
    try {
      final page = await _fetchVisible(
        _activeFetchFilters ?? state.filters,
        cursor,
        version,
      );
      if (version != _version) return;
      state = state.copyWith(
        listings: [
          ...state.listings,
          ...withLikes(page.items, _likesSinceRequest),
        ],
        nextCursor: page.nextCursor,
        setNextCursorNull: page.nextCursor == null,
        isLoadingMore: false,
        hasMore: page.nextCursor != null,
      );
    } catch (e) {
      debugPrint('DiscoverFeedController.loadMore failed: $e');
      if (version != _version) return;
      state = state.copyWith(isLoadingMore: false, error: e);
    }
  }

  /// Shows [liked] on the row of listing [id] without a network call (null:
  /// not known). The request is made by `ListingLikes`.
  void applyLikedLocally(int id, bool? liked) {
    _likesSinceRequest[id] = liked;
    state = state.copyWith(listings: withLikes(state.listings, {id: liked}));
  }

  void updateFilters(DiscoverFilters filters) {
    _setFilters(_mergePersistentLocation(filters));
    load();
  }

  /// Filters by [location]: by distance when it has coordinates, by name when
  /// it has none (a catalog city without them arrives as 0,0).
  void applyLocation(LocationData location, {required double radiusKm}) {
    if (location.hasCoordinates) {
      updateLocationFilter(
        latitude: location.latitude,
        longitude: location.longitude,
        radiusKm: radiusKm,
      );
    } else {
      updateTextLocationFilter(location: location.name);
    }
  }

  void updateLocationFilter({
    required double latitude,
    required double longitude,
    required double radiusKm,
  }) {
    if (!latitude.isFinite || !longitude.isFinite) return;

    final normalizedRadiusKm = radiusKm.isFinite && radiusKm > 0
        ? radiusKm
        : defaultLocationRadiusKm;

    _setFilters(
      state.filters.copyWith(
        latitude: latitude,
        longitude: longitude,
        radiusKm: normalizedRadiusKm,
        clearLocation: true,
      ),
      restartListings: true,
    );
    load();
  }

  void updateTextLocationFilter({required String location}) {
    final normalizedLocation = location.trim();
    if (normalizedLocation.isEmpty) return;

    _setFilters(
      state.filters.copyWith(
        location: normalizedLocation,
        clearLatitude: true,
        clearLongitude: true,
        clearRadiusKm: true,
      ),
      restartListings: true,
    );
    load();
  }

  void updateSearchQuery(String? query) {
    _setFilters(
      state.filters.copyWith(query: query, clearQuery: query == null),
    );
    load();
  }

  void updateBedrooms(int? bedrooms) {
    _setFilters(
      state.filters.copyWith(
        bedrooms: bedrooms,
        clearBedrooms: bedrooms == null,
      ),
    );
    load();
  }

  void updateFeature(String? featureKey) {
    if (featureKey == null) {
      _setFilters(state.filters.copyWith(features: []));
    } else {
      _setFilters(state.filters.copyWith(features: [featureKey]));
    }
    load();
  }

  void updateVibe(String? vibe) {
    _setFilters(state.filters.copyWith(vibe: vibe, clearVibe: vibe == null));
    load();
  }

  void updateMoveInTimeline(String? moveInTimeline) {
    _setFilters(
      state.filters.copyWith(
        moveInTimeline: moveInTimeline,
        clearMoveInTimeline: moveInTimeline == null,
      ),
    );
    load();
  }

  void clearFilters() {
    _setFilters(_locationOnlyFilters(state.filters));
    load();
  }

  DiscoverFilters _mergePersistentLocation(DiscoverFilters filters) {
    if (filters.hasGeoLocation || _hasTextLocation(filters)) return filters;
    return _locationOnlyFilters(state.filters).copyWith(
      query: filters.query,
      priceMin: filters.priceMin,
      priceMax: filters.priceMax,
      sharingType: filters.sharingType,
      genderPreference: filters.genderPreference,
      features: filters.features,
      furnishing: filters.furnishing,
      kitchenType: filters.kitchenType,
      ventilationType: filters.ventilationType,
      amenities: filters.amenities,
      windowsMin: filters.windowsMin,
      hasLift: filters.hasLift,
      bedrooms: filters.bedrooms,
      pets: filters.pets,
      smoking: filters.smoking,
      drinking: filters.drinking,
      vibe: filters.vibe,
      moveInTimeline: filters.moveInTimeline,
      ageMin: filters.ageMin,
      ageMax: filters.ageMax,
    );
  }

  DiscoverFilters _locationOnlyFilters(DiscoverFilters filters) {
    if (filters.hasGeoLocation) {
      return DiscoverFilters(
        latitude: filters.latitude,
        longitude: filters.longitude,
        radiusKm: filters.radiusKm,
      );
    }
    if (_hasTextLocation(filters)) {
      return DiscoverFilters(location: filters.location);
    }
    return const DiscoverFilters();
  }

  bool _hasTextLocation(DiscoverFilters filters) {
    return filters.location?.trim().isNotEmpty ?? false;
  }

  void _setFilters(DiscoverFilters filters, {bool restartListings = false}) {
    _version++;
    state = state.copyWith(
      listings: restartListings ? const [] : null,
      setNextCursorNull: restartListings,
      isLoading: restartListings ? true : null,
      isRefreshing: restartListings ? false : null,
      isLoadingMore: restartListings ? false : null,
      hasMore: restartListings ? true : null,
      clearError: restartListings,
      filters: filters,
      isBroadened: false,
    );
    ref
        .read(discoverFiltersProvider.notifier)
        .set(filters.isEmpty ? null : filters);
  }
}

final discoverFeedControllerProvider =
    NotifierProvider<DiscoverFeedController, DiscoverFeedState>(
      DiscoverFeedController.new,
    );

final filteredListingsProvider = Provider<List<PropertyListing>>((ref) {
  final feedState = ref.watch(
    discoverFeedControllerProvider.select((s) => (s.listings, s.filters)),
  );
  final items = feedState.$1;
  final filters = feedState.$2;
  final profile = ref.watch(
    bootstrapControllerProvider.select((s) => s.valueOrNull?.profile),
  );
  return applyDiscoverListingFilters(
    items: items,
    filters: filters,
    currentUserId: profile?.id,
    profile: profile,
  );
});

/// [listings] with the hearts of [likes] (listing id to liked; null: not
/// known).
List<PropertyListing> withLikes(
  List<PropertyListing> listings,
  Map<int, bool?> likes,
) => [
  for (final l in listings)
    likes.containsKey(l.id)
        ? l.copyWith(liked: likes[l.id], clearLiked: likes[l.id] == null)
        : l,
];

List<PropertyListing> applyDiscoverListingFilters({
  required List<PropertyListing> items,
  required DiscoverFilters filters,
  required int? currentUserId,
  dynamic profile,
}) {
  final query = filters.query?.trim().toLowerCase() ?? '';

  if (filters.isEmpty && query.isEmpty) {
    return items.where((item) => item.ownerId != currentUserId).toList();
  }

  return items.where((item) {
    if (item.ownerId == currentUserId) return false;

    final matchesBedrooms =
        filters.bedrooms == null || item.bedrooms == filters.bedrooms;

    final prefs = item.preferences ?? const <String, dynamic>{};
    final smokingValue = _smokingValue(prefs);
    final drinkingValue = _drinkingValue(prefs);
    final hasPets = listingHasPets(prefs);

    final matchesPets = switch (filters.pets) {
      null || 'no_preference' => true,
      'yes' => hasPets,
      'no' => !hasPets,
      _ => true,
    };

    final matchesSmoking = switch (filters.smoking) {
      null || 'no_preference' => true,
      'never' => smokingValue != 'occasionally' && smokingValue != 'regularly',
      'occasionally' => smokingValue != 'regularly',
      'regularly' => true,
      _ => true,
    };

    final matchesDrinking = switch (filters.drinking) {
      null || 'no_preference' => true,
      'never' =>
        drinkingValue != 'occasionally' && drinkingValue != 'regularly',
      'occasionally' => drinkingValue != 'regularly',
      'regularly' => true,
      _ => true,
    };

    final matchesFeature =
        filters.features.isEmpty ||
        filters.features.every((fKey) => item.features.contains(fKey));

    final matchesFurnishing = _matchesFurnishing(item, filters.furnishing);
    final matchesKitchen =
        filters.kitchenType.isEmpty ||
        (item.kitchenType != null &&
            filters.kitchenType.contains(item.kitchenType));
    final matchesVentilation =
        filters.ventilationType.isEmpty ||
        (item.ventilationType != null &&
            filters.ventilationType.contains(item.ventilationType));
    final matchesAmenities =
        filters.amenities.isEmpty ||
        filters.amenities.every((a) => item.features.contains(a));
    final matchesWindows =
        filters.windowsMin == null ||
        (item.windowsCount ?? 0) >= filters.windowsMin!;
    final matchesLift = switch (filters.hasLift) {
      null => true,
      true =>
        item.hasLift ??
            item.features.any(
              (f) =>
                  f.toLowerCase().contains('lift') ||
                  f.toLowerCase().contains('elevator'),
            ),
      false =>
        item.hasLift == false ||
            (item.hasLift == null &&
                !item.features.any(
                  (f) =>
                      f.toLowerCase().contains('lift') ||
                      f.toLowerCase().contains('elevator'),
                )),
    };

    final searchable = [
      item.title,
      item.locality,
      item.subLocality,
      item.city,
      item.description,
      item.ownerName,
      ...item.tags,
      ...item.features,
    ].whereType<String>().join(' ').toLowerCase();

    final matchesQuery = query.isEmpty || searchable.contains(query);

    final matchesVibe = _matchesVibe(filters.vibe, item, profile);
    final matchesMoveIn = listingMatchesMoveInFilter(
      item.availableFrom,
      filters.moveInTimeline,
    );

    return matchesBedrooms &&
        matchesPets &&
        matchesSmoking &&
        matchesDrinking &&
        matchesFeature &&
        matchesFurnishing &&
        matchesKitchen &&
        matchesVentilation &&
        matchesAmenities &&
        matchesWindows &&
        matchesLift &&
        matchesQuery &&
        matchesVibe &&
        matchesMoveIn;
  }).toList();
}

/// True when [item] satisfies the explicit furnishing-level filter.
/// Matches the top-level [PropertyListing.furnishingLevel] when present and
/// falls back to feature tags for older rows.
bool _matchesFurnishing(PropertyListing item, List<String> furnishing) {
  if (furnishing.isEmpty) return true;
  if (item.furnishingLevel != null &&
      furnishing.contains(item.furnishingLevel)) {
    return true;
  }
  return furnishing.any((f) => item.features.contains(f));
}

/// Listing-side smoking value with legacy [smoking_drinking] fallback.
String? _smokingValue(Map<String, dynamic> prefs) {
  final direct = prefs['smoking'];
  if (direct is String && direct.trim().isNotEmpty) return direct.trim();
  return switch (prefs['smoking_drinking']) {
    'smoke_outside' || 'both_fine' => 'regularly',
    _ => null,
  };
}

/// Listing-side drinking value with legacy [smoking_drinking] fallback.
String? _drinkingValue(Map<String, dynamic> prefs) {
  final direct = prefs['drinking'];
  if (direct is String && direct.trim().isNotEmpty) return direct.trim();
  return switch (prefs['smoking_drinking']) {
    'drink_occasionally' => 'occasionally',
    // 'both_fine' resolves to occasional drinking, matching the web
    // onboarding-store migration (smoking 'regularly' + drinking
    // 'occasionally') so both surfaces agree on the legacy value.
    'both_fine' => 'occasionally',
    _ => null,
  };
}

bool _matchesVibe(String? vibe, PropertyListing listing, dynamic profile) {
  if (vibe == null) return true;

  final prefs = listing.preferences ?? const {};
  final smoking = _smokingValue(prefs) ?? '';
  final guests = prefs['guests_policy'] as String? ?? '';
  final parties = prefs['parties_at_home'] as String? ?? '';
  final workStyle = prefs['work_style'] as String? ?? '';
  final pets = prefs['pets'] as String? ?? '';

  switch (vibe) {
    case 'quiet':
      return (smoking.isEmpty || smoking == 'never') &&
          (parties == 'never' || parties.isEmpty) &&
          (guests == 'no_overnight_guests' ||
              guests == 'occasional_ok' ||
              guests.isEmpty);
    case 'social':
      return (parties == 'occasional_weekends' ||
              parties == 'party_friendly') ||
          guests == 'open_house';
    case 'professional':
      return workStyle != 'wfh' &&
          (smoking == 'never' || smoking == 'neither' || smoking.isEmpty);
    case 'student':
      return true;
    case 'pet':
      return pets == 'have_pets' || pets == 'pet_friendly';
    default:
      return true;
  }
}
