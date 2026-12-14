import 'dart:async';

import 'package:speech_to_text/speech_to_text.dart';

/// How the phone listens.
enum VoiceListen {
  /// one sentence said to the assistant: it ends about a second after he stops talking
  sentence,

  /// the home screen waiting for «يا تاكسيستا»: a long quiet session, ended by whoever started it
  wake,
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
  /// nothing was heard. Always completes.
  Future<String> listen({required void Function(String words) onWords, VoiceListen mode = VoiceListen.sentence});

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

  final SpeechToText _stt = SpeechToText();

  /// the phone is asked for on-device recognition while the home waits for the call (tests read it)
  bool get onDevice => _onDevice;
  bool _ready = false;
  String? _locale;
  Completer<String>? _sentence;
  String _last = '';
  Timer? _pause;

  /// the wake listening asks the phone to recognise on the device itself; a phone that cannot is not asked again
  bool _onDevice = true;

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
      final ok = await _stt.initialize(onStatus: _status, onError: (_) => _finish(_sentence), finalTimeout: const Duration(milliseconds: 700));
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
  Future<String> listen({required void Function(String words) onWords, VoiceListen mode = VoiceListen.sentence}) async {
    await cancel();
    if (!_ready) return '';
    final sentence = _sentence = Completer<String>();
    _last = '';
    final wake = mode == VoiceListen.wake;

    Future<void> start(bool onDevice) => _stt.listen(
          onResult: (r) {
            if (_sentence != sentence || sentence.isCompleted) return;
            _last = r.recognizedWords;
            onWords(_last);
            if (r.finalResult) return _finish(sentence);
            if (wake || _last.trim().isEmpty) return;
            // he is talking: the sentence ends at his first real pause, without waiting for the recogniser
            _pause?.cancel();
            _pause = Timer(pause, () {
              _finish(sentence);
              unawaited(_quiet(_stt.stop));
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
            listenFor: wake ? const Duration(seconds: 55) : const Duration(seconds: 30),
          ),
        );

    if (!wake) {
      // nobody talks: the sentence is empty (the recogniser does not always say so by itself)
      _pause = Timer(firstWord + const Duration(milliseconds: 800), () {
        _finish(sentence);
        unawaited(_quiet(_stt.cancel));
      });
    }
    try {
      await start(wake && _onDevice);
    } catch (_) {
      if (wake && _onDevice) {
        // this phone does not recognise Arabic on the device: through the phone's own service from now on
        _onDevice = false;
        await _quiet(_stt.cancel);
        await Future<void>.delayed(const Duration(milliseconds: 200));
        try {
          if (_sentence == sentence) await start(false);
        } catch (_) {
          _finish(sentence);
        }
      } else {
        _finish(sentence);
      }
    }
    // the recogniser always ends by itself; this is only for a phone whose recogniser never says so
    return sentence.future.timeout(Duration(seconds: wake ? 65 : 40), onTimeout: () {
      if (_sentence == sentence) _sentence = null;
      _pause?.cancel();
      unawaited(_quiet(_stt.cancel));
      return _last;
    });
  }

  void _status(String status) {
    if (status == SpeechToText.doneStatus) _finish(_sentence);
  }

  void _finish(Completer<String>? sentence) {
    if (sentence == null || sentence.isCompleted) return;
    if (_sentence == sentence) {
      _sentence = null;
      _pause?.cancel();
    }
    sentence.complete(_last);
  }

  @override
  Future<void> stop() async {
    final sentence = _sentence;
    await _quiet(_stt.stop);
    // the final words normally follow at once; a recogniser that stays silent still ends the sentence
    if (sentence != null) unawaited(Future<void>.delayed(const Duration(milliseconds: 900), () => _finish(sentence)));
  }

  @override
  Future<void> cancel() async {
    final sentence = _sentence;
    _sentence = null;
    _pause?.cancel();
    if (sentence != null && !sentence.isCompleted) sentence.complete('');
    await _quiet(_stt.cancel);
  }

  static Future<void> _quiet(Future<void> Function() call) async {
    try {
      await call();
    } catch (_) {
      // the recogniser was not running
    }
  }
}
