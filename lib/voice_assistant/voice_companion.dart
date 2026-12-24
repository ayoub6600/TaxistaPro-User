import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../functions/calls/admin_call_controller.dart';
import '../functions/cancel_quote_api.dart';
import '../functions/functions.dart' show userRequestData, fetchPreAcceptCancelReasons, cancelReasonsList;
import '../pages/onTripPage/booking_confirmation/searching/nearby_driver_selection.dart';
import 'voice_assistant_api.dart';
import 'voice_cancel.dart';
import 'voice_ears.dart';
import 'voice_strong_ears.dart';
import 'voice_home_entry.dart' show VoiceHomeEntry;
import 'voice_mascot.dart';
import 'voice_mouth.dart';
import 'voice_wake.dart';

/// «احكي مع تاكسيستا» stays with him while captains are searched (owner 2026-12-17): it reads the captains' offers
/// («في كابتن عرض عليك بـ13، يبعد 2 كم. تحب تقبله؟»), accepts the one he says, then «الكابتن في طريقه ليك… جهّز روحك».
/// Owner 2026-12-19: «نبي نلغي» cancels the search with the app's own cancel, after the fee (if any) and his reason.
class VoiceCompanion {
  VoiceCompanion._();

  static DateTime? _since;
  static String? _asked;

  /// a ride booked by voice: the search screen shows the assistant; [cancel]: he already asked to cancel (said
  /// in the assistant's page while the search ran), the card starts with it
  static void start({String? cancel}) {
    _since = DateTime.now();
    _asked = cancel;
  }

  static void end() {
    _since = null;
    _asked = null;
  }

  static bool get on => _since != null && DateTime.now().difference(_since!) < const Duration(minutes: 15);

  /// what he asked before the card came up (once)
  static String? takeAsked() {
    final a = _asked;
    _asked = null;
    return a;
  }

  static VoiceAssistantApi Function() api = VoiceAssistantApi.new;
  static VoiceMouth Function() mouth = ClipMouth.new;
  static VoiceEars Function() ears = () => StrongEars.shared;

  /// a captain took the ride (a fixed price: no offer to read)
  static bool Function() accepted = () => userRequestData['accepted_at'] != null;

  /// a search is running now (the assistant's page hands «نبي نلغي» to its screen)
  static bool Function() searching = () =>
      userRequestData.isNotEmpty && userRequestData['id'] != null && userRequestData['accepted_at'] == null && '${userRequestData['is_later']}' != '1';

  /// the ride on the search screen
  static String? Function() rideId = () => userRequestData['id']?.toString();

  /// the server's word on what cancelling now costs (null: nothing to say)
  static Future<Map?> Function(String rideId) quote = CancelQuote.fetch;

  /// the app's own reasons for cancelling before a captain accepts (the sheet's list)
  static Future<List<Map>> Function() reasons = () async {
    await fetchPreAcceptCancelReasons();
    return [for (final r in cancelReasonsList) if (r is Map && r.isNotEmpty) r];
  };

  /// the recogniser starts without a sound (iPhone): the card may listen the whole search for «نلغي»
  static bool Function() listensAlways = () => VoiceWake.supported();
  static bool Function() inCall = () => AdminCallController.instance.busy;
  static Listenable Function() calls = () => AdminCallController.instance;

  /// what the card says, word for word (its voice comes from the server's morning recording)
  static const lines = {
    'cancel_hint': 'نبحثولك عن كابتن… ولو تبي تلغي قول «نلغي».',
    'cancel_why': 'باهي. علاش تبي تلغي؟ قول السبب ولا اختاره.',
    'cancel_fee': 'انتبه، الإلغاء توا فيه رسوم. نأكدوا؟',
    'cancel_say': 'قولّي السبب ولا اكتبه.',
    'cancel_sure': 'قول «نأكدوا» ولا «خليها».',
    'cancel_doing': 'نلغوا في المشوار…',
    'cancel_done': 'تمام، لغينا المشوار.',
    'cancel_kept': 'باهي، المشوار باقي. نكملوا ندوروا على كابتن.',
    'cancel_failed': 'ما قدرناش نلغوه توا. جرّب مرة ثانية.',
    'cancel_unheard': 'ما سمعتكش. المشوار باقي، ولو تبي تلغي قول «نلغي».',
  };

