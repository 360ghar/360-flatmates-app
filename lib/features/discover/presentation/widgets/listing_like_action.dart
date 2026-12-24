import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/app_failure.dart';
import '../../../../core/errors/l10n_bridge.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../../shared/presentation/components.dart';
import '../../application/listing_likes.dart';
import '../../domain/property_listing.dart';

/// Toggles the like of [item] from a listing card and tells the user how it
/// went.
Future<void> toggleLikeWithToast(
  BuildContext context,
  WidgetRef ref,
  PropertyListing item,
) async {
  final locale = AppLocalizations.of(context);
  final wasLiked = item.liked ?? false;
  try {
    final result = await ref.read(listingLikesProvider).toggle(item);
    if (result == null || !context.mounted) return;
    final conversationId = result.conversationId;
    FlatmatesToast.success(
      context,
      wasLiked
          ? locale.likeRemovedToast
          : conversationId == null
          ? locale.contactRequestSent
          : locale.contactRequestWithConversation(conversationId),
    );
  } catch (e) {
    debugPrint('toggleLikeWithToast failed: $e');
    if (!context.mounted) return;
    showLikeError(context, e);
  }
}

/// The toast for a like, contact or visit request that failed with [error].
void showLikeError(BuildContext context, Object error) {
  final locale = AppLocalizations.of(context);
  FlatmatesToast.error(
    context,
    error is AppFailure
        ? error.userMessage(locale.toUserMessageL10n())
        : locale.actionFailedRetry,
  );
}
