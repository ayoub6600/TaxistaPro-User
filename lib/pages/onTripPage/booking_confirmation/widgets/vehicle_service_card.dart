import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../../negotiation/auto_accept_my_price.dart';

import '../../../../growth/daily_gift/gift_box.dart';
import '../../../../growth/daily_gift/service_gift.dart';
import '../models/ride_pricing_mode.dart';
import '../../../../functions/money_label.dart';
import '../../../../women/women_ride.dart';
import '../../../../widgets/surcharge_chip.dart';

class VehicleServiceCard extends StatelessWidget {
  const VehicleServiceCard({
    super.key,
    required this.service,
    required this.selected,
    required this.arrivalText,
    required this.offerFareLabel,
    this.fairFare,
    this.chosenFare,
    this.minimumFare,
    this.maximumFare,
    this.onFareStep,
    this.isArabic = true,
    this.gift,
    this.priorBalanceLine,
    this.autoAccept = false,
  });

  /// «+ 4 د.ل رصيد سابق عليك» under the price: the old balance the captain collects with a cash ride
  final String? priorBalanceLine;

  /// «قبول تلقائي لو كابتن قبل سعري» inside the chosen «مفاوضة» card (owner 2026-12-15)
  final bool autoAccept;

  /// today's gift on this service, when there is one
  final ServiceGiftQuote? gift;

