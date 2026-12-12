import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../functions/functions.dart' show languageDirection;

class BookingBackButton extends StatelessWidget {
  const BookingBackButton({
    super.key,
    required this.onPressed,
    this.enabled = true,
  });

  final VoidCallback onPressed;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return const SizedBox.shrink();

    return Material(
      color: Theme.of(context).colorScheme.surface,
      elevation: 4,
      shadowColor: Colors.black26,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        customBorder: const CircleBorder(),
        child: const SizedBox.square(
          dimension: 46,
          child: Icon(
            Icons.arrow_back_rounded,
            color: Color(0xFF162033),
            size: 25,
          ),
        ),
      ),
    );
  }
}

/// «رحلة ثانية»: the ride on the screen goes on, the home page opens for another one (owner 2026-12-13)
class AnotherRideButton extends StatelessWidget {
  const AnotherRideButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Material(
        key: const ValueKey('another-ride'),
        color: Theme.of(context).colorScheme.surface,
        elevation: 4,
        shadowColor: Colors.black26,
        shape: const StadiumBorder(),
        child: InkWell(
          onTap: onPressed,
          customBorder: const StadiumBorder(),
          child: SizedBox(
            height: 46,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.add_rounded, color: Color(0xFF1677FF), size: 22),
                const SizedBox(width: 4),
                Text(languageDirection == 'rtl' ? 'رحلة ثانية' : 'Another ride', style: GoogleFonts.cairo(fontSize: 14, fontWeight: FontWeight.w800, color: const Color(0xFF162033))),
              ]),
            ),
          ),
        ),
      );
}
