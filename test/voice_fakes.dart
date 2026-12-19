import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:taxista/voice_assistant/voice_assistant_api.dart';
import 'package:taxista/voice_assistant/voice_ears.dart';
import 'package:taxista/voice_assistant/voice_mouth.dart';

/// The voice assistant's fakes, shared by its tests: the phone's recogniser, the audio player and the server.

/// the phone's speech recognition: the test says what the rider says
class FakeEars implements VoiceEars {
  bool allowed = true;

  /// the permission is already there (the recogniser may be prepared without asking)
  bool granted = true;
  int asked = 0, warmed = 0, listens = 0, stops = 0, cancels = 0;
  final modes = <VoiceListen>[];
  Completer<String>? _open;
  void Function(String words)? _words;
  void Function(List<String> others)? _others;
  String _soFar = '';

  /// the recogniser's other guesses for what was just heard
  void others(List<String> guesses) => _others?.call(guesses);

  bool get open => _open != null;

  /// the phone's own question is on screen: the answer waits
  Completer<void>? asking;

  @override
  Future<bool> ready() async {
    asked++;
    if (asking != null) await asking!.future;
    return allowed;
  }

  @override
  Future<bool> warm() async {
    warmed++;
    return granted && allowed;
  }

  @override
  Future<String> listen({required void Function(String words) onWords, VoiceListen mode = VoiceListen.sentence, void Function(List<String> others)? onOthers}) {
    _end(''); // the phone has one recogniser: a new sentence ends the one before
    listens++;
    modes.add(mode);
    _words = onWords;
    _others = onOthers;
    _soFar = '';
    return (_open = Completer<String>()).future;
  }

  /// words on the way (the sentence is not over)
  void partial(String words) {
    _soFar = words;
    _words?.call(words);
  }

  /// the rider says a whole sentence
  void hear(String sentence) {
    partial(sentence);
    _end(sentence);
  }

  void silence() => _end('');

  void _end(String result) {
    final c = _open;
    _open = null;
    c?.complete(result);
  }

  @override
  Future<void> stop() async {
    stops++;
    _end(_soFar);
  }

  @override
  Future<void> cancel() async {
    cancels++;
    _end('');
  }
}

/// the audio player: a clip plays until the test ends it
class FakeMouth implements VoiceMouth {
  final played = <String>[];
  final fetched = <String>[];
  bool works = true, disposed = false;

  /// a clip still arriving: no sound until [begin]
  bool slow = false;
  Completer<bool>? _clip;
  final _sounding = ValueNotifier<bool>(false);

  bool get playing => _clip != null;

  @override
  ValueListenable<bool> get sounding => _sounding;

  @override
  void prefetch(Iterable<String> urls) => fetched.addAll(urls);

  @override
  Future<bool> play(String url) {
    played.add(url);
    if (!works) return Future.value(false);
    _sounding.value = !slow;
    return (_clip = Completer<bool>()).future;
  }

  /// the slow clip's sound comes out
  void begin() => _sounding.value = _clip != null;

  /// the clip reaches its end
  void finish() {
    final c = _clip;
    _clip = null;
    _sounding.value = false;
    c?.complete(true);
  }

  @override
  Future<void> stop() async => finish();

  @override
  void dispose() => disposed = true;
}

/// the server: answers in the order the test wrote them, and keeps what it was sent
class FakeServer {
  final sent = <http.Request>[];
  final answers = <Object>[]; // a Map (the data of a 200) or an int (a status with no data)
  final said = <http.Request>[];
  final says = <Object>[];
  Completer<void>? hold; // an answer that waits (a slow network)

  late final api = VoiceAssistantApi(
    headers: () => {'Content-Type': 'application/json'},
    client: MockClient((request) async {
      // the sentences with numbers («say») have their own answers and are not counted with the talk
      if (request.url.path.endsWith('/voice/say')) {
        said.add(request);
        final next = says.isEmpty ? 404 : says.removeAt(0);
        if (next is int) return http.Response('{}', next, headers: _json);
        return http.Response(jsonEncode({'success': true, 'data': next}), 200, headers: _json);
      }
      sent.add(request);
      if (hold != null) await hold!.future;
      final next = answers.isEmpty ? 500 : answers.removeAt(0);
      if (next is int) return http.Response(jsonEncode({'success': false, 'message': 'no'}), next, headers: _json);
      return http.Response(jsonEncode({'success': true, 'data': next}), 200, headers: _json);
    }),
  );

  static const _json = {'content-type': 'application/json; charset=utf-8'};

  Map<String, dynamic> body(int i) => jsonDecode(sent[i].body) as Map<String, dynamic>;
}
