import 'dart:async';

import 'package:flutter/foundation.dart';

import '../functions/tr.dart';
import 'jibli_api.dart';
import 'jibli_call_voice.dart';
import 'jibli_missing_card.dart';
import 'jibli_models.dart';

/// where the assistant's call is
enum JibliCallStep { ringing, talking, ending, closed }

/// One call of «مساعد تاكسيستا» about a missing item (contract §13.5), without any widget: it rings, he answers
/// or declines, the assistant's clips play in order with their sentences as subtitles, then his answer comes
/// from a button or (where the phone listens) from his voice, the assistant says its reply, and the call closes.
/// Whatever the server settles meanwhile (the ring or the talk ran out, the case was answered from the card)
/// closes it too, with the case's line as [result].
class JibliCallSession {
  JibliCallSession({required JibliOrder order, required this.caseId, MissingCallRing? ring, MissingCallMouth? mouth, MissingCallEars? ears})
      : _order = order,
        _ring = ring ?? MissingCallRing.make(),
        _mouth = mouth ?? MissingCallMouth.make(),
        _ears = ears ?? MissingCallEars.make(),
        kase = ValueNotifier<JibliCase>(caseOf(order, caseId) ?? JibliCase(id: caseId));

  /// the case in an order: the one waiting, else among all of them
  static JibliCase? caseOf(JibliOrder o, int caseId) {
    if (o.openCase?.id == caseId) return o.openCase;
    for (final c in o.missing?.cases ?? const <JibliCase>[]) {
      if (c.id == caseId) return c;
    }
    return null;
  }

  /// a sentence with no clip stays this long on the screen
  static const sentence = Duration(seconds: 3);

  /// the reply stays at least this long before the call closes
  static const goodbye = Duration(milliseconds: 2500);

  /// how many times he is heard before the buttons are all that is left
  static const tries = 2;

  final int caseId;
  final MissingCallRing _ring;
  final MissingCallMouth _mouth;
  final MissingCallEars _ears;

  JibliOrder _order;
  JibliOrder get order => _order;
  int get orderId => _order.id;

  final ValueNotifier<JibliCase> kase;
  final step = ValueNotifier<JibliCallStep>(JibliCallStep.ringing);

  /// the sentence being said
  final subtitle = ValueNotifier<String>('');

  /// «أنت: بدّلها» once he answered
  final said = ValueNotifier<String>('');

  /// the answer being sent ([JibliMissingCard.keyOf]); the buttons wait meanwhile
  final sending = ValueNotifier<String?>(null);

  /// the answer or the decline of the ring is on its way
  final busy = ValueNotifier<bool>(false);

  /// this phone listens to him on the call
  final hears = ValueNotifier<bool>(false);
  final listening = ValueNotifier<bool>(false);

  /// a clip is playing (the face talks)
  final speaking = ValueNotifier<bool>(false);

  /// the server's line when it said no to his answer (the goods limit…); the case stays open
  final problem = ValueNotifier<String>('');

  /// the server refused for a short wallet: the screen opens the top-up path
  void Function(JibliAnswer refusal)? onShort;

  /// the line of what happened, for the screen under the call once it closed
  String result = '';

  bool _over = false;
  int _saying = 0; // each new thing said or heard ends the one before it
  int _heard = 0;
  bool _reading = false;
  DateTime? _clockRead;
  Timer? _pause;
  Completer<void>? _pausing;

  JibliCaseCall? get _call => kase.value.call;

  void start() {
    final c = kase.value;
    if (c.done) return _settled(c);
    if (c.status == 'talking') {
      unawaited(_talk());
    } else {
      _ring.start();
    }
  }

  // ------------------------------------------------------------------ the ring

  /// «رد»
  Future<void> answer() async {
    if (_over || busy.value || step.value != JibliCallStep.ringing) return;
    busy.value = true;
    _ring.stop();
    final a = await JibliApi.instance.missingCall(orderId, caseId, 'answered');
    if (_over) return;
    busy.value = false;
    if (a.ok) {
      _take(JibliOrder.of(a.data));
      if (!_over && step.value == JibliCallStep.ringing) unawaited(_talk());
      return;
    }
    // it stopped ringing meanwhile, or no answer came: what the order says now
    await sync();
    if (_over || step.value != JibliCallStep.ringing) return;
    problem.value = a.message;
    _ring.start();
  }

