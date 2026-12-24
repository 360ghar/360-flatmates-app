import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/domain/wire_enums.dart';
import '../chats_repository.dart';

/// Generic controller base for cursor-paginated list endpoints.
///
/// Subclasses override [fetchPage] to call their repository's
/// `fetchXPage(cursor: ...)` method. The state machine is intentionally
/// minimal: `load()` always starts fresh, `loadMore()` appends the next
/// page. Both are safe against re-entry: re-entrant `load()` calls are
/// coalesced and re-run after the in-flight load completes; `loadMore()`
/// drops them.
///
/// The controller only depends on `ref` (no `family` arg) so the same
/// instance can be reused across screen mounts; `refresh()` resets state
/// without disposing the provider.
abstract class CursorListController<T>
    extends Notifier<AsyncValue<CursorListState<T>>> {
  /// Current cursor for the next page. Null means "first page" or "end of
  /// stream" — distinguished by [CursorListState.hasMore].
  String? _nextCursor;
  bool _loadInFlight = false;
  bool _refreshAfterCurrentLoad = false;
  // Resolved once the coalesced reload triggered by [refresh] actually lands,
  // so callers awaiting [refresh] don't resolve before fresh data is in state.
  Completer<void>? _refreshCompleter;
  final List<T> _optimisticItems = <T>[];

  /// Override to call the concrete repository's cursor-paginated endpoint.
  Future<({List<T> items, String? nextCursor, bool hasMore})> fetchPage({
    String? cursor,
  });

  @override
  AsyncValue<CursorListState<T>> build() {
    Future<void>.microtask(() {
      if (!_loadInFlight && state.isLoading) {
        unawaited(load());
      }
    });
    return const AsyncValue.loading();
  }

  /// Loads the first page. Subsequent calls while a load is in flight are
  /// coalesced and re-run after the in-flight load completes — callers
  /// needing a forced refresh should call [refresh].
  Future<void> load() async {
    if (_loadInFlight) {
      _refreshAfterCurrentLoad = true;
      return;
    }

    do {
      _refreshAfterCurrentLoad = false;
      _loadInFlight = true;
      final current = state.valueOrNull;
      state = current == null
          ? const AsyncValue.loading()
          : AsyncValue.data(current.copyWith(clearError: true));
      try {
        final page = await fetchPage(cursor: null);
        _nextCursor = page.nextCursor;
        state = AsyncValue.data(
          CursorListState<T>(
            items: _mergeOptimisticItems(
              _pageByKey(page.items, current?.items),
            ),
            hasMore: page.hasMore,
          ),
        );
      } catch (e, st) {
        debugPrint('CursorListController.load failed: $e');
        // A failed refresh cannot rewind pagination or undo local changes.
        final latest = state.valueOrNull;
        if (latest == null) {
          state = AsyncValue.error(e, st);
        } else {
          state = AsyncValue.data(latest.copyWith(error: e));
        }
      } finally {
        _loadInFlight = false;
      }
    } while (_refreshAfterCurrentLoad);
    // A refresh() may be awaiting the coalesced reload chain — release it now
    // that a fresh first page has landed. Reached both when load() re-looped
    // itself and when loadMore()'s finally fired the deferred load().
    final refreshWaiter = _refreshCompleter;
    if (refreshWaiter != null) {
      _refreshCompleter = null;
      if (!refreshWaiter.isCompleted) refreshWaiter.complete();
    }
  }

  /// Appends the next page if more pages exist. Drops re-entrant calls.
  Future<void> loadMore() async {
    final current = state.valueOrNull;
    if (_loadInFlight || current == null || !current.hasMore) return;
    _loadInFlight = true;
    state = AsyncValue.data(
      current.copyWith(isLoadingMore: true, clearError: true),
    );
    try {
      final page = await fetchPage(cursor: _nextCursor);
      _nextCursor = page.nextCursor;
      // Read the latest state at write time rather than the pre-await
      // snapshot, so concurrent mutations during the request (e.g. an
      // optimistic removal via removeOptimistically) are not clobbered.
      final latest = state.valueOrNull ?? current;
      // Replace confirmed rows in place and append unseen keys in server
      // order. One index over the page avoids scanning both lists per row.
      final incoming = _pageByKey(page.items, current.items);
      _optimisticItems.removeWhere((row) => incoming.containsKey(itemKey(row)));
      final mergedItems = [
        for (final row in latest.items) incoming.remove(itemKey(row)) ?? row,
        ...incoming.values,
      ];
      state = AsyncValue.data(
        latest.copyWith(
          items: mergedItems,
          isLoadingMore: false,
          hasMore: page.hasMore,
        ),
      );
    } catch (e, st) {
      // Preserve the existing items so a transient error on a load-more
      // request doesn't blow away the list the user is browsing.
      final latest = state.valueOrNull ?? current;
      // Also surface to listeners that read .error directly.
      state = AsyncValue.error(e, st);
      // Restore the items + error on top so the UI keeps the list.
      state = AsyncValue.data(latest.copyWith(isLoadingMore: false, error: e));
    } finally {
      _loadInFlight = false;
      if (_refreshAfterCurrentLoad) {
        unawaited(load());
      }
    }
  }

  /// Reloads the first page while keeping the previous rows usable.
  ///
  /// If a [load]/[loadMore] is already in flight, the reload is coalesced and
  /// run after it; refresh() awaits that deferred reload rather than resolving
  /// immediately, so pull-to-refresh handlers keep their spinner until fresh
  /// data has actually landed.
  Future<void> refresh() async {
    _refreshAfterCurrentLoad = true;
    if (_loadInFlight) {
      final waiter = _refreshCompleter ??= Completer<void>();
      await waiter.future;
      return;
    }
    await load();
  }

  /// Inserts or promotes [item] immediately while a background refresh
  /// reconciles the real server id/order.
  void upsertOptimistically(T item) {
    _optimisticItems.removeWhere((existing) => matchesItem(existing, item));
    _optimisticItems.insert(0, item);
    final current = state.valueOrNull ?? CursorListState<T>();
    final items = current.items
        .where((existing) => !matchesItem(existing, item))
        .toList(growable: false);
    state = AsyncValue.data(current.copyWith(items: [item, ...items]));
  }

  /// Replaces the rendered row that matches [item] where it stands, keeping the
  /// list order the server gave. Does nothing when no row matches.
  void replaceInPlace(T item) {
    final current = state.valueOrNull;
    if (current == null) return;
    final index = current.items.indexWhere((e) => matchesItem(e, item));
    if (index < 0) return;
    final items = [...current.items]..[index] = item;
    final pending = _optimisticItems.indexWhere((e) => matchesItem(e, item));
    if (pending >= 0) _optimisticItems[pending] = item;
    state = AsyncValue.data(current.copyWith(items: items));
  }

  /// Optimistically remove [item] from the rendered list (e.g. after the
  /// user blocks or unmatches a conversation). The caller is still
  /// responsible for the corresponding API mutation + provider
  /// invalidation; this just keeps the UI in sync with the mutation
  /// result without waiting for a network round-trip.
  void removeOptimistically(T item) {
    removeWhereOptimistically((existing) => matchesItem(existing, item));
  }

  /// Optimistically removes every rendered and pending optimistic item matching
  /// [test].
  void removeWhereOptimistically(bool Function(T item) test) {
    _optimisticItems.removeWhere(test);
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncValue.data(
      current.copyWith(
        items: current.items.where((existing) => !test(existing)).toList(),
      ),
    );
  }

  /// Domain identity shared by optimistic edits and server pagination.
  Object itemKey(T item);

  bool matchesItem(T a, T b) => itemKey(a) == itemKey(b);

  Map<Object, T> _pageByKey(List<T> rows, List<T>? atRequest) {
    final incoming = {for (final row in rows) itemKey(row): row};
    final latest = state.valueOrNull?.items;
    if (atRequest != null && latest != null && !identical(atRequest, latest)) {
      // An older response can overlap a row removed while it was in flight.
      // A later refresh is authoritative again, including after a rollback.
      final retained = latest.map(itemKey).toSet();
      for (final row in atRequest) {
        final key = itemKey(row);
        if (!retained.contains(key)) incoming.remove(key);
      }
    }
    return incoming;
  }

  List<T> _mergeOptimisticItems(Map<Object, T> byKey) {
    final confirmed = <T>[];
    _optimisticItems.removeWhere((item) {
      final server = byKey.remove(itemKey(item));
      if (server == null) return false;
      confirmed.add(server);
      return true;
    });
    // Preserve the existing priority of pending and promoted confirmations.
    return [..._optimisticItems, ...confirmed.reversed, ...byKey.values];
  }
}

