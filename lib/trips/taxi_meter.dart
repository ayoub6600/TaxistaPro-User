import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../functions/functions.dart' show bearerToken, url;
import '../functions/live_queries.dart' show watchRideLeaves;
import '../functions/open_ride_sheet.dart' show OpenRideSheet;

/// «🚕 عداد تاكسيستا» (owner 2026-12-11): the ride's `meter` from the server (RideMeter::present) — its state and the
/// city's rates, the very numbers the bill uses at the end.
class TaxiMeterTerms {
  const TaxiMeterTerms({
    this.state,
    this.canAsk = false,
    this.opening = 0,
    this.includedKm = 0,
    this.perKm = 0,
    this.perMin = 0,
    this.freeAfter = 0,
    this.waitRate = 0,
    this.pickupOver = 0,
    this.airport = 0,
    this.surchargePct = 0,
    this.passengersFee = 0,
    this.oldFee = 0,
    this.round = false,
    this.currency = '',
    this.startedAt,
    this.quote,
  });

  /// on | asked | declined | null (never asked)
  final String? state;
  final bool canAsk;
  final double opening, includedKm, perKm, perMin, freeAfter, waitRate, pickupOver, airport, surchargePct;

  /// «عدد الركاب», and the rider's unpaid cancellation fee the bill adds (0 from an older server)
  final double passengersFee, oldFee;
  final bool round;
  final String currency;
  final DateTime? startedAt;
  final double? quote;

  bool get on => state == 'on';
  bool get asked => state == 'asked';
  bool get declined => state == 'declined';
  bool get hasRates => opening > 0;

  static double _n(Object? v) => v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0);

  static TaxiMeterTerms? from(Object? meter) {
    if (meter is! Map) return null;
    final s = meter['started_at'];
    return TaxiMeterTerms(
      state: meter['state']?.toString(),
      canAsk: meter['can_ask'] == true,
      opening: _n(meter['opening']),
      includedKm: _n(meter['included_km']),
      perKm: _n(meter['per_km']),
      perMin: _n(meter['per_min']),
      freeAfter: _n(meter['wait_free_minutes']),
      waitRate: _n(meter['wait_per_min']),
      pickupOver: _n(meter['pickup_over']),
      airport: _n(meter['airport_fee']),
      surchargePct: _n(meter['surcharge_pct']),
      passengersFee: _n(meter['passengers_fee']),
      oldFee: _n(meter['old_fee']),
      round: meter['round'] == true,
      currency: '${meter['currency_label'] ?? meter['currency'] ?? ''}',
      startedAt: s is num && s > 0 ? DateTime.fromMillisecondsSinceEpoch(s.toInt() * 1000) : null,
      quote: meter['quote'] == null ? null : _n(meter['quote']),
    );
  }

  TaxiMeterTerms withState(String? s) => TaxiMeterTerms(
      state: s, canAsk: canAsk, opening: opening, includedKm: includedKm, perKm: perKm, perMin: perMin, freeAfter: freeAfter, waitRate: waitRate,
      pickupOver: pickupOver, airport: airport, surchargePct: surchargePct, passengersFee: passengersFee, oldFee: oldFee, round: round, currency: currency, startedAt: startedAt, quote: quote);
}

/// The meter's money, the very sum of the bill (server: RidePriceCalculationHelpers::calculateBillForARide): each line to
/// two decimals, and where the country rounds only the extra km and the whole go up — never a line. The standing is cut
/// to what the trip had time for (TripDurations::capInTripWait).
/// The same numbers are asserted on both sides: test/taxi_meter_bill_test.dart, server OpenRideMeterTest.
class TaxiMeterMath {
  /// the fastest a car keeps on average through a city ride (TripDurations::MOVING_KMH_CEILING)
  static const movingKmhCeiling = 50;

  /// two decimals as PHP's round() does: half away from zero, on the number's 15 real digits (1.445 is 1.45)
  static double _r2(double v) => double.parse((v * 100).toStringAsPrecision(15)).roundToDouble() / 100;

