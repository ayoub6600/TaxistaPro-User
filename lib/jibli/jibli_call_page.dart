import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../functions/tr.dart';
import '../widgets/glass.dart';
import '../widgets/loading.dart';
import 'jibli_call_session.dart';
import 'jibli_call_voice.dart';
import 'jibli_live.dart';
import 'jibli_missing_card.dart';
import 'jibli_models.dart';
import 'jibli_store_flow.dart';
import 'jibli_ui.dart';

/// «مساعد تاكسيستا يتصل بيك» (design/jibli/store_flow/sim `callView()`, contract §13.5): the assistant's call
/// about a missing item, a dark glass page over whatever screen the app is on. It rings with «ارفض» and «رد»;
/// answered, the assistant's sentences are said and shown, and the answers stay on the screen as buttons the
/// whole time. All the logic is in [JibliCallSession]; this is its face.
class JibliCallPage extends StatefulWidget {
  const JibliCallPage({super.key, required this.order, required this.caseId, this.ring, this.mouth, this.ears});

  final JibliOrder order;
  final int caseId;
  final MissingCallRing? ring;
  final MissingCallMouth? mouth;
  final MissingCallEars? ears;

  /// Raises the call over [navigator]'s top screen; completes with the line of what happened once it closed.
  static Future<String?> open(NavigatorState navigator, JibliOrder order, int caseId) => navigator.push<String>(PageRouteBuilder<String>(
        opaque: false,
        barrierDismissible: false,
        settings: const RouteSettings(name: 'jibli-call'),
        transitionDuration: const Duration(milliseconds: 220),
        reverseTransitionDuration: const Duration(milliseconds: 180),
        pageBuilder: (_, __, ___) => JibliCallPage(order: order, caseId: caseId),
        transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
      ));

  @override
  State<JibliCallPage> createState() => _JibliCallPageState();
}

