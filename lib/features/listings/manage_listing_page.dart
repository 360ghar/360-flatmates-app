import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/deep_links/deep_link_service.dart';
import '../../core/errors/app_failure.dart';
import '../../core/errors/l10n_bridge.dart';
import '../../core/theme/theme.dart';
import '../../l10n/gen/app_localizations.dart';
import '../discover/domain/property_listing.dart';
import '../shared/presentation/components.dart';
import 'application/manage_listings_actions_controller.dart';
import 'domain/listing_status.dart';
import 'my_listings_controller.dart';
import 'presentation/widgets/manage_listing_card.dart';
import 'presentation/widgets/manage_stats_widgets.dart';

class ManageListingPage extends ConsumerStatefulWidget {
  const ManageListingPage({super.key});

  @override
  ConsumerState<ManageListingPage> createState() => _ManageListingPageState();
}

class _ManageListingPageState extends ConsumerState<ManageListingPage> {
  final _scrollController = ScrollController();

  /// 'active', 'draft', or 'expired'
  String _manageTab = 'active';

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Always refresh from network+cache on open so a listing created seconds
      // earlier is not stuck behind a stale empty controller snapshot.
      unawaited(ref.read(myListingsListControllerProvider.notifier).refresh());
    });
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  /// Triggers a load-more when the user scrolls near the bottom of the
  /// listing list. Backed by cursor pagination in
  /// [MyListingsController].
  void _onScroll() {
    if (!_scrollController.hasClients) return;
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 240) {
      Future.microtask(() {
        if (!mounted) return;
        ref.read(myListingsListControllerProvider.notifier).loadMore();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final listingsState = ref.watch(myListingsListControllerProvider);
    final status = _manageTab;
    final actionsState = ref.watch(manageListingsActionsControllerProvider);
    final locale = AppLocalizations.of(context);
    final theme = Theme.of(context);

    final items = listingsState.valueOrNull?.items ?? const <PropertyListing>[];

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screen,
        AppSpacing.md,
        AppSpacing.screen,
        AppSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            locale.manageListingsTitle,
            style: theme.textTheme.headlineLarge,
          ),
          const SizedBox(height: AppSpacing.md),
          FlatmatesButton(
            key: const Key('manage_new_listing_button'),
            label: locale.postListingTitle,
            onPressed: () => context.push('/post/new'),
            icon: Icons.add,
            fullWidth: true,
          ),
          const SizedBox(height: AppSpacing.md),
          FlatmatesSegmentedControl<String>(
            segments: [
              (
                'active',
                locale.labelWithCount(
                  locale.activeStatus,
                  _countForTab(items, 'active'),
                ),
                null,
              ),
              (
                'draft',
                locale.labelWithCount(
                  locale.draftStatus,
                  _countForTab(items, 'draft'),
                ),
                null,
              ),
              (
                'expired',
                locale.labelWithCount(
                  locale.expiredStatus,
                  _countForTab(items, 'expired'),
                ),
                null,
              ),
            ],
            selected: status,
            onChanged: (v) => setState(() => _manageTab = v),
          ),
        ],
      ),
    );

    return FlatmatesScreen(
      appBar: FlatmatesHeader.logo(
        // A push tap opens this page with nothing below it.
        onBack: () =>
            context.canPop() ? context.pop() : context.go('/discover'),
        actions: [
          FlatmatesChromeIconButton(
            onPressed: () => context.push('/notifications'),
            icon: Icons.notifications_outlined,
            tooltip: locale.notificationsTooltip,
          ),
          FlatmatesChromeIconButton(
            onPressed: () => context.go('/chats'),
            icon: Icons.chat_bubble_outline,
            tooltip: locale.chatTooltip,
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: listingsState.when(
            data: (state) {
              if (items.isEmpty && !state.hasMore) {
                return _withHeader(
                  header,
                  FlatmatesEmptyState(
                    icon: Icons.add_home_outlined,
                    title: locale.emptyListings,
                    ctaLabel: locale.postListingTitle,
                    onCtaTap: () => context.push('/post/new'),
                  ),
                );
              }

              final myListings = items
                  .where((listing) => listingMatchesTab(listing, status))
                  .toList();

              if (myListings.isEmpty) {
                return _withHeader(
                  header,
                  FlatmatesEmptyState(
                    icon: Icons.add_home_outlined,
                    title: status == 'active'
                        ? locale.activeListingsLabel
                        : status == 'draft'
                        ? locale.draftsLabel
                        : locale.expiredLabel,
                  ),
                );
              }

              // The header is the first list item, so at large text sizes it
              // scrolls away instead of leaving no room for the listings.
              return RefreshIndicator(
                onRefresh: () async {
                  await ref
                      .read(myListingsListControllerProvider.notifier)
                      .refresh();
                },
                child: ListView.builder(
                  controller: _scrollController,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.only(
                    bottom: AppSpacing.xl + AppSpacing.md,
                  ),
                  itemCount: 1 + myListings.length + (state.hasMore ? 1 : 0),
                  itemBuilder: (context, i) {
                    if (i == 0) return header;
                    final index = i - 1;
                    if (index >= myListings.length) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpacing.lg,
                        ),
                        child: Center(
                          child: state.isLoadingMore
                              ? const SizedBox.square(
                                  dimension: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : FlatmatesButton.tertiary(
                                  label: locale.loadMoreCta,
                                  icon: Icons.expand_more_rounded,
                                  onPressed: () => ref
                                      .read(
                                        myListingsListControllerProvider
                                            .notifier,
                                      )
                                      .loadMore(),
                                ),
                        ),
                      );
                    }
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.screen,
                      ),
                      child: Builder(
                        builder: (context) {
                          final listing = myListings[index];
                          final statusKey = listingStatus(listing);
                          final isPaused = actionsState.isPaused(
                            listing.id,
                            fromListing: statusKey == 'paused',
                          );
                          return Padding(
                            padding: const EdgeInsets.only(
                              bottom: AppSpacing.md,
                            ),
                            child: ManageListingCard(
                              listing: listing,
                              status: isPaused ? 'paused' : statusKey,
                              isPaused: isPaused,
                              isPausing: actionsState.isPausing(listing.id),
                              onTogglePause: (listingId, currentlyPaused) =>
                                  _togglePause(
                                    context,
                                    listingId,
                                    currentlyPaused,
                                  ),
                              onShare: () => Share.share(
                                '${locale.shareListingText(listing.title, FlatmatesPriceText.groupTyped(listing.monthlyRent.toStringAsFixed(0)), listing.locality ?? listing.city ?? '')}\n${DeepLinkService.listingUrl(listing.id)}',
                              ),
                              onCopyLink: () => _copyLink(context, listing.id),
                              onEdit: () => context.push(
                                '/post/new?listingId=${listing.id}',
                              ),
                              onViewStats: () =>
                                  _showStatsBottomSheet(context, listing),
                              onReview: () {
                                // Pass the listing as seed so under-review
                                // doesn't depend on GET for pending posts.
                                context.push(
                                  '/listing-review/${listing.id}',
                                  extra: listing,
                                );
                              },
                              onRenew: () => context.push(
                                '/post/new?listingId=${listing.id}',
                              ),
                              theme: theme,
                              locale: locale,
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
              );
            },
            loading: () =>
                _withHeader(header, const FlatmatesSkeleton.manageListings()),
            error: (e, _) => _withHeader(
              header,
              FlatmatesErrorState(
                message: locale.couldNotLoadListings,
                onRetry: () => ref
                    .read(myListingsListControllerProvider.notifier)
                    .refresh(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// [header] above [content] for the non-list states.
  Widget _withHeader(Widget header, Widget content) => Column(
    children: [
      header,
      Expanded(child: content),
    ],
  );

  int _countForTab(List<PropertyListing> listings, String tab) {
    return listings.where((listing) => listingMatchesTab(listing, tab)).length;
  }

  Future<void> _copyLink(BuildContext context, int listingId) async {
    final locale = AppLocalizations.of(context);
    await Clipboard.setData(
      ClipboardData(text: DeepLinkService.listingUrl(listingId)),
    );
    if (!context.mounted) return;
    FlatmatesToast.success(context, locale.linkCopiedToast);
  }

  void _showStatsBottomSheet(BuildContext context, PropertyListing listing) {
    final theme = Theme.of(context);
    final locale = AppLocalizations.of(context);
    FlatmatesBottomSheet.show(
      context: context,
      title: listing.title,
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            StatDialogRow(
              icon: Icons.visibility_outlined,
              label: locale.viewsStatLabel,
              value: compactCount(listing.viewCount),
              theme: theme,
            ),
            const SizedBox(height: AppSpacing.md),
            StatDialogRow(
              icon: Icons.favorite_outline,
              label: locale.likesStatLabel,
              value: compactCount(listing.likeCount),
              theme: theme,
            ),
            const SizedBox(height: AppSpacing.md),
            StatDialogRow(
              icon: Icons.handshake_outlined,
              label: locale.matchesStatLabel,
              value: compactCount(listing.interestCount),
              theme: theme,
            ),
            const SizedBox(height: AppSpacing.lg),
            FlatmatesButton(
              label: locale.closeCta,
              onPressed: () => Navigator.pop(sheetContext),
              fullWidth: true,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _togglePause(
    BuildContext context,
    int listingId,
    bool currentlyPaused,
  ) async {
    final locale = AppLocalizations.of(context);
    try {
      await ref
          .read(manageListingsActionsControllerProvider.notifier)
          .togglePause(listingId, currentlyPaused: currentlyPaused);
      if (!context.mounted) return;
      FlatmatesToast.success(
        context,
        currentlyPaused ? locale.listingResumed : locale.listingPaused,
      );
    } catch (e) {
      if (!context.mounted) return;
      // 409 LISTING_STATUS_CONFLICT (an owner can resume only a listing that
      // is paused and not waiting for review) has its own copy by code.
      final msg = e is AppFailure
          ? e.userMessage(locale.toUserMessageL10n())
          : locale.failedToUpdateListingStatus;
      FlatmatesToast.error(context, msg);
      // The list may show a stale state: reload it in place, so a failed
      // reload keeps the rows on screen.
      unawaited(ref.read(myListingsListControllerProvider.notifier).refresh());
    }
  }
}
