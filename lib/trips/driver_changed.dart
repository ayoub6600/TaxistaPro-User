/// «تبدّل كابتن رحلتك» (board «اعطي رحلتك لكابتن», screens 6 and 6ب, approved 2026-12-05): a captain
/// handed the rider's booked ride to another captain. The rider is only told; he may cancel for free
/// with the cancel the app already has.
///
/// The server marks the ride in its scheduled payload (scheduled/upcoming, scheduled/{id}, and the
/// open bookings when it sends it there too) with `driver_changed: {name, car, rating, at}` until the
/// rider says «تمام» (POST scheduled/{id}/driver-change-seen). A ride without it shows nothing, and
/// a missing field shows nothing in its place. The card itself is in driver_changed_card.dart.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../functions/functions.dart' show activeRiderBookings, bearerToken, upcomingScheduledRides, url, valueNotifierHome;
import '../functions/schedule_time.dart' show parseTripStart;
import '../functions/tr.dart';

bool _yes(Object? v) => v == true || v == 1 || '$v' == '1' || '$v' == 'true';

String? _text(Object? v) {
  final s = v?.toString().trim();
  return s == null || s.isEmpty || s == 'null' ? null : s;
}

double? _rating(Object? v) {
  final r = v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
  return r != null && r > 0 ? r : null;
}

/// May the rider still cancel (or move) this booking from «الرحلات القادمة»? Not once it is about to
/// start (ready) or running (active): the server's own BLOCKS_AVAILABILITY gate.
bool scheduledRideManageable(Map item) {
  final status = item['scheduled_status'];
  return status != 'ready' && status != 'active';
}

/// One ride whose captain changed and the rider has not said «تمام» yet.
@immutable
class DriverChange {
  const DriverChange({
    required this.requestId,
    this.name,
    this.car,
    this.rating,
    this.at,
    this.start,
    this.canCancel = true,
  });

  final String requestId;

  /// the new captain, his car («كيا ريو فضي») and his stars, as the server wrote them
  final String? name;
  final String? car;
  final double? rating;

  /// when the change happened: a second change of the same ride is a new card
  final String? at;

  /// the ride's start (market wall clock), for «(بكرة 7:30)»
  final DateTime? start;

  /// «إلغاء ببلاش» only while the app's own cancel can still do it (not once the ride is «ready»)
  final bool canCancel;

  /// what «تمام» hides: this change of this ride
  String get key => '$requestId|${at ?? ''}';

  /// The change on this ride, or null: no `driver_changed`, or the ride is no longer waiting for its
  /// captain (cancelled, done, started, released).
  static DriverChange? fromRide(Object? ride) {
    if (ride is! Map) return null;
    final raw = ride['driver_changed'];
    final details = raw is Map ? raw : null;
    if (details == null ? !_yes(raw) : details.isEmpty) return null;
    final id = _text(ride['id']);
    if (id == null || !_waiting(ride)) return null;
    return DriverChange(
      requestId: id,
      name: _text(details?['name']),
      car: _text(details?['car']),
      rating: _rating(details?['rating']),
      at: _text(details?['at']),
      start: parseTripStart(ride),
      canCancel: scheduledRideManageable(ride),
    );
  }

  /// still a booking waiting for its captain
  static bool _waiting(Map ride) {
    if (_yes(ride['is_cancelled']) || _yes(ride['is_completed'])) return false;
    if (_yes(ride['is_driver_started']) || _yes(ride['is_trip_start'])) return false;
    if (ride.containsKey('is_later') && !_yes(ride['is_later'])) return false;
    if (ride.containsKey('driver_id') && ride['driver_id'] == null) return false;
    const over = ['active', 'completed', 'cancelled', 'expired'];
    return !over.contains('${ride['scheduled_status'] ?? ''}');
  }

  /// «بكرة 7:30», «اليوم 7:30», «السبت 7:30»; empty without the ride's time
  String whenLabel({DateTime? now}) {
    final t = start;
    if (t == null) return '';
    final n = now ?? DateTime.now();
    final days = DateTime(t.year, t.month, t.day).difference(DateTime(n.year, n.month, n.day)).inDays;
    final weekdays = [
      tr('الاثنين', 'Monday'),
      tr('الثلاثاء', 'Tuesday'),
      tr('الأربعاء', 'Wednesday'),
      tr('الخميس', 'Thursday'),
      tr('الجمعة', 'Friday'),
      tr('السبت', 'Saturday'),
      tr('الأحد', 'Sunday'),
    ];
    final day = days <= 0 ? tr('اليوم', 'Today') : (days == 1 ? tr('بكرة', 'Tomorrow') : weekdays[t.weekday - 1]);
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    return '$day $h:${t.minute.toString().padLeft(2, '0')}';
  }

