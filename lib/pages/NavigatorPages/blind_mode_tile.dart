import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../functions/tr.dart';
import '../../styles/styles.dart';
import '../../voice_assistant/voice_blind.dart';
import '../../voice_assistant/voice_booking.dart';

/// Settings: «وضع الكفيف» (owner 2026-12-17). Shown to the riders who have the assistant; kept on the phone.
class BlindModeTile extends StatefulWidget {
  const BlindModeTile({super.key});

  @override
  State<BlindModeTile> createState() => _BlindModeTileState();
}

class _BlindModeTileState extends State<BlindModeTile> {
  @override
  void initState() {
    super.initState();
    VoiceBlind.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!VoiceBooking.available) return const SizedBox.shrink();
    final media = MediaQuery.of(context).size;
    return ValueListenableBuilder<bool>(
      valueListenable: VoiceBlind.on,
      builder: (context, on, _) => MergeSemantics(
        child: InkWell(
          key: const ValueKey('blind-mode-tile'),
          onTap: () => VoiceBlind.set(!on),
          child: Container(
            color: page,
            padding: EdgeInsets.all(media.width * 0.03),
            child: Row(children: [
              Icon(Icons.mic_rounded, size: media.width * 0.075, color: Colors.blue),
              SizedBox(width: media.width * 0.025),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('وضع الكفيف', 'Blind mode'),
                      style: GoogleFonts.cairo(fontSize: media.width * sixteen, fontWeight: FontWeight.w700, color: textColor)),
                  Text(
                      tr('تاكسيستا يفتح أول ما تفتح التطبيق، وتطلب بصوتك أي شي: مشوار، قداش في محفظتك، مشاويرك، الدعم',
                          'Taxista opens with the app; ask by voice for a ride, your wallet, your trips or support'),
                      style: GoogleFonts.cairo(fontSize: media.width * twelve, height: 1.4, color: textColor.withValues(alpha: 0.6))),
                ]),
              ),
              SizedBox(
                height: media.width * 0.07,
                child: Switch(key: const ValueKey('blind-mode-switch'), value: on, onChanged: VoiceBlind.set),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
