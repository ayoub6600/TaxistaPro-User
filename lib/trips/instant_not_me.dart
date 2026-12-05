/// «الرحلة الفورية» on the rider's account (owner 2026-12-05): a captain typed this rider's number and started a
/// street ride; it is recorded on his account like any ride (history, receipt, stars, wallet). He hears it by push
/// and WhatsApp, and the ride screen asks once: was it him? «مش أنا» takes a running ride off his account (nothing is
/// charged to him) or, once finished, sends it to the team; either way the team is told.
///
/// The server marks the ride `instant_ride` (TripRequestTransformer). The push is `instant_ride_on_account`.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;

import '../functions/functions.dart' show bearerToken, url;

bool _yes(Object? v) => v == true || v == 1 || '$v' == '1' || '$v' == 'true';

class InstantNotMeApi {
  const InstantNotMeApi._();

  static const push = 'instant_ride_on_account';

  static bool handles(Map data) => data['push_type']?.toString() == push;

  /// (ok, the server's words)
  static Future<(bool, String)> report(String requestId) async {
    try {
      final r = await http.post(
        Uri.parse('${url}api/v1/request/instant-ride/not-me'),
        headers: {'Authorization': 'Bearer ${bearerToken.isEmpty ? '' : bearerToken[0].token}', 'Accept': 'application/json'},
        body: {'request_id': requestId},
      ).timeout(const Duration(seconds: 12));
      final body = jsonDecode(r.body);
      final message = body is Map ? body['message']?.toString().trim() ?? '' : '';
      if (r.statusCode == 200) return (true, message.isNotEmpty ? message : 'شكرًا. شلنا الرحلة من حسابك وفريق تاكسيستا يراجعها.');
      return (false, message.isNotEmpty ? message : 'ما قدرناش نوصلوا ردك. جرّب مرة ثانية.');
    } catch (_) {
      return (false, 'ما قدرناش نوصلوا للسيرفر. جرّب مرة ثانية.');
    }
  }
}

typedef InstantNotMeReport = Future<(bool, String)> Function(String requestId);

/// On the ride screen of an instant ride on his account, until he answers.
class InstantNotMeCard extends StatefulWidget {
  const InstantNotMeCard({super.key, required this.requestId, this.captain, this.report, this.onReported});

  final String requestId;
  final String? captain;
  final InstantNotMeReport? report;

  /// after «مش أنا» went through: read the ride again (it is off his account)
  final VoidCallback? onReported;

  /// answered on this phone (the card does not come back for that ride)
  static final Set<String> answered = <String>{};

  /// the card for this ride, or null when it is not an instant ride or he already answered
  static InstantNotMeCard? of(Map ride, {VoidCallback? onReported}) {
    final id = ride['id']?.toString() ?? '';
    if (id.isEmpty || !_yes(ride['instant_ride']) || answered.contains(id)) return null;
    String? captain;
    final driver = ride['driverDetail'];
    if (driver is Map && driver['data'] is Map) {
      final name = (driver['data'] as Map)['name']?.toString().trim() ?? '';
      if (name.isNotEmpty) captain = name.split(RegExp(r'\s+')).first;
    }
    return InstantNotMeCard(requestId: id, captain: captain, onReported: onReported);
  }

  @override
  State<InstantNotMeCard> createState() => _InstantNotMeCardState();
}

class _InstantNotMeCardState extends State<InstantNotMeCard> {
  bool _sending = false;
  bool _gone = false;
  String? _said;

  static const _navy = Color(0xff102A56);
  static const _muted = Color(0xff5B6B86);
  static const _red = Color(0xffD92D20);

  Future<void> _notMe() async {
    if (_sending) return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('الرحلة هذي مش ليك؟', style: GoogleFonts.cairo(fontWeight: FontWeight.w900, color: _navy)),
          content: Text('نشيلوها من حسابك وما يتخصم منك شي، وفريق تاكسيستا يراجعها.',
              style: GoogleFonts.cairo(fontWeight: FontWeight.w600, color: _muted, height: 1.5)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('رجوع', style: GoogleFonts.cairo(fontWeight: FontWeight.w800))),
            FilledButton(
              key: const ValueKey('instant_not_me_sure'),
              style: FilledButton.styleFrom(backgroundColor: _red),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('نعم، مش أنا', style: GoogleFonts.cairo(fontWeight: FontWeight.w900)),
            ),
          ],
        ),
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _sending = true);
    final (ok, words) = await (widget.report ?? InstantNotMeApi.report)(widget.requestId);
    if (!mounted) return;
    setState(() {
      _sending = false;
      _said = words;
    });
    if (ok) {
      InstantNotMeCard.answered.add(widget.requestId);
      widget.onReported?.call();
    }
  }

  void _itsMe() {
    InstantNotMeCard.answered.add(widget.requestId);
    setState(() => _gone = true);
  }

  @override
  Widget build(BuildContext context) {
    if (_gone) return const SizedBox.shrink();
    final who = widget.captain == null ? 'الكابتن' : 'الكابتن ${widget.captain}';
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        key: const ValueKey('instant_not_me_card'),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: const Color(0xffFFF8EB),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xffF6D9A8)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text('🚕 $who بدأ هذي الرحلة برقمك',
              style: GoogleFonts.cairo(color: _navy, fontSize: 14, fontWeight: FontWeight.w900, height: 1.35)),
          Text(_said ?? 'تتسجل في رحلاتك زي أي رحلة. لو مش أنت، قولنا.',
              style: GoogleFonts.cairo(color: _said != null ? _navy : _muted, fontSize: 12, fontWeight: FontWeight.w700, height: 1.4)),
          if (_said == null || !InstantNotMeCard.answered.contains(widget.requestId)) ...[
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey('instant_not_me'),
                  onPressed: _sending ? null : _notMe,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _red,
                    side: const BorderSide(color: Color(0xffF4B4AE), width: 1.5),
                    minimumSize: const Size.fromHeight(42),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: _sending
                      ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2, color: _red))
                      : Text('مش أنا', style: GoogleFonts.cairo(fontSize: 14, fontWeight: FontWeight.w900)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextButton(
                  key: const ValueKey('instant_its_me'),
                  onPressed: _sending ? null : _itsMe,
                  style: TextButton.styleFrom(
                    foregroundColor: _navy,
                    backgroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(42),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text('تمام، أنا', style: GoogleFonts.cairo(fontSize: 14, fontWeight: FontWeight.w800)),
                ),
              ),
            ]),
          ],
        ]),
      ),
    );
  }
}
