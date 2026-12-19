import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart' as fm;
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:latlong2/latlong.dart' as ll;

import '../functions/functions.dart' show mapType;
import '../functions/parcel_route.dart';
import '../pages/onTripPage/map_page.dart' show mapStyle;
import '../pages/parcels/parcel_pins.dart';
import '../widgets/loading.dart';
import 'jibli_models.dart';
import 'jibli_track.dart';

/// The real map of a «جيب لي» order (design board A, owner's answer 5): «من» (the store) and «إلى» (his door) from
/// the order itself, the road between them, and the captain's car once he accepted. The camera keeps them all in
/// the part above the sheet ([bottomInset]). While we look for a captain, rings come out of the store's pin.
class JibliTrackMap extends StatefulWidget {
  const JibliTrackMap({
    super.key,
    required this.from,
    required this.to,
    required this.phase,
    this.car,
    this.bearing,
    this.fromLabel = 'من',
    this.toLabel = 'إلى',
    this.topInset = 0,
    this.bottomInset = 0,
  });

  final JbPoint? from;
  final JbPoint? to;
  final JibliPhase phase;
  final JbPoint? car;
  final double? bearing;
  final String fromLabel;
  final String toLabel;
  final double topInset;
  final double bottomInset;

  static const fromColor = ParcelPin.pickColor;
  static const toColor = ParcelPin.dropColor;
  static const walked = Color(0xffAAB4C3);

  @override
  State<JibliTrackMap> createState() => _JibliTrackMapState();
}

class _JibliTrackMapState extends State<JibliTrackMap> {
  GoogleMapController? _g;
  final _fm = fm.MapController();
  List<LatLng> _road = const [];
  BitmapDescriptor? _fromIcon, _toIcon, _carIcon;
  String _iconsFor = '';
  int _gen = 0;
  DateTime _touchedAt = DateTime.fromMillisecondsSinceEpoch(0);
  JbPoint? _fittedCar;

  /// where the store's pin is on the screen (Google), for the search rings; null while the camera moves
  final _pin = ValueNotifier<Offset?>(null);

  bool get _google => mapType == 'google';

