import 'package:flutter/material.dart';

import '../functions/freight_api.dart';
import '../functions/functions.dart' show userDetails, etaDetails, etaRequest;
import '../pages/onTripPage/map_page.dart' show addressList;
import '../functions/money_label.dart';
import '../functions/intercity_api.dart' show IcPlace;
import '../functions/parcel_api.dart';
import '../functions/tow_api.dart';
import '../pages/NavigatorPages/history_again.dart';
import '../pages/freight/freight_page.dart';
import '../pages/onTripPage/booking_confirmation.dart';
import '../pages/onTripPage/booking_confirmation/models/ride_pricing_mode.dart';
import '../favorites/favorites_first.dart';
import '../supply/supply_api.dart';
import '../women/women_ride.dart';
import '../pages/parcels/parcel_page.dart';
import '../pages/tow/tow_page.dart';
import 'voice_assistant_api.dart';
import 'voice_companion.dart';

/// From the confirmed order to the app's own booking: the same globals and the same screens as a destination
/// chosen by hand (HistoryAgain.fill), or the service's own page. Nothing is requested here: a service chosen
/// by voice has the booking screen confirm the trip and press its own button, with every check it has.
class VoiceBooking {
  /// the server says who has the assistant (the admin's switch: off, the test accounts, everyone)
  static bool get available {
    final v = userDetails['voice_assistant'];
    return v is Map && v['available'] == true;
  }

