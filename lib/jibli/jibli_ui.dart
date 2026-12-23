import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../functions/money_label.dart';
import '../functions/tr.dart';
import '../pages/intercity/intercity_style.dart';
import '../widgets/loading.dart';

/// The look of «جيب لي» (the approved simulator, design/jibli/simulator.html): light page, white cards, Taxista
/// blue; small widgets shared by its pages.
class Jb {
  Jb._();

  static const page = Color(0xffF2F5FA);
  static const blue = IcStyle.blue;
  static const blueBg = Color(0xffEEF4FF);
  static const navy = Color(0xff0D1A3D);
  static const navy2 = IcStyle.navy;
  static const ink = Color(0xff0F1B33);
  static const sub = Color(0xff5B6884);
  static const line = Color(0xffE3E8F2);
  static const green = Color(0xff0F7A4A);
  static const greenBg = Color(0xffE2F5EA);
  static const amber = Color(0xff8A5A00);
  static const amberBg = Color(0xffFFF2D6);
  static const red = Color(0xffB42318);
  static const redBg = Color(0xffFDE8E6);
  static const grey = Color(0xff98A2B3);
  static const call = Color(0xff1FA855);
  static const box = Color(0xffEAF2FF);

  static const heroGradient = LinearGradient(begin: AlignmentDirectional.topStart, end: AlignmentDirectional.bottomEnd, colors: [Color(0xff102A56), Color(0xff1965BF)]);
  static const cardShadow = [BoxShadow(color: Color(0x120D1A3D), blurRadius: 12, offset: Offset(0, 3))];

  /// the app's Cairo; the phone's emoji font for 🛍 📦 ✍️ in the same line
  static TextStyle t(double size, {FontWeight w = FontWeight.w700, Color c = ink, double h = 1.45}) =>
      IcStyle.t(size, w: w, c: c, h: h).copyWith(fontFamilyFallback: emojiFonts);

  static const emojiFonts = ['Apple Color Emoji', 'Noto Color Emoji'];

  /// «70 د.ل» (no «.00»)
  static String money(num v, [String currency = 'LYD']) => moneyText(v, currency, arabic: appRtl);

  /// «93.00»: the amounts of a bill keep their two decimals
  static String two(num v) => v.toStringAsFixed(2);

  /// the emoji of a store kind (icons cannot be added by a patch; an emoji is text)
  static String kindEmoji(String kind) {
    final k = kind.trim();
    if (k.contains('صيدل') || k.toLowerCase().contains('pharm')) return '💊';
    if (k.contains('إطار') || k.contains('اطار')) return '🛞';
    if (k.contains('غيار') || k.contains('زيت') || k.contains('زيوت')) return '🔧';
    if (k.contains('غذائ') || k.contains('ماركت') || k.contains('سوق')) return '🛒';
    return '🛍';
  }

  static Color kindColor(String kind) {
    final e = kindEmoji(kind);
    return switch (e) { '💊' => const Color(0xffE2F5EA), '🔧' || '🛞' => const Color(0xffE7ECF5), '🛒' => const Color(0xffE6F0FF), _ => blueBg };
  }

  /// one line of the reason the server gave, else ours
  static String said(String? message, String fallback) => (message ?? '').trim().isEmpty ? fallback : message!.trim();
}

/// white card of the simulator
class JbCard extends StatelessWidget {
  const JbCard({super.key, required this.child, this.padding = const EdgeInsets.all(13), this.color = Colors.white, this.border, this.radius = 18, this.flat = false, this.onTap});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color color;
  final BoxBorder? border;
  final double radius;
  final bool flat;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(radius), border: border, boxShadow: flat ? null : Jb.cardShadow),
      child: child,
    );
    if (onTap == null) return box;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(radius), child: box),
    );
  }
}

enum JbTone { green, blue, amber, red, grey }

class JbChip extends StatelessWidget {
  const JbChip(this.text, {super.key, this.tone = JbTone.blue, this.icon, this.big = false});

  final String text;
  final JbTone tone;
  final IconData? icon;
  final bool big;

