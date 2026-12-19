import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;

import '../functions/functions.dart' show bearerToken, url;
import '../functions/live_queries.dart' show RideLeaf, watchRideLeaves;
import '../functions/money_label.dart';
import 'mid_stops.dart' show MidStops;

/// «رحلة مفتوحة» step by step (owner 2026-12-05, board 2.1–2.6): after he boards, the rider picks the next
/// place in the app («وين ماشي توا؟»), the captain's navigation takes him there, then the next one, until
/// «خلّص الرحلة هنا». The meter is the price (no new price, no approval); the app shows «العداد تقريبًا» from
/// the same numbers the captain's phone writes to Firebase, and the server bills at the end.
class OpenStepsApi {
  static Map<String, String> get _h => {
        'Authorization': 'Bearer ${bearerToken.isEmpty ? '' : bearerToken[0].token}',
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      };

  static Future<(bool, Map<String, dynamic>, String)> _send(Future<http.Response> req) async {
    try {
      final r = await req.timeout(const Duration(seconds: 25));
      final body = jsonDecode(r.body);
      final map = body is Map ? Map<String, dynamic>.from(body) : <String, dynamic>{};
      final data = map['data'] is Map ? Map<String, dynamic>.from(map['data'] as Map) : <String, dynamic>{};
      return (r.statusCode == 200 && map['success'] == true, data, '${map['message'] ?? ''}');
    } catch (_) {
      return (false, <String, dynamic>{}, 'انقطع الاتصال. جرّب مرة ثانية.');
    }
  }

  /// «امشي لهنا»: the next place, applied at once (422 with the reason when it is outside the city)
  static Future<(bool, Map<String, dynamic>, String)> next(String rideId, double lat, double lng, String address, {String? icon}) => _send(http.post(
      Uri.parse('${url}api/v1/request/open/next'),
      headers: _h,
      body: jsonEncode({'request_id': rideId, 'lat': lat, 'lng': lng, 'address': address.isEmpty ? 'المكان على الخريطة' : address, if (icon != null) 'icon': icon})));

  /// «خلّص الرحلة هنا»: the captain is asked to end it
  static Future<(bool, Map<String, dynamic>, String)> endAsk(String rideId) =>
      _send(http.post(Uri.parse('${url}api/v1/request/open/end-ask'), headers: _h, body: jsonEncode({'request_id': rideId})));

  static Future<(bool, Map<String, dynamic>, String)> current(String rideId) => _send(http.get(Uri.parse('${url}api/v1/request/open/$rideId'), headers: _h));
}

/// Pure reads of open_steps (no Flutter state, no network).
class OpenSteps {
  OpenSteps._();

  static Map<String, dynamic>? of(Map ride) {
    final s = ride['open_steps'];
    return s is Map && s['enabled'] != false ? Map<String, dynamic>.from(s) : null;
  }

  static List<Map<String, dynamic>> legs(Map steps) {
    final raw = steps['legs'];
    final list = <Map<String, dynamic>>[
      if (raw is List)
        for (final l in raw)
          if (l is Map) Map<String, dynamic>.from(l),
    ];
    list.sort((a, b) => MidStops.num0(a['seq']).compareTo(MidStops.num0(b['seq'])));
    return list;
  }

  /// the leg going on now (next) or the place he stands at (here); null after «done» or before any
  static Map<String, dynamic>? current(Map steps) {
    final c = steps['current'];
    if (c is Map && c['state'] != 'done') return Map<String, dynamic>.from(c);
    final all = legs(steps);
    return all.isNotEmpty && all.last['state'] != 'done' ? all.last : null;
  }

  /// the trip of an open ride is on: the «وين ماشي توا؟» parts show
  static bool live(Map ride) =>
      of(ride) != null &&
      (ride['is_trip_start'] == 1 || ride['is_trip_start'] == true || '${ride['is_trip_start']}' == '1') &&
      '${ride['is_completed']}' != '1' &&
      ride['is_completed'] != true &&
      '${ride['is_cancelled']}' != '1';

  /// «لمطعم الريف», «للكورنيش»: «ل» joined to the place's short name
  static String toPlace(Object? address) {
    final n = MidStops.short(address);
    if (n.isEmpty) return 'للمكان';
    return n.startsWith('ال') ? 'لل${n.substring(2)}' : 'ل$n';
  }

  static DateTime? time(Object? iso) => iso == null ? null : DateTime.tryParse('$iso')?.toLocal();

