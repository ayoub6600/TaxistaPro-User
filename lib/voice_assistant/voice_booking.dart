import 'package:flutter/material.dart';

import '../functions/freight_api.dart';
import '../functions/functions.dart' show userDetails;
import '../functions/intercity_api.dart' show IcPlace;
import '../functions/parcel_api.dart';
import '../functions/tow_api.dart';
import '../pages/NavigatorPages/history_again.dart';
import '../pages/freight/freight_page.dart';
import '../pages/onTripPage/booking_confirmation.dart';
import '../pages/parcels/parcel_page.dart';
import '../pages/tow/tow_page.dart';
import 'voice_assistant_api.dart';

/// From the confirmed order to the app's own booking: the same globals and the same price screen as a
/// destination chosen by hand (HistoryAgain.fill), or the service's own page. Nothing is requested here:
/// the rider sees the price and presses the real button himself.
class VoiceBooking {
  /// the server says who has the assistant (the admin's switch: off, the test accounts, everyone)
  static bool get available {
    final v = userDetails['voice_assistant'];
    return v is Map && v['available'] == true;
  }

  /// tests replace it (the real screen needs the map and the server)
  static void Function(BuildContext context) openBooking =
      (context) => Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => BookingConfirmation()), (_) => false);

  /// tests move the clock
  static DateTime Function() now = DateTime.now;

  static String? _wanted;
  static DateTime? _wantedAt;

  /// «نبي موتو»: the booking screen that opens next starts on the moto service, when the city has one
  static void want(String? service) {
    _wanted = service;
    _wantedAt = service == null ? null : now();
  }

  static bool isMoto(Object? service) {
    if (service is! Map) return false;
    final name = '${service['name'] ?? ''}', icon = '${service['icon'] ?? ''}'.toLowerCase();
    return name.contains('موتو') || name.toLowerCase().contains('moto') || icon.contains('moto') || icon.contains('bike');
  }

  /// called once by the booking screen when its services arrive: [chosen] unless a service was asked for
  /// by voice a moment ago and the list has it
  static int? pick(List services, int? chosen) {
    final wanted = _wanted, at = _wantedAt;
    want(null);
    if (wanted != 'moto' || at == null || now().difference(at) > const Duration(minutes: 1)) return chosen;
    final i = services.indexWhere((s) => isMoto(s) && !(s is Map && s['coming_soon'] == true));
    return i >= 0 ? i : chosen;
  }

  static IcPlace _place(VoicePlace p) => IcPlace(p.lat, p.lng, p.text);

  /// Opens what the order asks for; false when it cannot (a place is missing, the service is closed here).
  static Future<bool> open(BuildContext context, VoiceOrder order) async {
    final from = order.from;
    if (from == null) return false;
    final pick = _place(from);
    final nav = Navigator.of(context);
    switch (order.service) {
      case 'tow':
        if (TowApi.notifier.value == null) await TowApi.refresh(pick.lat, pick.lng);
        final home = TowApi.notifier.value;
        if (home == null || !home.enabled || !nav.mounted) return false;
        nav.pop();
        await TowPage.open(nav.context, home: home, pick: pick);
        return true;
      case 'freight':
        if (FreightApi.notifier.value == null) await FreightApi.refresh(pick.lat, pick.lng);
        final home = FreightApi.notifier.value;
        if (home == null || !home.enabled || !nav.mounted) return false;
        nav.pop();
        await FreightPage.open(nav.context, home: home, pick: pick);
        return true;
      case 'parcel':
        if (ParcelApi.notifier.value == null) await ParcelApi.refresh(pick.lat, pick.lng);
        final home = ParcelApi.notifier.value;
        if (home == null || !home.enabled || !nav.mounted) return false;
        nav.pop();
        await ParcelPage.open(nav.context, home: home, pick: pick, pickIsHere: from.here, drop: order.to == null ? null : _place(order.to!));
        return true;
    }
    final to = order.to;
    if (to == null) return false;
    HistoryAgain.fill(pick, _place(to), stops: [for (final s in order.stops) _place(s)]);
    want(order.service == 'moto' ? 'moto' : null);
    if (!context.mounted) return false;
    openBooking(context);
    return true;
  }
}
