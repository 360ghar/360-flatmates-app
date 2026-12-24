import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/cursor_list_controller.dart';
import '../../chats/application/chat_list_controllers.dart';
import '../../chats/chats_repository.dart';
import '../discover_repository.dart';
import 'discover_feed_controller.dart';
import 'map_listings_controller.dart';

/// The one way to like or unlike a listing, whichever page the tap comes from.
///
/// The heart flips at once on every surface that holds the listing (feed, map,
/// details) and flips back on every one of them when the request fails.
class ListingLikes {
  ListingLikes(this._ref) {
    _ref.onDispose(() => _accountGone = true);
  }

  final Ref _ref;

  /// The listings with a request in flight. A second tap on one is dropped, so
  /// the heart and the server cannot diverge.
  final _running = <int, Future<void>>{};

  /// Set when the provider is reset at sign-out: an answer that lands later
  /// must not reach the next account's lists.
  bool _accountGone = false;

  /// Flips the like [listing] shows. Null when the tap was dropped because the
  /// last one is still in flight. Throws when the request fails.
  Future<({int? conversationId})?> toggle(PropertyListing listing) async {
    if (_running.containsKey(listing.id)) return null;
    return (conversationId: await _set(listing, !(listing.liked ?? false)));
  }

  /// Likes [listing] for a flow that needs its conversation (contact, visit).
  /// Asks the backend even when it is liked already, to get the conversation.
  Future<int?> ensureLiked(PropertyListing listing) async {
    while (_running.containsKey(listing.id)) {
      await _running[listing.id];
    }
    final current = _ref.read(propertyListingProvider(listing.id)).valueOrNull;
    return _set(current ?? listing, true);
  }

  Future<int?> _set(PropertyListing listing, bool liked) async {
    final id = listing.id;
    final done = Completer<void>();
    _running[id] = done.future;
    _show(id, liked);
    try {
      final conversationId = await _ref
          .read(discoverRepositoryProvider)
          .setLiked(id, liked);
      if (_accountGone) return conversationId;
      // Again: a reload answered before the like may have landed meanwhile.
      _show(id, liked);
      if (listing.liked != liked &&
          _ref.exists(outgoingLikesListControllerProvider)) {
        final row = OutgoingLikeModel.fromPropertyListing(
          listing.copyWith(liked: liked),
        );
        final outgoing = _ref.read(
          outgoingLikesListControllerProvider.notifier,
        );
        liked
            ? outgoing.upsertOutgoingLike(row)
            : outgoing.removeOptimistically(row);
      }
      // A like can open a conversation and answer an incoming like; an unlike
      // can take one away.
      unawaited(refreshKeepingList(_ref, conversationsListControllerProvider));
      unawaited(refreshKeepingList(_ref, incomingLikesListControllerProvider));
      return conversationId;
    } catch (_) {
      if (!_accountGone) _show(id, listing.liked);
      rethrow;
    } finally {
      unawaited(_running.remove(id));
      done.complete();
    }
  }

  /// Shows [liked] on the surfaces that are loaded. Reading the others would
  /// create them and start their requests.
  void _show(int id, bool? liked) {
    if (_ref.exists(discoverFeedControllerProvider)) {
      _ref
          .read(discoverFeedControllerProvider.notifier)
          .applyLikedLocally(id, liked);
    }
    if (_ref.exists(mapListingsProvider)) {
      _ref.read(mapListingsProvider.notifier).applyLikedLocally(id, liked);
    }
    if (_ref.exists(propertyListingProvider(id))) {
      _ref.read(propertyListingProvider(id).notifier).applyLikedLocally(liked);
    }
  }
}

final listingLikesProvider = Provider<ListingLikes>(ListingLikes.new);
