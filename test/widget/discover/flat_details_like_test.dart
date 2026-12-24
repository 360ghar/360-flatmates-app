import 'package:flatmates_app/core/providers.dart';
import 'package:flatmates_app/features/chats/chats_repository.dart';
import 'package:flatmates_app/features/discover/flat_details_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/recording_api.dart';
import '../../helpers/test_helpers.dart';

void main() {
  testWidgets('reopening a liked home shows the like and the fresh price', (
    tester,
  ) async {
    var liked = false;
    var rent = 20000;
    final actions = <Object?>[];
    final api = RecordingApi((options) {
      if (options.path == '/flatmates/swipes') {
        final action = (options.data as Map)['action'];
        actions.add(action);
        liked = action == 'like';
        return ok({'conversation_id': 42});
      }
      if (options.path == '/properties/7') {
        return ok({
          'id': 7,
          'owner_id': 107,
          'property_type': 'flatmate',
          'title': 'Listing 7',
          'monthly_rent': rent,
          'liked': liked,
          'like_count': liked ? 1 : 0,
        });
      }
      return ok({'items': <dynamic>[], 'next_cursor': null});
    });
    final open = ValueNotifier(true);
    addTearDown(open.dispose);
    await tester.pumpWidget(
      testableWidget(
        overrides: [
          apiClientProvider.overrideWithValue(api.client),
          peerProfileProvider.overrideWith((ref, userId) async => null),
        ],
        child: ValueListenableBuilder<bool>(
          valueListenable: open,
          builder: (_, value, _) => value
              ? const FlatDetailsPage(listingId: 7)
              : const SizedBox.shrink(),
        ),
      ),
    );
    // The entrances are timers that outlive a single pump.
    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    await settle();
    final heart = find.byKey(const Key('flat_shortlist_button'));
    await tester.tap(heart);
    await settle();
    expect(find.byTooltip('Remove from your likes'), findsWidgets);

    open.value = false;
    await settle();
    rent = 18000;
    open.value = true;
    await settle();

    expect(find.byTooltip('Remove from your likes'), findsWidgets);
    expect(find.textContaining('18,000'), findsWidgets);
    await tester.tap(heart);
    await settle();
    expect(actions, ['like', 'pass']);
    expect(find.byTooltip('Add to your likes'), findsWidgets);
  });
}