  /// tests replace it (the real screen needs the map and the server)
  static void Function(BuildContext context) openBooking =
      (context) => Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => BookingConfirmation()), (_) => false);

  /// «مشوار مفتوح» (owner 2026-12-15): the open ride's own screen, booked by itself; tests replace it
  static void Function(BuildContext context) openOpenRide =
      (context) => Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => BookingConfirmation(type: 2)), (_) => false);

  /// the parcel page filled from his words, sending itself once its price is there; tests replace it
  static void Function(BuildContext context, ParcelHome home, VoiceOrder order) openParcel = (context, home, order) => ParcelPage.open(context,
      home: home,
      pick: _place(order.from!),
      pickIsHere: order.from!.here,
      drop: _place(order.to!),
      receiverName: order.receiverName,
      receiverPhone: order.receiverPhone,
      size: 'medium',
      needsCode: order.code,
      autoSend: true);

  /// tests move the clock
  static DateTime Function() now = DateTime.now;

  static String? _wanted;
  static DateTime? _wantedAt;

  /// «نبي موتو»: the booking screen that opens next starts on the moto service, when the city has one
  static void want(String? service) {
    _wanted = service;
    _wantedAt = service == null ? null : now();
    _confirmAt = _confirmedAt = null; // a booking by voice sets its own after this
    if (service == null) _pressAt = null; // a refused place: no press later either
  }

  static ({String route, DateTime at, List details})? _quoted;

  static String _route() =>
      addressList.map((a) => '${a.type}:${a.latlng.latitude.toStringAsFixed(5)},${a.latlng.longitude.toStringAsFixed(5)}').join('|');

  /// The prices the assistant just read him, for this same trip (one drop, under 90 s old): the booking screen
  /// takes them instead of asking the server again (owner 2026-12-19: on a weak network that second quote was
  /// the slow part after «تمام»). Once.
  static List? takeQuote() {
    final q = _quoted;
    _quoted = null;
    if (q == null || now().difference(q.at) > const Duration(seconds: 90) || q.route != _route()) return null;
    return List.of(q.details);
  }

  static bool isMoto(Object? service) {
    if (service is! Map) return false;
    final name = '${service['name'] ?? ''}', icon = '${service['icon'] ?? ''}'.toLowerCase();
    return name.contains('موتو') || name.toLowerCase().contains('moto') || icon.contains('moto') || icon.contains('bike');
  }

  static bool _auto = false;

  /// called once by the booking screen when its services arrive: [chosen] unless a service was asked for
  /// by voice a moment ago and the list has it
  static int? pick(List services, int? chosen) {
    final wanted = _wanted, at = _wantedAt, auto = _auto;
    want(null);
    _auto = false;
    if (wanted == null || at == null || now().difference(at) > const Duration(minutes: 1)) return chosen;
    if (wanted == 'open') {
      _pressAt = auto ? now() : null; // the open ride keeps the screen's own service
      return chosen;
    }
    if (wanted == 'moto' && !auto) {
      final i = services.indexWhere((s) => isMoto(s) && !(s is Map && s['coming_soon'] == true));
      return i >= 0 ? i : chosen;
    }
    // chosen by voice after the prices: the same service, then the screen presses its own button once
    final c = choicesOf(services, moto: wanted == 'moto').where((c) => c.key == wanted).firstOrNull;
    if (c == null) return chosen;
    _pressAt = auto ? now() : null;
    return c.index;
  }

  static DateTime? _pressAt, _pressedAt, _confirmAt, _confirmedAt;

  /// booked by voice: the trip he said and heard read back is confirmed by the booking screen itself, once
  /// (owner 2026-12-18: «تمام» was said and the app stayed on the trip's details, a minute at most)
  static bool get confirmPending => _confirmAt != null && now().difference(_confirmAt!) < const Duration(minutes: 1);

  /// the booking screen asks while it shows the trip's details: true once after a booking by voice; its
  /// prices come next, and [pick] then has it press its own button
  static bool takeConfirm() {
    final p = confirmPending;
    _confirmAt = null;
    if (p) _confirmedAt = now();
    return p;
  }

  /// a service chosen by voice waits for the screen to press its own button (a minute at most)
  static bool get pressPending => _pressAt != null && now().difference(_pressAt!) < const Duration(minutes: 1);

  /// the booking screen asks once its prices are on screen: true once after a service chosen by voice
  static bool takePress() {
    final p = pressPending;
    _pressAt = null;
    if (p) _pressedAt = now();
    return p;
  }

  /// owner 2026-12-17: booked by voice, the trip's details and the price screen are never shown; a cover says
  /// «نبحثولك…» until the search screen comes up over it (or 10 s, when the request could not go: the screen's
  /// own message is then seen)
  static bool get covering =>
      confirmPending || pressPending || _recent(_confirmedAt) || _recent(_pressedAt);

  static bool _recent(DateTime? at) => at != null && now().difference(at) < const Duration(seconds: 10);

  /// the screen asked to press once; it re-checks a moment later, when its own quote may have just started
  static bool queued = false;

  /// the services the assistant offers: the first fixed price and the first «مفاوضة» (or the moto alone)
  static List<VoiceChoice> choicesOf(List services, {bool moto = false}) {
    final out = <VoiceChoice>[];
    for (var i = 0; i < services.length; i++) {
      final s = services[i];
      if (s is! Map || s['coming_soon'] == true || WomenRide.isWomen(s) || isMoto(s) != moto) continue;
      final key = moto ? 'moto' : (RidePricingMode.fromService(s) == RidePricingMode.riderOffer ? 'offer' : 'fixed');
      if (out.any((c) => c.key == key)) continue;
      final fare = double.tryParse('${(s['has_discount'] == true ? s['discounted_totel'] : s['total']) ?? ''}') ?? 0;
      if (fare <= 0) continue;
      out.add(VoiceChoice(
          key: key, index: i, name: '${s['name'] ?? ''}', price: moneyText(fare, s['currency'], arabic: true), amount: fare, currency: s['currency']?.toString()));
    }
    out.sort((a, b) => a.key == 'fixed' ? -1 : (b.key == 'fixed' ? 1 : 0));
    return out;
  }

  /// tests replace it (the real quote needs the server)
  static Future<List<VoiceChoice>> Function(VoiceOrder order) quote = _quote;

  static Future<List<VoiceChoice>> _quote(VoiceOrder order) async {
    final from = order.from, to = order.to;
    if (from == null || to == null) return const [];
    if (order.service == 'parcel') return _parcelQuote(from, to);
    if (!(order.service == 'taxi' || order.service == 'moto')) return const [];
    HistoryAgain.fill(_place(from), _place(to), stops: [for (final s in order.stops) _place(s)]);
    _quoted = null;
    final r = await etaRequest(outstation: false);
    if (r != true) return const [];
    if (order.stops.isEmpty) _quoted = (route: _route(), at: now(), details: List.of(etaDetails));
    return choicesOf(etaDetails, moto: order.service == 'moto');
  }

  /// his word after the prices: the booking screen opens on that service and books it with its own button
  /// his favourite captain free within 3 km of the pickup, nearest first, and the place it is near
  static Future<VoiceFav?> favourite(VoiceOrder order,
      {Future<Map<String, dynamic>?> Function(double, double)? around, Future<String?> Function(double, double)? near}) async {
    final from = order.from;
    if (from == null || order.service != 'taxi') return null;
    final d = await (around ?? SupplyApi.mapAround)(from.lat, from.lng);
    final list = d?['favorites'];
    if (list is! List) return null;
    for (final f in list.map(FavCaptain.from).whereType<FavCaptain>()) {
      final km = f.km;
      if (f.busy || f.far || f.lat == null || f.lng == null || km == null || km > 3) continue;
      return VoiceFav(
        id: f.id,
        lat: f.lat!,
        lng: f.lng!,
        name: f.nameHidden ? null : f.firstName,
        minutes: f.eta,
        near: await (near ?? VoiceAssistantApi().near)(f.lat!, f.lng!),
      );
    }
    return null;
  }

  /// a parcel's price for a medium one, the page's own first size
  static Future<List<VoiceChoice>> _parcelQuote(VoicePlace from, VoicePlace to) async {
    if (ParcelApi.notifier.value == null) await ParcelApi.refresh(from.lat, from.lng);
    final home = ParcelApi.notifier.value;
    if (home == null || !home.enabled) return const [];
    final r = await ParcelApi.quote(from.lat, from.lng, to.lat, to.lng, 'medium');
    final price = r.ok && r.data is Map ? (r.data as Map)['price'] : null;
    if (price is! num || price <= 0) return const [];
    return [VoiceChoice(key: 'parcel', index: 0, name: 'توصيل', price: moneyText(price, home.currency, arabic: true), amount: price.toDouble(), currency: home.currency)];
  }

  /// his word after the prices: the booking opens on that service and books it with its own button
  static void book(BuildContext context, VoiceOrder order, VoiceChoice c, {int? fav}) {
    final from = order.from, to = order.to;
    if (from == null || to == null) return;
    if (order.service == 'parcel') {
      final home = ParcelApi.notifier.value;
      if (home == null || !context.mounted) return;
      final nav = Navigator.of(context);
      nav.pop();
      openParcel(nav.context, home, order);
      return;
    }
    HistoryAgain.fill(_place(from), _place(to), stops: [for (final s in order.stops) _place(s)]);
    want(c.key);
    _auto = true;
    _confirmAt = now();
    _confirmedAt = _pressedAt = null;
    FavoritesFirst.voice(fav);
    VoiceCompanion.start();
    if (context.mounted) openBooking(context);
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
      case 'open':
        // his pickup only: the destination is told to the captain
        HistoryAgain.fill(pick, pick);
        addressList.removeWhere((a) => a.type == 'drop');
        want('open');
        _auto = true;
        if (!context.mounted) return false;
        openOpenRide(context);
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
