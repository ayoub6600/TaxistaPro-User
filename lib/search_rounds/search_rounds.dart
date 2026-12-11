import 'dart:async';
import 'dart:convert';

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../functions/functions.dart' show bearerToken, url;

/// «البحث على 3 محاولات» (owner 2026-12-11): a ride now at a set price looks for a captain in short rounds
/// (3 × 40 s by default). Rounds 2 and 3 ring every captain again, those who saw it too. After the last one the
/// ride stays open while the rider picks: «زيد 2 دينار وعاود», «عاود بنفس السعر» or «احجزها لوقت ثاني».
/// The server writes requests/<id>/rounds; no child (a negotiated ride, the city's switch off, an older server):
/// today's search, untouched.
class SearchRounds {
  const SearchRounds({
    required this.round,
    required this.of,
    required this.seconds,
    required this.until,
    this.ended = false,
    this.canAgain = false,
    this.canRaise = false,
    this.step = 0,
    this.nextFare,
    this.currency = '',
  });

  static const version = 1;

  final int round, of, seconds;

  /// the end of this round (server unix seconds)
  final int until;
  final bool ended, canAgain, canRaise;
  final double step;
  final double? nextFare;
  final String currency;

  static int _int(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
  static double? _num(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
  static bool _on(Object? v) => v == true || v == 1 || '$v' == '1' || '$v' == 'true';

  static SearchRounds? from(Object? v) {
    if (v is! Map || _int(v['v']) != version) return null;
    final of = _int(v['of']), round = _int(v['round']), seconds = _int(v['seconds']);
    if (of < 1 || round < 1 || seconds < 1) return null;
    return SearchRounds(
      round: round.clamp(1, of),
      of: of,
      seconds: seconds,
      until: _int(v['until']),
      ended: _on(v['ended']),
      canAgain: _on(v['can_again']),
      canRaise: _on(v['can_raise']),
      step: _num(v['step']) ?? 0,
      nextFare: _num(v['next_fare']),
      currency: '${v['currency'] ?? ''}',
    );
  }

  /// seconds left in this round on [now] (unix seconds)
  int left(int now) => (until - now).clamp(0, seconds);

  /// what is left of the whole search, the rider's minute to choose included
  int totalLeft(int now) => ended ? 60 : left(now) + (of - round) * seconds + 60;

  static String money(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

  /// the server's child (tests give their own)
  static Stream<Object?> Function(String rideId) source =
      (rideId) => FirebaseDatabase.instance.ref('requests/$rideId/rounds').onValue.map((e) => e.snapshot.value);

  /// «عاود» / «زيد وعاود»: null when done, else the server's words (tests give their own)
  static Future<String?> Function(String rideId, bool raise) send = _send;

  static Future<String?> again(String rideId, {bool raise = false}) => send(rideId, raise);

  static Future<String?> _send(String rideId, bool raise) async {
    try {
      final r = await http
          .post(Uri.parse('${url}api/v1/request/search/again'),
              headers: {'Authorization': 'Bearer ${bearerToken[0].token}', 'Accept': 'application/json', 'Content-Type': 'application/json'},
              body: jsonEncode({'request_id': rideId, 'raise': raise}))
          .timeout(const Duration(seconds: 15));
      final j = jsonDecode(r.body);
      if (r.statusCode == 200 && j is Map && j['success'] == true) return null;
      return j is Map && '${j['message'] ?? ''}'.isNotEmpty ? '${j['message']}' : 'ما قدرناش نعاودوا توا. جرّب مرة ثانية.';
    } catch (_) {
      return 'تعذر الاتصال. تأكد من الإنترنت.';
    }
  }
}

/// the round chip on the waiting screen and, after the last round, the choice sheet
class SearchRoundsLayer extends StatefulWidget {
  const SearchRoundsLayer({super.key, required this.rideId, required this.onRestart, required this.onLater, this.clock});

  final String rideId;

  /// the app's own countdown must outlive the new rounds
  final void Function(int seconds) onRestart;

  /// «احجزها لوقت ثاني»: the host cancels this ride and opens its schedule sheet
  final Future<void> Function() onLater;
  final int Function()? clock;

  @override
  State<SearchRoundsLayer> createState() => _SearchRoundsLayerState();
}

class _SearchRoundsLayerState extends State<SearchRoundsLayer> {
  StreamSubscription<Object?>? _sub;
  SearchRounds? _r;
  Timer? _tick;
  bool _busy = false;
  String? _error;

  int get _now => widget.clock?.call() ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;

  @override
  void initState() {
    super.initState();
    _sub = SearchRounds.source(widget.rideId).listen((v) {
      if (!mounted) return;
      setState(() => _r = SearchRounds.from(v));
    }, onError: (_) {});
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _r != null) setState(() {});
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _again(bool raise) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final problem = await SearchRounds.again(widget.rideId, raise: raise);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = problem;
    });
    if (problem == null) widget.onRestart((_r?.of ?? 3) * (_r?.seconds ?? 40) + 60);
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    if (r == null) return const SizedBox.shrink();
    return Directionality(textDirection: TextDirection.rtl, child: r.ended ? _choice(r) : _chip(r));
  }

  Widget _chip(SearchRounds r) {
    final left = r.left(_now);
    return Align(
      alignment: Alignment.topCenter,
      child: SafeArea(
        child: Container(
          key: const ValueKey('rounds-chip'),
          margin: const EdgeInsets.only(top: 64),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(color: const Color(0xFF0B2A5B), borderRadius: BorderRadius.circular(99), boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 10)]),
          child: Text(
              r.round == 1 ? '🔎 ندوّرلك على كابتن · $left ث' : '🔄 نعاودوا في طلبك · المحاولة ${r.round} من ${r.of} · $left ث',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
        ),
      ),
    );
  }

  Widget _choice(SearchRounds r) {
    final raise = r.canRaise && r.nextFare != null && r.step > 0;
    return SizedBox.expand(
      child: ColoredBox(
        color: const Color(0x66000000),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            key: const ValueKey('rounds-choice'),
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(18, 16, 18, 18 + MediaQuery.of(context).padding.bottom),
            decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('ما لقيناش كابتن توا 😔', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Color(0xFF0B1B3A))),
              const SizedBox(height: 4),
              const Text('الكباتن القريبين مشغولين. اختار:', style: TextStyle(fontSize: 13.5, color: Color(0xFF5B6782))),
              if (_error != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_error!, style: const TextStyle(color: Color(0xFFD7263D), fontWeight: FontWeight.w700))),
              const SizedBox(height: 10),
              if (raise)
                _button('rounds-raise', 'زيد ${SearchRounds.money(r.step)} ${r.currency} وعاود (${SearchRounds.money(r.nextFare!)} ${r.currency})'.replaceAll('  ', ' '),
                    const Color(0xFF1E88E5), Colors.white, () => _again(true)),
              if (r.canAgain) _button('rounds-again', 'عاود بنفس السعر', const Color(0xFFF1F4F9), const Color(0xFF0B2A5B), () => _again(false)),
              _button('rounds-later', '📅 احجزها لوقت ثاني', const Color(0xFFF1F4F9), const Color(0xFF0B2A5B), () async {
                setState(() => _busy = true);
                await widget.onLater();
                if (mounted) setState(() => _busy = false);
              }),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _button(String key, String label, Color bg, Color fg, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: FilledButton(
          key: ValueKey(key),
          onPressed: _busy ? null : onTap,
          style: FilledButton.styleFrom(
              backgroundColor: bg, foregroundColor: fg, minimumSize: const Size.fromHeight(48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
          child: Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
        ),
      );
}
