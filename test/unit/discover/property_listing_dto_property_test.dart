import 'package:flatmates_app/features/discover/data/property_listing_dto.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/random_check.dart';

void main() {
  test('a listing with odd values is read, and shows only full URLs', () async {
    final keys = [
      'title', 'description', 'city', 'locality', 'property_type', 'purpose',
      'status', 'monthly_rent', 'security_deposit', 'maintenance_charges',
      'area_sqft', 'bedrooms', 'bathrooms', 'like_count', 'view_count', 'liked',
      'interest_count', 'is_available', 'created_at', 'available_from',
      'expires_at', 'distance_km', 'latitude', 'longitude', 'owner_id',
      'owner_name', 'owner', 'owner_contact', 'floor_number', 'total_floors',
      'features', 'amenities', 'property_amenities', 'tags', 'image_urls',
      'images', 'main_image_url', 'floor_plan_url', 'virtual_tour_url',
      'video_tour_url', 'google_street_view_url', 'listing_preferences',
      'society_tag_votes',
      'user_next_visit_date',
      'user_has_scheduled_visit', //
    ];
    const urls = ['', ' ', '/media/a.jpg', 'a.jpg', 'https://img.test/a.jpg'];
    await checkRandom(2000, (random) async {
      Object? value([int depth = 0]) => switch (random.nextInt(9)) {
        0 => null,
        1 => random.nextBool(),
        2 => random.nextInt(2000000) - 10,
        3 => random.nextDouble() * 1e6,
        4 => random.pick(['1e400', 'NaN', '12', '1.5', '-3', 'true', 'live']),
        5 => random.pick(['2026-02-30', '2026-13-01T00:00:00Z', 'soon']),
        6 when depth < 2 => [
          for (var i = random.nextInt(3); i > 0; i--) value(depth + 1),
        ],
        7 when depth < 2 => {
          for (var i = random.nextInt(4); i > 0; i--)
            random.pick([
              'image_url', 'url', 'image_category', 'id', 'name', 'title', //
              'full_name', 'pets', 'moderation_status', 'tag', 'expires_at',
            ]): value(
              depth + 1,
            ),
        },
        _ => random.pick(urls),
      };
      final json = <String, dynamic>{
        'id': 1 + random.nextInt(99),
        for (final key in keys)
          if (random.nextBool()) key: value(),
      };

      final listing = PropertyListingDto.fromJson(json);

      for (final url in [
        ...listing.imageUrls,
        listing.effectiveMainImageUrl,
        listing.effectiveFloorPlanUrl,
        listing.virtualTourUrl,
        listing.videoTourUrl,
        listing.googleStreetViewUrl,
      ]) {
        expect(url, anyOf(isNull, startsWith('https://')), reason: '$json');
      }
    });
  });
}
