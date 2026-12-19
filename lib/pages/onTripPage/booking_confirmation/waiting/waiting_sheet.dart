import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'waiting_search.dart';

const _navy = Color(0xff102A56);
const _blue = Color(0xff0873FF);
const _green = Color(0xff16A34A);
const _muted = Color(0xff55678A);

/// The sheet of the waiting screen (board approved 2026-12-03): whose phone
/// rings, how far he is, the 4-step bar, the price and the games. «إلغاء» lives
/// behind «⋮» at the top (owner 2026-12-05), so the price takes the full width.
/// After the accept: «قبل طلبك وجاي لك» and the line that the captain's
/// details come next.
class WaitingSheet extends StatelessWidget {
  const WaitingSheet({
    super.key,
    required this.search,
    this.rtl = true,
    this.price,
    this.onMore,
    this.games,
    this.bottomInset = 0,
    this.header,
    this.stepLabels,
    this.step,
    this.firstStepMissed = false,
  });

  final WaitingSearch search;
  final bool rtl;

  /// In place of the title (the rider's favourites: the choice, «يرن عند محمد وعلي…»…).
  final Widget? header;

  /// The bar's words and where it is, when not the search's own («كابتنك المفضل · الأقرب · …»).
  final List<String>? stepLabels;
  final int? step;

  /// The first step did not take it (his favourites): its bar turns pink.
  final bool firstStepMissed;

  /// «10.00 LYD», ready to show; null hides the price card.
  final String? price;

  /// «⋮» at the top of the sheet: the request's menu («إلغاء الطلب»). Null, or accepted: no button.
  final VoidCallback? onMore;

  /// «العب وأنت تستنى» (the button, or the open game box).
  final Widget? games;

  /// The phone's bottom safe area.
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    final accepted = search.stage == WaitingStage.accepted;
    final subtitle = search.subtitle(rtl: rtl);
    final chip = search.chip(rtl: rtl);
    const gap = SizedBox(height: 14);
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(20, 10, 20, bottomInset > 14 ? bottomInset + 10 : 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [BoxShadow(color: _navy.withValues(alpha: 0.10), blurRadius: 24, offset: const Offset(0, -8))],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(color: const Color(0xffDDE3EE), borderRadius: BorderRadius.circular(3)),
            ),
          ),
          gap,
          // the title (or the favourites' header), «⋮» at its end
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: header ?? AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                // the sheet takes the new title's height at once (the map's padding follows it, one camera move)
                layoutBuilder: (current, previous) => Stack(
                  alignment: AlignmentDirectional.topStart,
                  children: [
                    for (final child in previous) Positioned(top: 0, left: 0, right: 0, child: child),
                    if (current != null) current,
                  ],
                ),
                child: Row(
                  key: ValueKey('${search.stage.name}:${search.turn}'),
                  children: [
                    if (accepted) ...[
                      Container(
                        width: 44,
                        height: 44,
                        decoration: const BoxDecoration(color: Color(0xffDCFCE7), shape: BoxShape.circle),
                        child: const Icon(Icons.check_rounded, color: _green, size: 26),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            search.title(rtl: rtl),
                            style: GoogleFonts.cairo(color: _navy, fontSize: 23, fontWeight: FontWeight.w900, height: 1.35),
                          ),
                          if (subtitle.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.cairo(color: _muted, fontSize: 14, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (!accepted && onMore != null) ...[
              const SizedBox(width: 8),
              _MoreButton(rtl: rtl, onTap: onMore!),
            ],
          ]),
          if (chip != null && header == null) ...[
            gap,
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                decoration: BoxDecoration(color: const Color(0xffEEF4FF), borderRadius: BorderRadius.circular(10)),
                child: Text(chip, style: GoogleFonts.cairo(color: _blue, fontSize: 13, fontWeight: FontWeight.w800)),
              ),
            ),
          ],
          gap,
          WaitingSteps(step: step ?? search.step, rtl: rtl, labels: stepLabels, firstMissed: firstStepMissed),
          if (!accepted && price != null) ...[
            gap,
            _PriceCard(price: price!, rtl: rtl),
          ],
          if (accepted) ...[
            gap,
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(color: const Color(0xffF3F7FE), borderRadius: BorderRadius.circular(16)),
              child: Text(
                rtl ? 'بعد لحظة تطلعلك بيانات الكابتن والسيارة ورقم اللوحة' : 'The captain, the car and the plate show in a moment',
                style: GoogleFonts.cairo(color: _muted, fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
          ],
          if (games != null) ...[gap, games!],
        ],
      ),
    );
  }
}

/// «أقرب كابتن · اللي بعده · كل الكباتن · قبول»: the bars up to [step] are
/// blue; [step] 4 (accepted) lights them all.
class WaitingSteps extends StatelessWidget {
  const WaitingSteps({super.key, required this.step, this.rtl = true, this.labels, this.firstMissed = false});

  final int step;
  final bool rtl;

  /// Four words in place of the usual ones.
  final List<String>? labels;

  /// The first step's bar in pink: it did not take it.
  final bool firstMissed;

  static const labelsAr = ['أقرب كابتن', 'اللي بعده', 'كل الكباتن', 'قبول'];
  static const labelsEn = ['Nearest', 'Next one', 'Everyone', 'Accepted'];

  @override
  Widget build(BuildContext context) {
    final words = labels != null && labels!.length == 4 ? labels! : (rtl ? labelsAr : labelsEn);
    return Row(children: [
      for (var i = 0; i < 4; i++) ...[
        if (i > 0) const SizedBox(width: 6),
        Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 600),
              height: 5,
              decoration: BoxDecoration(
                color: i == 0 && firstMissed
                    ? const Color(0xffF9A8B4)
                    : i <= step
                        ? _blue
                        : const Color(0xffE3E9F2),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              words[i],
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: GoogleFonts.cairo(
                fontSize: 12,
                fontWeight: i == step ? FontWeight.w800 : FontWeight.w600,
                color: i == step
                    ? _navy
                    : i < step
                        ? const Color(0xff3B4C6B)
                        : const Color(0xff8796B0),
              ),
            ),
          ]),
        ),
      ],
    ]);
  }
}

class _PriceCard extends StatelessWidget {
  const _PriceCard({required this.price, required this.rtl});

  final String price;
  final bool rtl;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xffF3F7FE),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xffDCE7FB)),
        ),
        child: Row(children: [
          Text(rtl ? 'سعر المشوار' : 'Trip fare',
              style: GoogleFonts.cairo(color: _muted, fontSize: 14, fontWeight: FontWeight.w600)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              price,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: GoogleFonts.cairo(color: _navy, fontSize: 18, fontWeight: FontWeight.w900),
            ),
          ),
        ]),
      );
}

/// «⋮»: the request's menu (owner 2026-12-05: «إلغاء» moved here from the price row).
class _MoreButton extends StatelessWidget {
  const _MoreButton({required this.rtl, required this.onTap});

  final bool rtl;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: rtl ? 'خيارات الطلب' : 'Request options',
        child: Material(
          color: const Color(0xffF3F7FE),
          shape: const CircleBorder(side: BorderSide(color: Color(0xffDCE7FB))),
          child: InkWell(
            key: const ValueKey('waiting-more'),
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: const SizedBox.square(
              dimension: 40,
              child: Center(child: Icon(Icons.more_vert_rounded, color: _navy, size: 22)),
            ),
          ),
        ),
      );
}
