import 'package:flutter/material.dart';

import '../../functions/errand_api.dart';
import '../../functions/intercity_api.dart' show IcPlace;
import '../../functions/parcel_api.dart';
import '../../functions/tr.dart';
import '../../jibli/jibli_home_view.dart';
import '../../jibli/jibli_models.dart';
import '../../jibli/jibli_ui.dart';
import '../../widgets/glass.dart';
import 'errand/errand_mode_switch.dart';
import 'parcel_page.dart';

/// The home's «توصيل» button (design board C): one button for parcels and «جيب لي». Where both are open, a glass
/// sheet with the two choices, «مشوار بوقفات» as a small link under them; where only one is, it opens straight.
class DeliveryChooser {
  DeliveryChooser._();

  /// tests watch where it goes
  static Future<void> Function(BuildContext context, ParcelHome home, IcPlace pick, {bool errand, JibliHome? jibli}) openParcels =
      (c, home, pick, {errand = false, jibli}) => ParcelPage.open(c, home: home, pick: pick, errand: errand, jibli: jibli);
  static Future<void> Function(BuildContext context, JibliHome home, IcPlace pick) openJibli = (c, home, pick) => JibliHomeView.open(c, home: home, here: pick);

  static Future<void> open(BuildContext context, {ParcelHome? parcels, JibliHome? jibli, required IcPlace pick}) async {
    final p = parcels != null && parcels.enabled ? parcels : null;
    final j = jibli != null && jibli.enabled ? jibli : null;
    if (p == null && j == null) return;
    if (j == null) return openParcels(context, p!, pick);
    if (p == null) return openJibli(context, j, pick);
    final errand = ErrandConfig.of(p);
    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (c) => GlassSheetFrame(child: _Sheet(parcels: p, jibli: j, errand: errand != null && errand.enabled)),
    );
    if (!context.mounted || choice == null) return;
    return switch (choice) {
      'jibli' => openParcels(context, p, pick, jibli: j),
      'errand' => openParcels(context, p, pick, errand: true),
      _ => openParcels(context, p, pick),
    };
  }
}

class _Sheet extends StatelessWidget {
  const _Sheet({required this.parcels, required this.jibli, required this.errand});

  final ParcelHome parcels;
  final JibliHome jibli;
  final bool errand;

  num? get _from {
    num? low;
    for (final s in parcels.sizes) {
      final b = s['base'];
      if (b is num && (low == null || b < low)) low = b;
    }
    return low;
  }

  @override
  Widget build(BuildContext context) {
    final city = parcels.city.isNotEmpty ? parcels.city : jibli.city;
    final from = _from;
    final cash = jibli.cash;
    return Directionality(
      textDirection: appRtl ? TextDirection.rtl : TextDirection.ltr,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${ParcelHome.homeNameOf(parcels, appRtl)}${city.isEmpty ? '' : ' · $city'}', style: Jb.t(13, w: FontWeight.w800, c: Jb.sub)),
        Text(tr('شن تبي اليوم؟', 'What do you need today?'), style: Jb.t(21, w: FontWeight.w900)),
        const SizedBox(height: 14),
        _Choice(
          key: const ValueKey('delivery-parcel'),
          icon: Icons.inventory_2_rounded,
          color: const Color(0xff16A34A),
          title: tr('طرد من مكان لمكان', 'A parcel, A to B'),
          line: tr('كابتن ياخذ حاجتك ويوصلها لأي حد في المدينة.', 'A captain takes your thing to anyone in the city.'),
          tags: [if (from != null) tr('من ${Jb.money(from, parcels.currency)}', 'from ${Jb.money(from, parcels.currency)}')],
          onTap: () => Navigator.of(context).pop('parcel'),
        ),
        const SizedBox(height: 10),
        _Choice(
          key: const ValueKey('delivery-jibli'),
          icon: Icons.storefront_rounded,
          color: Jb.blue,
          title: jibli.name,
          line: tr('اختار من محلاتنا أو أي محل قريب، والكابتن يشريها ويجيبها لعندك.', 'Pick from our stores or any shop near, and the captain buys it and brings it to you.'),
          tags: [
            if (cash != null && cash.allowed && cash.max > 0) tr('كاش لين ${Jb.money(cash.max, jibli.currency)}', 'Cash up to ${Jb.money(cash.max, jibli.currency)}'),
            tr('سعر تاكسيستا', 'Taxista price'),
          ],
          onTap: () => Navigator.of(context).pop('jibli'),
        ),
        if (errand) ...[
          const SizedBox(height: 6),
          ErrandLink(onTap: () => Navigator.of(context).pop('errand')),
        ],
      ]),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({super.key, required this.icon, required this.color, required this.title, required this.line, required this.tags, required this.onTap});

  final IconData icon;
  final Color color;
  final String title;
  final String line;
  final List<String> tags;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: Jb.line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(15)),
                child: Icon(icon, color: color, size: 26),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: Jb.t(16.5, w: FontWeight.w900)),
                  Text(line, style: Jb.t(13, c: Jb.sub)),
                  if (tags.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(spacing: 6, runSpacing: 6, children: [for (final t in tags) JbChip(t, tone: JbTone.grey)]),
                  ],
                ]),
              ),
              Icon(appRtl ? Icons.chevron_left_rounded : Icons.chevron_right_rounded, color: Jb.grey),
            ]),
          ),
        ),
      );
}
