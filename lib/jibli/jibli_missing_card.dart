import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../functions/tr.dart';
import '../widgets/glass.dart';
import '../widgets/loading.dart';
import 'jibli_actions.dart';
import 'jibli_api.dart';
import 'jibli_models.dart';
import 'jibli_store_flow.dart';
import 'jibli_ui.dart';

/// «تونة 160 غرام مش موجودة» (design/jibli/store_flow/sim `subCard()`, contract §13.5): the dark glass card of a
/// missing item. The server writes every word and gives the answers in the order to show: the proposed
/// substitute, the alternatives, «شيل الصنف», «ألغي الطلب كامل». The ring counts the card's time by itself.
class JibliMissingCard extends StatelessWidget {
  const JibliMissingCard({super.key, required this.kase, required this.currency, required this.onOption, this.cash = false, this.raised = false, this.sending, this.onOver});

  final JibliCase kase;
  final String currency;

  /// the card raised as a sheet over the order: a deeper shadow, and real glass where the phone blurs (iOS).
  /// In the order's own list it is solid: nothing under it may show through its words.
  final bool raised;

  /// a cash order: no raise is taken from the wallet
  final bool cash;

  /// the answer being sent now ([keyOf]); every button waits meanwhile
  final String? sending;
  final ValueChanged<JibliCaseOption> onOption;

  /// the card's time is over on this phone: read the order again (the assistant calls next)
  final VoidCallback? onOver;

  /// one name per answer: for the keys and for «being sent»
  static String keyOf(JibliCaseOption o) => o.isAccept ? 'accept-${o.productId ?? 'typed'}' : o.action;

  /// the longest time seen for a step, so the ring knows its whole (the server sends only what is left)
  static final Map<String, int> _whole = {};
  static int whole(String step, int left) => _whole[step] = math.max(_whole[step] ?? 0, math.max(left, 1));

  static const _soft = Color(0xffD3E0FA);

  /// A button's small note in [room] of width: on one line, a little smaller where it almost fits, wrapped only
  /// when it is really longer (so «ثمنه 15.00 د.ل ما ينحسبش عليك» never leaves one word alone on a second line).
  static Widget note(BuildContext context, String text, TextStyle style, double room) {
    final painter = TextPainter(text: TextSpan(text: text, style: style), textDirection: Directionality.of(context), maxLines: 1, textScaler: MediaQuery.textScalerOf(context))..layout();
    final wide = painter.width;
    painter.dispose();
    if (wide > room && wide * .86 <= room) return FittedBox(fit: BoxFit.scaleDown, child: Text(text, maxLines: 1, softWrap: false, style: style));
    return Text(text, textAlign: TextAlign.center, style: style);
  }

