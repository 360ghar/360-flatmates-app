import 'package:flutter/material.dart';

import '../../../core/theme/app_semantic_colors.dart';
import '../../../l10n/gen/app_localizations.dart';
import '../../shared/presentation/flatmates_labels.dart';

/// The status of a visit as tonal text (DESIGN.md §8, Status): pine for
/// confirmed and completed, ink-2 for cancelled, warning-ink while it waits.
class VisitStatusText extends StatelessWidget {
  const VisitStatusText({required this.status, super.key});

  /// The wire value; one this build does not know is shown as words.
  final String status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    return Text(
      localizedFlatmatesVisitStatusLabel(AppLocalizations.of(context), status),
      style: theme.textTheme.bodySmall?.copyWith(
        fontWeight: FontWeight.w600,
        color: switch (status) {
          'confirmed' || 'completed' => AppSemanticColors.pineFor(brightness),
          'cancelled' => AppSemanticColors.textSecondaryFor(brightness),
          _ => AppSemanticColors.warningInkFor(brightness),
        },
      ),
    );
  }
}
