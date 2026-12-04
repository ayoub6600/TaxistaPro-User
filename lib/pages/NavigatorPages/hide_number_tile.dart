import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../functions/functions.dart';
import '../../functions/rider_privacy.dart';
import '../../functions/tr.dart';
import '../../styles/styles.dart';

/// Settings: «إخفاء رقمي عن الكابتن» (board ج1). Off by default; the server keeps it. Hidden on a
/// server that does not know the setting yet.
class HideNumberTile extends StatefulWidget {
  const HideNumberTile({super.key});

  @override
  State<HideNumberTile> createState() => _HideNumberTileState();
}

class _HideNumberTileState extends State<HideNumberTile> {
  bool _on = RiderPrivacy.hidden;
  bool _known = userDetails.containsKey('hide_mobile');
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    RiderPrivacy.load().then((on) {
      if (!mounted || on == null) return;
      setState(() {
        _on = on;
        _known = true;
      });
    });
  }

  Future<void> _toggle(bool hide) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _on = hide;
    });
    final r = await RiderPrivacy.set(hide);
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (!r.ok) _on = !hide;
    });
    if (r.message.isNotEmpty) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        content: Text(r.message, style: GoogleFonts.cairo(fontSize: 14, fontWeight: FontWeight.w600)),
        behavior: SnackBarBehavior.floating,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_known) return const SizedBox.shrink();
    final media = MediaQuery.of(context).size;
    return InkWell(
      key: const ValueKey('hide-number-tile'),
      onTap: _saving ? null : () => _toggle(!_on),
      child: Container(
        color: page,
        padding: EdgeInsets.all(media.width * 0.03),
        child: Row(children: [
          Icon(_on ? Icons.lock_rounded : Icons.lock_open_rounded, size: media.width * 0.075, color: Colors.blue),
          SizedBox(width: media.width * 0.025),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('إخفاء رقمي عن الكابتن', 'Hide my number from captains'),
                  style: GoogleFonts.cairo(fontSize: media.width * sixteen, fontWeight: FontWeight.w700, color: textColor)),
              Text(
                  tr('الكابتن يكلمك من التطبيق ببلاش بس، ورقمك ما يبانش له',
                      'Captains call you free in the app only; your number stays private'),
                  style: GoogleFonts.cairo(fontSize: media.width * twelve, height: 1.4, color: textColor.withValues(alpha: 0.6))),
            ]),
          ),
          SizedBox(
            height: media.width * 0.07,
            child: Switch(
              key: const ValueKey('hide-number-switch'),
              value: _on,
              onChanged: _saving ? null : _toggle,
            ),
          ),
        ]),
      ),
    );
  }
}