  final Map service;
  final bool selected;
  final String arrivalText;
  final String offerFareLabel;
  final double? fairFare;
  final double? chosenFare;
  final double? minimumFare;
  final double? maximumFare;
  final void Function(int direction)? onFareStep;
  final bool isArabic;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // «تاكسيستا نسائي»: the women services wear pink (owner 2026-11-28), everything else stays Taxista blue
    final women = WomenRide.isWomen(service);
    final soon = WomenRide.isSoon(service); // «قريبًا»: shown, not booked yet
    final accent = women ? WomenRide.pink : colors.primary;
    final mode = RidePricingMode.fromService(service);
    final isDelivery = service['transport_type'] == 'delivery';
    final hasDiscount = service['has_discount'] == true;
    final imageUrl = service['icon']?.toString().trim() ?? '';
    final shortDescription = service['short_description']?.toString().trim() ?? ''; // written in the admin panel
    final giftOnFare = gift != null && service['automatic_gift_discount'] is! num && mode == RidePricingMode.fixedFare;
    final giftAfterAgreement = gift != null && mode != RidePricingMode.fixedFare;
    final baseFare = double.tryParse((hasDiscount ? service['discounted_totel'] : service['total'])?.toString() ?? '') ?? 0;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      constraints: const BoxConstraints(minHeight: 84), // design v3: lower cards, more services on screen
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: selected
            ? LinearGradient(
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
                colors: [colors.surface, accent.withValues(alpha: 0.075)],
              )
            : null,
        color: selected ? null : colors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: selected
              ? accent.withValues(alpha: 0.82)
              : colors.outlineVariant.withValues(alpha: 0.72),
          width: selected ? 1.6 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: selected
                ? accent.withValues(alpha: 0.12)
                : Colors.black.withValues(alpha: 0.035),
            blurRadius: selected ? 20 : 12,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (giftAfterAgreement) _GiftAfterAgreement(words: gift!.words),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10), child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          _VehicleImage(
            imageUrl: imageUrl,
            selected: selected,
            accent: accent,
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        service['name']?.toString() ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.15,
                        ),
                      ),
                    ),
                    if (women) ...[
                      const SizedBox(width: 7),
                      Container(
                        key: const ValueKey('women-service-pill'),
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                        decoration: BoxDecoration(color: WomenRide.pinkSoft, borderRadius: BorderRadius.circular(99)),
                        child: const Text('سائقة', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: WomenRide.pink)),
                      ),
                    ],
                    if (service['is_default'] == true) ...[
                      const SizedBox(width: 7),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3.5),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              accent.withValues(alpha: 0.16),
                              colors.secondary.withValues(alpha: 0.16),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.star_rounded, color: accent, size: 11),
                            const SizedBox(width: 2),
                            Text(isArabic ? 'الأكثر طلبًا' : 'Most popular',
                                style: TextStyle(
                                  color: accent,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                )),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(
                      isDelivery ? CupertinoIcons.bag : Icons.person_outline,
                      size: 15,
                      color: colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        (isDelivery ? service['size'] : service['capacity'])
                                ?.toString() ??
                            '--',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    if (arrivalText.isNotEmpty && !soon) ...[
                      const SizedBox(width: 10),
                      Icon(
                        Icons.schedule_rounded,
                        size: 14,
                        color: colors.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          arrivalText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (shortDescription.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    shortDescription,
                    maxLines: women ? 3 : 2, // the man's note under «تاكسيستا نسائي» is a full sentence
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: accent, height: 1.3),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (soon)
            _SoonPill(label: service['soon_title']?.toString() ?? 'قريبًا', notified: service['soon_notify'] == true)
          else if (mode == RidePricingMode.riderOffer)
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${_formatFare(chosenFare ?? (double.tryParse(service['total']?.toString() ?? '') ?? 0))} ${moneyShort(service['currency'], arabic: Directionality.of(context) == TextDirection.rtl)}',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                _PricingBadge(label: offerFareLabel),
                if (service['signup_bonus_available'] == true &&
                    service['signup_bonus_amount'] is num &&
                    (service['signup_bonus_amount'] as num) > 0) ...[
                  const SizedBox(height: 4),
                  Text(
                    isArabic
                        ? 'هدية أول رحلة حتى ${service['signup_bonus_amount']} دينار'
                        : 'First ride gift up to ${service['signup_bonus_amount']} LYD',
                    maxLines: 1,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            )
          else
            Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
            _Fare(
              currency: moneyShort(service['currency'], arabic: Directionality.of(context) == TextDirection.rtl),
              total: service['automatic_gift_discount'] is num
                  ? (service['automatic_gift_fare_before']?.toString() ??
                      (service['has_discount'] == true
                          ? service['discounted_totel']?.toString() ?? '--'
                          : chosenFare != null
                              ? _formatFare(chosenFare!)
                              : service['total']?.toString() ?? '--'))
                  : chosenFare != null
                      ? _formatFare(chosenFare!)
                      : service['total']?.toString() ?? '--',
              discountedTotal: giftOnFare
                  ? _formatFare(gift!.off(baseFare))
                  : service['automatic_gift_discount'] is num
                      ? service['signup_bonus_payable']?.toString()
                      : hasDiscount
                          ? service['discounted_totel']?.toString()
                          : null,
              giftDiscount: giftOnFare ? _formatFare(gift!.amount) : service['automatic_gift_discount']?.toString(),
              giftLabel: giftOnFare ? (isArabic ? '🎁 هدية اليوم' : 'Today\'s gift') : (isArabic ? 'هدية أول رحلة' : 'First ride gift'),
            ),
            ]),
        ]),
        // its own full-width line: inside the price column it widened the column and cut the service name
        if (priorBalanceLine != null) ...[
          const SizedBox(height: 6),
          Align(alignment: AlignmentDirectional.centerEnd, child: _PriorBalanceLine(priorBalanceLine!)),
        ],
        // «الزيادات (الليل والطقس)»: already inside the price above; tap it for the reason (nothing from an old server)
        if (!soon && SurchargeInfo.from(service['surcharge']) != null) ...[
          const SizedBox(height: 6),
          Align(alignment: AlignmentDirectional.centerEnd, child: SurchargeChip(raw: service['surcharge'])),
        ],
        if (autoAccept) ...[
          const SizedBox(height: 8),
          const AutoAcceptMyPriceRow(),
        ],
        if (selected &&
            onFareStep != null &&
            fairFare != null &&
            chosenFare != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: colors.surface.withValues(alpha: 0.88),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                  color: colors.outlineVariant.withValues(alpha: 0.55)),
            ),
            child: Row(children: [
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                    Text(isArabic ? 'السعر العادل' : 'Fair fare',
                        style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: colors.onSurfaceVariant)),
                    const SizedBox(height: 1),
                    Text(
                        '${_formatFare(fairFare!)} ${moneyShort(service['currency'], arabic: Directionality.of(context) == TextDirection.rtl)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: colors.onSurface)),
                  ])),
              _stepButton(Icons.remove_rounded,
                  chosenFare! > (minimumFare ?? 0) + 0.001, -1, accent, colors),
              Container(
                  width: 74,
                  alignment: Alignment.center,
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(isArabic ? 'عرضك' : 'Your offer',
                        style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w600,
                            color: colors.onSurfaceVariant)),
                    Text(_formatFare(chosenFare!),
                        style: TextStyle(
                            height: 1.12,
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                            color: accent)),
                  ])),
              _stepButton(
                  Icons.add_rounded,
                  maximumFare == null || chosenFare! < maximumFare! - 0.001,
                  1,
                  accent,
                  colors),
            ]),
          ),
          if (mode == RidePricingMode.riderOffer &&
              service['signup_bonus_available'] == true &&
              service['signup_bonus_amount'] is num &&
              (service['signup_bonus_amount'] as num) > 0) ...[
            const SizedBox(height: 7),
            Text(
              isArabic
                  ? 'المتبقي نقدًا بعد الهدية: ${_formatFare((chosenFare! - (service['signup_bonus_amount'] as num).toDouble()).clamp(0, double.infinity))} دينار'
                  : 'Cash after gift: ${_formatFare((chosenFare! - (service['signup_bonus_amount'] as num).toDouble()).clamp(0, double.infinity))} LYD',
              style: TextStyle(
                color: accent,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          if (mode == RidePricingMode.fixedFare &&
              (chosenFare! - fairFare!).abs() <= 0.01) ...[
            const SizedBox(height: 6),
            Text(
              isArabic
                  ? 'عدّل السعر لإرسال عرض للسائق'
                  : 'Change the fare to send a driver offer',
              style: TextStyle(
                color: colors.onSurfaceVariant,
                fontSize: 10.5,
              ),
            ),
          ],
        ],
        ])),
      ]),
    );
  }

  String _formatFare(double fare) => fare == fare.roundToDouble()
      ? fare.toStringAsFixed(0)
      : fare.toStringAsFixed(2);

  Widget _stepButton(IconData icon, bool enabled, int direction, Color color,
          ColorScheme colors) =>
      Material(
        color: enabled
            ? color.withValues(alpha: 0.11)
            : colors.surfaceContainerHighest.withValues(alpha: 0.55),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: enabled ? () => onFareStep?.call(direction) : null,
          child: SizedBox.square(
            dimension: 36,
            child: Icon(icon,
                size: 19,
                color: enabled
                    ? color
                    : colors.onSurfaceVariant.withValues(alpha: 0.4)),
          ),
        ),
      );
}

