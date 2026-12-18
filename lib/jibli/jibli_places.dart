import 'package:flutter/material.dart';

import '../functions/intercity_api.dart' show IcPlace;
import '../functions/tr.dart';
import '../pages/onTripPage/trip_place.dart';
import '../pages/parcels/parcel_places.dart';
import 'jibli_ui.dart';

/// Where the captain buys («أي محل قريب») and where he brings it: the booking's own search + map, with words
/// of «جيب لي».
class JibliPlaces {
  JibliPlaces._();

  static TripCopy copy({required bool near}) => TripCopy(
        title: tr('من وين لوين؟ 🛍', 'From where to where? 🛍'),
        labels: [near ? tr('وين يشري الكابتن', 'Where the captain buys') : tr('المحل', 'The store'), tr('لوين يجيبها', 'Where he brings it')],
        asks: [
          near ? tr('وين تبي الكابتن يشري؟ (الحي ولا المحل)', 'Where should the captain buy? (the area or the shop)') : tr('المحل', 'The store'),
          tr('لوين يجيبلك أغراضك؟', 'Where should he bring your things?'),
        ],
        confirm: tr('تمام، هذا المكانين', 'Done, these two places'),
        mapHints: [
          tr('حط الدبوس الأخضر وين يشري الكابتن: المحل ولا الحي.', 'Put the green pin where the captain buys: the shop or the area.'),
          tr('حط الدبوس الأزرق وين يجيبلك أغراضك: باب البيت.', 'Put the blue pin where he brings your things: your door.'),
        ],
        mapConfirm: [tr('يشري من هنا', 'Buys around here'), tr('يجيبها هنا', 'Brings it here')],
      );

  /// (where he buys, where it goes); null when he went back. Tests give their own.
  static Future<(IcPlace, IcPlace?)?> Function(BuildContext context, {required IcPlace pick, IcPlace? drop, required TripPointRole role, required bool near}) choose =
      (context, {required pick, drop, required role, required near}) => ParcelPlaces.choose(context, pick: pick, drop: drop, role: role, words: copy(near: near));
}

/// two rows: where he buys (or the store) and where it goes; a tap changes one
class JibliPlaceRows extends StatelessWidget {
  const JibliPlaceRows({super.key, required this.from, required this.to, this.fromLabel, required this.onFrom, required this.onTo, this.km, this.fromHint});

  /// the store's name, or where the captain buys (null: not chosen yet)
  final String? from;
  final String to;
  final String? fromLabel;
  final VoidCallback? onFrom;
  final VoidCallback onTo;
  final String? km;
  final String? fromHint;

  @override
  Widget build(BuildContext context) => JbCard(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(children: [
          _row(const ValueKey('jb-from'), from == null, fromLabel ?? tr('المحل', 'The store'), from ?? tr('اختار المكان', 'Choose the place'), onFrom, true, fromHint),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 15),
            child: Row(children: [
              CustomPaint(size: const Size(2, 14), painter: _Dots()),
              const SizedBox(width: 10),
              const Expanded(child: Divider(height: 1, color: Jb.line)),
            ]),
          ),
          _row(const ValueKey('jb-to'), false, tr('لوين يجيبها', 'Where he brings it'), to, onTo, false, null, km),
        ]),
      );

  Widget _row(Key key, bool missing, String label, String text, VoidCallback? onTap, bool first, String? hint, [String? chip]) => InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
          child: Row(children: [
            Container(
              width: 12,
              height: 12,
              decoration: first
                  ? BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Jb.blue, width: 2.5))
                  : BoxDecoration(color: const Color(0xffE5484D), borderRadius: BorderRadius.circular(3)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: Jb.t(11.5, w: FontWeight.w800, c: Jb.sub)),
                Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: Jb.t(13.5, w: FontWeight.w900, c: missing ? Jb.blue : Jb.ink)),
                if (hint != null) Text(hint, style: Jb.t(11, c: Jb.sub)),
              ]),
            ),
            if (chip != null) ...[JbChip(chip), const SizedBox(width: 4)],
            if (onTap != null) const Icon(Icons.edit_location_alt_rounded, color: Jb.blue, size: 20),
          ]),
        ),
      );
}

class _Dots extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xffC9D3E3)
      ..strokeWidth = 2;
    for (double y = 0; y < size.height; y += 4) {
      canvas.drawLine(Offset(1, y), Offset(1, y + 2), p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
