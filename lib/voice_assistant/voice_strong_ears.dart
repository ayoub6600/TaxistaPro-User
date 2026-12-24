import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'voice_assistant_api.dart';
import 'voice_blind.dart';
import 'voice_ears.dart';

/// The microphone as the strong ear needs it: one short recording at a time. Tests give a fake.
abstract class VoiceTape {
  /// the microphone is allowed (asks once, by the phone's own question)
  Future<bool> allowed();

  /// starts recording; [onLevel] hears how loud it is, in dBFS (0 the loudest), every [every]
  Future<void> start(void Function(double db) onLevel);

  /// ends it and gives the sound; the file is gone from the phone when this completes
  Future<Uint8List?> stop();

  /// ends it and throws the sound away
  Future<void> drop();

  static const every = Duration(milliseconds: 100);
}

class PhoneTape implements VoiceTape {
  AudioRecorder? _recorder;
  StreamSubscription<Amplitude>? _levels;
  String? _path;

  AudioRecorder get _mic => _recorder ??= AudioRecorder();

  @override
  Future<bool> allowed() => _mic.hasPermission();

  @override
  Future<void> start(void Function(double db) onLevel) async {
    final path = '${(await getTemporaryDirectory()).path}/taxista_ear_${DateTime.now().microsecondsSinceEpoch}.m4a';
    _path = path;
    await _mic.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        bitRate: 32000,
        sampleRate: 16000,
        numChannels: 1,
        // Android's microphone tuned for speech; the car's noise is left to the server, which hears past it better
        androidConfig: AndroidRecordConfig(audioSource: AndroidAudioSource.voiceRecognition),
      ),
      path: path,
    );
    await _levels?.cancel();
    _levels = _mic.onAmplitudeChanged(VoiceTape.every).listen((a) => onLevel(a.current));
  }

  @override
  Future<Uint8List?> stop() async {
    await _levels?.cancel();
    _levels = null;
    try {
      final path = await _mic.stop() ?? _path;
      return path == null ? null : await File(path).readAsBytes();
    } finally {
      await _erase();
    }
  }

  @override
  Future<void> drop() async {
    await _levels?.cancel();
    _levels = null;
    try {
      await _mic.stop();
    } finally {
      await _erase();
    }
  }

  Future<void> _erase() async {
    final path = _path;
    _path = null;
    if (path == null) return;
    try {
      await File(path).delete();
    } catch (_) {
      // never written
    }
  }
}

/// When a sentence is over, from how loud it is alone: it learns the quiet of the place (a car's hum is quiet too) and
/// waits for a real pause after real speech.
class VoicePause {
  VoicePause({this.mode = VoiceListen.sentence, this.blind = false});

  final VoiceListen mode;
  final bool blind;

  /// nobody spoke this long: nothing to send
  static const firstWord = Duration(seconds: 6);

  /// louder than the place by this much is speech
  static const _over = 9.0;

  double? _floor;
  Duration _at = Duration.zero, _spoken = Duration.zero, _quiet = Duration.zero;

  /// he said something (a knock or a cough is shorter)
  bool get spoke => _spoken >= const Duration(milliseconds: 300);

  Duration get pause {
    final base = mode == VoiceListen.long ? const Duration(milliseconds: 2500) : Duration(milliseconds: _spoken < const Duration(milliseconds: 900) ? 1500 : 1250);
    return blind ? base + const Duration(milliseconds: 700) : base;
  }

  Duration get _longest => mode == VoiceListen.long ? const Duration(seconds: 50) : const Duration(seconds: 15);

  /// one reading; true: the listening is over (see [spoke])
  bool hear(double db, [Duration step = VoiceTape.every]) {
    _at += step;
    if (!db.isFinite || db < -90) db = -90;
    final floor = _floor ??= math.min(db, -30);
    // down at once, up slowly: speech does not become the quiet of the place
    _floor = db < floor ? floor + (db - floor) * 0.5 : floor + math.min(db - floor, 6) * 0.01;
    if (db > math.max(_floor! + _over, -52)) {
      _spoken += step;
      _quiet = Duration.zero;
    } else {
      _quiet += step;
      // a knock is forgotten
      if (!spoke && _quiet > const Duration(milliseconds: 600)) _spoken = Duration.zero;
    }
    if (_at >= _longest) return true;
    return spoke ? _quiet >= pause : _at >= firstWord;
  }
}

/// «نبي لاقط قوي جدا» (owner 2026-12-24): his sentence is recorded and written down by the server's ear, which knows the
/// city's areas. The phone's own recogniser stays for the wake word, and for every time the server cannot listen.
/// The recording is erased as soon as it is read, here and there.
class StrongEars implements VoiceEars {
  StrongEars({VoiceEars? phone, VoiceTape? tape, this.send}) : _phone = phone ?? PhoneEars.shared, _tape = tape ?? PhoneTape();