/// The gift, part of the negotiation card's own frame.
class _GiftAfterAgreement extends StatelessWidget {
  const _GiftAfterAgreement({required this.words});

  final String words;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: giftPale,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      child: Row(children: [
        const GiftBox(size: 26),
        const SizedBox(width: 8),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text.rich(TextSpan(style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: giftInk), children: [
              const TextSpan(text: 'هديتك '),
              TextSpan(text: words, style: const TextStyle(color: giftBlue, fontWeight: FontWeight.w900)),
              const TextSpan(text: ' · تنخصم بعد الاتفاق مع السائق'),
            ])),
          ),
        ),
      ]),
    );
  }
}

/// a PNG sits straight on the card; the server's links end in «.png/content»
bool hasTransparentVehicleImage(String url) => RegExp(r'\.png(/|\?|$)', caseSensitive: false).hasMatch(url);

class _VehicleImage extends StatelessWidget {
  const _VehicleImage({
    required this.imageUrl,
    required this.selected,
    required this.accent,
  });

  final String imageUrl;
  final bool selected;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final fallback = Icon(Icons.local_taxi_rounded, color: accent, size: 30);
    if (hasTransparentVehicleImage(imageUrl)) {
      return CachedNetworkImage(imageUrl: imageUrl, width: 66, height: 56, fit: BoxFit.contain, errorWidget: (_, __, ___) => fallback);
    }

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: 54,
          height: 50,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected
                ? Theme.of(context).colorScheme.surface
                : accent.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(16),
          ),
          child: imageUrl.isEmpty
              ? fallback
              : CachedNetworkImage(
                  imageUrl: imageUrl,
                  width: 44,
                  height: 38,
                  fit: BoxFit.contain,
                  fadeInDuration: const Duration(milliseconds: 160),
                  placeholder: (_, __) => const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  errorWidget: (_, __, ___) => fallback,
                ),
        ),
        if (selected)
          PositionedDirectional(
            end: -4,
            bottom: -4,
            child: Container(
              width: 21,
              height: 21,
              decoration: BoxDecoration(
                color: accent,
                shape: BoxShape.circle,
                border: Border.all(
                  color: Theme.of(context).colorScheme.surface,
                  width: 2,
                ),
              ),
              child: const Icon(
                Icons.check_rounded,
                color: Colors.white,
                size: 14,
              ),
            ),
          ),
      ],
    );
  }
}

