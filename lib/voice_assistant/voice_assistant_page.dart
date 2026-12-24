import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../jibli/jibli_order_page.dart';
import '../navigation/guarded_navigation.dart';
import '../pages/onTripPage/place_on_map.dart';
import '../pages/onTripPage/trip_place.dart';
import 'voice_apps.dart';
import 'voice_assistant_api.dart';
import 'voice_blind.dart';
import 'voice_booking.dart';
import 'voice_cancel.dart';
import 'voice_companion.dart';
import 'voice_ears.dart';
import 'voice_strong_ears.dart';
import 'voice_finder.dart';
import 'voice_jibli.dart';
import 'voice_mascot.dart';
import 'voice_mouth.dart';
import 'voice_session.dart';
import 'voice_route_map.dart';
import 'voice_wake.dart';

/// «احكي مع تاكسيستا» (owner 2026-12-13/14): the captain asks where the rider goes; the rider answers by voice
/// (or types); the captain reads the order back in his own voice, and on «نأكدوا» the app's own booking opens
/// filled. It hears at once: the microphone is open the moment the page is, and the greeting is said aloud
/// only to a rider who stays silent. Made to be used without looking: the clip is the answer, the buttons are
/// big and named for the screen reader, and a line that has no clip is read by the screen reader instead
/// (with a screen reader on, the greeting comes first and the microphone after it).
class VoiceAssistantPage extends StatefulWidget {
  const VoiceAssistantPage(
      {super.key, required this.here, required this.near, this.first, this.fast, this.api, this.ears, this.mouth, this.find, this.onDone, this.quiet});

  /// the phone's own position (null: not known; the assistant then asks «وين نجيك؟»)
  final LatLng? here;

  /// where the place search looks: his position, else the map's centre
  final LatLng near;

  /// a sentence that began on the home screen after «يا تاكسيستا»
  final VoiceHandOver? first;

  /// the microphone opens with the page (null: yes, unless a screen reader is on)
  final bool? fast;

  // tests give their own
  final VoiceAssistantApi? api;
  final VoiceEars? ears;
  final VoiceMouth? mouth;
  final Future<VoiceFound?> Function(String query)? find;
  final void Function(BuildContext context, VoiceOrder order)? onDone;
  final Duration Function(String text)? quiet;

  static Future<void> open(BuildContext context, {required LatLng? here, required LatLng near, VoiceHandOver? first}) =>
      guardedPush(context, MaterialPageRoute(builder: (_) => VoiceAssistantPage(here: here, near: near, first: first)));

  /// «جيب لي» by voice: the order placed by the talk opens on its own page, the talk closes (tests replace it)
  static void Function(BuildContext context, int orderId) openJibli = (context, id) => unawaited(JibliOrderPage.open(context, id, fresh: true));

  /// «حدّد مكان الحوش» during «جيب لي» (owner 2026-12-19): the app's own place picker on the map (null: he went back)
  static Future<VoiceFound?> Function(BuildContext context, LatLng center) pickPlace = (context, center) async {
    final p = await placeOnMap(context, center: center, role: TripPointRole.destination);
    return p == null ? null : VoiceFound(name: '', address: p.address, lat: p.lat, lng: p.lng);
  };

  @override
  State<VoiceAssistantPage> createState() => _VoiceAssistantPageState();
}

class _VoiceAssistantPageState extends State<VoiceAssistantPage> with SingleTickerProviderStateMixin {
  static const _navy = Color(0xFF0B2A5B);
  static const _blue = Color(0xFF1677FF);
  static const _gold = Color(0xFFF5B301);
  static const _sky = Color(0xFFF3F8FF);
  static const _muted = Color(0xFF5B6B85);
  static const _line = Color(0xFFDCE7F7);

