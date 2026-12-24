import 'dart:math';

import 'package:flatmates_app/features/location/application/location_helpers.dart';
import 'package:flatmates_app/features/bootstrap/catalog_helpers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the nearest open city within reach, or none', () {
    for (var run = 0; run < 500; run++) {
      final seed = Random().nextInt(1 << 30);
      final random = Random(seed);
      double near(double centre) => centre + (random.nextDouble() - 0.5) * 6;
      final lat = near(28);
      final lng = near(77);
      final cities = [
        for (var i = 0; i < random.nextInt(8); i++)
          CatalogOption(
            id: '$i',
            label: '$i',
            meta: {
              'coming_soon': random.nextBool(),
              if (random.nextInt(5) > 0) 'latitude': near(28),
              if (random.nextInt(5) > 0) 'longitude': near(77),
            },
          ),
      ];
      double? distance(CatalogOption c) =>
          c.comingSoon ||
              c.meta['latitude'] == null ||
              c.meta['longitude'] == null
          ? null
          : haversineKm(
              lat,
              lng,
              c.meta['latitude'] as double,
              c.meta['longitude'] as double,
            );
      final reachable = cities
          .map(distance)
          .whereType<double>()
          .where((d) => d <= kMaxMatchDistanceKm);

      final found = nearestActiveCity(lat, lng, cities);
      expect(
        found == null ? null : distance(found),
        reachable.isEmpty ? null : reachable.reduce(min),
        reason: 'seed $seed run $run',
      );
    }
  });
}