/// Holds the rendered items plus the loading flags used by
/// [CursorListController]. Exposed as a typed record-style class so it
/// composes cleanly with `FlatmatesAsyncView` (which expects an
/// `AsyncValue<T>`).
class CursorListState<T> {
  const CursorListState({
    this.items = const [],
    this.isLoadingMore = false,
    this.hasMore = true,
    this.error,
  });

  final List<T> items;
  final bool isLoadingMore;
  final bool hasMore;
  final Object? error;

  bool get hasError => error != null;

  CursorListState<T> copyWith({
    List<T>? items,
    bool? isLoadingMore,
    bool? hasMore,
    Object? error,
    bool clearError = false,
  }) {
    return CursorListState<T>(
      items: items ?? this.items,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      hasMore: hasMore ?? this.hasMore,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

// ---------------------------------------------------------------------------
// Conversation / like controllers
// ---------------------------------------------------------------------------

class ConversationsListController
    extends CursorListController<ConversationSummaryModel> {
  @override
  Future<
    ({List<ConversationSummaryModel> items, String? nextCursor, bool hasMore})
  >
  fetchPage({String? cursor}) async {
    return ref
        .read(chatsRepositoryProvider)
        .fetchConversationsPage(cursor: cursor);
  }

  @override
  int itemKey(ConversationSummaryModel item) => item.id;
}

// A missing target cannot identify a like. Keep row IDs distinct from
// target IDs. If both are absent, avoid merging unrelated wire rows.
Object _likeRowKey(int id, Object row) => id > 0 ? (likeId: id) : row;

class IncomingLikesController extends CursorListController<IncomingLikeModel> {
  @override
  Future<({List<IncomingLikeModel> items, String? nextCursor, bool hasMore})>
  fetchPage({String? cursor}) async {
    return ref
        .read(chatsRepositoryProvider)
        .fetchIncomingLikesPage(cursor: cursor);
  }

  void removePeerOptimistically(int peerId) {
    removeWhereOptimistically((like) => like.peer.id == peerId);
  }

  @override
  Object itemKey(IncomingLikeModel item) =>
      item.peer.id > 0 ? item.peer.id : _likeRowKey(item.id, item);
}

class OutgoingLikesController extends CursorListController<OutgoingLikeModel> {
  @override
  Future<({List<OutgoingLikeModel> items, String? nextCursor, bool hasMore})>
  fetchPage({String? cursor}) async {
    return ref
        .read(chatsRepositoryProvider)
        .fetchOutgoingLikesPage(cursor: cursor);
  }

  void upsertOutgoingLike(OutgoingLikeModel like) {
    upsertOptimistically(like);
  }

  @override
  Object itemKey(OutgoingLikeModel item) {
    final targetId = switch (item.targetType) {
      SwipeTargetType.property => item.property?.id,
      SwipeTargetType.user => item.peer?.id,
      null => null,
    };
    return targetId != null && targetId > 0
        ? (item.targetType, targetId)
        : _likeRowKey(item.id, item);
  }
}

final conversationsListControllerProvider =
    NotifierProvider<
      ConversationsListController,
      AsyncValue<CursorListState<ConversationSummaryModel>>
    >(ConversationsListController.new);

final incomingLikesListControllerProvider =
    NotifierProvider<
      IncomingLikesController,
      AsyncValue<CursorListState<IncomingLikeModel>>
    >(IncomingLikesController.new);

final outgoingLikesListControllerProvider =
    NotifierProvider<
      OutgoingLikesController,
      AsyncValue<CursorListState<OutgoingLikeModel>>
    >(OutgoingLikesController.new);

/// After a block/unmatch, the conversation list + like tabs must drop the
/// affected entries without a full reload. This helper invalidates the
/// shared cursor controllers and immediately reloads them so the tabs do
/// not stay stuck in [AsyncLoading].
///
/// Accepts a Riverpod [Ref] so it can be called from controllers (where
/// only `ref` is available, not `WidgetRef`).
Future<void> invalidateChatListControllers(Ref ref) async {
  ref.invalidate(conversationsListControllerProvider);
  ref.invalidate(incomingLikesListControllerProvider);
  ref.invalidate(outgoingLikesListControllerProvider);
  await ref.read(conversationsListControllerProvider.notifier).load();
  await ref.read(incomingLikesListControllerProvider.notifier).load();
  await ref.read(outgoingLikesListControllerProvider.notifier).load();
}

/// A cursor list provider: a [CursorListController] and its [AsyncValue] state.
///
/// Every `*ListControllerProvider` in the app (conversations, likes,
/// notifications, visits, blocked users) satisfies this shape, so
/// [refreshKeepingList] accepts any of them.
typedef CursorListProvider<T> =
    NotifierProvider<CursorListController<T>, AsyncValue<CursorListState<T>>>;

/// Re-fetches [provider] **in place**, keeping the rows already on screen.
///
/// `ref.invalidate(provider)` disposes the controller: the rendered items are
/// dropped immediately, so a transient failure after a reconnect (or after a
/// write) leaves the user with a blank or error screen even though good data
/// was on screen a moment ago. This helper refreshes the same controller
/// instead: the current items stay visible while the first page reloads, get
/// replaced when the fetch lands, and stay (with the error attached) when it
/// fails. See [CursorListController.refresh].
///
/// A provider that was never read is skipped — its first read fetches anyway,
/// so there is nothing on screen to preserve and no request to make early.
///
/// Call it from an event handler, a controller method or a `ref.listen`
/// callback — never while a provider/widget is building: the refresh mutates
/// the controller synchronously, and Riverpod forbids modifying a provider
/// during a build.
///
/// Widget call sites hold a [WidgetRef] instead and use
/// [refreshKeepingListFromWidget].
Future<void> refreshKeepingList<T>(
  Ref ref,
  CursorListProvider<T> provider,
) async {
  if (!ref.exists(provider)) return;
  await ref.read(provider.notifier).refresh();
}

/// [refreshKeepingList] for widget call sites, which hold a [WidgetRef].
///
/// `WidgetRef` and `Ref` have no common supertype, so the widget variant is a
/// separate entry point with identical semantics.
Future<void> refreshKeepingListFromWidget<T>(
  WidgetRef ref,
  CursorListProvider<T> provider,
) async {
  if (!ref.exists(provider)) return;
  await ref.read(provider.notifier).refresh();
}

/// Re-fetches the conversation + like lists in place (see
/// [refreshKeepingList]).
///
/// Use this instead of [invalidateChatListControllers] when the goal is "make
/// these fresh" rather than "drop these entries": nothing is cleared up front,
/// so a failed refresh leaves the current rows on screen.
Future<void> refreshChatListControllers(Ref ref) async {
  await Future.wait<void>([
    refreshKeepingList(ref, conversationsListControllerProvider),
    refreshKeepingList(ref, incomingLikesListControllerProvider),
    refreshKeepingList(ref, outgoingLikesListControllerProvider),
  ]);
}
