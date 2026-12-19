import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// The search screen before the request has reached the server (owner 2026-12-19: the screens after booking felt
/// slow, a dim card and a blank cover on a weak network). The map stays in sight and «نبحث لك عن كابتن…» comes with
/// its radar at once; taps are held until the real search screen takes over. On a weak network it says the
/// booking is being sent again and is never lost or doubled.
class SearchStartSheet extends StatefulWidget {
  const SearchStartSheet({super.key, this.attempt = 1, this.attempts = 3, this.rtl = true});

  /// the send's try now (BookingSend): from the second one, the weak network is said
  final int attempt, attempts;
  final bool rtl;

  @override
  State<SearchStartSheet> createState() => _SearchStartSheetState();
}

class _SearchStartSheetState extends State<SearchStartSheet> with SingleTickerProviderStateMixin {
  static const _blue = Color(0xFF1677FF), _navy = Color(0xFF0B2A5B), _muted = Color(0xFF5B6B85);

  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // still for a rider who asked the phone for less motion
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _pulse.value = .35;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final bottom = MediaQuery.paddingOf(context).bottom;
    final rtl = widget.rtl;
    final weak = widget.attempt >= 2;
    final title = weak ? (rtl ? 'الإنترنت ضعيف…' : 'Weak internet…') : (rtl ? 'نبحث لك عن كابتن…' : 'Finding you a captain…');
    final sub = weak
        ? (rtl
            ? 'نعيد إرسال طلبك (المحاولة ${widget.attempt} من ${widget.attempts}). طلبك لن يتكرر ولن يضيع.'
            : 'Sending your booking again (try ${widget.attempt} of ${widget.attempts}). It will not be duplicated or lost.')
        : (rtl ? 'نوصّل طلبك للكباتن القريبين منك' : 'Sending your request to the captains near you');
    return SizedBox(
      key: const Key('search-start-sheet'),
      width: size.width,
      height: size.height,
      child: Directionality(
        textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
        child: Stack(children: [
          // the screen under it waits: no second press, no back to the prices while the request goes
          const ModalBarrier(dismissible: false, color: Colors.transparent),
          const Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00FFFFFF), Color(0x55FFFFFF), Color(0xD9FFFFFF)],
                    stops: [0, .38, .6],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                child: Container(
                  constraints: BoxConstraints(minHeight: size.height * .46),
                  padding: EdgeInsets.fromLTRB(24, 14, 24, 24 + bottom),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .9),
                    border: Border(top: BorderSide(color: Colors.white.withValues(alpha: .8))),
                  ),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Container(width: 40, height: 4, decoration: BoxDecoration(color: const Color(0xFFDCE7F7), borderRadius: BorderRadius.circular(4))),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: 168,
                      height: 168,
                      child: AnimatedBuilder(
                        animation: _pulse,
                        builder: (context, child) => CustomPaint(painter: _Radar(_pulse.value), child: child),
                        child: Center(
                          child: Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                              color: _blue,
                              shape: BoxShape.circle,
                              boxShadow: [BoxShadow(color: _blue.withValues(alpha: .35), blurRadius: 18, offset: const Offset(0, 6))],
                            ),
                            child: const Icon(Icons.local_taxi_rounded, color: Colors.white, size: 32),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Semantics(
                      liveRegion: true,
                      child: Text(title, textAlign: TextAlign.center, style: GoogleFonts.cairo(fontSize: 20, fontWeight: FontWeight.w800, color: _navy, height: 1.35)),
                    ),
                    const SizedBox(height: 6),
                    Text(sub, textAlign: TextAlign.center, style: GoogleFonts.cairo(fontSize: 14, fontWeight: FontWeight.w600, color: _muted, height: 1.6)),
                    const SizedBox(height: 18),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: const LinearProgressIndicator(minHeight: 4, color: _blue, backgroundColor: Color(0x1A1677FF)),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// three blue rings going out from the taxi
class _Radar extends CustomPainter {
  _Radar(this.t);

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final most = math.min(size.width, size.height) / 2;
    for (var i = 0; i < 3; i++) {
      final p = (t + i / 3) % 1;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0xFF1677FF).withValues(alpha: (1 - p) * .45);
      canvas.drawCircle(c, 32 + (most - 32) * p, paint);
    }
  }

  @override
  bool shouldRepaint(_Radar old) => old.t != t;
}
