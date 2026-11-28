import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;

import '../functions/functions.dart';
import '../functions/intercity_api.dart' show IcPlace;
import '../functions/money_label.dart';
import '../functions/tr.dart';
import '../pages/onTripPage/trip_place.dart';
import '../pages/parcels/parcel_places.dart';

/// «تعديل الوجهة» (owner 2026-11-29): after the captain accepted, even during the trip, the rider changes the
/// destination (the price never goes down, farther costs more), or answers the captain's change within 2 minutes.
class DestinationApi {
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

  static Future<(bool, Map<String, dynamic>, String)> quote(String rideId, double lat, double lng) => _send(http.post(
      Uri.parse('${url}api/v1/request/destination/quote'),
      headers: _h,
      body: jsonEncode({'request_id': rideId, 'drop_lat': lat, 'drop_lng': lng})));

  static Future<(bool, Map<String, dynamic>, String)> change(String rideId, IcPlace p) => _send(http.post(
      Uri.parse('${url}api/v1/request/change-drop-location'),
      headers: _h,
      body: jsonEncode({'request_id': rideId, 'drop_lat': p.lat, 'drop_lng': p.lng, 'drop_address': p.address.isEmpty ? 'المكان على الخريطة' : p.address})));

  static Future<(bool, Map<String, dynamic>, String)> current(String rideId) =>
      _send(http.get(Uri.parse('${url}api/v1/request/destination/$rideId'), headers: _h));

  static Future<(bool, Map<String, dynamic>, String)> answer(int changeId, bool accept) => _send(http.post(
      Uri.parse('${url}api/v1/request/destination/$changeId/answer'),
      headers: _h,
      body: jsonEncode({'accept': accept})));
}

/// the captain's change waiting for the rider, read from the server whenever Firebase, a push or the ride says so
class DestinationChangeState {
  static final ValueNotifier<Map<String, dynamic>?> pending = ValueNotifier<Map<String, dynamic>?>(null);

  static Future<void> reload(String rideId) async {
    final (ok, data, _) = await DestinationApi.current(rideId);
    if (ok) pending.value = data['pending'] is Map ? Map<String, dynamic>.from(data['pending'] as Map) : null;
  }

  /// bumped when the ride's destination moved (an approved change): the map redraws its flag and route
  static final ValueNotifier<int> moved = ValueNotifier<int>(0);
  static String? _lastDrop;

  /// the ride payload carries it too (destination_change)
  static void fromRide(Map ride) {
    final c = ride['destination_change'];
    pending.value = c is Map && c['status'] == 'pending' ? Map<String, dynamic>.from(c) : null;
    final key = '${ride['id']}|${ride['drop_lat']}|${ride['drop_lng']}';
    final last = _lastDrop;
    _lastDrop = key;
    if (last != null && last != key && last.split('|').first == '${ride['id']}') moved.value++;
  }

  static void clear() => pending.value = null;

  /// may the rider move the destination of this ride now?
  static bool mayChange(Map d) =>
      d['accepted_at'] != null &&
      '${d['is_completed']}' != '1' &&
      d['is_completed'] != true &&
      '${d['is_cancelled']}' != '1' &&
      d['is_rental'] != true &&
      '${d['is_out_station']}' != '1' &&
      d['drop_lat'] != null;

  /// «تغيير» beside the destination: pick the place, read the price, confirm
  static Future<void> start(BuildContext context, Map ride, {VoidCallback? onChanged}) async {
    final rideId = '${ride['id']}';
    final pick = IcPlace(double.tryParse('${ride['pick_lat']}') ?? 0, double.tryParse('${ride['pick_lng']}') ?? 0, '${ride['pick_address'] ?? ''}');
    final drop = IcPlace(double.tryParse('${ride['drop_lat']}') ?? 0, double.tryParse('${ride['drop_lng']}') ?? 0, '${ride['drop_address'] ?? ''}');
    final chosen = await ParcelPlaces.choose(context, pick: pick, drop: drop, role: TripPointRole.destination, words: copy);
    final next = chosen?.$2;
    if (next == null || !context.mounted) return;
    final (ok, q, msg) = await DestinationApi.quote(rideId, next.lat, next.lng);
    if (!context.mounted) return;
    if (!ok) {
      _toast(context, msg.isEmpty ? 'ما قدرناش نحسبوا السعر. جرّب مرة ثانية.' : msg);
      return;
    }
    final cur = '${ride['requested_currency_symbol'] ?? 'LYD'}';
    final yes = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (s) => _QuoteSheet(address: next.address, quote: q, currency: cur),
    );
    if (yes != true || !context.mounted) return;
    final (done, _, m2) = await DestinationApi.change(rideId, next);
    if (!context.mounted) return;
    _toast(context, done ? 'تمام، الوجهة تبدّلت.' : (m2.isEmpty ? 'ما تبدّلتش. جرّب مرة ثانية.' : m2));
    if (done) onChanged?.call();
  }

  static TripCopy get copy => TripCopy(
        title: tr('وين الوجهة الجديدة؟', 'Where to now?'),
        labels: [tr('من وين', 'From'), tr('الوجهة الجديدة', 'New destination')],
        asks: [tr('من وين ركبت؟', 'Where were you picked up?'), tr('وين تبي تمشي توا؟', 'Where to now?')],
        confirm: tr('تمام، هذي الوجهة', 'Done'),
        mapHints: [tr('نقطة الركوب', 'The pickup'), tr('حط الدبوس على الوجهة الجديدة.', 'Put the pin on the new destination.')],
        mapConfirm: [tr('هنا', 'Here'), tr('الوجهة هنا', 'Go here')],
      );

  static void _toast(BuildContext context, String m) =>
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(m, textDirection: TextDirection.rtl)));
}

