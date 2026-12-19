import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'voice_assistant_api.dart';
import 'voice_blind.dart';
import 'voice_ears.dart';
import 'voice_jibli.dart';
import 'voice_mouth.dart';
import 'voice_wake.dart';

/// The greeting's clip from the last talk, kept on the phone (owner 2026-12-19: «يا تاكسيستا» must be answered at
/// once, never after a trip to the server). The home warms the file; a bare call plays it while the server opens
/// the conversation. The clip's link is signed for a day or two: an older one is not used.
class VoiceHello {
  VoiceHello._();

  static const _pref = 'voice_hello_clip';
  static const keepFor = Duration(hours: 30);

  /// tests move the clock
  static DateTime Function() now = DateTime.now;

  /// fetches the clip to the phone (tests replace it)
  static void Function(Iterable<String> urls) warmer = ClipMouth.warm;

  static String _key() => VoiceBlind.on.value ? '${_pref}_blind' : _pref;

  /// the greeting he hears next: its words and its clip (null: none kept, or too old)
  static Future<({String say, String audio})?> load() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key());
      final m = raw == null ? null : jsonDecode(raw);
      if (m is! Map) return null;
      final at = DateTime.tryParse('${m['at']}');
      final say = '${m['say'] ?? ''}', audio = '${m['audio'] ?? ''}';
      if (at == null || now().difference(at) > keepFor || say.isEmpty || !audio.startsWith('http')) return null;
      return (say: say, audio: audio);
    } catch (_) {
      return null;
    }
  }

  static Future<void> keep(VoiceReply r) async {
    final audio = r.audio;
    if (r.stage != 'ask_to' || audio == null) return;
    try {
      await (await SharedPreferences.getInstance()).setString(_key(), jsonEncode({'say': r.say, 'audio': audio, 'at': now().toIso8601String()}));
    } catch (_) {
      // kept for this run only: the server's answer still has it
    }
  }

  /// the home is listening for the call: the greeting's file comes to the phone now
  static Future<void> warm() async {
    final kept = await load();
    if (kept != null) warmer([kept.audio]);
  }
}

/// Where the talk stands on the phone.
enum VoicePhase {
  /// the greeting is on its way
  starting,

  /// the assistant's line is being said
  speaking,

  /// the microphone is open
  listening,

  /// the sentence is with the server (or a place is being looked up)
  thinking,

  /// waiting for the rider: the microphone button, the keyboard, or the two buttons of the read-back
  idle,

  /// confirmed: the booking screen opens
  done,

  /// the server could not be reached, or the assistant is not open for this rider
  failed,
}

/// One conversation of «احكي مع تاكسيستا» (owner 2026-12-13/14): the assistant says its line (its clip, or the
/// words alone), the phone listens to one sentence, the server understands it, and so on until the rider says
/// yes to the read-back. Then [onDone] gets the order: the page fills the app's own booking with it.
///
/// It hears at once (owner 2026-12-14): the microphone opens the moment the page does, with the greeting on
/// screen and the server asked in the meantime. The greeting is said aloud only to a rider who stays silent.
/// A sentence that began on the home screen («يا تاكسيستا نبي نمشي…») is taken over where it is.
///
/// Speech, sound, the server and the place search all come in from outside, so the whole talk runs in tests.
class VoiceSession extends ChangeNotifier {
  VoiceSession({
    required this.api,
    required this.ears,
    required this.mouth,
    required this.find,
    required this.here,
    required this.onDone,
    this.announce,
    this.quiet,
    this.cue,
    this.onBye,
    this.quote,
    this.favourite,
    this.onBook,
    this.onApp,
    this.onJibli,
    this.carry,
    this.onCancelSearch,
  }) {
    mouth.sounding.addListener(_sound);
  }

  void _sound() {
    if (!_disposed && _talking) notifyListeners();
  }

  final VoiceAssistantApi api;
  final VoiceEars ears;
  final VoiceMouth mouth;

  /// the app's own place search, for a place the city has not learned yet (null: not found)
  final Future<VoiceFound?> Function(String query) find;

  /// the phone's own position now (null: not known)
  final LatLng? Function() here;

  /// the confirmed order: open the booking
  final void Function(VoiceOrder order) onDone;