  static final _voiced = <String, Future<VoiceReply?>>{};

  /// a line's clip, asked once per run of the app (a weak network asks again next time)
  static Future<VoiceReply?> line(String key) => _voiced[key] ??= api().said('line', key: key).then((r) {
        if (r == null) _voiced.remove(key);
        return r;
      });

  @visibleForTesting
  static void forgetLines() => _voiced.clear();

  /// his answer to the offers read to him: which one (null: not one of them)
  static int? pick(String said, List<NearbyDriverCandidate> offers) {
    if (offers.isEmpty) return null;
    final s = ' ${said.replaceAll(RegExp('[أإآ]'), 'ا').replaceAll('ى', 'ي').replaceAll('ة', 'ه').replaceAll(RegExp(r'[^\p{L}\p{N} ]', unicode: true), ' ')} ';
    bool has(String words) => RegExp(' ($words) ').hasMatch(s);
    if (has('الاول|الاولي|اول واحد|واحد|1|اللول')) return 0;
    if (offers.length > 1 && has('الثاني|التاني|الثانيه|التانيه|ثاني واحد|زوز|2')) return 1;
    if (offers.length > 2 && has('الثالث|التالت|الثالثه|التالته|تلاته|3')) return 2;
    if (has('الارخص|الرخيص|ارخص واحد')) return 0; // read cheapest first
    if (has('الاقرب|القريب|اقرب واحد')) {
      var best = 0;
      for (var i = 1; i < offers.length; i++) {
        if (offers[i].distance < offers[best].distance) best = i;
      }
      return best;
    }
    if (offers.length == 1 && (VoiceChoice.yes(said) || has('اقبل|اقبله|نقبله|قبلت|قبلته|موافق'))) return 0;
    return null;
  }

  /// the captain's offers worth reading: priced, cheapest first, three at most
  static List<NearbyDriverCandidate> offersOf(List<NearbyDriverCandidate> drivers) =>
      (drivers.where((d) => (d.counterOffer ?? 0) > 0).toList()..sort((a, b) => a.counterOffer!.compareTo(b.counterOffer!))).take(3).toList();

  /// «الكابتن في طريقه ليك… جهّز روحك» once one comes, then the assistant goes
  static Future<void> coming(int? minutes) async {
    end();
    final m = mouth();
    try {
      final r = await api().said('coming', minutes: minutes);
      if (r != null) await _play(m, r);
    } finally {
      m.dispose();
    }
  }

  /// «تمام، لغينا المشوار.» while the search screen goes away
  static Future<void> cancelled() async {
    end();
    final m = mouth();
    try {
      final r = await line('cancel_done');
      if (r != null) await _play(m, r);
    } finally {
      m.dispose();
    }
  }

  /// the assistant's page booked: its last words («تمام، نبحثولك عن كابتن توا.») go on while the booking screen
  /// comes up (owner 2026-12-19: the screens after booking were slow; nothing waits for the clip any more)
  static Future<void> carry(VoiceReply r) async {
    final m = mouth();
    try {
      await _play(m, r);
    } finally {
      m.dispose();
    }
  }

  static Future<void> _play(VoiceMouth m, VoiceReply r) async {
    m.prefetch(r.parts.isNotEmpty ? r.parts : [if (r.audio != null) r.audio!]);
    var ok = r.parts.isNotEmpty;
    for (final p in r.parts) {
      ok = await m.play(p).catchError((Object _) => false);
      if (!ok) break;
    }
    if (!ok && r.audio != null) await m.play(r.audio!).catchError((Object _) => false);
  }
}

enum _Stage { search, fee, reason, ownWords, cancelling }

/// The assistant on the search screen of a ride booked by voice.
class VoiceCompanionCard extends StatefulWidget {
  const VoiceCompanionCard({super.key, required this.drivers, required this.onAccept, this.onCancel, this.wait = const Duration(milliseconds: 2500)});

