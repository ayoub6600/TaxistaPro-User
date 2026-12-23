import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

/// The sound of the assistant's call about a missing item (contract §13.5): its ring, its clips, and the rider's
/// voice. Each is a small interface with the phone's own behind it; tests give fakes.

/// The incoming call rings: the app's own notification tone again and again, and the phone shakes with it.
abstract class MissingCallRing {
  /// a new one per call (tests give a silent one)
  static MissingCallRing Function() make = PhoneCallRing.new;

  void start();
  void stop();
}

class PhoneCallRing implements MissingCallRing {
  /// a sound the app already ships (a patch cannot add one)
  static const tone = 'audio/notification_sound.mp3';
  static const shake = Duration(milliseconds: 1400);

  AudioPlayer? _player;
  Timer? _shake;

  @override
  void start() {
    stop();
    unawaited(HapticFeedback.vibrate());
    _shake = Timer.periodic(shake, (_) => unawaited(HapticFeedback.vibrate()));
    try {
      final p = _player = AudioPlayer();
      unawaited(() async {
        try {
          // the phone on silent stays silent: it only shakes
          await p.setAudioContext(AudioContextConfig(respectSilence: true).build());
          await p.setReleaseMode(ReleaseMode.loop);
          await p.play(AssetSource(tone));
        } catch (_) {
          // a phone that cannot play it still shakes
        }
      }());
    } catch (_) {
      // no player on this phone: the shake alone
    }
  }

  @override
  void stop() {
    _shake?.cancel();
    _shake = null;
    final p = _player;
    _player = null;
    if (p != null) {
      unawaited(() async {
        try {
          await p.stop();
          await p.dispose();
        } catch (_) {
          // it was not playing
        }
      }());
    }
  }
}

/// Plays the assistant's clips one at a time.
abstract class MissingCallMouth {
  /// a new one per call
  static MissingCallMouth Function() make = JibliClipMouth.new;

  /// starts fetching the clips about to be played, so the pieces of a sentence follow each other without a gap
  void prefetch(Iterable<String> urls);

  /// plays the clip to its end (or until [stop]): false when it could not be played
  Future<bool> play(String url);

  Future<void> stop();

  void dispose();
}

/// [MissingCallMouth] over the app's audio player (the one the voice messages use). A clip is fetched once into
/// the phone's temporary folder and played from there; one that is slow to arrive is streamed instead.
class JibliClipMouth implements MissingCallMouth {
  JibliClipMouth({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  final AudioPlayer _player = AudioPlayer();
  final Map<String, Future<File?>> _files = {};
  StreamSubscription<void>? _ended;
  Completer<bool>? _playing;
  bool _voiced = false;

  static const fetchFor = Duration(seconds: 6);
  static const waitFor = Duration(milliseconds: 1200);

  static Directory get _folder => Directory('${Directory.systemTemp.path}/jibli_call');

  @override
  void prefetch(Iterable<String> urls) {
    for (final u in urls) {
      _file(u);
    }
  }

  Future<File?> _file(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme || !uri.scheme.startsWith('http')) return Future.value(null);
    return _files[url] ??= () async {
      try {
        final r = await _client.get(uri).timeout(fetchFor);
        if (r.statusCode != 200 || r.bodyBytes.isEmpty) return null;
        await _folder.create(recursive: true);
        final dot = uri.path.lastIndexOf('.');
        final ext = dot < 0 || uri.path.length - dot > 6 ? '.mp3' : uri.path.substring(dot);
        final file = File('${_folder.path}/${url.hashCode.toUnsigned(32).toRadixString(16)}_${url.length}$ext');
        await file.writeAsBytes(r.bodyBytes, flush: true);
        return file;
      } catch (_) {
        return null;
      }
    }();
  }

  @override
  Future<bool> play(String url) async {
    await stop();
    final clip = _playing = Completer<bool>();
    _ended ??= _player.onPlayerComplete.listen((_) => _end(_playing, true));
    try {
      if (!_voiced) {
        // a voice he answered: heard like a call, also after the ring kept the phone's silence (iOS shares one session)
        _voiced = true;
        try {
          await _player.setAudioContext(AudioContextConfig().build());
        } catch (_) {
          // the phone's default is fine
        }
        if (_playing != clip) return await clip.future;
      }
      final file = await _file(url).timeout(waitFor, onTimeout: () => null);
      if (_playing != clip) return await clip.future; // stopped while it was arriving
      await _player.play(file != null ? DeviceFileSource(file.path) : UrlSource(url)).timeout(const Duration(seconds: 8));
    } catch (_) {
      _end(clip, false);
    }
    // a clip is a few seconds long: a player that never says it ended does not hold the call
    return clip.future.timeout(const Duration(seconds: 20), onTimeout: () {
      if (_playing == clip) _playing = null;
      return true;
    });
  }

  void _end(Completer<bool>? clip, bool ok) {
    if (clip == null || clip.isCompleted) return;
    if (_playing == clip) _playing = null;
    clip.complete(ok);
  }

  @override
  Future<void> stop() async {
    _end(_playing, false);
    try {
      await _player.stop();
    } catch (_) {
      // nothing was playing
    }
  }

  @override
  void dispose() {
    _end(_playing, false);
    unawaited(_ended?.cancel());
    unawaited(_player.dispose());
    for (final f in _files.values) {
      unawaited(f.then((file) async {
        try {
          await file?.delete();
        } catch (_) {
          // already gone
        }
      }));
    }
    _files.clear();
  }
}

/// Hears the rider on the call. This line of the app has no speech recognition: [NoEars] hears nothing and the
/// call is answered with its buttons. The line with «احكي مع تاكسيستا» gives the phone's own recogniser.
abstract class MissingCallEars {
  /// a new one per call
  static MissingCallEars Function() make = () => const NoEars();

