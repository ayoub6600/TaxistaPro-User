import 'dart:async';

import '../trips/destination_change.dart' show DestinationChangeState;
import '../trips/mid_stops.dart' show MidStopState;
import 'functions.dart';
import 'pulse_api.dart' show PickupChangeState;

/// «أكثر من رحلة في نفس الوقت» (owner 2026-12-13): a rider may leave a ride that is searching or on its way, ask for
/// another one, and come back to any of them from the home page.
///
/// The app shows one ride at a time ([userRequestData]). A ride he left is [aside]: an answer from the server never
/// opens it again by itself; its card on the home page ([live]) does.
class RiderRides {
  RiderRides._();

  /// rides at the same time, as the administration set it (an older server: 1 or 2)
  static int get most => int.tryParse('${userDetails['rider_active_ride_max'] ?? userDetails['rider_active_ride_limit'] ?? 1}') ?? 1;
  static bool get many => most > 1;

  static final Set<String> aside = {};

  /// a ride that finished while he was on the home page: its bill and its rating open there
  static String? ended;

  static String? _who;

  static bool _yes(Object? v) => v == true || v == 1 || '$v' == '1';
  static bool later(Map ride) => _yes(ride['is_later']);

  static String? idOf(Object? ride) {
    final id = ride is Map ? ride['id']?.toString() : null;
    return id == null || id.isEmpty ? null : id;
  }

  static List<Map> get live => [for (final r in activeRiderBookings) if (r is Map && !later(r)) r];
  static List<Map> get booked => [for (final r in activeRiderBookings) if (r is Map && later(r)) r];

  /// the ride on the screen goes on without it (searching or with its captain)
  static bool get canLeave => many && userRequestData.isNotEmpty && userRequestData['is_completed'] != 1;

  static void leave() {
    final id = idOf(userRequestData);
    if (id != null) aside.add(id);
    userRequestData = {};
    requestStreamStart?.cancel();
    requestStreamEnd?.cancel();
    rideStreamStart?.cancel();
    rideStreamUpdate?.cancel();
    requestStreamStart = requestStreamEnd = null;
    rideStreamStart = rideStreamUpdate = null;
    chatList.clear();
    // the captain's questions belong to the ride he left
    PickupChangeState.clear();
    DestinationChangeState.clear();
    MidStopState.clear();
    unawaited(getActiveRiderBookings());
  }

  /// the ride to read the account for: the one asked for, else the one on the screen
  static String? reading(Object? asked) {
    final id = asked?.toString().trim() ?? '';
    if (id.isNotEmpty) return id;
    final open = many && userRequestData['is_completed'] != 1 ? idOf(userRequestData) : null;
    aside.remove(open);
    return open;
  }

  /// [user] as the server answered: which ride the screen shows now. The server names its newest ride, which is not
  /// always the one he is looking at. False: this answer is about a ride he left, the screen stays as it is.
  static bool settle(Map user, {required String? read, required String? open}) {
    final who = idOf(user);
    if (who != _who) {
      _who = who; // another account on this phone
      aside.clear();
      ended = null;
    }
    if (!many) return true;
    if (read == null && open != null && userRequestData['is_completed'] != 1) return false; // opened while it was asked
    if (read != null && read != open && aside.contains(read)) {
      user['onTripRequest'] = user['metaRequest'] = null;
      return false;
    }
    for (final key in const ['onTripRequest', 'metaRequest']) {
      final ride = user[key];
      final id = ride is Map ? idOf(ride['data']) : null;
      if (id == null) continue;
      if (read != null ? id != read : aside.contains(id)) user[key] = null;
    }
    return true;
  }

  /// the list was read: every ride but the one on the screen is a card; one he had left on its way that is gone from
  /// it is finished
  static void listed(List before, List now) {
    if (!many) return;
    final open = idOf(userRequestData);
    final ids = {for (final r in now) idOf(r)};
    for (final r in before) {
      final id = idOf(r);
      if (id != null && id != open && aside.contains(id) && _yes(r['is_trip_start']) && !ids.contains(id)) ended = id;
    }
    for (final r in now) {
      final id = r is Map && !later(r) ? idOf(r) : null;
      if (id != null && id != open) aside.add(id);
    }
  }

  /// reads one of them and puts it on the screen
  static Future<bool> open(String id) async {
    aside.remove(id);
    final ok = await getUserDetails(id: id) == true && idOf(userRequestData) == id;
    if (!ok) aside.add(id);
    return ok;
  }
}