  @override
  Widget build(BuildContext context) {
    final c = kase;
    final p = c.proposed;
    final alts = c.alternatives;
    final remove = c.option('remove'), cancel = c.option('cancel');
    final busy = sending != null;
    final hint = c.onCall && (c.call?.hint ?? '').isNotEmpty ? c.call!.hint : c.hint;
    // glass only where the phone blurs what is under it; elsewhere a see-through card would show the order's
    // words through its own
    final glass = raised && Glass.blurs() && !(MediaQuery.maybeOf(context)?.highContrast ?? false);
    final radius = BorderRadius.circular(26);
    Widget face = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
            colors: glass ? const [Color(0xE6091E4E), Color(0xD1184CB4)] : const [Color(0xff0B2257), Color(0xff1A4FB8)]),
        border: Border.all(color: Colors.white.withValues(alpha: .22)),
      ),
      child: DecoratedBox(
        // the soft light in the corner of the simulator's card
        decoration: const BoxDecoration(gradient: RadialGradient(center: Alignment.topLeft, radius: 1.1, colors: [Color(0x556EBEFF), Color(0x006EBEFF)])),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(c.title.isEmpty ? tr('${c.item.name} مش موجودة', '${c.item.name} is missing') : c.title, key: const ValueKey('jb-missing-title'), style: Jb.t(15.5, w: FontWeight.w900, c: Colors.white, h: 1.35)),
                  if (c.line.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(c.line, style: Jb.t(12.5, w: FontWeight.w700, c: _soft, h: 1.5))),
                ]),
              ),
              if (c.until != null) ...[
                const SizedBox(width: 10),
                JibliCountdown(
                  until: c.until,
                  onDone: onOver,
                  builder: (_, left) => JibliLightRing(key: const ValueKey('jb-missing-clock'), left: left ?? 0, total: whole('${c.id}/${c.status}', left ?? 0)),
                ),
              ],
            ]),
            if (p == null && c.item.name.isNotEmpty) ...[const SizedBox(height: 10), _lost(c)],
            if (p != null) ...[
              const SizedBox(height: 10),
              _proposed(c, p),
              if (alts.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(tr('أو اختار غيره بضغطة:', 'Or pick another with one tap:'), style: Jb.t(12, w: FontWeight.w700, c: _soft)),
                for (var i = 0; i < alts.length; i++) ...[const SizedBox(height: 6), _alt(c, alts[i], i, busy)],
              ],
              const SizedBox(height: 10),
              _white(p, busy),
            ],
            if (remove != null || cancel != null) ...[
              const SizedBox(height: 8),
              // the two answers side by side, the same height, their words on the same line
              LayoutBuilder(builder: (context, box) {
                final both = remove != null && cancel != null;
                final room = (both ? (box.maxWidth - 8) / 2 : box.maxWidth) - 2 * _pad - 2;
                final notes = (remove?.note ?? '').isNotEmpty || (cancel?.note ?? '').isNotEmpty;
                return IntrinsicHeight(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    // no substitute to take: going on without the item is the answer the eye should find first
                    if (remove != null) Expanded(child: _small(context, remove, busy, room: room, top: notes, main: p == null)),
                    if (both) const SizedBox(width: 8),
                    if (cancel != null) Expanded(child: _small(context, cancel, busy, room: room, top: notes, red: true)),
                  ]),
                );
              }),
            ],
            if (hint.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(hint, key: const ValueKey('jb-missing-hint'), textAlign: TextAlign.center, style: Jb.t(12, w: FontWeight.w700, c: _soft, h: 1.5)),
            ],
          ]),
        ),
      ),
    );
    if (glass) face = BackdropFilter(filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20), child: face);
    return DecoratedBox(
      key: ValueKey('jb-missing-${c.id}'),
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: raised
            ? const [BoxShadow(color: Color(0x66081432), blurRadius: 30, offset: Offset(0, 14))]
            : const [BoxShadow(color: Color(0x33081432), blurRadius: 14, offset: Offset(0, 6))],
      ),
      child: ClipRRect(borderRadius: radius, child: face),
    );
  }

  /// the room left and right of a small answer's words
  static const double _pad = 8;

  /// no substitute: the line that is missing, so he knows what the question is about
  Widget _lost(JibliCase c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .10), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white.withValues(alpha: .18))),
        child: Row(children: [
          if (c.item.photo.isNotEmpty) ...[JbPhoto(url: c.item.photo, size: 36, radius: 10, background: Colors.white.withValues(alpha: .15)), const SizedBox(width: 8)],
          Expanded(child: Text(c.item.words, style: Jb.t(13.5, w: FontWeight.w900, c: Colors.white))),
          if (c.item.total > 0) Text(Jb.money(c.item.total, currency), style: Jb.t(13, w: FontWeight.w800, c: _soft)),
        ]),
      );

  /// «البديل المقترح»: the white box with its photo, its name ×qty, the server's price note and what the line costs
  Widget _proposed(JibliCase c, JibliCaseOption p) => Container(
        key: const ValueKey('jb-missing-proposed'),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .94), borderRadius: BorderRadius.circular(15)),
        child: Row(children: [
          JbPhoto(url: p.photo, size: 44, radius: 12, emoji: '🛒'),
          const SizedBox(width: 9),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('البديل المقترح', 'The proposed substitute'), style: Jb.t(11.5, w: FontWeight.w700, c: Jb.sub, h: 1.4)),
              Text('${p.product}${c.item.qty > 1 ? ' ×${c.item.qty}' : ''}', style: Jb.t(14, w: FontWeight.w900, h: 1.4)),
              if (p.note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: JbChip(p.note, tone: (p.delta ?? 0) > 0 ? JbTone.amber : JbTone.green)),
              if (p.raise > 0 && !cash)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(tr('نحجزوا زيادة ${Jb.money(p.raise, currency)} من محفظتك', '${Jb.money(p.raise, currency)} more is held from your wallet'), style: Jb.t(11.5, w: FontWeight.w700, c: Jb.amber)),
                ),
            ]),
          ),
          if (p.price != null) ...[const SizedBox(width: 8), Text(Jb.money(p.price! * c.item.qty, currency), style: Jb.t(14, w: FontWeight.w900))],
        ]),
      );

  Widget _alt(JibliCase c, JibliCaseOption o, int i, bool busy) => _tap(
        key: ValueKey('jb-miss-alt-$i'),
        option: o,
        busy: busy,
        color: Colors.white.withValues(alpha: .12),
        border: Colors.white.withValues(alpha: .35),
        minHeight: 46,
        child: Row(children: [
          if (o.photo.isNotEmpty) ...[JbPhoto(url: o.photo, size: 34, radius: 10, background: Colors.white.withValues(alpha: .15)), const SizedBox(width: 8)],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(o.product, style: Jb.t(13, w: FontWeight.w900, c: Colors.white, h: 1.4)),
              if (o.note.isNotEmpty) Text(o.note, style: Jb.t(11.5, w: FontWeight.w700, c: _soft, h: 1.4)),
            ]),
          ),
          if (sending == keyOf(o)) const PulseDot(size: 16, color: Colors.white) else if (o.price != null) Text(Jb.money(o.price! * c.item.qty, currency), style: Jb.t(12.5, w: FontWeight.w800, c: Colors.white)),
        ]),
      );

  /// «قبول البديل»
  Widget _white(JibliCaseOption p, bool busy) => _tap(
        key: const ValueKey('jb-miss-accept'),
        option: p,
        busy: busy,
        color: Colors.white,
        border: Colors.white,
        minHeight: 48,
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (sending == keyOf(p)) ...[const PulseDot(size: 16, color: Jb.blue), const SizedBox(width: 6)],
          Flexible(child: Text(p.label.isEmpty ? tr('قبول البديل', 'Take the substitute') : p.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Jb.t(14.5, w: FontWeight.w900, c: const Color(0xff0A4FCC)))),
        ]),
      );

  /// «شيل الصنف» / «ألغي الطلب كامل» with the server's note under it. [main]: the white one (no substitute to
  /// take). [top]: the words start at the top, so two answers whose notes differ in length stay on one line.
  Widget _small(BuildContext context, JibliCaseOption o, bool busy, {required double room, required bool top, bool red = false, bool main = false}) {
    final fg = main ? const Color(0xff0A4FCC) : (red ? const Color(0xffFFC9C2) : Colors.white);
    return _tap(
      key: ValueKey('jb-miss-${o.action}'),
      option: o,
      busy: busy,
      color: main ? Colors.white : Colors.white.withValues(alpha: .08),
      border: main ? Colors.white : Colors.white.withValues(alpha: .5),
      minHeight: 48,
      pad: _pad,
      child: Column(mainAxisAlignment: top ? MainAxisAlignment.start : MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
        if (top) const SizedBox(height: 1),
        if (sending == keyOf(o))
          SizedBox(height: 13 * 1.4, child: Center(child: PulseDot(size: 16, color: fg)))
        else
          Text(o.label, textAlign: TextAlign.center, style: Jb.t(13, w: FontWeight.w900, c: fg, h: 1.4)),
        if (o.note.isNotEmpty) note(context, o.note, Jb.t(11, w: FontWeight.w700, c: main ? Jb.sub : _soft, h: 1.4), room),
      ]),
    );
  }

  Widget _tap({required Key key, required JibliCaseOption option, required bool busy, required Color color, required Color border, required double minHeight, required Widget child, double pad = 10}) => Opacity(
        opacity: busy && sending != keyOf(option) ? .5 : 1,
        child: Material(
          color: color,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: border)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: key,
            onTap: busy ? null : () => onOption(option),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: minHeight),
              child: Padding(padding: EdgeInsets.symmetric(horizontal: pad, vertical: 6), child: child),
            ),
          ),
        ),
      );
}

