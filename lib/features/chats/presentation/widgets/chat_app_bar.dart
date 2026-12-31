import 'package:flutter/material.dart';
import 'package:flatmates_app/core/theme/app_semantic_colors.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../../shared/presentation/flatmates_bottom_sheet.dart';
import '../../../shared/presentation/flatmates_chrome_icon_button.dart';
import '../../../shared/presentation/flatmates_ui.dart';
import '../../chats_repository.dart';

class ChatAppBar extends StatelessWidget implements PreferredSizeWidget {
  const ChatAppBar({
    required this.conversation,
    this.avatarLink,
    required this.onBlock,
    required this.onReport,
    required this.onUnmatch,
    this.onCall,
    this.onScheduleVisit,
    this.onPeerTap,
    super.key,
  });

  final ConversationSummaryModel? conversation;

  /// Shared with the floating mode tooltip so its tail points at this avatar.
  /// Optional — defaults to an unlinked [LayerLink] when no tooltip is used.
  final LayerLink? avatarLink;
  final VoidCallback onBlock;
  final VoidCallback onReport;
  final VoidCallback onUnmatch;

  /// Null hides the call button: only an open match has a phone to call.
  final VoidCallback? onCall;

  /// Null hides the button: a closed chat takes no visit.
  final VoidCallback? onScheduleVisit;
  final VoidCallback? onPeerTap;

  static const double toolbarHeight = 64;

  @override
  Size get preferredSize => const Size.fromHeight(toolbarHeight);

  void _showChatMenu(BuildContext context) {
    final locale = AppLocalizations.of(context);
    FlatmatesBottomSheet.show(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.flag_outlined),
              title: Text(locale.reportCta),
              onTap: () {
                Navigator.pop(ctx);
                onReport();
              },
            ),
            // Without a match the server answers "Match not found".
            if (conversation?.matchedAt != null)
              ListTile(
                leading: const Icon(Icons.link_off_outlined),
                title: Text(locale.unmatchCta),
                onTap: () {
                  Navigator.pop(ctx);
                  onUnmatch();
                },
              ),
            ListTile(
              leading: Icon(
                Icons.block_outlined,
                color: AppSemanticColors.dangerFor(
                  Theme.of(context).brightness,
                ),
              ),
              title: Text(
                locale.blockCta,
                style: TextStyle(
                  color: AppSemanticColors.dangerFor(
                    Theme.of(context).brightness,
                  ),
                ),
              ),
              onTap: () {
                Navigator.pop(ctx);
                onBlock();
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final locale = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final hairline = AppSemanticColors.hairlineFor(brightness);

    return AppBar(
      toolbarHeight: toolbarHeight,
      titleSpacing: 0,
      // 60, not 56: the leading padding (8) and the icon button's own
      // horizontal padding (2 + 2) come out of the slot, so the back button
      // only keeps its 48 dp target at 60.
      leadingWidth: 60,
      automaticallyImplyLeading: false,
      leading: Padding(
        padding: const EdgeInsets.only(left: AppSpacing.sm),
        child: FlatmatesChromeIconButton(
          key: const Key('nav_back_button'),
          icon: Icons.arrow_back_rounded,
          onPressed: () => context.pop(),
          tooltip: locale.backCta,
        ),
      ),
      title: Semantics(
        button: true,
        child: GestureDetector(
          key: const Key('chat_peer_header'),
          behavior: HitTestBehavior.opaque,
          onTap: onPeerTap,
          child: Row(
            children: [
              CompositedTransformTarget(
                link: avatarLink ?? LayerLink(),
                child: FlatmatesAvatar(
                  name: conversation?.peer.fullName,
                  imageUrl: conversation?.peer.profileImageUrl,
                  size: 36,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  conversation?.peer.fullName ?? locale.chatsTitle,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontSize: AppTypography.titleMdSize,
                    fontWeight: AppTypography.titleMdWeight,
                    height: AppTypography.titleMdHeight,
                  ),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (onCall != null)
          FlatmatesChromeIconButton(
            key: const Key('chat_call_button'),
            onPressed: onCall,
            icon: Icons.call_outlined,
            tooltip: locale.callCta,
          ),
        if (onScheduleVisit != null && conversation?.contextProperty != null)
          FlatmatesChromeIconButton(
            key: const Key('chat_schedule_visit_button'),
            onPressed: onScheduleVisit,
            icon: Icons.event_available_outlined,
            tooltip: locale.scheduleVisitCta,
          ),
        FlatmatesChromeIconButton(
          key: const Key('chat_more_button'),
          onPressed: () => _showChatMenu(context),
          icon: Icons.more_vert_rounded,
          tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
        ),
        const SizedBox(width: AppSpacing.sm),
      ],
      shape: Border(bottom: BorderSide(color: hairline)),
    );
  }
}