class _JibliCallPageState extends State<JibliCallPage> with WidgetsBindingObserver {
  late final JibliCallSession _s = JibliCallSession(order: widget.order, caseId: widget.caseId, ring: widget.ring, mouth: widget.mouth, ears: widget.ears);
  StreamSubscription<Object?>? _live;
  DateTime? _talkingSince;
  bool _left = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _s.onShort = (refusal) {
      if (mounted) unawaited(JibliMissingFlow.refused(context, refusal, _s.order.money.currency));
    };
    _s.step.addListener(_stepped);
    JibliLive.pokes.addListener(_poked);
    _live = JibliLive.watch(_s.orderId, shown: () => _s.order.version, onChange: _s.sync);
    _s.start();
    _stepped();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    JibliLive.pokes.removeListener(_poked);
    _s.step.removeListener(_stepped);
    _live?.cancel();
    _s.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _s.sync();
  }

  void _poked() {
    if (JibliLive.lastPoked == _s.orderId) _s.sync();
  }

  void _stepped() {
    final step = _s.step.value;
    if (step == JibliCallStep.talking) _talkingSince ??= JbClock.now();
    if (step != JibliCallStep.closed || _left) return;
    _left = true;
    final result = _s.result;
    // after this frame: the session may close while the page is still being built
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      final nav = Navigator.of(context);
      if (route == null || !route.isActive) return;
      // this page itself goes, whatever was opened over it (the top-up sheet)
      if (route.isCurrent) {
        nav.pop(result);
      } else {
        nav.removeRoute(route, result);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final blur = Glass.blurs() && !(MediaQuery.maybeOf(context)?.highContrast ?? false);
    Widget page = DecoratedBox(
      // dark glass: the screen under it shows through the blur (iOS); a solid night blue elsewhere, where the
      // words of that screen would otherwise show through the call's own
      decoration: BoxDecoration(
        color: blur ? const Color(0xff050D24).withValues(alpha: .80) : null,
        gradient: blur ? null : const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xff0A1B47), Color(0xff050D24), Color(0xff08132F)], stops: [0, .62, 1]),
      ),
      child: DecoratedBox(
        decoration: const BoxDecoration(gradient: RadialGradient(center: Alignment(0, -.55), radius: .9, colors: [Color(0x8C2A6BFF), Color(0x002A6BFF)])),
        child: SafeArea(
          minimum: const EdgeInsets.fromLTRB(18, 14, 18, 16),
          child: ValueListenableBuilder<JibliCallStep>(
            valueListenable: _s.step,
            builder: (_, step, __) => ValueListenableBuilder<JibliCase>(
              valueListenable: _s.kase,
              builder: (_, c, __) => step == JibliCallStep.ringing ? _ringing(c) : _talking(c, step),
            ),
          ),
        ),
      ),
    );
    if (blur) page = BackdropFilter(filter: ui.ImageFilter.blur(sigmaX: 26, sigmaY: 26), child: page);
    return PopScope(
      canPop: false, // a call is answered or declined, never slid away by mistake
      child: Directionality(
        textDirection: appRtl ? TextDirection.rtl : TextDirection.ltr,
        child: Material(key: const ValueKey('jb-call-page'), type: MaterialType.transparency, child: page),
      ),
    );
  }

  static const _soft = Color(0xffC9D8F8);

  // ------------------------------------------------------------------ ringing

  Widget _ringing(JibliCase c) {
    final call = c.call;
    final hint = (call?.hint ?? '').isNotEmpty ? call!.hint : tr('ما رديتش؟ نشيلوا الصنف ونرجعولك ثمنه، وطلبك يكمل.', 'No answer? We remove the item, give its price back, and your order goes on.');
    return Column(key: const ValueKey('jb-call-ringing'), children: [
      const Spacer(flex: 2),
      const JibliCallOrb(size: 132, pulse: true),
      // under the orb's rings
      const SizedBox(height: 50),
      Text((call?.title ?? '').isNotEmpty ? call!.title : tr('مساعد تاكسيستا', 'Taxista assistant'), key: const ValueKey('jb-call-title'), textAlign: TextAlign.center, style: Jb.t(24, w: FontWeight.w900, c: Colors.white, h: 1.3)),
      const SizedBox(height: 4),
      Text((call?.sub ?? '').isNotEmpty ? call!.sub : tr('يتصل بيك بخصوص صنف ناقص في طلبك', 'Calling you about a missing item in your order'),
          textAlign: TextAlign.center, style: Jb.t(14, w: FontWeight.w700, c: _soft, h: 1.5)),
      if (c.until != null) ...[
        const SizedBox(height: 10),
        JibliCountdown(
          until: c.until,
          onDone: () => _s.sync(clock: true),
          builder: (_, left) => Text(CountdownRing.clock(left ?? 0), key: const ValueKey('jb-call-ring-clock'), textDirection: TextDirection.ltr, style: Jb.t(13, w: FontWeight.w800, c: _soft)),
        ),
      ],
      ValueListenableBuilder<String>(
        valueListenable: _s.problem,
        builder: (_, p, __) => p.isEmpty ? const SizedBox.shrink() : Padding(padding: const EdgeInsets.only(top: 10), child: Text(p, textAlign: TextAlign.center, style: Jb.t(12.5, w: FontWeight.w700, c: const Color(0xffFFC9C2)))),
      ),
      const Spacer(flex: 3),
      ValueListenableBuilder<bool>(
        valueListenable: _s.busy,
        builder: (_, busy, __) => Directionality(
          // the red on the left and the green on the right, as every phone's call screen
          textDirection: TextDirection.ltr,
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            _CallRound(key: const ValueKey('jb-call-decline'), color: const Color(0xffE5484D), icon: Icons.call_end, label: tr('ارفض', 'Decline'), onTap: busy ? null : _s.decline),
            _CallRound(key: const ValueKey('jb-call-answer'), color: const Color(0xff22B45A), icon: Icons.call_rounded, label: tr('رد', 'Answer'), onTap: busy ? null : _s.answer),
          ]),
        ),
      ),
      const SizedBox(height: 18),
      Text(hint, key: const ValueKey('jb-call-hint'), textAlign: TextAlign.center, style: Jb.t(12.5, w: FontWeight.w700, c: _soft, h: 1.5)),
    ]);
  }

  // ------------------------------------------------------------------ talking

  Widget _talking(JibliCase c, JibliCallStep step) {
    final ending = step == JibliCallStep.ending || step == JibliCallStep.closed;
    final o = _s.order;
    return Column(key: const ValueKey('jb-call-talking'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: .14), borderRadius: BorderRadius.circular(999)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.auto_awesome_rounded, size: 13, color: Colors.white),
            const SizedBox(width: 4),
            Text((c.call?.title ?? '').isNotEmpty ? c.call!.title : tr('مساعد تاكسيستا', 'Taxista assistant'), style: Jb.t(12.5, w: FontWeight.w900, c: Colors.white, h: 1.5)),
          ]),
        ),
        const Spacer(),
        _CallClock(since: _talkingSince ?? JbClock.now()),
      ]),
      Expanded(
        // the assistant, what it says and the answers: in the middle of the room they have, scrolling on a short phone
        child: LayoutBuilder(builder: (_, box) {
          // a short phone with every answer to show: a smaller orb and closer rows, so all of them are on the screen
          final tight = !ending && box.maxHeight < 600 && c.proposed != null;
          // room above for the orb's rings
          final top = tight ? 18.0 : 26.0;
          return SingleChildScrollView(
            padding: EdgeInsets.only(top: top, bottom: 12),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: math.max(0, box.maxHeight - top - 12)),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Center(child: ValueListenableBuilder<bool>(valueListenable: _s.speaking, builder: (_, on, __) => JibliCallOrb(size: ending ? 104 : (tight ? 60 : 84), pulse: on))),
                SizedBox(height: ending ? 24 : (tight ? 12 : 18)),
                _say(),
                if (!ending) ...[
                  SizedBox(height: tight ? 8 : 10),
                  _lost(c, o.money.currency),
                  SizedBox(height: tight ? 10 : 14),
                  _hearing(),
                  SizedBox(height: tight ? 6 : 8),
                  ValueListenableBuilder<String?>(valueListenable: _s.sending, builder: (_, sending, __) => _answers(c, o, sending, dense: tight)),
                  ValueListenableBuilder<String>(
                    valueListenable: _s.problem,
                    builder: (_, p, __) => p.isEmpty
                        ? const SizedBox.shrink()
                        : Padding(padding: const EdgeInsets.only(top: 8), child: Text(p, key: const ValueKey('jb-call-problem'), textAlign: TextAlign.center, style: Jb.t(12.5, w: FontWeight.w800, c: const Color(0xffFFC9C2)))),
                  ),
                ],
              ]),
            ),
          );
        }),
      ),
      if (!ending) ...[
        const SizedBox(height: 8),
        if (c.until != null) JibliCountdown(until: c.until, onDone: () => _s.sync(clock: true), builder: (_, __) => const SizedBox.shrink()),
        Center(
          child: ValueListenableBuilder<bool>(
            valueListenable: _s.busy,
            builder: (_, busy, __) => _CallRound(key: const ValueKey('jb-call-end'), color: const Color(0xffE5484D), icon: Icons.call_end, label: tr('سكّر المكالمة', 'End the call'), size: 54, onTap: busy ? null : _s.decline),
          ),
        ),
      ],
    ]);
  }

  /// the sentence being said; once he answered: «أنت: بدّلها» and the assistant's reply
  Widget _say() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        constraints: const BoxConstraints(minHeight: 76),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .10), borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white.withValues(alpha: .18))),
        child: Semantics(
          liveRegion: true,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ValueListenableBuilder<String>(
              valueListenable: _s.said,
              builder: (_, said, __) => said.isEmpty ? const SizedBox.shrink() : Text(tr('أنت: $said', 'You: $said'), key: const ValueKey('jb-call-said'), textAlign: TextAlign.center, style: Jb.t(12.5, w: FontWeight.w800, c: _soft, h: 1.5)),
            ),
            ValueListenableBuilder<String>(
              valueListenable: _s.subtitle,
              builder: (_, text, __) => Text(text, key: const ValueKey('jb-call-subtitle'), textAlign: TextAlign.center, style: Jb.t(16, w: FontWeight.w800, c: Colors.white, h: 1.55)),
            ),
          ]),
        ),
      );

  /// «الصنف الناقص · تونة 160 غ ×3»
  Widget _lost(JibliCase c, String currency) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white.withValues(alpha: .14))),
        child: Row(children: [
          Text(tr('الصنف الناقص', 'The missing item'), style: Jb.t(12.5, w: FontWeight.w700, c: _soft)),
          const SizedBox(width: 10),
          Expanded(child: Text(c.item.words, textAlign: TextAlign.end, maxLines: 2, overflow: TextOverflow.ellipsis, style: Jb.t(13.5, w: FontWeight.w900, c: Colors.white))),
        ]),
      );

  /// «قولها بصوتك، أو اضغط:» where the phone listens (with «نسمع فيك…» while it does), «اختار بضغطة:» elsewhere
  Widget _hearing() => ValueListenableBuilder<bool>(
        valueListenable: _s.hears,
        builder: (_, hears, __) => ValueListenableBuilder<bool>(
          valueListenable: _s.listening,
          builder: (_, on, __) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (on) ...[const Icon(Icons.mic_rounded, key: ValueKey('jb-call-listening'), size: 16, color: Colors.white), const SizedBox(width: 4)],
            Flexible(
              child: Text(
                  on ? tr('نسمع فيك… قولها، أو اضغط:', 'Listening… say it, or tap:') : (hears ? tr('قولها بصوتك، أو اضغط:', 'Say it, or tap:') : tr('اختار بضغطة:', 'Pick with one tap:')),
                  key: const ValueKey('jb-call-how'),
                  textAlign: TextAlign.center,
                  style: Jb.t(12.5, w: FontWeight.w700, c: on ? Colors.white : _soft)),
            ),
          ]),
        ),
      );

  /// the answers, always there: the proposed substitute, the alternatives, then «شيلها» and «ألغي الطلب»
  Widget _answers(JibliCase c, JibliOrder o, String? sending, {bool dense = false}) {
    final gap = dense ? 6.0 : 8.0;
    final p = c.proposed;
    final alts = c.alternatives;
    final remove = c.option('remove'), cancel = c.option('cancel');
    Widget swap(JibliCaseOption opt, Key key, bool main) =>
        _CallOption(key: key, title: tr('بدّلها · ${opt.product}', 'Swap · ${opt.product}'), note: opt.note, main: main, dense: dense, busy: sending == JibliMissingCard.keyOf(opt), onTap: sending != null ? null : () => _s.choose(opt));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      if (p != null) swap(p, const ValueKey('jb-call-accept'), true),
      for (var i = 0; i < alts.length; i++) ...[SizedBox(height: gap), swap(alts[i], ValueKey('jb-call-alt-$i'), false)],
      if (remove != null || cancel != null) ...[
        if (p != null) SizedBox(height: gap),
        LayoutBuilder(builder: (context, box) {
          final both = remove != null && cancel != null;
          final room = (both ? (box.maxWidth - 8) / 2 : box.maxWidth) - 2 * _CallOption.pad - 2;
          final notes = (remove?.note ?? '').isNotEmpty || (cancel?.note ?? '').isNotEmpty;
          return IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (remove != null)
                Expanded(
                    child: _CallOption(
                        key: const ValueKey('jb-call-remove'),
                        title: remove.label,
                        note: remove.note,
                        // no substitute to take: going on without the item is the first answer
                        main: p == null,
                        top: notes,
                        room: room,
                        dense: dense,
                        busy: sending == 'remove',
                        onTap: sending != null ? null : () => _s.choose(remove))),
              if (both) const SizedBox(width: 8),
              if (cancel != null)
                Expanded(
                    child: _CallOption(
                        key: const ValueKey('jb-call-cancel'), title: cancel.label, note: cancel.note, red: true, top: notes, room: room, dense: dense, busy: sending == 'cancel', onTap: sending != null ? null : () => _s.choose(cancel))),
            ]),
          );
        }),
      ],
    ]);
  }
}