  static String hm(Object? iso) {
    final t = time(iso);
    return t == null ? '' : '${t.hour}:${t.minute.toString().padLeft(2, '0')}';
  }

  /// straight line in km (the road is about 1.3 times it)
  static double km(double aLat, double aLng, double bLat, double bLng) {
    const r = 6371.0;
    final dLat = (bLat - aLat) * math.pi / 180;
    final dLng = (bLng - aLng) * math.pi / 180;
    final h = math.pow(math.sin(dLat / 2), 2) + math.cos(aLat * math.pi / 180) * math.cos(bLat * math.pi / 180) * math.pow(math.sin(dLng / 2), 2);
    return 2 * r * math.asin(math.min(1, math.sqrt(h)));
  }

  /// the road left to a leg from the car (straight × 1.3), or null without a car position
  static double? roadLeft(Map leg, ({double lat, double lng})? car) {
    if (car == null) return null;
    final lat = MidStops.num0(leg['lat']), lng = MidStops.num0(leg['lng']);
    if (lat == 0 || lng == 0) return null;
    return km(car.lat, car.lng, lat, lng) * 1.3;
  }

  /// «توصل تقريبًا 6:26»: the road left at about 30 km/h in the city
  static DateTime? eta(Map leg, ({double lat, double lng})? car, DateTime now) {
    final road = roadLeft(leg, car);
    if (road == null) return null;
    return now.add(Duration(minutes: math.max(1, (road / 30 * 60).ceil())));
  }
}

/// «العداد تقريبًا»: the server's meter (OpenRideTerms + the meter's standing rule) on the numbers the
/// captain's phone writes to the ride's Firebase node (distance km, waiting_time_after_start seconds)
class OpenMeter {
  const OpenMeter({
    required this.opening,
    required this.includedKm,
    required this.perKm,
    required this.freeMin,
    required this.waitRate,
    required this.km,
    required this.standMin,
  });

  final double opening, includedKm, perKm, waitRate, km;
  final int freeMin, standMin;

  factory OpenMeter.of(Map terms, {required double km, required int standSeconds}) => OpenMeter(
        opening: MidStops.num0(terms['opening']),
        includedKm: MidStops.num0(terms['included_km']),
        perKm: MidStops.num0(terms['per_km']),
        freeMin: MidStops.num0(terms['wait_free_minutes']).toInt(),
        waitRate: MidStops.num0(terms['wait_per_min']),
        km: km < 0 ? 0 : km,
        standMin: standSeconds <= 0 ? 0 : standSeconds ~/ 60,
      );

  double get extraKm => math.max(0, km - includedKm);
  double get distanceMoney => _r2(extraKm * perKm);
  int get paidMin => math.max(0, standMin - freeMin);
  double get standMoney => _r2(paidMin * waitRate);
  double get total => _r2(opening + distanceMoney + standMoney);

  static double _r2(double v) => (v * 100).roundToDouble() / 100;
}

/// The two meter numbers of the ride, read only while an open-ride panel is on screen.
class OpenMeterFeed {
  static final ValueNotifier<({double km, int standSeconds})> value = ValueNotifier((km: 0, standSeconds: 0));
  static StreamSubscription<RideLeaf>? _sub;
  static String? _ride;
  static int _users = 0;

  static void start(String rideId) {
    _users++;
    if (_ride == rideId && _sub != null) return;
    _sub?.cancel();
    _ride = rideId;
    value.value = (km: 0, standSeconds: 0);
    _sub = watchRideLeaves(rideId, const ['distance', 'waiting_time_after_start']).listen((leaf) {
      final v = MidStops.num0(leaf.value);
      final now = value.value;
      value.value = leaf.key == 'distance' ? (km: v, standSeconds: now.standSeconds) : (km: now.km, standSeconds: v.toInt());
    }, onError: (_) {});
  }

  static void stop() {
    _users = math.max(0, _users - 1);
    if (_users > 0) return;
    _sub?.cancel();
    _sub = null;
    _ride = null;
  }
}

const _navy = Color(0xff102A56);
const _muted = Color(0xff55678A);
const _blue = Color(0xff0873FF);
const _line = Color(0xffE3E9F2);

TextStyle _t(double size, {FontWeight w = FontWeight.w700, Color c = _navy, double h = 1.4}) =>
    GoogleFonts.cairo(fontSize: size, fontWeight: w, color: c, height: h);

String _money(num v, Object? cur) => moneyText(v.toStringAsFixed(2), cur, arabic: true);

