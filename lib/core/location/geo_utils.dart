import 'dart:math';

double haversineKm(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371.0;
  final dLat = _toRad(lat2 - lat1);
  final dLon = _toRad(lon2 - lon1);
  final a =
      sin(dLat / 2) * sin(dLat / 2) +
      cos(_toRad(lat1)) * cos(_toRad(lat2)) * sin(dLon / 2) * sin(dLon / 2);
  // Rounding can push `a` above 1 for opposite points, and asin(>1) is NaN.
  return r * 2 * asin(sqrt(min(a, 1.0)));
}

double _toRad(double deg) => deg * pi / 180;