class _QuoteSheet extends StatelessWidget {
  const _QuoteSheet({required this.address, required this.quote, required this.currency});

  final String address;
  final Map<String, dynamic> quote;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final after = (quote['fare_after'] as num?) ?? 0;
    final extra = (quote['extra'] as num?) ?? 0;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('الوجهة الجديدة', style: GoogleFonts.cairo(fontSize: 18, fontWeight: FontWeight.w900)),
            Text(address, maxLines: 2, overflow: TextOverflow.ellipsis, style: GoogleFonts.cairo(fontSize: 13.5, color: const Color(0xff5D6B85))),
            const SizedBox(height: 12),
            Container(
              key: const ValueKey('destination-quote'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xffEAF2FF), borderRadius: BorderRadius.circular(16)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(extra > 0 ? 'السعر الجديد ${moneyText(after, currency, arabic: true)}' : 'نفس السعر ${moneyText(after, currency, arabic: true)}',
                    style: GoogleFonts.cairo(fontSize: 17, fontWeight: FontWeight.w900, color: const Color(0xff0B5CFF))),
                Text(extra > 0 ? 'زيادة ${moneyText(extra, currency, arabic: true)} لأن الوجهة أبعد.' : 'السعر ما ينقصش لو قرّبت الوجهة.',
                    style: GoogleFonts.cairo(fontSize: 12.5, fontWeight: FontWeight.w700, color: const Color(0xff40506D))),
              ]),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 50,
              child: ElevatedButton(
                key: const ValueKey('destination-confirm'),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xff0B5CFF), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                onPressed: () => Navigator.of(context).pop(true),
                child: Text('بدّل الوجهة', style: GoogleFonts.cairo(fontSize: 15, fontWeight: FontWeight.w800)),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// «الكابتن عدّل الوجهة»: the captain's change on the ride screen, «موافق» / «مش موافق» within the time left
class DestinationProposalCard extends StatefulWidget {
  const DestinationProposalCard({super.key, required this.change, required this.currency, this.onAnswered});

  final Map<String, dynamic> change;
  final String currency;
  final VoidCallback? onAnswered;

  @override
  State<DestinationProposalCard> createState() => _DestinationProposalCardState();
}

class _DestinationProposalCardState extends State<DestinationProposalCard> {
  late int _left = (widget.change['seconds_left'] as num?)?.toInt() ?? 120;
  Timer? _t;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _left = (_left - 1).clamp(0, 999));
      if (_left == 0) {
        _t?.cancel();
        DestinationChangeState.clear();
      }
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _answer(bool accept) async {
    setState(() => _busy = true);
    final (ok, _, msg) = await DestinationApi.answer((widget.change['id'] as num).toInt(), accept);
    if (!mounted) return;
    setState(() => _busy = false);
    final messenger = ScaffoldMessenger.maybeOf(context);
    DestinationChangeState.clear();
    widget.onAnswered?.call();
    // the ride page has no Scaffold of its own: a note that cannot show must never stop the answer
    try {
      messenger?.showSnackBar(SnackBar(content: Text(msg.isNotEmpty ? msg : (ok ? 'تم' : 'ما تمش'), textDirection: TextDirection.rtl)));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.change;
    final after = (c['fare_after'] as num?) ?? 0;
    final extra = (c['extra'] as num?) ?? 0;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Material(
        key: const ValueKey('destination-proposal'),
        color: Colors.white,
        elevation: 8,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Icon(Icons.edit_location_alt_rounded, color: Color(0xff0B5CFF)),
              const SizedBox(width: 6),
              Expanded(child: Text('الكابتن عدّل الوجهة', style: GoogleFonts.cairo(fontSize: 16, fontWeight: FontWeight.w900))),
              Text('${_left ~/ 60}:${(_left % 60).toString().padLeft(2, '0')}',
                  style: GoogleFonts.cairo(fontSize: 13, fontWeight: FontWeight.w800, color: const Color(0xff5D6B85))),
            ]),
            const SizedBox(height: 4),
            Text('إلى ${c['to_address'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: GoogleFonts.cairo(fontSize: 13.5, fontWeight: FontWeight.w700)),
            Text(
              extra > 0
                  ? 'السعر الجديد ${moneyText(after, widget.currency, arabic: true)} (زيادة ${moneyText(extra, widget.currency, arabic: true)})'
                  : 'نفس السعر ${moneyText(after, widget.currency, arabic: true)}',
              style: GoogleFonts.cairo(fontSize: 14, fontWeight: FontWeight.w900, color: const Color(0xff0B5CFF)),
            ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey('destination-refuse'),
                  onPressed: _busy ? null : () => _answer(false),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                  child: Text('مش موافق', style: GoogleFonts.cairo(fontWeight: FontWeight.w800)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton(
                  key: const ValueKey('destination-accept'),
                  onPressed: _busy ? null : () => _answer(true),
                  style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(46), backgroundColor: const Color(0xff0B5CFF), foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                  child: Text('موافق', style: GoogleFonts.cairo(fontWeight: FontWeight.w800)),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
