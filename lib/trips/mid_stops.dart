import 'dart:async';
import 'dart:convert';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;

import '../functions/functions.dart' show bearerToken, url;
import '../functions/intercity_api.dart' show IcPlace;
import '../functions/money_label.dart';
import '../functions/tr.dart';
import '../pages/onTripPage/trip_place.dart';
import '../pages/parcels/parcel_places.dart';

/// «وقفة في النص» (owner 2026-12-05, board 1.1–1.8): the rider stops somewhere on the way (a pharmacy, a shop)
/// and the ride goes on. He adds it himself from the trip card (applied at once, after he saw the price), or
/// answers the captain's within 2 minutes. The server prices it (never cheaper), the captain's app counts the
/// wait at the stop, and both apps draw it on the map. Everything comes with the ride (mid_stop, mid_stops,
/// stop_change); a city where it is off sends null and nothing shows.
class MidStopApi {
  /// what _send answers when the server didn't answer (no internet, a server error page)
  static const offline = 'انقطع الاتصال. جرّب مرة ثانية.';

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
      return (false, <String, dynamic>{}, offline);
    }
  }

  static Future<(bool, Map<String, dynamic>, String)> quote(String rideId, double lat, double lng) => _send(http.post(
      Uri.parse('${url}api/v1/request/stops/quote'), headers: _h, body: jsonEncode({'request_id': rideId, 'lat': lat, 'lng': lng})));

  static Future<(bool, Map<String, dynamic>, String)> propose(String rideId, IcPlace p) => _send(http.post(Uri.parse('${url}api/v1/request/stops/propose'),
      headers: _h, body: jsonEncode({'request_id': rideId, 'lat': p.lat, 'lng': p.lng, 'address': p.address.isEmpty ? 'المكان على الخريطة' : p.address})));

  static Future<(bool, Map<String, dynamic>, String)> current(String rideId) => _send(http.get(Uri.parse('${url}api/v1/request/stops/$rideId'), headers: _h));

  static Future<(bool, Map<String, dynamic>, String)> answer(int changeId, bool accept) =>
      _send(http.post(Uri.parse('${url}api/v1/request/stops/$changeId/answer'), headers: _h, body: jsonEncode({'accept': accept})));
}

/// Pure reads of the ride's stop fields (no Flutter state, no network).
class MidStops {
  MidStops._();

