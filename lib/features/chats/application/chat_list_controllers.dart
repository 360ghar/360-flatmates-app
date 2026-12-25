import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/domain/wire_enums.dart';
import '../../../core/utils/cursor_list_controller.dart';
import '../chats_repository.dart';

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

abstract class _LikesController<T extends Object>
    extends CursorListController<T> {
  int _likeId(T item);
  Object? _target(T item);

  @override
  Object itemKey(T item) {
    final id = _likeId(item);
    return _target(item) ?? (id > 0 ? (likeId: id) : item);
  }

  @override
  bool matchesItem(T a, T b) =>
      (_likeId(a) > 0 && _likeId(a) == _likeId(b)) || super.matchesItem(a, b);

  @override
  Object Function(T) pageAliases(List<T> rows, Set<T> removed) {
    // A like can arrive without a target, then overlap with a complete row.
    // Resolve aliases for this merge only. Temporary optimistic IDs are local.
    final targets = <int, Object>{};
    final current = state.valueOrNull?.items ?? <T>[];
    for (final item in current.followedBy(removed).followedBy(rows)) {
      final id = _likeId(item);
      if (id <= 0) continue;
      final target = _target(item);
      if (target != null) targets[id] = target;
    }
    return (item) => targets[_likeId(item)] ?? itemKey(item);
  }
}

class IncomingLikesController extends _LikesController<IncomingLikeModel> {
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
  int _likeId(IncomingLikeModel item) => item.id;

  @override
  int? _target(IncomingLikeModel item) =>
      item.peer.id > 0 ? item.peer.id : null;
}

class OutgoingLikesController extends _LikesController<OutgoingLikeModel> {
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
  int _likeId(OutgoingLikeModel item) => item.id;

  @override
  Object? _target(OutgoingLikeModel item) {
    final targetId = switch (item.targetType) {
      SwipeTargetType.property => item.property?.id,
      SwipeTargetType.user => item.peer?.id,
      null => null,
    };
    return targetId != null && targetId > 0
        ? (item.targetType, targetId)
        : null;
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

/// Re-fetches the conversation + like lists in place (see
/// [refreshKeepingList]).
Future<void> refreshChatListControllers(Ref ref) async {
  await Future.wait<void>([
    refreshKeepingList(ref, conversationsListControllerProvider),
    refreshKeepingList(ref, incomingLikesListControllerProvider),
    refreshKeepingList(ref, outgoingLikesListControllerProvider),
  ]);
}