/// the category emoji of a place's name (for rows and the captain's banner)
String openPlaceIcon(String name, {String? chip}) {
  if (chip != null && chip.isNotEmpty) return chip;
  final n = name.toLowerCase();
  if (RegExp('مطعم|بيتزا|مشويات|شاورما|كافتيريا|restaurant|pizza').hasMatch(n)) return '🍽';
  if (RegExp('صيدلية|pharmacy').hasMatch(n)) return '💊';
  if (RegExp('قهوة|مقهى|كافيه|cafe|coffee').hasMatch(n)) return '☕';
  if (RegExp('سوق|ماركت|مول|محل|market|mall|shop').hasMatch(n)) return '🛒';
  if (RegExp('بنزين|محطة|وقود|gas|fuel').hasMatch(n)) return '⛽';
  return '📍';
}

/// «وين ماشي توا؟ · العداد 12.40 د.ل»: the card above the trip sheet that opens the search
class WhereNowCard extends StatelessWidget {
  const WhereNowCard({super.key, required this.meterText, required this.onTap, this.next = false});

  final String meterText;
  final VoidCallback onTap;

  /// «وين ماشي بعدها؟» when a place is already set
  final bool next;

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Material(
          color: _blue,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            key: const ValueKey('open-where-now'),
            borderRadius: BorderRadius.circular(20),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: .18), borderRadius: BorderRadius.circular(13)),
                  child: const Text('🔎', style: TextStyle(fontSize: 19)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(next ? 'وين ماشي بعدها؟' : 'وين ماشي توا؟', style: _t(16.5, w: FontWeight.w900, c: Colors.white)),
                    Text('اختار المكان، والكابتن يتوجّه له طول', style: _t(12, w: FontWeight.w600, c: Colors.white.withValues(alpha: .85))),
                  ]),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
                  child: Text(meterText, style: _t(12, w: FontWeight.w900, c: _blue)),
                ),
              ]),
            ),
          ),
        ),
      );
}

/// the meter box: «العداد تقريبًا 12.40 د.ل · 5.1 كم · وقوف 4 د»
class OpenMeterBox extends StatelessWidget {
  const OpenMeterBox({super.key, required this.meter, required this.currency, this.lines = false});

  final OpenMeter meter;
  final Object? currency;

  /// the three meter lines under it (the captain's card has them; the rider's sheet stays short)
  final bool lines;

  @override
  Widget build(BuildContext context) {
    final m = meter;
    return Container(
      key: const ValueKey('open-meter'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: const Color(0xffF3F7FE), borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('العداد تقريبًا', style: _t(12, w: FontWeight.w700, c: _muted)),
              Text(_money(m.total, currency), style: _t(22, w: FontWeight.w900, h: 1.2)),
            ]),
          ),
          _chip('${MidStops.km(m.km)} كم'),
          const SizedBox(width: 6),
          _chip('وقوف ${m.standMin} د'),
        ]),
        if (lines) ...[
          const SizedBox(height: 8),
          _line2('فتح العداد (يشمل أول ${MidStops.km(m.includedKm)} كم)', _money(m.opening, currency)),
          if (m.extraKm > 0) _line2('${MidStops.km(m.extraKm)} كم زيادة × ${moneyAmount(m.perKm)}', _money(m.distanceMoney, currency)),
          if (m.standMin > 0)
            _line2('وقوف ${m.standMin} د (أول ${m.freeMin} ببلاش) · ${m.paidMin} × ${moneyAmount(m.waitRate.toStringAsFixed(2))}', _money(m.standMoney, currency)),
        ],
        const SizedBox(height: 4),
        Text('السعر النهائي من السيرفر عند النهاية', style: _t(11, w: FontWeight.w600, c: _muted)),
      ]),
    );
  }

  Widget _chip(String s) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: _line)),
        child: Text(s, style: _t(12, w: FontWeight.w800)),
      );

  Widget _line2(String a, String b) => Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(children: [Expanded(child: Text(a, style: _t(12, w: FontWeight.w600, c: _muted))), Text(b, style: _t(12, w: FontWeight.w800))]),
      );
}

/// «مشوارك»: where the ride started, each place with its time and stop, the one he goes to now
class OpenJourneyList extends StatelessWidget {
  const OpenJourneyList({super.key, required this.steps, this.car, this.ended = false, this.endAddress, this.endAt});

  final Map steps;
  final ({double lat, double lng})? car;
  final bool ended;
  final String? endAddress;
  final Object? endAt;

