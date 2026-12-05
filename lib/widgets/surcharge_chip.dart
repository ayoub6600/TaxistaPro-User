import 'package:flutter/material.dart';

/// «الزيادات (الليل والطقس)»: what the server says a price carries on top. Read from a quote row or a ride
/// payload, `surcharge: {pct, label, explain, reasons: [{type: night|weather, pct, text}]}`.
/// Null for an older server, a missing field, anything malformed, or 0%: nothing is shown then.
class SurchargeInfo {
  const SurchargeInfo({required this.pct, required this.label, required this.explain, required this.reasons});

  final double pct;
  final String label;
  final String explain;
  final List<SurchargeReason> reasons;

  static SurchargeInfo? from(dynamic raw) {
    if (raw is! Map) return null;
    final pct = double.tryParse('${raw['pct'] ?? ''}') ?? 0;
    if (pct <= 0) return null;
    final reasons = <SurchargeReason>[];
    final list = raw['reasons'];
    if (list is List) {
      for (final r in list) {
        if (r is! Map) continue;
        final p = double.tryParse('${r['pct'] ?? ''}') ?? 0;
        if (p > 0) reasons.add(SurchargeReason('${r['type'] ?? ''}', p, '${r['text'] ?? ''}'.trim()));
      }
    }
    String text(Object? v) => v == null ? '' : '$v'.trim();
    return SurchargeInfo(pct: pct, label: text(raw['label']), explain: text(raw['explain']), reasons: reasons);
  }

  bool get night => reasons.any((r) => r.type == 'night');
  bool get weather => reasons.any((r) => r.type == 'weather');
  bool get both => night && weather;

  /// the moon, the rain, or both (emoji: no icon font is needed, so a code-push patch draws them too)
  String get emoji => both ? '🌙🌧️' : night ? '🌙' : weather ? '🌧️' : '';

  static String number(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  /// «🌙 +20% بعد منتصف الليل», «🌧️ +20% سوء الأحوال الجوية», «🌙🌧️ +40%»
  String get chip {
    final p = '+${number(pct)}%';
    if (reasons.length == 1 && reasons.first.text.isNotEmpty) return '$emoji $p ${reasons.first.text}'.trim();
    if (reasons.isEmpty) return label.isNotEmpty ? label : p;
    return '$emoji $p'.trim();
  }

  /// the one line under the chip once tapped
  String get line => isolate(explain.isNotEmpty ? explain : (label.isNotEmpty ? label : chip));

  /// «+40%» kept as one left-to-right piece inside Arabic (else it reads «40%+»)
  static String isolate(String text) =>
      text.replaceAllMapped(RegExp(r'[+\-−]?\d+(?:[.,]\d+)?%'), (m) => '\u2066${m[0]}\u2069');

  /// the colours: night indigo, weather sky blue, both from one to the other
  Color get ink => both
      ? const Color(0xFF312E81)
      : night
          ? const Color(0xFF3730A3)
          : const Color(0xFF075985);
  List<Color> get paper => both
      ? const [Color(0xFFEEF0FF), Color(0xFFE3F2FD)]
      : night
          ? const [Color(0xFFEEF0FF), Color(0xFFEEF0FF)]
          : const [Color(0xFFE3F2FD), Color(0xFFE3F2FD)];
}

class SurchargeReason {
  const SurchargeReason(this.type, this.pct, this.text);

  final String type;
  final double pct;
  final String text;
}

/// The small chip beside a price: tap it and one line says why («من 23:00 لين 05:00 الأسعار تزيد 20%…»).
/// Shows nothing when [raw] carries no surcharge (an old server, or none now).
class SurchargeChip extends StatefulWidget {
  const SurchargeChip({super.key, required this.raw, this.initiallyOpen = false, this.alignEnd = true});

  final dynamic raw;

  /// open from the start (the review screenshots)
  final bool initiallyOpen;

  /// the line under it sits at the end side (under a price) or the start side
  final bool alignEnd;

  @override
  State<SurchargeChip> createState() => _SurchargeChipState();
}

class _SurchargeChipState extends State<SurchargeChip> {
  late bool _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final s = SurchargeInfo.from(widget.raw);
    if (s == null) return const SizedBox.shrink();
    return Column(
      key: const ValueKey('surcharge-chip'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: widget.alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          label: s.line,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _open = !_open),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3.5),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: s.paper, begin: AlignmentDirectional.centerStart, end: AlignmentDirectional.centerEnd),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: s.ink.withValues(alpha: 0.16)),
              ),
              child: Text(
                SurchargeInfo.isolate(s.chip),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: s.ink, height: 1.35),
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          alignment: widget.alignEnd ? AlignmentDirectional.topEnd : AlignmentDirectional.topStart,
          child: _open
              ? Padding(
                  key: const ValueKey('surcharge-line'),
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    s.line,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.start,
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: s.ink.withValues(alpha: 0.8), height: 1.4),
                  ),
                )
              : const SizedBox(width: 0, height: 0),
        ),
      ],
    );
  }
}
