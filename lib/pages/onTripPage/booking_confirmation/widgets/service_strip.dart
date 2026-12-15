import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../../functions/functions.dart' show etaDetails;
import '../../../../functions/money_label.dart';

/// The services after the two main ones, small, in one row that scrolls (owner 2026-12-15): the page keeps room
/// and every service is still one tap away. A tap makes it the chosen service (shown as a card above).
class ServiceStrip extends StatelessWidget {
  const ServiceStrip({super.key, required this.indexes, required this.onPick});

  final List<int> indexes;
  final void Function(int index) onPick;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final arabic = Directionality.of(context) == TextDirection.rtl;
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 6),
      child: SizedBox(
        height: 58,
        child: ListView.separated(
          key: const ValueKey('service-strip'),
          scrollDirection: Axis.horizontal,
          itemCount: indexes.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (context, k) {
            final i = indexes[k];
            final s = etaDetails[i] as Map;
            final icon = s['icon']?.toString().trim() ?? '';
            final total = double.tryParse((s['has_discount'] == true ? s['discounted_totel'] : s['total'])?.toString() ?? '');
            return InkWell(
              key: ValueKey('service-strip-$i'),
              borderRadius: BorderRadius.circular(16),
              onTap: () => onPick(i),
              child: Container(
                padding: const EdgeInsetsDirectional.fromSTEB(8, 6, 12, 6),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: colors.outlineVariant.withValues(alpha: .7)),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(
                    width: 40,
                    height: 34,
                    child: icon.startsWith('http')
                        ? CachedNetworkImage(
                            imageUrl: icon, fit: BoxFit.contain, errorWidget: (_, __, ___) => Icon(Icons.local_taxi_rounded, color: colors.primary))
                        : Icon(Icons.local_taxi_rounded, color: colors.primary),
                  ),
                  const SizedBox(width: 6),
                  Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s['name']?.toString() ?? '', maxLines: 1, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, height: 1.2)),
                    if (total != null && total > 0)
                      Text(moneyText(total, s['currency'], arabic: arabic),
                          maxLines: 1, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: colors.onSurfaceVariant, height: 1.2)),
                  ]),
                ]),
              ),
            );
          },
        ),
      ),
    );
  }
}