/// The assistant's face on the call: Taxista's own mark in a glowing circle that breathes while it rings or talks.
class JibliCallOrb extends StatefulWidget {
  const JibliCallOrb({super.key, required this.size, this.pulse = false});

  final double size;
  final bool pulse;

  /// the app's own mark (already shipped: a patch cannot add a picture)
  static const mark = 'assets/images/taxista_icon.png';

  @override
  State<JibliCallOrb> createState() => _JibliCallOrbState();
}

class _JibliCallOrbState extends State<JibliCallOrb> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _run();
  }

  @override
  void didUpdateWidget(JibliCallOrb old) {
    super.didUpdateWidget(old);
    if (old.pulse != widget.pulse) _run();
  }

  void _run() {
    final move = widget.pulse && !LoadingLook.still(context);
    if (move && !_c.isAnimating) {
      _c.repeat(reverse: true);
    } else if (!move && _c.isAnimating) {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, child) {
          final t = Curves.easeInOut.transform(_c.value);
          return Container(
            width: s,
            height: s,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xff4D8DFF), Color(0xff0A4FCC)]),
              border: Border.all(color: Colors.white.withValues(alpha: .35), width: 1.5),
              // the simulator's orb: two soft rings and a glow, breathing while it rings or talks
              boxShadow: [
                BoxShadow(color: const Color(0xff5AA0FF).withValues(alpha: .09 + .04 * t), spreadRadius: s * (.19 + .05 * t)),
                BoxShadow(color: const Color(0xff5AA0FF).withValues(alpha: .16 + .06 * t), spreadRadius: s * (.085 + .025 * t)),
                BoxShadow(color: const Color(0xff4696FF).withValues(alpha: .45 + .25 * t), blurRadius: 30 + 22 * t),
              ],
            ),
            child: child,
          );
        },
        child: Padding(
          padding: EdgeInsets.all(s * .2),
          child: ClipOval(
            child: Image.asset(JibliCallOrb.mark, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Icon(Icons.auto_awesome_rounded, color: Colors.white, size: s * .4)),
          ),
        ),
      ),
    );
  }
}