  @override
  Widget build(BuildContext context) {
    final legs = OpenSteps.legs(steps);
    final start = steps['start'] is Map ? steps['start'] as Map : const {};
    final rows = <(String, String, String, String, Color)>[
      ('📍', MidStops.short(start['address']).isEmpty ? 'مكان الركوب' : MidStops.short(start['address']), 'الانطلاق', OpenSteps.hm(start['at']), const Color(0xff16A34A)),
    ];
    for (var i = 0; i < legs.length; i++) {
      final l = legs[i];
      final last = i == legs.length - 1;
      final name = MidStops.short(l['address']);
      final icon = '${l['icon'] ?? ''}'.isNotEmpty ? '${l['icon']}' : openPlaceIcon(name);
      final state = '${l['state']}';
      String sub;
      String time;
      if (ended && last && state != 'next') {
        sub = 'النهاية';
        time = OpenSteps.hm(l['arrived_at']);
      } else if (state == 'next') {
        final left = OpenSteps.roadLeft(l, car);
        sub = left == null ? 'توا في الطريق' : 'توا في الطريق · باقي ${MidStops.km(left)} كم';
        time = '…';
      } else if (state == 'here') {
        sub = 'وصلتوا · واقفين هنا';
        time = OpenSteps.hm(l['arrived_at']);
      } else {
        final w = MidStops.num0(l['wait_minutes']).toInt();
        final k = l['km_at_arrival'] == null ? '' : ' · ${MidStops.km(l['km_at_arrival'])} كم';
        sub = w > 0 ? 'وقفة ${MidStops.minutes(w)}$k' : 'فات عليه$k';
        time = OpenSteps.hm(l['arrived_at']);
      }
      rows.add((icon, name, sub, time, state == 'next' ? _blue : const Color(0xffF59E0B)));
    }
    final lastLeg = legs.isEmpty ? null : legs.last;
    if (ended && (lastLeg == null || lastLeg['state'] == 'next') && (endAddress ?? '').isNotEmpty) {
      rows.add(('🏁', MidStops.short(endAddress), 'النهاية', OpenSteps.hm(endAt), const Color(0xffE0243A)));
    }
    return Column(key: const ValueKey('open-journey'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (var i = 0; i < rows.length; i++)
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
              width: 26,
              child: Column(children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: rows[i].$5.withValues(alpha: .12), shape: BoxShape.circle),
                  child: Text(rows[i].$1, style: const TextStyle(fontSize: 13)),
                ),
                if (i < rows.length - 1) Expanded(child: Container(width: 2, margin: const EdgeInsets.symmetric(vertical: 2), color: _line)),
              ]),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(bottom: i < rows.length - 1 ? 10 : 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(rows[i].$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(13.5, w: FontWeight.w800)),
                  Text(rows[i].$3, style: _t(11.5, w: FontWeight.w600, c: rows[i].$5 == _blue ? _blue : _muted)),
                ]),
              ),
            ),
            Text(rows[i].$4, style: GoogleFonts.notoSans(fontSize: 12, fontWeight: FontWeight.w700, color: _muted)),
          ]),
        ),
    ]);
  }
}

/// The rider's sheet on an open ride's trip: where now, the meter, «مشوارك», «خلّص الرحلة هنا».
class OpenTripPanel extends StatefulWidget {
  const OpenTripPanel({super.key, required this.ride, required this.onWhereNow, this.car, this.onEndAsked, this.meterOverride, this.now, this.chip = true});

  final Map ride;

  /// the «رحلة مفتوحة» chip (the ride sheet already says it in its title)
  final bool chip;
  final VoidCallback onWhereNow;
  final ({double lat, double lng})? car;
  final VoidCallback? onEndAsked;

  /// tests and shots: fixed meter numbers instead of the Firebase feed
  final ({double km, int standSeconds})? meterOverride;
  final DateTime Function()? now;

  @override
  State<OpenTripPanel> createState() => _OpenTripPanelState();
}

class _OpenTripPanelState extends State<OpenTripPanel> {
  bool _busy = false;
  String? _asked;

  String get _rideId => '${widget.ride['id']}';

  @override
  void initState() {
    super.initState();
    if (widget.meterOverride == null) OpenMeterFeed.start(_rideId);
  }

  @override
  void dispose() {
    if (widget.meterOverride == null) OpenMeterFeed.stop();
    super.dispose();
  }