  static (Color, Color) colors(JbTone t) => switch (t) {
        JbTone.green => (Jb.greenBg, Jb.green),
        JbTone.blue => (Jb.blueBg, Jb.blue),
        JbTone.amber => (Jb.amberBg, Jb.amber),
        JbTone.red => (Jb.redBg, Jb.red),
        JbTone.grey => (const Color(0xffEEF1F6), Jb.sub),
      };

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = colors(tone);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: big ? 12 : 9, vertical: big ? 4 : 1.5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: big ? 15 : 12.5, color: fg), const SizedBox(width: 3)],
        Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: Jb.t(big ? 14 : 11.5, w: FontWeight.w900, c: fg, h: 1.5))),
      ]),
    );
  }
}

/// the three bars «للمحل / في المحل / لعندك»
class JbSteps extends StatelessWidget {
  const JbSteps({super.key, required this.steps});

  final List<(String label, String state)> steps;

  @override
  Widget build(BuildContext context) => Row(children: [
        for (var i = 0; i < steps.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: Column(children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                height: 5,
                decoration: BoxDecoration(
                    color: switch (steps[i].$2) { 'done' => Jb.navy, 'now' => Jb.blue, _ => Jb.line }, borderRadius: BorderRadius.circular(3)),
              ),
              const SizedBox(height: 4),
              Text(steps[i].$1, style: Jb.t(11.5, w: FontWeight.w900, c: switch (steps[i].$2) { 'done' => Jb.ink, 'now' => Jb.blue, _ => Jb.grey })),
            ]),
          ),
        ],
      ]);
}

/// «البضاعة تقريبًا ........ 70.00»
class JbKv extends StatelessWidget {
  const JbKv(this.label, this.value, {super.key, this.total = false, this.valueColor, this.hint, this.size = 14, this.valueKey});

  final String label;
  final String value;
  final bool total;
  final Color? valueColor;
  final String? hint;
  final double size;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: EdgeInsets.only(top: total ? 9 : 4, bottom: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Expanded(
          child: Text.rich(
            TextSpan(text: label, children: [
              if (hint != null) TextSpan(text: ' $hint', style: Jb.t(11.5, w: FontWeight.w700, c: Jb.sub)),
            ]),
            style: Jb.t(total ? 15.5 : size, w: total ? FontWeight.w900 : FontWeight.w700),
          ),
        ),
        const SizedBox(width: 8),
        Text(value, key: valueKey, textDirection: TextDirection.rtl, style: Jb.t(total ? 19 : size, w: FontWeight.w900, c: valueColor ?? (total ? Jb.blue : Jb.ink))),
      ]),
    );
    if (!total) return row;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      const SizedBox(height: 4),
      CustomPaint(size: const Size(double.infinity, 1), painter: _Dashes()),
      row,
    ]);
  }
}

class _Dashes extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xffC9D3E3)
      ..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 7) {
      canvas.drawLine(Offset(x, 0), Offset(x + 4, 0), p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

enum JbNoteKind { warn, info, ok, error }

/// the coloured notes: «بالمحفظة بس…», «لو ما قبلش حد…», «ماركت النصر أكّد…»
class JbNote extends StatelessWidget {
  const JbNote(this.text, {super.key, this.kind = JbNoteKind.info, this.icon});

  final String text;
  final JbNoteKind kind;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, border) = switch (kind) {
      JbNoteKind.warn => (const Color(0xffFFF8E6), const Color(0xff9A6700), const Color(0xffFDE3A7)),
      JbNoteKind.info => (Jb.blueBg, Jb.navy2, Colors.transparent),
      JbNoteKind.ok => (Jb.greenBg, Jb.green, Colors.transparent),
      JbNoteKind.error => (Jb.redBg, Jb.red, Colors.transparent),
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14), border: Border.all(color: border)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (icon != null) ...[Padding(padding: const EdgeInsets.only(top: 2), child: Icon(icon, size: 18, color: fg)), const SizedBox(width: 6)],
        Expanded(child: Text(text, style: Jb.t(kind == JbNoteKind.ok ? 13 : 12.5, w: kind == JbNoteKind.ok ? FontWeight.w900 : FontWeight.w700, c: fg, h: 1.6))),
      ]),
    );
  }
}

