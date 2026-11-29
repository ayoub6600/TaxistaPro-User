import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// «تاكسيستا نسائي» (owner 2026-11-28): two services driven by women only. A woman books as usual; a man (or an
/// account without a gender) says who rides before the request goes out, and the captain reads it on the request.
class WomenRide {
  WomenRide._();

  static const pink = Color(0xFFD8336F);
  static const pinkSoft = Color(0xFFFDEBF2);

  /// a women service in the server's services list
  static bool isWomen(dynamic service) => service is Map && service['women_only'] == true;

  /// «قريبًا» (owner 2026-11-29): on the list with «بلّغني», never booked until the admin opens it
  static bool isSoon(dynamic service) => isWomen(service) && service['coming_soon'] == true;

  /// the service to select by default: the server's default, else the first one, never a «قريبًا» one
  static int? firstBookable(List services, int? preferred) {
    if (preferred != null && preferred >= 0 && preferred < services.length && !isSoon(services[preferred])) return preferred;
    final i = services.indexWhere((s) => !isSoon(s));
    return i >= 0 ? i : preferred;
  }

  /// the server asks this rider who rides (he is not a woman)
  static bool asksPassenger(dynamic service) => isWomen(service) && service['ask_passenger'] == true;

  /// the choices the server sent, else the three the owner chose
  static List<Map<String, String>> options(dynamic service) {
    final raw = service is Map ? service['passenger_options'] : null;
    if (raw is List && raw.isNotEmpty) {
      return [
        for (final o in raw)
          if (o is Map && o['key'] != null) {'key': '${o['key']}', 'label': '${o['label'] ?? o['key']}'},
      ];
    }
    return const [
      {'key': 'woman', 'label': 'امرأة (مش أنا)'},
      {'key': 'with_woman', 'label': 'أنا ومعاي امرأة'},
      {'key': 'child', 'label': 'طفل أو أطفال'},
    ];
  }

  static const hints = {
    'woman': 'توصيل لزوجتك، أختك، أمك…',
    'with_woman': 'انت راكب مع عيلتك',
    'child': 'مثلًا للمدرسة',
  };

  /// who rides, chosen for the booking being sent now (cleared once it went out)
  static String? passenger;

  /// adds «who rides» to a booking's JSON body when the rider chose it
  static String withPassenger(dynamic body) {
    if (passenger == null || body is! String) return body.toString();
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map) return body;
      return jsonEncode({...decoded, 'women_passenger': passenger});
    } catch (_) {
      return body;
    }
  }

  /// «مين الراكب؟»: null when he closes the sheet (nothing is sent)
  static Future<String?> askWhoRides(BuildContext context, dynamic service) {
    final opts = options(service);
    String? picked = opts.first['key'];
    return showModalBottomSheet<String>(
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
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(width: 42, height: 4, decoration: BoxDecoration(color: const Color(0xFFD5DCEB), borderRadius: BorderRadius.circular(4))),
                  ),
                  const SizedBox(height: 12),
                  Text('مين الراكب؟', style: GoogleFonts.cairo(fontSize: 18, fontWeight: FontWeight.w800, color: const Color(0xFF0F1B33))),
                  Text('السائقة تشوف اختيارك قبل ما تقبل الطلب.', style: GoogleFonts.cairo(fontSize: 13, color: const Color(0xFF5D6B85))),
                  const SizedBox(height: 10),
                  for (final o in opts)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: InkWell(
                        key: ValueKey('women-passenger-${o['key']}'),
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => setState(() => picked = o['key']),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: picked == o['key'] ? const Color(0xFFFFF5F9) : Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: picked == o['key'] ? pink : const Color(0xFFE1E7F1), width: 1.5),
                          ),
                          child: Row(children: [
                            Icon(picked == o['key'] ? Icons.radio_button_checked : Icons.radio_button_off,
                                color: picked == o['key'] ? pink : const Color(0xFFB9C4D8), size: 20),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(o['label']!, style: GoogleFonts.cairo(fontSize: 14, fontWeight: FontWeight.w700, color: const Color(0xFF0F1B33))),
                                if (hints[o['key']] != null)
                                  Text(hints[o['key']]!, style: GoogleFonts.cairo(fontSize: 11.5, color: const Color(0xFF5D6B85))),
                              ]),
                            ),
                          ]),
                        ),
                      ),
                    ),
                  const SizedBox(height: 4),
                  SizedBox(
                    height: 50,
                    child: ElevatedButton(
                      key: const ValueKey('women-passenger-confirm'),
                      style: ElevatedButton.styleFrom(backgroundColor: pink, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                      onPressed: picked == null ? null : () => Navigator.of(ctx).pop(picked),
                      child: Text('تأكيد', style: GoogleFonts.cairo(fontSize: 15, fontWeight: FontWeight.w800)),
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
