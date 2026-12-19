import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../functions/calls/admin_call_controller.dart';
import 'voice_assistant_page.dart';
import 'voice_blind.dart';
import 'voice_booking.dart';
import 'voice_ears.dart';
import 'voice_home_button.dart';
import 'voice_session.dart' show VoiceHello;
import 'voice_wake.dart';

/// «احكي مع تاكسيستا» on the rider's home: the button, and (owner 2026-12-14) the hands-free call. When the
/// rider turned «اسمعني لما نقول يا تاكسيستا» on, the home screen listens with the phone's own recogniser and
/// opens the assistant the moment it hears «يا تاكسيستا» or «نبي تاكسي»; what he says after the call is the
/// first sentence of the talk.
///
/// The microphone is open only while this home screen is what he sees and the app is in front: it closes
/// when another page, a sheet or a dialog covers the home (every chat, the voice-message recorder, the games
/// and the videos are such pages, and so is the assistant itself), during a call, when the app leaves the
/// foreground, and when this widget goes.
class VoiceHomeEntry extends StatefulWidget {
  const VoiceHomeEntry({super.key, required this.here, required this.near, this.ears, this.open, this.calls, this.inCall});

  /// the phone's own position (null: not known)
  final LatLng? Function() here;

  /// where the place search looks: his position, else the map's centre
  final LatLng Function() near;

  // tests give their own
  final VoiceEars? ears;
  final Future<void> Function(BuildContext context, VoiceHandOver? first)? open;
  final Listenable? calls;
  final bool Function()? inCall;

  /// what comes after a silence this long is a new utterance («تاكسيستا» calls only as its first word)
  static const gap = Duration(milliseconds: 1500);

  /// the wait before the home starts listening
  static const breath = Duration(milliseconds: 600);

  /// he only called («يا تاكسيستا», «نبي تاكسي»): this long without a new word and the assistant answers aloud,
  /// from the clip already on the phone (owner 2026-12-19: «very fast»; was 3 s). Words that come sooner go on
  /// as his first sentence.
  static const callWait = Duration(milliseconds: 900);

  /// «نبي تاكسي» and no more: a little longer, the place often comes after a breath («نبي تاكسي… للجامعة»)
  static const wantWait = Duration(milliseconds: 1200);

  /// a session that ends at once (the recogniser would not start): the next try waits this long, twice as
  /// long each time up to [retryMost], and the first session that runs puts it back
  static const retryFirst = Duration(milliseconds: 300), retryMost = Duration(seconds: 30);

  /// the wait before the next try after [quick] sessions in a row that ended at once with nothing heard;
  /// zero after a session that ran or heard something: the phone ended it (Apple's minute, a silence)
  static Duration retryAfter(int quick) {
    if (quick <= 0) return Duration.zero;
    final ms = retryFirst.inMilliseconds * (1 << (quick - 1).clamp(0, 10));
    return Duration(milliseconds: ms.clamp(0, retryMost.inMilliseconds));
  }

  /// «وضع الكفيف»: the wait before the assistant opens by itself (the home has settled)
  static const blindWait = Duration(milliseconds: 900);

  @override
  State<VoiceHomeEntry> createState() => _VoiceHomeEntryState();
}

class _VoiceHomeEntryState extends State<VoiceHomeEntry> with WidgetsBindingObserver {
  late final VoiceEars _ears = widget.ears ?? PhoneEars.shared;
  late final Listenable _calls = widget.calls ?? AdminCallController.instance;