  /// a line that has no clip: told to the screen reader
  final void Function(String text)? announce;

  /// how long to wait after such a line before the microphone opens (a screen reader is reading it)
  final Duration Function(String text)? quiet;

  /// the microphone has just opened: a tick he can feel (no sound: the microphone would hear it)
  final void Function()? cue;

  /// asked twice and no answer: the goodbye was said, the page may close (the home listens for the call again)
  final void Function()? onBye;

  /// after the yes (owner 2026-12-15): the services and their prices from the app's own quote; null or
  /// empty: the price screen opens as before
  final Future<List<VoiceChoice>> Function(VoiceOrder order)? quote;

  /// his favourite captain near and free (null: none), looked up with the prices
  final Future<VoiceFav?> Function(VoiceOrder order)? favourite;

  /// his service is chosen: the app books it with its own button; [fav] his favourite first (its id), 0
  /// he said no, null he was not asked
  final void Function(VoiceOrder order, VoiceChoice choice, int? fav)? onBook;

  /// «قداش في محفظتي؟», «افتح مشاويري» (owner 2026-12-17): the page he named, once the line is said
  final void Function(String app)? onApp;

  /// «راهم يجيبولك طلبك»: the «جيب لي» order placed by voice; the page opens it
  final void Function(int orderId)? onJibli;

  /// booked: «تمام، نبحثولك عن كابتن توا.» is said by someone else while the booking screen comes up at once
  /// (owner 2026-12-19: the screens after booking were slow). Null: said here first, as before.
  final void Function(VoiceReply line)? carry;

  /// «نبي نلغي» while a search runs (owner 2026-12-19): the search screen takes it; true when it did
  final bool Function(String words)? onCancelSearch;

  /// the line once booked (also the clip's words)
  static const booked = 'تمام، نبحثولك عن كابتن توا.';

  /// the wait before the quote is asked again
  static Duration retryQuote = const Duration(milliseconds: 1200);

  /// the services offered now (stage choose), on screen as buttons
  List<VoiceChoice> choices = const [];
  String? _bookedAudio, _favAudio;

  /// stage fav: his favourite captain, on the map and in the question
  VoiceFav? fav;
  Future<VoiceFav?>? _favLookup;
  VoiceChoice? _chosen;

  /// the first line, on screen before the server answers (the server's own greeting, word for word)
  static const greeting = 'أهلين! معاك تاكسيستا. لوين تبي تمشي؟';

  /// the server asks for a place at most this many times in a row (pickup, destination, three stops)
  static const maxFinds = 6;

  /// the longest sentence the server reads
  static const maxWords = 300;

  static const noNet = 'ما قدرناش نوصلوا توا. تأكد من النت وجرّب مرة ثانية.';
  static const notOpen = '«احكي مع تاكسيستا» مش مفتوحة لحسابك توا.';
  static const noMic = 'المايك مقفول. اكتبلي وين تبي تمشي، ولا افتحه من إعدادات التليفون.';
  static const nothingHeard = 'ما سمعتش حاجة. اضغط على المايك واحكي.';

  /// the goodbye on screen, with the words that call the assistant again (the clip says «بنفس الكلمة»)
  static String byeText(String call) => 'شكلك مش معايا توا. لو احتجتني ناديني «$call».';

  VoicePhase phase = VoicePhase.starting;

  /// the assistant's line on screen
  String say = '';

  /// the rider's words, live while he talks
  String heard = '';

  /// the server's stage of the last answer
  String stage = '';
  VoiceOrder order = const VoiceOrder();

  /// the «جيب لي» basket on screen (owner 2026-12-19); null: none
  VoiceJibliView? jibli;

  /// «نأكدوا الطلب؟» of a basket: answered by words (the server places the order itself)
  bool get jibliYes => stage == 'jibli_confirm' && !busy && phase != VoicePhase.failed;

  /// null until the phone was asked for the microphone
  bool? micOk;

  /// a line of the app itself under the assistant's (no microphone, nothing heard)
  String? note;

  /// a place is being looked up (the «thinking» of a find)
  bool looking = false;

  /// a clip is on its way out: the mascot's mouth moves only while its sound really plays (owner 2026-12-18:
  /// the mouth went ahead of the voice while the clip was still arriving)
  bool get talking => _talking && mouth.sounding.value;
  bool _talking = false;

