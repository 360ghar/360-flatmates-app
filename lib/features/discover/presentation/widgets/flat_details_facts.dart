import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_semantic_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../../shared/presentation/components.dart';
import '../../domain/property_listing.dart';

/// Every fact of the flat, once: a caption over its value in three columns,
/// or two on a narrow phone and at large text (DESIGN.md §8, Facts).
/// Facts the listing does not state are left out.
class FlatDetailsFacts extends StatelessWidget {
  const FlatDetailsFacts({required this.listing, super.key});

  final PropertyListing listing;

  /// Narrowest column that still fits "Private room" and "15 Oct 2026".
  static const double _minColumnWidth = 96;

  @override
  Widget build(BuildContext context) {
    final locale = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final l = listing;
    final sharingType = l.sharingType;
    final furnishing =
        l.furnishingLevel ??
        l.features
            .where((f) => f.toLowerCase().contains('furnished'))
            .firstOrNull;
    final availableFrom = l.availableFrom;

    final facts = <(String, String)>[
      if (sharingType != null && sharingType.isNotEmpty)
        (
          locale.roomTypeLabel,
          localizedFlatmatesSharingTypeLabel(locale, sharingType),
        ),
      (
        locale.genderFilterLabel,
        switch (l.genderPreference) {
          'male' => locale.genderSuffixMaleOnly,
          'female' => locale.genderSuffixFemaleOnly,
          _ => locale.genderSuffixAny,
        },
      ),
      if (furnishing != null)
        (
          locale.furnishingFilterLabel,
          localizedFlatmatesFeatureLabel(locale, furnishing),
        ),
      (
        locale.availableFromLabel,
        availableFrom != null
            ? DateFormat.yMMMd(locale.localeName).format(availableFrom)
            : locale.flexibleLabel,
      ),
      if (l.bedrooms != null) (locale.factBedsLabel, '${l.bedrooms}'),
      if (l.bathrooms != null) (locale.factBathsLabel, '${l.bathrooms}'),
      if (l.areaSqft != null) (locale.factAreaLabel, '${l.areaSqft!.round()}'),
      if (l.floorNumber != null)
        (
          locale.factFloorLabel,
          l.totalFloors != null
              ? '${l.floorNumber}/${l.totalFloors}'
              : '${l.floorNumber}',
        ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = AppSpacing.md;
        final minWidth =
            _minColumnWidth * MediaQuery.textScalerOf(context).scale(1);
        final columns = constraints.maxWidth >= 3 * minWidth + 2 * gap ? 3 : 2;
        final width = (constraints.maxWidth - (columns - 1) * gap) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: AppSpacing.md,
          children: [
            for (final (label, value) in facts)
              SizedBox(
                width: width,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppSemanticColors.textTertiaryFor(
                          theme.brightness,
                        ),
                      ),
                    ),
                    Text(
                      value,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: AppSemanticColors.textPrimaryFor(
                          theme.brightness,
                        ),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// What the flat offers (WiFi, parking, lift, catalog amenities) as plain
/// icon and text. Furnishing is one of the [FlatDetailsFacts].
class FlatDetailsAmenities extends StatelessWidget {
  const FlatDetailsAmenities({required this.listing, super.key});

  final PropertyListing listing;

  @override
  Widget build(BuildContext context) {
    final locale = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final l = listing;
    final items = <String, (IconData, String)>{};

    bool has(String needle) =>
        l.features.any((f) => f.toLowerCase().contains(needle));

    if (has('wifi') || has('wi_fi')) {
      items['wifi'] = (Icons.wifi_outlined, locale.wifiChipLabel);
    }
    if (has('parking')) {
      items['parking'] = (
        Icons.local_parking_outlined,
        locale.parkingChipLabel,
      );
    }
    if (has('lift') || has('elevator')) {
      items['lift'] = (Icons.elevator_outlined, locale.liftChipLabel);
    }
    if (has('security')) {
      items['security'] = (Icons.security_outlined, locale.securityChipLabel);
    }
    for (final amenity in l.amenities) {
      final key = amenity.title.toLowerCase();
      if (key.contains('furnished')) continue;
      items.putIfAbsent(
        key,
        () => (Icons.check_circle_outline_rounded, amenity.title),
      );
    }
    if (items.isEmpty) return const SizedBox.shrink();

    final color = AppSemanticColors.textSecondaryFor(theme.brightness);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.screen),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FlatmatesSectionHeader(title: locale.searchAmenitiesFilterLabel),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.base,
            runSpacing: AppSpacing.sm,
            children: [
              for (final (icon, label) in items.values)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 16, color: color),
                    const SizedBox(width: AppSpacing.xs),
                    Flexible(
                      child: Text(
                        label,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: color,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}