/// a photo from the server (or this phone), or the emoji when there is none. Tests give their own [provider].
class JbPhoto extends StatelessWidget {
  const JbPhoto({super.key, required this.url, this.size, this.width, this.height, this.emoji = '🛍', this.background = Jb.blueBg, this.radius = 13, this.local});

  final String url;
  final double? size;
  final double? width;
  final double? height;
  final String emoji;
  final Color background;
  final double radius;
  final String? local;

  static ImageProvider? Function(String url) provider = (u) => u.startsWith('http') ? CachedNetworkImageProvider(u) : null;

  @override
  Widget build(BuildContext context) {
    final w = width ?? size, h = height ?? size;
    final ImageProvider? img = local != null && local!.isNotEmpty ? FileImage(File(local!)) : (url.isEmpty ? null : provider(url));
    final fallback = Container(
      width: w,
      height: h,
      color: background,
      alignment: Alignment.center,
      child: Text(emoji, style: TextStyle(fontSize: ((h ?? 60) * .48).clamp(14, 44))),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: img == null
          ? fallback
          : Container(
              width: w,
              height: h,
              color: background,
              child: Image(image: img, width: w, height: h, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, __, ___) => fallback),
            ),
    );
  }
}

/// the 4 digits of a code, big
class JbCode extends StatelessWidget {
  const JbCode(this.code, {super.key, this.dark = false});

  final String code;
  final bool dark;

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.ltr,
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (final d in code.split('')) ...[
            Container(
              width: 54,
              height: 62,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: dark ? Colors.white.withValues(alpha: .12) : Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: dark ? Colors.white.withValues(alpha: .25) : Jb.blue, width: 2),
              ),
              child: Text(d, style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: dark ? Colors.white : Jb.ink)),
            ),
          ],
        ]),
      );
}

/// the white bar on top: a round back button, the title and a line under it
class JbTopBar extends StatelessWidget {
  const JbTopBar({super.key, required this.title, this.subtitle, this.onBack, this.trailing});

  final String title;
  final String? subtitle;
  final VoidCallback? onBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    return Container(
      padding: EdgeInsets.fromLTRB(14, top + 8, 14, 10),
      decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: Jb.line))),
      child: Row(children: [
        Material(
          color: const Color(0xffF1F4F9),
          shape: const CircleBorder(),
          child: InkWell(
            key: const ValueKey('jb-back'),
            customBorder: const CircleBorder(),
            onTap: onBack ?? () => Navigator.of(context).maybePop(),
            child: Semantics(
              button: true,
              label: tr('رجوع', 'Back'),
              child: const SizedBox(width: 38, height: 38, child: Icon(Icons.arrow_back_rounded, color: Jb.ink, size: 22)),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Jb.t(18, w: FontWeight.w900, h: 1.3)),
            if (subtitle != null && subtitle!.isNotEmpty)
              Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: Jb.t(12, w: FontWeight.w700, c: Jb.sub, h: 1.35)),
          ]),
        ),
        if (trailing != null) trailing!,
      ]),
    );
  }
}

/// the page frame: the bar, the content, and a button that stays at the bottom
class JbPage extends StatelessWidget {
  const JbPage({super.key, required this.title, this.subtitle, required this.body, this.bottom, this.onBack, this.trailing});

  final String title;
  final String? subtitle;
  final Widget body;
  final Widget? bottom;
  final VoidCallback? onBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: appRtl ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(
          backgroundColor: Jb.page,
          body: Column(children: [
            JbTopBar(title: title, subtitle: subtitle, onBack: onBack, trailing: trailing),
            Expanded(child: body),
            if (bottom != null)
              Container(
                padding: EdgeInsets.fromLTRB(14, 10, 14, 12 + MediaQuery.of(context).padding.bottom),
                decoration: const BoxDecoration(color: Jb.page),
                child: bottom,
              ),
          ]),
        ),
      );
}

