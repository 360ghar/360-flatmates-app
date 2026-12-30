import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../core/compatibility/compatibility_engine.dart';
import '../../../../core/compatibility/compatibility_ring.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_semantic_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../../shared/presentation/components.dart';
import '../../discover_repository.dart';
import 'flat_details_carousel.dart';
import 'flat_details_costs.dart';
import 'flat_details_facts.dart';

class FlatDetailsHeader extends StatelessWidget {
  const FlatDetailsHeader({
    required this.listing,
    required this.currentIndex,
    required this.onPageChanged,
    required this.onBack,
    required this.onShare,
    this.onFavorite,
    this.isFavorite = false,
    this.onOwnerTap,
    this.onImageTap,
    this.matchPercentage,
    super.key,
  });

  final PropertyListing listing;
  final int currentIndex;
  final ValueChanged<int> onPageChanged;
  final VoidCallback onBack;
  final VoidCallback onShare;

  /// Null hides the heart (for example on the viewer's own listing).
  final VoidCallback? onFavorite;
  final bool isFavorite;
  final VoidCallback? onOwnerTap;
  final VoidCallback? onImageTap;
  final double? matchPercentage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final locale = AppLocalizations.of(context);
    final l = listing;
    final images = l.imageUrls;

    // Content sheet overlaps the carousel bottom by this much, giving the
    // "sheet over hero" look with rounded top corners.
    const sheetOverlap = 20.0;

    // The carousel is full-bleed; the sheet over it is not. Everything in the
    // sheet clears the Duo's right-edge status bar.
    final safeAreaRight = MediaQuery.paddingOf(context).right;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FlatDetailsCarousel(
          images: images,
          currentIndex: currentIndex,
          onPageChanged: onPageChanged,
          onBack: onBack,
          onShare: onShare,
          onFavorite: onFavorite,
          isFavorite: isFavorite,
          onImageTap: onImageTap,
          heroTagPrefix: 'flat-gallery-${l.id}',
          bottomInset: sheetOverlap,
        ),

        Transform.translate(
          offset: const Offset(0, -sheetOverlap),
          child: Container(
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(
              AppSpacing.screen,
              AppSpacing.lg,
              AppSpacing.screen + safeAreaRight,
              0,
            ),
            decoration: BoxDecoration(
              color: theme.scaffoldBackgroundColor,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(AppRadius.card),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (l.isLive)
                      Text(
                        locale.liveBadge,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: AppSemanticColors.pineFor(theme.brightness),
                        ),
                      ),
                    // The date wraps beside the status on a narrow phone.
                    if (l.createdAt != null) ...[
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          '${locale.postedOnLabel} ${DateFormat.yMMMd(locale.localeName).format(l.createdAt!.toLocal())}',
                          textAlign: TextAlign.end,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppSemanticColors.textTertiaryFor(
                              theme.brightness,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),

                // h2 display role (Gambarino), at most two lines.
                Text(
                  l.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.headlineMedium,
                ),
                const SizedBox(height: AppSpacing.sm),

                FlatmatesPriceText.hero(
                  amount: l.monthlyRent.round(),
                  period: AppLocalizations.of(context).perMonthSuffix,
                  color: AppSemanticColors.textPrimaryFor(theme.brightness),
                ),
                const SizedBox(height: AppSpacing.sm),

                Row(
                  children: [
                    Icon(
                      Icons.location_on_outlined,
                      size: 18,
                      color: AppSemanticColors.textSecondaryFor(
                        theme.brightness,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Flexible(
                      child: Text(
                        [l.locality, l.city].whereType<String>().join(', '),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: AppSemanticColors.textSecondaryFor(
                            theme.brightness,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),

                FlatDetailsFacts(listing: l),
                const SizedBox(height: AppSpacing.screen),
                FlatDetailsCosts(listing: l),
                _OwnerCard(
                  ownerName: l.ownerName,
                  onTap: onOwnerTap,
                  matchPercentage: matchPercentage,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _OwnerCard extends StatelessWidget {
  const _OwnerCard({required this.ownerName, this.onTap, this.matchPercentage});

  final String? ownerName;
  final VoidCallback? onTap;
  final double? matchPercentage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final locale = AppLocalizations.of(context);
    final name = ownerName ?? locale.ownerFallbackName;
    final matchPercentage = shownScore(this.matchPercentage);

    return FlatmatesCard(
      padding: AppSpacing.edgeMd,
      onTap: onTap,
      child: Row(
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (matchPercentage != null)
                Stack(
                  alignment: Alignment.center,
                  children: [
                    CompatibilityRing(
                      percentage: matchPercentage,
                      size: 52,
                      strokeWidth: 3,
                    ),
                    FlatmatesAvatar(name: name, size: 40),
                  ],
                )
              else
                FlatmatesAvatar(name: name, size: 40),
              // Match pill sits under the ring, matching owner profile layout.
              if (matchPercentage != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xxs,
                  ),
                  decoration: BoxDecoration(
                    color: compatibilityScoreColor(
                      matchPercentage,
                      brightness: theme.brightness,
                    ).withValues(alpha: 0.12),
                    borderRadius: AppRadius.mdBorder,
                  ),
                  child: Text(
                    locale.percentMatch(matchPercentage.round()),
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: compatibilityScoreColor(
                        matchPercentage,
                        brightness: theme.brightness,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  locale.listedByLabel(name),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: AppSemanticColors.textTertiaryFor(theme.brightness),
          ),
        ],
      ),
    );
  }
}
