part of '../booking_confirmation.dart';

/// Shown while the rider's driver is being arranged behind the scenes: another driver is being
/// found, or a driver finishing a trip nearby will come next.
class _SearchStatusCard extends StatelessWidget {
  const _SearchStatusCard({required this.width, this.next, this.onCancel});

  final double width;
  final Map? next;

  /// «إلغاء» while he waits for a captain finishing a trip (it may take a while: a favourite on a trip).
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final name = '${next?['name'] ?? ''}';
    final fare = next?['fare'];
    // «الكابتن المفضل أول»: his favourite on a trip took it as his next ride
    final favorite = favoriteNextDriverLines(next);
    final coming = NextDriver.from(next);
    final car = [if ('${next?['car'] ?? ''}'.isNotEmpty) '${next?['car']}', if (fare != null) 'السعر المتفق عليه ${(fare as num) == fare.roundToDouble() ? fare.toInt() : fare}'].join(' · ');
    return Container(
      width: width,
      constraints: BoxConstraints(minHeight: MediaQuery.sizeOf(context).height * 0.36),
      alignment: Alignment.center,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 30),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 16)],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          if (next == null)
            const SizedBox(width: 30, height: 30, child: CircularProgressIndicator(strokeWidth: 3))
          else if (favorite != null)
            const Icon(Icons.star_rounded, color: Color(0xffF5A524), size: 34)
          else
            const Icon(Icons.local_taxi_rounded, color: Color(0xff0A77FF), size: 32),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(
                  next == null
                      ? 'نجهز لك أقرب سائق'
                      : favorite?.first ?? '$name قبل طلبك ✓',
                  style: GoogleFonts.cairo(fontSize: 16, fontWeight: FontWeight.w800, color: const Color(0xff102A56))),
              if (coming != null)
                Text(coming.words, style: GoogleFonts.cairo(fontSize: 13.5, fontWeight: FontWeight.w700, color: const Color(0xff102A56))),
              if (next == null || car.isNotEmpty)
                Text(next == null ? 'لحظات وتظهر بيانات سيارتك.' : car,
                    style: GoogleFonts.cairo(fontSize: 13, fontWeight: FontWeight.w600, color: const Color(0xff55678A))),
            ]),
          ),
        ]),
        if (coming != null) ...[const SizedBox(height: 14), NextDriverSteps(coming)],
        if (next != null && onCancel != null) ...[
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: OutlinedButton(
              onPressed: onCancel,
              style: OutlinedButton.styleFrom(
                backgroundColor: const Color(0xffFFF5F5),
                side: const BorderSide(color: Color(0xffF3C9C9)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              child: Text('إلغاء الطلب', style: GoogleFonts.cairo(color: const Color(0xffB42318), fontSize: 14, fontWeight: FontWeight.w800)),
            ),
          ),
        ],
      ]),
    );
  }
}