  Future<void> _endAsk() async {
    setState(() => _busy = true);
    final (ok, data, msg) = await OpenStepsApi.endAsk(_rideId);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ok) _asked = '${data['end_ask_at'] ?? DateTime.now().toIso8601String()}';
    });
    if (ok) widget.onEndAsked?.call();
    try {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
          content: Text(ok ? 'بعتنا للكابتن: يوقف في بلاصة مناسبة ويخلّص المشوار.' : (msg.isEmpty ? 'ما وصلش. جرّب مرة ثانية.' : msg),
              textDirection: TextDirection.rtl)));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final steps = OpenSteps.of(widget.ride) ?? const {};
    final terms = widget.ride['open_ride'] is Map ? widget.ride['open_ride'] as Map : const {};
    final cur = widget.ride['requested_currency_symbol'] ?? terms['currency'];
    final current = OpenSteps.current(steps);
    final asked = _asked ?? steps['end_ask_at'];
    final now = (widget.now ?? DateTime.now)();
    Widget body(({double km, int standSeconds}) feed) {
      final meter = OpenMeter.of(terms, km: feed.km, standSeconds: feed.standSeconds);
      final going = current != null && current['state'] == 'next';
      final eta = going ? OpenSteps.eta(current, widget.car, now) : null;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          if (widget.chip)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
              decoration: BoxDecoration(color: const Color(0xffE6F0FF), borderRadius: BorderRadius.circular(10)),
              child: Text('مشوار مفتوح', style: _t(12, w: FontWeight.w900, c: _blue)),
            ),
          const Spacer(),
          if (eta != null) Text('توصل تقريبًا ${eta.hour}:${eta.minute.toString().padLeft(2, '0')}', style: _t(12.5, w: FontWeight.w800, c: _muted)),
        ]),
        const SizedBox(height: 6),
        if (current != null)
          Text(going ? 'في الطريق ${OpenSteps.toPlace(current['address'])}' : 'وصلتوا ${OpenSteps.toPlace(current['address'])}',
              key: const ValueKey('open-going-to'), style: _t(17, w: FontWeight.w900)),
        const SizedBox(height: 8),
        OpenMeterBox(meter: meter, currency: cur),
        const SizedBox(height: 10),
        if (current == null || current['state'] != 'next')
          WhereNowCard(meterText: 'العداد ${_money(meter.total, cur)}', onTap: widget.onWhereNow)
        else
          Material(
            color: const Color(0xffF3F7FE),
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              key: const ValueKey('open-add-next'),
              borderRadius: BorderRadius.circular(16),
              onTap: widget.onWhereNow,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(children: [
                  Expanded(child: Text('وين ماشي بعدها؟', style: _t(14, w: FontWeight.w800))),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: _blue, borderRadius: BorderRadius.circular(12)),
                    child: Text('+ زيد مكان', style: _t(12.5, w: FontWeight.w900, c: Colors.white)),
                  ),
                ]),
              ),
            ),
          ),
        const SizedBox(height: 12),
        Text('مشوارك', style: _t(14, w: FontWeight.w900)),
        const SizedBox(height: 8),
        OpenJourneyList(steps: steps, car: widget.car),
        const SizedBox(height: 12),
        if (asked != null && '$asked'.isNotEmpty)
          Container(
            key: const ValueKey('open-end-asked'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xffE7F8EE), borderRadius: BorderRadius.circular(14)),
            child: Text('بعتنا للكابتن إنك تبي تخلّص هنا. يوقف في بلاصة مناسبة ويخلّص المشوار.', style: _t(13, w: FontWeight.w700, c: const Color(0xff15803D))),
          )
        else
          OutlinedButton(
            key: const ValueKey('open-end-ask'),
            onPressed: _busy ? null : _endAsk,
            style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                foregroundColor: const Color(0xffD92D20),
                side: BorderSide(color: const Color(0xffD92D20).withValues(alpha: .35)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
            child: Text('خلّص المشوار هنا', style: _t(14.5, w: FontWeight.w800, c: const Color(0xffD92D20))),
          ),
      ]);
    }

    return Directionality(
      textDirection: TextDirection.rtl,
      child: widget.meterOverride != null
          ? body(widget.meterOverride!)
          : ValueListenableBuilder<({double km, int standSeconds})>(valueListenable: OpenMeterFeed.value, builder: (_, feed, __) => body(feed)),
    );
  }
}

/// The end of an open ride: «الرحلة خلصت», the places, the meter lines from the bill, the total.
class OpenRideInvoiceCard extends StatelessWidget {
  const OpenRideInvoiceCard({super.key, required this.ride});

