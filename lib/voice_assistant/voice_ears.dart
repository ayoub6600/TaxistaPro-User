import 'dart:async';

import 'package:speech_to_text/speech_to_text.dart';

import 'voice_blind.dart';

/// How the phone listens.
enum VoiceListen {
  /// one sentence said to the assistant: it ends about a second after he stops talking
  sentence,

  /// the home screen waiting for «يا تاكسيستا»: a long quiet session, ended by whoever started it
  wake,

  /// his complaint (owner 2026-12-17): a long story, over when he stops talking for 2.5 s
  long,
}

/// The phone's own speech recognition, one sentence at a time. Tests give a fake.
abstract class VoiceEars {
  /// asks for the microphone (once, by the phone's own question): false when the rider refused or the
  /// phone cannot recognise speech. Asked again on the next try: he may have allowed it in the settings.
  Future<bool> ready();

  /// Prepares the recogniser ahead of the first press, only when the permission is already there (never
  /// asks): true when it is ready.
  Future<bool> warm();

  /// One sentence: [onWords] with what is heard so far; the result is the whole sentence, or '' when
  /// nothing was heard. Always completes. [onOthers]: the recogniser's other guesses for the same words, when
  /// it has some (Apple gives several once a stretch of speech settles): «يا تاكسيستا» may be in one of them.
  Future<String> listen({required void Function(String words) onWords, VoiceListen mode = VoiceListen.sentence, void Function(List<String> others)? onOthers});

  /// he finished: what was heard so far is the sentence
  Future<void> stop();

  /// throws the sentence away (the listening ends with '')
  Future<void> cancel();
}

/// [VoiceEars] over the speech_to_text plugin (Apple's and Google's recognisers), in Arabic. One for the
/// whole app (the plugin itself is one): the home screen prepares it, the assistant's page uses it.
class PhoneEars implements VoiceEars {
  PhoneEars._();
  static final PhoneEars shared = PhoneEars._();

  /// he gets this long to start talking
  static const firstWord = Duration(seconds: 6);

  /// the sentence is over this long after his last word («send as soon as he pauses»)
  static const pause = Duration(milliseconds: 1200);

  /// a sentence that stops on «لـ…», «نبي نمشي…» or «جزيرة…» is not over: he is thinking of the place
  /// (owner 2026-12-15: «نبي نمشي لي» was sent before the place)
  static const unfinished = Duration(milliseconds: 2600);

  /// his complaint ends this long after his last word
  static const longPause = Duration(milliseconds: 2500);

  static final _dangling = RegExp(r'^(ل|لل|لي|لـ|الي|الى|إلى|لين|لعند|عند|من|في|فى|و|يا|نبي|نبو|ابي|نبغي|نمشي|امشي|بنمشي|نروح|نوصل|'
      r'وصلني|ودّيني|وديني|جيبلي|جنب|قدام|حذا|قرب|اسمها|اسمه|شارع|حي|جزيرة|جزيره|سوق|مستشفى|مستشفي|جامع|مدرسة|مدرسه|كلية|كليه|'
      r'جامعة|جامعه|محطة|محطه|دوار|مطعم|مقهى|قهوة|فندق|عمارة|عماره|منطقة|منطقه|طريق|كوبري|مول|مركز|بيت|حوش|الدار|تاكسي|تكسي)$');

  /// how long after his last word the sentence ends; «وضع الكفيف» gives him more time
  static Duration pauseAfter(String words, {bool blind = false}) {
    final w = words.trim().split(RegExp(r'\s+'));
    final last = w.isEmpty ? '' : w.last.replaceAll(RegExp('[\u064B-\u065F\u0640.,،؟?!]'), '');
    final open = last.isEmpty || _dangling.hasMatch(last) || (w.length == 1 && last.length <= 4);
    final base = open ? unfinished : pause;
    return blind ? base + const Duration(milliseconds: 700) : base;
  }

  /// A sentence that was just ended still sends its last words and its «done» for a moment (and on iPhone
  /// its late end closes whatever is listening then): the next sentence starts after them.
  static const afterStop = Duration(milliseconds: 1000), afterCancel = Duration(milliseconds: 500);

  final SpeechToText _stt = SpeechToText();

  /// the phone is asked for on-device recognition while the home waits for the call (tests read it)
  bool get onDevice => _onDevice;
  bool _ready = false;
  String? _locale;
  Completer<String>? _sentence;
  bool _open = false; // the recogniser is on this sentence: what it says now is about it
  String _last = '';
  Timer? _pause;
  Completer<void>? _settling; // the sentence before is still ending

  /// the wake listening asks the phone to recognise on the device itself; a phone that cannot is not asked again
  bool _onDevice = true;

  /// the recogniser said it is listening to this sentence
  bool _started = false;

  /// a recogniser that has not said it listens this long after it was asked never will (Apple's refuses
  /// quietly while its last session is still closing): the sentence ends empty and is asked again
  static const startFor = Duration(milliseconds: 1500);

  /// the phone says it cannot recognise on the device (not a passing failure: those are tried again as they were)
  static bool noOnDevice(Object error) {
    final text = (error is ListenFailedException ? '${error.message} ${error.details}' : '$error').toLowerCase();
    return text.contains('on device') || text.contains('ondevice');
  }

  /// The Arabic the phone's recogniser has, the nearest to Libya first. Apple has one Arabic (ar-SA);
  /// Google has many. The phone's own spelling of the id is kept (ar_SA or ar-SA).
  static String pickLocale(Iterable<String> ids) {
    final arabic = [for (final id in ids) if (RegExp(r'^ar([_-]|$)', caseSensitive: false).hasMatch(id)) id];
    for (final country in const ['LY', 'SA', 'EG', 'TN']) {
      for (final id in arabic) {
        if (id.toUpperCase().endsWith(country)) return id;
      }
    }
    return arabic.isNotEmpty ? arabic.first : 'ar_SA';
  }

