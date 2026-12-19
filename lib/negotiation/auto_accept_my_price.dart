/// «تاكسيستا مفاوضة» on the rider's side (owner 2026-12-05, «زي inDrive»): every captain's answer, his yes at the
/// rider's own price included, comes to the offers list and the rider picks. One switch changes that for him:
/// «قبول تلقائي لو كابتن قبل سعري» — then the first captain who accepts his price takes the ride at once.
///
/// Remembered on the server per rider (GET/POST request/negotiation-choice), OFF until he turns it on, and shown
/// only while the admin lets riders choose (rider_picks + switch_allowed). Nothing here when the server says no
/// or cannot be read: the booking goes on as it is.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;

import '../functions/functions.dart' show bearerToken, url;

/// What the server says for this rider.
@immutable
class NegotiationChoice {
  const NegotiationChoice({required this.riderPicks, required this.switchAllowed, required this.autoAccept});

  /// the admin turned «الزبون يختار» on
  final bool riderPicks;

  /// ... and lets riders turn «قبول تلقائي» on
  final bool switchAllowed;

  /// his own saved choice
  final bool autoAccept;

  bool get showSwitch => riderPicks && switchAllowed;

  static bool _yes(Object? v) => v == true || v == 1 || '$v' == '1' || '$v' == 'true';

  static NegotiationChoice? from(Object? body) {
    if (body is! Map) return null;
    final d = body['data'] is Map ? body['data'] as Map : body;
    if (!d.containsKey('rider_picks')) return null;
    return NegotiationChoice(
      riderPicks: _yes(d['rider_picks']),
      switchAllowed: _yes(d['switch_allowed']),
      autoAccept: _yes(d['auto_accept_my_price']),
    );
  }

  NegotiationChoice withAuto(bool on) => NegotiationChoice(riderPicks: riderPicks, switchAllowed: switchAllowed, autoAccept: on);
}

class NegotiationChoiceApi {
  const NegotiationChoiceApi._();

  /// the last answer, so the booking sheet draws the switch at once on its next opening
  static NegotiationChoice? last;

  static Map<String, String> get _headers => {
        'Authorization': 'Bearer ${bearerToken.isEmpty ? '' : bearerToken[0].token}',
        'Accept': 'application/json',
      };

  static Future<NegotiationChoice?> load() async {
    try {
      final r = await http.get(Uri.parse('${url}api/v1/request/negotiation-choice'), headers: _headers).timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return null;
      return last = NegotiationChoice.from(jsonDecode(r.body));
    } catch (_) {
      return null;
    }
  }

  /// null when saved, else the words to show
  static Future<String?> save(bool on) async {
    try {
      final r = await http
          .post(Uri.parse('${url}api/v1/request/negotiation-choice'), headers: _headers, body: {'auto_accept_my_price': on ? '1' : '0'})
          .timeout(const Duration(seconds: 10));
      final body = jsonDecode(r.body);
      if (r.statusCode == 200) {
        last = NegotiationChoice.from(body) ?? last?.withAuto(on);
        return null;
      }
      final message = body is Map ? body['message']?.toString().trim() ?? '' : '';
      return message.isNotEmpty ? message : 'ما قدرناش نحفظوا اختيارك. جرّب مرة ثانية.';
    } catch (_) {
      return 'ما قدرناش نوصلوا للسيرفر. جرّب مرة ثانية.';
    }
  }
}

typedef NegotiationChoiceLoad = Future<NegotiationChoice?> Function();
typedef NegotiationChoiceSave = Future<String?> Function(bool on);

/// The switch on the request screen of a negotiated ride, above «أرسل عرضك».
class AutoAcceptMyPriceRow extends StatefulWidget {
  const AutoAcceptMyPriceRow({super.key, this.load, this.save, this.initial});

  final NegotiationChoiceLoad? load;
  final NegotiationChoiceSave? save;

  /// what is known already (tests, or the last answer)
  final NegotiationChoice? initial;

  @override
  State<AutoAcceptMyPriceRow> createState() => _AutoAcceptMyPriceRowState();
}

class _AutoAcceptMyPriceRowState extends State<AutoAcceptMyPriceRow> {
  late NegotiationChoice? _choice = widget.initial ?? NegotiationChoiceApi.last;
  bool _saving = false;
  String? _error;

  static const _navy = Color(0xff102A56);
  static const _muted = Color(0xff5B6B86);
  static const _blue = Color(0xff1677FF);

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  Future<void> _read() async {
    final fresh = await (widget.load ?? NegotiationChoiceApi.load)();
    if (!mounted || fresh == null || _saving) return;
    setState(() => _choice = fresh);
  }

  Future<void> _toggle(bool on) async {
    final before = _choice;
    if (before == null || _saving) return;
    setState(() {
      _choice = before.withAuto(on);
      _saving = true;
      _error = null;
    });
    final problem = await (widget.save ?? NegotiationChoiceApi.save)(on);
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (problem != null) {
        _choice = before;
        _error = problem;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = _choice;
    if (c == null || !c.showSwitch) return const SizedBox.shrink();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        key: const ValueKey('auto_accept_my_price'),
        padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 8, 8),
        decoration: BoxDecoration(
          color: c.autoAccept ? const Color(0xffEAF3FF) : const Color(0xffF5F7FB),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: c.autoAccept ? _blue.withValues(alpha: 0.35) : const Color(0xffE3E9F2)),
        ),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text('قبول تلقائي لو كابتن قبل سعري',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.cairo(color: _navy, fontSize: 14, fontWeight: FontWeight.w800)),
              Text(
                _error ?? (c.autoAccept ? 'أول كابتن يقبل سعرك ياخذ المشوار على طول.' : 'تشوف كل العروض وتختار انت.'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.cairo(color: _error != null ? const Color(0xffD92D20) : _muted, fontSize: 11.5, fontWeight: FontWeight.w700, height: 1.35),
              ),
            ]),
          ),
          const SizedBox(width: 6),
          Switch.adaptive(
            key: const ValueKey('auto_accept_switch'),
            value: c.autoAccept,
            activeThumbColor: Colors.white,
            activeTrackColor: _blue,
            onChanged: _saving ? null : _toggle,
          ),
        ]),
      ),
    );
  }
}
