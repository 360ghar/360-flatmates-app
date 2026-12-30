import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors/app_failure.dart';
import '../chats/chats_repository.dart' show peerProfileProvider;
import '../../core/errors/l10n_bridge.dart';
import '../../core/theme/theme.dart';
import '../../l10n/gen/app_localizations.dart';
import '../bootstrap/bootstrap_controller.dart';
import '../shared/presentation/components.dart';
import 'application/listing_likes.dart';
import 'application/property_listing_seed_store.dart';
import 'discover_repository.dart';
import 'presentation/widgets/flat_details_actions.dart';
import 'presentation/widgets/full_screen_gallery.dart';
import 'presentation/widgets/flat_details_about.dart';
import 'presentation/widgets/flat_details_header.dart';
import 'presentation/widgets/flat_details_location.dart';
import 'presentation/widgets/flat_details_media.dart';
import 'presentation/widgets/listing_like_action.dart';
import 'presentation/widgets/staggered_card_appear.dart';
import 'share_listing_card.dart';

class FlatDetailsPage extends ConsumerStatefulWidget {
  const FlatDetailsPage({
    required this.listingId,
    this.seededListing,
    super.key,
  });

  final int listingId;

  /// Pre-loaded listing passed from the review page (or any caller that already
  /// has the data) so the initial GET /properties/{id} is skipped for pending
  /// listings when the public hide returns 404. Mirrored into
  /// [propertyListingSeedStoreProvider] so GoRouter rebuilds keep working.
  final PropertyListing? seededListing;

  @override
  ConsumerState<FlatDetailsPage> createState() => _FlatDetailsPageState();
}

class _FlatDetailsPageState extends ConsumerState<FlatDetailsPage> {
  // Ephemeral page state (setState).
  int _currentImageIndex = 0;
  bool _isContacting = false;
  bool _isScheduling = false;

  int? _conversationId;

  @override
  void initState() {
    super.initState();
    _openListing();
  }