  static final StrongEars shared = StrongEars();

  static const _pref = 'voice_strong_ear';

  /// the server's ear is open (its last greeting said so)
  static bool on = false;
  static bool _read = false;

  /// after a failure the phone's ear is used for this long
  static const rest = Duration(minutes: 3);

  /// tests move the clock
  static DateTime Function() now = DateTime.now;

  /// what is shown while the words are being written
  static const writing = '…';

  final VoiceEars _phone;
  final VoiceTape _tape;

  /// the server's answer: his words, '' for silence, null when it could not listen (tests replace it)
  final Future<String?> Function(Uint8List sound)? send;

  DateTime? _resting;
  int _run = 0;
  Completer<void>? _over; // the recording now: completed when he stopped talking
  bool _dropped = false;

  static Future<void> set(bool open) async {
    _read = true;
    if (on == open) return;
    on = open;
    try {
      await (await SharedPreferences.getInstance()).setBool(_pref, open);
    } catch (_) {
      // for this run only
    }
  }

  static Future<void> _load() async {
    if (_read) return;
    try {
      final kept = (await SharedPreferences.getInstance()).getBool(_pref) ?? false;
      if (!_read) on = kept;
    } catch (_) {
      // the phone's ear
    }
    _read = true;
  }

  bool get _strong => on && (_resting == null || now().isAfter(_resting!));

  @override
  Future<bool> ready() async {
    await _load();
    if (!_strong) return _phone.ready();
    try {
      if (await _tape.allowed()) return true;
    } catch (_) {
      return _phone.ready();
    }
    return false;
  }

  @override
  Future<bool> warm() => _phone.warm();

  @override
  Future<String> listen({required void Function(String words) onWords, VoiceListen mode = VoiceListen.sentence, void Function(List<String> others)? onOthers}) async {
    await _load();
    await _letGo();
    final run = ++_run;
    if (mode == VoiceListen.wake || !_strong) return _listenPhone(run, onWords, mode, onOthers);

    final over = _over = Completer<void>();
    _dropped = false;
    final pause = VoicePause(mode: mode, blind: VoiceBlind.on.value);
    void end() {
      if (!over.isCompleted) over.complete();
    }

    try {
      // one microphone: the phone's recogniser lets go of it first
      await _phone.cancel();
      if (run != _run) return '';
      await _tape.start((db) {
        if (pause.hear(db)) end();
      });
    } catch (_) {
      _over = null;
      _resting = now().add(rest);
      await _quiet(_tape.drop);
      return run == _run ? await _listenPhone(run, onWords, mode, onOthers) : '';
    }
    // a recorder that says nothing about loudness still ends
    final longest = Timer(Duration(seconds: mode == VoiceListen.long ? 52 : 17), end);
    await over.future;
    longest.cancel();
    if (_over == over) _over = null;
    if (_dropped || !pause.spoke) {
      await _quiet(_tape.drop);
      return '';
    }
    Uint8List? sound;
    try {
      sound = await _tape.stop();
    } catch (_) {
      sound = null;
    }
    if (run != _run) return '';
    if (sound == null || sound.isEmpty) return '';
    onWords(writing);
    final words = await (send ?? VoiceAssistantApi().ear)(sound);
    if (run != _run) return '';
    if (words == null) _resting = now().add(rest); // the question is asked again, and the phone's ear hears the answer
    onWords(words ?? '');
    return words ?? '';
  }

  Future<String> _listenPhone(int run, void Function(String) onWords, VoiceListen mode, void Function(List<String>)? onOthers) async {
    if (mode != VoiceListen.wake && !await _phone.ready()) return '';
    return run == _run ? await _phone.listen(onWords: onWords, mode: mode, onOthers: onOthers) : '';
  }

  /// the recording before this one is thrown away
  Future<void> _letGo() async {
    final over = _over;
    if (over == null) return;
    _dropped = true;
    _over = null;
    if (!over.isCompleted) over.complete();
    await _quiet(_tape.drop);
  }

  @override
  Future<void> stop() async {
    final over = _over;
    if (over == null) return _phone.stop();
    if (!over.isCompleted) over.complete();
  }

  @override
  Future<void> cancel() async {
    _run++;
    await _letGo();
    await _phone.cancel();
  }

  static Future<void> _quiet(Future<void> Function() call) async {
    try {
      await call();
    } catch (_) {
      // nothing was recording
    }
  }
}
