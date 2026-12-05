import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../functions/functions.dart' show addAutoFill, favAddress, geoCodingForLatLng, getAutocomplete, recentSearchesList;
import '../pages/onTripPage/debouncer.dart';
import 'mid_stops.dart' show MidStops;
import 'open_steps.dart';

/// One place on «وين ماشي توا؟»: a search result (coordinates once chosen) or one of his own places.
class WhereNowPlace {
  const WhereNowPlace({required this.name, this.address = '', this.placeId, this.lat, this.lng, this.km, this.icon = '📍'});

  final String name, address, icon;
  final String? placeId;
  final double? lat, lng;

  /// from the car
  final double? km;

  bool get located => lat != null && lng != null;

  WhereNowPlace at(double la, double ln, {double? km}) =>
      WhereNowPlace(name: name, address: address, placeId: placeId, lat: la, lng: ln, km: km ?? this.km, icon: icon);

  /// the address the captain reads
  String get full => address.isEmpty || address == name ? name : '$name، $address';
}

/// the five quick buttons (board 2.2): the word searched, near the car
const whereNowChips = <(String, String, String)>[
  ('🍽', 'مطاعم', 'مطعم'),
  ('💊', 'صيدلية', 'صيدلية'),
  ('☕', 'قهوة', 'قهوة'),
  ('🛒', 'سوق', 'سوق'),
  ('⛽', 'بنزينة', 'محطة بنزين'),
];

/// «وين ماشي توا؟»: the app's Google search (one session, nearest to the car first), five quick buttons, his
/// own places; «امشي لهنا» sends the place to the captain at once (the meter is the price).
class WhereNowPage extends StatefulWidget {
  const WhereNowPage({
    super.key,
    required this.rideId,
    required this.meterText,
    this.car,
    this.search,
    this.resolve,
    this.send,
    this.myPlaces,
    this.next = false,
  });

  final String rideId;
  final String meterText;
  final ({double lat, double lng})? car;

  /// tests and shots: the search, the place's coordinates, the server
  final Future<List<WhereNowPlace>> Function(String query)? search;
  final Future<WhereNowPlace?> Function(WhereNowPlace place)? resolve;
  final Future<(bool, String)> Function(WhereNowPlace place)? send;
  final List<WhereNowPlace>? myPlaces;

  /// «وين ماشي بعدها؟»: a place is already set
  final bool next;

  static Future<bool?> open(BuildContext context, {required String rideId, required String meterText, ({double lat, double lng})? car, bool next = false}) =>
      Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => WhereNowPage(rideId: rideId, meterText: meterText, car: car, next: next)));

  /// home, work, then the recent ones, each measured from the car
  static List<WhereNowPlace> placesOf(List favs, List recents, ({double lat, double lng})? car) {
    final out = <WhereNowPlace>[];
    double? from(double la, double ln) => car == null ? null : OpenSteps.km(car.lat, car.lng, la, ln);
    for (final f in favs) {
      if (f is! Map) continue;
      final la = double.tryParse('${f['pick_lat']}'), ln = double.tryParse('${f['pick_lng']}');
      final address = '${f['pick_address'] ?? ''}'.trim();
      if (la == null || ln == null || address.isEmpty) continue;
      final name = '${f['address_name'] ?? ''}'.trim();
      final low = name.toLowerCase();
      final icon = RegExp('بيت|منزل|home').hasMatch(low) ? '🏠' : (RegExp('شغل|عمل|خدمة|work').hasMatch(low) ? '💼' : '⭐');
      out.add(WhereNowPlace(name: name.isEmpty ? MidStops.short(address) : name, address: address, lat: la, lng: ln, km: from(la, ln), icon: icon));
    }
    for (final r in recents.reversed) {
      if (out.length >= 8) break;
      if (r is! Map || r['latlng'] is! List || (r['latlng'] as List).length < 2) continue;
      final la = double.tryParse('${(r['latlng'] as List)[0]}'), ln = double.tryParse('${(r['latlng'] as List)[1]}');
      final address = '${r['address'] ?? ''}'.trim();
      if (la == null || ln == null || address.isEmpty || out.any((p) => p.address == address)) continue;
      out.add(WhereNowPlace(name: MidStops.short(address), address: address, lat: la, lng: ln, km: from(la, ln), icon: '🕘'));
    }
    return out;
  }

  @override
  State<WhereNowPage> createState() => _WhereNowPageState();
}

class _WhereNowPageState extends State<WhereNowPage> {
  static const _navy = Color(0xff102A56);
  static const _muted = Color(0xff55678A);
  static const _blue = Color(0xff0873FF);
  static const _line = Color(0xffE3E9F2);