  /// «ارفض», or the red button while talking: the item is removed and the order goes on
  Future<void> decline() async {
    if (_over || busy.value) return;
    busy.value = true;
    ++_saying; // nothing more is said or heard while the decline is on its way
    _hush();
    final a = await JibliApi.instance.missingCall(orderId, caseId, 'declined');
    if (_over) return;
    if (a.ok) {
      _order = JibliOrder.of(a.data);
      result = caseOf(_order, caseId)?.line ?? '';
    } else {
      // the server settles it by itself when the ring runs out
      await sync();
      if (_over) return;
    }
    _close();
  }

  // ------------------------------------------------------------------ the talk

  Future<void> _talk() async {
    _ring.stop();
    step.value = JibliCallStep.talking;
    final call = _call;
    if (call == null) return;
    _mouth.prefetch([
      for (final l in call.lines) if (l.audio.isNotEmpty) l.audio,
      for (final r in call.replies.values) if (r.audio.isNotEmpty) r.audio,
    ]);
    final turn = ++_saying;
    // heard only when the case has words to match; a phone that cannot listen keeps the buttons
    final canHear = !call.hasKeywords
        ? Future<bool>.value(false)
        : _ears.ready().then((ok) {
            if (!_over) hears.value = ok;
            return ok;
          }, onError: (_) => false);
    await _sayLines(call, turn);
    if (_over || turn != _saying) return;
    if (await canHear && !_over && turn == _saying) unawaited(_listen(call, turn));
  }

  /// the clips in order; a line without a clip is shown for a moment instead (a whole sentence without any clip:
  /// about 3 s)
  Future<void> _sayLines(JibliCaseCall call, int turn) async {
    if (call.lines.isEmpty) {
      for (final s in call.text) {
        if (_over || turn != _saying) return;
        if (s.isEmpty) continue;
        subtitle.value = s;
        await _wait(sentence);
      }
      return;
    }
    final silent = <int, int>{}; // the lines of each sentence that has no clip at all
    for (final l in call.lines) {
      silent[l.group] = (silent[l.group] ?? 0) + 1;
    }
    for (final l in call.lines) {
      if (l.audio.isNotEmpty) silent.remove(l.group);
    }
    for (final l in call.lines) {
      if (_over || turn != _saying) return;
      subtitle.value = call.sentence(l);
      if (l.audio.isNotEmpty) {
        await _play(l.audio);
      } else if (silent.containsKey(l.group)) {
        await _wait(sentence ~/ silent[l.group]!);
      } else {
        // a name whose clip is not recorded yet, between two clips: the time to read it
        await _wait(Duration(milliseconds: (l.text.length * 90).clamp(500, 2500)));
      }
    }
  }

  Future<void> _play(String url) async {
    speaking.value = true;
    try {
      await _mouth.play(url);
    } catch (_) {
      // a clip that cannot play: its sentence stays on the screen
    }
    if (!_over) speaking.value = false;
  }

  /// he is heard only once the clips are over; an answer nobody understood gets «ما فهمتش عليك» once, then he is
  /// heard again; after that the buttons are all that is left
  Future<void> _listen(JibliCaseCall call, int turn) async {
    while (_heard < tries) {
      if (_over || turn != _saying || sending.value != null) return;
      _heard++;
      listening.value = true;
      var words = '';
      try {
        words = await _ears.hear(enough: (w) => optionFor(kase.value, MissingCallWords.match(w, call.keywords)) != null);
      } catch (_) {
        // the phone did not listen
      }
      if (_over) return;
      listening.value = false;
      if (turn != _saying || sending.value != null) return;
      final option = optionFor(kase.value, MissingCallWords.match(words, call.keywords));
      if (option != null) return choose(option, via: 'voice', heard: words.trim());
      if (_heard >= tries) return;
      final unclear = call.reply('unclear');
      if (unclear.text.isNotEmpty) subtitle.value = unclear.text;
      if (unclear.audio.isNotEmpty) {
        await _play(unclear.audio);
      } else if (unclear.text.isNotEmpty) {
        await _wait(sentence);
      }
    }
  }

