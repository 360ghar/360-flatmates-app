import 'dart:async';

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flatmates_app/core/theme/app_semantic_colors.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/domain/wire_enums.dart';
import '../../core/errors/app_failure.dart';
import '../../core/errors/l10n_bridge.dart';
import '../../core/network/realtime_providers.dart';
import '../../core/providers.dart';
import '../../core/storage/app_preferences.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/utils/debouncer.dart';
import '../../core/utils/profanity_filter.dart';
import '../../l10n/gen/app_localizations.dart';
import '../bootstrap/bootstrap_controller.dart';
import '../bootstrap/catalog_helpers.dart';
import '../shared/presentation/components.dart';
import '../visits/visits_repository.dart';
import 'application/chat_actions_controller.dart';
import 'application/messages_controller.dart';
import 'chats_repository.dart';
import 'domain/chat_report_reason.dart';
import 'match_qna_nudge.dart';
import 'presentation/widgets/chat_emoji_config.dart';
import 'presentation/chat_call_actions.dart';
import 'presentation/chat_photo_actions.dart';
import 'presentation/chat_visit_actions.dart';
import 'presentation/widgets/chat_app_bar.dart';
import 'presentation/widgets/chat_closed_notice.dart';
import 'presentation/widgets/chat_dialogs.dart';
import 'presentation/widgets/chat_input_area.dart';
import 'presentation/widgets/chat_pre_message_area.dart';
import 'presentation/widgets/message_list.dart';
import 'presentation/widgets/mode_tooltip_controller.dart';
import 'presentation/widgets/chat_qna_answers_card.dart';

class ChatThreadPage extends ConsumerStatefulWidget {
  const ChatThreadPage({
    required this.conversationId,
    required this.conversation,
    super.key,
  });

  final int conversationId;
  final ConversationSummaryModel? conversation;

  @override
  ConsumerState<ChatThreadPage> createState() => _ChatThreadPageState();
}

class _ChatThreadPageState extends ConsumerState<ChatThreadPage> {
  final _messageController = TextEditingController();
  final _messageFocus = FocusNode();
  ConversationSummaryModel? _conversation;

  /// Whether the page reads the conversation from the server: when it was
  /// opened with only an id, after a Q&A save, after a failed send, on a pull to
  /// refresh and on a new match.
  late bool _readsConversation = widget.conversation == null;

  /// Links the floating mode tooltip to the header avatar so the bubble is
  /// anchored (with a tail) directly beneath the peer's avatar.
  final LayerLink _avatarLink = LayerLink();
  late final ModeTooltipController _modeTooltip = ModeTooltipController(
    avatarLink: _avatarLink,
  );

  final _sendDebouncer = ActionDebouncer(
    duration: const Duration(milliseconds: 300),
  );

  /// Whether the emoji picker is visible above the input bar.
  bool _showEmojiPicker = false;

  /// Chat photo upload in flight (gallery pick → Cloudinary).
  bool _isUploadingPhoto = false;

  @override
  void initState() {
    super.initState();
    _conversation = widget.conversation;
    _markMessagesAsRead();
    _scheduleModeTooltip();
  }