  /// the paid part of the standing: [tripMinutes] null = no start time, nothing to cut
  static int standingMinutes(double km, int standSeconds, int? tripMinutes) {
    // «إنهاء الرحلة» sends whole minutes, from a full minute up
    final stood = standSeconds > 60 ? standSeconds ~/ 60 : 0;
    if (tripMinutes == null) return stood;
    final driving = km > 0 ? (km * 60 / movingKmhCeiling).ceil() : 0;
    return math.min(stood, math.max(0, tripMinutes - driving));
  }

  static double fare(TaxiMeterTerms t, {required double km, required int standSeconds, int? tripMinutes}) {
    final driven = double.parse(km.toStringAsFixed(2)); // as «إنهاء الرحلة» sends it
    var extra = math.max(0.0, driven - t.includedKm);
    if (t.round) extra = extra.ceilToDouble();
    final distance = _r2(extra * t.perKm);
    final time = _r2(math.max(0, tripMinutes ?? 0) * t.perMin);
    final wait = _r2(math.max(0.0, t.pickupOver + standingMinutes(driven, standSeconds, tripMinutes) - t.freeAfter) * t.waitRate);
    final surcharge = t.surchargePct > 0 ? _r2((t.opening + time + distance) * t.surchargePct / 100) : 0.0;
    final sum = _r2(t.opening + time + distance + wait + t.airport + surcharge + t.passengersFee);
    final old = _r2(t.oldFee);
    return t.round ? sum.ceilToDouble() + old.ceilToDouble() : _r2(sum + old);
  }

  static String money(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);
  static String km(double v) => v.toStringAsFixed(1);
  static String clock(Duration d) {
    final s = d.inSeconds < 0 ? 0 : d.inSeconds;
    final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(sec)}' : '${two(m)}:${two(sec)}';
  }
}

/// the two numbers the captain's phone writes on requests/<id> during the trip (km, standing seconds)
class TaxiMeterFeed {
  static Stream<({double km, int standSeconds})> Function(String rideId) watch = _watch;

  static Stream<({double km, int standSeconds})> _watch(String rideId) {
    var km = 0.0;
    var stand = 0;
    return watchRideLeaves(rideId, const ['distance', 'waiting_time_after_start']).map((leaf) {
      if (leaf.key == 'distance') {
        km = TaxiMeterTerms._n(leaf.value);
      } else {
        stand = TaxiMeterTerms._n(leaf.value).toInt();
      }
      return (km: km, standSeconds: stand);
    });
  }
}

const _black = Color(0xFF0E0E0E);
const _panel = Color(0xFF1C1C1C);
const _yellow = Color(0xFFFFD21F);
const _dim = Color(0xFF9A9A9A);

/// The meter, small over the map; a tap makes it big for the rider (the screen stays on).
class TaxiMeterCard extends StatefulWidget {
  const TaxiMeterCard({super.key, required this.rideId, required this.terms, this.city = '', this.big = false, this.now});

  final String rideId;
  final TaxiMeterTerms terms;
  final String city;
  final bool big;

  /// tests give their own clock
  final DateTime Function()? now;

  @override
  State<TaxiMeterCard> createState() => _TaxiMeterCardState();
}

class _TaxiMeterCardState extends State<TaxiMeterCard> {
  StreamSubscription? _sub;
  Timer? _tick;
  double _km = 0;
  int _stand = 0;

