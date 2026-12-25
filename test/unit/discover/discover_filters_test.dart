import 'package:flatmates_app/features/bootstrap/bootstrap_controller.dart';
import 'package:flatmates_app/features/discover/application/discover_feed_controller.dart';
import 'package:flatmates_app/features/discover/application/map_listings_controller.dart';
import 'package:flatmates_app/features/discover/discover_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/recording_api.dart';
import '../../helpers/test_helpers.dart';

/// Every filter on its own, with a value, how to read it back, and what
/// `GET /properties` is asked for it.
///
/// Nothing is asked for pets, smoking and drinking: the app hides those rows
/// itself ([_hiddenByTheApp]). An age is about people, only the swipe deck
/// uses it.
final _filters =
    <
      String,
      (DiscoverFilters, Object? Function(DiscoverFilters), Map<String, Object?>)
    >{
      'query': (
        const DiscoverFilters(query: 'sunny'),
        (f) => f.query,
        {'q': 'sunny'},
      ),
      'location': (
        const DiscoverFilters(location: 'Pune'),
        (f) => f.location,
        {'q': 'Pune'},
      ),
      'priceMin': (
        const DiscoverFilters(priceMin: 5000),
        (f) => f.priceMin,
        {'price_min': 5000},
      ),
      'priceMax': (
        const DiscoverFilters(priceMax: 9000),
        (f) => f.priceMax,
        {'price_max': 9000},
      ),
      'sharingType': (
        const DiscoverFilters(sharingType: 'private_room'),
        (f) => f.sharingType,
        {'sharing_type': 'private_room'},
      ),
      'genderPreference': (
        const DiscoverFilters(genderPreference: 'female'),
        (f) => f.genderPreference,
        {'gender_preference': 'female'},
      ),
      'features': (
        const DiscoverFilters(features: ['wifi']),
        (f) => f.features,
        {
          'features': ['wifi'],
        },
      ),
      'furnishing': (
        const DiscoverFilters(furnishing: ['furnished']),
        (f) => f.furnishing,
        {
          'furnishing': ['furnished'],
        },
      ),
      'kitchenType': (
        const DiscoverFilters(kitchenType: ['vegetarian']),
        (f) => f.kitchenType,
        {
          'kitchen_type': ['vegetarian'],
        },
      ),
      'ventilationType': (
        const DiscoverFilters(ventilationType: ['good']),
        (f) => f.ventilationType,
        {
          'ventilation_type': ['good'],
        },
      ),
      'amenities': (
        const DiscoverFilters(amenities: ['gym']),
        (f) => f.amenities,
        {
          'amenities': ['gym'],
        },
      ),
      'windowsMin': (
        const DiscoverFilters(windowsMin: 2),
        (f) => f.windowsMin,
        {'windows_min': 2},
      ),
      'hasLift': (
        const DiscoverFilters(hasLift: true),
        (f) => f.hasLift,
        {'has_lift': true},
      ),
      'bedrooms': (
        const DiscoverFilters(bedrooms: 2),
        (f) => f.bedrooms,
        {'bedrooms_min': 2, 'bedrooms_max': 2},
      ),
      'pets': (const DiscoverFilters(pets: 'no'), (f) => f.pets, {}),
      'smoking': (
        const DiscoverFilters(smoking: 'never'),
        (f) => f.smoking,
        {},
      ),
      'drinking': (
        const DiscoverFilters(drinking: 'never'),
        (f) => f.drinking,
        {},
      ),
      'moveInTimeline': (
        const DiscoverFilters(moveInTimeline: 'this_month'),
        (f) => f.moveInTimeline,
        {'move_in': 'this_month'},
      ),
      'ageMin': (const DiscoverFilters(ageMin: 21), (f) => f.ageMin, {}),
      'ageMax': (const DiscoverFilters(ageMax: 35), (f) => f.ageMax, {}),
    };

/// The filters the app applies to the rows, and the home they hide.
const _hiddenByTheApp = {
  'pets': {'pets': true},
  'smoking': {'smoking': 'regularly'},
  'drinking': {'drinking': 'regularly'},
};

void main() {
  test('no filter chosen counts as empty, any single one does not', () {
    expect(const DiscoverFilters().isEmpty, isTrue);
    for (final MapEntry(key: name, value: (filters, _, _))
        in _filters.entries) {
      expect(filters.isEmpty, isFalse, reason: name);
    }
    for (final filters in const [
      DiscoverFilters(latitude: 1),
      DiscoverFilters(longitude: 1),
      DiscoverFilters(radiusKm: 1),
    ]) {
      expect(filters.isEmpty, isFalse);
    }
  });

  // The feed keeps the area when a filter sheet without one is applied. It
  // copies field by field, so a new field is easy to forget.
  test(
    'each filter reaches the feed and the map together with the area',
    () async {
      for (final MapEntry(key: name, value: (filters, read, asked))
          in _filters.entries) {
        if (name == 'location') continue; // a named place replaces the area
        final api = RecordingApi(
          (_) => ok({
            'items': [
              {
                'id': 1,
                'owner_id': 2,
                'listing_preferences': <String, Object>{},
              },
              {
                'id': 2,
                'owner_id': 2,
                'listing_preferences': _hiddenByTheApp[name],
              },
            ],
            'next_cursor': null,
            'has_more': false,
          }),
          overrides: [
            bootstrapControllerProvider.overrideWith(
              FakeBootstrapController.new,
            ),
          ],
        );
        final feed = api.container.read(
          discoverFeedControllerProvider.notifier,
        );
        feed.updateLocationFilter(latitude: 12.9, longitude: 77.6, radiusKm: 5);
        api.container.read(mapListingsProvider);
        await pumpEventQueue();
        api.requests.clear();
        feed.updateFilters(filters);

        for (final shown in [
          api.container.read(discoverFeedControllerProvider).filters,
          api.container.read(mapListingsProvider).filters,
        ]) {
          expect(read(shown), read(filters), reason: name);
          expect(
            (shown.latitude, shown.longitude, shown.radiusKm),
            (12.9, 77.6, 5),
            reason: name,
          );
        }
        await pumpEventQueue();

        // The map asks for 100 rows, the feed for 20.
        for (final limit in [20, 100]) {
          final request = api
              .to('GET', '/properties')
              .firstWhere((r) => r.queryParameters['limit'] == limit);
          expect(request.queryParameters, {
            'property_type': 'flatmate',
            'purpose': 'rent',
            'limit': limit,
            'lat': '12.900000',
            'lng': '77.600000',
            'radius': 5,
            ...asked,
          }, reason: name);
        }
        if (_hiddenByTheApp.containsKey(name)) {
          for (final shown in [
            api.container.read(filteredListingsProvider),
            api.container.read(filteredMapListingsProvider),
          ]) {
            expect(shown.map((l) => l.id), [1], reason: name);
          }
        }
      }
    },
  );
}
