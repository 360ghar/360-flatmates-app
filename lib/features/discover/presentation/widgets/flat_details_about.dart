import 'package:flutter/material.dart';

import '../../../../core/theme/app_semantic_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../../shared/presentation/components.dart';
import '../../domain/property_listing.dart';
import 'flat_details_facts.dart';

class FlatDetailsAbout extends StatefulWidget {
  const FlatDetailsAbout({required this.listing, super.key});

  final PropertyListing listing;

  @override
  State<FlatDetailsAbout> createState() => _FlatDetailsAboutState();
}

class _FlatDetailsAboutState extends State<FlatDetailsAbout> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final locale = AppLocalizations.of(context);
    final l = widget.listing;
    final desc = l.description?.trim();
    final isLong = (desc?.length ?? 0) > 120;

    return Padding(
      // Trailing inset clears the Duo's right-edge status bar; the page body
      // is not wrapped in a SafeArea so the carousel above can stay full-bleed.
      padding: EdgeInsets.only(
        left: AppSpacing.screen,
        right: AppSpacing.screen + MediaQuery.paddingOf(context).right,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FlatmatesSectionHeader(title: locale.aboutThisFlatSection),
          const SizedBox(height: AppSpacing.sm),
          if (desc != null && desc.isNotEmpty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  desc,
                  maxLines: _expanded ? null : 3,
                  overflow: _expanded
                      ? TextOverflow.visible
                      : TextOverflow.ellipsis,
                  // Long-form text: the body role (16/24).
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: AppSemanticColors.textSecondaryFor(theme.brightness),
                  ),
                ),
                if (isLong)
                  Semantics(
                    expanded: _expanded,
                    child: FlatmatesButton.tertiary(
                      label: _expanded
                          ? locale.showLessCta
                          : locale.readMoreCta,
                      onPressed: () => setState(() => _expanded = !_expanded),
                    ),
                  ),
              ],
            )
          else
            Text(
              locale.noDescriptionAvailable,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppSemanticColors.textSecondaryFor(theme.brightness),
              ),
            ),
          const SizedBox(height: AppSpacing.screen),
          FlatDetailsAmenities(listing: l),
        ],
      ),
    );
  }
}
