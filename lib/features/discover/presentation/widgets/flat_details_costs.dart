import 'package:flutter/material.dart';

import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_semantic_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../../shared/presentation/components.dart';
import '../../domain/property_listing.dart';

/// Costs breakdown with an accentSoft total card + line items.
///
/// Shows the estimated monthly total (rent + maintenance) in a prominent
/// accent-tinted card, followed by individual line items for rent, deposit,
/// and maintenance.
class FlatDetailsCosts extends StatelessWidget {
  const FlatDetailsCosts({required this.listing, super.key});

  final PropertyListing listing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final locale = AppLocalizations.of(context);
    final l = listing;
    final hasDeposit = l.securityDeposit != null && l.securityDeposit! > 0;
    final hasMaintenance =
        l.maintenanceCharges != null && l.maintenanceCharges! > 0;

    if (!hasDeposit && !hasMaintenance) return const SizedBox.shrink();

    final totalMonthly = l.monthlyRent + (l.maintenanceCharges ?? 0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FlatmatesSectionHeader(title: locale.costsBreakdownSectionTitle),
        const SizedBox(height: AppSpacing.sm),

        // Total/month — accentSoft card with large accent-coloured amount.
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: AppSemanticColors.coralSoftFor(theme.brightness),
            borderRadius: AppRadius.mdBorder,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text(
                  '${locale.estimatedTotalLabel} · ${locale.perMonthSuffix}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppSemanticColors.textSecondaryFor(theme.brightness),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(
                FlatmatesPriceText.formatRupee(totalMonthly.round()),
                style: theme.textTheme.titleLarge?.copyWith(
                  color: AppSemanticColors.clayInkFor(theme.brightness),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),

        // Line items
        _CostLineItem(
          label: locale.monthlyRentRow,
          value: FlatmatesPriceText.formatRupee(l.monthlyRent.round()),
        ),
        if (hasDeposit)
          _CostLineItem(
            label: locale.securityDepositRow,
            value: FlatmatesPriceText.formatRupee(l.securityDeposit!.round()),
          ),
        if (hasMaintenance)
          _CostLineItem(
            label: locale.maintenanceRow,
            value:
                '${FlatmatesPriceText.formatRupee(l.maintenanceCharges!.round())} ${locale.perMonthSuffix}',
          ),
        const SizedBox(height: AppSpacing.screen),
      ],
    );
  }
}

class _CostLineItem extends StatelessWidget {
  const _CostLineItem({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Flexible so a long localized label (e.g. Hindi "सिक्योरिटी डिपॉज़िट")
          // wraps instead of overflowing against an intrinsic 7-digit value.
          Flexible(
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 13,
                color: AppSemanticColors.textSecondaryFor(theme.brightness),
              ),
            ),
          ),
          Text(
            value,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppSemanticColors.textPrimaryFor(theme.brightness),
            ),
          ),
        ],
      ),
    );
  }
}
