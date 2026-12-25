import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

const double kDefaultInitialZoom = 12.0;

const double kDefaultMinZoom = 3.0;

const double kDefaultMaxZoom = 19.0;

class FlatmatesMapController {
  MapController? _impl;

  void attach(MapController controller) {
    _impl = controller;
  }

  Future<void> move(LatLng target, double zoom) async {
    _impl?.move(target, zoom);
  }

  Future<void> animateTo(
    LatLng center, {
    double? zoom,
    Duration duration = const Duration(milliseconds: 400),
  }) async {
    final ctrl = _impl;
    if (ctrl == null) return;
    final targetZoom = zoom ?? ctrl.camera.zoom;
    ctrl.move(center, targetZoom);
  }

  Future<void> fitBounds(
    List<LatLng> points, {
    EdgeInsets padding = const EdgeInsets.all(48),
  }) async {
    final ctrl = _impl;
    if (ctrl == null || points.isEmpty) return;

    if (points.length == 1) {
      await animateTo(points.first, zoom: 15);
      return;
    }

    final bounds = boundsFromPoints(points);
    ctrl.fitCamera(CameraFit.bounds(bounds: bounds, padding: padding));
  }

  Future<void> zoomIn() async {
    final ctrl = _impl;
    if (ctrl == null) return;
    ctrl.move(ctrl.camera.center, ctrl.camera.zoom + 1);
  }

  Future<void> zoomOut() async {
    final ctrl = _impl;
    if (ctrl == null) return;
    ctrl.move(ctrl.camera.center, ctrl.camera.zoom - 1);
  }

  void dispose() {
    _impl = null;
  }
}

LatLngBounds boundsFromPoints(List<LatLng> points) {
  assert(points.isNotEmpty);
  var minLat = points.first.latitude;
  var maxLat = points.first.latitude;
  var minLng = points.first.longitude;
  var maxLng = points.first.longitude;
  for (final p in points) {
    minLat = math.min(minLat, p.latitude);
    maxLat = math.max(maxLat, p.latitude);
    minLng = math.min(minLng, p.longitude);
    maxLng = math.max(maxLng, p.longitude);
  }
  return LatLngBounds(LatLng(minLat, minLng), LatLng(maxLat, maxLng));
}
