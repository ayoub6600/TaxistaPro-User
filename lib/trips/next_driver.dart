import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../pages/onTripPage/booking_confirmation/waiting/waiting_search.dart' show waitingMinutes;

/// «معاه رحلة وباقيله 5 دقايق» (owner 2026-12-12): a captain finishing a trip near the rider took his ride as the next
/// one. The ride's `next_driver` says his minutes left, his car and about where he finishes; the rider reads it in the
/// card and sees it on the map: the car, the end of that trip, then the way to him.

const _navy = Color(0xff102A56);
const _blue = Color(0xff0A77FF);
const _muted = Color(0xff55678A);

int? _int(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');

LatLng? _place(Object? v) {
  if (v is! Map) return null;
  final lat = double.tryParse('${v['lat']}'), lng = double.tryParse('${v['lng']}');
  return lat == null || lng == null || (lat == 0 && lng == 0) ? null : LatLng(lat, lng);
}

class NextDriver {
  const NextDriver({this.tripMinutes, this.eta, this.car, this.tripEnd});

  /// minutes left of his trip; 0 = he finished it and comes; null = not known (older servers, a silent phone)
  final int? tripMinutes;

  /// minutes until he reaches the rider
  final int? eta;
  final LatLng? car;
  final LatLng? tripEnd;

  static NextDriver? from(Object? next) =>
      next is! Map ? null : NextDriver(tripMinutes: _int(next['trip_minutes']), eta: _int(next['eta_minutes']), car: _place(next['at']), tripEnd: _place(next['trip_end']));

  bool get finished => tripMinutes == 0;

  /// «معاه رحلة وباقيله 5 دقايق، وبعدها يجيك طول»
  String get words => switch (tripMinutes) {
        null => 'يكمّل رحلته وبعدها يجيك طول',
        0 => 'كمّل رحلته وجاي لك توا',
        final m => 'معاه رحلة وباقيله ${waitingMinutes(m)}، وبعدها يجيك طول',
      };

  /// what the camera frames: the car, the end of his trip, the rider
  List<LatLng>? points(LatLng? pickup) => car == null || pickup == null ? null : [car!, if (tripEnd != null && !finished) tripEnd!, pickup];

  /// grey to the end of his trip, blue from there to the rider
  Set<Polyline> lines(LatLng? pickup) {
    if (car == null || pickup == null) return const {};
    Polyline line(String id, LatLng a, LatLng b, Color c) =>
        Polyline(polylineId: PolylineId(id), points: [a, b], color: c, width: 4, geodesic: true, patterns: [PatternItem.dash(18), PatternItem.gap(10)]);
    if (finished || tripEnd == null) return {line('next-to-me', car!, pickup, _blue)};
    return {line('next-trip', car!, tripEnd!, const Color(0xff8A97AD)), line('next-to-me', tripEnd!, pickup, _blue)};
  }

  Set<Marker> markers({BitmapDescriptor? carIcon, BitmapDescriptor? endIcon}) => {
        if (car != null && carIcon != null)
          Marker(markerId: const MarkerId('next-car'), position: car!, icon: carIcon, anchor: const Offset(.5, .5), flat: true, zIndex: 4),
        if (tripEnd != null && !finished && endIcon != null)
          Marker(markerId: const MarkerId('next-trip-end'), position: tripEnd!, icon: endIcon, anchor: const Offset(.5, 1), zIndex: 5),
      };
}

/// the words over the end of his trip on the map: a navy bubble with its point on the place
Future<BitmapDescriptor> nextDriverEndIcon(String words, {double scale = 3}) async {
  final text = TextPainter(
    text: TextSpan(text: words, style: GoogleFonts.cairo(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800, height: 1.3)),
    textDirection: TextDirection.rtl,
    maxLines: 1,
  )..layout();
  final w = text.width + 24, h = text.height + 12;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(scale);
  final paint = Paint()..color = _navy;
  canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, h), const Radius.circular(12)), paint);
  canvas.drawPath(
      Path()
        ..moveTo(w / 2 - 7, h - 1)
        ..lineTo(w / 2 + 7, h - 1)
        ..lineTo(w / 2, h + 8)
        ..close(),
      paint);
  text.paint(canvas, const Offset(12, 6));
  final image = await recorder.endRecording().toImage((w * scale).ceil(), ((h + 8) * scale).ceil());
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  return BitmapDescriptor.bytes(png!.buffer.asUint8List(), width: w, height: h + 8);
}

/// the two steps in the card: his trip, then the rider
class NextDriverSteps extends StatelessWidget {
  const NextDriverSteps(this.next, {super.key});

  final NextDriver next;

  @override
  Widget build(BuildContext context) {
    Widget step(IconData icon, String title, String? sub, bool now) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
            decoration: BoxDecoration(
                color: now ? const Color(0xffEAF3FF) : const Color(0xffF5F7FB), borderRadius: BorderRadius.circular(16), border: Border.all(color: now ? _blue : const Color(0xffE4E9F2), width: now ? 1.5 : 1)),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, color: now ? _blue : _muted, size: 22),
              const SizedBox(height: 2),
              Text(title, textAlign: TextAlign.center, style: GoogleFonts.cairo(fontSize: 13, fontWeight: FontWeight.w800, color: _navy, height: 1.4)),
              if (sub != null) Text(sub, textAlign: TextAlign.center, style: GoogleFonts.cairo(fontSize: 14, fontWeight: FontWeight.w900, color: now ? _blue : _navy, height: 1.4)),
            ]),
          ),
        );
    final done = next.finished;
    return Row(key: const ValueKey('next-driver-steps'), children: [
      step(done ? Icons.check_circle_rounded : Icons.flag_rounded, done ? 'كمّل رحلته' : 'يكمّل رحلته', next.tripMinutes == null || done ? null : waitingMinutes(next.tripMinutes!), !done),
      const Padding(padding: EdgeInsets.symmetric(horizontal: 6), child: Icon(Icons.arrow_forward_rounded, size: 18, color: _muted)),
      step(Icons.person_pin_circle_rounded, 'يوصلك', (next.eta ?? 0) > 0 ? 'حوالي ${waitingMinutes(next.eta!)}' : null, done),
    ]);
  }
}