  /// the assistant is not open for this rider: nothing to try again
  bool closed = false;

  String? _session;
  int _run = 0; // every new action makes the older ones stale
  int _talk = 0; // every greeting is a new conversation
  int _finds = 0;
  bool _fast = true;
  bool _hearing = false; // the microphone is open for this talk
  bool _disposed = false;

  /// the line that asked him something: said once more when he stays silent (owner 2026-12-15)
  VoiceReply? _asked;
  int _silent = 0;

  /// the words that call the assistant from the home (his own, or «يا تاكسيستا»)
  String Function() callWord = () => VoiceWake.callWord;

  bool get waitsForYes => stage == 'confirm' && phase != VoicePhase.thinking && phase != VoicePhase.done && phase != VoicePhase.failed;
  bool get busy => phase == VoicePhase.starting || phase == VoicePhase.thinking || phase == VoicePhase.done;

  bool _stale(int run) => _disposed || run != _run;

  void _show(VoicePhase to) {
    phase = to;
    if (to != VoicePhase.thinking) looking = false;
    if (!_disposed) notifyListeners();
  }

  /// Opens the talk (again after a failure).
  ///
  /// [fast] (the usual way): the microphone opens at once, with the greeting on screen, and the server is
  /// asked in the meantime; the greeting is said aloud only when he says nothing. Not [fast] (a screen
  /// reader is on: it would talk into the open microphone): the greeting first, then the microphone.
  /// [first]: a sentence that began on the home screen after «يا تاكسيستا»; the home's microphone stays his
  /// until he pauses.
  Future<void> start({bool fast = true, VoiceHandOver? first}) async {
    final run = ++_run;
    _talk++;
    _fast = fast;
    _session = null;
    _finds = 0;
    _asked = null;
    _silent = 0;
    choices = const [];
    fav = null;
    _favLookup = null;
    _chosen = null;
    heard = '';
    note = null;
    closed = false;
    _talking = false;
    stage = 'ask_to';
    order = const VoiceOrder();
    jibli = null;
    say = greeting;

    if (first != null) {
      // the home screen is already listening to him: the same sentence goes on here
      micOk = true;
      void live() {
        if (_stale(run)) return;
        heard = first.words.value;
        notifyListeners();
      }

      heard = first.words.value;
      first.words.addListener(live);
      _show(VoicePhase.listening);
      _hearing = true;
      // only the call so far: the conversation is opened now, while he may still talk (owner 2026-12-19: fast)
      var hello = VoiceWake.bare(first.words.value) ? _hello() : null;
      String? opened;
      unawaited(hello?.then((a) => opened = a.reply?.session));
      var rest = (await first.done).trim();
      first.words.removeListener(live);
      if (_stale(run)) return;
      _hearing = false;
      if (rest.length > maxWords) rest = rest.substring(0, maxWords);
      if (rest.isNotEmpty) {
        heard = rest;
        // the conversation the greeting opened when it is already there, else the server opens one for it
        _session = opened;
        return _send(rest, run);
      }
      // he called and said no more: the greeting at once from the phone itself, the server's conversation meanwhile
      heard = '';
      hello ??= _hello();
      final kept = await VoiceHello.load();
      if (_stale(run)) return;
      if (kept != null) return _greetFrom(kept, hello, run);
      _show(VoicePhase.starting);
      final answer = await hello;
      if (_stale(run)) return;
      return _take(answer, run);
    }

    final talk = ++_talk;
    final hello = _hello();
    // whoever sends the first sentence (the microphone, the keyboard) uses the conversation the greeting opened
    unawaited(hello.then((answer) {
      if (!_disposed && talk == _talk && _session == null && answer.reply != null) _session = answer.reply!.session;
      // said aloud only when he stays silent: then it plays at once
      final r = answer.reply;
      if (!_disposed && fast && r != null) mouth.prefetch(_clips(r));
    }));
    if (!fast) {
      _show(VoicePhase.starting);
      final answer = await hello;
      if (_stale(run)) return;
      return _take(answer, run);
    }

    // a server that says no (closed for him, no connection) ends the listening at once
    var refused = false;
    unawaited(hello.then((answer) {
      if (answer.reply != null || _stale(run)) return;
      refused = true;
      if (phase == VoicePhase.listening) unawaited(ears.cancel());
    }));
    final words = await _hear(run, first: true, skip: () => refused);
    if (_stale(run)) return;
    final spoke = words != null && words.isNotEmpty;
    if (spoke) heard = words;
    _show(spoke ? VoicePhase.thinking : VoicePhase.starting);
    final answer = await hello;
    if (_stale(run)) return;
    if (answer.reply == null) return _fail(answer.closed);
    if (!spoke) return _take(answer, run); // silent, or no microphone: the greeting aloud, then as usual
    _session = answer.reply!.session;
    await _send(words, run);
  }