  static double num0(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

  /// mid_stop: what this ride allows (null = off here, or not this ride)
  static Map<String, dynamic>? info(Map ride) {
    final i = ride['mid_stop'];
    return i is Map && i['enabled'] != false ? Map<String, dynamic>.from(i) : null;
  }

  /// may the rider add one now (the server says so for him)
  static bool canAdd(Map ride) {
    final i = info(ride);
    return i != null && i['can_add'] == true && num0(i['left']) > 0 && '${ride['is_completed']}' != '1' && '${ride['is_cancelled']}' != '1';
  }

  /// the applied stops, in their order
  static List<Map<String, dynamic>> of(Map ride) {
    final raw = ride['mid_stops'];
    final list = <Map<String, dynamic>>[
      if (raw is List)
        for (final s in raw)
          if (s is Map) Map<String, dynamic>.from(s),
    ];
    list.sort((a, b) => num0(a['order']).compareTo(num0(b['order'])));
    return list;
  }

  static Set<String> ids(Map ride) => {for (final s in of(ride)) '${s['id']}'};

  /// the ride's request_stops without the mid-trip stops (those come in mid_stops): the booked stops keep
  /// their old meaning (the last one is the destination)
  static List bookedStops(Object? raw, Map ride) {
    if (raw is! List) return [];
    final mid = ids(ride);
    return [
      for (final s in raw)
        if (!(s is Map && (mid.contains('${s['id']}') || s['kind'] == 'mid' || (s['added_by'] != null && '${s['added_by']}'.isNotEmpty)))) s,
    ];
  }

  /// the stop the captain stands at now («وصلت للوقفة» pressed)
  static Map<String, dynamic>? here(Map ride) {
    for (final s in of(ride)) {
      if (s['state'] == 'here') return s;
    }
    return null;
  }

  /// the wait money of the stops, already inside the bill's waiting_charge
  static double waitTotal(Map ride) {
    final t = ride['mid_stops_wait_total'];
    if (t != null) return num0(t);
    return of(ride).fold<double>(0, (a, s) => a + num0(s['wait_charge']));
  }

  /// «صيدلية النور، شارع بنغازي» → «صيدلية النور»
  static String short(Object? address) {
    final a = '${address ?? ''}'.trim();
    if (a.isEmpty) return a;
    final first = a.split(RegExp(r'[,،—]')).first.trim();
    return first.isEmpty ? a : first;
  }

  /// «5 دقائق», «دقيقتين», «15 دقيقة»
  static String minutes(int n) => switch (n) {
        1 => 'دقيقة',
        2 => 'دقيقتين',
        _ when n >= 3 && n <= 10 => '$n دقائق',
        _ => '$n دقيقة',
      };

  /// «2.3»: one decimal, no «.0»
  static String km(Object? v) {
    final d = num0(v);
    final s = d.toStringAsFixed(1);
    return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
  }

  static String clock(int seconds) {
    final s = seconds < 0 ? 0 : seconds;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  /// the stop's wait now: seconds since «وصلت للوقفة», the free seconds left, the minutes and money counted
  /// (first free_minutes free, then per_min, at most max_minutes counted) — the same rule the server bills
  static ({int elapsed, int freeLeft, int paidMinutes, double charge}) wait(Map stop, Map info, DateTime now) {
    final at = num0(stop['arrived_ms']).toInt();
    final end = stop['left_ms'] != null ? num0(stop['left_ms']).toInt() : now.millisecondsSinceEpoch;
    final elapsed = at <= 0 ? 0 : ((end - at) ~/ 1000).clamp(0, 24 * 3600);
    final free = num0(info['free_minutes']).toInt();
    final max = num0(info['max_minutes']).toInt();
    final paid = ((elapsed ~/ 60) - free).clamp(0, max <= 0 ? 1 << 20 : max);
    return (elapsed: elapsed, freeLeft: free * 60 - elapsed, paidMinutes: paid, charge: paid * num0(info['per_min']));
  }

  /// «في الوقفة: أول 5 دقائق ببلاش، بعدها 0.50 د.ل للدقيقة.» (the meter counts it on a meter ride)
  static String waitLine(Map info, Object? currency) {
    if (info['meter'] == true) return 'في الوقفة: العداد يحسب الوقوف زي العادة.';
    final free = num0(info['free_minutes']).toInt();
    final rate = moneyText(num0(info['per_min']).toStringAsFixed(2), currency ?? info['currency'], arabic: true);
    return free > 0 ? 'في الوقفة: أول ${minutes(free)} ببلاش، بعدها $rate للدقيقة.' : 'في الوقفة: $rate للدقيقة.';
  }
}

/// The pushes of «وقفة في النص» and «رحلة مفتوحة» step by step: shown like any ride push, and the ride is read again
class StopsPush {
  StopsPush._();

  /// device-token features: this app answers a captain's stop and shows the open ride's places
  static const features = ['mid_stops', 'open_steps'];
  static const _types = {'stop_change', 'open_next', 'open_long', 'open_end_ask'};

  static bool handles(Map data) => _types.contains('${data['push_type']}');

  /// for this ride (or the push names none)
  static bool isCurrent(Map data, Map ride) {
    if (!handles(data) || ride.isEmpty) return false;
    final id = '${data['request_id'] ?? ''}';
    return id.isEmpty || id == '${ride['id']}';
  }

  /// the ride carries stop_change / mid_stops / open_steps: reading it again is enough
  static Future<void> apply(Map data, Future<void> Function() refresh) => refresh();
}

/// The sound with the captain's stop on the screen (an existing asset; replaced in tests).
class MidStopSound {
  static void Function() ring = _ring;

  static AudioPlayer? _player;
  static void _ring() {
    try {
      final p = _player ??= AudioPlayer();
      unawaited(p.play(AssetSource('audio/offer_received.mp3')).catchError((_) {}));
    } catch (_) {}
  }
}

/// the captain's stop waiting for the rider, and «the stops moved» for the map
class MidStopState {
  static final ValueNotifier<Map<String, dynamic>?> pending = ValueNotifier<Map<String, dynamic>?>(null);

  /// bumped when the ride's stops changed (added, answered): the map draws the route again
  static final ValueNotifier<int> moved = ValueNotifier<int>(0);
  static String? _lastKey;

  static void fromRide(Map ride) {
    final c = ride['stop_change'];
    pending.value = c is Map && c['status'] == 'pending' ? Map<String, dynamic>.from(c) : null;
    final key = '${ride['id']}|${MidStops.of(ride).map((s) => s['id']).join(',')}';
    final last = _lastKey;
    _lastKey = key;
    if (last != null && last != key && last.split('|').first == '${ride['id']}') moved.value++;
  }

  static Future<void> reload(String rideId) async {
    final (ok, data, _) = await MidStopApi.current(rideId);
    if (ok) pending.value = data['pending'] is Map ? Map<String, dynamic>.from(data['pending'] as Map) : null;
  }

  static void clear() => pending.value = null;

  static TripCopy get copy => TripCopy(
        title: tr('وين تبي توقف؟', 'Where do you want to stop?'),
        labels: [tr('من وين', 'From'), tr('الوقفة', 'The stop')],
        asks: [tr('من وين ركبت؟', 'Where were you picked up?'), tr('وين تبي توقف؟', 'Where do you want to stop?')],
        confirm: tr('تمام، هذي الوقفة', 'Done'),
        mapHints: [tr('نقطة الركوب', 'The pickup'), tr('حط الدبوس على الوقفة.', 'Put the pin on the stop.')],
        mapConfirm: [tr('هنا', 'Here'), tr('الوقفة هنا', 'Stop here')],
      );

  /// «زيد وقفة في النص»: the place, the price, «زيد الوقفة» — applied at once, the captain is told
  static Future<void> start(BuildContext context, Map ride, {VoidCallback? onChanged}) async {
    final rideId = '${ride['id']}';
    final pick = IcPlace(MidStops.num0(ride['pick_lat']), MidStops.num0(ride['pick_lng']), '${ride['pick_address'] ?? ''}');
    final chosen = await ParcelPlaces.choose(context, pick: pick, drop: null, role: TripPointRole.destination, words: copy);
    final stop = chosen?.$2;
    if (stop == null || !context.mounted) return;
    final (ok, q, msg) = await MidStopApi.quote(rideId, stop.lat, stop.lng);
    if (!context.mounted) return;
    if (!ok) {
      _toast(context, msg.isEmpty ? 'ما قدرناش نحسبوا السعر. جرّب مرة ثانية.' : msg);
      return;
    }
    final yes = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => MidStopConfirmSheet(
        stopAddress: stop.address,
        fromAddress: '${ride['pick_address'] ?? ''}',
        toAddress: '${ride['drop_address'] ?? ''}',
        quote: q,
        info: MidStops.info(ride) ?? const {},
        currency: ride['requested_currency_symbol'] ?? q['currency'],
      ),
    );
    if (yes != true || !context.mounted) return;
    final (done, _, m2) = await MidStopApi.propose(rideId, stop);
    if (!context.mounted) return;
    _toast(context, done ? (m2.isNotEmpty ? m2 : 'تمام، زدنا الوقفة. الكابتن يتوجّه لها.') : (m2.isEmpty ? 'ما تزادتش. جرّب مرة ثانية.' : m2));
    if (done) onChanged?.call();
  }

  static void _toast(BuildContext context, String m) {
    try {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(m, textDirection: TextDirection.rtl)));
    } catch (_) {}
  }
}

