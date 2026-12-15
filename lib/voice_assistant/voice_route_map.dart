import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart' as fm;
import 'package:latlong2/latlong.dart' as ll;

import 'voice_assistant_api.dart';

/// The ride the assistant understood, drawn on the city's map (owner 2026-12-15): the line grows from his
/// place to the destination, a taxi rides along it, and the pin drops at the end. Played again when the
/// places change. A phone that asks for less motion gets the finished drawing.
class VoiceRouteMap extends StatefulWidget {
  const VoiceRouteMap({super.key, required this.order, this.captain, this.height = 190});

  final VoiceOrder order;

  /// his favourite captain near (stage fav): his car on the map, the view taking it in
  final VoiceFav? captain;
  final double height;

  /// the map's pictures come from OpenStreetMap; tests draw the route without them
  static bool tiles = true;

  /// the places with a position, in the order of the ride
  static List<VoicePlace> stopsOf(VoiceOrder o) => [
        for (final p in [o.from, ...o.stops, o.to])
          if (p != null && (p.lat != 0 || p.lng != 0)) p
      ];

  /// a soft curve through the places (a few points per leg), for the line that grows
  static List<ll.LatLng> curve(List<VoicePlace> places, {int perLeg = 32}) {
    final out = <ll.LatLng>[];
    for (var i = 0; i + 1 < places.length; i++) {
      final a = places[i], b = places[i + 1];
      // the bend: a fifth of the leg, to the leg's left
      final cLat = (a.lat + b.lat) / 2 - (b.lng - a.lng) * .2, cLng = (a.lng + b.lng) / 2 + (b.lat - a.lat) * .2;
      for (var k = i == 0 ? 0 : 1; k <= perLeg; k++) {
        final t = k / perLeg, u = 1 - t;
        out.add(ll.LatLng(u * u * a.lat + 2 * u * t * cLat + t * t * b.lat, u * u * a.lng + 2 * u * t * cLng + t * t * b.lng));
      }
    }
    return out;
  }

  @override
  State<VoiceRouteMap> createState() => _VoiceRouteMapState();
}

class _VoiceRouteMapState extends State<VoiceRouteMap> with TickerProviderStateMixin {
  static const _blue = Color(0xFF1677FF), _red = Color(0xFFD92D20);
  late final AnimationController _draw = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  String _drawn = '';

  String _key(List<VoicePlace> p) => [for (final x in p) '${x.lat.toStringAsFixed(5)},${x.lng.toStringAsFixed(5)}'].join('|');