  /// can this phone listen now, without asking him anything (the microphone already allowed)
  Future<bool> ready();

  /// one sentence, or '' when nothing was heard. Always completes; never called while a clip plays.
  /// [enough]: asked with his words so far; true means an answer is in them, and the sentence may end as soon
  /// as they stay still a moment (an answer is a word or two: «تمام», «شيلها»).
  Future<String> hear({bool Function(String words)? enough});

  /// stops listening at once (he tapped a button, the call ends)
  Future<void> quiet();
}

class NoEars implements MissingCallEars {
  const NoEars();

  @override
  Future<bool> ready() async => false;

  @override
  Future<String> hear({bool Function(String words)? enough}) async => '';

  @override
  Future<void> quiet() async {}
}

/// What he said on the call, matched to the case's own `keywords` (accept · second · remove · cancel).
class MissingCallWords {
  MissingCallWords._();

  static final _marks = RegExp('[\u064B-\u065F\u0670\u0640\u200B-\u200F\u202A-\u202E\u2066-\u2069\uFEFF]');
  static final _notLetters = RegExp(r'[^\p{L}\p{N}\s]+', unicode: true);
  static const _fold = {'أ': 'ا', 'إ': 'ا', 'آ': 'ا', 'ٱ': 'ا', 'ى': 'ي', 'ة': 'ه', 'ؤ': 'و', 'ئ': 'ي', 'ء': ''};

  static List<String> _plain(String text) {
    final out = <String>[];
    for (final w in text.replaceAll(_marks, '').replaceAll(_notLetters, ' ').split(RegExp(r'\s+'))) {
      final b = StringBuffer();
      for (final rune in w.runes) {
        final c = String.fromCharCode(rune);
        b.write(_fold[c] ?? c);
      }
      final n = b.toString().toLowerCase();
      if (n.isNotEmpty) out.add(n);
    }
    return out;
  }

  /// A sentence as comparable words: no marks, no punctuation, the letters a phone writes several ways made
  /// one. The line with the voice assistant gives its own (the same rule its other screens use).
  static List<String> Function(String text) words = _plain;

  static String _line(String text) => ' ${words(text).join(' ')} ';

  /// the answer in [said], or null when nothing of [keywords] is in it («ما فهمتش عليك»)
  static String? match(String said, Map<String, List<String>> keywords) {
    final line = _line(said);
    if (line.trim().isEmpty) return null;
    final at = <String, int>{};
    for (final action in const ['accept', 'second', 'remove', 'cancel']) {
      for (final k in keywords[action] ?? const <String>[]) {
        final key = _line(k);
        if (key.trim().isEmpty) continue;
        final i = line.lastIndexOf(key);
        // whole words only («تلغيش» is not «الغي»); the last place a word of this answer was said
        if (i >= 0 && i + key.length - 1 > (at[action] ?? -1)) at[action] = i + key.length - 1;
      }
    }
    if (at.isEmpty) return null;
    // «بدّلها بالثاني», «الثاني تمام»: the second substitute, whatever yes-word is around it
    if (at.containsKey('second') && !at.containsKey('remove') && !at.containsKey('cancel')) return 'second';
    // else what he said last («تمام… لا، شيلها» is «شيلها»)
    return (at.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
  }
}