const _navy = Color(0xff102A56);
const _muted = Color(0xff5D6B85);
const _blue = Color(0xff0B5CFF);
const _orange = Color(0xffF59E0B);
const _orangeDeep = Color(0xffB45309);

TextStyle _t(double size, {FontWeight w = FontWeight.w700, Color c = _navy, double h = 1.4}) =>
    GoogleFonts.cairo(fontSize: size, fontWeight: w, color: c, height: h);

/// the numbered orange dot of a stop (map rows, cards)
class MidStopDot extends StatelessWidget {
  const MidStopDot({super.key, required this.label, this.size = 22, this.done = false});

  final String label;
  final double size;
  final bool done;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: done ? const Color(0xffCBD5E1) : _orange,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: [BoxShadow(color: _orange.withValues(alpha: .35), blurRadius: 4)],
        ),
        child: Text(label, style: _t(size * .5, w: FontWeight.w900, c: Colors.white, h: 1)),
      );
}

/// «+ زيد وقفة في النص · لين 3» between «من» and «إلى» on the trip card
class AddMidStopRow extends StatelessWidget {
  const AddMidStopRow({super.key, required this.info, required this.onTap});

  final Map info;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final max = MidStops.num0(info['max']).toInt();
    final left = MidStops.num0(info['left']).toInt();
    final hint = left >= max ? tr('لين $max', 'up to $max') : tr('باقي $left', '$left left');
    return Material(
      color: const Color(0xffFFF7E8),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: const ValueKey('mid-stop-add'),
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(children: [
            Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: const BoxDecoration(color: _orange, shape: BoxShape.circle),
              child: Text('+', style: _t(15, w: FontWeight.w900, c: Colors.white, h: 1)),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(tr('زيد وقفة في النص', 'Add a stop on the way'), style: _t(13.5, w: FontWeight.w800, c: _orangeDeep))),
            Text(hint, style: _t(12, w: FontWeight.w700, c: _orangeDeep.withValues(alpha: .75))),
          ]),
        ),
      ),
    );
  }
}

