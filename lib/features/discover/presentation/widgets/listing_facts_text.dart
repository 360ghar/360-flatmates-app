import 'package:flutter/material.dart';

import '../../../../core/theme/app_semantic_colors.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../../shared/presentation/flatmates_labels.dart';
import '../../domain/property_listing.dart';

/// The facts of a listing card as one muted line: "3 Bed · 2 Bath · 1250 sqft ·
/// Furnished".
/// Who may live there is shown only when it is a limit, as tonal text.
class ListingFactsText extends StatelessWidget {
  const ListingFactsText({required this.item, super.key});

  final PropertyListing item;

  @override
  Widget build(BuildContext context) {
    final locale = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final furnishing = item.furnishing;
    final facts = [
      if (item.bedrooms != null) locale.homeBedsValue(item.bedrooms!),
      if (item.bathrooms != null) locale.homeBathsValue(item.bathrooms!),
      if (item.areaSqft != null) locale.sqftLabel(item.areaSqft!.round()),
      if (furnishing != null)
        localizedFlatmatesFeatureLabel(locale, furnishing),
    ].join(' · ');
    final limit = switch (item.genderPreference) {
      'male' => locale.genderSuffixMaleOnly,
      'female' => locale.genderSuffixFemaleOnly,
      _ => null,
    };
    if (facts.isEmpty && limit == null) return const SizedBox.shrink();

    return Text.rich(
      TextSpan(
        text: facts,
        children: [
          if (limit != null) ...[
            if (facts.isNotEmpty) const TextSpan(text: ' · '),
            TextSpan(
              text: limit,
              style: TextStyle(
                color: AppSemanticColors.warningInkFor(theme.brightness),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
      style: theme.textTheme.bodySmall?.copyWith(
        color: AppSemanticColors.textSecondaryFor(theme.brightness),
      ),
    );
  }
}
