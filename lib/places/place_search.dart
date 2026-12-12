import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;

import '../functions/functions.dart' show choosenLanguage, internet, mapType, mapkey, nominatimHeaders, packageName, signKey;
import '../functions/service_zones.dart';

/// One place the rider may choose. [lat]/[lng] are known only for a chosen Google place (see [PlaceSearch.locate]).
class FoundPlace {
  const FoundPlace({required this.id, required this.address, this.name, this.area, this.lat, this.lng, this.metres});

  final String id, address;
  final String? name, area;
  final double? lat, lng;

  /// from the car («وين ماشي توا؟»)
  final num? metres;

  /// two lines on a row: the place, then where it is
  String get title => name?.isNotEmpty == true ? name! : address;
  String get subtitle => name?.isNotEmpty == true ? (area ?? '') : '';

  Map<String, dynamic> toJson() => {'id': id, 'address': address, 'name': name, 'area': area, 'lat': lat, 'lng': lng, 'm': metres};

  static FoundPlace? from(Object? v) {
    if (v is! Map || '${v['address'] ?? ''}'.isEmpty) return null;
    return FoundPlace(
        id: '${v['id'] ?? ''}',
        address: '${v['address']}',
        name: v['name']?.toString(),
        area: v['area']?.toString(),
        lat: double.tryParse('${v['lat']}'),
        lng: double.tryParse('${v['lng']}'),
        metres: v['m'] is num ? v['m'] as num : null);
  }
}

/// The search behind every «وين ماشي؟» box (owner 2026-12-13: «أغلب الأشياء داخل مدينة مصراتة»): what is inside the
/// city the rider is in comes first; a wider answer (another city, for «سفر») is added only when the city has little.
class PlaceSearch {
  static const minLetters = 4;

  /// the city's own answers are enough from here on: no second question to Google
  static const enough = 3;
  static const _timeout = Duration(seconds: 8);

  /// tests give their own
  static Future<http.Response> Function(Uri url, Map<String, String> headers) get = (url, headers) => http.get(url, headers: headers).timeout(_timeout);
  static Box? Function(String name) box = (name) => Hive.isBoxOpen(name) ? Hive.box(name) : null;

  static Map<String, String> get _headers =>
      Platform.isAndroid ? {'X-Android-Package': '$packageName', 'X-Android-Cert': '$signKey'} : {'X-IOS-Bundle-Identifier': '$packageName'};

  /// the rectangle of the city [at] is in: «south,west|north,east»; null outside every city
  static String? cityBox(LatLng at) {
    final zones = <String, List<double>>{};
    for (final p in ServiceZones.polygons.value) {
      final id = p.polygonId.value.replaceFirst(RegExp(r'-\d+$'), '');
      final b = zones.putIfAbsent(id, () => [90, 180, -90, -180]);
      for (final q in p.points) {
        if (q.latitude < b[0]) b[0] = q.latitude;
        if (q.longitude < b[1]) b[1] = q.longitude;
        if (q.latitude > b[2]) b[2] = q.latitude;
        if (q.longitude > b[3]) b[3] = q.longitude;
      }
    }
    List<double>? best;
    for (final b in zones.values) {
      if (at.latitude < b[0] || at.latitude > b[2] || at.longitude < b[1] || at.longitude > b[3]) continue;
      if (best == null || (b[2] - b[0]) * (b[3] - b[1]) < (best[2] - best[0]) * (best[3] - best[1])) best = b;
    }
    return best == null ? null : '${best[0]},${best[1]}|${best[2]},${best[3]}';
  }

  /// The places for [query], the city's first. Null when the search could not be asked (no internet).
  static Future<List<FoundPlace>?> find(String query, {required LatLng near, String? session, bool fromCar = false}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    unawaited(ServiceZones.load());
    final city = cityBox(near);
    final key = [q.toLowerCase(), near.latitude.toStringAsFixed(fromCar ? 3 : 2), near.longitude.toStringAsFixed(fromCar ? 3 : 2), city ?? '-', fromCar ? 'car' : '', choosenLanguage].join('~');
    final kept = _cached('autocomplete_cache', key, const Duration(hours: 24));
    if (kept is List) return [for (final v in kept) if (FoundPlace.from(v) case final p?) p];
    try {
      final out = mapType == 'google' ? await _google(q, near, city, session, fromCar) : await _osm(q);
      if (out.isNotEmpty) _keep('autocomplete_cache', key, [for (final p in out) p.toJson()]);
      return out;
    } catch (e) {
      if (e is SocketException) internet = false;
      debugPrint('place search failed: ${e.runtimeType}');
      return null;
    }
  }