/// a wide button: filled blue, outlined, or plain
class JbButton extends StatelessWidget {
  const JbButton({super.key, required this.text, required this.onTap, this.icon, this.style = JbButtonStyle.filled, this.busy = false, this.height = 52, this.trailing});

  final String text;
  final VoidCallback? onTap;
  final IconData? icon;
  final JbButtonStyle style;
  final bool busy;
  final double height;

  /// «تقريبًا 70 د.ل» at the other end of the basket button
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, border) = switch (style) {
      JbButtonStyle.filled => (Jb.blue, Colors.white, Jb.blue),
      JbButtonStyle.outline => (Colors.white, Jb.blue, Jb.blue),
      JbButtonStyle.plain => (Colors.white, Jb.ink, Jb.line),
      JbButtonStyle.call => (Jb.call, Colors.white, Jb.call),
    };
    final off = onTap == null && !busy;
    return Opacity(
      opacity: off ? .45 : 1,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: busy ? null : onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            height: height,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: border, width: 1.5)),
            child: BusyLine(
              busy: busy,
              color: fg,
              reach: 0,
              child: Row(mainAxisAlignment: trailing == null ? MainAxisAlignment.center : MainAxisAlignment.start, children: [
                if (icon != null) ...[Icon(icon, color: fg, size: 21), const SizedBox(width: 8)],
                Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: Jb.t(height < 46 ? 14 : 16, w: FontWeight.w900, c: fg))),
                if (trailing != null) ...[const Spacer(), Text(trailing!, style: Jb.t(15, w: FontWeight.w900, c: fg))],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

enum JbButtonStyle { filled, outline, plain, call }

/// «حجزنا 93 د.ل»: the hold card (goods + 20% + delivery + the captain's fee)
class JbHoldBox extends StatelessWidget {
  const JbHoldBox({
    super.key,
    required this.goods,
    required this.reserve,
    required this.reservePct,
    required this.delivery,
    required this.km,
    required this.fee,
    required this.hold,
    required this.currency,
    this.extra,
    this.extraLabel = '',
  });

  final num goods;
  final num reserve;
  final num reservePct;
  final num delivery;
  final num? km;
  final num fee;
  final num hold;
  final String currency;

  /// a second line of the fee («زيادة: الكابتن يشري بروحه»), where the server split it; [fee] is then the rest
  final num? extra;
  final String extraLabel;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(color: Jb.box, borderRadius: BorderRadius.circular(16)),
        child: Column(children: [
          JbKv(tr('البضاعة تقريبًا', 'Goods, roughly'), Jb.two(goods)),
          JbKv(tr('احتياط ${IcStyle.money(reservePct)}%', 'Reserve ${IcStyle.money(reservePct)}%'), Jb.two(reserve),
              hint: tr('(يرجعلك لو ما تصرفش)', '(back to you if unspent)')),
          JbKv(km == null ? tr('توصيل', 'Delivery') : tr('توصيل · ${IcStyle.money(km!)} كم', 'Delivery · ${IcStyle.money(km!)} km'), Jb.two(delivery)),
          JbKv(tr('خدمة الكابتن', 'Captain\'s fee'), Jb.two(fee)),
          if (extra != null) JbKv(extraLabel, Jb.two(extra!), valueKey: const ValueKey('jb-shop-extra')),
          JbKv(tr('نحجزوها من محفظتك', 'Held from your wallet'), Jb.money(hold, currency), total: true, valueKey: const ValueKey('jb-hold')),
        ]),
      );
}

/// the hero card in Taxista navy (codes, big amounts)
class JbHero extends StatelessWidget {
  const JbHero({super.key, required this.child, this.padding = const EdgeInsets.all(14)});

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(gradient: Jb.heroGradient, borderRadius: BorderRadius.circular(18)),
        child: child,
      );
}

/// a section title
class JbTitle extends StatelessWidget {
  const JbTitle(this.text, {super.key, this.size = 15});

  final String text;
  final double size;

  @override
  Widget build(BuildContext context) => Text(text, style: Jb.t(size, w: FontWeight.w900));
}
