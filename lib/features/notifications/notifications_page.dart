import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors/app_failure.dart';
import '../../core/errors/l10n_bridge.dart';
import '../../core/theme/app_semantic_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../core/utils/cursor_list_controller.dart';
import '../shared/presentation/flatmates_async_view.dart';
import '../shared/presentation/flatmates_chrome_icon_button.dart';
import '../shared/presentation/flatmates_empty_state.dart';
import '../shared/presentation/flatmates_header.dart';
import '../shared/presentation/flatmates_screen.dart';
import '../shared/presentation/flatmates_skeleton.dart';
import '../shared/presentation/flatmates_toast.dart';
import '../shared/presentation/flatmates_ui.dart';
import 'application/notifications_actions_controller.dart';
import 'notification_route_resolver.dart';
import 'notifications_list_controller.dart';
import 'notifications_repository.dart';

class NotificationsPage extends ConsumerStatefulWidget {
  const NotificationsPage({super.key});

  @override
  ConsumerState<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends ConsumerState<NotificationsPage> {
  final _scrollController = ScrollController();

  /// Notification ids whose tap action (markRead → navigate) is in flight.
  /// Guards against double navigation on a fast double-tap: markRead is
  /// awaited before the push, leaving a window for a second tap.
  final _pendingTapIds = <String>{};

  @override
  void initState() {
    super.initState();
    // The list controller loads itself on first build.
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  /// Triggers an older-page load when the user scrolls near the bottom of
  /// the list. Backed by cursor pagination in
  /// [NotificationsListController].
  void _onScroll() {
    if (!_scrollController.hasClients) return;
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 240) {
      Future.microtask(() {
        if (!mounted) return;
        ref.read(notificationsListControllerProvider.notifier).loadMore();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final notificationsState = ref.watch(notificationsListControllerProvider);
    final locale = AppLocalizations.of(context);

    final theme = Theme.of(context);
    final listHubBg = AppSemanticColors.secondarySurfaceFor(theme.brightness);

    // The server counts every page; the rows on screen cover the gap before
    // the count answers (or when it fails).
    final unreadCount = ref.watch(notificationsUnreadCountProvider).valueOrNull;
    final hasUnread =
        (unreadCount ?? 0) > 0 ||
        (notificationsState.valueOrNull?.items.any((n) => !n.isRead) ?? false);

    return FlatmatesScreen(
      backgroundColor: listHubBg,
      appBar: FlatmatesHeader.backTitle(
        title: locale.notificationsTitle,
        actions: [
          FlatmatesChromeIconButton(
            key: const Key('notification_mark_all_read'),
            // Disabled when there is nothing to mark.
            onPressed: !hasUnread
                ? null
                : () async {
                    try {
                      await ref
                          .read(notificationsActionsControllerProvider)
                          .markAllRead();
                    } catch (e) {
                      debugPrint('NotificationsPage.markAllRead: $e');
                      if (context.mounted) {
                        final msg = e is AppFailure
                            ? e.userMessage(locale.toUserMessageL10n())
                            : locale.errorUnknown;
                        FlatmatesToast.error(context, msg);
                      }
                    }
                  },
            icon: Icons.check_circle_outline,
            tooltip: locale.markAllRead,
          ),
        ],
      ),
      body: FlatmatesAsyncView<CursorListState<NotificationModel>>(
        value: notificationsState,
        loading: const FlatmatesSkeleton.notificationList(),
        isEmpty: (state) => state.items.isEmpty,
        empty: FlatmatesEmptyState(
          title: locale.notificationEmpty,
          subtitle: locale.notificationsEmptySubtitle,
          icon: Icons.notifications_none_rounded,
        ),
        onRetry: () =>
            ref.read(notificationsListControllerProvider.notifier).refresh(),
        data: (state) {
          return RefreshIndicator(
            onRefresh: () async {
              await ref
                  .read(notificationsListControllerProvider.notifier)
                  .refresh();
            },
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              itemCount: state.items.length + (state.hasMore ? 1 : 0),
              itemBuilder: (context, index) {
                if (index >= state.items.length) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.lg,
                    ),
                    child: Center(
                      child: state.isLoadingMore
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : FlatmatesButton.tertiary(
                              label: locale.loadMoreCta,
                              icon: Icons.expand_more_rounded,
                              onPressed: () => ref
                                  .read(
                                    notificationsListControllerProvider
                                        .notifier,
                                  )
                                  .loadMore(),
                            ),
                    ),
                  );
                }
                final notification = state.items[index];
                return FlatmatesNotificationCard(
                  title: notification.title,
                  body: notification.body,
                  time: messageTimestamp(locale, notification.createdAt),
                  icon: _iconForType(notification.type),
                  iconColor: _iconColorForType(
                    notification.type,
                    Theme.of(context).brightness,
                  ),
                  isRead: notification.isRead,
                  unreadLabel: locale.notificationUnreadLabel,
                  onTap: () =>
                      unawaited(_handleTap(context, ref, notification)),
                );
              },
            ),
          );
        },
      ),
    );
  }

  Future<void> _handleTap(
    BuildContext context,
    WidgetRef ref,
    NotificationModel notification,
  ) async {
    if (!_pendingTapIds.add(notification.id)) return;
    try {
      final locale = AppLocalizations.of(context);
      if (!notification.isRead) {
        try {
          await ref
              .read(notificationsActionsControllerProvider)
              .markRead(notification.id);
        } catch (e) {
          debugPrint('NotificationsPage._handleTap markRead: $e');
          if (context.mounted) {
            final msg = e is AppFailure
                ? e.userMessage(locale.toUserMessageL10n())
                : locale.errorUnknown;
            FlatmatesToast.error(context, msg);
          }
        }
      }

      if (!context.mounted) return;

      final resolvedRoute = resolveNotificationRoute(
        route: notification.route,
        type: notification.type,
        referenceId: notification.referenceId,
      );

      if (resolvedRoute != null) {
        if (resolvedRoute.startsWith('/chats/') ||
            resolvedRoute.startsWith('/flat-details/') ||
            resolvedRoute == '/manage-listings') {
          unawaited(context.push(resolvedRoute));
        } else {
          context.go(resolvedRoute);
        }
      } else if (context.mounted) {
        FlatmatesToast.info(context, locale.notificationNoAction);
      }
    } finally {
      _pendingTapIds.remove(notification.id);
    }
  }

  IconData _iconForType(String type) {
    switch (type) {
      case 'new_match':
      case 'flatmate_new_match':
        return Icons.favorite_rounded;
      case 'new_message':
      case 'flatmate_new_message':
        return Icons.chat_bubble_outline;
      case 'listing_approved':
      case 'flatmate_listing_approved':
        return Icons.verified_outlined;
      case 'visit_scheduled':
      case 'flatmate_visit_scheduled':
        return Icons.event_outlined;
      case 'visit_confirmed':
      case 'flatmate_visit_confirmed':
        return Icons.calendar_month;
      default:
        return Icons.notifications_rounded;
    }
  }

  /// Pine for messages and confirmations, clay for everything else.
  Color _iconColorForType(String type, Brightness brightness) {
    switch (type) {
      case 'new_message':
      case 'flatmate_new_message':
      case 'listing_approved':
      case 'flatmate_listing_approved':
      case 'visit_confirmed':
      case 'flatmate_visit_confirmed':
        return AppSemanticColors.pineFor(brightness);
      default:
        return AppSemanticColors.clayFor(brightness);
    }
  }
}