  /// Keeps the navigation seed for router rebuilds that drop `extra`. A listing
  /// that was opened before shows its last copy at once and is read again.
  void _openListing() {
    final openedBefore = ref.exists(propertyListingProvider(widget.listingId));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final seed = widget.seededListing;
      final seeds = ref.read(propertyListingSeedStoreProvider.notifier);
      if (seed != null && seeds.get(seed.id) == null) seeds.put(seed);
      if (openedBefore) unawaited(_refetch());
    });
  }

  Future<void> _refetch() async {
    try {
      await ref
          .read(propertyListingProvider(widget.listingId).notifier)
          .refetchFromNetwork();
    } catch (e) {
      // The listing on screen stays (it can be under review).
      debugPrint('FlatDetailsPage._refetch: $e');
    }
  }

  @override
  void didUpdateWidget(covariant FlatDetailsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.listingId != widget.listingId) {
      _conversationId = null;
      // GoRouter reuses this page for /flat-details/:id, so the previous
      // listing's carousel index and in-flight contact/schedule flags must not
      // leak into the next listing.
      _currentImageIndex = 0;
      _isContacting = false;
      _isScheduling = false;
      _openListing();
    }
  }

  /// A link or a push opens this page with nothing below.
  void _back() => context.canPop() ? context.pop() : context.go('/discover');

  @override
  Widget build(BuildContext context) {
    final locale = AppLocalizations.of(context);
    final currentImageIndex = _currentImageIndex;
    final isContacting = _isContacting;
    final isScheduling = _isScheduling;
    final currentUserId = ref
        .watch(bootstrapControllerProvider)
        .valueOrNull
        ?.profile
        .id;

    // The provider is the one copy on screen, so a like made anywhere shows
    // here. The seed stands in until it has a value, and when a listing under
    // review answers 404.
    final listingState = ref.watch(propertyListingProvider(widget.listingId));
    final listing =
        listingState.valueOrNull ??
        ref.watch(
          propertyListingSeedStoreProvider.select((s) => s[widget.listingId]),
        ) ??
        widget.seededListing;
    if (listing != null) {
      return _buildContent(
        context,
        listing: listing,
        locale: locale,
        currentImageIndex: currentImageIndex,
        isContacting: isContacting,
        isScheduling: isScheduling,
        currentUserId: currentUserId,
      );
    }
    // The loaded page has its Back over the photos; these two need a header.
    final header = FlatmatesHeader.backTitle(
      title: locale.listingDetails,
      onBack: _back,
    );
    if (listingState.isLoading) {
      return FlatmatesScreen(
        appBar: header,
        body: const FlatmatesSkeleton.flatDetails(),
      );
    }
    final error = listingState.error;
    return FlatmatesScreen(
      appBar: header,
      body: FlatmatesErrorState(
        message: error is AppFailure
            ? error.userMessage(locale.toUserMessageL10n())
            : locale.couldNotLoadListing,
        onRetry: () =>
            ref.invalidate(propertyListingProvider(widget.listingId)),
      ),
    );
  }

  Widget _buildContent(
    BuildContext context, {
    required PropertyListing listing,
    required AppLocalizations locale,
    required int currentImageIndex,
    required bool isContacting,
    required bool isScheduling,
    required int? currentUserId,
  }) {
    final hasLiked = listing.liked ?? false;
    final ownerId = listing.ownerId;
    // When seed omits owner_id (sparse POST body), treat as self-owned so
    // contact/like stay disabled on the poster's own under-review preview.
    final isSelfOwned =
        currentUserId == null || ownerId == null || currentUserId == ownerId;
    final canViewOwner = ownerId != null && !isSelfOwned;
    final matchPercentage = canViewOwner
        ? (ref
                      .watch(peerProfileProvider(ownerId))
                      .valueOrNull?['match_percentage']
                  as num?)
              ?.toDouble()
        : null;

    return FlatmatesScreen(
      useSafeArea: false,
      body: Column(
        children: [
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refetch,
              child: ListView(
                padding: const EdgeInsets.only(bottom: AppSpacing.section),
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  StaggeredCardAppear(
                    index: 0,
                    child: FlatDetailsHeader(
                      listing: listing,
                      currentIndex: currentImageIndex,
                      onPageChanged: (index) =>
                          setState(() => _currentImageIndex = index),
                      onBack: _back,
                      onShare: () => _showShareSheet(listing),
                      // No heart on your own listing.
                      onFavorite: isSelfOwned
                          ? null
                          : () => _handleShortlist(listing),
                      isFavorite: hasLiked,
                      onOwnerTap: canViewOwner
                          ? () => handleOwnerTap(
                              ref: ref,
                              context: context,
                              listing: listing,
                              onContact: () => _handleContact(listing),
                              onScheduleVisit: () {
                                if (_isScheduling) {
                                  return;
                                }
                                unawaited(
                                  scheduleVisitFromDetails(
                                    ref: ref,
                                    context: context,
                                    listing: listing,
                                    listingId: widget.listingId,
                                    conversationId: _conversationId,
                                    onConversationId: (cid) =>
                                        _conversationId = cid,
                                    setScheduling: (v) {
                                      if (mounted) {
                                        setState(() => _isScheduling = v);
                                      }
                                    },
                                  ),
                                );
                              },
                            )
                          : null,
                      onImageTap: listing.imageUrls.isNotEmpty
                          ? () => _openGallery(listing.imageUrls)
                          : null,
                      matchPercentage: matchPercentage,
                    ),
                  ),
                  StaggeredCardAppear(
                    index: 1,
                    child: FlatDetailsAbout(listing: listing),
                  ),
                  StaggeredCardAppear(
                    index: 2,
                    child: FlatDetailsMedia(listing: listing),
                  ),
                  StaggeredCardAppear(
                    index: 3,
                    child: FlatDetailsLocation(
                      listing: listing,
                      onVoteSocietyTag: (tag, vote) => handleSocietyTagVote(
                        ref: ref,
                        context: context,
                        listing: listing,
                        tag: tag,
                        vote: vote,
                        listingId: widget.listingId,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          FlatmatesBottomActionBar(
            primaryButtonKey: const Key('flat_contact_button'),
            label: hasLiked ? locale.openChatCta : locale.contactCta,
            onPressed: isSelfOwned || isContacting
                ? null
                : () => _handleContact(listing),
            icon: Icons.send_rounded,
            secondaryLabel: hasLiked && !isSelfOwned
                ? locale.scheduleVisitCta
                : null,
            secondaryOnPressed: hasLiked && !isSelfOwned && !isScheduling
                ? () {
                    if (_isScheduling) {
                      return;
                    }
                    unawaited(
                      scheduleVisitFromDetails(
                        ref: ref,
                        context: context,
                        listing: listing,
                        listingId: widget.listingId,
                        conversationId: _conversationId,
                        onConversationId: (cid) => _conversationId = cid,
                        setScheduling: (v) {
                          if (mounted) {
                            setState(() => _isScheduling = v);
                          }
                        },
                      ),
                    );
                  }
                : null,
            secondaryIcon: Icons.calendar_month_outlined,
            tertiaryIcon: hasLiked
                ? Icons.favorite_rounded
                : Icons.favorite_border_rounded,
            tertiaryOnPressed: isSelfOwned
                ? null
                : () => _handleShortlist(listing),
            tertiarySelected: hasLiked,
            tertiaryLabel: hasLiked
                ? locale.unlikeListingTooltip
                : locale.likeListingTooltip,
            tertiaryButtonKey: const Key('flat_shortlist_button'),
          ),
        ],
      ),
    );
  }

  Future<void> _openGallery(List<String> images) {
    return FullScreenGallery.open(
      context: context,
      images: images,
      initialIndex: _currentImageIndex,
      heroTagPrefix: 'flat-gallery-${widget.listingId}',
    );
  }

  Future<void> _showShareSheet(PropertyListing listing) async {
    await FlatmatesBottomSheet.show<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => ShareListingCard(listing: listing),
    );
  }

  Future<void> _handleShortlist(PropertyListing listing) async {
    try {
      final result = await ref.read(listingLikesProvider).toggle(listing);
      _conversationId = result?.conversationId ?? _conversationId;
    } catch (e) {
      debugPrint('FlatDetailsPage._handleShortlist: $e');
      if (mounted) showLikeError(context, e);
    }
  }

  Future<void> _handleContact(PropertyListing listing) async {
    if (_isContacting) return;
    setState(() => _isContacting = true);

    try {
      final cid = await ref.read(listingLikesProvider).ensureLiked(listing);
      if (cid != null) _conversationId = cid;

      if (mounted && cid != null) {
        // Flat details is a root-navigator overlay above the stateful shell.
        // Replace it while activating the existing Chats branch; pushing a
        // second shell can reserve duplicate page keys and lock navigation.
        context.go('/chats/$cid');
      } else if (mounted) {
        FlatmatesToast.info(
          context,
          AppLocalizations.of(context).contactRequestSent,
        );
      }
    } catch (e) {
      debugPrint('FlatDetailsPage._handleContact: $e');
      if (mounted) showLikeError(context, e);
    }

    if (mounted) setState(() => _isContacting = false);
  }
}