  DateTime _now() => (widget.now ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _sub = TaxiMeterFeed.watch(widget.rideId).listen((v) {
      if (!mounted) return;
      setState(() {
        _km = v.km;
        _stand = v.standSeconds;
      });
    });
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.terms;
    final elapsed = t.startedAt == null ? Duration.zero : _now().difference(t.startedAt!);
    final fare = TaxiMeterMath.fare(t, km: _km, standSeconds: _stand, tripMinutes: t.startedAt == null ? null : elapsed.inMinutes);
    final big = widget.big;
    final digits = TextStyle(color: _yellow, fontWeight: FontWeight.w900, fontFeatures: const [FontFeature.tabularFigures()], height: 1);
    Widget cell(String v, String label, Key key) => Expanded(
          child: Container(
            key: key,
            padding: EdgeInsets.symmetric(vertical: big ? 14 : 7),
            decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(12)),
            child: Column(children: [
              Text(v, style: digits.copyWith(fontSize: big ? 30 : 17)),
              const SizedBox(height: 4),
              Text(label, style: TextStyle(color: _dim, fontSize: big ? 14 : 11, fontWeight: FontWeight.w700)),
            ]),
          ),
        );
    final card = Container(
      key: const ValueKey('taxi-meter'),
      padding: EdgeInsets.all(big ? 18 : 12),
      decoration: BoxDecoration(color: _black, borderRadius: BorderRadius.circular(big ? 26 : 20), border: Border.all(color: _yellow.withValues(alpha: .35))),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text(widget.city.isEmpty ? '🚕 عداد تاكسيستا' : '🚕 عداد تاكسيستا · ${widget.city}',
                style: TextStyle(color: Colors.white, fontSize: big ? 17 : 13, fontWeight: FontWeight.w900)),
          ),
          Text('● يحسب', style: TextStyle(color: _yellow, fontSize: big ? 14 : 11.5, fontWeight: FontWeight.w800)),
        ]),
        SizedBox(height: big ? 18 : 8),
        Row(crossAxisAlignment: CrossAxisAlignment.end, mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(TaxiMeterMath.money(fare), key: const ValueKey('taxi-meter-fare'), style: digits.copyWith(fontSize: big ? 84 : 44)),
          const SizedBox(width: 8),
          Padding(
            padding: EdgeInsets.only(bottom: big ? 12 : 6),
            child: Text(t.currency, style: TextStyle(color: _yellow.withValues(alpha: .8), fontSize: big ? 22 : 15, fontWeight: FontWeight.w800)),
          ),
        ]),
        SizedBox(height: big ? 18 : 10),
        Row(children: [
          cell(TaxiMeterMath.km(_km), 'كم', const ValueKey('taxi-meter-km')),
          const SizedBox(width: 6),
          cell(TaxiMeterMath.clock(elapsed), 'الوقت', const ValueKey('taxi-meter-time')),
          const SizedBox(width: 6),
          cell(TaxiMeterMath.clock(Duration(seconds: _stand)), 'وقوف', const ValueKey('taxi-meter-stand')),
        ]),
        if (big) ...[
          const SizedBox(height: 16),
          Text('فتحة العداد ${TaxiMeterMath.money(t.opening)} ${t.currency} (تشمل ${TaxiMeterMath.money(t.includedKm)} كم) · بعدها ${TaxiMeterMath.money(t.perKm)} للكيلو',
              textAlign: TextAlign.center, style: const TextStyle(color: _dim, fontSize: 14, fontWeight: FontWeight.w700)),
          if (t.waitRate > 0)
            Text('الوقوف: أول ${TaxiMeterMath.money(t.freeAfter)} دقايق ببلاش، بعدها ${TaxiMeterMath.money(t.waitRate)} للدقيقة',
                textAlign: TextAlign.center, style: const TextStyle(color: _dim, fontSize: 14, fontWeight: FontWeight.w700)),
        ],
      ]),
    );
    return Directionality(textDirection: TextDirection.rtl, child: card);
  }
}

/// the meter on the rider's trip screen while it runs
class TaxiMeterRideCard {
  static Widget? of(Map ride) {
    final t = TaxiMeterTerms.from(ride['meter']);
    if (t == null || !t.on || !t.hasRates || ride['is_trip_start'] != 1 || ride['is_completed'] == 1 || ride['id'] == null) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(children: [
        TaxiMeterCard(rideId: '${ride['id']}', terms: t),
        const SizedBox(height: 4),
        const Text('مشوار بالعداد · نفس الرقم اللي عند الكابتن', style: TextStyle(fontSize: 12, color: Color(0xFF55678A), fontWeight: FontWeight.w700)),
      ]),
    );
  }
}

class TaxiMeterApi {
  /// tests give their own; null = done, else the server's words
  static Future<String?> Function(String rideId, bool yes) answer = _answer;

  static Future<String?> _answer(String rideId, bool yes) async {
    try {
      final r = await http
          .post(Uri.parse('${url}api/v1/request/meter/answer'),
              headers: {'Authorization': 'Bearer ${bearerToken[0].token}', 'Accept': 'application/json', 'Content-Type': 'application/json'},
              body: jsonEncode({'request_id': rideId, 'yes': yes}))
          .timeout(const Duration(seconds: 15));
      final j = jsonDecode(r.body);
      if (r.statusCode == 200 && j is Map && j['success'] == true) return null;
      return j is Map && '${j['message'] ?? ''}'.isNotEmpty ? '${j['message']}' : 'ما قدرناش نبعتوا ردك توا.';
    } catch (_) {
      return 'تعذر الاتصال. تأكد من الإنترنت.';
    }
  }
}

