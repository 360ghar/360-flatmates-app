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
  /// stream" — distinguished by [hasMore].
  String? _nextCursor;
  bool _hasMore = true;
  bool _loadInFlight = false;
  bool _refreshAfterCurrentLoad = false;
  // Resolved once the coalesced reload triggered by [refresh] actually lands,
  // so callers awaiting [refresh] don't resolve before fresh data is in state.
  Completer<void>? _refreshCompleter;
  final List<T> _optimisticItems = <T>[];
  // Bumped by build(): a response requested before an invalidate belongs to
  // the state that was dropped and must not land.
  int _generation = 0;

  /// Override to call the concrete repository's cursor-paginated endpoint.
  Future<({List<T> items, String? nextCursor, bool hasMore})> fetchPage({
    String? cursor,
  });

  @override
  AsyncValue<CursorListState<T>> build() {
    // Riverpod keeps this instance across an invalidate, so everything that
    // belongs to the dropped state (another account's, after a sign-out) is
    // reset here.
    _generation++;
    _optimisticItems.clear();
    if (_loadInFlight) _refreshAfterCurrentLoad = true;
    Future<void>.microtask(() {
      if (!_loadInFlight) unawaited(load());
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
      // Read first: after an invalidate this runs build(), which must not see
      // the load below as an older one.
      final current = state.valueOrNull;
      final generation = _generation;
      _refreshAfterCurrentLoad = false;
      _loadInFlight = true;
      state = current == null
          ? const AsyncValue.loading()
          : AsyncValue.data(current.copyWith(clearError: true));
      _nextCursor = null;
      _hasMore = true;
      try {
        final page = await fetchPage(cursor: null);
        if (generation != _generation) continue;
        _nextCursor = page.nextCursor;
        _hasMore = page.hasMore;
        state = AsyncValue.data(
          CursorListState<T>(
            items: _mergeOptimisticItems(page.items),
            hasMore: page.hasMore,
          ),
        );
      } catch (e, st) {
        debugPrint('CursorListController.load failed: $e');
        if (generation != _generation) continue;
        // The latest state, not the pre-await snapshot: a row added or removed
        // while the request ran stays that way.
        final latest = state.valueOrNull;
        state = latest == null
            ? AsyncValue.error(e, st)
            : AsyncValue.data(latest.copyWith(error: e));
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
    if (_loadInFlight || !_hasMore) return;
    final current = state.valueOrNull;
    if (current == null) return;
    _loadInFlight = true;
    final generation = _generation;
    state = AsyncValue.data(
      current.copyWith(isLoadingMore: true, clearError: true),
    );
    try {
      final page = await fetchPage(cursor: _nextCursor);
      if (generation != _generation) return;
      _nextCursor = page.nextCursor;
      _hasMore = page.hasMore;
      // Read the latest state at write time rather than the pre-await
      // snapshot, so concurrent mutations during the request (e.g. an
      // optimistic removal via removeOptimistically) are not clobbered.
      final latest = state.valueOrNull ?? current;
      // Replace existing items (including optimistic placeholders) with their
      // canonical server version when the new page confirms them, so stale
      // fields or temporary ids don't linger after backend confirmation.
      final substituted = latest.items.map((existing) {
        for (final pageItem in page.items) {
          if (matchesItem(existing, pageItem)) return pageItem;
        }
        return existing;
      }).toList();
      // Append only genuinely-new server items, dropping optimistics the new
      // page actually confirms.
      final newItems = page.items
          .where((p) => !latest.items.any((e) => matchesItem(e, p)))
          .toList();
      _optimisticItems.removeWhere(
        (opt) => page.items.any((pg) => matchesItem(pg, opt)),
      );
      final mergedItems = [...substituted, ...newItems];
      state = AsyncValue.data(
        latest.copyWith(
          items: mergedItems,
          isLoadingMore: false,
          hasMore: page.hasMore,
        ),
      );
    } catch (e, st) {
      if (generation != _generation) return;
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

  /// Drops the cache and reloads the first page.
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
  /// responsible for the corresponding API mutation + refresh; this just
  /// keeps the UI in sync with the mutation result without waiting for a
  /// network round-trip.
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

  /// Equality semantics for optimistic updates and pagination dedup.
  /// Subclasses must define this by a stable identifier (e.g. `a.id == b.id`).
  ///
  /// The default object `toString()` fallback is intentionally absent: a plain
  /// model class with no `==`/`toString` override would compare equal for *any*
  /// two instances, silently making `loadMore()` drop every page item as a
  /// duplicate. Requiring an explicit override keeps that footgun closed.
  bool matchesItem(T a, T b);

  List<T> _mergeOptimisticItems(List<T> serverItems) {
    if (_optimisticItems.isEmpty) return serverItems;

    final merged = [...serverItems];
    final pending = <T>[];
    for (final optimistic in _optimisticItems) {
      final serverIndex = merged.indexWhere(
        (server) => matchesItem(server, optimistic),
      );
      if (serverIndex == -1) {
        pending.add(optimistic);
      } else {
        final serverItem = merged.removeAt(serverIndex);
        merged.insert(0, serverItem);
      }
    }
    _optimisticItems
      ..clear()
      ..addAll(pending);

    for (final optimistic in pending.reversed) {
      merged.removeWhere((server) => matchesItem(server, optimistic));
      merged.insert(0, optimistic);
    }
    return merged;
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
  bool matchesItem(ConversationSummaryModel a, ConversationSummaryModel b) {
    return a.id == b.id;
  }
}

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
  bool matchesItem(IncomingLikeModel a, IncomingLikeModel b) {
    return a.peer.id == b.peer.id;
  }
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
  bool matchesItem(OutgoingLikeModel a, OutgoingLikeModel b) {
    if (a.targetType != b.targetType) return false;
    if (a.targetType == SwipeTargetType.property) {
      return a.property?.id == b.property?.id;
    }
    return a.peer?.id == b.peer?.id;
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