  final List<NearbyDriverCandidate> drivers;
  final Future<bool> Function(NearbyDriverCandidate driver) onAccept;

  /// the app's own cancel with the reason (its id, his words, or '') and his answer to the fee (null: none
  /// shown): 'success', 'logout', anything else a failure. Null: no cancel by voice here.
  final Future<String?> Function(String reason, bool? compensate)? onCancel;

  /// offers settle a moment before they are read (several often come together)
  final Duration wait;

  /// over the search screen while [VoiceCompanion.on]
  static Widget over(Widget screen,
      {required List<NearbyDriverCandidate> drivers,
      required Future<bool> Function(NearbyDriverCandidate) onAccept,
      Future<String?> Function(String reason, bool? compensate)? onCancel}) {
    if (!VoiceCompanion.on) return screen;
    return Stack(fit: StackFit.passthrough, children: [
      screen,
      PositionedDirectional(
        top: 0,
        start: 12,
        end: 12,
        child: SafeArea(child: VoiceCompanionCard(drivers: drivers, onAccept: onAccept, onCancel: onCancel)),
      ),
    ]);
  }

  /// Over every search screen of the booking page (today's, «واحد واحد», the quiet search), kept by the ride: it
  /// is not thrown away when one search screen gives way to another.
  static Widget layer(BuildContext context,
      {required String rideId,
      required ValueListenable<List<NearbyDriverCandidate>> drivers,
      required Future<bool> Function(NearbyDriverCandidate) onAccept,
      required Future<String?> Function(String reason, bool? compensate) onCancel}) {
    return PositionedDirectional(
      key: ValueKey('voice-companion-$rideId'),
      top: MediaQuery.paddingOf(context).top + 64,
      start: 12,
      end: 12,
      child: ValueListenableBuilder<List<NearbyDriverCandidate>>(
        valueListenable: drivers,
        builder: (context, list, _) => VoiceCompanionCard(drivers: list, onAccept: onAccept, onCancel: onCancel),
      ),
    );
  }

  @override
  State<VoiceCompanionCard> createState() => _VoiceCompanionCardState();
}

class _VoiceCompanionCardState extends State<VoiceCompanionCard> with WidgetsBindingObserver {
  static const _blue = Color(0xFF1677FF), _navy = Color(0xFF0B2A5B), _muted = Color(0xFF5B6B85);

  final _mouth = VoiceCompanion.mouth();
  final _api = VoiceCompanion.api();
  late final VoiceEars _ears = VoiceCompanion.ears();
  late final Listenable _calls = VoiceCompanion.calls();
  final _typed = TextEditingController();

  _Stage _stage = _Stage.search;
  String _said = VoiceCompanion.lines['cancel_hint']!;
  String? _note; // the server's own words about the fee
  List<NearbyDriverCandidate> _offers = const [];
  List<Map> _reasons = const [];
  Map? _quote;
  bool? _compensate;
  String _read = '';
  Timer? _settle, _intent;
  int _gen = 0, _flow = 0, _misses = 0;
  int? _loopGen; // the listening loop now running
  bool _talking = false, _listening = false, _busy = false, _accepted = false, _closed = false, _cancelled = false;
  bool _front = true, _typing = false;

  bool get _looping => _loopGen != null && _loopGen == _gen;

