import 'dart:async';
import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/domain/wire_enums.dart';
import '../../chats/application/chat_list_controllers.dart';
import '../../chats/chats_repository.dart';
import '../../discover/discover_repository.dart';
import '../swipe_repository.dart';

/// Snapshot of the swipe deck state.
///
/// The deck renders at most `limit` profiles at a time. When the user nears
/// the end of the current deck, [SwipeDeckController.loadMore] is invoked
/// to fetch the next page using cursor pagination from the backend.
class SwipeDeckState {
  const SwipeDeckState({
    this.profiles = const [],
    this.currentIndex = 0,
    this.lastSwipedProfile,
    this.hasSwiped = false,
    this.nextCursor,
    this.isLoading = false,
    this.isLoadingMore = false,
    this.hasMore = true,
    this.error,
  });

  final List<SwipeProfile> profiles;
  final int currentIndex;
  final SwipeProfile? lastSwipedProfile;
  final bool hasSwiped;
  final String? nextCursor;
  final bool isLoading;
  final bool isLoadingMore;
  final bool hasMore;
  final Object? error;

  bool get hasError => error != null;
  bool get isEmpty => profiles.isEmpty && !isLoading;

  List<SwipeProfile> visibleProfiles(int? currentUserId) {
    return profiles.where((profile) => profile.id != currentUserId).toList();
  }

  SwipeProfile? currentProfile(int? currentUserId) {
    final visible = visibleProfiles(currentUserId);
    if (currentIndex < 0 || currentIndex >= visible.length) return null;
    return visible[currentIndex];
  }

  SwipeProfile? relativeProfile(int? currentUserId, int offset) {
    final visible = visibleProfiles(currentUserId);
    final index = currentIndex + offset;
    if (index < 0 || index >= visible.length) return null;
    return visible[index];
  }

