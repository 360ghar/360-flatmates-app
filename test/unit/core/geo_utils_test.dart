import 'package:flatmates_app/core/location/geo_utils.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/random_check.dart';

void main() {
  const halfTurnKm = 20015.1; // half the circumference of a 6371 km sphere

  test('a distance is finite, symmetric and at most half the globe', () async {
    await checkRandom(100000, (random) async {
      final lat = random.nextDouble() * 180 - 90;
      final lon = random.nextDouble() * 360 - 180;
      // Half of the pairs are opposite points of the globe, or almost: there
      // the rounding error can push the term under the root above 1.
      final opposite = random.nextBool();
      final nudge = random.pick([0.0, 1e-15, 1e-12, 1e-6]);
      final lat2 = opposite ? -lat + nudge : random.nextDouble() * 180 - 90;
      final lon2 = opposite ? lon + 180 : random.nextDouble() * 360 - 180;

      final km = haversineKm(lat, lon, lat2, lon2);
      if (!(km >= 0 && km <= halfTurnKm)) {
        fail('$km km between $lat,$lon and $lat2,$lon2');
      }
      expect(haversineKm(lat2, lon2, lat, lon), closeTo(km, 1e-6));
      expect(haversineKm(lat, lon, lat, lon), 0);
    });
  });
}
