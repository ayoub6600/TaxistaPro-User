import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

/// The rider raised his price (owner 2026-12-14: «وكأنه عمل حاجة قوية»): for two seconds the screen says it
/// loudly - the new price, waves going out to the captains, and how many of them just saw it. It never blocks a
/// touch and takes itself away. All drawn here, so a code update can carry it.
class RaiseSentBurst extends StatefulWidget {
  const RaiseSentBurst({super.key, required this.fare, required this.currency, this.told, this.onDone});

  final String fare;
  final String currency;

  /// the captains who just saw the new price (the server's count); null on an older server
  final int? told;
  final VoidCallback? onDone;

  /// what the second line says
  static String reached(int? told) => switch (told) {
        null || <= 0 => 'وصل توا للكباتن القريبين منك',
        1 => 'وصل توا لكابتن قريب منك',
        2 => 'وصل توا لكابتنين قريبين منك',
        <= 10 => 'وصل توا لـ $told كباتن قريبين منك',
        _ => 'وصل توا لـ $told كابتن قريب منك',
      };

  /// Shows it above everything on this screen; touches pass through.
  static void show(BuildContext context, {required String fare, required String currency, int? told}) {
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;
    late final OverlayEntry entry;
    entry = OverlayEntry(builder: (_) => IgnorePointer(child: RaiseSentBurst(fare: fare, currency: currency, told: told, onDone: () => entry.remove())));
    overlay.insert(entry);
    HapticFeedback.mediumImpact();
  }

  @override
  State<RaiseSentBurst> createState() => _RaiseSentBurstState();
}

class _RaiseSentBurstState extends State<RaiseSentBurst> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2300))
    ..forward().whenComplete(() {
      widget.onDone?.call();
    });

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        final pop = Curves.elasticOut.transform((t * 2.4).clamp(0.0, 1.0));
        final fade = (t < .8 ? 1.0 : (1 - t) / .2).clamp(0.0, 1.0);
        return Opacity(
          opacity: fade,
          child: Stack(alignment: Alignment.center, children: [
            Positioned.fill(child: CustomPaint(painter: _WavesPainter(t))),
            Transform.scale(
              scale: .5 + .5 * pop,
              child: Container(
                key: const ValueKey('raise-sent'),
                margin: const EdgeInsets.symmetric(horizontal: 36),
                padding: const EdgeInsets.fromLTRB(22, 16, 22, 18),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF1D4ED8), Color(0xFF0D1A3D)]),
                  borderRadius: BorderRadius.circular(26),
                  border: Border.all(color: const Color(0xFFF6C344), width: 2),
                  boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 30, offset: Offset(0, 12))],
                ),
                child: Directionality(
                  textDirection: TextDirection.rtl,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Transform.translate(offset: Offset(0, -6 * math.sin(t * math.pi * 3)), child: const Text('🚀', style: TextStyle(fontSize: 40))),
                    const SizedBox(height: 4),
                    Text('سعرك صار ${widget.fare} ${widget.currency}',
                        textAlign: TextAlign.center, style: GoogleFonts.cairo(fontSize: 22, fontWeight: FontWeight.w900, color: const Color(0xFFF6C344), height: 1.3)),
                    const SizedBox(height: 2),
                    Text(RaiseSentBurst.reached(widget.told),
                        textAlign: TextAlign.center, style: GoogleFonts.cairo(fontSize: 14.5, fontWeight: FontWeight.w800, color: Colors.white, height: 1.4)),
                  ]),
                ),
              ),
            ),
          ]),
        );
      },
    );
  }
}

/// Waves going out from the middle, like a call going out to the captains, with a few sparks on their way.
class _WavesPainter extends CustomPainter {
  _WavesPainter(this.t);

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final reach = size.shortestSide * .75;
    for (var i = 0; i < 3; i++) {
      final life = ((t * 1.5) - i * .22).clamp(0.0, 1.0);
      if (life <= 0 || life >= 1) continue;
      canvas.drawCircle(
        c,
        reach * Curves.easeOut.transform(life),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5 * (1 - life) + 1
          ..color = const Color(0xFFF6C344).withValues(alpha: .7 * (1 - life)),
      );
    }
    final rnd = math.Random(7);
    for (var i = 0; i < 18; i++) {
      final a = rnd.nextDouble() * math.pi * 2;
      final far = reach * (.45 + rnd.nextDouble() * .7);
      final life = ((t * 1.7) - rnd.nextDouble() * .25).clamp(0.0, 1.0);
      if (life <= 0 || life >= 1) continue;
      final p = c + Offset(math.cos(a), math.sin(a)) * far * Curves.easeOutCubic.transform(life);
      canvas.drawCircle(p, 3.2 * (1 - life) + 1, Paint()..color = (i.isEven ? const Color(0xFFF6C344) : Colors.white).withValues(alpha: 1 - life));
    }
  }

  @override
  bool shouldRepaint(covariant _WavesPainter old) => old.t != t;
}
