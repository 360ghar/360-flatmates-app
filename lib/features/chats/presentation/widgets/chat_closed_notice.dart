import 'package:flatmates_app/core/theme/app_semantic_colors.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../l10n/gen/app_localizations.dart';

/// Stands in place of the message box when the chat takes no new messages.
/// Screen readers announce it when the chat closes while it is open.
class ChatClosedNotice extends StatelessWidget {
  const ChatClosedNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppSemanticColors.surfaceFor(brightness),
        border: Border(
          top: BorderSide(color: AppSemanticColors.hairlineFor(brightness)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.screen,
            vertical: AppSpacing.lg,
          ),
          child: Semantics(
            liveRegion: true,
            child: Text(
              AppLocalizations.of(context).chatClosedNotice,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppSemanticColors.textSecondaryFor(brightness),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