  late final VoiceSession _session;
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  final _text = TextEditingController();
  final _textFocus = FocusNode();
  bool _typing = false;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _session = VoiceSession(
      api: widget.api ?? VoiceAssistantApi(),
      ears: widget.ears ?? StrongEars.shared,
      mouth: widget.mouth ?? ClipMouth(),
      find: widget.find ?? (query) => VoiceFinder.find(query, widget.near),
      here: () => widget.here,
      onDone: _done,
      // after the yes: the prices, then his word books it (owner 2026-12-15)
      quote: (order) => VoiceBooking.quote(order),
      favourite: (order) => VoiceBooking.favourite(order),
      onBook: (order, choice, fav) {
        if (mounted) VoiceBooking.book(context, order, choice, fav: fav);
      },
      carry: (line) => unawaited(VoiceCompanion.carry(line)),
      // «نبي نلغي» while a search runs: its screen opens with the assistant, which asks the fee and the reason
      onCancelSearch: (words) {
        if (!mounted || !VoiceCompanion.searching() || !VoiceCancel.wants(words)) return false;
        VoiceCompanion.start(cancel: words);
        VoiceBooking.openBooking(context);
        return true;
      },
      onApp: (app) {
        if (mounted) VoiceApps.open(context, app);
      },
      // «راهم يجيبولك طلبك»: the «جيب لي» order placed by voice opens on its own page (owner 2026-12-19)
      onJibli: (id) {
        if (mounted) VoiceAssistantPage.openJibli(context, id);
      },
      announce: _announce,
      quiet: widget.quiet ?? _quiet,
      // a tick he can feel when the microphone opens (a sound would be heard by the microphone itself)
      cue: () => unawaited(HapticFeedback.mediumImpact()),
      // the goodbye was said: the page closes, the home listens for the call again
      onBye: () => Future<void>.delayed(const Duration(milliseconds: 1200), () {
        if (mounted && _session.phase == VoicePhase.idle) unawaited(Navigator.of(context).maybePop());
      }),
    );
    unawaited(VoiceWake.load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // a screen reader talks when the page opens: an open microphone would take its voice for the rider's
    // «وضع الكفيف» too: the hello first, it says what he can ask
    final fast = widget.fast ?? !(MediaQuery.accessibleNavigationOf(context) || VoiceBlind.on.value);
    unawaited(_session.start(fast: fast, first: widget.first));
    _session.addListener(_changed);
  }

  void _changed() {
    if (!mounted) return;
    final listening = _session.phase == VoicePhase.listening;
    if (listening && !_pulse.isAnimating && !(MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      _pulse.repeat(reverse: true);
    } else if (!listening && _pulse.isAnimating) {
      _pulse
        ..stop()
        ..value = 0;
    }
    // no microphone: the keyboard is the way
    if (_session.micOk == false && !_typing) _typing = true;
    setState(() {});
  }

  /// a line with no clip: the screen reader says it
  void _announce(String text) {
    if (!mounted || text.trim().isEmpty) return;
    unawaited(SemanticsService.sendAnnouncement(View.of(context), text, TextDirection.rtl));
  }

  /// with a screen reader on, the microphone waits until the line has been read (it would hear it)
  Duration _quiet(String text) {
    if (!mounted) return Duration.zero;
    if (!MediaQuery.accessibleNavigationOf(context)) return const Duration(milliseconds: 350);
    return Duration(milliseconds: (text.length * 75).clamp(1500, 7000));
  }

  Future<void> _done(VoiceOrder order) async {
    if (!mounted) return;
    final custom = widget.onDone;
    if (custom != null) {
      custom(context, order);
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    final nav = Navigator.of(context);
    final opened = await VoiceBooking.open(context, order);
    if (opened) return;
    messenger?.showSnackBar(const SnackBar(content: Text('ما قدرناش نفتحوا الصفحة توا. اطلب مشوارك من الخريطة.', textDirection: TextDirection.rtl)));
    if (nav.mounted) nav.maybePop();
  }

  void _send() {
    final words = _text.text.trim();
    if (words.isEmpty) return;
    _text.clear();
    unawaited(_session.type(words));
  }

  /// «اسمعني لما نقول يا تاكسيستا»: on only after he reads what it means and the phone allows the microphone
  Future<void> _setWake(bool on) async {
    if (!on) return VoiceWake.set(false);
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: Text('نسمعك لما تقول «يا تاكسيستا»؟', style: _font(18, FontWeight.w800, _navy, height: 1.3)),
          content: Text(
            'لما تفعّلها، المايك يبقى يسمع والتطبيق مفتوح قدامك على الصفحة الرئيسية بس. أول ما تقول «يا تاكسيستا» ولا «نبي تاكسي» نفتحولك على طول.\n\n'
            'يوقف بروحه لما تطلع من التطبيق، وفي المكالمات والتسجيل. وتقدر تسكّرها من هنا في أي وقت.',
            style: _font(15, FontWeight.w500, _muted, height: 1.6),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          actions: [
            TextButton(
              key: const ValueKey('voice-wake-later'),
              style: TextButton.styleFrom(minimumSize: const Size(88, 48)),
              onPressed: () => Navigator.of(context).pop(false),
              child: Text('مش توا', style: _font(15, FontWeight.w700, _muted, height: 1.2)),
            ),
            FilledButton(
              key: const ValueKey('voice-wake-accept'),
              style: FilledButton.styleFrom(
                  backgroundColor: _blue, minimumSize: const Size(110, 48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text('فعّلها', style: _font(15, FontWeight.w800, Colors.white, height: 1.2)),
            ),
          ],
        ),
      ),
    );
    if (yes != true) return VoiceWake.set(false);
    final allowed = await _session.ears.ready();
    await VoiceWake.set(allowed);
    if (!allowed && mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text(VoiceSession.noMic, textDirection: TextDirection.rtl)));
    }
  }