/// The round countdown on a dark card: the arc that is left and «0:42» in its middle.
class JibliLightRing extends StatelessWidget {
  const JibliLightRing({super.key, required this.left, required this.total, this.size = 52});

  final int left;
  final int total;
  final double size;

  @override
  Widget build(BuildContext context) {
    final text = CountdownRing.clock(left);
    return Semantics(
      label: text,
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _LightArc(total <= 0 ? 0 : (left / total).clamp(0.0, 1.0)),
          child: Center(child: Text(text, textDirection: TextDirection.ltr, style: TextStyle(fontSize: size * .27, fontWeight: FontWeight.w900, color: Colors.white, height: 1.1))),
        ),
      ),
    );
  }
}

class _LightArc extends CustomPainter {
  _LightArc(this.share);

  final double share;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * .085;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawArc(rect, 0, math.pi * 2, false, paint..color = Colors.white.withValues(alpha: .2));
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * share, false, paint
      ..strokeCap = StrokeCap.round
      ..color = Colors.white);
  }

  @override
  bool shouldRepaint(_LightArc old) => old.share != share;
}

/// What the server said no to when he answered about a missing item: a short wallet opens the usual top-up path
/// (the case stays open, he taps again after), anything else is its own line.
class JibliMissingFlow {
  JibliMissingFlow._();

