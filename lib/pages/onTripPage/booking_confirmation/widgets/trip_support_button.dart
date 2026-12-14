import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../functions/trip_chat_api.dart';
import '../../../../styles/styles.dart';
import '../../../NavigatorPages/adminchatpage.dart';

/// «خدمة العملاء» on a ride's screen (owner 2026-12-14): a problem in the middle of a ride is one tap from Taxista.
/// The tap tells the admins at once which ride it is (they see its card over the conversation, before he writes a
/// word), then opens the chat with Taxista.
class TripSupportButton extends StatelessWidget {
  const TripSupportButton({super.key, required this.rideId, this.onOpen});

  final String rideId;

  /// tests open something else than the real chat page
  final void Function(BuildContext context)? onOpen;

  /// tests listen here instead of the server
  static Future<void> Function(String rideId) tell = TripChatApi.supportFromRide;

  void _open(BuildContext context) {
    unawaited(tell(rideId));
    final open = onOpen;
    if (open != null) return open(context);
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AdminChatPage()));
  }

  @override
  Widget build(BuildContext context) {
    final dark = isDarkTheme;
    return Semantics(
      button: true,
      label: 'خدمة العملاء',
      child: InkWell(
        key: const ValueKey('trip-support'),
        borderRadius: BorderRadius.circular(14),
        onTap: () => _open(context),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: dark ? const Color(0xFF171B22) : const Color(0xFFF1F6FF),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: dark ? const Color(0xFF2A3342) : const Color(0xFFD6E4FF)),
          ),
          child: Row(children: [
            Container(
              width: 34,
              height: 34,
              decoration: const BoxDecoration(color: Color(0xFF0B2A5B), shape: BoxShape.circle),
              child: const Icon(Icons.support_agent_rounded, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('خدمة العملاء', style: GoogleFonts.cairo(fontSize: 14.5, fontWeight: FontWeight.w800, color: dark ? Colors.white : const Color(0xFF0B2A5B), height: 1.2)),
                Text('في مشكلة في الرحلة؟ كلّمنا ورحلتك قدامنا',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.cairo(fontSize: 11.5, fontWeight: FontWeight.w600, color: dark ? const Color(0xFF9AA6B8) : const Color(0xFF64748B), height: 1.3)),
              ]),
            ),
            Icon(Icons.chevron_left_rounded, color: dark ? const Color(0xFF9AA6B8) : const Color(0xFF64748B)),
          ]),
        ),
      ),
    );
  }
}
