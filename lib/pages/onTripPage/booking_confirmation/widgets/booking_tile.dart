import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Design v2: one booking choice as a tile: a small caption over the current value, with its icon
/// («الدفع / نقدًا», «الوقت / الآن», «كوبونات الخصم / أضف», «التفضيلات / أمتعة»).
class BookingTile extends StatelessWidget {
  const BookingTile({super.key, required this.icon, required this.caption, required this.value, required this.color, this.compact = false});

  final IconData icon;
  final String caption;
  final String value;
  final Color color;
  /// design v3: a lower tile with a smaller icon (payment and time side by side)
  final bool compact;

  @override
  Widget build(BuildContext context) => Container(
        height: compact ? 48 : 56,
        padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .06),
          border: Border.all(color: color.withValues(alpha: .14)),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(children: [
          Icon(icon, color: color, size: compact ? 18 : 22),
          SizedBox(width: compact ? 7 : 9),
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(caption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.cairo(color: color.withValues(alpha: .75), fontSize: compact ? 10.5 : 11, fontWeight: FontWeight.w700, height: 1.2)),
              Text(value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.cairo(color: color, fontSize: compact ? 12.5 : 13.5, fontWeight: FontWeight.w800, height: 1.25)),
            ]),
          ),
          Icon(Icons.keyboard_arrow_down_rounded, color: color.withValues(alpha: .7), size: compact ? 16 : 18),
        ]),
      );
}