/// one stop as a row of the trip card: «وقفة 1 · الجاية» and the place
class MidStopRouteRow extends StatelessWidget {
  const MidStopRouteRow({super.key, required this.stop, required this.index, this.first = true, this.textColor = _navy});

  final Map stop;
  final int index;

  /// the first stop not reached yet: «الجاية»
  final bool first;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    final state = '${stop['state'] ?? 'next'}';
    final tag = switch (state) {
      'here' => tr('الكابتن يستناك هنا', 'The captain waits here'),
      'done' => tr('فاتت ✓', 'Done ✓'),
      _ => first ? tr('الجاية', 'Next') : '',
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Text(tr('وقفة ${index + 1}', 'Stop ${index + 1}'), style: _t(11.5, w: FontWeight.w800, c: _orangeDeep)),
        if (tag.isNotEmpty) ...[
          const SizedBox(width: 6),
          Text('· $tag', style: _t(11.5, w: FontWeight.w700, c: textColor.withValues(alpha: .5))),
        ],
      ]),
      Text('${stop['address'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: _t(13.5, w: FontWeight.w700, c: textColor)),
    ]);
  }
}

/// «الوقفة الجديدة»: where, the way, the new price, the wait rule; «زيد الوقفة» / «رجوع»
class MidStopConfirmSheet extends StatelessWidget {
  const MidStopConfirmSheet(
      {super.key, required this.stopAddress, required this.fromAddress, required this.toAddress, required this.quote, required this.info, this.currency});

  final String stopAddress, fromAddress, toAddress;
  final Map<String, dynamic> quote;
  final Map info;
  final Object? currency;

