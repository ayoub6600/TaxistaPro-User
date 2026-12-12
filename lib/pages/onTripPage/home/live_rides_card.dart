import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../functions/rider_rides.dart';

/// The rides going on now, on the home page (owner 2026-12-13): one line for each, where it is and who comes; a tap
/// opens it. Beside them he asks for another ride as usual.
class LiveRidesCard extends StatelessWidget {
  const LiveRidesCard({super.key, required this.rides, required this.onOpen, this.rtl = true, this.busy});

  final List<Map> rides;
  final void Function(String id) onOpen;
  final bool rtl;

  /// the ride being opened
  final String? busy;

  static const _navy = Color(0xFF102A56), _blue = Color(0xFF1677FF), _sub = Color(0xFF6A7890);

  static bool _yes(Object? v) => v == true || v == 1 || '$v' == '1';

  static Map _driver(Map ride) {
    final d = ride['driverDetail'];
    return d is Map && d['data'] is Map ? d['data'] as Map : const {};
  }

  /// «كابتنك أحمد في الطريق ليك»: (words, color, still searching)
  static (String, Color, bool) stage(Map ride, {bool rtl = true}) {
    final name = '${_driver(ride)['name'] ?? ''}'.trim().split(' ').first;
    if (ride['driver_id'] == null && ride['accepted_at'] == null) {
      return (rtl ? 'ندوروا على كابتن قريب منك' : 'Finding a captain near you', _blue, true);
    }
    if (_yes(ride['is_trip_start'])) return (rtl ? 'الرحلة ماشية${name.isEmpty ? '' : ' مع $name'}' : 'On the way${name.isEmpty ? '' : ' with $name'}', const Color(0xFF168358), false);
    if (_yes(ride['is_driver_arrived'])) return (rtl ? 'كابتنك${name.isEmpty ? '' : ' $name'} وصل ويستنى' : '${name.isEmpty ? 'Your captain' : name} is waiting', const Color(0xFFB45309), false);
    return (rtl ? 'كابتنك${name.isEmpty ? '' : ' $name'} في الطريق ليك' : '${name.isEmpty ? 'Your captain' : name} is coming', const Color(0xFF168358), false);
  }

  /// where to: the first part of the address is enough on one line
  static String place(Map ride, {bool rtl = true}) {
    final drop = '${ride['drop_address'] ?? ''}'.trim();
    if (drop.isEmpty) return rtl ? 'رحلة مفتوحة' : 'Open ride';
    return '${rtl ? 'إلى' : 'To'} ${drop.split(RegExp('[,،]')).first.trim()}';
  }

  TextStyle _t(double size, FontWeight w, Color c) => GoogleFonts.cairo(fontSize: size, fontWeight: w, color: c, height: 1.35);

  @override
  Widget build(BuildContext context) {
    if (rides.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const ValueKey('live-rides'),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 16, offset: Offset(0, 6))],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < rides.length; i++) ...[
          if (i > 0) const Divider(height: 1, indent: 14, endIndent: 14, color: Color(0xFFE7ECF5)),
          _line(rides[i]),
        ],
      ]),
    );
  }

  Widget _line(Map ride) {
    final id = RiderRides.idOf(ride) ?? '';
    final (words, color, searching) = stage(ride, rtl: rtl);
    final car = '${_driver(ride)['car_number'] ?? ''}'.trim();
    return InkWell(
      key: ValueKey('live-ride-$id'),
      borderRadius: BorderRadius.circular(20),
      onTap: busy != null || id.isEmpty ? null : () => onOpen(id),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(children: [
          SizedBox.square(
            dimension: 40,
            child: Stack(alignment: Alignment.center, children: [
              if (searching || busy == id) SizedBox.square(dimension: 40, child: CircularProgressIndicator(strokeWidth: 2.4, color: color)),
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(color: color.withValues(alpha: .12), shape: BoxShape.circle),
                child: Icon(searching ? Icons.search_rounded : Icons.local_taxi_rounded, color: color, size: 19),
              ),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(words, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(14.5, FontWeight.w800, _navy)),
              Text([place(ride, rtl: rtl), if (car.isNotEmpty) '\u2066$car\u2069'].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(12.5, FontWeight.w600, _sub)),
            ]),
          ),
          const SizedBox(width: 8),
          Text(rtl ? 'افتح' : 'Open', style: _t(13, FontWeight.w800, _blue)),
        ]),
      ),
    );
  }
}
