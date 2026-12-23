import 'dart:async';

import 'package:flutter/material.dart';

import '../functions/tr.dart';
import '../widgets/loading.dart';
import 'jibli_models.dart';
import 'jibli_ui.dart';

/// The small pieces of «المحل والكابتن مع بعض» (design/jibli/store_flow/sim, contract §13) on the rider's screens:
/// the glass card, a countdown that ticks alone, «لو صنف مش موجود؟» on the checkout, «المحل يجهّز / الكابتن يشري»
/// on a store, the store's and the captain's tiles on the order, and the settled missing items.

/// A translucent white card. No live blur: it sits in long lists and over the map's sheet, where a blur costs
/// frames on Android and shows nothing.
class JbGlassCard extends StatelessWidget {
  const JbGlassCard({super.key, required this.child, this.padding = const EdgeInsets.all(13), this.radius = 18});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .74),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: Colors.white.withValues(alpha: .95)),
          boxShadow: const [BoxShadow(color: Color(0x14142D64), blurRadius: 18, offset: Offset(0, 6))],
        ),
        child: Padding(padding: padding, child: child),
      );
}

/// The seconds left to [until], counted here once a second: only this small widget rebuilds. [onDone] runs once
/// when the time is over (the server settles what the clock was for on the next read).
class JibliCountdown extends StatefulWidget {
  const JibliCountdown({super.key, required this.until, required this.builder, this.onDone});

  final DateTime? until;
  final Widget Function(BuildContext context, int? left) builder;
  final VoidCallback? onDone;

  @override
  State<JibliCountdown> createState() => _JibliCountdownState();
}

class _JibliCountdownState extends State<JibliCountdown> {
  Timer? _timer;
  bool _told = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(JibliCountdown old) {
    super.didUpdateWidget(old);
    if (old.until != widget.until) _start();
  }

  void _start() {
    _timer?.cancel();
    _timer = null;
    _told = false;
    if (widget.until == null) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void _tick() {
    final until = widget.until;
    if (!mounted || until == null) return;
    setState(() {});
    if (JbClock.left(until) > 0) return;
    _timer?.cancel();
    _timer = null;
    if (_told) return;
    _told = true;
    widget.onDone?.call();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, widget.until == null ? null : JbClock.left(widget.until!));
}

/// «لو صنف مش موجود؟ · ابعت لي» on the checkout: ONE quiet row, closed until he taps it; open, the server's
/// choices with their notes. A tap on a choice takes it and closes the row again.
class JibliMissingPrefRow extends StatefulWidget {
  const JibliMissingPrefRow({super.key, required this.prefs, required this.selected, required this.onChanged});

  final List<JibliMissingPref> prefs;
  final String selected;
  final ValueChanged<String> onChanged;

  @override
  State<JibliMissingPrefRow> createState() => _JibliMissingPrefRowState();
}

class _JibliMissingPrefRowState extends State<JibliMissingPrefRow> {
  bool _open = false;

  JibliMissingPref get _now => widget.prefs.firstWhere((p) => p.key == widget.selected, orElse: () => widget.prefs.first);

  void _take(String key) {
    setState(() => _open = false);
    if (key != widget.selected) widget.onChanged(key);
  }