  final Map ride;

  @override
  Widget build(BuildContext context) {
    final steps = OpenSteps.of(ride) ?? const {};
    final bill = ride['requestBill'] is Map && (ride['requestBill'] as Map)['data'] is Map ? (ride['requestBill'] as Map)['data'] as Map : const {};
    final terms = ride['open_ride'] is Map ? ride['open_ride'] as Map : const {};
    final cur = bill['requested_currency_symbol'] ?? ride['requested_currency_symbol'];
    final driver = ride['driverDetail'] is Map && (ride['driverDetail'] as Map)['data'] is Map ? (ride['driverDetail'] as Map)['data'] as Map : const {};
    final firstName = '${driver['name'] ?? ''}'.trim().split(' ').first;
    final legs = OpenSteps.legs(steps);
    final lastLeg = legs.isEmpty ? null : legs.last;
    final separateEnd = (lastLeg == null || lastLeg['state'] == 'next') && '${ride['drop_address'] ?? ''}'.trim().isNotEmpty;
    final places = legs.where((l) => l['state'] != 'next').length + (separateEnd ? 1 : 0);
    final km = MidStops.num0(bill['total_distance'] ?? ride['total_distance']);
    final minutes = MidStops.num0(bill['total_time'] ?? ride['total_time']).round();
    final included = MidStops.num0(terms['included_km']);
    final perKm = MidStops.num0(terms['per_km']);
    final extraKm = math.max(0.0, km - included);
    final standPaid = MidStops.num0(bill['calculated_waiting_time']).toInt();
    final free = MidStops.num0(terms['wait_free_minutes']).toInt();
    final rate = MidStops.num0(bill['waiting_charge_per_min'] ?? terms['wait_per_min']);
    final pay = switch ('${ride['payment_opt']}') { '1' => 'نقدًا', '2' => 'من المحفظة', '3' => 'محفظة + نقدًا', _ => 'بالبطاقة' };
    Widget line(String a, Object? amount, {bool strong = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Expanded(child: Text(a, style: _t(strong ? 14 : 12.5, w: strong ? FontWeight.w900 : FontWeight.w600, c: strong ? _navy : _muted))),
            Text(_money(MidStops.num0(amount), cur), style: _t(strong ? 16 : 13, w: FontWeight.w900, c: strong ? _blue : _navy)),
          ]),
        );
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        key: const ValueKey('open-invoice'),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22), border: Border.all(color: _line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: const BoxDecoration(color: Color(0xff16A34A), shape: BoxShape.circle),
              child: Text('✓', style: _t(18, w: FontWeight.w900, c: Colors.white, h: 1)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('المشوار خلص', style: _t(18, w: FontWeight.w900)),
                Text(firstName.isEmpty ? 'مشوار مفتوح' : 'مشوار مفتوح مع الكابتن $firstName', style: _t(12.5, w: FontWeight.w600, c: _muted)),
              ]),
            ),
          ]),
          const SizedBox(height: 10),
          Wrap(spacing: 6, children: [
            _pill('$places ${places == 1 ? 'مكان' : (places == 2 ? 'مكانين' : 'أماكن')}'),
            _pill('${MidStops.km(km)} كم'),
            _pill(MidStops.minutes(minutes)),
          ]),
          const SizedBox(height: 12),
          OpenJourneyList(steps: steps, ended: true, endAddress: '${ride['drop_address'] ?? ''}', endAt: ride['converted_completed_at'] ?? ride['completed_at']),
          const Divider(height: 22, color: _line),
          line('فتح العداد (يشمل أول ${MidStops.km(included)} كم)', bill['base_price'] ?? terms['opening']),
          if (extraKm > 0.04) line('${MidStops.km(extraKm)} كم زيادة × ${moneyAmount(perKm)}', bill['distance_price']),
          if (MidStops.num0(bill['waiting_charge']) > 0)
            line('وقوف (أول ${MidStops.minutes(free)} ببلاش) · $standPaid × ${moneyAmount(rate.toStringAsFixed(2))}', bill['waiting_charge']),
          const Divider(height: 18, color: _line),
          line('المجموع · $pay', bill['total_amount'], strong: true),
        ]),
      ),
    );
  }

  Widget _pill(String s) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(color: const Color(0xffF3F7FE), borderRadius: BorderRadius.circular(12)),
        child: Text(s, style: _t(12, w: FontWeight.w800)),
      );
}
