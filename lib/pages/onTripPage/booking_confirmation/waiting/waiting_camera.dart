/// Where a place is on screen under the Google map, and the camera that frames
/// a few places above the sheet - plain Web Mercator in Dart, so the waiting
/// screen draws its rings over the real map without asking the native map
/// anything (no platform call per frame).
///
/// Google Maps draws the world 256 dp wide at zoom 0, doubling each zoom
/// level; with map padding, the camera target sits in the middle of the
/// padded area. Tilt is never used on this screen.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' show CameraPosition, LatLng;

const double _tile = 256;

/// World position at zoom 0 (0..256 on both axes).
Offset worldPoint(LatLng p) {
  final siny = math.sin(p.latitude * math.pi / 180).clamp(-0.9999, 0.9999);
  return Offset(
    _tile * (0.5 + p.longitude / 360),
    _tile * (0.5 - math.log((1 + siny) / (1 - siny)) / (4 * math.pi)),
  );
}

LatLng worldToLatLng(Offset w) {
  final lng = w.dx / _tile * 360 - 180;
  final n = math.pi * (1 - 2 * w.dy / _tile);
  final lat = 180 / math.pi * math.atan(0.5 * (math.exp(n) - math.exp(-n)));
  return LatLng(lat, lng);
}

/// The map as it is on screen now.
class MapView {
  const MapView({required this.camera, required this.size, this.padding = EdgeInsets.zero});

  final CameraPosition camera;
  final Size size;
  final EdgeInsets padding;

  /// Where the camera target is drawn: the middle of the padded area.
  Offset get anchor => Offset(
        padding.left + (size.width - padding.horizontal) / 2,
        padding.top + (size.height - padding.vertical) / 2,
      );

  Offset project(LatLng p) {
    final scale = math.pow(2, camera.zoom).toDouble();
    var d = (worldPoint(p) - worldPoint(camera.target)) * scale;
    if (camera.bearing != 0) {
      final a = -camera.bearing * math.pi / 180;
      d = Offset(d.dx * math.cos(a) - d.dy * math.sin(a), d.dx * math.sin(a) + d.dy * math.cos(a));
    }
    return anchor + d;
  }
}

/// The camera that shows every place in [points] inside the padded area, with
/// [margin] dp kept free around them (more on top: the «يرن عنده» bubble sits
/// above the car), the places filling about [fill] of what is left so the
/// streets around them show too (the board); never closer than [maxZoom] (one
/// car next to the rider) nor farther than [minZoom]. North up, no tilt: what
/// [MapView] draws.
CameraPosition fitCamera(
  List<LatLng> points,
  Size size,
  EdgeInsets padding, {
  EdgeInsets margin = const EdgeInsets.fromLTRB(48, 88, 48, 40),
  double fill = 0.5,
  double minZoom = 11,
  double maxZoom = 16.5,
}) {
  if (points.isEmpty) return const CameraPosition(target: LatLng(0, 0), zoom: 11);
  final world = points.map(worldPoint).toList();
  final left = world.map((w) => w.dx).reduce(math.min);
  final right = world.map((w) => w.dx).reduce(math.max);
  final top = world.map((w) => w.dy).reduce(math.min);
  final bottom = world.map((w) => w.dy).reduce(math.max);
  final width = math.max(40.0, size.width - padding.horizontal - margin.horizontal) * fill;
  final height = math.max(40.0, size.height - padding.vertical - margin.vertical) * fill;
  final spanX = right - left;
  final spanY = bottom - top;
  final zoom = spanX <= 0 && spanY <= 0
      ? maxZoom
      : (math.log(math.min(spanX > 0 ? width / spanX : double.infinity, spanY > 0 ? height / spanY : double.infinity)) / math.ln2)
          .clamp(minZoom, maxZoom)
          .toDouble();
  // the box sits in the middle of what is left once the margins are taken: an
  // uneven margin moves the target by half the difference
  final scale = math.pow(2, zoom).toDouble();
  final shift = Offset((margin.right - margin.left) / 2, (margin.bottom - margin.top) / 2) / scale;
  return CameraPosition(target: worldToLatLng(Offset((left + right) / 2, (top + bottom) / 2) + shift), zoom: zoom);
}
