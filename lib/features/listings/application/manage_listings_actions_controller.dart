import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/domain/wire_enums.dart';
import '../../../core/utils/cursor_list_controller.dart';
import '../../discover/application/discover_feed_controller.dart';
import '../../discover/application/map_listings_controller.dart';
import '../listings_repository.dart';
import '../my_listings_controller.dart';

/// Pause/resume mutation UI state for manage listings.
class ManageListingsActionsState {
  const ManageListingsActionsState({
    this.pausingIds = const <int>{},
    this.optimisticPaused = const <int, bool>{},
  });

  /// Listing ids currently mid-flight on a pause/resume request.
  final Set<int> pausingIds;

  /// Optimistic paused flag by listing id (true = paused, false = live).
  /// Cleared after success (list refresh) or failure (rollback).
  final Map<int, bool> optimisticPaused;

  bool isPausing(int listingId) => pausingIds.contains(listingId);

  /// Effective paused state: prefer optimistic override when present.
  bool isPaused(int listingId, {required bool fromListing}) {
    return optimisticPaused[listingId] ?? fromListing;
  }

  ManageListingsActionsState copyWith({
    Set<int>? pausingIds,
    Map<int, bool>? optimisticPaused,
  }) {
    return ManageListingsActionsState(
      pausingIds: pausingIds ?? this.pausingIds,
      optimisticPaused: optimisticPaused ?? this.optimisticPaused,
    );
  }
}

/// Application-layer controller for manage-listings mutations (pause/resume).
///
/// Owns optimistic pause/resume with rollback and keeps repository calls out of
/// the widget layer (see AGENTS.md "Business logic in controllers").
class ManageListingsActionsController
    extends Notifier<ManageListingsActionsState> {
  @override
  ManageListingsActionsState build() => const ManageListingsActionsState();

  /// Toggles pause for [listingId]. [currentlyPaused] is the UI's current
  /// paused state (true → resume, false → pause).
  ///
  /// Applies an optimistic paused override immediately and rolls it back on
  /// failure. On success, refreshes the listings list in place so the server
  /// state becomes authoritative.
  Future<void> togglePause(
    int listingId, {
    required bool currentlyPaused,
  }) async {
    if (state.pausingIds.contains(listingId)) return;

    final nextPaused = !currentlyPaused;
    state = state.copyWith(
      pausingIds: {...state.pausingIds, listingId},
      optimisticPaused: {...state.optimisticPaused, listingId: nextPaused},
    );

    try {
      await ref
          .read(listingsRepositoryProvider)
          .togglePause(listingId, paused: currentlyPaused);
      ref.invalidate(myListingsProvider);
      // A paused listing must drop out of the discover feed and the map pins;
      // a resumed one must reappear. Invalidate both so the change propagates
      // everywhere instead of lingering until a manual pull-to-refresh. (#17)
      //
      // Invalidate via the container (not `ref.invalidate`): the element-level
      // API runs a debug-only dependency assertion that force-mounts the target
      // provider, which in isolated unit tests builds the map/feed controllers
      // without their required overrides. Container invalidation stays lazy for
      // providers that aren't currently watched and is identical for active ones.
      ref.container.invalidate(discoverFeedControllerProvider);
      ref.container.invalidate(mapListingsProvider);
      await refreshKeepingList(ref, myListingsListControllerProvider);
      _showStatusAfterFailedReload(
        listingId,
        nextPaused
            ? ListingModerationStatus.paused
            : ListingModerationStatus.live,
      );
      final clearedOptimistic = Map<int, bool>.of(state.optimisticPaused)
        ..remove(listingId);
      state = state.copyWith(optimisticPaused: clearedOptimistic);
    } catch (e) {
      debugPrint('ManageListingsActionsController.togglePause: $e');
      final rolledBack = Map<int, bool>.of(state.optimisticPaused)
        ..remove(listingId);
      state = state.copyWith(optimisticPaused: rolledBack);
      rethrow;
    } finally {
      state = state.copyWith(
        pausingIds: {...state.pausingIds}..remove(listingId),
      );
    }
  }

  /// A reload that failed left the old status on the row: puts the one the
  /// server just took there. The next reload that works replaces it.
  void _showStatusAfterFailedReload(
    int listingId,
    ListingModerationStatus status,
  ) {
    if (!ref.exists(myListingsListControllerProvider)) return;
    final list = ref.read(myListingsListControllerProvider).valueOrNull;
    if (list == null || !list.hasError) return;
    for (final row in list.items) {
      if (row.id != listingId) continue;
      ref
          .read(myListingsListControllerProvider.notifier)
          .replaceInPlace(row.copyWith(status: status.wire));
    }
  }
}

final manageListingsActionsControllerProvider =
    NotifierProvider<
      ManageListingsActionsController,
      ManageListingsActionsState
    >(ManageListingsActionsController.new);
