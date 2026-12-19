import 'dart:math' as math;

import '../functions/nav_eta.dart';
import 'jibli_models.dart';

/// What the «جيب لي» tracking screen shows, worked out from the order and the captain's place (design board A):
/// the phase, the search ring, «الكابتن عند الباب», the minutes to the next stop. No widgets here.
enum JibliPhase { searching, toStore, shopping, toRider, atDoor, delivered, expired, ended }

class JibliTrack {
  JibliTrack._();

  /// «الكابتن عند الباب» (owner's answer 6): closer than this to his door
  static const doorMeters = 80.0;

  /// the server's search rings (km) and how long each lasts, when it does not say
  static const defaultRings = <num>[3, 4, 5];
  static const ringSeconds = 60;

  static JibliPhase phase(JibliOrder o, {JbPoint? car}) => switch (o.status) {
        'searching' => JibliPhase.searching,
        'to_store' => JibliPhase.toStore,
        'shopping' => JibliPhase.shopping,
        'to_rider' => atDoor(o, car) ? JibliPhase.atDoor : JibliPhase.toRider,
        'delivered' => JibliPhase.delivered,
        'expired' => JibliPhase.expired,
        _ => JibliPhase.ended,
      };

  /// the captain is at his door: on the way to him and within [doorMeters]
  static bool atDoor(JibliOrder o, JbPoint? car) => o.status == 'to_rider' && car != null && o.drop != null && meters(car, o.drop!) <= doorMeters;

  static List<num> rings(JibliOrder o) => o.searchRings.isNotEmpty ? o.searchRings : defaultRings;

  /// which ring the search is on now: the server's, else a minute per ring from when he ordered
  static int ring(JibliOrder o, DateTime now) {
    final list = rings(o);
    if (o.searchRing != null) return o.searchRing!.clamp(0, list.length - 1);
    final from = o.createdAt;
    if (from == null) return 0;
    final s = now.toUtc().difference(from.toUtc()).inSeconds;
    return (s < 0 ? 0 : s ~/ ringSeconds).clamp(0, list.length - 1);
  }

  /// where the captain is going now: the store, then the rider
  static JbPoint? target(JibliOrder o) => switch (o.status) {
        'to_store' || 'shopping' => o.from,
        'to_rider' => o.drop,
        _ => null,
      };

  /// minutes to [to]: the captain's own navigation when it is on for this ride, else the distance at town speed
  static int? minutes({JbPoint? car, JbPoint? to, Map? driverNode, String rideId = '', DateTime? now}) {
    final nav = navEtaMinutes(driverNode, rideId, now: now);
    if (nav != null) return math.max(1, nav);
    if (car == null || to == null) return null;
    // the road is about a third longer than the straight line; about 28 km/h in town
    final km = meters(car, to) * 1.35 / 1000;
    return math.max(1, (km / 28 * 60).ceil());
  }

  /// the captain's place on his Firebase node (`l: [lat, lng]`), or null
  static JbPoint? carOf(Object? node) {
    if (node is! Map) return null;
    final l = node['l'];
    if (l is List && l.length >= 2 && l[0] is num && l[1] is num) {
      final p = JbPoint((l[0] as num).toDouble(), (l[1] as num).toDouble());
      return p.lat == 0 && p.lng == 0 ? null : p;
    }
    return null;
  }

  static double? bearingOf(Object? node) => node is Map && node['bearing'] is num ? (node['bearing'] as num).toDouble() : null;

  /// metres between two places (haversine)
  static double meters(JbPoint a, JbPoint b) {
    const r = 6371000.0;
    double rad(double d) => d * math.pi / 180;
    final dLat = rad(b.lat - a.lat), dLng = rad(b.lng - a.lng);
    final h = math.sin(dLat / 2) * math.sin(dLat / 2) + math.cos(rad(a.lat)) * math.cos(rad(b.lat)) * math.sin(dLng / 2) * math.sin(dLng / 2);
    return 2 * r * math.asin(math.min(1, math.sqrt(h)));
  }

  /// how far along [line] the car is: the index of the line's point nearest to it
  static int passedIndex(List<JbPoint> line, JbPoint? car) {
    if (car == null || line.length < 2) return 0;
    var best = 0;
    var bestD = double.infinity;
    for (var i = 0; i < line.length; i++) {
      final d = meters(line[i], car);
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    return best;
  }
}