  final _text = TextEditingController();
  final _debounce = Debouncer(milliseconds: 450);
  final String _session = '${DateTime.now().millisecondsSinceEpoch}${math.Random().nextInt(9999)}';
  String? _chip;
  String? _chipIcon;
  List<WhereNowPlace> _results = [];
  bool _searching = false;
  int _gen = 0;
  WhereNowPlace? _chosen;
  bool _sending = false;
  String? _error;

  TextStyle _t(double size, {FontWeight w = FontWeight.w700, Color c = _navy}) => GoogleFonts.cairo(fontSize: size, fontWeight: w, color: c, height: 1.35);

  @override
  void dispose() {
    _debounce.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<List<WhereNowPlace>> _googleSearch(String q) async {
    final car = widget.car;
    await getAutocomplete(q, _session, car?.lat ?? 0, car?.lng ?? 0, fromCar: car != null);
    final out = <WhereNowPlace>[
      for (final e in List.of(addAutoFill))
        if (e is Map && '${e['description'] ?? ''}'.isNotEmpty)
          WhereNowPlace(
            name: '${e['main'] ?? MidStops.short(e['description'])}',
            address: '${e['secondary'] ?? e['description']}',
            placeId: '${e['place'] ?? ''}',
            lat: double.tryParse('${e['lat']}'),
            lng: double.tryParse('${e['lon']}'),
            km: e['distance'] is num ? (e['distance'] as num) / 1000 : null,
          ),
    ];
    return out;
  }

  Future<WhereNowPlace?> _googleResolve(WhereNowPlace p) async {
    final id = p.placeId;
    if (id == null || id.isEmpty) return null;
    final at = await geoCodingForLatLng(id, _session);
    final la = double.tryParse('${at?['lat']}'), ln = double.tryParse('${at?['lng']}');
    if (la == null || ln == null) return null;
    final car = widget.car;
    return p.at(la, ln, km: p.km ?? (car == null ? null : OpenSteps.km(car.lat, car.lng, la, ln)));
  }

  Future<(bool, String)> _serverSend(WhereNowPlace p) async {
    final (ok, _, msg) = await OpenStepsApi.next(widget.rideId, p.lat!, p.lng!, p.full, icon: p.icon);
    return (ok, msg);
  }

  void _run(String q) {
    final gen = ++_gen;
    if (q.trim().length < 2) {
      setState(() {
        _results = [];
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    _debounce.run(() async {
      final found = await (widget.search ?? _googleSearch)(q.trim());
      if (!mounted || gen != _gen) return;
      final icon = _chipIcon;
      final list = [
        for (final p in found) WhereNowPlace(name: p.name, address: p.address, placeId: p.placeId, lat: p.lat, lng: p.lng, km: p.km, icon: icon ?? openPlaceIcon(p.name)),
      ]..sort((a, b) => (a.km ?? 1e9).compareTo(b.km ?? 1e9));
      setState(() {
        _results = list;
        _searching = false;
      });
    });
  }

  void _tapChip((String, String, String) c) {
    final on = _chip != c.$2;
    setState(() {
      _chip = on ? c.$2 : null;
      _chipIcon = on ? c.$1 : null;
      _chosen = null;
      _error = null;
      _text.text = on ? c.$3 : '';
    });
    _run(on ? c.$3 : '');
  }

  Future<void> _choose(WhereNowPlace p) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _chosen = p;
    });
    if (p.located) return;
    final got = await (widget.resolve ?? _googleResolve)(p);
    if (!mounted || _chosen != p) return;
    setState(() {
      _chosen = got;
      if (got == null) _error = 'ما لقيناش المكان هذا على الخريطة. اختار غيره.';
    });
  }

  Future<void> _go() async {
    final p = _chosen;
    if (p == null || !p.located || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    final (ok, msg) = await (widget.send ?? _serverSend)(p);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _sending = false;
      _error = msg.isEmpty ? 'ما وصلش للكابتن. جرّب مرة ثانية.' : msg;
    });
  }

