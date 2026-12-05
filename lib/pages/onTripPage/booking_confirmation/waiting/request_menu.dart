import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../styles/styles.dart';

/// The request's menu while it searches («⋮» on the waiting sheet, the menu button on the map, the
/// other searching screens): «إلغاء الطلب» in red (owner 2026-12-05). Its tap closes the menu first,
/// then runs [onCancel] (the reasons sheet).
class SearchingRequestMenu extends StatelessWidget {
  const SearchingRequestMenu({super.key, required this.rtl, required this.onCancel});

  final bool rtl;
  final VoidCallback onCancel;

  static Future<void> show(BuildContext context, {required bool rtl, required VoidCallback onCancel}) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => SearchingRequestMenu(
        rtl: rtl,
        onCancel: () {
          Navigator.pop(sheetContext);
          onCancel();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
      child: SafeArea(
        top: false,
        // a Material, not a coloured box: the ListTile's ink needs one under it
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Material(
            color: page,
            borderRadius: BorderRadius.circular(26),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: textColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  const SizedBox(height: 14),
                  ListTile(
                    key: const ValueKey('request-menu-cancel'),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xffFFF0F0),
                      child: Icon(Icons.close_rounded, color: Color(0xffE44747)),
                    ),
                    title: Text(
                      rtl ? 'إلغاء الطلب' : 'Cancel request',
                      style: GoogleFonts.cairo(color: const Color(0xffD92D20), fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(
                      rtl ? 'يوقف البحث عن كابتن لهذا الطلب' : 'Stop searching for a captain',
                      style: GoogleFonts.cairo(color: textColor.withValues(alpha: 0.55), fontSize: 11),
                    ),
                    onTap: onCancel,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
