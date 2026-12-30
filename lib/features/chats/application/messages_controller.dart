import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/domain/wire_enums.dart';
import '../../../core/network/connectivity_monitor.dart';
import '../../bootstrap/bootstrap_controller.dart';
import '../chats_repository.dart';
import '../../../core/utils/cursor_list_controller.dart';
import 'chat_list_controllers.dart';

class MessagesState {
  const MessagesState({
    this.messages = const [],
    this.pendingMessages = const [],
    this.isLoading = false,
    this.isLoadingOlder = false,
    this.isSending = false,
    this.hasMoreOlder = true,
    this.olderCursor,
    this.error,
  });

  /// Authoritative messages from the HTTP pages (newest page on open, a
  /// refetch on each Broadcast event, older pages on scroll back).
  final List<ChatMessage> messages;

  /// Optimistic messages not yet seen in a page from the backend. The id is
  /// negative until the send returns the real one.
  final List<ChatMessage> pendingMessages;

  final bool isLoading;
  final bool isLoadingOlder;
  final bool isSending;
  final bool hasMoreOlder;

  /// Opaque cursor of the next older page (`next_cursor`): pass it back
  /// unchanged as `cursor`. Null until the first page is seeded or when no
  /// older messages remain.
  final String? olderCursor;
  final Object? error;

  bool get hasError => error != null;

  /// What the UI renders: authoritative + still-unconfirmed optimistic.
  List<ChatMessage> get displayMessages => [...messages, ...pendingMessages];

  MessagesState copyWith({
    List<ChatMessage>? messages,
    List<ChatMessage>? pendingMessages,
    bool? isLoading,
    bool? isLoadingOlder,
    bool? isSending,
    bool? hasMoreOlder,
    String? olderCursor,
    bool clearOlderCursor = false,
    Object? error,
    bool clearError = false,
  }) {
    return MessagesState(
      messages: messages ?? this.messages,
      pendingMessages: pendingMessages ?? this.pendingMessages,
      isLoading: isLoading ?? this.isLoading,
      isLoadingOlder: isLoadingOlder ?? this.isLoadingOlder,
      isSending: isSending ?? this.isSending,
      hasMoreOlder: hasMoreOlder ?? this.hasMoreOlder,
      olderCursor: clearOlderCursor ? null : (olderCursor ?? this.olderCursor),
      error: clearError ? null : (error ?? this.error),
    );
  }
}

/// Removes pending messages that the backend has confirmed, greedily
/// consuming one real row per pending message so a double-send of identical
/// text keeps the second bubble until its own row arrives. Sender, content and
/// time decide only while the send is in flight; after that the id does, so a
/// wrong device clock cannot leave a second copy.
@visibleForTesting
List<ChatMessage> pruneConfirmedPending(
  List<ChatMessage> real,
  List<ChatMessage> pending,
) {
  if (pending.isEmpty) return pending;
  final unconsumed = real.where((m) => m.id > 0).toList();
  final remaining = <ChatMessage>[];
  for (final candidate in pending) {
    final index = unconsumed.indexWhere((m) => _confirms(m, candidate));
    if (index >= 0) {
      unconsumed.removeAt(index);
    } else {
      remaining.add(candidate);
    }
  }
  return remaining;
}

/// Merges a refetched snapshot into the current list by id, so a refetch
/// that raced with a newer realtime emission can't drop messages that
/// arrived in between. Refetched rows win for shared ids (fresher read
/// receipts); ordered by id like the backend, also when two messages share a
/// time.
@visibleForTesting
List<ChatMessage> mergeMessages(
  List<ChatMessage> current,
  List<ChatMessage> refetched,
) {
  final byId = {
    for (final message in current) message.id: message,
    for (final message in refetched) message.id: message,
  };
  return byId.values.toList()..sort((a, b) => a.id.compareTo(b.id));
}

bool _confirms(ChatMessage real, ChatMessage pending) {
  if (pending.id > 0) return real.id == pending.id;
  return real.senderId == pending.senderId &&
      real.messageType == pending.messageType &&
      (real.body ?? '') == (pending.body ?? '') &&
      (real.attachmentUrl ?? '') == (pending.attachmentUrl ?? '') &&
      // Window guards against an identical older message confirming a new
      // optimistic bubble.
      real.createdAt.difference(pending.createdAt).inMinutes.abs() <= 2;
}

class MessagesController extends AutoDisposeFamilyNotifier<MessagesState, int> {
  int _currentUserId = 0;
  int _nextOptimisticId = -1;
  bool _seeding = false;