  @override
  Widget build(BuildContext context) => JbGlassCard(
        key: const ValueKey('jb-missing-pref'),
        padding: const EdgeInsets.symmetric(horizontal: 13),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Semantics(
            button: true,
            expanded: _open,
            child: InkWell(
              key: const ValueKey('jb-missing-pref-row'),
              onTap: () => setState(() => _open = !_open),
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                height: 46,
                child: Row(children: [
                  Flexible(child: Text(tr('لو صنف مش موجود؟', 'If an item is missing?'), maxLines: 1, overflow: TextOverflow.ellipsis, style: Jb.t(13, w: FontWeight.w700, c: Jb.sub))),
                  Text(' · ', style: Jb.t(13, c: Jb.sub)),
                  Text(_now.label, key: const ValueKey('jb-missing-pref-now'), maxLines: 1, style: Jb.t(13.5, w: FontWeight.w900)),
                  const Spacer(),
                  AnimatedRotation(
                    turns: _open ? .5 : 0,
                    duration: LoadingLook.still(context) ? Duration.zero : const Duration(milliseconds: 200),
                    child: const Icon(Icons.keyboard_arrow_down_rounded, color: Jb.sub, size: 22),
                  ),
                ]),
              ),
            ),
          ),
          if (_open) ...[
            const Divider(height: 1, color: Jb.line),
            const SizedBox(height: 8),
            for (final p in widget.prefs) _choice(p),
            const SizedBox(height: 4),
          ],
        ]),
      );

  Widget _choice(JibliMissingPref p) {
    final on = p.key == widget.selected;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Semantics(
        button: true,
        selected: on,
        child: InkWell(
          key: ValueKey('jb-missing-pref-${p.key}'),
          onTap: () => _take(p.key),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: on ? Jb.blue.withValues(alpha: .10) : Colors.white.withValues(alpha: .55),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: on ? Jb.blue : const Color(0x1F0F1B2D), width: 1.5),
            ),
            child: Row(children: [
              // a drawn radio (a patch cannot add icons)
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: on ? Jb.blue : const Color(0xff7D899C), width: on ? 5 : 2)),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(p.label, style: Jb.t(13.5, w: FontWeight.w900)),
                  if (p.note.isNotEmpty) Text(p.note, style: Jb.t(11.5, w: FontWeight.w700, c: Jb.sub, h: 1.5)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// «المحل يجهّز» / «الكابتن يشري» on a store's card and page; nothing where the server does not say who collects.
class JibliFulfilHint extends StatelessWidget {
  const JibliFulfilHint(this.mode, {super.key});

  final String mode;

  static String? words(String mode) => switch (mode) {
        'store' => tr('المحل يجهّز', 'The store prepares'),
        'captain' => tr('الكابتن يشري', 'The captain shops'),
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final w = words(mode);
    if (w == null) return const SizedBox.shrink();
    return JbChip(w, key: ValueKey('jb-fulfil-$mode'), tone: mode == 'store' ? JbTone.blue : JbTone.grey, icon: mode == 'store' ? Icons.storefront_rounded : Icons.directions_car_rounded);
  }
}

/// What the two tiles of a store-flow order say (the simulator's words), worked out from the order.
class JibliStoreWords {
  JibliStoreWords._();

  /// the fee's second line where the captain collects the goods himself
  static String get extra => tr('زيادة: الكابتن يشري بروحه', 'Extra: the captain shops himself');

  static bool _gone(JibliOrder o) => const {'to_rider', 'delivered'}.contains(o.status);

  /// the store's tile: its tone and its line
  static (JbTone, String) store(JibliOrder o) {
    final waits = o.openCase != null;
    if (!o.storePrepares) {
      if (_gone(o)) return (JbTone.green, tr('الكابتن شرى أغراضك وطلع', 'The captain bought your things and left'));
      if (waits) return (JbTone.amber, tr('الكابتن يستنى ردّك على صنف', 'The captain waits for your answer on an item'));
      if (o.storeState == 'timeout') return (JbTone.amber, tr('ما ردّش. الكابتن يشري بروحه', 'No answer. The captain shops himself'));
      return (JbTone.blue, tr('الكابتن يشري أغراضك بروحه', 'The captain shops for you himself'));
    }
    if (_gone(o) || o.storeConfirmed != null) return (JbTone.green, tr('سلّم الأغراض للكابتن', 'Handed your things to the captain'));
    if (o.storeState == 'ringing') return (JbTone.blue, tr('وصله الطلب، ويرنّ عنده', 'Got the order, it is ringing there'));
    if (waits) return (JbTone.amber, tr('يجهّز، ويستنى ردّك على صنف', 'Preparing, and waits for your answer on an item'));
    if (o.storeState == 'ready') return (JbTone.green, tr('أغراضك جاهزة عند الكاشير', 'Your things are ready at the cashier'));
    return (JbTone.green, tr('أكّد ويجهّز في أغراضك', 'Confirmed, preparing your things'));
  }

  /// the captain's tile
  static (JbTone, String) captain(JibliOrder o, {bool door = false}) {
    final name = (o.captain?.name ?? '').isEmpty ? tr('الكابتن', 'The captain') : o.captain!.name;
    return switch (o.status) {
      'searching' => (JbTone.blue, tr('ندوّروا على الأقرب ليك', 'Looking for the nearest to you')),
      'to_store' => (JbTone.green, tr('$name في الطريق للمحل', '$name is on the way to the store')),
      'shopping' => (JbTone.green, o.storePrepares ? tr('$name في المحل', '$name is in the store') : tr('$name يجمع في أغراضك', '$name is collecting your things')),
      _ => (JbTone.green, door ? tr('$name وصل عندك', '$name is at your door') : tr('$name جايك بأغراضك', '$name is bringing your things')),
    };
  }
}

/// The store's tile and the captain's, side by side, then the server's line about who collects and the missing
/// items already settled. Shown only on an order of the store flow.
class JibliStoreBox extends StatelessWidget {
  const JibliStoreBox({super.key, required this.order, this.door = false, this.line = true, this.onOver});

  final JibliOrder order;
  final bool door;

  /// false where the screen's own header already says `shop_line`
  final bool line;

  /// the store's ring is over on this phone: read the order again
  final VoidCallback? onOver;

  @override
  Widget build(BuildContext context) {
    final o = order;
    final (sTone, sLine) = JibliStoreWords.store(o);
    final (cTone, cLine) = JibliStoreWords.captain(o, door: door);
    final ringing = o.storeState == 'ringing' && o.storeTimes?.until != null;
    return Column(key: const ValueKey('jb-store-box'), crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: _Tile(
              key: ValueKey('jb-store-tile-${o.storeState.isEmpty ? 'captain' : o.storeState}'),
              tone: sTone,
              icon: Icons.storefront_rounded,
              title: o.placeName.isEmpty ? tr('المحل', 'The store') : o.placeName,
              line: sLine,
              end: ringing
                  ? JibliCountdown(
                      until: o.storeTimes!.until,
                      onDone: onOver,
                      builder: (_, left) => Text(CountdownRing.clock(left ?? 0),
                          key: const ValueKey('jb-store-clock'), textDirection: TextDirection.ltr, style: Jb.t(13, w: FontWeight.w900, c: JbChip.colors(sTone).$2, h: 1.2)),
                    )
                  : null,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: _Tile(key: const ValueKey('jb-captain-tile'), tone: cTone, icon: Icons.directions_car_rounded, title: tr('الكابتن', 'The captain'), line: cLine)),
        ]),
      ),
      if (line && o.shopLine.isNotEmpty) ...[
        const SizedBox(height: 6),
        Text(o.shopLine, key: const ValueKey('jb-shop-line'), style: Jb.t(12.5, w: FontWeight.w700, c: Jb.sub, h: 1.5)),
      ],
      JibliCaseLines(order: o, top: 8),
    ]);
  }
}