  Widget _row(WhereNowPlace p) {
    final chosen = _chosen != null && _chosen!.name == p.name && _chosen!.address == p.address;
    return InkWell(
      onTap: () => _choose(p),
      child: Container(
        color: chosen ? const Color(0xffEEF5FF) : null,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: const Color(0xffF3F7FE), borderRadius: BorderRadius.circular(12)),
            child: Text(p.icon, style: const TextStyle(fontSize: 18)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(14.5, w: FontWeight.w800)),
              if (p.address.isNotEmpty && p.address != p.name)
                Text(p.address, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(12, w: FontWeight.w600, c: _muted)),
            ]),
          ),
          if (p.km != null) Text('${MidStops.km(p.km)} كم', style: _t(12.5, w: FontWeight.w800, c: _muted)),
        ]),
      ),
    );
  }

  Widget _header(String s) => Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 6), child: Text(s, style: _t(13, w: FontWeight.w900, c: _muted)));

  @override
  Widget build(BuildContext context) {
    final mine = widget.myPlaces ?? WhereNowPage.placesOf(favAddress, recentSearchesList, widget.car);
    final chosen = _chosen;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
              child: Row(children: [
                IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.arrow_forward_rounded, color: _navy)),
                Expanded(child: Text(widget.next ? 'وين ماشي بعدها؟' : 'وين ماشي توا؟', style: _t(20, w: FontWeight.w900))),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: const Color(0xffE6F0FF), borderRadius: BorderRadius.circular(12)),
                  child: Text(widget.meterText, style: _t(12.5, w: FontWeight.w900, c: _blue)),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                key: const ValueKey('where-now-field'),
                controller: _text,
                autofocus: false,
                textInputAction: TextInputAction.search,
                style: _t(15, w: FontWeight.w700),
                onChanged: (q) {
                  if (_chip != null) setState(() => _chip = _chipIcon = null);
                  _run(q);
                },
                decoration: InputDecoration(
                  hintText: 'دوّر على مكان: مطعم، صيدلية…',
                  hintStyle: _t(14, w: FontWeight.w600, c: _muted),
                  prefixIcon: const Icon(Icons.search_rounded, color: _muted),
                  suffixIcon: _text.text.isEmpty
                      ? null
                      : IconButton(
                          onPressed: () {
                            _text.clear();
                            setState(() => _chip = _chipIcon = null);
                            _run('');
                          },
                          icon: const Icon(Icons.close_rounded, color: _muted)),
                  filled: true,
                  fillColor: const Color(0xffF3F7FE),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
            SizedBox(
              height: 52,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                children: [
                  for (final c in whereNowChips)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: InkWell(
                        key: ValueKey('where-now-chip-${c.$2}'),
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => _tapChip(c),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _chip == c.$2 ? _blue : Colors.white,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: _chip == c.$2 ? _blue : _line),
                          ),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Text(c.$1, style: const TextStyle(fontSize: 14)),
                            const SizedBox(width: 4),
                            Text(c.$2, style: _t(13, w: FontWeight.w800, c: _chip == c.$2 ? Colors.white : _navy)),
                          ]),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView(padding: EdgeInsets.zero, children: [
                if (_searching) const Padding(padding: EdgeInsets.all(16), child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4)))),
                if (_results.isNotEmpty) ...[
                  _header(widget.car == null ? 'النتايج' : 'قريب من السيارة'),
                  for (final p in _results) _row(p),
                ] else if (!_searching && _text.text.trim().length >= 2)
                  Padding(padding: const EdgeInsets.all(16), child: Text('ما لقيناش شي بالاسم هذا. جرّب كلمة ثانية.', style: _t(13, c: _muted))),
                if (mine.isNotEmpty) ...[
                  _header('أماكنك'),
                  for (final p in mine) _row(p),
                ],
                const SizedBox(height: 120),
              ]),
            ),
            if (chosen != null || _error != null)
              Container(
                key: const ValueKey('where-now-bar'),
                padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.of(context).padding.bottom),
                decoration: BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .08), blurRadius: 16, offset: const Offset(0, -4))]),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (chosen != null)
                    Row(children: [
                      Text(chosen.icon, style: const TextStyle(fontSize: 17)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text('${chosen.name}${chosen.km == null ? '' : ' · ${MidStops.km(chosen.km)} كم'}',
                            key: const ValueKey('where-now-chosen'), maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(16, w: FontWeight.w900)),
                      ),
                    ]),
                  if (_error != null)
                    Padding(padding: const EdgeInsets.only(top: 2), child: Text(_error!, key: const ValueKey('where-now-error'), style: _t(13, c: const Color(0xffD92D20))))
                  else
                    Text('العداد يكمّل بنفس الحساب. ما فيش سعر جديد.', style: _t(12.5, w: FontWeight.w600, c: _muted)),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 52,
                    child: ElevatedButton(
                      key: const ValueKey('where-now-go'),
                      onPressed: chosen != null && chosen.located && !_sending ? _go : null,
                      style: ElevatedButton.styleFrom(backgroundColor: _blue, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                      child: _sending
                          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                          : Text('امشي لهنا', style: _t(16, w: FontWeight.w900, c: Colors.white)),
                    ),
                  ),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}
