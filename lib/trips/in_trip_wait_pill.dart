import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'open_steps.dart';

/// Owner 2026-12-10: while the trip is on and the captain's car really stands (more than 2 minutes,
/// the captain app's rule), the rider sees «⏱ انتظار داخل الرحلة: 4 د» so the receipt is no surprise.
/// Open rides have their own meter; this is for the others.
class InTripWaitPill extends StatefulWidget {
  const InTripWaitPill({super.key, required this.rideId});
  final String rideId;

  static Widget? of(Map ride) {
    final started = ride['is_trip_start'] == 1 || ride['is_trip_start'] == true;
    final over = '${ride['is_completed']}' == '1' || '${ride['is_cancelled']}' == '1';
    if (!started || over || OpenSteps.of(ride) != null || ride['id'] == null) return null;
    return InTripWaitPill(key: ValueKey('in-trip-wait-${ride['id']}'), rideId: '${ride['id']}');
  }

  /// the line, or null under a minute
  static String? line(int standSeconds) {
    final m = standSeconds ~/ 60;
    return m <= 0 ? null : '⏱ انتظار داخل المشوار: $m د';
  }

  @override
  State<InTripWaitPill> createState() => _InTripWaitPillState();
}

class _InTripWaitPillState extends State<InTripWaitPill> {
  @override
  void initState() {
    super.initState();
    OpenMeterFeed.start(widget.rideId);
  }

  @override
  void dispose() {
    OpenMeterFeed.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: OpenMeterFeed.value,
        builder: (_, v, __) {
          final text = InTripWaitPill.line(v.standSeconds);
          if (text == null) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(color: const Color(0xFFFFF4E5), borderRadius: BorderRadius.circular(14)),
              child: Text(text, style: GoogleFonts.cairo(fontSize: 13, fontWeight: FontWeight.w700, color: const Color(0xFF9A4B00))),
            ),
          );
        },
      );
}