  /// «تبدّل كابتن رحلتك (بكرة 7:30)»
  String title({DateTime? now}) {
    final when = whenLabel(now: now);
    final base = tr('تبدّل كابتن مشوارك', 'Your captain changed');
    return when.isEmpty ? base : '$base ($when)';
  }

  /// «الكابتن علي» and «كيا ريو فضي» (the stars are drawn apart, with their icon)
  List<String> get details => [
        if (name != null) tr('الكابتن $name', 'Captain $name'),
        if (car != null) car!,
      ];

  /// «4.9»
  String? get ratingText => rating?.toStringAsFixed(1);
}

/// POST api/v1/request/scheduled/{id}/driver-change-seen
class DriverChangeApi {
  static Future<bool> seen(String requestId) async {
    try {
      final r = await http.post(
        Uri.parse('${url}api/v1/request/scheduled/$requestId/driver-change-seen'),
        headers: {
          'Authorization': 'Bearer ${bearerToken.isEmpty ? '' : bearerToken[0].token}',
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
      ).timeout(const Duration(seconds: 15));
      return r.statusCode == 200;
    } catch (_) {
      return false;
    }
  }
}

/// What «تمام» already hid, and which rides have a change to show.
class DriverChangeState {
  /// the changes the rider said «تمام» to in this run of the app (until the server stops sending them)
  static final ValueNotifier<Set<String>> seen = ValueNotifier<Set<String>>(<String>{});

  /// the server call behind «تمام» (tests replace it)
  static Future<bool> Function(String requestId) send = DriverChangeApi.seen;

  /// the rides the home screen knows: the scheduled list and the open bookings
  static List<Object?> get homeRides => [...upcomingScheduledRides, ...activeRiderBookings];

  /// every change still to show, the earliest ride first; one per ride
  static List<DriverChange> pending(Iterable<Object?> rides, {Set<String>? seen}) {
    final hidden = seen ?? DriverChangeState.seen.value;
    final closed = <String>{};
    final byRide = <String, DriverChange>{};
    for (final ride in rides) {
      if (ride is! Map || ride.isEmpty) continue;
      final id = _text(ride['id']);
      if (id == null) continue;
      // the same ride in both lists: either one saying it is over wins
      if (!DriverChange._waiting(ride)) closed.add(id);
      final change = DriverChange.fromRide(ride);
      if (change != null && !hidden.contains(change.key)) byRide.putIfAbsent(id, () => change);
    }
    final out = byRide.values.where((c) => !closed.contains(c.requestId)).toList();
    final far = DateTime(9999);
    out.sort((a, b) => (a.start ?? far).compareTo(b.start ?? far));
    return out;
  }

  static DriverChange? firstPending(Iterable<Object?> rides, {Set<String>? seen}) {
    final all = pending(rides, seen: seen);
    return all.isEmpty ? null : all.first;
  }

  /// the change on this ride still to show, from what the home screen knows
  static DriverChange? pendingFor(Object? requestId) {
    final id = _text(requestId);
    if (id == null) return null;
    for (final c in pending(homeRides)) {
      if (c.requestId == id) return c;
    }
    return null;
  }

  /// the change on this one ride (a card of «الرحلات القادمة»)
  static DriverChange? pendingIn(Object? ride) {
    final c = DriverChange.fromRide(ride);
    return c == null || seen.value.contains(c.key) ? null : c;
  }

  /// «تمام»: the server is told, then the card goes. A failed call still hides it here; the
  /// server keeps it and shows it again next time the app starts.
  static Future<bool> acknowledge(DriverChange change) async {
    var ok = false;
    try {
      ok = await send(change.requestId);
    } catch (_) {}
    seen.value = {...seen.value, change.key};
    valueNotifierHome.incrementNotifier();
    return ok;
  }
}

/// The rider's push «تبدّل كابتن رحلتك (بكرة 7:30)»: push_type `scheduled-ride` with
/// `driver_changed = '1'` and the ride's `request_id`.
class DriverChangePush {
  static bool handles(Map<String, dynamic>? data) =>
      data != null && data['push_type']?.toString() == 'scheduled-ride' && _yes(data['driver_changed']);

  static String? requestIdOf(Map<String, dynamic> data) => _text(data['request_id']);

  static ({String? rideId})? _open;

  /// a tapped push: the home screen opens that ride once it is up
  static void requestOpen(Map<String, dynamic> data) => _open = (rideId: requestIdOf(data));

  /// read once by the home screen
  static ({String? rideId})? takeOpen() {
    final open = _open;
    _open = null;
    return open;
  }
}
