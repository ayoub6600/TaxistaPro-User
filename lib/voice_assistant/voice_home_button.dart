import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// «احكي مع تاكسيستا» on the rider's home, beside the map's own button. Shown only when the server says the
/// rider has the assistant (VoiceBooking.available).
class VoiceHomeButton extends StatelessWidget {
  const VoiceHomeButton({super.key, required this.onTap, this.listening = false});

  final VoidCallback onTap;

  /// the home screen is listening for «يا تاكسيستا» (he turned it on): a small gold dot says so
  final bool listening;

  static const navy = Color(0xFF0B2A5B);
  static const blue = Color(0xFF1677FF);
  static const gold = Color(0xFFF5B301);
  static const label = 'احكي مع تاكسيستا';

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        hint: listening ? 'اطلب مشوارك بصوتك. نسمع فيك لو قلت يا تاكسيستا' : 'اطلب مشوارك بصوتك',
        excludeSemantics: true,
        child: Material(
          color: Colors.white,
          elevation: 5,
          shadowColor: Colors.black.withValues(alpha: .18),
          borderRadius: BorderRadius.circular(27),
          child: InkWell(
            key: const ValueKey('voice-home-button'),
            onTap: onTap,
            borderRadius: BorderRadius.circular(27),
            child: Container(
              height: 54,
              padding: const EdgeInsetsDirectional.only(start: 6, end: 16),
              child: Row(mainAxisSize: MainAxisSize.min, textDirection: TextDirection.rtl, children: [
                Stack(clipBehavior: Clip.none, children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [blue, navy]),
                    ),
                    child: const Icon(Icons.mic_rounded, color: Colors.white, size: 24),
                  ),
                  if (listening)
                    PositionedDirectional(
                      top: -1,
                      end: -1,
                      child: Container(
                        key: const ValueKey('voice-home-listening'),
                        width: 13,
                        height: 13,
                        decoration: BoxDecoration(color: gold, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
                      ),
                    ),
                ]),
                const SizedBox(width: 10),
                Text(label, textDirection: TextDirection.rtl, style: GoogleFonts.cairo(fontSize: 14, fontWeight: FontWeight.w700, color: navy, height: 1.2)),
              ]),
            ),
          ),
        ),
      );
}