  bool get _canCancel => widget.onCancel != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _calls.addListener(_onCall);
    final asked = VoiceCompanion.takeAsked();
    if (asked != null && _canCancel) {
      scheduleMicrotask(() => _startCancel(asked));
    } else {
      _check();
      scheduleMicrotask(_resume);
    }
  }

  @override
  void didUpdateWidget(covariant VoiceCompanionCard old) {
    super.didUpdateWidget(old);
    _check();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _front = state == AppLifecycleState.resumed;
    if (_front) {
      _resume();
    } else {
      _quiet();
    }
  }

  /// a call: the microphone is the call's; it listens again after
  void _onCall() {
    if (VoiceCompanion.inCall()) {
      _quiet();
    } else {
      _resume();
    }
  }

  String _key(List<NearbyDriverCandidate> o) => o.map((d) => '${d.driverId}:${d.counterOffer}').join(',');

  void _check() {
    if (_busy || _closed || _stage != _Stage.search) return;
    final offers = VoiceCompanion.offersOf(widget.drivers);
    if (offers.isEmpty || _key(offers) == _read) return;
    _settle?.cancel();
    _settle = Timer(widget.wait, _announce);
  }

  static String _money(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  void _show(String said) {
    if (mounted) setState(() => _said = said);
  }

  // ---------------------------------------------------------------- the ears

  /// stops whatever listens now (the loop, a question's answer)
  void _quiet() {
    _gen++;
    _intent?.cancel();
    if (_listening) {
      _listening = false;
      unawaited(_ears.cancel().catchError((Object _) {}));
      if (mounted) setState(() {});
    }
  }

  /// On an iPhone the card listens the whole search for «نلغي» (and an offer's answer), one quiet session after
  /// another; elsewhere after its questions and on the microphone button.
  void _resume() {
    if (!mounted || _closed || _busy || _stage != _Stage.search || _looping || _talking) return;
    if (!_front || VoiceCompanion.inCall() || !VoiceCompanion.listensAlways()) return;
    unawaited(_loop());
  }

  Future<void> _loop() async {
    final gen = ++_gen;
    _loopGen = gen;
    var quick = 0;
    try {
      if (!await _ears.warm()) return; // never the phone's question from here
      while (mounted && gen == _gen && _stage == _Stage.search && !_busy && !_closed && !VoiceCompanion.inCall()) {
        var long = false;
        final timer = Timer(const Duration(milliseconds: 1500), () => long = true);
        var heard = '';
        final words = await _hear(gen, VoiceListen.wake, onWords: (w) {
          heard = w;
          // «نلغي» as he says it: acted on once his words stay still a moment («ما نبيش… نلغي» is not a cancel)
          _intent?.cancel();
          if (VoiceCancel.wants(w)) {
            _intent = Timer(const Duration(milliseconds: 700), () {
              if (gen == _gen && VoiceCancel.wants(heard)) unawaited(_ears.stop());
            });
          }
        });
        timer.cancel();
        _intent?.cancel();
        if (!mounted || gen != _gen) return;
        if (_canCancel && VoiceCancel.wants(words)) {
          unawaited(_startCancel(words));
          return;
        }
        if (_offers.isNotEmpty && VoiceCompanion.pick(words, _offers) != null) {
          unawaited(_answer(words));
          return;
        }
        quick = long || words.isNotEmpty ? 0 : quick + 1;
        final wait = VoiceHomeEntry.retryAfter(quick);
        if (wait > Duration.zero) await Future<void>.delayed(wait);
      }
    } finally {
      if (_loopGen == gen) _loopGen = null;
    }
  }

  /// one sentence (or one quiet session); '' when nothing was heard or it was stopped
  Future<String> _hear(int gen, VoiceListen mode, {void Function(String words)? onWords}) async {
    if (mounted) setState(() => _listening = true);
    var words = '';
    try {
      words = await _ears.listen(mode: mode, onWords: onWords ?? (_) {});
    } catch (_) {}
    if (gen == _gen && mounted) setState(() => _listening = false);
    return gen == _gen ? words.trim() : '';
  }

  /// the answer to what the card just asked, once its words are said ('' for silence); null when a tap, his
  /// typing or the microphone button took over
  Future<String?> _ask(String key) async {
    final gen = ++_gen;
    _show(VoiceCompanion.lines[key]!);
    final r = await VoiceCompanion.line(key).timeout(const Duration(seconds: 3), onTimeout: () => null);
    if (!mounted || gen != _gen) return null;
    if (r != null) await _speak(r);
    if (!mounted || gen != _gen || !await _ears.ready()) return null;
    if (!mounted || gen != _gen) return null;
    final words = await _hear(gen, VoiceListen.sentence);
    return gen == _gen ? words : null;
  }

  // ---------------------------------------------------------------- the offers

  Future<void> _announce() async {
    final offers = VoiceCompanion.offersOf(widget.drivers);
    if (!mounted || offers.isEmpty || _busy || _stage != _Stage.search) return;
    _read = _key(offers);
    _offers = offers;
    _quiet();
    final gen = _gen;
    final r = await _api.said('offers', items: [for (final d in offers) {'price': d.counterOffer, 'km': d.distance.isFinite ? d.distance / 1000 : 0}]);
    if (!mounted || _read != _key(offers) || gen != _gen || _stage != _Stage.search) return;
    _show(r?.say ??
        (offers.length == 1
            ? 'في كابتن عرض عليك ${_money(offers.first.counterOffer!)}. تحب تقبله؟'
            : 'وصلوك ${offers.length} عروض. قول «الأول» ولا «الثاني»${offers.length > 2 ? ' ولا «الثالث»' : ''}.'));
    if (r != null) await _speak(r);
    if (mounted && !_busy && gen == _gen) await _listen();
  }

  Future<void> _speak(VoiceReply r) async {
    if (mounted) setState(() => _talking = true);
    try {
      await VoiceCompanion._play(_mouth, r);
    } finally {
      if (mounted) setState(() => _talking = false);
    }
  }

  /// after the offers are read, or the microphone button: one sentence
  Future<void> _listen() async {
    if (_listening && !_looping) return;
    _quiet();
    final gen = _gen;
    if (!await _ears.ready() || !mounted || gen != _gen) return;
    final words = await _hear(gen, VoiceListen.sentence);
    if (!mounted || gen != _gen) return;
    if (words.isNotEmpty) return _answer(words);
    _resume();
  }

  Future<void> _answer(String words) async {
    if (_canCancel && VoiceCancel.wants(words)) return _startCancel(words);
    final i = VoiceCompanion.pick(words, _offers);
    if (i == null) {
      _show(_offers.isEmpty
          ? VoiceCompanion.lines['cancel_hint']!
          : VoiceChoice.refused(words)
              ? 'تمام، نستنوا عروض تانية.'
              : (_offers.length == 1 ? 'قول «اقبل» ولا «لا».' : 'قول «الأول» ولا «الثاني»${_offers.length > 2 ? ' ولا «الثالث»' : ''}، ولا «الأرخص».'));
      _resume();
      return;
    }
    final d = _offers[i];
    _quiet();
    setState(() {
      _busy = true;
      _said = 'نقبلوا العرض…';
    });
    final ok = await widget.onAccept(d);
    if (!mounted) {
      if (ok) unawaited(VoiceCompanion.coming(d.etaMinutes));
      return;
    }
    if (ok) {
      _accepted = true;
      setState(() => _said = 'الكابتن في طريقه ليك. جهّز روحك.');
      unawaited(VoiceCompanion.coming(d.etaMinutes));
    } else {
      setState(() {
        _busy = false;
        _said = 'العرض هذا ما عادش متاح. نستنوا عرض تاني.';
      });
      _resume();
    }
  }

  // ---------------------------------------------------------------- «نبي نلغي»

  /// He asked to cancel: the fee first when the server says there is one, then his reason, then the app's own
  /// cancel. The reason may already be in what he said («نبي نلغي، حطيت المكان غلط»).
  Future<void> _startCancel(String words) async {
    final ride = VoiceCompanion.rideId();
    if (!_canCancel || _busy || _closed || ride == null || _stage != _Stage.search) return;
    _quiet();
    _settle?.cancel();
    final flow = ++_flow;
    setState(() {
      _stage = _Stage.reason;
      _said = 'باهي.';
      _note = null;
      _misses = 0;
      _compensate = null;
    });
    // the fee, the reasons and the first question's clip, all at once
    final quote = VoiceCompanion.quote(ride).catchError((Object _) => null);
    final reasons = VoiceCompanion.reasons().catchError((Object _) => <Map>[]);
    unawaited(VoiceCompanion.line('cancel_why'));
    final q = await quote;
    final list = await reasons;
    if (!mounted || flow != _flow || _closed) return;
    setState(() {
      _quote = q;
      _reasons = list;
    });
    final early = VoiceCancel.reason(words, _reasons, loose: false, gists: false);
    if (q != null) {
      setState(() {
        _stage = _Stage.fee;
        _note = [q['title'], q['message']].where((v) => v != null && '$v'.trim().isNotEmpty).join('\n');
      });
      bool? yes;
      for (final key in const ['cancel_fee', 'cancel_sure']) {
        final heard = await _ask(key);
        if (!mounted || flow != _flow || heard == null) return; // a button took over
        yes = heard.isEmpty ? null : VoiceCancel.confirms(heard);
        if (yes != null) break;
      }
      if (yes == null) return _keep(unheard: true);
      if (!yes) return _keep();
      _compensate = _feeYes == 'pay';
    }
    if (early != null && !early.asks) return _cancel(early);
    return _askReason(flow);
  }

  /// what a spoken yes to the fee means: the fee paid when it must be, else the free cancel the server offers
  String get _feeYes => _quote?['mandatory'] == true || _quote?['free_label'] == null ? 'pay' : 'free';

  /// the fee's buttons
  void _feeTap(String choice) {
    if (_stage != _Stage.fee) return;
    _quiet();
    unawaited(_mouth.stop().catchError((Object _) {}));
    final flow = ++_flow;
    if (choice == 'wait') {
      unawaited(_keep());
      return;
    }
    _compensate = choice == 'pay';
    unawaited(_askReason(flow));
  }

  /// «علاش تبي تلغي؟»: his words, a reason tapped or typed; silence twice keeps the ride (it may never have been him)
  Future<void> _askReason(int flow, {String key = 'cancel_why'}) async {
    if (!mounted || flow != _flow) return;
    setState(() {
      if (_stage != _Stage.ownWords) _stage = _Stage.reason;
      _note = null;
    });
    while (mounted && flow == _flow) {
      final words = await _ask(key);
      if (!mounted || flow != _flow || words == null) return; // a tap, his typing or the microphone took over
      if (words.isEmpty) {
        if (++_misses >= 2) return _keep(unheard: true);
        key = 'cancel_say';
        continue;
      }
      if (_takeReason(words)) return;
      key = 'cancel_say';
    }
  }

  /// his spoken answer to the reason question: true when it settled it (cancelled or kept)
  bool _takeReason(String words) {
    if (VoiceCancel.keeps(words)) {
      unawaited(_keep());
      return true;
    }
    if (_stage == _Stage.ownWords) {
      unawaited(_cancel(VoiceCancelReason(VoiceCancel.other, text: words)));
      return true;
    }
    final r = VoiceCancel.reason(words, _reasons)!;
    if (!r.asks) {
      unawaited(_cancel(r));
      return true;
    }
    setState(() => _stage = _Stage.ownWords); // «سبب آخر»: his own words next
    return false;
  }

  /// the microphone button: what he says answers what is on the card now
  Future<void> _mic() async {
    if (_listening && !_looping) return _ears.stop();
    if (_stage == _Stage.search) return _listen();
    _quiet();
    unawaited(_mouth.stop().catchError((Object _) {}));
    final flow = ++_flow;
    final gen = _gen;
    if (!await _ears.ready() || !mounted || gen != _gen) return;
    final words = await _hear(gen, VoiceListen.sentence);
    if (!mounted || gen != _gen || flow != _flow || words.isEmpty) return;
    if (_stage == _Stage.fee) {
      final yes = VoiceCancel.confirms(words);
      if (yes != null) _feeTap(yes ? _feeYes : 'wait');
      return;
    }
    if (!_takeReason(words)) unawaited(_askReason(++_flow, key: 'cancel_say'));
  }

  /// a reason tapped, «سبب آخر» tapped, or his own words typed
  void _tapReason(VoiceCancelReason r) {
    if (_stage != _Stage.reason && _stage != _Stage.ownWords) return;
    _quiet();
    _flow++;
    unawaited(_mouth.stop().catchError((Object _) {}));
    if (r.asks) {
      setState(() {
        _stage = _Stage.ownWords;
        _typing = true;
        _said = VoiceCompanion.lines['cancel_say']!;
      });
      return;
    }
    unawaited(_cancel(r));
  }

  Future<void> _cancel(VoiceCancelReason r) async {
    final cancel = widget.onCancel;
    if (cancel == null || !mounted) return;
    _quiet();
    _flow++;
    setState(() {
      _stage = _Stage.cancelling;
      _note = null;
      _typing = false;
      _said = VoiceCompanion.lines['cancel_doing']!;
    });
    unawaited(VoiceCompanion.line('cancel_done')); // on the phone before the answer comes
    String? result;
    try {
      result = await cancel(r.value, _compensate);
    } catch (_) {
      result = null;
    }
    if (result == 'success' || result == 'logout') {
      _cancelled = true;
      if (result == 'success') {
        unawaited(VoiceCompanion.cancelled());
      } else {
        VoiceCompanion.end();
      }
      _show(VoiceCompanion.lines['cancel_done']!);
      return;
    }
    if (!mounted) return;
    await _back('cancel_failed');
  }

  Future<void> _keep({bool unheard = false}) => _back(unheard ? 'cancel_unheard' : 'cancel_kept');

  /// the search goes on: the line said, then the offers and the listening as before
  Future<void> _back(String key) async {
    _quiet();
    _flow++;
    final gen = _gen;
    setState(() {
      _stage = _Stage.search;
      _note = null;
      _typing = false;
      _quote = null;
      _compensate = null;
      _said = VoiceCompanion.lines[key]!;
    });
    _typed.clear();
    final r = await VoiceCompanion.line(key).timeout(const Duration(seconds: 3), onTimeout: () => null);
    if (!mounted || gen != _gen || _stage != _Stage.search) return;
    if (r != null) await _speak(r);
    if (!mounted || gen != _gen) return;
    _read = ''; // the offers still there are read again
    _check();
    _resume();
  }

  // ---------------------------------------------------------------- the card

  void _close() {
    VoiceCompanion.end();
    _settle?.cancel();
    _quiet();
    unawaited(_mouth.stop().catchError((Object _) {}));
    setState(() => _closed = true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _calls.removeListener(_onCall);
    _settle?.cancel();
    _intent?.cancel();
    _gen++;
    if (_listening) unawaited(_ears.cancel().catchError((Object _) {}));
    _mouth.dispose();
    _typed.dispose();
    if (!_accepted && !_closed && !_cancelled) {
      // the search ended another way: a captain took the fixed price (he still hears he is coming), or it was cancelled
      if (VoiceCompanion.accepted()) {
        unawaited(VoiceCompanion.coming(null));
      } else {
        VoiceCompanion.end();
      }
    }
    super.dispose();
  }

  TextStyle _font(double size, FontWeight weight, Color color, {double height = 1.45}) =>
      GoogleFonts.cairo(fontSize: size, fontWeight: weight, color: color, height: height);

  @override
  Widget build(BuildContext context) {
    if (_closed) return const SizedBox.shrink();
    final asking = _stage == _Stage.reason || _stage == _Stage.ownWords;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .62),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            boxShadow: [BoxShadow(color: _navy.withValues(alpha: .14), blurRadius: 26, offset: const Offset(0, 10))],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: Material(
                key: const Key('voice-companion'),
                type: MaterialType.transparency,
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .80),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: Colors.white.withValues(alpha: .75)),
                  ),
                  padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 6, 10),
                  child: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        VoiceMascot(talking: _talking, size: 44),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(_said, key: const Key('voice-companion-text'), style: _font(14, FontWeight.w700, _navy, height: 1.4)),
                        ),
                        if (!_busy && _stage != _Stage.cancelling)
                          IconButton(
                            key: const Key('voice-companion-mic'),
                            tooltip: _listening ? 'نسمع فيك' : 'احكي',
                            onPressed: () => unawaited(_mic()),
                            icon: Icon(_listening ? Icons.graphic_eq_rounded : Icons.mic_rounded, color: _blue),
                          ),
                        IconButton(
                          key: const Key('voice-companion-close'),
                          tooltip: 'سكّر',
                          onPressed: _close,
                          icon: const Icon(Icons.close, size: 20, color: _muted),
                        ),
                      ]),
                      if (_stage == _Stage.fee) ..._fee(),
                      if (asking) ..._reasonList(),
                      if (_stage == _Stage.cancelling)
                        const Padding(
                          padding: EdgeInsets.only(top: 8, bottom: 4),
                          child: LinearProgressIndicator(minHeight: 3, color: _blue, backgroundColor: Color(0x221677FF)),
                        ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _button(String text, VoidCallback onTap, {Key? key, bool primary = false, bool danger = false}) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: SizedBox(
          height: 46,
          child: primary
              ? FilledButton(
                  key: key,
                  style: FilledButton.styleFrom(
                    backgroundColor: danger ? const Color(0xFFD92D20) : _blue,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: onTap,
                  child: Text(text, style: _font(14.5, FontWeight.w800, Colors.white, height: 1.2)),
                )
              : OutlinedButton(
                  key: key,
                  style: OutlinedButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: .7),
                    side: const BorderSide(color: Color(0xFFDCE7F7)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: onTap,
                  child: Text(text, style: _font(14, FontWeight.w700, _navy, height: 1.2)),
                ),
        ),
      );

  List<Widget> _fee() {
    final q = _quote ?? const {};
    final mandatory = q['mandatory'] == true;
    return [
      if ((_note ?? '').isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(_note!, key: const Key('voice-cancel-fee'), style: _font(13, FontWeight.w600, _muted, height: 1.6)),
        ),
      _button('${q['pay_label'] ?? 'كمّل الإلغاء'}', () => _feeTap('pay'), key: const Key('voice-cancel-pay'), primary: true, danger: mandatory),
      if (!mandatory && q['free_label'] != null) _button('${q['free_label']}', () => _feeTap('free'), key: const Key('voice-cancel-free')),
      _button('${q['wait_label'] ?? 'خليها، نستنى الكابتن'}', () => _feeTap('wait'), key: const Key('voice-cancel-wait')),
    ];
  }

  List<Widget> _reasonList() {
    Widget chip(String label, VoiceCancelReason r, {Key? key}) => ActionChip(
          key: key,
          label: Text(label, style: _font(13, FontWeight.w700, _navy, height: 1.2)),
          backgroundColor: Colors.white.withValues(alpha: .85),
          side: const BorderSide(color: Color(0xFFDCE7F7)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          onPressed: () => _tapReason(r),
        );
    final typing = _typing || _stage == _Stage.ownWords;
    return [
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final r in _reasons) chip('${r['reason'] ?? ''}', VoiceCancelReason('${r['id']}'), key: ValueKey('voice-cancel-reason-${r['id']}')),
        chip('سبب آخر', const VoiceCancelReason(VoiceCancel.other, asks: true), key: const Key('voice-cancel-other')),
      ]),
      if (typing)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: TextField(
            key: const Key('voice-cancel-text'),
            controller: _typed,
            autofocus: _typing,
            maxLength: 200,
            textInputAction: TextInputAction.send,
            onTap: _quiet,
            onSubmitted: (v) => _tapReason(VoiceCancelReason(VoiceCancel.other, text: v)),
            style: _font(14, FontWeight.w600, _navy),
            decoration: InputDecoration(
              hintText: 'اكتب السبب…',
              counterText: '',
              filled: true,
              fillColor: Colors.white.withValues(alpha: .9),
              suffixIcon: IconButton(
                key: const Key('voice-cancel-send'),
                icon: const Icon(Icons.send_rounded, color: _blue),
                onPressed: () => _tapReason(VoiceCancelReason(VoiceCancel.other, text: _typed.text)),
              ),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFDCE7F7))),
            ),
          ),
        ),
      _button('خليها، نكملوا ندوروا', () {
        _quiet();
        unawaited(_mouth.stop().catchError((Object _) {}));
        unawaited(_keep());
      }, key: const Key('voice-cancel-keep')),
    ];
  }
}