  @override
  Widget build(BuildContext context) {
    final meter = quote['meter'] == true || info['meter'] == true;
    final cur = currency ?? quote['currency'];
    final after = MidStops.num0(quote['fare_after']);
    final extra = MidStops.num0(quote['extra']);
    final waitInfo = {
      'meter': meter,
      'free_minutes': quote['free_minutes'] ?? info['free_minutes'],
      'per_min': quote['per_min'] ?? info['per_min'],
    };
    final way = [MidStops.short(fromAddress), MidStops.short(stopAddress), if (toAddress.trim().isNotEmpty) MidStops.short(toAddress)]
        .where((s) => s.isNotEmpty)
        .join(' ← ');
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const MidStopDot(label: '+', size: 26),
              const SizedBox(width: 8),
              Text('الوقفة الجديدة', style: _t(18, w: FontWeight.w900)),
            ]),
            const SizedBox(height: 6),
            Text(stopAddress, maxLines: 2, overflow: TextOverflow.ellipsis, style: _t(15, w: FontWeight.w800)),
            Text(way, maxLines: 2, overflow: TextOverflow.ellipsis, style: _t(12.5, w: FontWeight.w600, c: _muted)),
            const SizedBox(height: 12),
            Container(
              key: const ValueKey('mid-stop-quote'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xffEAF2FF), borderRadius: BorderRadius.circular(16)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (meter) ...[
                  Text('المشوار بالعداد', style: _t(16, w: FontWeight.w900, c: _blue)),
                  Text('ما فيش سعر جديد: العداد يكمّل بنفس الحساب.', style: _t(12.5, c: const Color(0xff40506D))),
                ] else if (extra > 0) ...[
                  Text('السعر الجديد ${moneyText(after, cur, arabic: true)}', style: _t(17, w: FontWeight.w900, c: _blue)),
                  Text('زيادة ${moneyText(extra, cur, arabic: true)} لأن الطريق زاد ${MidStops.km(quote['extra_km'])} كم',
                      style: _t(12.5, c: const Color(0xff40506D))),
                ] else ...[
                  Text('نفس السعر ${moneyText(after, cur, arabic: true)}', style: _t(17, w: FontWeight.w900, c: _blue)),
                  Text('الطريق زاد أقل من نص كيلو، فالسعر كيف ما هو.', style: _t(12.5, c: const Color(0xff40506D))),
                ],
              ]),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: const Color(0xffFFF7E8), borderRadius: BorderRadius.circular(14)),
              child: Text('${MidStops.waitLine(waitInfo, cur)} الكابتن يتبلّغ وطول يتوجّه للوقفة.', style: _t(12.5, c: _orangeDeep)),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 50,
              child: ElevatedButton(
                key: const ValueKey('mid-stop-confirm'),
                style: ElevatedButton.styleFrom(backgroundColor: _blue, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                onPressed: () => Navigator.of(context).pop(true),
                child: Text('زيد الوقفة', style: _t(15, w: FontWeight.w800, c: Colors.white)),
              ),
            ),
            const SizedBox(height: 6),
            TextButton(
              key: const ValueKey('mid-stop-back'),
              onPressed: () => Navigator.of(context).pop(false),
              child: Text('رجوع', style: _t(14, w: FontWeight.w800, c: _muted)),
            ),
          ]),
        ),
      ),
    );
  }
}

/// «الكابتن زاد وقفة في النص»: where, the old and new price, «موافق» / «مش موافق» within the time left; nothing
/// changes when the time runs out
class MidStopProposalCard extends StatefulWidget {
  const MidStopProposalCard({super.key, required this.change, required this.currency, this.dropAddress = '', this.info = const {}, this.onAnswered});

  final Map<String, dynamic> change;
  final Object? currency;
  final String dropAddress;
  final Map info;
  final VoidCallback? onAnswered;

  @override
  State<MidStopProposalCard> createState() => _MidStopProposalCardState();
}

