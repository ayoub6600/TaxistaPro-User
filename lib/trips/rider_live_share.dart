import 'package:firebase_database/firebase_database.dart';

/// Owner 2026-12-10: the captain sees where the rider really is (not only the pin he asked from), from the
/// acceptance until the trip starts. The phone writes `requests/<id>/rider_live` {lat, lng, at} at most
/// every 10 seconds, and only while the ride waits for him.
class RiderLiveShare {
  static DateTime? _last;
  static double? _lat, _lng;

  /// should this ride share the rider's place now?
  static bool active(Map ride) {
    bool yes(Object? v) => v == 1 || v == true || '$v' == '1';
    return ride['id'] != null &&
        ride['accepted_at'] != null &&
        !yes(ride['is_trip_start']) &&
        !yes(ride['is_completed']) &&
        !yes(ride['is_cancelled']);
  }

  /// a write is due: 10 seconds since the last one and moved 15 m, or 60 seconds anyway
  static bool due(DateTime now, double lat, double lng) {
    if (_last == null || _lat == null) return true;
    final secs = now.difference(_last!).inSeconds;
    if (secs >= 60) return true;
    if (secs < 10) return false;
    // ~15 m in degrees, good enough for a city
    return ((lat - _lat!).abs() + (lng - _lng!).abs()) > 0.00014;
  }

  static void tick(Map ride, double lat, double lng) {
    if (!active(ride)) return;
    final now = DateTime.now();
    if (!due(now, lat, lng)) return;
    _last = now;
    _lat = lat;
    _lng = lng;
    FirebaseDatabase.instance
        .ref('requests/${ride['id']}/rider_live')
        .set({'lat': lat, 'lng': lng, 'at': ServerValue.timestamp}).catchError((_) {});
  }

  static void reset() => _last = _lat = _lng = null;
}