  /// The refetch that is running, if any, and whether another must follow it.
  Future<void>? _refetching;
  bool _refetchAgain = false;

  /// How long calls to [refetchLatest] wait for a running read. The request
  /// itself may take up to 30 s to fail.
  static const _stuckAfter = Duration(seconds: 5);

  /// The newest message with nothing missing before it. It is behind the last
  /// row only after a page between them failed to load.
  int _completeUntil = 0;

  @override
  MessagesState build(int conversationId) {
    _completeUntil = 0;
    _currentUserId = ref.watch(
      bootstrapControllerProvider.select((s) => s.valueOrNull?.profile.id ?? 0),
    );
    // The thread is read over HTTP only: the newest page on open, then a
    // refetch whenever the user channel broadcasts `new_message` or
    // `conversation_updated` for this conversation (see realtime_event_router.dart).
    // There is no table stream on public.messages.
    Future.microtask(_seed);
    // No event tells of the messages that came while the phone was offline.
    ref.listen(connectivityProvider, (previous, next) {
      if (previous?.valueOrNull == false && next.valueOrNull == true) {
        unawaited(refetchLatest());
      }
    });
    return const MessagesState(isLoading: true);
  }

  /// Loads the newest page and seeds the older-page cursor. No-op while a
  /// seed is in flight.
  Future<void> _seed() async {
    if (_seeding) return;
    _seeding = true;
    final conversationId = arg;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      await _loadNewest();
    } catch (e) {
      debugPrint(
        'MessagesController._seed failed for conversation $conversationId: $e',
      );
      // Always clear the loader. Only surface the error if there is nothing
      // to show; otherwise keep the loaded history visible.
      state = state.messages.isEmpty
          ? state.copyWith(isLoading: false, error: e)
          : state.copyWith(isLoading: false);
    } finally {
      _seeding = false;
    }
  }

  /// Reads the newest page and merges it by id, so rows already on screen are
  /// not dropped. Returns the rows that are new, none on the first load.
  ///
  /// When more messages arrived than one page holds, it also reads the pages
  /// back to the loaded rows. [loadOlder] continues from the oldest row, so it
  /// would never fill that hole. When one of those pages fails, the messages
  /// that did arrive are shown and the next refetch fills the hole.
  Future<List<ChatMessage>> _loadNewest() async {
    final repo = ref.read(chatsRepositoryProvider);
    var page = await repo.fetchMessages(arg);
    var rows = page.messages;
    // Until the first page is in, there is nothing to connect to.
    bool unseeded() => state.olderCursor == null && state.hasMoreOlder;
    var complete = true;
    while (!unseeded() &&
        page.nextCursor != null &&
        page.messages.isNotEmpty &&
        page.messages.first.id > _completeUntil) {
      try {
        page = await repo.fetchMessages(arg, cursor: page.nextCursor);
      } catch (e) {
        debugPrint('MessagesController._loadNewest: hole in thread $arg: $e');
        complete = false;
        break;
      }
      rows = [...page.messages, ...rows];
    }
    if (complete && rows.isNotEmpty) {
      _completeUntil = max(_completeUntil, rows.last.id);
    }
    final known = {for (final message in state.messages) message.id};
    final merged = mergeMessages(state.messages, rows);
    // Do not clobber deeper history pagination: the older cursor is taken from
    // this page only while it has not been seeded yet.
    final isFirst = unseeded();
    state = state.copyWith(
      messages: merged,
      pendingMessages: pruneConfirmedPending(merged, state.pendingMessages),
      hasMoreOlder: isFirst ? page.hasMore : state.hasMoreOlder,
      olderCursor: isFirst ? page.nextCursor : null,
      isLoading: false,
      clearError: true,
    );
    return known.isEmpty
        ? const []
        : rows.where((message) => !known.contains(message.id)).toList();
  }

  /// Authoritative HTTP refetch of the newest page (Broadcast live updates,
  /// post-send confirmation, pull to refresh). One message arrives as several
  /// events: calls made while a refetch runs share one more after it.
  Future<void> refetchLatest() {
    _refetchAgain = true;
    return _refetching ??= _refetchLatest();
  }

  Future<void> _refetchLatest() async {
    while (_refetchAgain) {
      _refetchAgain = false;
      // A read that got stuck when the phone changed network does not hold up
      // the next one. Its answer still counts when it comes.
      await _readLatest().timeout(_stuckAfter, onTimeout: () {});
    }
    _refetching = null;
  }

  Future<void> _readLatest() async {
    final conversationId = arg;
    try {
      final added = await _loadNewest();
      // While this autoDispose controller is alive the thread is open.
      // Re-mark as read only when new inbound rows arrive (not on the first
      // load) so list badges stay clear without spamming the endpoint.
      final hasNewInbound = added.any(
        (m) => m.id > 0 && m.senderId != null && m.senderId != _currentUserId,
      );
      if (hasNewInbound) unawaited(markAsRead());
    } catch (e) {
      debugPrint(
        'MessagesController.refetchLatest failed for conversation '
        '$conversationId: $e',
      );
    }
  }

  /// Loads the next older page with the cursor from the previous page and puts
  /// it in front of the current messages. A no-op when a load is already in
  /// flight or the server already returned the start of the thread.
  Future<void> loadOlder() async {
    final conversationId = arg;
    if (state.isLoadingOlder || !state.hasMoreOlder) return;
    if (state.olderCursor == null) {
      await _seed();
      if (state.isLoadingOlder || !state.hasMoreOlder) return;
      if (state.olderCursor == null) return;
    }
    state = state.copyWith(isLoadingOlder: true, clearError: true);
    try {
      final page = await ref
          .read(chatsRepositoryProvider)
          .fetchMessages(conversationId, cursor: state.olderCursor);
      // Newer arrivals may have appeared during the request; merge by id so we
      // never drop or duplicate a message.
      final merged = mergeMessages(page.messages, state.messages);
      state = state.copyWith(
        messages: merged,
        hasMoreOlder: page.hasMore,
        olderCursor: page.nextCursor,
        clearOlderCursor: page.nextCursor == null,
        isLoadingOlder: false,
      );
    } catch (e) {
      debugPrint(
        'MessagesController.loadOlder failed for conversation '
        '$conversationId: $e',
      );
      state = state.copyWith(isLoadingOlder: false, error: e);
    }
  }

  /// Sends a message optimistically: the bubble appears immediately and is
  /// confirmed by an authoritative refetch. Rethrows on send failure after
  /// removing the optimistic bubble so the UI can restore input and toast.
  ///
  /// Re-entry while [MessagesState.isSending] is ignored so double-taps do
  /// not create duplicate optimistic rows or parallel POSTs.
  Future<void> sendMessage({
    String? body,
    String? attachmentUrl,
    MessageType messageType = MessageType.text,
  }) async {
    if (state.isSending) return;

    final conversationId = arg;
    final optimistic = ChatMessage(
      id: _nextOptimisticId--,
      conversationId: conversationId,
      senderId: _currentUserId,
      body: body,
      messageType: messageType,
      createdAt: DateTime.now(),
      attachmentUrl: attachmentUrl,
    );
    state = state.copyWith(
      isSending: true,
      pendingMessages: [...state.pendingMessages, optimistic],
    );

    final repo = ref.read(chatsRepositoryProvider);
    final int? sentId;
    try {
      sentId = await repo.sendMessage(
        conversationId: conversationId,
        body: body,
        attachmentUrl: attachmentUrl,
        messageType: messageType,
      );
    } catch (e) {
      state = state.copyWith(
        isSending: false,
        pendingMessages: state.pendingMessages
            .where((m) => m.id != optimistic.id)
            .toList(),
      );
      rethrow;
    }

    state = state.copyWith(
      isSending: false,
      pendingMessages: pruneConfirmedPending(state.messages, [
        for (final m in state.pendingMessages)
          m.id == optimistic.id ? m.copyWith(id: sentId ?? m.id) : m,
      ]),
    );
    unawaited(refreshKeepingList(ref, conversationsListControllerProvider));

    // The POST succeeded; keep the optimistic bubble even if this refetch
    // fails: a Broadcast or a later refetch will confirm it.
    await refetchLatest();
  }

  Future<void> markAsRead() async {
    try {
      await ref.read(chatsRepositoryProvider).markMessagesAsRead(arg);
      // Refresh list unread badges without waiting for Broadcast.
      unawaited(refreshKeepingList(ref, conversationsListControllerProvider));
    } catch (e) {
      debugPrint(
        'MessagesController.markAsRead failed for conversation $arg: $e',
      );
    }
  }
}

final messagesControllerProvider = NotifierProvider.family
    .autoDispose<MessagesController, MessagesState, int>(
      MessagesController.new,
    );