class _MidStopProposalCardState extends State<MidStopProposalCard> {
  late int _left = MidStops.num0(widget.change['seconds_left'] ?? 120).toInt();
  Timer? _tick;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    MidStopSound.ring();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _left = (_left - 1).clamp(0, 999));
      if (_left == 0) {
        _tick?.cancel();
        MidStopState.clear();
      }
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _answer(bool accept) async {
    setState(() => _busy = true);
    final (ok, _, msg) = await MidStopApi.answer(MidStops.num0(widget.change['id']).toInt(), accept);
    if (!mounted) return;
    setState(() => _busy = false);
    final messenger = ScaffoldMessenger.maybeOf(context);
    // no answer from the server (no internet): the card stays so he can press again
    final keep = !ok && (msg.isEmpty || msg == MidStopApi.offline);
    if (!keep) {
      MidStopState.clear();
      widget.onAnswered?.call();
    }
    try {
      messenger?.showSnackBar(SnackBar(
          content: Text(ok ? (accept ? 'تمام، زدنا الوقفة.' : 'تمام، المشوار يكمل كيف ما هو.') : (keep ? 'ما وصلش ردّك. جرّب مرة ثانية.' : msg),
              textDirection: TextDirection.rtl)));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.change;
    final meter = c['meter'] == true || widget.info['meter'] == true;
    final before = MidStops.num0(c['fare_before']);
    final after = MidStops.num0(c['fare_after']);
    final extra = MidStops.num0(c['extra']);
    final cur = widget.currency;
    final waitInfo = {...widget.info, 'meter': meter};
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Material(
        key: const ValueKey('mid-stop-proposal'),
        color: Colors.white,
        elevation: 8,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const MidStopDot(label: '+', size: 24),
              const SizedBox(width: 8),
              Expanded(child: Text('الكابتن زاد وقفة في النص', style: _t(16, w: FontWeight.w900))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: const Color(0xffFFF1E0), borderRadius: BorderRadius.circular(10)),
                child: Text(MidStops.clock(_left), style: GoogleFonts.notoSans(fontSize: 13, fontWeight: FontWeight.w800, color: _orangeDeep)),
              ),
            ]),
            const SizedBox(height: 10),
            // the way: the stop, then the destination
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 16,
                child: Column(children: [
                  const SizedBox(height: 6),
                  Container(width: 10, height: 10, decoration: const BoxDecoration(color: _orange, shape: BoxShape.circle)),
                  if (widget.dropAddress.isNotEmpty) ...[
                    for (var i = 0; i < 3; i++) Container(width: 2, height: 4, margin: const EdgeInsets.symmetric(vertical: 2), color: const Color(0xffCBD5E1)),
                    Container(width: 10, height: 10, decoration: const BoxDecoration(color: Color(0xffE0243A), shape: BoxShape.circle)),
                  ],
                ]),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text('${c['address'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(13.5, w: FontWeight.w800))),
                    Container(
                      margin: const EdgeInsetsDirectional.only(start: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      decoration: BoxDecoration(color: const Color(0xffFFF1E0), borderRadius: BorderRadius.circular(8)),
                      child: Text('وقفة', style: _t(11, w: FontWeight.w800, c: _orangeDeep)),
                    ),
                  ]),
                  if (widget.dropAddress.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(widget.dropAddress, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(13, w: FontWeight.w600, c: _muted)),
                  ],
                ]),
              ),
            ]),
            const SizedBox(height: 10),
            Container(
              key: const ValueKey('mid-stop-proposal-price'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: const Color(0xffEAF2FF), borderRadius: BorderRadius.circular(14)),
              child: meter
                  ? Text('المشوار بالعداد: ما فيش سعر جديد', style: _t(14, w: FontWeight.w900, c: _blue))
                  : Wrap(spacing: 10, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Text(
                          extra > 0
                              ? '${moneyText(before, cur, arabic: true)} ← ${moneyText(after, cur, arabic: true)}'
                              : 'نفس السعر ${moneyText(after, cur, arabic: true)}',
                          style: _t(15, w: FontWeight.w900, c: _blue)),
                      if (MidStops.num0(c['extra_km']) > 0) Text('+${MidStops.km(c['extra_km'])} كم', style: _t(12.5, w: FontWeight.w800, c: _muted)),
                      if (extra > 0) Text('زيادة ${moneyText(extra, cur, arabic: true)}', style: _t(12.5, w: FontWeight.w800, c: _orangeDeep)),
                    ]),
            ),
            const SizedBox(height: 6),
            Text(MidStops.waitLine(waitInfo, cur), style: _t(12, w: FontWeight.w600, c: _muted)),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey('mid-stop-refuse'),
                  onPressed: _busy ? null : () => _answer(false),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                  child: Text('مش موافق', style: _t(14, w: FontWeight.w800)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton(
                  key: const ValueKey('mid-stop-accept'),
                  onPressed: _busy ? null : () => _answer(true),
                  style: ElevatedButton.styleFrom(
                      minimumSize: const Size.fromHeight(46), backgroundColor: _blue, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                  child: Text('موافق', style: _t(14, w: FontWeight.w800, c: Colors.white)),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// the stop's own counter, the same the captain sees: «في الوقفة · صيدلية النور 3:12 · باقي 1:48 ببلاش»
class MidStopTimerCard extends StatefulWidget {
  const MidStopTimerCard({super.key, required this.stop, required this.info, this.currency, this.now});

  final Map stop;
  final Map info;
  final Object? currency;

  /// tests: a fixed clock
  final DateTime Function()? now;

  @override
  State<MidStopTimerCard> createState() => _MidStopTimerCardState();
}

class _MidStopTimerCardState extends State<MidStopTimerCard> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    final meter = info['meter'] == true;
    final w = MidStops.wait(widget.stop, info, (widget.now ?? DateTime.now)());
    final free = MidStops.num0(info['free_minutes']).toInt();
    final max = MidStops.num0(info['max_minutes']).toInt();
    final cur = widget.currency ?? info['currency'];
    final rate = moneyText(MidStops.num0(info['per_min']).toStringAsFixed(2), cur, arabic: true);
    final String pill;
    if (meter) {
      pill = 'العداد يحسب';
    } else if (w.freeLeft > 0) {
      pill = 'باقي ${MidStops.clock(w.freeLeft)} ببلاش';
    } else {
      pill = '${w.paidMinutes} د × $rate = ${moneyText(w.charge, cur, arabic: true)}';
    }
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        key: const ValueKey('mid-stop-timer'),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: const Color(0xffFFF7E8), borderRadius: BorderRadius.circular(20), border: Border.all(color: _orange.withValues(alpha: .35))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            MidStopDot(label: MidStops.num0(widget.stop['order']) > 0 ? '${MidStops.num0(widget.stop['order']).toInt()}' : '•', size: 26),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('في الوقفة', style: _t(12, w: FontWeight.w800, c: _orangeDeep)),
                Text('${widget.stop['address'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(14.5, w: FontWeight.w900)),
              ]),
            ),
            Text(MidStops.clock(w.elapsed), style: GoogleFonts.notoSans(fontSize: 24, fontWeight: FontWeight.w900, color: _navy)),
          ]),
          const SizedBox(height: 8),
          Text(
            meter
                ? 'الكابتن يستناك. المشوار بالعداد: الوقوف ينحسب في العداد زي العادة.'
                : 'الكابتن يستناك · أول ${MidStops.minutes(free)} ببلاش · بعدها $rate للدقيقة${max > 0 ? ' · لين ${MidStops.minutes(max)}' : ''}',
            style: _t(12.5, w: FontWeight.w600, c: _muted),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: w.freeLeft > 0 || meter ? const Color(0xffE7F8EE) : const Color(0xffFFE7D1), borderRadius: BorderRadius.circular(12)),
              child: Text(pill, style: _t(13, w: FontWeight.w900, c: w.freeLeft > 0 || meter ? const Color(0xff15803D) : _orangeDeep)),
            ),
          ),
        ]),
      ),
    );
  }
}