  /// the answer a word means: «بدّلها» the proposed substitute, «الثاني» the first alternative, «شيلها», «ألغي»
  static JibliCaseOption? optionFor(JibliCase c, String? word) => switch (word) {
        'accept' => c.proposed,
        'second' => c.options.length > 1 && c.options[1].isAccept ? c.options[1] : null,
        'remove' => c.option('remove'),
        'cancel' => c.option('cancel'),
        _ => null,
      };

  /// his answer, from a button of the call (`call`) or from his voice (`voice`)
  Future<void> choose(JibliCaseOption option, {String via = 'call', String heard = ''}) async {
    if (_over || sending.value != null || busy.value) return;
    final call = _call;
    ++_saying;
    sending.value = JibliMissingCard.keyOf(option);
    problem.value = '';
    _hush();
    final a = await JibliApi.instance.answerMissing(orderId, caseId, action: option.action, productId: option.productId, via: via);
    if (_over) return;
    sending.value = null;
    if (!a.ok) {
      if (a.code == 'low_balance') {
        onShort?.call(a);
      } else if (a.code == 'gone' || a.status == 404) {
        // settled meanwhile (the card, the clock): the order as it is now
        await sync();
        if (!_over) _close();
      } else {
        problem.value = a.message;
      }
      return;
    }
    _order = JibliOrder.of(a.data);
    final now = caseOf(_order, caseId);
    result = now?.line ?? '';
    final reply = call?.reply(option.action) ?? const JibliCallReply();
    said.value = heard.isNotEmpty ? heard : (option.isAccept ? tr('بدّلها', 'Swap it') : option.label);
    subtitle.value = reply.text.isNotEmpty ? reply.text : result;
    step.value = JibliCallStep.ending;
    final turn = ++_saying;
    await Future.wait([if (reply.audio.isNotEmpty) _play(reply.audio), _wait(goodbye)]);
    if (_over || turn != _saying) return;
    _close();
  }

  // ------------------------------------------------------------------ the server's word

  /// reads the order again (a new version on Firebase, a push, a clock of the call ran out)
  Future<void> sync({bool clock = false}) async {
    if (_over || _reading) return;
    if (clock) {
      // a phone a second ahead of the server asks once, then lets the clock run again
      final now = JbClock.now();
      if (_clockRead != null && now.difference(_clockRead!) < const Duration(seconds: 2)) return;
      _clockRead = now;
    }
    _reading = true;
    final a = await JibliApi.instance.show(orderId);
    _reading = false;
    if (_over || !a.ok) return;
    _take(JibliOrder.of(a.data));
  }

  void _take(JibliOrder o) {
    _order = o;
    final c = caseOf(o, caseId);
    if (step.value == JibliCallStep.ending) return; // his own answer is being said: it closes by itself
    if (c == null || c.done || o.isFinal || !c.onCall) return _settled(c);
    kase.value = c;
    if (c.status == 'talking' && step.value == JibliCallStep.ringing) unawaited(_talk());
  }

  /// the case ended without a tap here (nobody answered, the talk ran out, the card was used)
  void _settled(JibliCase? c) {
    result = c != null && c.done ? c.line : '';
    _close();
  }

  // ------------------------------------------------------------------ ends

  Future<void> _wait(Duration d) {
    _pause?.cancel();
    final before = _pausing;
    if (before != null && !before.isCompleted) before.complete();
    final p = _pausing = Completer<void>();
    _pause = Timer(d, () {
      if (!p.isCompleted) p.complete();
    });
    return p.future;
  }

  /// everything that sounds or listens stops now
  void _hush() {
    _ring.stop();
    _pause?.cancel();
    final p = _pausing;
    _pausing = null;
    if (p != null && !p.isCompleted) p.complete();
    unawaited(_mouth.stop().catchError((_) {}));
    unawaited(_ears.quiet().catchError((_) {}));
    if (!_over) {
      listening.value = false;
      speaking.value = false;
    }
  }

  void _close() {
    if (_over) return;
    _hush();
    _over = true;
    step.value = JibliCallStep.closed;
  }

  void dispose() {
    _hush();
    _over = true;
    _mouth.dispose();
    for (final n in <ChangeNotifier>[kase, step, subtitle, said, sending, busy, hears, listening, speaking, problem]) {
      n.dispose();
    }
  }
}
