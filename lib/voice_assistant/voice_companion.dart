import 'dart:async';

import 'package:flutter/material.dart';

import '../functions/functions.dart' show userRequestData;
import '../pages/onTripPage/booking_confirmation/searching/nearby_driver_selection.dart';
import 'voice_assistant_api.dart';
import 'voice_ears.dart';
import 'voice_mascot.dart';
import 'voice_mouth.dart';

/// «احكي مع تاكسيستا» stays with him while captains are searched (owner 2026-12-17): it reads the captains' offers
/// («في كابتن عرض عليك بـ13، يبعد 2 كم. تحب تقبله؟»), accepts the one he says, then «الكابتن في طريقه ليك… جهّز روحك».
class VoiceCompanion {
  VoiceCompanion._();

  static DateTime? _since;

  /// a ride booked by voice: the search screen shows the assistant
  static void start() => _since = DateTime.now();
  static void end() => _since = null;
  static bool get on => _since != null && DateTime.now().difference(_since!) < const Duration(minutes: 15);

  static VoiceAssistantApi Function() api = VoiceAssistantApi.new;
  static VoiceMouth Function() mouth = ClipMouth.new;
  static VoiceEars Function() ears = () => PhoneEars.shared;

  /// a captain took the ride (a fixed price: no offer to read)
  static bool Function() accepted = () => userRequestData['accepted_at'] != null;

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

/// Booked by voice: the price screen is never seen; this covers it until the search screen comes up.
class VoiceBookingCover extends StatelessWidget {
  const VoiceBookingCover({super.key});

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      key: const Key('voice-booking-cover'),
      color: Theme.of(context).scaffoldBackgroundColor,
      child: const Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          VoiceMascot(talking: false, happy: true, size: 120),
          SizedBox(height: 16),
          Text('نبحثولك عن كابتن…', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }
}

/// The assistant on the search screen of a ride booked by voice.
class VoiceCompanionCard extends StatefulWidget {
  const VoiceCompanionCard({super.key, required this.drivers, required this.onAccept, this.wait = const Duration(milliseconds: 2500)});

  final List<NearbyDriverCandidate> drivers;
  final Future<bool> Function(NearbyDriverCandidate driver) onAccept;

  /// offers settle a moment before they are read (several often come together)
  final Duration wait;

  /// over the search screen while [VoiceCompanion.on]
  static Widget over(Widget screen, {required List<NearbyDriverCandidate> drivers, required Future<bool> Function(NearbyDriverCandidate) onAccept}) {
    if (!VoiceCompanion.on) return screen;
    return Stack(fit: StackFit.passthrough, children: [
      screen,
      PositionedDirectional(
        top: 0,
        start: 12,
        end: 12,
        child: SafeArea(child: VoiceCompanionCard(drivers: drivers, onAccept: onAccept)),
      ),
    ]);
  }

  @override
  State<VoiceCompanionCard> createState() => _VoiceCompanionCardState();
}

class _VoiceCompanionCardState extends State<VoiceCompanionCard> {
  final _mouth = VoiceCompanion.mouth();
  final _api = VoiceCompanion.api();
  String _said = 'نبحثولك عن كابتن… أول ما يوصلك عرض نقولهولك.';
  List<NearbyDriverCandidate> _offers = const [];
  String _read = '';
  Timer? _settle;
  bool _talking = false, _listening = false, _busy = false, _accepted = false, _closed = false;

  @override
  void initState() {
    super.initState();
    _check();
  }

  @override
  void didUpdateWidget(covariant VoiceCompanionCard old) {
    super.didUpdateWidget(old);
    _check();
  }

  String _key(List<NearbyDriverCandidate> o) => o.map((d) => '${d.driverId}:${d.counterOffer}').join(',');

  void _check() {
    if (_busy || _closed) return;
    final offers = VoiceCompanion.offersOf(widget.drivers);
    if (offers.isEmpty || _key(offers) == _read) return;
    _settle?.cancel();
    _settle = Timer(widget.wait, _announce);
  }

