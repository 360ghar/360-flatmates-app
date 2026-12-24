import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../settings/data/blocked_users_list_controller.dart';
import '../chats_repository.dart';
import '../../../core/utils/cursor_list_controller.dart';
import 'chat_list_controllers.dart';

class ChatActionsController {
  ChatActionsController(this._ref);
  final Ref _ref;

  ChatsRepository get _repository => _ref.read(chatsRepositoryProvider);

  Future<void> blockUser(int peerId) async {
    await _repository.blockUser(peerId);
    // Blocking removes the conversation and any pending likes from the peer.
    // The blocked list gains the peer: refresh it in place so a failed refetch
    // keeps the rows Settings already shows.
    unawaited(refreshKeepingList(_ref, blockedUsersListControllerProvider));
    _dropPeerRows(peerId);
    await refreshChatListControllers(_ref);
  }

  Future<void> reportUser(int peerId, String reason) async {
    await _repository.reportUser(peerId, reason);
  }

  /// The phone of a matched peer from the match contact route, or null when
  /// the match has none (or is closed). Never reads a phone from a peer payload.
  Future<String?> matchPhone(int peerId) => _repository.fetchMatchPhone(peerId);

  Future<void> unmatchConversation(int conversationId, int peerId) async {
    await _repository.unmatchConversation(conversationId, peerId);
    _dropPeerRows(peerId);
    await refreshChatListControllers(_ref);
  }

  /// Takes the peer's conversation and like off the lists that are loaded, so
  /// the rows are gone even when the reload that follows fails.
  void _dropPeerRows(int peerId) {
    if (_ref.exists(conversationsListControllerProvider)) {
      _ref
          .read(conversationsListControllerProvider.notifier)
          .removeWhereOptimistically((c) => c.peer.id == peerId);
    }
    if (_ref.exists(incomingLikesListControllerProvider)) {
      _ref
          .read(incomingLikesListControllerProvider.notifier)
          .removePeerOptimistically(peerId);
    }
  }

  /// Submits QnA answers and returns the refreshed conversation, or null
  /// on failure. Keeps repository calls out of the page layer.
  Future<ConversationSummaryModel?> submitQnA(
    int conversationId,
    Map<String, String> answers,
  ) async {
    try {
      await _repository.submitQnA(conversationId, answers);
      final updated = await _repository.fetchConversation(conversationId);
      _ref.invalidate(conversationProvider(conversationId));
      return updated;
    } catch (e) {
      debugPrint('ChatActionsController.submitQnA failed: $e');
      return null;
    }
  }

  /// Returns the new conversation id, or null if the backend created none.
  Future<int?> matchIncomingLike({
    required int peerId,
    int? contextPropertyId,
  }) async {
    final conversationId = await _repository.matchIncomingLike(
      peerId: peerId,
      contextPropertyId: contextPropertyId,
    );
    await refreshChatListControllers(_ref);
    return conversationId;
  }

  /// Starts a direct conversation with a peer. Returns the conversation ID,
  /// or null if the backend did not create one. Unlike [matchIncomingLike],
  /// this creates a conversation immediately without requiring a mutual like.
  Future<int?> startConversation({
    required int peerId,
    String? initialMessage,
  }) async {
    final conversationId = await _repository.startConversation(
      peerId: peerId,
      initialMessage: initialMessage,
    );
    await refreshChatListControllers(_ref);
    return conversationId;
  }
}

final chatActionsControllerProvider = Provider<ChatActionsController>(
  ChatActionsController.new,
);