  @override
  void didUpdateWidget(ChatThreadPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.conversationId != widget.conversationId) {
      _modeTooltip.resetForConversationChange();
      _conversation = widget.conversation;
      _readsConversation = widget.conversation == null;
      _markMessagesAsRead();
      _scheduleModeTooltip();
    }
  }

  List<String> get _icebreakers {
    final bootstrap = ref.watch(bootstrapControllerProvider).valueOrNull;
    final catalogOptions = bootstrap?.catalogOptions('flatmates_icebreakers');
    if (catalogOptions != null && catalogOptions.isNotEmpty) {
      return catalogOptions.map((opt) => opt.label).toList();
    }
    final locale = AppLocalizations.of(context);
    return [
      locale.icebreakerTellMeRoom,
      locale.icebreakerWhatFlatmates,
      locale.icebreakerNegotiateRent,
      locale.icebreakerSocietyVibe,
      locale.icebreakerWeekendLook,
    ];
  }

  /// An open match is asked the Q&A until the user answers or dismisses it. The
  /// server refuses the answers of an ended match.
  bool _asksQnA(ConversationSummaryModel? conversation) =>
      conversation != null &&
      conversation.isProfileMatch &&
      conversation.status == ConversationStatus.active &&
      !(conversation.qna?.hasCurrentUserAnswers ?? false) &&
      !ref
          .read(appPreferencesProvider)
          .getBool(PrefKeys.qnaNudgeDismissed(widget.conversationId));

  String _peerModeLabel() {
    final conv =
        _conversation ??
        ref.read(conversationProvider(widget.conversationId)).valueOrNull;
    final mode = conv?.peer.mode;
    if (mode == null) return '';
    return localizedFlatmatesModeLabel(AppLocalizations.of(context), mode);
  }

  void _scheduleModeTooltip() {
    _modeTooltip.schedule(
      isMounted: () => mounted,
      peerModeLabel: _peerModeLabel,
      context: () => context,
    );
  }

  @override
  void dispose() {
    _modeTooltip.dispose();
    _messageController.dispose();
    _messageFocus.dispose();
    _sendDebouncer.dispose();
    super.dispose();
  }

  Future<void> _markMessagesAsRead() async {
    await ref
        .read(messagesControllerProvider(widget.conversationId).notifier)
        .markAsRead();
  }

  Future<void> _scheduleVisit() async {
    final conversation = _conversation;
    if (conversation?.contextProperty == null) return;
    if (!mounted) return;
    await context.push(
      '/schedule-visit?conversationId=${widget.conversationId}',
      extra: conversation,
    );
  }

  Future<void> _sendMessage() async {
    final messagesState = ref.read(
      messagesControllerProvider(widget.conversationId),
    );
    // Gate double-tap / re-entry while a send or photo upload is in flight.
    if (messagesState.isSending || _isUploadingPhoto) {
      return;
    }

    var body = _messageController.text.trim();
    if (body.isEmpty) return;
    body = ProfanityFilter.censor(body);
    final locale = AppLocalizations.of(context);
    final previousText = _messageController.text;
    final previousSelection = _messageController.selection;
    _messageController.clear();
    try {
      await ref
          .read(messagesControllerProvider(widget.conversationId).notifier)
          .sendMessage(body: body);
      _modeTooltip.remove();
    } catch (e) {
      debugPrint('ChatThreadPage._sendMessage failed: $e');
      if (!mounted) return;
      _messageController.text = previousText;
      _messageController.selection = previousSelection;
      final msg = e is AppFailure
          ? e.userMessage(locale.toUserMessageL10n())
          : locale.failedToSendMessage;
      FlatmatesToast.error(context, msg);
      _rereadConversation();
    }
  }

  /// The new status closes or opens the chat on screen: a send fails when the
  /// peer has just unmatched, and a new match reopens a blocked chat.
  void _rereadConversation() {
    ref.invalidate(conversationProvider(widget.conversationId));
    setState(() => _readsConversation = true);
  }

  void _listenForNewMatch() {
    ref.listen(flatmatesRealtimeEventProvider, (previous, next) {
      final event = next.valueOrNull;
      if (event?.type == 'new_match' &&
          event!.data['conversation_id'] == widget.conversationId) {
        _rereadConversation();
      }
    });
  }

  Future<void> _blockUser() async {
    final peerId = _conversation?.peer.id;
    if (peerId == null) return;
    await ChatDialogs.showBlockDialog(
      context: context,
      peerId: peerId,
      controller: ref.read(chatActionsControllerProvider),
    );
  }

  Future<void> _reportUser() async {
    final peerId = _conversation?.peer.id;
    if (peerId == null) return;
    await ChatDialogs.showReportDialog(
      context: context,
      peerId: peerId,
      reasons: ChatReportReason.fromCatalog(
        ref
            .read(bootstrapControllerProvider)
            .valueOrNull
            ?.catalogOptions('flatmates_report_reasons'),
      ),
      controller: ref.read(chatActionsControllerProvider),
    );
  }

  Future<void> _unmatch() async {
    final peerId = _conversation?.peer.id;
    if (peerId == null) return;
    await ChatDialogs.showUnmatchDialog(
      context: context,
      conversationId: widget.conversationId,
      peerId: peerId,
      controller: ref.read(chatActionsControllerProvider),
    );
  }

  Future<bool> _submitQnA(Map<String, String> answers) async {
    final locale = AppLocalizations.of(context);
    final saved = await ref
        .read(chatActionsControllerProvider)
        .submitQnA(widget.conversationId, answers);
    if (!mounted) return saved;
    if (saved) {
      setState(() => _readsConversation = true);
    } else {
      // The nudge stays open so the user can retry.
      FlatmatesToast.error(context, locale.actionFailedRetry);
    }
    return saved;
  }

  void _showQnABottomSheet() {
    final actions = ref.read(chatActionsControllerProvider);
    FlatmatesBottomSheet.show(
      context: context,
      isScrollControlled: true,
      builder: (_) => MatchQnANudge(onComplete: _submitQnA),
    ).whenComplete(() {
      actions.dismissQnANudge(widget.conversationId);
      if (mounted) setState(() {});
    });
  }

  Future<void> _handleCall() async {
    final peerId = _conversation?.peer.id;
    if (peerId == null) return;
    await callMatchedPeer(context: context, ref: ref, peerId: peerId);
  }

  void _toggleEmojiPicker() {
    final showEmoji = _showEmojiPicker;
    if (showEmoji) {
      // Hide panel first so the scaffold is not both keyboard-inset and
      // growing by the emoji panel height during the keyboard animation.
      setState(() => _showEmojiPicker = false);
      _messageFocus.requestFocus();
      return;
    }
    _messageFocus.unfocus();
    unawaited(
      Future.delayed(AppMotion.standard, () {
        if (!mounted) return;
        // User may have toggled again while the keyboard was settling.
        if (_showEmojiPicker) return;
        if (_messageFocus.hasFocus) return;
        setState(() => _showEmojiPicker = true);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    _listenForNewMatch();
    final messagesState = ref.watch(
      messagesControllerProvider(widget.conversationId),
    );
    final visits = ref.watch(visitsProvider);
    final fetchedConversation = _readsConversation
        ? ref.watch(conversationProvider(widget.conversationId))
        : null;
    final locale = AppLocalizations.of(context);
    final conversation = fetchedConversation?.valueOrNull ?? _conversation;
    final currentUserId =
        ref.watch(
          bootstrapControllerProvider.select((s) => s.valueOrNull?.profile.id),
        ) ??
        -1;
    final hasSentFirstMessage = messagesState.displayMessages.any(
      (m) => m.senderId == currentUserId,
    );

    final closed = conversation?.isClosed ?? false;
    final showEmoji = _showEmojiPicker && !closed;
    final isUploadingPhoto = _isUploadingPhoto;

    if (conversation == null && fetchedConversation != null) {
      // Loading and error keep a Back button.
      if (fetchedConversation.isLoading) {
        return const FlatmatesScreen(
          appBar: FlatmatesHeader.backTitle(title: ''),
          body: FlatmatesSkeleton.chatMessages(),
        );
      }
      if (fetchedConversation.hasError) {
        return FlatmatesScreen(
          appBar: const FlatmatesHeader.backTitle(title: ''),
          body: FlatmatesErrorState(
            message: locale.errorUnknown,
            onRetry: () =>
                ref.invalidate(conversationProvider(widget.conversationId)),
          ),
        );
      }
    }
    // The menu actions and the Q&A sheet read what is on screen.
    _conversation = conversation;

    return FlatmatesScreen(
      appBar: ChatAppBar(
        conversation: conversation,
        avatarLink: _avatarLink,
        onBlock: _blockUser,
        onReport: _reportUser,
        onUnmatch: _unmatch,
        onCall: conversation?.canCall ?? false ? _handleCall : null,
        onScheduleVisit: closed ? null : _scheduleVisit,
        onPeerTap: conversation == null
            ? null
            : () => context.push(
                '/user-profile/${conversation.peer.id}',
                extra: conversation,
              ),
      ),
      body: Column(
        children: [
          // Hidden while typing (keyboard or emoji picker) so it cannot
          // squeeze the message list off a small screen.
          if ((conversation?.qna?.hasAnyAnswers ?? false) &&
              conversation != null &&
              !showEmoji &&
              MediaQuery.viewInsetsOf(context).bottom == 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screen,
                AppSpacing.md,
                AppSpacing.screen,
                0,
              ),
              child: ChatQnAAnswersCard(
                qna: conversation.qna!,
                peerName: conversation.peer.fullName,
                onAnswer: closed ? null : _showQnABottomSheet,
                startExpanded:
                    !messagesState.isLoading &&
                    messagesState.displayMessages.isEmpty,
              ),
            ),
          if (!hasSentFirstMessage && _asksQnA(conversation))
            ChatQnANudgeCard(onTap: _showQnABottomSheet),
          Expanded(
            // Pull down to fetch the latest messages and the status of the chat
            // if realtime missed any.
            child: RefreshIndicator(
              color: AppSemanticColors.clayFor(Theme.of(context).brightness),
              onRefresh: () {
                _rereadConversation();
                return ref
                    .read(
                      messagesControllerProvider(
                        widget.conversationId,
                      ).notifier,
                    )
                    .refetchLatest();
              },
              child: MessageList(
                messagesState: messagesState,
                currentUserId: currentUserId,
                conversation: conversation,
                visitsAsync: visits,
                conversationId: widget.conversationId,
                onConfirmVisit: (visit) => confirmVisitFromChat(
                  context: context,
                  ref: ref,
                  visit: visit,
                ),
                onRescheduleVisit: (visit) => rescheduleVisitFromChat(
                  context: context,
                  ref: ref,
                  visit: visit,
                ),
              ),
            ),
          ),
          // Suggested messages sit ABOVE the input bar so they're close to the
          // composer. QnA nudge stays near the top (contextual match banner).
          if (!hasSentFirstMessage && !closed)
            ChatIcebreakerRow(
              icebreakers: _icebreakers,
              onSelected: (prompt) {
                _messageController.text = prompt;
                _sendDebouncer.run(_sendMessage);
              },
            ),
          if (closed)
            const ChatClosedNotice(key: Key('chat_closed_notice'))
          else
            ChatInputArea(
              controller: _messageController,
              focusNode: _messageFocus,
              showEmoji: showEmoji,
              onToggleEmoji: _toggleEmojiPicker,
              onSend: _sendMessage,
              onPickPhoto: () => sendPhotoFromChat(
                context: context,
                ref: ref,
                conversationId: widget.conversationId,
                isUploading: () => _isUploadingPhoto,
                setUploading: (v) {
                  // sendPhotoFromChat may call this from a finally after the
                  // route has been popped — never setState on a disposed State.
                  if (!mounted) return;
                  setState(() => _isUploadingPhoto = v);
                },
                onSuccess: _modeTooltip.remove,
                onSendFailed: _rereadConversation,
              ),
              isSending: messagesState.isSending,
              isUploadingPhoto: isUploadingPhoto,
            ),
          if (showEmoji)
            SafeArea(
              top: false,
              child: EmojiPicker(
                textEditingController: _messageController,
                config: chatEmojiPickerConfig(context),
              ),
            ),
        ],
      ),
    );
  }
}
