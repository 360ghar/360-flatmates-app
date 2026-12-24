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

/// Re-fetches the conversation + like lists in place (see
/// [refreshKeepingList]).
Future<void> refreshChatListControllers(Ref ref) async {
  await Future.wait<void>([
    refreshKeepingList(ref, conversationsListControllerProvider),
    refreshKeepingList(ref, incomingLikesListControllerProvider),
    refreshKeepingList(ref, outgoingLikesListControllerProvider),
  ]);
}