  bool _front = true; // the app is in front
  bool _current = true; // the home is the screen he sees
  bool _open = false; // the assistant's page is open
  bool _gaveUp = false; // the recogniser could not be prepared (the permission taken back): not again until he comes back
  bool _heard = false; // the session now heard words
  bool _listening = false;
  int _gen = 0; // every stop makes the running loop stale
  VoiceHandOver? _over; // a call on its way to the page

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _front = state == null || state == AppLifecycleState.resumed;
    VoiceWake.on.addListener(_sync);
    VoiceBlind.on.addListener(_sync);
    _calls.addListener(_sync);
    unawaited(VoiceWake.load());
    VoiceBlind.load().then((_) {
      _sync();
      // the greeting's clip comes to the phone now: the call is answered without a trip to the server
      if (VoiceWake.on.value) unawaited(VoiceHello.warm());
    });
    // prepared ahead for a rider who already allowed the microphone: his first press has nothing to wait for
    unawaited(_ears.warm());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _current = ModalRoute.of(context)?.isCurrent ?? true;
    scheduleMicrotask(_sync); // after this build: starting or stopping redraws the button's dot
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _front = state == AppLifecycleState.resumed;
    if (_front) _gaveUp = false;
    _sync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    VoiceWake.on.removeListener(_sync);
    VoiceBlind.on.removeListener(_sync);
    _calls.removeListener(_sync);
    _gen++;
    // never a microphone after the home screen (a sentence already handed to the page ends there)
    if (_listening && (_over == null || _over!.finished)) unawaited(_ears.cancel());
    super.dispose();
  }

  bool get _inCall => (widget.inCall ?? () => AdminCallController.instance.busy)();

  /// the home may listen for the call now
  bool get _may =>
      mounted && VoiceBooking.available && VoiceWake.supported() && VoiceWake.on.value && _front && _current && !_open && !_gaveUp && !_inCall;

  void _sync() {
    if (!mounted) return;
    // «وضع الكفيف»: the assistant opens by itself once when the app comes up
    if (VoiceBlind.on.value && !VoiceBlind.greeted && VoiceBooking.available && _front && _current && !_open && !_inCall) {
      VoiceBlind.greeted = true;
      Future<void>.delayed(VoiceHomeEntry.blindWait, () {
        if (mounted && _front && _current && !_open && !_inCall) unawaited(_openPage());
      });
    }
    if (_may) {
      if (!_listening) unawaited(_loop());
    } else {
      _stop();
    }
  }

  void _stop() {
    _gen++;
    if (!_listening) return;
    // a sentence on its way to the assistant's page is left to end by itself
    if (_over != null && !_over!.finished) return;
    unawaited(_ears.cancel());
  }

  void _show(bool listening) {
    _listening = listening;
    if (mounted) setState(() {});
  }

  /// one quiet session after another, until something stops it
  Future<void> _loop() async {
    final gen = _gen;
    _show(true);
    var quick = 0;
    try {
      // a breath first: the page that just closed lets go of the microphone
      await Future<void>.delayed(VoiceHomeEntry.breath);
      if (!mounted || gen != _gen) return;
      if (!await _ears.warm()) {
        _gaveUp = true; // the permission was taken back in the phone's settings
        return;
      }
      while (mounted && gen == _gen) {
        var long = false;
        final timer = Timer(const Duration(milliseconds: 1500), () => long = true);
        _heard = false;
        final called = await _once(gen);
        timer.cancel();
        if (called || !mounted || gen != _gen) break;
        // the phone ended the session (Apple's minute, a silence, a sentence it closed): the next one at once,
        // so a call is not missed in the gap. A session that ends at once with nothing heard is a recogniser
        // that will not start now: a little later each time, never given up (owner 2026-12-18)
        quick = long || _heard ? 0 : quick + 1;
        final wait = VoiceHomeEntry.retryAfter(quick);
        if (wait > Duration.zero) await Future<void>.delayed(wait);
      }
    } finally {
      _listening = false;
      if (mounted) {
        setState(() {});
        if (gen != _gen) _sync(); // stopped and allowed again while the last session was ending
      }
    }
  }

  /// one session: true when he called (the page is opening with the rest of his sentence)
  Future<bool> _once(int gen) async {
    VoiceHandOver? over;
    Timer? gap, pause;
    var before = 0; // the words of the utterances before this one
    var count = 0;
    String? missed; // this utterance sounded like the name and called nobody

    void onCall(VoiceWakeHit? hit) {
      if (over == null) {
        if (gen != _gen) return;
        gap?.cancel();
        gap = Timer(VoiceHomeEntry.gap, () {
          before = count;
          if (missed != null) unawaited(VoiceWake.noteMiss(missed!));
          missed = null;
        });
        if (hit == null) return;
        gap?.cancel();
        missed = null;
        over = _over = VoiceHandOver(hit.rest);
        // he feels it the moment the call is heard, before the page is up
        unawaited(HapticFeedback.lightImpact());
        unawaited(_openPage(first: over));
      } else if (hit != null) {
        over!.words.value = hit.rest;
      }
      // from the call on, the sentence is over when he pauses; the call alone is answered at once
      final rest = over!.words.value;
      pause?.cancel();
      final wait = rest.trim().isEmpty
          ? VoiceHomeEntry.callWait
          : VoiceWake.bare(rest)
              ? VoiceHomeEntry.wantWait
              : PhoneEars.pauseAfter(rest, blind: VoiceBlind.on.value);
      pause = Timer(wait, () => unawaited(_ears.stop()));
    }

    final all = await _ears.listen(
      mode: VoiceListen.wake,
      onWords: (said) {
        final words = VoiceWake.words(said);
        if (words.isNotEmpty) _heard = true;
        count = words.length;
        if (before > count) before = 0; // the recogniser wrote its text again
        final now = words.skip(before).join(' ');
        final hit = VoiceWake.match(now);
        if (hit == null && over == null) missed = VoiceWake.nearMiss(now) ?? missed;
        onCall(hit);
      },
      // the recogniser's other guesses for the same stretch: the call may be in one of them
      onOthers: (others) {
        if (over != null || gen != _gen) return;
        for (final o in others) {
          final w = VoiceWake.words(o);
          final hit = VoiceWake.match(w.skip(before > w.length ? 0 : before).join(' '));
          if (hit != null) return onCall(hit);
        }
      },
    );
    gap?.cancel();
    pause?.cancel();
    final called = over;
    if (called == null) {
      if (missed != null) unawaited(VoiceWake.noteMiss(missed!));
      return false;
    }
    final hit = VoiceWake.match(VoiceWake.words(all).skip(before).join(' '));
    final rest = hit?.rest ?? called.words.value;
    // «نبي تاكسي» alone is the call: the assistant greets him like after «يا تاكسيستا»
    called.finish(VoiceWake.bare(rest) ? '' : rest);
    return true;
  }

  /// the assistant's page: by the button ([first] null) or by the call
  Future<void> _openPage({VoiceHandOver? first}) async {
    if (_open || !mounted) {
      first?.finish(first.words.value);
      return;
    }
    _open = true;
    _stop();
    setState(() {}); // the dot goes: from here the assistant's page is the one that listens
    try {
      final open = widget.open;
      if (open != null) {
        await open(context, first);
      } else {
        await VoiceAssistantPage.open(context, here: widget.here(), near: widget.near(), first: first);
      }
    } finally {
      _open = false;
      if (_over == first) _over = null;
      _sync();
    }
  }

  @override
  Widget build(BuildContext context) => VoiceHomeButton(onTap: _openPage, listening: _listening && _over == null);
}