/// «الكابتن يبي يخليها بالعداد»: the rider answers with one tap (owner 2026-12-11)
class MeterAskCard extends StatefulWidget {
  const MeterAskCard({super.key, required this.ride, required this.onAnswered});

  final Map ride;
  final Future<void> Function() onAnswered;

  static bool shows(Map ride) {
    final t = TaxiMeterTerms.from(ride['meter']);
    return t != null && t.asked && ride['is_completed'] != 1 && ride['is_cancelled'] != 1 && ride['id'] != null;
  }

  @override
  State<MeterAskCard> createState() => _MeterAskCardState();
}

class _MeterAskCardState extends State<MeterAskCard> {
  bool _busy = false;
  String? _error;

  Future<void> _say(bool yes) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final problem = await TaxiMeterApi.answer('${widget.ride['id']}', yes);
    if (!mounted) return;
    if (problem == null) await widget.onAnswered();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = problem;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = TaxiMeterTerms.from(widget.ride['meter'])!;
    final agreed = t.quote != null && t.quote! > 0 ? 'السعر المتفق ${TaxiMeterMath.money(t.quote!)} ${t.currency} يتلغى، و' : '';
    final rates = t.hasRates
        ? ': ${TaxiMeterMath.money(t.opening)} ${t.currency} لأول ${TaxiMeterMath.money(t.includedKm)} كم وبعدها ${TaxiMeterMath.money(t.perKm)} للكيلو'
        : '';
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Material(
        color: _black,
        borderRadius: BorderRadius.circular(20),
        elevation: 6,
        child: Padding(
          key: const ValueKey('meter-ask-card'),
          padding: const EdgeInsets.all(14),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('الكابتن يبي يخليها بالعداد 🚕', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            Text('${agreed}من توا العداد يحسب من بداية المشوار$rates.', style: const TextStyle(color: _dim, fontSize: 13, fontWeight: FontWeight.w700, height: 1.5)),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_error!, style: const TextStyle(color: Color(0xFFFF6B6B), fontWeight: FontWeight.w800))),
            const SizedBox(height: 10),
            FilledButton(
              key: const ValueKey('meter-yes'),
              onPressed: _busy ? null : () => _say(true),
              style: FilledButton.styleFrom(backgroundColor: _yellow, foregroundColor: _black, padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              child: const Text('موافق، خليها بالعداد', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
            ),
            const SizedBox(height: 6),
            TextButton(
              key: const ValueKey('meter-no'),
              onPressed: _busy ? null : () => _say(false),
              child: const Text('لا، نكمل بالسعر المتفق', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
            ),
          ]),
        ),
      ),
    );
  }
}

/// The open ride's price before it is asked (owner 2026-12-13: only there, never on a ride with a destination): the
/// service's rates from the price list (`open_meter`). Nothing to choose: an open ride always runs on the meter.
class OpenRideMeterNote extends StatelessWidget {
  const OpenRideMeterNote({super.key, required this.terms});

  final Map terms;

  @override
  Widget build(BuildContext context) {
    final t = TaxiMeterTerms.from(terms)!;
    final waits = OpenRideSheet.waitLine(terms);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        key: const ValueKey('open-ride-meter'),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: _black, borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          const Text('🚕', style: TextStyle(fontSize: 22)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('بالعداد · فتحة ${TaxiMeterMath.money(t.opening)} ${t.currency}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5, color: _yellow)),
              Text('تشمل ${TaxiMeterMath.money(t.includedKm)} كم، بعدها ${TaxiMeterMath.money(t.perKm)} ${t.currency} للكيلو.${waits == null ? '' : '\n$waits'}',
                  style: const TextStyle(fontSize: 12, height: 1.5, fontWeight: FontWeight.w600, color: Colors.white)),
            ]),
          ),
        ]),
      ),
    );
  }
}