  /// the server's greeting (a new conversation); its clip is kept for the next call
  Future<VoiceAnswer> _hello() => api.hello(here()).then((a) {
        final r = a.reply;
        if (r != null) unawaited(VoiceHello.keep(r));
        return a;
      });

  /// the greeting kept on the phone, said while the server opens the conversation; then he answers it
  Future<void> _greetFrom(({String say, String audio}) kept, Future<VoiceAnswer> hello, int run) async {
    say = kept.say;
    note = null;
    _talking = true;
    _show(VoicePhase.speaking);
    var played = false;
    try {
      played = await mouth.play(kept.audio);
    } catch (_) {
      played = false;
    }
    _talking = false;
    if (_stale(run)) return;
    if (!played) _show(VoicePhase.starting);
    final answer = await hello;
    if (_stale(run)) return;
    final reply = answer.reply;
    // not said (an old link), closed for him, the day's limit: the server's own answer, as usual
    if (!played || reply == null || reply.stage != 'ask_to') return _take(answer, run);
    _session = reply.session;
    stage = reply.stage;
    order = reply.order;
    _finds = 0;
    _asked = reply;
    await _listen(run, auto: true);
  }

  Future<void> _take(VoiceAnswer answer, int run) async {
    final reply = answer.reply;
    if (reply == null) return _fail(answer.closed);
    _session = reply.session;
    stage = reply.stage;
    order = reply.order;
    if (reply.jibli != null || reply.stage != 'find') jibli = reply.jibli;

    if (reply.stage == 'find' && reply.findQuery != null) {
      if (++_finds > maxFinds) return _fail(false);
      looking = true;
      _show(VoicePhase.thinking);
      VoiceFound? place;
      try {
        place = await find(reply.findQuery!);
      } catch (_) {
        place = null;
      }
      if (_stale(run)) return;
      final next = await api.found(reply.session, reply.findQuery!, place, here());
      if (_stale(run)) return;
      return _take(next, run);
    }
    _finds = 0;
    if (reply.stage == 'choose') return _choose(reply, run);

    // his own words stay on screen under the answer until the microphone opens again
    say = reply.say;
    note = null;
    await _speak(reply, run);
    if (_stale(run)) return;

    if (reply.stage == 'done') {
      _show(VoicePhase.done);
      onDone(reply.order);
      return;
    }
    if (reply.stage == 'limit') return _show(VoicePhase.idle);
    // «بعتت شكوتك للإدارة…», «العفو!»: said, then the page closes and the home listens again
    if (reply.stage == 'complaint_sent' || reply.stage == 'end') {
      _asked = null;
      _show(VoicePhase.idle);
      onBye?.call();
      return;
    }
    if (reply.stage == 'app') {
      _show(VoicePhase.done);
      final app = reply.app;
      if (app != null) onApp?.call(app);
      return;
    }
    if (reply.stage == 'jibli_placed') {
      _asked = null;
      _show(VoicePhase.done);
      final id = reply.jibli?.orderId;
      if (id != null) onJibli?.call(id);
      return;
    }
    _asked = reply;
    await _listen(run, auto: true);
  }

  void _fail(bool notForHim) {
    closed = notForHim;
    say = notForHim ? notOpen : noNet;
    note = null;
    _talking = false;
    _show(VoicePhase.failed);
    announce?.call(say);
  }

  /// what [_speak] plays: the pieces, else the whole line
  static List<String> _clips(VoiceReply r) => r.parts.isNotEmpty ? r.parts : [if (r.audio != null) r.audio!];

