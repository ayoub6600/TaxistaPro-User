import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;

import '../functions/functions.dart';
import 'women_ride.dart';

/// «تاكسيستا نسائي قريبًا» (owner 2026-11-29): the rider sees the service before it opens, «بلّغني» puts
/// him on the list for his city, and the server tells him the day the admin opens it.
class WomenSoon {
  WomenSoon._();

  /// the services he pressed «بلّغني» on in this session; the list is the city's, so every women card says «بنبلّغك»
  static final Set<String> asked = {};

  static bool notified(Map service) => service['soon_notify'] == true || asked.isNotEmpty;

  static Future<(bool, String)> notifyMe(String zoneTypeId) async {
    try {
      final r = await http
          .post(Uri.parse('${url}api/v1/request/women/notify-me'),
              headers: {
                'Authorization': 'Bearer ${bearerToken.isEmpty ? '' : bearerToken[0].token}',
                'Accept': 'application/json',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({'zone_type_id': zoneTypeId}))
          .timeout(const Duration(seconds: 20));
      final body = jsonDecode(r.body);
      final ok = r.statusCode == 200 && body is Map && body['success'] == true;
      return (ok, body is Map ? '${body['message'] ?? ''}' : '');
    } catch (_) {
      return (false, 'انقطع الاتصال. جرّب مرة ثانية.');
    }
  }

  /// the sheet a tap on a «قريبًا» service opens
  static Future<void> show(BuildContext context, Map service) {
    final id = '${service['zone_type_id']}';
    var done = notified(service);
    var busy = false;
    String? note;
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => Directionality(
          textDirection: TextDirection.rtl,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              child: Column(
                key: const ValueKey('women-soon-sheet'),
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(width: 42, height: 4, decoration: BoxDecoration(color: const Color(0xFFD5DCEB), borderRadius: BorderRadius.circular(4))),
                  ),
                  const SizedBox(height: 14),
                  Row(children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: const BoxDecoration(color: WomenRide.pinkSoft, shape: BoxShape.circle),
                      child: const Icon(Icons.hourglass_top_rounded, color: WomenRide.pink, size: 24),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${service['name'] ?? 'تاكسيستا نسائي'}', style: GoogleFonts.cairo(fontSize: 17, fontWeight: FontWeight.w800, color: const Color(0xFF0F1B33))),
                        Text('${service['soon_title'] ?? 'قريبًا'}', style: GoogleFonts.cairo(fontSize: 13, fontWeight: FontWeight.w800, color: WomenRide.pink)),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  Text(
                    '${service['soon_text'] ?? 'تاكسيستا نسائي قريبًا: سائقات نساء يوصلن النساء والأطفال والعائلات. نبلّغك أول ما يبدأ؟'}',
                    style: GoogleFonts.cairo(fontSize: 14, height: 1.6, color: const Color(0xFF34405A)),
                  ),
                  if (note != null) ...[
                    const SizedBox(height: 6),
                    Text(note!, style: GoogleFonts.cairo(fontSize: 12.5, color: done ? const Color(0xFF15803D) : const Color(0xFFB42318), fontWeight: FontWeight.w700)),
                  ],
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 50,
                    child: done
                        ? OutlinedButton.icon(
                            key: const ValueKey('women-soon-done'),
                            style: OutlinedButton.styleFrom(
                                foregroundColor: WomenRide.pink,
                                side: const BorderSide(color: WomenRide.pink),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                            onPressed: () => Navigator.of(ctx).pop(),
                            icon: const Icon(Icons.notifications_active_rounded),
                            label: Text('بنبلّغك أول ما يبدأ ✅', style: GoogleFonts.cairo(fontSize: 15, fontWeight: FontWeight.w800)),
                          )
                        : ElevatedButton.icon(
                            key: const ValueKey('women-soon-notify'),
                            style: ElevatedButton.styleFrom(
                                backgroundColor: WomenRide.pink, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                            onPressed: busy
                                ? null
                                : () async {
                                    setState(() => busy = true);
                                    final (ok, msg) = await notifyMe(id);
                                    if (ok) asked.add(id);
                                    setState(() {
                                      busy = false;
                                      done = ok;
                                      note = msg.isNotEmpty ? msg : (ok ? 'تمام ✅' : 'ما تمش. جرّب مرة ثانية.');
                                    });
                                  },
                            icon: busy
                                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                : const Icon(Icons.notifications_none_rounded),
                            label: Text('بلّغني أول ما يبدأ', style: GoogleFonts.cairo(fontSize: 15, fontWeight: FontWeight.w800)),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