  static LatLng _ll(JbPoint p) => LatLng(p.lat, p.lng);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _icons());
    _loadRoad();
  }

  @override
  void didUpdateWidget(JibliTrackMap old) {
    super.didUpdateWidget(old);
    if (old.from != widget.from || old.to != widget.to) _loadRoad();
    if (old.fromLabel != widget.fromLabel || old.toLabel != widget.toLabel) _icons();
    if (old.phase != widget.phase || old.bottomInset != widget.bottomInset) {
      _fit();
    } else if (widget.car != null && _followsCar()) {
      _fit();
    }
  }

  @override
  void dispose() {
    _pin.dispose();
    _g?.dispose();
    _fm.dispose();
    super.dispose();
  }

  /// refit for the car: the first time it shows, then when it moved far and he is not touching the map
  bool _followsCar() {
    final car = widget.car!;
    if (_fittedCar == null) return true;
    if (DateTime.now().difference(_touchedAt) < const Duration(seconds: 12)) return false;
    return JibliTrack.meters(_fittedCar!, car) > 250;
  }

  Future<void> _icons() async {
    if (!mounted || !_google) return;
    final dpr = MediaQuery.of(context).devicePixelRatio;
    final key = '${widget.fromLabel}|${widget.toLabel}|$dpr';
    if (key == _iconsFor) return;
    _iconsFor = key;
    final from = await ParcelPin.bitmap(label: widget.fromLabel, color: JibliTrackMap.fromColor, icon: Icons.storefront_rounded, dpr: dpr);
    final to = await ParcelPin.bitmap(label: widget.toLabel, color: JibliTrackMap.toColor, icon: Icons.home_rounded, dpr: dpr);
    final car = _carIcon ?? await _carBitmap(dpr);
    if (!mounted) return;
    setState(() {
      _fromIcon = from;
      _toIcon = to;
      _carIcon = car;
    });
  }

  static Future<BitmapDescriptor?> _carBitmap(double dpr) async {
    try {
      final data = await rootBundle.load('assets/images/top-taxi.png');
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List(), targetWidth: (30 * dpr).round());
      final img = (await codec.getNextFrame()).image;
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      return bytes == null ? null : BitmapDescriptor.bytes(bytes.buffer.asUint8List(), imagePixelRatio: dpr);
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadRoad() async {
    final gen = ++_gen;
    final a = widget.from, b = widget.to;
    _road = a == null || b == null ? const [] : [_ll(a), _ll(b)];
    _fit();
    if (a == null || b == null) return;
    final road = await ParcelRoute.between(_ll(a), _ll(b));
    if (!mounted || gen != _gen) return;
    setState(() => _road = road);
    _fit();
  }

  List<LatLng> get _points => [
        if (widget.from != null) _ll(widget.from!),
        if (widget.to != null) _ll(widget.to!),
        if (widget.car != null && widget.phase != JibliPhase.delivered) _ll(widget.car!),
      ];

  void _fit() {
    final pts = _points;
    if (pts.isEmpty) return;
    _fittedCar = widget.car;
    if (_google) {
      final g = _g;
      if (g == null) return;
      _pin.value = null;
      g.animateCamera(pts.length < 2 ? CameraUpdate.newLatLngZoom(pts.first, 15.5) : CameraUpdate.newLatLngBounds(ParcelRoute.bounds(pts), 64));
    } else {
      try {
        if (pts.length < 2) {
          _fm.move(ll.LatLng(pts.first.latitude, pts.first.longitude), 15.5);
        } else {
          final b = ParcelRoute.bounds(pts);
          _fm.fitCamera(fm.CameraFit.bounds(
              bounds: fm.LatLngBounds(ll.LatLng(b.southwest.latitude, b.southwest.longitude), ll.LatLng(b.northeast.latitude, b.northeast.longitude)),
              padding: EdgeInsets.fromLTRB(56, widget.topInset + 90, 56, widget.bottomInset + 40)));
        }
      } catch (_) {} // the camera is not ready before the first frame; onMapReady fits again
    }
  }

  /// the store's pin on the screen, once the camera stopped (the rings sit on it)
  Future<void> _locatePin() async {
    final g = _g, from = widget.from;
    if (g == null || from == null || widget.phase != JibliPhase.searching) return;
    try {
      final c = await g.getScreenCoordinate(_ll(from));
      if (!mounted) return;
      // Android answers in physical pixels, iOS in logical ones
      final k = defaultTargetPlatform == TargetPlatform.android ? MediaQuery.of(context).devicePixelRatio : 1.0;
      _pin.value = Offset(c.x / k, c.y / k);
    } catch (_) {}
  }

  /// the road's look for the phase: dotted until the captain carries the things, then blue ahead and grey behind
  (List<LatLng> walked, List<LatLng> ahead, bool dotted) get _lines {
    if (_road.length < 2) return (const [], const [], false);
    switch (widget.phase) {
      case JibliPhase.toRider:
      case JibliPhase.atDoor:
        final pts = [for (final p in _road) JbPoint(p.latitude, p.longitude)];
        final i = JibliTrack.passedIndex(pts, widget.car);
        return (_road.sublist(0, i + 1), _road.sublist(i), false);
      case JibliPhase.delivered:
        return (_road, const [], false);
      default:
        return (const [], _road, true);
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) => _touchedAt = DateTime.now(),
        child: _google ? _googleMap() : _osm(),
      );

  Widget _googleMap() {
    final (walked, ahead, dotted) = _lines;
    final grey = widget.phase == JibliPhase.expired || widget.phase == JibliPhase.ended;
    final searching = widget.phase == JibliPhase.searching;
    final start = widget.from ?? widget.to;
    return Stack(children: [
      GoogleMap(
        initialCameraPosition: CameraPosition(target: start == null ? const LatLng(32.3754, 15.0925) : _ll(start), zoom: 14),
        style: mapStyle.isEmpty ? null : mapStyle,
        padding: EdgeInsets.only(top: widget.topInset + 70, bottom: widget.bottomInset),
        onMapCreated: (c) {
          if (!mounted) {
            c.dispose();
            return;
          }
          _g = c;
          Future.delayed(const Duration(milliseconds: 250), _fit);
        },
        onCameraMoveStarted: () => _pin.value = null,
        onCameraIdle: _locatePin,
        markers: {
          if (_fromIcon != null && widget.from != null)
            Marker(markerId: const MarkerId('from'), position: _ll(widget.from!), icon: _fromIcon!, anchor: const Offset(.5, 1), zIndex: 2),
          if (_toIcon != null && widget.to != null)
            Marker(markerId: const MarkerId('to'), position: _ll(widget.to!), icon: _toIcon!, anchor: const Offset(.5, 1), zIndex: 2),
          if (_carIcon != null && widget.car != null && widget.phase != JibliPhase.delivered)
            Marker(
                markerId: const MarkerId('car'),
                position: _ll(widget.car!),
                icon: _carIcon!,
                anchor: const Offset(.5, .5),
                flat: true,
                rotation: widget.bearing ?? 0,
                zIndex: 3),
        },
        polylines: {
          if (walked.length >= 2) Polyline(polylineId: const PolylineId('walked'), points: walked, color: JibliTrackMap.walked, width: 5),
          if (ahead.length >= 2) ...{
            if (!dotted) Polyline(polylineId: const PolylineId('under'), points: ahead, color: Colors.white, width: 9),
            Polyline(
              polylineId: const PolylineId('ahead'),
              points: ahead,
              color: grey ? JibliTrackMap.walked : (dotted ? const Color(0xCC0873FF) : const Color(0xff0873FF)),
              width: dotted ? 4 : 5,
              patterns: dotted ? [PatternItem.dot, PatternItem.gap(9)] : const [],
            ),
          },
        },
        myLocationButtonEnabled: false,
        zoomControlsEnabled: false,
        mapToolbarEnabled: false,
        buildingsEnabled: false,
        compassEnabled: false,
        rotateGesturesEnabled: false,
        tiltGesturesEnabled: false,
      ),
      if (searching)
        ValueListenableBuilder<Offset?>(
          valueListenable: _pin,
          builder: (_, at, __) => at == null
              ? const SizedBox.shrink()
              : Positioned(left: at.dx - 100, top: at.dy - 100 - 30, child: const MapPulse(size: 200)),
        ),
    ]);
  }

  Widget _osm() {
    final (walked, ahead, dotted) = _lines;
    ll.LatLng p(LatLng v) => ll.LatLng(v.latitude, v.longitude);
    ll.LatLng q(JbPoint v) => ll.LatLng(v.lat, v.lng);
    final fromSize = ParcelPin.measure(widget.fromLabel), toSize = ParcelPin.measure(widget.toLabel);
    final start = widget.from ?? widget.to;
    final grey = widget.phase == JibliPhase.expired || widget.phase == JibliPhase.ended;
    return fm.FlutterMap(
      mapController: _fm,
      options: fm.MapOptions(
          initialCenter: start == null ? const ll.LatLng(32.3754, 15.0925) : q(start),
          initialZoom: 14,
          onMapReady: _fit,
          interactionOptions: const fm.InteractionOptions(flags: fm.InteractiveFlag.drag | fm.InteractiveFlag.pinchZoom)),
      children: [
        fm.TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'com.taxistapro.user'),
        fm.PolylineLayer(polylines: [
          if (walked.length >= 2) fm.Polyline(points: walked.map(p).toList(), color: JibliTrackMap.walked, strokeWidth: 5),
          if (ahead.length >= 2)
            fm.Polyline(
              points: ahead.map(p).toList(),
              color: grey ? JibliTrackMap.walked : const Color(0xff0873FF),
              strokeWidth: dotted ? 4 : 5,
              pattern: dotted ? const fm.StrokePattern.dotted() : const fm.StrokePattern.solid(),
              borderColor: dotted ? Colors.transparent : Colors.white,
              borderStrokeWidth: dotted ? 0 : 2,
            ),
        ]),
        fm.MarkerLayer(markers: [
          if (widget.phase == JibliPhase.searching && widget.from != null)
            fm.Marker(point: q(widget.from!), width: 200, height: 200, child: const MapPulse(size: 200)),
          if (widget.from != null)
            fm.Marker(
                point: q(widget.from!),
                width: fromSize.width,
                height: fromSize.height,
                alignment: Alignment.topCenter,
                child: ParcelPinWidget(label: widget.fromLabel, color: JibliTrackMap.fromColor, icon: Icons.storefront_rounded)),
          if (widget.to != null)
            fm.Marker(
                point: q(widget.to!),
                width: toSize.width,
                height: toSize.height,
                alignment: Alignment.topCenter,
                child: ParcelPinWidget(label: widget.toLabel, color: JibliTrackMap.toColor, icon: Icons.home_rounded)),
          if (widget.car != null && widget.phase != JibliPhase.delivered)
            fm.Marker(
              point: q(widget.car!),
              width: 34,
              height: 34,
              child: Transform.rotate(angle: (widget.bearing ?? 0) * 3.14159265 / 180, child: Image.asset('assets/images/top-taxi.png', width: 30)),
            ),
        ]),
        const fm.RichAttributionWidget(attributions: [fm.TextSourceAttribution('OpenStreetMap contributors')]),
      ],
    );
  }
}