class _Tile extends StatelessWidget {
  const _Tile({super.key, required this.tone, required this.icon, required this.title, required this.line, this.end});

  final JbTone tone;
  final IconData icon;
  final String title;
  final String line;
  final Widget? end;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = JbChip.colors(tone);
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 8, 9, 8),
      decoration: BoxDecoration(color: bg.withValues(alpha: .85), borderRadius: BorderRadius.circular(16), border: Border.all(color: fg.withValues(alpha: .28))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Icon(icon, size: 15, color: Jb.ink),
          const SizedBox(width: 5),
          Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Jb.t(13, w: FontWeight.w900, h: 1.3))),
          if (end != null) end!,
        ]),
        const SizedBox(height: 2),
        Text(line, style: Jb.t(12, w: FontWeight.w700, c: fg, h: 1.45)),
      ]),
    );
  }
}

/// The missing items already settled, one line each as the server wrote it: «تونة 160 غرام: شلناها من الطلب.»
class JibliCaseLines extends StatelessWidget {
  const JibliCaseLines({super.key, required this.order, this.top = 0, this.bottom = 0});

  final JibliOrder order;
  final double top;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    final done = order.missing?.finished ?? const <JibliCase>[];
    if (done.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: top, bottom: bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        for (final c in done)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(key: ValueKey('jb-case-line-${c.id}'), crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Icon(c.swapped ? Icons.check_rounded : Icons.close_rounded, size: 15, color: c.swapped ? Jb.green : (c.cancelled ? Jb.red : Jb.amber)),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text.rich(
                  TextSpan(children: [
                    if (c.item.name.isNotEmpty) TextSpan(text: '${c.item.name}: ', style: Jb.t(12.5, w: FontWeight.w900, h: 1.5)),
                    TextSpan(text: c.line),
                  ]),
                  style: Jb.t(12.5, w: FontWeight.w700, c: Jb.sub, h: 1.5),
                ),
              ),
            ]),
          ),
      ]),
    );
  }
}
