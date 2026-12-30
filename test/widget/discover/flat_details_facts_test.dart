import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates_app/features/discover/domain/property_listing.dart';
import 'package:flatmates_app/features/discover/presentation/widgets/flat_details_about.dart';
import 'package:flatmates_app/features/discover/presentation/widgets/flat_details_header.dart';

import '../../helpers/test_helpers.dart';

PropertyListing _listing(String furnishing) => PropertyListing(
  id: 1,
  ownerId: 2,
  propertyType: 'flatmate',
  title: 'Sunny room',
  description: 'A bright room',
  city: 'Bangalore',
  state: null,
  locality: 'Koramangala',
  subLocality: null,
  latitude: null,
  longitude: null,
  monthlyRent: 24000,
  securityDeposit: 48000,
  mainImageUrl: null,
  imageUrls: const [],
  areaSqft: 1200,
  bedrooms: 3,
  bathrooms: 2,
  features: [furnishing, 'wifi'],
  tags: const [],
  ownerName: 'Rahul',
  availableFrom: DateTime(2026, 10, 15),
  createdAt: DateTime(2026, 10, 3),
  genderPreference: 'any',
  sharingType: 'private_room',
  interestCount: 0,
  viewCount: 0,
  likeCount: 0,
  isAvailable: true,
);

void main() {
  for (final (value, label) in [
    ('furnished', 'Furnished'),
    ('semi_furnished', 'Semi-furnished'),
    ('unfurnished', 'Unfurnished'),
  ]) {
    testWidgets('a $value flat states every fact once', (tester) async {
      tester.view.physicalSize = const Size(390, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final listing = _listing(value);
      await tester.pumpWidget(
        testableWidget(
          child: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  FlatDetailsHeader(
                    listing: listing,
                    currentIndex: 0,
                    onPageChanged: (_) {},
                    onBack: () {},
                    onShare: () {},
                  ),
                  FlatDetailsAbout(listing: listing),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      for (final text in [
        label,
        'Private room',
        'Any Gender',
        'Oct 15, 2026',
        'WiFi',
        'Beds',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(find.textContaining('Oct 3, 2026'), findsOneWidget);
      final costs = tester.getTopLeft(find.text('Costs Breakdown')).dy;
      expect(tester.getTopLeft(find.text('Beds')).dy, lessThan(costs));
      expect(costs, lessThan(tester.getTopLeft(find.text('A bright room')).dy));
    });
  }
}
