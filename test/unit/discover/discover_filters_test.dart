import 'package:flatmates_app/features/bootstrap/bootstrap_controller.dart';
import 'package:flatmates_app/features/discover/application/discover_feed_controller.dart';
import 'package:flatmates_app/features/discover/application/map_listings_controller.dart';
import 'package:flatmates_app/features/discover/discover_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/recording_api.dart';
import '../../helpers/test_helpers.dart';

/// Every filter on its own, with a value, and how to read it back.
final _filters = <String, (DiscoverFilters, Object? Function(DiscoverFilters))>{
  'query': (const DiscoverFilters(query: 'sunny'), (f) => f.query),
  'location': (const DiscoverFilters(location: 'Pune'), (f) => f.location),
  'priceMin': (const DiscoverFilters(priceMin: 5000), (f) => f.priceMin),
  'priceMax': (const DiscoverFilters(priceMax: 9000), (f) => f.priceMax),
  'sharingType': (
    const DiscoverFilters(sharingType: 'private_room'),
    (f) => f.sharingType,
  ),
  'genderPreference': (
    const DiscoverFilters(genderPreference: 'female'),
    (f) => f.genderPreference,
  ),
  'features': (const DiscoverFilters(features: ['wifi']), (f) => f.features),
  'furnishing': (
    const DiscoverFilters(furnishing: ['furnished']),
    (f) => f.furnishing,
  ),
  'kitchenType': (
    const DiscoverFilters(kitchenType: ['modular']),
    (f) => f.kitchenType,
  ),
  'ventilationType': (
    const DiscoverFilters(ventilationType: ['good']),
    (f) => f.ventilationType,
  ),
  'amenities': (const DiscoverFilters(amenities: ['gym']), (f) => f.amenities),
  'windowsMin': (const DiscoverFilters(windowsMin: 2), (f) => f.windowsMin),
  'hasLift': (const DiscoverFilters(hasLift: true), (f) => f.hasLift),
  'bedrooms': (const DiscoverFilters(bedrooms: 2), (f) => f.bedrooms),
  'pets': (const DiscoverFilters(pets: 'no'), (f) => f.pets),
  'smoking': (const DiscoverFilters(smoking: 'never'), (f) => f.smoking),
  'drinking': (const DiscoverFilters(drinking: 'never'), (f) => f.drinking),
  'moveInTimeline': (
    const DiscoverFilters(moveInTimeline: 'this_month'),
    (f) => f.moveInTimeline,
  ),
  'ageMin': (const DiscoverFilters(ageMin: 21), (f) => f.ageMin),
  'ageMax': (const DiscoverFilters(ageMax: 35), (f) => f.ageMax),
};

void main() {
  test('no filter chosen counts as empty, any single one does not', () {
    expect(const DiscoverFilters().isEmpty, isTrue);
    for (final MapEntry(key: name, value: (filters, _)) in _filters.entries) {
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
      for (final MapEntry(key: name, value: (filters, read))
          in _filters.entries) {
        if (name == 'location') continue; // a named place replaces the area
        final api = RecordingApi(
          (_) =>
              ok({'items': <Object>[], 'next_cursor': null, 'has_more': false}),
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
      }
    },
  );
}