  Future<void> _speak(VoiceReply reply, int run) async {
    final clip = reply.audio;
    // every piece starts arriving now: the first plays as soon as it is here, the next ones without a gap
    mouth.prefetch(_clips(reply));
    _talking = clip != null || reply.parts.isNotEmpty;
    _show(VoicePhase.speaking);
    var played = false;
    if (reply.parts.isNotEmpty) {
      // the read-back piece by piece; a piece that will not play gives way to the whole short line
      played = true;
      for (final part in reply.parts) {
        try {
          played = await mouth.play(part);
        } catch (_) {
          played = false;
        }
        if (_stale(run)) return;
        if (!played) break;
      }
      if (played) {
        _talking = false;
        if (!_disposed) notifyListeners();
        return;
      }
    }
    if (!played && clip != null) {
      try {
        played = await mouth.play(clip);
      } catch (_) {
        played = false;
      }
      if (_stale(run)) return;
      _talking = false;
      if (!_disposed) notifyListeners();
    }
    if (played) return;
    _talking = false;
    // no clip (or it would not play): the words are on screen, and the screen reader says them
    announce?.call(reply.say);
    final wait = quiet?.call(reply.say) ?? Duration.zero;
    if (wait > Duration.zero) await Future<void>.delayed(wait);
  }

  /// One sentence from the microphone: null when there is no microphone (he is told), '' for silence.
  Future<String?> _hear(int run, {bool auto = false, bool first = false, bool Function()? skip}) async {
    if (micOk != true) {
      micOk = await ears.ready();
      if (_stale(run)) return null;
    }
    if (micOk != true) {
      if (first) return null; // the greeting comes next; the note follows it
      note = noMic;
      if (!auto) announce?.call(noMic);
      _show(VoicePhase.idle);
      return null;
    }
    if (skip?.call() ?? false) return '';
    heard = '';
    note = null;
    _show(VoicePhase.listening);
    cue?.call();
    String words;
    _hearing = true;
    try {
      words = (await ears.listen(
              mode: stage == 'complaint' ? VoiceListen.long : VoiceListen.sentence,
              onWords: (w) {
                if (_stale(run) || phase != VoicePhase.listening) return;
                heard = w;
                notifyListeners();
              }))
          .trim();
    } catch (_) {
      words = '';
    }
    if (!_stale(run)) _hearing = false;
    // the recogniser writes long; the server reads 300 letters
    return words.length > maxWords ? words.substring(0, maxWords) : words;
  }

  Future<void> _listen(int run, {bool auto = false}) async {
    final words = await _hear(run, auto: auto);
    if (_stale(run) || words == null) return;
    if (words.isEmpty) {
      final asked = _asked;
      if (auto && asked != null) {
        // the question said by itself and no answer: once more, then the goodbye (owner 2026-12-15)
        if (_silent++ == 0) {
          say = asked.say;
          note = null;
          await _speak(asked, run);
          if (_stale(run)) return;
          return _listen(run, auto: true);
        }
        return _bye(asked, run);
      }
      // silence after he pressed the microphone: it does not open by itself again, he presses it when ready
      note = nothingHeard;
      if (!auto) announce?.call(nothingHeard);
      return _show(VoicePhase.idle);
    }
    heard = words;
    await _send(words, run);
  }

  Future<void> _bye(VoiceReply asked, int run) async {
    _silent = 0;
    _asked = null;
    heard = '';
    note = null;
    say = byeText(callWord());
    await _speak(VoiceReply(session: asked.session, stage: 'bye', say: say, audio: asked.bye), run);
    if (_stale(run)) return;
    _show(VoicePhase.idle);
    onBye?.call();
  }

