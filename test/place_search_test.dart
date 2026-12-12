import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:taxista/functions/functions.dart' as app;
import 'package:taxista/functions/service_zones.dart';
import 'package:taxista/places/place_search.dart';

/// Owner 2026-12-13: what he types is looked for inside the city first, and a tapped result always answers.
void main() {
  const misrata = LatLng(32.37, 15.09);
  Polygon ring(String id, double s, double w, double n, double e) =>
      Polygon(polygonId: PolygonId(id), points: [LatLng(s, w), LatLng(s, e), LatLng(n, e), LatLng(n, w)]);
  http.Response found(List<String> names) => http.Response.bytes(
      utf8.encode(jsonEncode({
        'status': 'OK',
        'predictions': [for (final n in names) {'place_id': 'id-$n', 'description': '$n، مصراتة\u200e، ليبيا', 'structured_formatting': {'main_text': n, 'secondary_text': 'مصراتة\u200e، ليبيا'}}],
      })),
      200);

  late List<Uri> asked;
  setUp(() {
    app.mapType = 'google';
    asked = [];
    ServiceZones.polygons.value = {ring('zone-a-0', 32.1, 14.8, 32.6, 15.4), ring('zone-b-0', 32.6, 12.9, 33.0, 13.6)};
    PlaceSearch.box = (_) => null;
  });

  test('the city of the rider: its own rectangle, none outside every city', () {
    expect(PlaceSearch.cityBox(misrata), '32.1,14.8|32.6,15.4');
    expect(PlaceSearch.cityBox(const LatLng(30.0, 31.2)), isNull);
  });

  test('a search with enough answers in the city asks for the city only', () async {
    PlaceSearch.get = (u, _) async {
      asked.add(u);
      return found(['صيدلية النعاس', 'صيدلية اركان', 'صيدلية العاصمة']);
    };
    final r = (await PlaceSearch.find('صيدلية', near: misrata, session: 's'))!;
    expect(r.length, 3);
    expect(asked.length, 1);
    expect(asked.single.queryParameters['locationrestriction'], 'rectangle:32.1,14.8|32.6,15.4');
    expect(asked.single.queryParameters.containsKey('location'), isFalse, reason: 'Google refuses both together');
    expect(asked.single.queryParameters['input'], 'صيدلية');
    expect(r.first.title, 'صيدلية النعاس');
    expect(r.first.subtitle, 'مصراتة، ليبيا');
  });

  test('few answers in the city: the city first, then the wider ones, each once', () async {
    PlaceSearch.get = (u, _) async {
      asked.add(u);
      return u.queryParameters.containsKey('locationrestriction') ? found(['شارع طرابلس']) : found(['طرابلس', 'شارع طرابلس']);
    };
    final r = (await PlaceSearch.find('طرابلس', near: misrata))!;
    expect([for (final p in r) p.title], ['شارع طرابلس', 'طرابلس']);
    expect(asked.last.queryParameters['components'], 'country:ly|country:eg');
  });

  test('a result is found without a search session too, and asked twice before giving up', () async {
    var n = 0;
    PlaceSearch.get = (u, _) async {
      asked.add(u);
      return ++n == 1 ? http.Response('', 500) : http.Response(jsonEncode({'result': {'geometry': {'location': {'lat': 32.4, 'lng': 15.1}}}}), 200);
    };
    expect(await PlaceSearch.locate(const FoundPlace(id: 'x', address: 'a')), const LatLng(32.4, 15.1));
    expect(asked.length, 2);
    PlaceSearch.get = (u, _) async => throw Exception('no net');
    expect(await PlaceSearch.locate(const FoundPlace(id: 'y', address: 'a')), isNull);
  });

  test('no internet: null (the page says so), never an empty answer', () async {
    PlaceSearch.get = (u, _) async => throw Exception('no net');
    expect(await PlaceSearch.find('مستشفى', near: misrata), isNull);
  });

  test('the same search again is free, whole after a restart, and the page cannot spoil it', () async {
    final store = _Store();
    PlaceSearch.box = (_) => store;
    PlaceSearch.get = (u, _) async {
      asked.add(u);
      return found(['أ', 'ب', 'ج']);
    };
    final first = (await PlaceSearch.find('مطعم هيثم', near: misrata))!;
    first.clear();
    store.restart();
    final again = (await PlaceSearch.find('مطعم هيثم', near: misrata))!;
    expect([for (final p in again) p.title], ['أ', 'ب', 'ج']);
    expect(asked.length, 1);
  });
}

class _Store extends Fake implements Box {
  Map<dynamic, dynamic> data = {};

  @override
  dynamic get(dynamic key, {dynamic defaultValue}) => data[key];

  @override
  Future<void> put(dynamic key, dynamic value) async => data[key] = value;

  /// what a phone restart gives back: plain maps, no types
  void restart() => data = Map<dynamic, dynamic>.from(jsonDecode(jsonEncode(data)) as Map);
}
