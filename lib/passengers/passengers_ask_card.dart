import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;

import '../functions/functions.dart' show bearerToken, url;
import '../functions/money_label.dart';
import '../functions/tr.dart' show appRtl;
import 'passenger_count.dart' show PassengerWords;

/// `POST request/passengers/{id}/answer`: the rider's «موافق» / «لا» to the captain's count.
class PassengersAskApi {
  /// tests give their own; null = done, else the server's words
  static Future<String?> Function(int changeId, bool accept) answer = _answer;

  static Future<String?> _answer(int changeId, bool accept) async {
    try {
      final r = await http
          .post(Uri.parse('${url}api/v1/request/passengers/$changeId/answer'),
              headers: {'Authorization': 'Bearer ${bearerToken.isEmpty ? '' : bearerToken[0].token}', 'Accept': 'application/json', 'Content-Type': 'application/json'},
              body: jsonEncode({'accept': accept}))
          .timeout(const Duration(seconds: 15));
      final j = jsonDecode(r.body);
      if (r.statusCode == 200 && j is Map && j['success'] == true) return null;
      return j is Map && '${j['message'] ?? ''}'.isNotEmpty ? '${j['message']}' : 'ما قدرناش نبعتوا ردك توا.';
    } catch (_) {
      return 'تعذر الاتصال. تأكد من الإنترنت.';
    }
  }
}

/// «عدد الركاب» on the live ride (owner 2026-12-19): more people got in than he booked for, the captain set the real
/// count, and the rider reads «الكابتن يقول إنكم 5 أنفار · يزيد 4 دينار · موافق؟» on the ride screen (a push brings
/// him here). «موافق»: the count and the price go up; «لا» or 5 minutes without an answer: nothing changes. The
/// server sends it with the ride (`passengers_change`, pending); the ride is read again after his answer.
class PassengersAskCard extends StatefulWidget {
  const PassengersAskCard({super.key, required this.ride, required this.onAnswered});

  final Map ride;
  final Future<void> Function() onAnswered;

  static Map? _pending(Map ride) {
    final c = ride['passengers_change'];
    if (c is! Map || c['status'] != 'pending' || c['id'] == null) return null;
    final left = c['seconds_left'];
    return (left is num ? left : num.tryParse('$left') ?? 0) > 0 ? c : null;
  }

  static bool shows(Map ride) =>
      ride['id'] != null && '${ride['is_completed']}' != '1' && ride['is_completed'] != true && '${ride['is_cancelled']}' != '1' && ride['is_cancelled'] != true && _pending(ride) != null;

  /// «الكابتن يقول إنكم 5 أنفار · يزيد 4 دينار · موافق؟»
  static String question(Map ride, {bool arabic = true}) {
    final c = _pending(ride) ?? const {};
    final n = int.tryParse('${c['passengers'] ?? ''}') ?? 0;
    final extra = c['extra'] is num ? (c['extra'] as num).toDouble() : double.tryParse('${c['extra'] ?? ''}') ?? 0;
    final currency = ride['requested_currency_code'] ?? ride['requested_currency_symbol'];
    if (!arabic) {
      return 'The captain says you are $n · ${extra > 0 ? '${moneyAmount(extra)} ${moneyShort(currency, arabic: false)} more' : 'same price'} · OK?';
    }
    return 'الكابتن يقول إنكم ${PassengerWords.count(n)} · ${extra > 0 ? 'يزيد ${moneyAmount(extra)} ${moneyLabel(currency, arabic: true)}' : 'بدون زيادة في السعر'} · موافق؟';
  }

  @override
  State<PassengersAskCard> createState() => _PassengersAskCardState();
}

class _PassengersAskCardState extends State<PassengersAskCard> {
  static const _ink = Color(0xFF0B2A5B);
  static const _blue = Color(0xFF1677FF);

  bool _busy = false, _gone = false;
  String? _error;
  late int _left;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    final c = PassengersAskCard._pending(widget.ride);
    final raw = c?['seconds_left'];
    _left = (raw is num ? raw : num.tryParse('$raw') ?? 0).toInt();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _left = _left > 0 ? _left - 1 : 0);
      if (_left == 0) {
        _t?.cancel();
        setState(() => _gone = true);
        unawaited(widget.onAnswered()); // the time ran out: the ride says how it ended
      }
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _say(bool accept) async {
    final id = int.tryParse('${PassengersAskCard._pending(widget.ride)?['id'] ?? ''}');
    if (id == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final problem = await PassengersAskApi.answer(id, accept);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = problem;
      _gone = problem == null;
    });
    if (problem == null) {
      _t?.cancel();
      await widget.onAnswered();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_gone) return const SizedBox.shrink();
    final arabic = appRtl;
    return Directionality(
      textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
      child: Material(
        color: Colors.white,
        elevation: 8,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          key: const ValueKey('passengers-ask-card'),
          padding: const EdgeInsets.all(14),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Text('👥', style: TextStyle(fontSize: 20)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(PassengersAskCard.question(widget.ride, arabic: arabic),
                    key: const ValueKey('passengers-ask-text'), style: GoogleFonts.cairo(fontSize: 15, height: 1.5, fontWeight: FontWeight.w900, color: _ink)),
              ),
              const SizedBox(width: 6),
              Text('${_left ~/ 60}:${(_left % 60).toString().padLeft(2, '0')}',
                  style: GoogleFonts.cairo(fontSize: 13, fontWeight: FontWeight.w800, color: const Color(0xFF5D6B85))),
            ]),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(_error!, key: const ValueKey('passengers-ask-error'), style: GoogleFonts.cairo(fontSize: 12.5, fontWeight: FontWeight.w800, color: const Color(0xFFB42318))),
              ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey('passengers-ask-no'),
                  onPressed: _busy ? null : () => _say(false),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                  child: Text(arabic ? 'لا' : 'No', style: GoogleFonts.cairo(fontWeight: FontWeight.w800)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton(
                  key: const ValueKey('passengers-ask-yes'),
                  onPressed: _busy ? null : () => _say(true),
                  style: ElevatedButton.styleFrom(
                      minimumSize: const Size.fromHeight(46), backgroundColor: _blue, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                  child: Text(arabic ? 'موافق' : 'OK', style: GoogleFonts.cairo(fontWeight: FontWeight.w800)),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