  /// the prices, the question, then his word (or a button) books it
  Future<void> _choose(VoiceReply reply, int run) async {
    final quote = this.quote;
    var got = const <VoiceChoice>[];
    // his favourite is looked up while the prices come
    _favLookup = favourite?.call(reply.order).catchError((Object _) => null);
    if (quote != null) {
      _show(VoicePhase.thinking);
      // the price comes from the app's own quote; a slow network gets a second try before the price screen
      for (var tries = 0; tries < 2 && got.isEmpty; tries++) {
        if (tries > 0) await Future<void>.delayed(retryQuote);
        if (_stale(run)) return;
        try {
          got = await quote(reply.order);
        } catch (_) {
          got = const [];
        }
        if (_stale(run)) return;
      }
    }
    if (got.isEmpty) {
      // no price came back: the price screen, as before
      _show(VoicePhase.done);
      return onDone(reply.order);
    }
    choices = got;
    _bookedAudio = reply.bookedAudio;
    _favAudio = reply.favAudio;
    // «تمام…» comes right after his word: it is on the phone before he says it
    mouth.prefetch([for (final a in [_bookedAudio, _favAudio]) if (a != null) a]);
    final one = got.length == 1;
    // the prices with their numbers in the same voice once recorded (else the fixed «اقتصادي ولا مفاوضة؟» line)
    final spoken = await api.said('prices', items: [for (final c in got.take(2)) {'key': c.key, 'price': c.amount}], currency: got.first.currency);
    if (_stale(run)) return;
    final ask = VoiceReply(
      session: reply.session,
      stage: 'choose',
      say: one ? '${got.first.name} بـ${got.first.price}. نطلبوه؟' : '${got[0].name} بـ${got[0].price} ولا ${got[1].name} بـ${got[1].price}؟',
      audio: (one ? reply.oneAudio : reply.audio) ?? spoken?.audio,
      parts: spoken?.parts ?? const [],
      bye: reply.bye,
      order: reply.order,
    );
    say = ask.say;
    note = null;
    await _speak(ask, run);
    if (_stale(run)) return;
    _asked = ask;
    await _listen(run, auto: true);
  }

  Future<void> _answer(String text, int run) async {
    if (stage == 'fav') {
      final c = _chosen!;
      if (VoiceChoice.refused(text)) return _booking(c, 0, run);
      if (VoiceChoice.yes(text)) return _booking(c, fav!.id, run);
      note = 'قول «ايوا» ولا «لا».';
      announce?.call(note!);
      return _listen(run, auto: true);
    }
    final c = VoiceChoice.heard(text, choices);
    if (c != null) return _book(c, run);
    if (VoiceChoice.refused(text)) {
      // «لا»: from the start, «لوين تبي تمشي؟»
      choices = const [];
      return start(fast: false);
    }
    note = 'قول ${[for (final c in choices) '«${c.name}»'].join(' ولا ')}، ولا اضغط على واحد.';
    announce?.call(note!);
    return _listen(run, auto: true);
  }

  /// the service is his: his favourite near is asked first, then it is booked
  Future<void> _book(VoiceChoice c, int run) async {
    VoiceFav? near;
    final lookup = _favLookup;
    _favLookup = null;
    if (lookup != null) {
      _show(VoicePhase.thinking);
      // a slow answer never holds his booking: 3 seconds at most
      near = await Future.any([lookup, Future<VoiceFav?>.delayed(const Duration(seconds: 3))]);
      if (_stale(run)) return;
    }
    if (near == null) return _booking(c, null, run);
    choices = const [];
    _chosen = c;
    fav = near;
    stage = 'fav';
    final ask = VoiceReply(session: _session ?? '', stage: 'fav', say: near.line, audio: _favAudio, bye: _asked?.bye, order: order);
    say = ask.say;
    note = null;
    heard = '';
    await _speak(ask, run);
    if (_stale(run)) return;
    _asked = ask;
    await _listen(run, auto: true);
  }

  Future<void> _booking(VoiceChoice c, int? favId, int run) async {
    choices = const [];
    _chosen = null;
    _asked = null;
    heard = '';
    note = null;
    say = booked;
    final line = VoiceReply(session: _session ?? '', stage: 'booked', say: booked, audio: _bookedAudio);
    final carry = this.carry;
    if (carry != null && line.audio != null) {
      _show(VoicePhase.done);
      carry(line);
      onBook?.call(order, c, favId);
      return;
    }
    await _speak(line, run);
    if (_stale(run)) return;
    _show(VoicePhase.done);
    onBook?.call(order, c, favId);
  }