  static Future<List<FoundPlace>> _google(String q, LatLng near, String? city, String? session, bool fromCar) async {
    Future<List<FoundPlace>> ask(Map<String, String> where) async {
      final r = await get(
          Uri.https('maps.googleapis.com', '/maps/api/place/autocomplete/json', {
            'input': q,
            'key': '$mapkey',
            'language': '$choosenLanguage' == 'en' ? 'en' : 'ar',
            // sessiontoken (lowercase, as Google reads it): the typing and the chosen place are one search session
            if (session != null) 'sessiontoken': session,
            if (fromCar) 'origin': '${near.latitude},${near.longitude}',
            ...where,
          }),
          _headers);
      if (r.statusCode != 200) throw HttpException('places ${r.statusCode}');
      return [
        for (final e in (jsonDecode(utf8.decode(r.bodyBytes))['predictions'] as List? ?? const []))
          if (e is Map && '${e['description'] ?? ''}'.isNotEmpty)
            FoundPlace(
                id: '${e['place_id'] ?? ''}',
                address: _clean(e['description']),
                name: _clean(e['structured_formatting']?['main_text']),
                area: _clean(e['structured_formatting']?['secondary_text']),
                metres: e['distance_meters'] is num ? e['distance_meters'] as num : null),
      ];
    }

    final inside = city == null ? const <FoundPlace>[] : await ask({'locationrestriction': 'rectangle:$city'});
    if (inside.length >= enough) return inside;
    final ids = {for (final p in inside) p.id};
    // the countries Taxista works in: «طرابلس» is never Lebanon's
    final wide = await ask({'location': '${near.latitude},${near.longitude}', 'radius': '10000', 'components': 'country:ly|country:eg'});
    return [...inside, ...wide.where((p) => !ids.contains(p.id))];
  }

  static Future<List<FoundPlace>> _osm(String q) async {
    final r = await get(Uri.https('nominatim.openstreetmap.org', '/search', {'q': q, 'format': 'json'}), nominatimHeaders);
    return [
      for (final e in (jsonDecode(utf8.decode(r.bodyBytes)) as List? ?? const []))
        if (e is Map)
          FoundPlace(id: '${e['place_id']}', address: '${e['display_name']}', lat: double.tryParse('${e['lat']}'), lng: double.tryParse('${e['lon']}')),
    ];
  }

  /// Where [place] is: its own point, or Google's answer for its id (kept a week), asked twice before giving up.
  static Future<LatLng?> locate(FoundPlace place, {String? session}) async {
    if (place.lat != null && place.lng != null) return LatLng(place.lat!, place.lng!);
    if (place.id.isEmpty) return null;
    final kept = _point(_cached('geocoding_cache', 'place_details_${place.id}', const Duration(days: 7)));
    if (kept != null) return kept;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        // geometry only (the Basic price), in the same search session as the typing
        final r = await get(
            Uri.https('maps.googleapis.com', '/maps/api/place/details/json',
                {'placeid': place.id, 'key': '$mapkey', 'fields': 'geometry', if (session != null) 'sessiontoken': session}),
            _headers);
        final at = r.statusCode == 200 ? (jsonDecode(utf8.decode(r.bodyBytes))['result'] as Map?)?['geometry']?['location'] : null;
        final point = _point(at);
        if (point != null) {
          _keep('geocoding_cache', 'place_details_${place.id}', {'lat': point.latitude, 'lng': point.longitude});
          return point;
        }
      } catch (e) {
        debugPrint('place details failed: ${e.runtimeType}');
      }
    }
    return null;
  }

  static LatLng? _point(Object? v) {
    if (v is! Map) return null;
    final la = double.tryParse('${v['lat']}'), ln = double.tryParse('${v['lng']}');
    return la == null || ln == null ? null : LatLng(la, ln);
  }

  static String _clean(Object? v) => '${v ?? ''}'.replaceAll(RegExp('[‎‏]'), '').trim();

  // Both boxes hold {timestamp, data}; a copy goes in, so nothing on screen can change what is kept.
  static Object? _cached(String name, String key, Duration age) {
    try {
      final v = box(name)?.get(key);
      if (v is! Map) return null;
      final at = DateTime.fromMillisecondsSinceEpoch(v['timestamp'] as int? ?? 0);
      return DateTime.now().difference(at) < age ? v['data'] : null;
    } catch (_) {
      return null;
    }
  }

  static void _keep(String name, String key, Object data) {
    try {
      unawaited(box(name)?.put(key, {'timestamp': DateTime.now().millisecondsSinceEpoch, 'data': data}));
    } catch (_) {
      // a full or closed store: the next search simply asks again
    }
  }
}