class _Fare extends StatelessWidget {
  const _Fare({
    required this.currency,
    required this.total,
    this.discountedTotal,
    this.giftDiscount,
    this.giftLabel,
  });

  final String currency;
  final String total;
  final String? discountedTotal;
  final String? giftDiscount;
  final String? giftLabel;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (discountedTotal != null)
          Text(
            '$total $currency'.trim(),
            style: TextStyle(
              fontSize: 12,
              color: color.withValues(alpha: 0.55),
              decoration: TextDecoration.lineThrough,
            ),
          ),
        Text(
          '${discountedTotal ?? total} $currency'.trim(),
          maxLines: 1,
          style: TextStyle(
            color: color,
            fontSize: 15,
            fontWeight: FontWeight.w800,
          ),
        ),
        if (giftDiscount != null) ...[
          const SizedBox(height: 2),
          Text(
            '${giftLabel ?? ''} −$giftDiscount $currency'.trim(),
            maxLines: 1,
            style: TextStyle(
              color: Theme.of(context).colorScheme.primary,
              fontSize: 9,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ],
    );
  }
}

class _PricingBadge extends StatelessWidget {
  const _PricingBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Container(
      constraints: const BoxConstraints(maxWidth: 92),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(
        color: primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        maxLines: 2,
        textAlign: TextAlign.center,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: primary,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// «قريبًا» where the price would be, and «بنبلّغك» once he pressed «بلّغني»
class _SoonPill extends StatelessWidget {
  const _SoonPill({required this.label, required this.notified});

  final String label;
  final bool notified;

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
      Container(
        key: const ValueKey('women-soon-pill'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: WomenRide.pinkSoft, borderRadius: BorderRadius.circular(99)),
        child: Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: WomenRide.pink)),
      ),
      const SizedBox(height: 4),
      Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(notified ? Icons.notifications_active_rounded : Icons.notifications_none_rounded, size: 13, color: WomenRide.pink),
        const SizedBox(width: 3),
        Text(notified ? 'بنبلّغك' : 'بلّغني',
            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: WomenRide.pink)),
      ]),
    ]);
  }
}

/// the small amber line under the price; never wraps the card
class _PriorBalanceLine extends StatelessWidget {
  const _PriorBalanceLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        key: const ValueKey('service-prior-balance'),
        maxLines: 1,
        style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xffB7791F)),
      );
}
