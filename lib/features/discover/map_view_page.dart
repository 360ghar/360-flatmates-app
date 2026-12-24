import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../core/errors/app_failure.dart';
import '../../core/errors/l10n_bridge.dart';
import '../../core/location/location_data.dart';
import '../../core/map/map_controller.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/app_semantic_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/utils/debouncer.dart';
import '../shared/presentation/components.dart';
import '../../l10n/gen/app_localizations.dart';
import '../location/application/location_controller.dart';
import '../location/presentation/map_widgets.dart';
import 'application/map_listings_controller.dart';
import 'discover_repository.dart';
import 'presentation/widgets/discover_map.dart';
import 'presentation/widgets/filter_sheet.dart';
import 'presentation/widgets/map_listing_sheets.dart';
import 'presentation/widgets/map_listings_bottom_sheet.dart';
import 'presentation/widgets/map_location_picker.dart';
import 'presentation/widgets/map_top_bar.dart';

class MapViewPage extends ConsumerStatefulWidget {
  const MapViewPage({super.key});

  @override
  ConsumerState<MapViewPage> createState() => _MapViewPageState();
}

class _MapViewPageState extends ConsumerState<MapViewPage> {
  final _locationRadiusDebouncer = ActionDebouncer();
  final ScrollController _cardScrollController = ScrollController();
  int _scrollAnimGen = 0;
  bool _autoLocationRunning = false;

  // Bound once the DiscoverMap hands back its controller via onMapReady.
  FlatmatesMapController? _mapController;

  List<PropertyListing> _currentFiltered = [];