  void _toggleTyping() {
    setState(() => _typing = !_typing);
    if (_typing) {
      _textFocus.requestFocus();
    } else {
      _textFocus.unfocus();
    }
  }

  @override
  void dispose() {
    _session
      ..removeListener(_changed)
      ..dispose();
    _pulse.dispose();
    _text.dispose();
    _textFocus.dispose();
    super.dispose();
  }

  TextStyle _font(double size, FontWeight weight, Color color, {double height = 1.45}) =>
      GoogleFonts.cairo(fontSize: size, fontWeight: weight, color: color, height: height);

  @override
  Widget build(BuildContext context) {
    final s = _session;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: _sky,
        body: SafeArea(
          bottom: false, // the buttons' panel runs to the edge and keeps its own room for the home bar
          child: Column(children: [
            _top(),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Column(children: [
                  _face(s),
                  const SizedBox(height: 14),
                  _saying(s),
                  if (s.note != null) ...[const SizedBox(height: 10), _note(s.note!)],
                  if (s.jibli != null) ...[
                    const SizedBox(height: 12),
                    VoiceJibliPanel(view: s.jibli!, onPick: (type, id) => unawaited(s.pick(type, id)), enabled: !s.busy),
                  ],
                  if (!s.order.empty) ...[const SizedBox(height: 12), VoiceRouteMap(order: s.order, captain: s.stage == 'fav' ? s.fav : null), const SizedBox(height: 10), _orderCard(s.order)],
                  if (s.heard.isNotEmpty) ...[const SizedBox(height: 12), _heard(s.heard)],
                  // his switch for the call from the home; the read-back stays alone on the page
                  if (VoiceWake.supported() && !s.closed && s.order.empty && s.jibli == null) ...[const SizedBox(height: 14), _wakeCard()],
                ]),
              ),
            ),
            _bottom(s),
          ]),
        ),
      ),
    );
  }

  Widget _top() => Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
        child: Row(children: [
          IconButton(
            key: const ValueKey('voice-close'),
            tooltip: 'سكّر',
            iconSize: 28,
            constraints: const BoxConstraints(minWidth: 52, minHeight: 52),
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.close_rounded, color: _navy),
          ),
          Expanded(
            child: Semantics(
              header: true,
              child: Text('احكي مع تاكسيستا', textAlign: TextAlign.center, style: _font(17, FontWeight.w800, _navy, height: 1.2)),
            ),
          ),
          const SizedBox(width: 52),
        ]),
      );

  Widget _face(VoiceSession s) {
    final ring = switch (s.phase) {
      VoicePhase.listening => _blue,
      VoicePhase.speaking => _gold,
      VoicePhase.done => const Color(0xFF16A34A),
      _ => _line,
    };
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, child) => Container(
        padding: EdgeInsets.all(6 + 6 * _pulse.value),
        decoration: BoxDecoration(shape: BoxShape.circle, color: ring.withValues(alpha: s.phase == VoicePhase.listening ? .18 + .14 * _pulse.value : .0)),
        child: child,
      ),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white, border: Border.all(color: ring, width: 3)),
        // smaller once the order is on screen: the places and the two buttons need the room
        child: VoiceMascot(talking: s.talking, happy: s.phase == VoicePhase.done, size: s.order.empty && s.jibli == null ? 176 : 128),
      ),
    );
  }

  /// the assistant's line (the clip says the same words)
  Widget _saying(VoiceSession s) {
    final waiting = s.phase == VoicePhase.starting;
    final failed = s.phase == VoicePhase.failed;
    return Container(
      key: const ValueKey('voice-say'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: failed ? const Color(0xFFF3C7C7) : _line),
        boxShadow: [BoxShadow(color: _navy.withValues(alpha: .06), blurRadius: 18, offset: const Offset(0, 6))],
      ),
      child: waiting
          ? Semantics(
              label: 'لحظة، تاكسيستا جاي',
              child: const Center(child: SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3, color: _blue))),
            )
          : Column(children: [
              Text(s.say, textAlign: TextAlign.center, style: _font(20, FontWeight.w700, failed ? const Color(0xFFB42318) : _navy)),
              if (failed && !s.closed) ...[
                const SizedBox(height: 12),
                _wideButton('جرّب مرة ثانية', key: const ValueKey('voice-retry'), filled: false, onTap: s.retry, height: 52),
              ],
            ]),
    );
  }

  Widget _note(String text) => Text(text, textAlign: TextAlign.center, style: _font(14.5, FontWeight.w600, _muted));

  /// what he said, as the phone heard it
  Widget _heard(String words) => Semantics(
        label: 'سمعتك تقول: $words',
        excludeSemantics: true,
        child: Container(
          key: const ValueKey('voice-heard'),
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(color: const Color(0xFFE8F1FF), borderRadius: BorderRadius.circular(18)),
          child: Text('«$words»', textAlign: TextAlign.center, style: _font(16, FontWeight.w600, _navy)),
        ),
      );

  /// his own switch for the hands-free call from the home screen (off until he turns it on)
  Widget _wakeCard() => ValueListenableBuilder<bool>(
        valueListenable: VoiceWake.on,
        builder: (context, on, _) => Container(
          key: const ValueKey('voice-wake-card'),
          padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 8, 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            // the first time it is pointed at; after he decided once it is one quiet line among the others
            border: Border.all(color: VoiceWake.asked ? _line : _gold, width: VoiceWake.asked ? 1 : 1.6),
          ),
          child: MergeSemantics(
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('اسمعني لما نقول «${VoiceWake.callWord}»', style: _font(15, FontWeight.w800, _navy, height: 1.35)),
                  const SizedBox(height: 2),
                  Text(
                    on
                        ? 'قول «${VoiceWake.callWord}» ولا «يا كابتن» ولا «نبي تاكسي» والتطبيق مفتوح قدامك، ونفتحولك على طول.'
                        : 'تنادي تاكسيستا بصوتك من الصفحة الرئيسية، بلا ما تضغط على حاجة.',
                    style: _font(12.5, FontWeight.w500, _muted, height: 1.45),
                  ),
                  if (on)
                    TextButton(
                      key: const ValueKey('voice-wake-word'),
                      style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(48, 40), alignment: AlignmentDirectional.centerStart),
                      onPressed: () => unawaited(_editWord()),
                      child: Text('كلمة النداء: «${VoiceWake.callWord}» · غيّرها', style: _font(13, FontWeight.w700, _blue, height: 1.3)),
                    ),
                ]),
              ),
              SizedBox(
                height: 48,
                child: Switch(key: const ValueKey('voice-wake-switch'), value: on, activeTrackColor: _blue, onChanged: (v) => unawaited(_setWake(v))),
              ),
            ]),
          ),
        ),
      );

  /// his own words for the call (owner 2026-12-15): kept on the phone; the usual words keep working
  Future<void> _editWord() async {
    final field = TextEditingController(text: VoiceWake.word.value);
    final saved = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 18, 20, 18 + MediaQuery.of(ctx).viewInsets.bottom + MediaQuery.of(ctx).padding.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('كلمة النداء متاعك', style: _font(17, FontWeight.w800, _navy)),
            const SizedBox(height: 4),
            Text('اكتب الكلمة اللي تحب تناديني بيها، مثلًا «يا صاحبي». «يا تاكسيستا» و«يا كابتن» يخدموا ديما.', style: _font(13, FontWeight.w500, _muted)),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('voice-wake-word-field'),
              controller: field,
              autofocus: true,
              maxLength: VoiceWake.maxWord,
              textInputAction: TextInputAction.done,
              onSubmitted: (v) => Navigator.of(ctx).pop(v),
              decoration: InputDecoration(hintText: 'يا تاكسيستا', border: OutlineInputBorder(borderRadius: BorderRadius.circular(14))),
            ),
            // what his phone wrote for something like the name (owner 2026-12-19: so a call it missed can be told)
            if (VoiceWake.missed.value != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text('آخر حاجة سمعتها تشبه الاسم: «${VoiceWake.missed.value}»',
                    key: const ValueKey('voice-wake-missed'), style: _font(12.5, FontWeight.w500, _muted)),
              ),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: FilledButton(
                  key: const ValueKey('voice-wake-word-save'),
                  style: FilledButton.styleFrom(backgroundColor: _blue, minimumSize: const Size.fromHeight(50)),
                  onPressed: () => Navigator.of(ctx).pop(field.text),
                  child: Text('احفظ', style: _font(15, FontWeight.w800, Colors.white)),
                ),
              ),
              const SizedBox(width: 10),
              TextButton(onPressed: () => Navigator.of(ctx).pop(''), child: Text('رجّع العادية', style: _font(14, FontWeight.w700, _muted))),
            ]),
          ]),
        ),
      ),
    );
    field.dispose();
    if (saved == null) return;
    await VoiceWake.setWord(saved);
    if (mounted) setState(() {});
  }

  static const _services = {'moto': 'موتو', 'tow': 'ساحبة', 'parcel': 'توصيل', 'freight': 'نقل'};

  Widget _orderCard(VoiceOrder o) {
    Widget row(IconData icon, Color color, String label, VoicePlace p) => Semantics(
          label: '$label: ${p.name.isNotEmpty ? p.name : p.address}',
          excludeSemantics: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.only(top: 3), child: Icon(icon, size: 20, color: color)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: _font(12, FontWeight.w600, _muted, height: 1.2)),
                  Text(p.name.isNotEmpty ? p.name : p.address, style: _font(15.5, FontWeight.w700, _navy, height: 1.35)),
                  if (p.name.isNotEmpty && p.address.isNotEmpty && p.address != p.name)
                    Text(p.address, maxLines: 1, overflow: TextOverflow.ellipsis, style: _font(12.5, FontWeight.w500, _muted, height: 1.3)),
                ]),
              ),
            ]),
          ),
        );
    return Container(
      key: const ValueKey('voice-order'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: _line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (_services[o.service] case final name?)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(color: const Color(0xFFFFF6D9), borderRadius: BorderRadius.circular(10)),
              child: Text(name, style: _font(12.5, FontWeight.w700, const Color(0xFF7A5B00), height: 1.3)),
            ),
          ),
        if (o.from case final from?) row(Icons.trip_origin_rounded, _blue, 'من', from),
        for (final stop in o.stops) row(Icons.more_vert_rounded, _muted, 'وقفة', stop),
        if (o.to case final to?) row(Icons.location_on_rounded, const Color(0xFFD92D20), 'إلى', to),
      ]),
    );
  }

  Widget _wideButton(String label, {required Key key, required bool filled, required VoidCallback onTap, String? spoken, double height = 64}) => Semantics(
        button: true,
        label: spoken ?? label,
        excludeSemantics: true,
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: Material(
            color: filled ? _blue : Colors.white,
            borderRadius: BorderRadius.circular(20),
            child: InkWell(
              key: key,
              onTap: onTap,
              borderRadius: BorderRadius.circular(20),
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), border: filled ? null : Border.all(color: _blue, width: 2)),
                child: Text(label, style: _font(19, FontWeight.w800, filled ? Colors.white : _blue, height: 1.2)),
              ),
            ),
          ),
        ),
      );

  Widget _bottom(VoiceSession s) {
    final listening = s.phase == VoicePhase.listening;
    final busy = s.busy;
    final status = switch (s.phase) {
      VoicePhase.listening => 'نسمع فيك…',
      VoicePhase.thinking => s.looking ? 'ندوّر على المكان…' : 'لحظة…',
      VoicePhase.starting => 'لحظة…',
      VoicePhase.done => s.stage == 'jibli_placed' ? 'نفتحولك الطلب…' : (s.say == VoiceSession.booked ? 'نطلبولك…' : 'نفتحولك في السعر…'),
      VoicePhase.failed => '',
      _ => s.micOk == false ? 'اكتب وابعث' : 'اضغط واحكي',
    };
    return Container(
      padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + MediaQuery.paddingOf(context).bottom),
      decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          boxShadow: [BoxShadow(color: Color(0x140B2A5B), blurRadius: 20, offset: Offset(0, -6))]),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        // «تقصد هذا المكان؟» (owner 2026-12-17): the place is on the map above; one tap answers
        if (s.stage == 'sure' && s.phase != VoicePhase.thinking && s.phase != VoicePhase.done) ...[
          Row(children: [
            Expanded(child: _wideButton('ايوا، هذا 📍', spoken: 'ايوا', key: const ValueKey('voice-sure-yes'), filled: true, onTap: () => s.type('ايوا'))),
            const SizedBox(width: 12),
            Expanded(child: _wideButton('لا، مكان تاني', key: const ValueKey('voice-sure-no'), filled: false, onTap: () => s.type('لا'))),
          ]),
          const SizedBox(height: 14),
        ],
        if (s.stage == 'fav' && s.fav != null && s.phase != VoicePhase.done) ...[
          Row(children: [
            Expanded(child: _wideButton('ايوا، هو ⭐', spoken: 'ايوا، هو', key: const ValueKey('voice-fav-yes'), filled: true, onTap: () => s.favAnswer(true))),
            const SizedBox(width: 12),
            Expanded(child: _wideButton('لا، أي كابتن', key: const ValueKey('voice-fav-no'), filled: false, onTap: () => s.favAnswer(false))),
          ]),
          const SizedBox(height: 14),
        ],
        if (s.stage == 'choose' && s.choices.isNotEmpty && s.phase != VoicePhase.done) ...[
          Row(children: [
            for (final (i, c) in s.choices.indexed) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(
                child: _wideButton('${c.name.replaceFirst('تاكسيستا ', '')} · ${c.price}',
                    spoken: c.name, key: ValueKey('voice-choice-${c.key}'), filled: i == 0, onTap: () => s.choose(c)),
              ),
            ],
          ]),
          const SizedBox(height: 14),
        ],
        // «جيب لي»: the place set on the app's map (his home not saved yet, or «مكان ثاني» for where it comes)
        if (_pinLabel(s) case final String pin) ...[
          _wideButton(pin, key: ValueKey('voice-jibli-pin-${s.stage}'), filled: true, onTap: () => unawaited(_pin(s))),
          const SizedBox(height: 14),
        ],
        // «جيب لي» by voice: one tap answers the question, the same words as saying it
        if (_jibliButtons(s) case (final String yes, final String yesWords, final String no, final String noWords)) ...[
          Row(children: [
            Expanded(child: _wideButton(yes, spoken: yesWords, key: ValueKey('voice-jibli-yes-${s.stage}'), filled: true, onTap: () => s.type(yesWords))),
            if (no.isNotEmpty) ...[
              const SizedBox(width: 12),
              Expanded(child: _wideButton(no, key: ValueKey('voice-jibli-no-${s.stage}'), filled: false, onTap: () => s.type(noWords))),
            ],
          ]),
          const SizedBox(height: 14),
        ],
        if (s.waitsForYes) ...[
          Row(children: [
            Expanded(child: _wideButton('نأكدوا ✅', spoken: 'نأكدوا', key: const ValueKey('voice-yes'), filled: true, onTap: s.confirm)),
            const SizedBox(width: 12),
            Expanded(child: _wideButton('لا، عاود', key: const ValueKey('voice-no'), filled: false, onTap: s.refuse)),
          ]),
          const SizedBox(height: 14),
        ],
        if (_typing && !s.closed) ...[
          Row(children: [
            Expanded(
              child: TextField(
                key: const ValueKey('voice-text'),
                controller: _text,
                focusNode: _textFocus,
                enabled: !busy,
                textDirection: TextDirection.rtl,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(),
                maxLength: 300,
                style: _font(16, FontWeight.w600, _navy),
                decoration: InputDecoration(
                  counterText: '',
                  hintText: 'اكتب وين تبي تمشي',
                  hintStyle: _font(15, FontWeight.w500, _muted),
                  filled: true,
                  fillColor: _sky,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              key: const ValueKey('voice-send'),
              tooltip: 'ابعث',
              style: IconButton.styleFrom(backgroundColor: _blue, minimumSize: const Size(52, 52)),
              onPressed: busy ? null : _send,
              icon: const Icon(Icons.arrow_upward_rounded, color: Colors.white),
            ),
          ]),
          const SizedBox(height: 12),
        ],
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          IconButton(
            key: const ValueKey('voice-keyboard'),
            tooltip: _typing ? 'سكّر الكيبورد' : 'اكتب بدل ما تحكي',
            constraints: const BoxConstraints(minWidth: 52, minHeight: 52),
            onPressed: s.closed ? null : _toggleTyping,
            icon: Icon(_typing ? Icons.keyboard_hide_rounded : Icons.keyboard_rounded, color: _muted, size: 26),
          ),
          _mic(s, listening, busy),
          const SizedBox(width: 52),
        ]),
        const SizedBox(height: 6),
        ExcludeSemantics(child: SizedBox(height: 22, child: Text(status, style: _font(14, FontWeight.w700, listening ? _blue : _muted, height: 1.2)))),
      ]),
    );
  }

  /// the map button for «جيب لي», or null
  static String? _pinLabel(VoiceSession s) {
    if (s.jibli == null || s.busy || s.phase == VoicePhase.failed) return null;
    return switch (s.stage) {
      'jibli_pin' => s.jibli!.pin == 'work' ? 'حدّد مكان الخدمة 📍' : 'حدّد مكان الحوش 📍',
      'jibli_drop_where' => 'حدّد على الخريطة 📍',
      _ => null,
    };
  }

  /// the app's map opens where he is (or the city), the point goes to the talk
  Future<void> _pin(VoiceSession s) async {
    final place = await VoiceAssistantPage.pickPlace(context, s.jibli?.sure != null ? LatLng(s.jibli!.sure!.lat, s.jibli!.sure!.lng) : (widget.here ?? widget.near));
    if (!mounted || place == null) return;
    await s.pinPlace(place);
  }

  /// (first label, its words, second label, its words) for the «جيب لي» question on screen, or null
  static (String, String, String, String)? _jibliButtons(VoiceSession s) {
    if (s.jibli == null || s.busy || s.phase == VoicePhase.failed) return null;
    return switch (s.stage) {
      'jibli_sure' => ('ايوا، هنا ✅', 'ايوا', 'لا، مكان ثاني', 'لا'),
      'jibli_which' when (s.jibli!.which?.length ?? 0) == 1 => ('ايوا، هذا ✅', 'ايوا', 'لا', 'لا'),
      'jibli_which' => ('لا، ولا واحد', 'لا', '', ''),
      'jibli_confirm' => ('نأكدوا ✅', 'نأكدوا', 'لا، نبدّل', 'لا'),
      'jibli_pay' => ('من المحفظة', 'من المحفظة', 'كاش للكابتن', 'كاش'),
      'jibli_pay_cash' => ('ايوا، كاش', 'كاش', 'لا', 'لا'),
      'jibli_drop' => ('لمكاني 📍', 'لمكاني', 'للحوش 🏠', 'للحوش'),
      'jibli_free' => ('ايوا، اكتبها', 'ايوا', 'لا', 'لا'),
      'jibli_more' when s.jibli!.basket.isNotEmpty => ('خلاص، كمّل', 'خلاص', '', ''),
      _ => null,
    };
  }

  Widget _mic(VoiceSession s, bool listening, bool busy) {
    final off = busy || s.closed;
    return Semantics(
      button: true,
      enabled: !off,
      label: listening ? 'نسمع فيك. اضغط لما تكمّل' : 'اضغط واحكي',
      excludeSemantics: true,
      child: Material(
        color: off ? const Color(0xFFB9C6DA) : (listening ? const Color(0xFFD92D20) : _blue),
        shape: const CircleBorder(),
        elevation: off ? 0 : 6,
        shadowColor: _blue.withValues(alpha: .45),
        child: InkWell(
          key: const ValueKey('voice-mic'),
          customBorder: const CircleBorder(),
          onTap: off ? null : s.micTap,
          child: SizedBox(
            width: 88,
            height: 88,
            child: busy && s.phase != VoicePhase.done
                ? const Center(child: SizedBox(width: 30, height: 30, child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white)))
                : Icon(listening ? Icons.stop_rounded : Icons.mic_rounded, color: Colors.white, size: 42),
          ),
        ),
      ),
    );
  }
}