  /// «ايوا، هو» / «لا، أي كابتن»
  Future<void> favAnswer(bool yes) async {
    final c = _chosen, f = fav;
    if (stage != 'fav' || c == null || f == null || phase == VoicePhase.done) return;
    final run = ++_run;
    _talking = false;
    _hearing = false;
    await Future.wait([ears.cancel(), mouth.stop()]);
    if (_stale(run)) return;
    return _booking(c, yes ? f.id : 0, run);
  }

  /// a service button
  Future<void> choose(VoiceChoice c) async {
    if (stage != 'choose' || choices.isEmpty || phase == VoicePhase.done) return;
    final run = ++_run;
    _talking = false;
    _hearing = false;
    await Future.wait([ears.cancel(), mouth.stop()]);
    if (_stale(run)) return;
    return _book(c, run);
  }

  Future<void> _send(String text, int run) async {
    if (onCancelSearch?.call(text) ?? false) return _show(VoicePhase.done);
    if ((stage == 'choose' && choices.isNotEmpty) || (stage == 'fav' && _chosen != null)) return _answer(text, run);
    _silent = 0;
    _show(VoicePhase.thinking);
    final answer = await api.turn(_session, text, here());
    if (_stale(run)) return;
    await _take(answer, run);
  }

  /// the big button: opens the microphone, or ends the sentence when it is open; while the assistant
  /// talks it cuts the clip and listens
  Future<void> micTap() async {
    switch (phase) {
      case VoicePhase.listening:
        return ears.stop();
      case VoicePhase.speaking:
      case VoicePhase.idle:
        final run = ++_run;
        _silent = 0;
        _talking = false;
        await mouth.stop();
        if (_stale(run)) return;
        return _listen(run);
      case VoicePhase.failed:
        return retry();
      case VoicePhase.starting:
      case VoicePhase.thinking:
      case VoicePhase.done:
        return;
    }
  }

  /// a typed sentence (the keyboard button, or no microphone)
  Future<void> type(String text) async {
    final words = text.trim();
    if (words.isEmpty || busy || closed) return;
    final run = ++_run;
    _talking = false;
    _hearing = false;
    await Future.wait([ears.cancel(), mouth.stop()]);
    if (_stale(run)) return;
    heard = words;
    note = null;
    await _send(words, run);
  }

  /// «نأكدوا ✅»
  Future<void> confirm() async {
    final session = _session;
    if (!waitsForYes || session == null) return;
    final run = ++_run;
    _talking = false;
    _show(VoicePhase.thinking);
    _hearing = false;
    await Future.wait([ears.cancel(), mouth.stop()]);
    if (_stale(run)) return;
    final answer = await api.confirm(session);
    if (_stale(run)) return;
    await _take(answer, run);
  }

  /// a tap on a «جيب لي» card: the same as saying it
  Future<void> pick(String type, int id) => _jibliTap((session) => api.pick(session, type, id, here()));

  /// «حدّد مكان الحوش» / «حدّده على الخريطة»: the point he set on the app's map (owner 2026-12-19)
  Future<void> pinPlace(VoiceFound place) => _jibliTap((session) => api.place(session, place, here()));

  /// a tap during «جيب لي»: the talk goes on from the server's answer, nothing is heard or said meanwhile
  Future<void> _jibliTap(Future<VoiceAnswer> Function(String session) send) async {
    final session = _session;
    if (jibli == null || session == null || busy || closed) return;
    final run = ++_run;
    _talking = false;
    _hearing = false;
    _silent = 0;
    _show(VoicePhase.thinking);
    await Future.wait([ears.cancel(), mouth.stop()]);
    if (_stale(run)) return;
    final answer = await send(session);
    if (_stale(run)) return;
    await _take(answer, run);
  }

  /// «لا، عاود»
  Future<void> refuse() => waitsForYes ? type('لا') : Future<void>.value();

  /// after a failure: the greeting again when there is no conversation, else the microphone
  Future<void> retry() async {
    if (closed) return;
    if (_session == null) return start(fast: _fast);
    final run = ++_run;
    return _listen(run);
  }

  @override
  void dispose() {
    _disposed = true;
    _run++;
    // only its own listening: the home screen may already be listening for «يا تاكسيستا» again
    if (_hearing) unawaited(ears.cancel());
    mouth.sounding.removeListener(_sound);
    unawaited(mouth.stop().whenComplete(mouth.dispose));
    super.dispose();
  }
}