  static Future<void> refused(BuildContext context, JibliAnswer r, String currency) async {
    if (r.code == 'low_balance') {
      final short = jbNum(r.data['short_by']) ?? 0;
      await JibliShortSheet.show(
        context,
        answer: r,
        currency: currency,
        reduce: false,
        title: tr('رصيدك ما يكفيش للبديل', 'Your balance is not enough for the substitute'),
        line: short > 0
            ? tr('ناقصك ${Jb.money(short, currency)} باش تاخذ البديل. اشحن محفظتك، ولا اختار حاجة ثانية.', 'You are ${Jb.money(short, currency)} short for the substitute. Top up, or pick something else.')
            : tr('اشحن محفظتك، ولا اختار حاجة ثانية.', 'Top up your wallet, or pick something else.'),
      );
      return;
    }
    JibliActions.say(context, r.message);
  }
}

/// The same card raised as a sheet over the order's screen when a case starts. It follows the order as the
/// screen reads it and leaves by itself once the case is answered, or when the assistant's call takes over.
class JibliMissingSheet extends StatelessWidget {
  const JibliMissingSheet({super.key, required this.caseId, required this.order, required this.sending, required this.onOption, this.onOver});

  final int caseId;
  final ValueListenable<JibliOrder?> order;
  final ValueListenable<String?> sending;
  final void Function(JibliCase c, JibliCaseOption o) onOption;
  final VoidCallback? onOver;

  static Future<void> show(BuildContext context,
          {required int caseId,
          required ValueListenable<JibliOrder?> order,
          required ValueListenable<String?> sending,
          required void Function(JibliCase c, JibliCaseOption o) onOption,
          VoidCallback? onOver}) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        barrierColor: const Color(0x61081432),
        builder: (_) => JibliMissingSheet(caseId: caseId, order: order, sending: sending, onOption: onOption, onOver: onOver),
      );

  /// the case while its card is the thing to answer (null: answered, or the call took over)
  JibliCase? _mine(JibliOrder? o) {
    final c = o?.openCase;
    return c != null && c.id == caseId && c.status == 'card' ? c : null;
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<JibliOrder?>(
        valueListenable: order,
        builder: (context, o, _) {
          final c = _mine(o);
          if (c == null) {
            // this sheet itself goes, whatever was opened over it meanwhile (the assistant's call)
            WidgetsBinding.instance.addPostFrameCallback((_) {
              final route = ModalRoute.of(context);
              if (route != null && route.isActive) Navigator.of(context).removeRoute(route);
            });
            return const SizedBox.shrink();
          }
          return Directionality(
            textDirection: appRtl ? TextDirection.rtl : TextDirection.ltr,
            child: SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(10, 0, 10, 10),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .86),
                child: SingleChildScrollView(
                  child: ValueListenableBuilder<String?>(
                    valueListenable: sending,
                    builder: (_, s, __) => JibliMissingCard(kase: c, currency: o!.money.currency, cash: o.isCash, raised: true, sending: s, onOption: (opt) => onOption(c, opt), onOver: onOver),
                  ),
                ),
              ),
            ),
          );
        },
      );
}
