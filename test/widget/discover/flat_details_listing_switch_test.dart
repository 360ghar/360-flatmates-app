import 'dart:async';

import 'package:flatmates_app/core/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:flatmates_app/features/chats/chats_repository.dart';
import 'package:flatmates_app/features/discover/domain/property_listing.dart';
import 'package:flatmates_app/features/discover/flat_details_page.dart';

import '../../helpers/recording_api.dart';
import '../../helpers/test_helpers.dart';

PropertyListing _listing(int id, {required int imageCount}) => PropertyListing(
  id: id,
  ownerId: 100 + id,
  propertyType: 'flatmate',
  title: 'Listing $id',
  description: 'A flat',
  city: 'Bangalore',
  state: 'Karnataka',
  locality: 'Koramangala',
  subLocality: '5th Block',
  latitude: 12.9352,
  longitude: 77.6245,
  monthlyRent: 24000,
  mainImageUrl: 'https://example.com/photo-$id.jpg',
  imageUrls: List.generate(
    imageCount,
    (i) => 'https://example.com/photo-$id-$i.jpg',
  ),
  areaSqft: 1200,
  bedrooms: 2,
  bathrooms: 2,
  features: const ['wifi'],
  tags: const [],
  ownerName: 'Owner $id',
  availableFrom: null,
  genderPreference: 'any',
  sharingType: 'private_room',
  interestCount: 0,
  viewCount: 0,
  likeCount: 0,
  isAvailable: true,
);

void main() {
  testWidgets(
    'switching listings resets the carousel index (GoRouter reuses the page)',
    (tester) async {
      final listingId = ValueNotifier<int>(1);

      await tester.pumpWidget(
        testableWidget(
          overrides: [
            // The owner sheet's match percentage is irrelevant here.
            peerProfileProvider.overrideWith((ref, userId) async => null),
          ],
          child: ValueListenableBuilder<int>(
            valueListenable: listingId,
            builder: (context, value, _) => FlatDetailsPage(
              listingId: value,
              seededListing: _listing(value, imageCount: value == 1 ? 3 : 2),
            ),
          ),
        ),
      );

      // Network photos never complete in the test environment, so settle with
      // fixed pumps instead of pumpAndSettle (see full_screen_gallery_test).
      const settle = Duration(milliseconds: 500);
      await tester.pump();
      await tester.pump(settle);

      expect(find.text('1 / 3'), findsOneWidget);

      // Move to the second photo of listing 1.
      await tester.fling(find.byType(PageView), const Offset(-300, 0), 2000);
      await tester.pump();
      await tester.pump(settle);
      expect(find.text('2 / 3'), findsOneWidget);

      // Same route (/flat-details/:id), new listing: the page State is reused,
      // so the old carousel index must not leak into listing 2.
      listingId.value = 2;
      await tester.pump();
      await tester.pump(settle);

      expect(find.text('Listing 2'), findsOneWidget);
      expect(find.text('1 / 2'), findsOneWidget);
      expect(find.text('2 / 2'), findsNothing);
    },
  );

  testWidgets('Back opens the home feed when a link or push opened the page', (
    tester,
  ) async {
    // Both open the page with router.go: nothing is below it.
    final router = GoRouter(
      initialLocation: '/flat-details/1',
      routes: [
        GoRoute(
          path: '/flat-details/:id',
          builder: (_, _) => FlatDetailsPage(
            listingId: 1,
            seededListing: _listing(1, imageCount: 2),
          ),
        ),
        GoRoute(path: '/discover', builder: (_, _) => const Text('home feed')),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      testableWidget(
        overrides: [
          peerProfileProvider.overrideWith((ref, userId) async => null),
        ],
        child: Router.withConfig(config: router),
      ),
    );
    const settle = Duration(milliseconds: 500);
    await tester.pump();
    await tester.pump(settle);

    await tester.tap(find.byTooltip('Back'));
    await tester.pump();
    await tester.pump(settle);

    expect(find.text('home feed'), findsOneWidget);
  });

  testWidgets('Back leaves a listing that is loading or cannot be opened', (
    tester,
  ) async {
    for (final gone in [false, true]) {
      final answer = Completer<FakeAnswer>();
      final api = RecordingApi((_) => answer.future);
      final router = GoRouter(
        initialLocation: '/flat-details/1',
        routes: [
          GoRoute(
            path: '/flat-details/:id',
            builder: (_, _) => const FlatDetailsPage(listingId: 1),
          ),
          GoRoute(
            path: '/discover',
            builder: (_, _) => const Text('home feed'),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        KeyedSubtree(
          key: ValueKey(gone),
          child: testableWidget(
            overrides: [apiClientProvider.overrideWithValue(api.client)],
            child: Router.withConfig(config: router),
          ),
        ),
      );
      const settle = Duration(milliseconds: 500);
      final notFound = failure(404, {
        'error': {'code': 'NOT_FOUND', 'message': 'Property not found'},
      });
      await tester.pump(settle);
      if (gone) {
        answer.complete(notFound);
        await tester.pump(settle);
        await tester.pump(settle);
      }
      expect(find.text('Retry'), gone ? findsOneWidget : findsNothing);

      await tester.tap(find.byTooltip('Back'));
      await tester.pump();
      await tester.pump(settle);

      expect(find.text('home feed'), findsOneWidget);
      if (!gone) answer.complete(notFound);
      await tester.pump(settle);
    }
  });
}