/// «ارفض» / «رد» / «سكّر المكالمة»: a round button with its word under it
class _CallRound extends StatelessWidget {
  const _CallRound({super.key, required this.color, required this.icon, required this.label, required this.onTap, this.size = 68});

  final Color color;
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final double size;

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        Semantics(
          button: true,
          label: label,
          child: Opacity(
            opacity: onTap == null ? .6 : 1,
            child: Material(
              color: color,
              shape: const CircleBorder(),
              elevation: 6,
              shadowColor: color.withValues(alpha: .6),
              child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: SizedBox.square(dimension: size, child: Icon(icon, color: Colors.white, size: size * .42))),
            ),
          ),
        ),
        const SizedBox(height: 6),
        ExcludeSemantics(child: Text(label, style: Jb.t(size > 60 ? 13.5 : 12, w: FontWeight.w800, c: Colors.white))),
      ]);
}

/// one answer of the call: its words and the server's note under them
class _CallOption extends StatelessWidget {
  const _CallOption({super.key, required this.title, required this.note, required this.onTap, this.main = false, this.red = false, this.busy = false, this.top = false, this.dense = false, this.room});

  final String title;
  final String note;
  final VoidCallback? onTap;
  final bool main;
  final bool red;
  final bool busy;

  /// the words start at the top: two answers side by side keep them on one line
  final bool top;