/// the invoice's stop lines: «وقفة في النص · صيدلية النور +3 د.ل» and «انتظار في الوقفة · 7 د 3.50 د.ل»
class MidStopInvoiceLines extends StatelessWidget {
  const MidStopInvoiceLines({super.key, required this.ride, this.fontSize = 13, this.color = _navy});

  final Map ride;
  final double fontSize;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final stops = MidStops.of(ride);
    if (stops.isEmpty) return const SizedBox.shrink();
    final cur = ride['requestBill'] is Map && (ride['requestBill'] as Map)['data'] is Map
        ? ((ride['requestBill'] as Map)['data'] as Map)['requested_currency_symbol'] ?? ride['requested_currency_symbol']
        : ride['requested_currency_symbol'];
    final meter = MidStops.info(ride)?['meter'] == true;
    Widget line(String label, String amount, {Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [
            Expanded(child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: _t(fontSize, w: FontWeight.w700, c: color ?? this.color))),
            Text(amount, style: _t(fontSize, w: FontWeight.w800, c: color ?? this.color)),
          ]),
        );
    return Column(key: const ValueKey('mid-stop-invoice'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final s in stops) ...[
        line('وقفة في النص · ${MidStops.short(s['address'])}',
            meter ? 'بالعداد' : (MidStops.num0(s['extra']) > 0 ? '+${moneyText(MidStops.num0(s['extra']), cur, arabic: true)}' : 'نفس السعر')),
        if (MidStops.num0(s['wait_charge']) > 0)
          line('انتظار في الوقفة · ${MidStops.num0(s['wait_minutes']).toInt()} د', moneyText(MidStops.num0(s['wait_charge']), cur, arabic: true), color: _orangeDeep),
      ],
    ]);
  }
}