  @override
  Future<bool> ready() async {
    if (_ready) return true;
    try {
      final ok = await _stt.initialize(
          onStatus: _status,
          onError: (_) {
            if (_open) _finish(_sentence);
          },
          finalTimeout: const Duration(milliseconds: 700));
      if (!ok) return false;
      List<String> ids = const [];
      try {
        ids = [for (final l in await _stt.locales()) l.localeId];
      } catch (_) {
        // the list could not be read: the default Arabic below
      }
      _locale = pickLocale(ids);
      return _ready = true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> warm() async {
    if (_ready) return true;
    try {
      // initialize() would show the phone's permission question: only a rider who already said yes is prepared
      if (!await _stt.hasPermission) return false;
    } catch (_) {
      return false;
    }
    return ready();
  }

  @override
  Future<String> listen({required void Function(String words) onWords, VoiceListen mode = VoiceListen.sentence, void Function(List<String> others)? onOthers}) async {
    await cancel();
    if (!_ready) return '';
    final sentence = _sentence = Completer<String>();
    _last = '';
    final wake = mode == VoiceListen.wake;
    final settling = _settling;
    if (settling != null) {
      await settling.future;
      if (_sentence != sentence) return sentence.future; // cancelled while it waited
    }

    Future<void> start(bool onDevice) => _stt.listen(
          onResult: (r) {
            if (_sentence != sentence || sentence.isCompleted) return;
            _last = r.recognizedWords;
            onWords(_last);
            if (onOthers != null && r.alternates.length > 1) {
              onOthers([for (final a in r.alternates.skip(1)) a.recognizedWords]);
            }
            if (r.finalResult) return _finish(sentence);
            if (wake || _last.trim().isEmpty) return;
            // he is talking: the sentence ends at his first real pause, without waiting for the recogniser
            _pause?.cancel();
            _pause = Timer(mode == VoiceListen.long ? longPause : pauseAfter(_last, blind: VoiceBlind.on.value), () {
              _finish(sentence);
              unawaited(_end(_stt.stop, afterStop));
            });
          },
          listenOptions: SpeechListenOptions(
            partialResults: true,
            cancelOnError: true,
            listenMode: ListenMode.dictation,
            localeId: _locale,
            onDevice: onDevice,
            // the wake session runs as long as the phone lets it (Apple: about a minute) and is started again
            pauseFor: wake ? null : firstWord,
            listenFor: wake || mode == VoiceListen.long ? const Duration(seconds: 55) : const Duration(seconds: 30),
          ),
        );

    if (!wake) {
      // nobody talks: the sentence is empty (the recogniser does not always say so by itself)
      _pause = Timer(firstWord + const Duration(milliseconds: 800), () {
        _finish(sentence);
        unawaited(_end(_stt.cancel, afterCancel));
      });
    }
    _open = true;
    _started = false;
    try {
      await start(wake && _onDevice);
    } catch (e) {
      // this phone does not recognise Arabic on the device: through the phone's own service from now on.
      // Any other failure (the last session still closing) is tried once more the same way.
      if (wake && _onDevice && noOnDevice(e)) _onDevice = false;
      await _quiet(_stt.cancel);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      try {
        if (_sentence == sentence) await start(wake && _onDevice);
      } catch (_) {
        _finish(sentence);
      }
    }
    Timer(startFor, () {
      if (_sentence != sentence || sentence.isCompleted || _started || _stt.isListening) return;
      _finish(sentence);
      unawaited(_quiet(_stt.cancel));
    });
    // the recogniser always ends by itself; this is only for a phone whose recogniser never says so
    return sentence.future.timeout(Duration(seconds: wake ? 65 : 40), onTimeout: () {
      if (_sentence == sentence) {
        _sentence = null;
        _open = false;
        _pause?.cancel();
        unawaited(_end(_stt.cancel, afterCancel));
      }
      return _last;
    });
  }

  void _status(String status) {
    if (status == SpeechToText.listeningStatus && _open) _started = true;
    if (status == SpeechToText.doneStatus && _open) _finish(_sentence);
  }

  void _finish(Completer<String>? sentence) {
    if (sentence == null || sentence.isCompleted) return;
    if (_sentence == sentence) {
      _sentence = null;
      _open = false;
      _pause?.cancel();
    }
    sentence.complete(_last);
  }

  /// tells the recogniser to end, and keeps the next sentence away until its last words have come
  Future<void> _end(Future<void> Function() how, Duration settle) {
    final settling = _settling = Completer<void>();
    Timer(settle, () {
      if (_settling == settling) _settling = null;
      settling.complete();
    });
    return _quiet(how);
  }

  @override
  Future<void> stop() async {
    final sentence = _sentence;
    if (sentence == null) return;
    if (!_open) return _finish(sentence); // the recogniser had not started on it: nothing was said
    await _end(_stt.stop, afterStop);
    // the final words normally follow at once; a recogniser that stays silent still ends the sentence
    unawaited(Future<void>.delayed(const Duration(milliseconds: 900), () => _finish(sentence)));
  }

  @override
  Future<void> cancel() async {
    final sentence = _sentence;
    final open = _open;
    _sentence = null;
    _open = false;
    _pause?.cancel();
    if (sentence != null && !sentence.isCompleted) sentence.complete('');
    // a sentence the recogniser was on is waited after; else this only clears what the plugin kept
    await (open ? _end(_stt.cancel, afterCancel) : _quiet(_stt.cancel));
  }

  static Future<void> _quiet(Future<void> Function() call) async {
    try {
      await call();
    } catch (_) {
      // the recogniser was not running
    }
  }
}