  /// a short phone: a little lower
  final bool dense;

  /// the width the note has (one of two side by side): it keeps its line there, a little smaller if it must
  final double? room;

  static const double pad = 10;

  @override
  Widget build(BuildContext context) {
    final fg = main ? const Color(0xff0A4FCC) : (red ? const Color(0xffFFC9C2) : Colors.white);
    final small = Jb.t(11.5, w: FontWeight.w700, c: main ? Jb.sub : const Color(0xffC9D8F8), h: 1.4);
    return Opacity(
      opacity: onTap == null && !busy ? .5 : 1,
      child: Material(
        color: main ? Colors.white : Colors.white.withValues(alpha: red ? .07 : .12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: main ? Colors.white : (red ? const Color(0x80FF9F95) : Colors.white.withValues(alpha: .35)))),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: dense ? 50 : 54),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: pad, vertical: dense ? 6 : 8),
              child: Column(mainAxisAlignment: top ? MainAxisAlignment.start : MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
                Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
                  if (busy) ...[PulseDot(size: 15, color: fg), const SizedBox(width: 6)],
                  Flexible(child: Text(title, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: Jb.t(14.5, w: FontWeight.w900, c: fg, h: 1.4))),
                ]),
                if (note.isNotEmpty) room == null ? Text(note, textAlign: TextAlign.center, style: small) : JibliMissingCard.note(context, note, small, room!),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// «0:42» since he answered, ticking alone
class _CallClock extends StatefulWidget {
  const _CallClock({required this.since});

  final DateTime since;

  @override
  State<_CallClock> createState() => _CallClockState();
}

class _CallClockState extends State<_CallClock> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = JbClock.now().difference(widget.since).inSeconds;
    return Text(CountdownRing.clock(s < 0 ? 0 : s), key: const ValueKey('jb-call-clock'), textDirection: TextDirection.ltr, style: Jb.t(13, w: FontWeight.w800, c: const Color(0xffC9D8F8)));
  }
}