  static String _money(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  Future<void> _announce() async {
    final offers = VoiceCompanion.offersOf(widget.drivers);
    if (!mounted || offers.isEmpty || _busy) return;
    _read = _key(offers);
    _offers = offers;
    await _stopEars();
    final r = await _api.said('offers', items: [for (final d in offers) {'price': d.counterOffer, 'km': d.distance.isFinite ? d.distance / 1000 : 0}]);
    if (!mounted || _read != _key(offers)) return;
    setState(() => _said = r?.say ??
        (offers.length == 1
            ? 'في كابتن عرض عليك ${_money(offers.first.counterOffer!)}. تحب تقبله؟'
            : 'وصلوك ${offers.length} عروض. قول «الأول» ولا «الثاني»${offers.length > 2 ? ' ولا «الثالث»' : ''}.'));
    if (r != null) await _speak(r);
    if (mounted && !_busy) await _listen();
  }

  Future<void> _speak(VoiceReply r) async {
    setState(() => _talking = true);
    try {
      await VoiceCompanion._play(_mouth, r);
    } finally {
      if (mounted) setState(() => _talking = false);
    }
  }

  Future<void> _listen() async {
    final ears = VoiceCompanion.ears();
    if (_offers.isEmpty || _listening || !await ears.ready() || !mounted) return;
    setState(() => _listening = true);
    String words = '';
    try {
      words = await ears.listen(onWords: (_) {});
    } catch (_) {}
    if (!mounted) return;
    setState(() => _listening = false);
    if (words.trim().isNotEmpty) await _answer(words);
  }

  Future<void> _answer(String words) async {
    final i = VoiceCompanion.pick(words, _offers);
    if (i == null) {
      setState(() => _said = VoiceChoice.refused(words)
          ? 'تمام، نستنوا عروض تانية.'
          : (_offers.length == 1 ? 'قول «اقبل» ولا «لا».' : 'قول «الأول» ولا «الثاني»${_offers.length > 2 ? ' ولا «الثالث»' : ''}، ولا «الأرخص».'));
      return;
    }
    final d = _offers[i];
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
    }
  }

  Future<void> _stopEars() async {
    if (_listening) {
      _listening = false;
      await VoiceCompanion.ears().cancel().catchError((Object _) {});
    }
  }

  void _close() {
    VoiceCompanion.end();
    _settle?.cancel();
    unawaited(_stopEars());
    unawaited(_mouth.stop().catchError((Object _) {}));
    setState(() => _closed = true);
  }

  @override
  void dispose() {
    _settle?.cancel();
    if (_listening) unawaited(VoiceCompanion.ears().cancel().catchError((Object _) {}));
    _mouth.dispose();
    if (!_accepted && !_closed) {
      // the search ended another way: a captain took the fixed price (he still hears he is coming), or it was cancelled
      if (VoiceCompanion.accepted()) {
        unawaited(VoiceCompanion.coming(null));
      } else {
        VoiceCompanion.end();
      }
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_closed) return const SizedBox.shrink();
    final blue = Theme.of(context).colorScheme.primary;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Material(
        key: const Key('voice-companion'),
        elevation: 6,
        borderRadius: BorderRadius.circular(18),
        color: Theme.of(context).cardColor,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(10, 8, 4, 8),
          child: Row(children: [
            VoiceMascot(talking: _talking, size: 44),
            const SizedBox(width: 8),
            Expanded(child: Text(_said, key: const Key('voice-companion-text'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
            if (_offers.isNotEmpty && !_busy)
              IconButton(
                key: const Key('voice-companion-mic'),
                onPressed: _listening ? null : _listen,
                icon: Icon(_listening ? Icons.stop_rounded : Icons.mic_rounded, color: blue),
              ),
            IconButton(key: const Key('voice-companion-close'), onPressed: _close, icon: const Icon(Icons.close, size: 20)),
          ]),
        ),
      ),
    );
  }
}