  void _play() {
    final c = widget.captain;
    final key = _key(VoiceRouteMap.stopsOf(widget.order)) + (c == null ? '' : '|captain ${c.lat},${c.lng}');
    if (key == _drawn) return;
    _drawn = key;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _draw.value = 1;
      return;
    }
    _draw.forward(from: 0);
    if (!_pulse.isAnimating) _pulse.repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _play();
  }

  @override
  void didUpdateWidget(VoiceRouteMap old) {
    super.didUpdateWidget(old);
    _play();
  }

  @override
  void dispose() {
    _draw.dispose();
    _pulse.dispose();
    super.dispose();
  }

  ll.LatLng _p(VoicePlace p) => ll.LatLng(p.lat, p.lng);

  @override
  Widget build(BuildContext context) {
    final places = VoiceRouteMap.stopsOf(widget.order);
    if (places.isEmpty) return const SizedBox.shrink();
    final line = VoiceRouteMap.curve(places);
    final captain = widget.captain == null ? null : ll.LatLng(widget.captain!.lat, widget.captain!.lng);
    final fit = places.length == 1 && captain == null
        ? null
        : fm.CameraFit.coordinates(
            coordinates: [...line, if (line.isEmpty) _p(places.first), if (captain != null) captain],
            padding: const EdgeInsets.fromLTRB(34, 46, 34, 30),
            maxZoom: 16,
          );
    return Semantics(
      label: 'المشوار على الخريطة',
      excludeSemantics: true,
      child: Container(
        key: const ValueKey('voice-route-map'),
        height: widget.height,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), border: Border.all(color: const Color(0xFFE3E8F2))),
        clipBehavior: Clip.antiAlias,
        // the map is built once; only the line and the marks move with the animation
        child: fm.FlutterMap(
          key: ValueKey(_drawn),
          options: fm.MapOptions(
            initialCenter: _p(places.first),
            initialZoom: 15,
            initialCameraFit: fit,
            interactionOptions: const fm.InteractionOptions(flags: fm.InteractiveFlag.none),
          ),
          children: [
            if (VoiceRouteMap.tiles) fm.TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'com.taxistapro.user'),
            AnimatedBuilder(
              animation: Listenable.merge([_draw, _pulse]),
              builder: (context, _) {
                final t = Curves.easeInOutCubic.transform(_draw.value);
                final n = line.isEmpty ? 0 : (t * (line.length - 1)).floor();
                final grown = line.isEmpty ? <ll.LatLng>[] : line.sublist(0, n + 1);
                final head = grown.isEmpty ? _p(places.first) : grown.last;
                final pin = Curves.elasticOut.transform(((_draw.value - .78) / .22).clamp(0.0, 1.0));
                final ring = _pulse.value;
                return Stack(fit: StackFit.expand, children: [
                  if (line.length > 1)
                    fm.PolylineLayer(polylines: [
                      fm.Polyline(points: line, color: _blue.withValues(alpha: .18), strokeWidth: 6),
                      if (grown.length > 1) fm.Polyline(points: grown, color: _blue, strokeWidth: 5, borderColor: Colors.white, borderStrokeWidth: 2),
                    ]),
                  fm.MarkerLayer(markers: [
                    fm.Marker(
                      point: _p(places.first),
                      width: 46,
                      height: 46,
                      child: Stack(alignment: Alignment.center, children: [
                        Container(
                          width: 18 + 26 * ring,
                          height: 18 + 26 * ring,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: _blue.withValues(alpha: .28 * (1 - ring))),
                        ),
                        Container(
                          width: 16,
                          height: 16,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: _blue, border: Border.all(color: Colors.white, width: 3)),
                        ),
                      ]),
                    ),
                    for (final stop in places.length > 2 ? places.sublist(1, places.length - 1) : const <VoicePlace>[])
                      fm.Marker(
                        point: _p(stop),
                        width: 14,
                        height: 14,
                        child: Container(
                            decoration:
                                BoxDecoration(shape: BoxShape.circle, color: const Color(0xFF667085), border: Border.all(color: Colors.white, width: 2))),
                      ),
                    // his favourite captain (stage fav): a gold car with its star, breathing
                    if (captain != null)
                      fm.Marker(
                        point: captain,
                        width: 52,
                        height: 52,
                        child: Stack(alignment: Alignment.center, children: [
                          Container(
                            width: 24 + 26 * ring,
                            height: 24 + 26 * ring,
                            decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFFF5B800).withValues(alpha: .30 * (1 - ring))),
                          ),
                          Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white,
                              border: Border.all(color: const Color(0xFFF5B800), width: 2),
                              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .18), blurRadius: 6)],
                            ),
                            child: const Icon(Icons.local_taxi_rounded, size: 19, color: Color(0xFFF5B800)),
                          ),
                          const Positioned(top: 2, right: 6, child: Icon(Icons.star_rounded, size: 15, color: Color(0xFFF5B800))),
                        ]),
                      ),
                    if (places.length > 1 && pin > 0)
                      fm.Marker(
                        point: _p(places.last),
                        width: 40,
                        height: 40,
                        alignment: Alignment.topCenter,
                        child:
                            Transform.scale(scale: pin, alignment: Alignment.bottomCenter, child: const Icon(Icons.location_on_rounded, size: 40, color: _red)),
                      ),
                    if (places.length > 1 && _draw.value < 1)
                      fm.Marker(
                        point: head,
                        width: 30,
                        height: 30,
                        child: Container(
                          decoration: BoxDecoration(
                              shape: BoxShape.circle, color: Colors.white, boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .18), blurRadius: 6)]),
                          child: const Icon(Icons.local_taxi_rounded, size: 18, color: Color(0xFFF5B800)),
                        ),
                      ),
                  ]),
                ]);
              },
            ),
            const Align(
              alignment: AlignmentDirectional.bottomEnd,
              child: Padding(
                padding: EdgeInsets.all(4),
                child: Text('© OpenStreetMap', maxLines: 1, style: TextStyle(fontSize: 9, color: Color(0xFF667085))),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