  @override
  void initState() {
    super.initState();
    // Do not write providers here — Riverpod forbids modifications while the
    // widget tree is building. [mapProgrammaticScrollProvider] is autoDispose
    // and rebuilds to `false` on each mount, so no explicit reset is needed.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _ensureLocationData();
    });
  }

  void _ensureLocationData() {
    if (_hasLocationFilter()) {
      return;
    }

    final selectedLocation = ref
        .read(locationControllerProvider)
        .selectedLocation;
    if (selectedLocation != null) {
      _applyLocationToMap(selectedLocation);
      return;
    }

    if (_autoLocationRunning) return;
    _autoLocationRunning = true;

    ref.read(locationControllerProvider.notifier).getCurrentLocation().then((
      _,
    ) {
      _autoLocationRunning = false;
      if (!mounted) return;
      if (_hasLocationFilter()) return;

      final locState = ref.read(locationControllerProvider);
      final selectedLocation = locState.selectedLocation;
      if (selectedLocation != null) {
        _applyLocationToMap(selectedLocation);
        return;
      }

      final pos = locState.currentPosition;
      final address = locState.currentAddress;
      if (pos != null && address != null && address.isNotEmpty) {
        final location = LocationData(
          name: address,
          latitude: pos.latitude,
          longitude: pos.longitude,
        );
        ref.read(locationControllerProvider.notifier).selectLocation(location);
        _applyLocationToMap(location);
      }
    });
  }

  void _applyLocationToMap(LocationData location, {double? radiusKm}) {
    if (!location.hasCoordinates) {
      return;
    }

    final mapState = ref.read(mapListingsProvider);
    final effectiveRadiusKm =
        radiusKm ??
        mapState.filters.radiusKm ??
        MapListingsController.defaultLocationRadiusKm;
    if (mapState.filters.latitude == location.latitude &&
        mapState.filters.longitude == location.longitude &&
        mapState.filters.radiusKm == effectiveRadiusKm) {
      return;
    }

    ref
        .read(mapListingsProvider.notifier)
        .updateLocationFilter(
          latitude: location.latitude,
          longitude: location.longitude,
          radiusKm: effectiveRadiusKm,
        );
  }

  bool _hasLocationFilter() {
    final mapState = ref.read(mapListingsProvider);
    return mapState.filters.hasGeoLocation ||
        (mapState.filters.location?.trim().isNotEmpty ?? false);
  }

  @override
  void dispose() {
    _cardScrollController.dispose();
    _locationRadiusDebouncer.dispose();
    super.dispose();
  }

  void _showLocationPicker(BuildContext context) {
    showMapLocationPicker(context, ref, debouncer: _locationRadiusDebouncer);
  }

  @override
  Widget build(BuildContext context) {
    // Keep the autoDispose programmatic-scroll guard alive while map is mounted.
    ref.watch(mapProgrammaticScrollProvider);

    final mapState = ref.watch(mapListingsProvider);
    final selectedLocation = ref.watch(
      locationControllerProvider.select((s) => s.selectedLocation),
    );

    // Re-center map when the user picks a new location.
    ref.listen<LocationState>(locationControllerProvider, (prev, next) {
      final prevLoc = prev?.selectedLocation;
      final nextLoc = next.selectedLocation;
      if (nextLoc != null &&
          nextLoc.hasCoordinates &&
          (prevLoc?.latitude != nextLoc.latitude ||
              prevLoc?.longitude != nextLoc.longitude)) {
        _mapController?.animateTo(LatLng(nextLoc.latitude, nextLoc.longitude));
      }
    });

    final locale = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final currentPosition = ref.watch(
      locationControllerProvider.select((s) => s.currentPosition),
    );
    final userLocation = currentPosition != null
        ? LatLng(currentPosition.latitude, currentPosition.longitude)
        : null;
    final selectedDisplayText = selectedLocation?.displayText ?? '';

    final filtered = ref.watch(filteredMapListingsProvider);
    _currentFiltered = filtered;

    final frostOverlayColor = isDark
        ? AppSemanticColors.frostOverlayDark
        : AppSemanticColors.frostOverlayLight;

    if (mapState.isLoading && mapState.listings.isEmpty) {
      return const FlatmatesScreen(
        useSafeArea: false,
        body: FlatmatesSkeleton.mapExplore(),
      );
    }

    if (mapState.hasError) {
      // Pushed as /map it needs a way back; as the Explore tab it does not.
      return FlatmatesScreen(
        appBar: Navigator.of(context).canPop()
            ? const FlatmatesHeader.backTitle(title: '')
            : null,
        body: FlatmatesErrorState(
          message: locale.errorUnknown,
          onRetry: () => ref.read(mapListingsProvider.notifier).load(),
          retryLabel: locale.commonRetry,
        ),
      );
    }

    final safeAreaTop = MediaQuery.paddingOf(context).top;
    // The Duo's status bar runs down the right edge: the map stays full-bleed
    // under it (a map is a surface, not text), but every control on top of the
    // map has to clear it or it cannot be tapped.
    final safeAreaRight = MediaQuery.paddingOf(context).right;
    // Top bar internal height: md (top) + 48 (icon button) + xs (bottom).
    const topBarContentHeight =
        AppSpacing.md + kMinInteractiveDimension + AppSpacing.xs;
    final controlsTopOffset = safeAreaTop + topBarContentHeight + AppSpacing.lg;

    return FlatmatesScreen(
      useSafeArea: false,
      fullBleed: true,
      body: Stack(
        children: [
          // Full-screen map
          Positioned.fill(
            child: _buildMap(filtered, userLocation, locale, isDark),
          ),

          // Top bar overlay — flat tinted surface (de-frosted).
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: MapTopBar(
              backgroundColor: frostOverlayColor,
              safeAreaTop: safeAreaTop,
              safeAreaRight: safeAreaRight,
              locationName: selectedDisplayText,
              onLocationTap: () => _showLocationPicker(context),
              onFilterTap: () => _showFilterSheet(context),
            ),
          ),

          // Map controls — positioned in the safe zone below the top bar
          Positioned(
            right: AppSpacing.screen + safeAreaRight,
            top: controlsTopOffset,
            child: MapControlButtons(
              onRecenter: _recenterToUserLocation,
              onFitBounds: _fitBoundsToMarkers,
              onZoomIn: () => _mapController?.zoomIn(),
              onZoomOut: () => _mapController?.zoomOut(),
            ),
          ),

          // Bottom draggable sheet with listing cards
          MapListingsBottomSheet(
            listings: filtered,
            scrollController: _cardScrollController,
            onTap: (item) => context.push('/flat-details/${item.id}'),
            onLike: _likeListing,
          ),
        ],
      ),
    );
  }

  Future<void> _likeListing(PropertyListing item) async {
    final locale = AppLocalizations.of(context);
    final wasLiked = item.liked ?? false;
    try {
      final conversationId = await ref
          .read(mapListingsProvider.notifier)
          .toggleLike(item.id);
      if (!mounted) return;
      if (wasLiked) {
        FlatmatesToast.success(context, locale.likeRemovedToast);
      } else {
        FlatmatesToast.success(
          context,
          conversationId == null
              ? locale.contactRequestSent
              : locale.contactRequestWithConversation(conversationId),
        );
      }
    } catch (e) {
      debugPrint('MapViewPage._likeListing failed: $e');
      if (!mounted) return;
      final msg = e is AppFailure
          ? e.userMessage(locale.toUserMessageL10n())
          : locale.actionFailedRetry;
      FlatmatesToast.error(context, msg);
    }
  }

  Widget _buildMap(
    List<PropertyListing> filtered,
    LatLng? userLocation,
    AppLocalizations locale,
    bool isDark,
  ) {
    final selectedPropertyId = ref.watch(
      selectedPropertyProvider.select((s) => s?.id),
    );
    final hasMarkers = filtered.any(
      (item) => item.latitude != null && item.longitude != null,
    );

    return Stack(
      children: [
        DiscoverMap(
          listings: filtered,
          initialCenter: _resolveCenter(filtered),
          userLocation: userLocation,
          selectedPropertyId: selectedPropertyId?.toString(),
          onMapReady: (controller) => _mapController = controller,
          onListingTap: _handleListingTap,
          onClusterTap: _handleClusterTap,
        ),
        // Empty messaging lives in the bottom sheet only — avoid a second
        // full-map empty state stacking on top of "0 listings".
        if (!hasMarkers && filtered.isEmpty)
          Positioned.fill(
            child: IgnorePointer(
              child: ColoredBox(
                color:
                    (isDark
                            ? AppSemanticColors.darkSurface
                            : AppSemanticColors.surfaceFor(
                                Theme.of(context).brightness,
                              ))
                        .withValues(alpha: 0.35),
              ),
            ),
          ),
      ],
    );
  }

  LatLng _resolveCenter(List<PropertyListing> filtered) {
    final selectedLocation = ref
        .read(locationControllerProvider)
        .selectedLocation;
    final mapState = ref.read(mapListingsProvider);
    if (selectedLocation != null && selectedLocation.hasCoordinates) {
      return LatLng(selectedLocation.latitude, selectedLocation.longitude);
    }
    if (mapState.filters.hasGeoLocation) {
      return LatLng(mapState.filters.latitude!, mapState.filters.longitude!);
    }
    for (final item in filtered) {
      if (item.latitude != null && item.longitude != null) {
        return LatLng(item.latitude!, item.longitude!);
      }
    }
    return const LatLng(28.4595, 77.0266);
  }

  void _showFilterSheet(BuildContext context) {
    showFiltersSheet(context);
  }

  void _handleListingTap(PropertyListing item) {
    ref.read(selectedPropertyProvider.notifier).set(item);

    if (item.latitude != null && item.longitude != null) {
      _mapController?.move(LatLng(item.latitude!, item.longitude!), 15.0);
    }

    final index = _currentFiltered.indexWhere((e) => e.id == item.id);
    if (index >= 0 && _cardScrollController.hasClients) {
      final position = _cardScrollController.position;
      // The card list's own width, not the viewport's: `FlatmatesScreen` caps
      // this page's body at the reading column, so a MediaQuery width would
      // aim the scroll ~115 dp past the card on the open Duo.
      final viewportWidth = position.viewportDimension;
      final itemWidth = mapCarouselCardWidth(viewportWidth);
      const padding = kMapCarouselPadding;
      const spacing = AppSpacing.sm;
      final totalItemWidth = itemWidth + spacing;

      final targetCenterOffset =
          padding + index * totalItemWidth + itemWidth / 2;
      var targetOffset = targetCenterOffset - viewportWidth / 2;

      targetOffset = targetOffset.clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );

      final gen = ++_scrollAnimGen;
      ref.read(mapProgrammaticScrollProvider.notifier).set(true);
      _cardScrollController
          .animateTo(
            targetOffset,
            duration: AppMotion.standard,
            curve: AppMotion.easeOutCubic,
          )
          .whenComplete(() {
            if (mounted && _scrollAnimGen == gen) {
              ref.read(mapProgrammaticScrollProvider.notifier).set(false);
            }
          });
    }
  }

  void _handleClusterTap(List<PropertyListing> clusterItems) {
    showClusterSheet(
      context,
      clusterItems: clusterItems,
      onListingTap: _handleListingTap,
    );
  }

  void _recenterToUserLocation() async {
    final locState = ref.read(locationControllerProvider);
    final pos = locState.currentPosition;
    if (pos != null) {
      await _recenterOn(pos.latitude, pos.longitude);
      return;
    }

    await ref.read(locationControllerProvider.notifier).getCurrentLocation();
    // The page can close while locating (it is also pushed as /map).
    if (!mounted) return;

    // A missing Position does not mean permission was denied: services may be
    // off, the GPS fix may fail, or another detection may still be in flight.
    // `currentPosition` is only set by a real GPS fix — every other outcome
    // lands on the IP fallback, so branch on the state we actually have
    // instead of claiming a permission problem that granting would not fix.
    // `error` is cleared by any successful detection (GPS or IP fallback), so
    // a non-null error here means this attempt resolved nothing at all.
    final after = ref.read(locationControllerProvider);
    if (after.isLoading) {
      // Another detection is still running; do not toast for it.
      return;
    }
    final newPos = after.currentPosition;
    if (newPos != null) {
      await _recenterOn(newPos.latitude, newPos.longitude);
      return;
    }
    // `ipLocation`, not `selectedLocation`: the latter may hold a manually
    // chosen city that this detection did not produce.
    final fallback = after.ipLocation;
    if (after.error == null && fallback != null && fallback.hasCoordinates) {
      // IP fallback: the best fix available, so recentre on it instead of
      // sending the user to system settings.
      await _recenterOn(fallback.latitude, fallback.longitude);
      return;
    }
    // No usable fix at all (the IP lookup failed too): generic copy.
    FlatmatesToast.info(
      context,
      AppLocalizations.of(context).couldNotDetectLocation,
    );
  }

  /// Moves the map to ([latitude], [longitude]) and re-scopes the map listings
  /// around it.
  Future<void> _recenterOn(double latitude, double longitude) async {
    await _mapController?.move(
      LatLng(latitude, longitude),
      kDefaultInitialZoom,
    );
    if (!mounted) return;
    ref
        .read(mapListingsProvider.notifier)
        .updateLocationFilter(
          latitude: latitude,
          longitude: longitude,
          radiusKm:
              ref.read(mapListingsProvider).filters.radiusKm ??
              MapListingsController.defaultLocationRadiusKm,
        );
  }

  void _fitBoundsToMarkers() {
    final points = _currentFiltered
        .where((item) => item.latitude != null && item.longitude != null)
        .map((item) => LatLng(item.latitude!, item.longitude!))
        .toList();
    _mapController?.fitBounds(points);
  }
}
