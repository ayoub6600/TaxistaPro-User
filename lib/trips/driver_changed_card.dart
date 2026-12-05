import 'package:flutter/material.dart';

import '../functions/tr.dart';
import 'driver_changed.dart';

const _ink = Color(0xFF102A56);
const _muted = Color(0xFF55678A);
const _blue = Color(0xFF0873FF);
const _red = Color(0xFFC81E3A);
const _star = Color(0xFFF5A623);

/// «تبدّل كابتن رحلتك (بكرة 7:30)» · «الكابتن علي · كيا ريو فضي · ★ 4.9» with «تمام» and
/// «إلغاء ببلاش» (board 6ب). [onCancel] null: the ride can no longer be cancelled from the list, so
/// only «تمام» shows. [embedded]: inside a ride card of «الرحلات القادمة» (tinted, no shadow).
class DriverChangedCard extends StatefulWidget {
  const DriverChangedCard({
    super.key,
    required this.change,
    required this.onOk,
    this.onCancel,
    this.embedded = false,
    this.now,
  });

  final DriverChange change;
  final Future<void> Function() onOk;
  final VoidCallback? onCancel;
  final bool embedded;

  /// the clock for «اليوم / بكرة» (tests)
  final DateTime? now;

  @override
  State<DriverChangedCard> createState() => _DriverChangedCardState();
}

class _DriverChangedCardState extends State<DriverChangedCard> {
  bool _busy = false;

  Future<void> _ok() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onOk();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final change = widget.change;
    final details = change.details;
    final rating = change.ratingText;
    final line = <InlineSpan>[
      for (var i = 0; i < details.length; i++) TextSpan(text: i == 0 ? details[i] : ' · ${details[i]}'),
      if (rating != null) ...[
        if (details.isNotEmpty) const TextSpan(text: ' · '),
        const WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Icon(Icons.star_rounded, size: 14, color: _star),
        ),
        TextSpan(text: ' $rating'),
      ],
    ];
    return Directionality(
      textDirection: appRtl ? TextDirection.rtl : TextDirection.ltr,
      child: Container(
        key: const ValueKey('driver-changed-card'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: widget.embedded ? const Color(0xFFF3F7FF) : Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: widget.embedded ? Border.all(color: const Color(0x260873FF)) : null,
          boxShadow: widget.embedded ? null : const [BoxShadow(color: Color(0x2E102A56), blurRadius: 24, offset: Offset(0, 8))],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: widget.embedded ? Colors.white : const Color(0xFFEEF4FF), shape: BoxShape.circle),
              child: const Icon(Icons.swap_horiz_rounded, color: _blue, size: 22),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(
                  change.title(now: widget.now),
                  style: const TextStyle(color: _ink, fontSize: 15, fontWeight: FontWeight.w900, height: 1.4),
                ),
                if (line.isNotEmpty)
                  Text.rich(
                    TextSpan(children: line),
                    key: const ValueKey('driver-changed-line'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: _muted, fontSize: 13, fontWeight: FontWeight.w700, height: 1.4),
                  ),
              ]),
            ),
          ]),
          const SizedBox(height: 9),
          Row(children: [
            Expanded(
              flex: 12,
              child: SizedBox(
                height: 40,
                child: FilledButton(
                  key: const ValueKey('driver-changed-ok'),
                  onPressed: _busy ? null : _ok,
                  style: FilledButton.styleFrom(
                    backgroundColor: _blue,
                    disabledBackgroundColor: _blue.withValues(alpha: .6),
                    foregroundColor: Colors.white,
                    padding: EdgeInsets.zero,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                  ),
                  child: _busy
                      ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : Text(tr('تمام', 'OK'), style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
                ),
              ),
            ),
            if (widget.onCancel != null) ...[
              const SizedBox(width: 8),
              Expanded(
                flex: 10,
                child: SizedBox(
                  height: 40,
                  child: OutlinedButton(
                    key: const ValueKey('driver-changed-cancel'),
                    onPressed: _busy ? null : widget.onCancel,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _red,
                      backgroundColor: widget.embedded ? Colors.white : null,
                      padding: EdgeInsets.zero,
                      side: BorderSide(color: _red.withValues(alpha: .35), width: 1.5),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                    ),
                    child: Text(tr('إلغاء ببلاش', 'Cancel for free'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                  ),
                ),
              ),
            ],
          ]),
        ]),
      ),
    );
  }
}

/// The home line under «رحلتك المجدولة»: the earliest booking whose captain changed, until «تمام»
/// (or the ride is cancelled or starts). Nothing at all when no ride has `driver_changed`.
class DriverChangedHomeCard extends StatelessWidget {
  const DriverChangedHomeCard({super.key, required this.rides, required this.onCancel, this.now});

  /// the payload items the home screen has (scheduled list + open bookings)
  final List<Object?> rides;

  /// «إلغاء ببلاش»: the app's own scheduled cancel for this ride
  final void Function(DriverChange change) onCancel;
  final DateTime? now;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Set<String>>(
        valueListenable: DriverChangeState.seen,
        builder: (context, seen, _) {
          final change = DriverChangeState.firstPending(rides, seen: seen);
          if (change == null) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: DriverChangedCard(
              key: ValueKey('driver-changed-${change.key}'),
              change: change,
              now: now,
              onOk: () => DriverChangeState.acknowledge(change),
              onCancel: change.canCancel ? () => onCancel(change) : null,
            ),
          );
        },
      );
}