  SwipeDeckState copyWith({
    List<SwipeProfile>? profiles,
    int? currentIndex,
    SwipeProfile? lastSwipedProfile,
    bool clearLastSwipedProfile = false,
    bool? hasSwiped,
    String? nextCursor,
    bool setNextCursorNull = false,
    bool? isLoading,
    bool? isLoadingMore,
    bool? hasMore,
    Object? error,
    bool clearError = false,
  }) {
    return SwipeDeckState(
      profiles: profiles ?? this.profiles,
      currentIndex: currentIndex ?? this.currentIndex,
      lastSwipedProfile: clearLastSwipedProfile
          ? null
          : (lastSwipedProfile ?? this.lastSwipedProfile),
      hasSwiped: hasSwiped ?? this.hasSwiped,
      nextCursor: setNextCursorNull ? null : (nextCursor ?? this.nextCursor),
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      hasMore: hasMore ?? this.hasMore,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class SwipeDeckController extends Notifier<SwipeDeckState> {
  final Set<int> _swipedUserIds = {};

  /// How many pages one load may read to get past profiles that the filters
  /// in the app hide.
  static const int _maxPagesPerLoad = 5;

  /// Bumped by every filter change and refresh. A request that observes a
  /// different version after its `await` discards its result.
  int _version = 0;

  /// The load that is running, if any. It ends with a deck of the latest
  /// version, so whoever needs that deck waits for it.
  Future<void>? _running;

  /// Whether the user has swiped at least one profile in the current deck.
  /// Lets the UI distinguish "end of deck" from "no profiles ever loaded".
  bool get hasSwiped => _swipedUserIds.isNotEmpty;

  @override
  SwipeDeckState build() {
    // Reload the deck whenever shared discover filters (location, radius,
    // move-in, ...) change from the swipe header or the explore page.
    ref.watch(discoverFiltersProvider);
    _version++;
    Future.microtask(_load);
    // Preserve hasSwiped across filter-driven rebuilds so the empty state
    // still shows "end of deck" rather than "no profiles" after the user
    // has already swiped this session.
    return SwipeDeckState(
      isLoading: true,
      hasSwiped: _swipedUserIds.isNotEmpty,
    );
  }

  Future<void> _load() => _running ??= _loadDeck();

  Future<void> _loadDeck() async {
    int version;
    do {
      version = _version;
      state = SwipeDeckState(isLoading: true, hasSwiped: hasSwiped);
      await _appendPage(null, version);
    } while (version != _version);
    _running = null;
  }

  /// Appends the next page of profiles to the deck. Calls while a load runs
  /// or after the last page are dropped.
  Future<void> loadMore() async {
    final cursor = state.nextCursor;
    if (_running != null || !state.hasMore || cursor == null) return;
    state = state.copyWith(isLoadingMore: true, clearError: true);
    await (_running = _loadNextPage(cursor));
  }

  Future<void> _loadNextPage(String cursor) async {
    final version = _version;
    await _appendPage(cursor, version);
    if (version != _version) return _loadDeck();
    _running = null;
  }

  /// Reads pages from [cursor] until one brings a profile that is new to the
  /// deck, the profiles end, or [_maxPagesPerLoad] is reached. Without this, a
  /// page of hidden profiles looks like the end of the deck.
  Future<void> _appendPage(String? cursor, int version) async {
    try {
      final filters = ref.read(discoverFiltersProvider);
      if (kDebugMode) log('[SwipeDeck] Loading profiles, filters=$filters');
      final profiles = <SwipeProfile>[];
      for (var pages = 1; ; pages++) {
        final page = await ref
            .read(swipeRepositoryProvider)
            .fetchSwipeProfilesPage(filters: filters, cursor: cursor);
        if (version != _version) return;
        final known = {
          ..._swipedUserIds,
          for (final p in state.profiles.followedBy(profiles)) p.id,
        };
        profiles.addAll(page.items.where((p) => !known.contains(p.id)));
        cursor = page.nextCursor;
        if (profiles.isEmpty && cursor != null && pages < _maxPagesPerLoad) {
          continue;
        }
        state = state.copyWith(
          profiles: [...state.profiles, ...profiles],
          nextCursor: cursor,
          setNextCursorNull: cursor == null,
          hasMore: page.hasMore,
          isLoading: false,
          isLoadingMore: false,
          hasSwiped: hasSwiped,
          clearError: true,
        );
        return;
      }
    } catch (e, st) {
      if (kDebugMode) {
        log('[SwipeDeck] ERROR loading profiles: $e', error: e, stackTrace: st);
      } else {
        log('[SwipeDeck] ERROR loading profiles');
      }
      if (version != _version) return;
      state = state.copyWith(
        isLoading: false,
        isLoadingMore: false,
        error: e,
        hasSwiped: hasSwiped,
      );
    }
  }

  /// Advances by moving a cursor over the immutable profile list. The profile
  /// remains available for widget-key reconciliation and for visual undo.
  void advanceAfterSwipe(SwipeProfile profile) {
    final didAdd = _swipedUserIds.add(profile.id);
    // Any already-swiped profile is a replayed/duplicate gesture — ignore it
    // entirely so the deck cursor isn't advanced twice. Undo paths remove the
    // id first, so a legitimate re-swipe after undo still reports didAdd=true.
    if (!didAdd) return;
    state = state.copyWith(
      currentIndex: state.currentIndex + 1,
      lastSwipedProfile: profile,
      hasSwiped: true,
      clearError: true,
    );
  }

  /// Reverses an optimistic advance after a failed persisted swipe.
  void rollbackSwipe(SwipeProfile profile) {
    if (state.lastSwipedProfile?.id != profile.id) return;
    final didRemove = _swipedUserIds.remove(profile.id);
    if (!didRemove) return;
    final nextIndex = state.currentIndex > 0 ? state.currentIndex - 1 : 0;
    state = state.copyWith(
      currentIndex: nextIndex,
      hasSwiped: _swipedUserIds.isNotEmpty,
      clearLastSwipedProfile: true,
    );
  }

  bool undoLastSwipe() {
    final last = state.lastSwipedProfile;
    if (last == null || state.currentIndex <= 0) return false;
    _swipedUserIds.remove(last.id);
    state = state.copyWith(
      currentIndex: state.currentIndex - 1,
      hasSwiped: _swipedUserIds.isNotEmpty,
      clearLastSwipedProfile: true,
    );
    return true;
  }

  Future<SwipeResult> persistSwipe({
    required SwipeProfile profile,
    required SwipeAction action,
  }) async {
    final result = await ref
        .read(swipeRepositoryProvider)
        .swipeProfile(targetUserId: profile.id, action: action);
    _syncSwipeSideEffects(profile: profile, action: action, result: result);
    // Server already owns this swipe — hide Undo so we don't pretend a
    // local-only reverse can undo a persisted decision.
    if (state.lastSwipedProfile?.id == profile.id) {
      state = state.copyWith(
        clearLastSwipedProfile: true,
        hasSwiped: _swipedUserIds.isNotEmpty,
      );
    }
    return result;
  }

  void _syncSwipeSideEffects({
    required SwipeProfile profile,
    required SwipeAction action,
    required SwipeResult result,
  }) {
    // Incoming-likes bookkeeping only applies to likes (SWIPE-02). Passing
    // on someone who liked you should not drop their like from the list.
    if (action != SwipeAction.like) return;

    ref
        .read(incomingLikesListControllerProvider.notifier)
        .removePeerOptimistically(profile.id);
    unawaited(ref.read(incomingLikesListControllerProvider.notifier).refresh());

    ref
        .read(outgoingLikesListControllerProvider.notifier)
        .upsertOutgoingLike(_outgoingLikeFor(profile));
    unawaited(ref.read(outgoingLikesListControllerProvider.notifier).refresh());

    if (!result.didMatch) return;

    unawaited(ref.read(conversationsListControllerProvider.notifier).refresh());
  }

  OutgoingLikeModel _outgoingLikeFor(SwipeProfile profile) {
    return OutgoingLikeModel(
      id: -profile.id,
      targetType: SwipeTargetType.user,
      peer: ChatPeer(
        id: profile.id,
        fullName: profile.fullName ?? 'Flatmate',
        profileImageUrl: profile.profileImageUrl,
        mode: profile.mode,
        city: profile.city,
        locality: profile.locality,
        profession: profile.profession,
      ),
      createdAt: DateTime.now().toUtc(),
    );
  }

  Future<void> recordProfileView({
    required int targetUserId,
    required int durationSeconds,
    int? scrollDepthPercent,
  }) {
    return ref
        .read(swipeRepositoryProvider)
        .recordProfileView(
          targetUserId: targetUserId,
          durationSeconds: durationSeconds,
          scrollDepthPercent: scrollDepthPercent,
        );
  }

  /// Forgets who this session swiped. They belong to the account, and an
  /// invalidate keeps them so that a filter change does not bring them back.
  void forgetSwipes() => _swipedUserIds.clear();

  Future<void> refresh() async {
    forgetSwipes();
    _version++;
    await _load();
  }
}

final swipeDeckControllerProvider =
    NotifierProvider<SwipeDeckController, SwipeDeckState>(
      SwipeDeckController.new,
    );
