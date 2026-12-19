import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart' show ListenFailedException;
import 'package:taxista/functions/functions.dart';
import 'package:taxista/functions/tow_api.dart';
import 'package:taxista/pages/onTripPage/map_page.dart' show addressList, choosenTransportType;
import 'package:taxista/places/place_search.dart';
import 'package:taxista/voice_assistant/voice_assistant_api.dart';
import 'package:taxista/voice_assistant/voice_apps.dart';
import 'package:taxista/voice_assistant/voice_blind.dart';
import 'package:taxista/voice_assistant/voice_assistant_page.dart';
import 'package:taxista/voice_assistant/voice_booking.dart';
import 'package:taxista/voice_assistant/voice_ears.dart';
import 'package:taxista/voice_assistant/voice_finder.dart';
import 'package:taxista/voice_assistant/voice_home_button.dart';
import 'package:taxista/voice_assistant/voice_home_entry.dart';
import 'package:taxista/voice_assistant/voice_mascot.dart';
import 'package:taxista/voice_assistant/voice_mouth.dart';
import 'package:taxista/voice_assistant/voice_session.dart';
import 'package:taxista/favorites/favorites_first.dart';
import 'package:taxista/functions/parcel_api.dart';
import 'package:taxista/voice_assistant/voice_route_map.dart';
import 'package:taxista/voice_assistant/voice_wake.dart';
import 'package:taxista/voice_assistant/voice_companion.dart';
import 'package:taxista/voice_assistant/voice_cancel.dart';
import 'package:taxista/functions/cancel_quote_api.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation/searching/nearby_driver_selection.dart';

/// «احكي مع تاكسيستا» in the rider app. The phone's recogniser, the audio player, the server and the place
/// search are all fakes here: the whole talk runs without a phone.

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

const _here = LatLng(32.3754, 15.0921);
const _clip = 'https://taxista.example/voice-line/';

Map<String, dynamic> _place(String name, double lat, double lng, {bool here = false, String? address}) =>
    {'name': name, 'address': address ?? '$name، مصراتة', 'lat': lat, 'lng': lng, 'here': here};

final _mine = _place('مكانك', 32.3754, 15.0921, here: true, address: 'شارع طرابلس، مصراتة');
final _uni = _place('جامعة مصراتة', 32.3601, 15.0712);

Map<String, dynamic> _reply(String stage, String say, {String? audio = 'x', Map<String, dynamic>? from, Map<String, dynamic>? to, List<Map<String, dynamic>> stops = const [], String service = 'taxi', Map<String, String>? find}) => {
      'session': 's-1',
      'stage': stage,
      'say': say,
      'audio': audio == null ? null : '$_clip$stage',
      'order': {'service': service, 'from': from, 'to': to, 'stops': stops},
      'find': find,
      'left': 30,
    };

final _hello = _reply('ask_to', 'أهلين! معاك تاكسيستا. لوين تبي تمشي؟');
final _findUni = _reply('find', '', audio: null, find: {'slot': 'to', 'query': 'جامعة مصراتة'});
final _readBack = _reply('confirm', 'من مكانك إلى جامعة مصراتة · نأكدوا؟', from: _mine, to: _uni);
final _done = _reply('done', 'تمام، جهّزتلك المشوار. شوف السعر واضغط اطلب.', from: _mine, to: _uni);

/// lets the awaits of the session run
Future<void> _settle() async {
  for (var i = 0; i < 12; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

class _Talk {
  _Talk(
      {LatLng? here = _here,
      Future<VoiceFound?> Function(String query)? find,
      Future<List<VoiceChoice>> Function(VoiceOrder order)? quote,
      Future<VoiceFav?> Function(VoiceOrder order)? favourite,
      void Function(VoiceReply line)? carry,
      bool Function(String words)? onCancelSearch}) {
    session = VoiceSession(
      api: server.api,
      ears: ears,
      mouth: mouth,
      here: () => here,
      find: find ??
          (query) async {
            looked.add(query);
            return places[query];
          },
      onDone: done.add,
      announce: announced.add,
      cue: () => cues++,
      quote: quote,
      favourite: favourite,
      onBook: (o, c, f) {
        booked.add(c);
        favs.add(f);
      },
      onApp: apps.add,
      onBye: () => byes++,
      carry: carry,
      onCancelSearch: onCancelSearch,
    );
  }

  int byes = 0;

  final apps = <String>[];

  final booked = <VoiceChoice>[];
  final favs = <int?>[];

  int cues = 0;

  final server = FakeServer();
  final ears = FakeEars();
  final mouth = FakeMouth();
  final looked = <String>[];
  final places = <String, VoiceFound>{'جامعة مصراتة': const VoiceFound(name: 'جامعة مصراتة', address: 'جامعة مصراتة، مصراتة، ليبيا', lat: 32.3601, lng: 15.0712)};
  final done = <VoiceOrder>[];
  final announced = <String>[];
  late final VoiceSession session;

  /// the greeting said to its end, then the microphone (the order of a phone with a screen reader on)
  Future<void> greeted() async {
    server.answers.add(_hello);
    unawaited(session.start(fast: false));
    await _settle();
    mouth.finish();
    await _settle();
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    VoiceRouteMap.tiles = false;
  });

  setUp(() {
    userDetails = {'id': 7, 'name': 'سالم', 'mobile': '0910000000'};
    addressList.clear();
    VoiceBooking.now = DateTime.now;
    VoiceBooking.want(null);
    SharedPreferences.setMockInitialValues({});
    VoiceWake.on.value = false;
    VoiceWake.asked = false;
    VoiceWake.supported = () => false;
    VoiceSession.retryQuote = Duration.zero;
    VoiceBlind.reset();
  });

  group('the talk', () {
    test('greeting, a destination, the read-back, a spoken yes: the order goes to the booking', () async {
      final t = _Talk();
      t.server.answers.add(_hello);
      unawaited(t.session.start(fast: false));
      expect(t.session.phase, VoicePhase.starting);
      await _settle();

      // the greeting in the captain's voice; the microphone waits for the clip to end
      expect(t.session.phase, VoicePhase.speaking);
      expect(t.session.say, 'أهلين! معاك تاكسيستا. لوين تبي تمشي؟');
      expect(t.session.talking, isTrue);
      expect(t.mouth.played, ['${_clip}ask_to']);
      expect(t.ears.open, isFalse);
      expect(t.server.sent.single.url.path, endsWith('/api/v1/user/voice/hello'));
      expect(t.server.sent.single.url.queryParameters, {'apps': '1', 'lat': '32.3754', 'lng': '15.0921'});
      t.mouth.finish();
      await _settle();
      expect(t.session.phase, VoicePhase.listening);
      expect(t.session.talking, isFalse);
      expect(t.announced, isEmpty, reason: 'the clip said it: the screen reader does not say it twice');

      // his words show while he talks; the whole sentence goes to the server
      t.ears.partial('نبي نمشي');
      expect(t.session.heard, 'نبي نمشي');
      t.server.answers.addAll([_findUni, _readBack]);
      t.ears.hear('نبي نمشي لجامعة مصراتة');
      await _settle();
      expect(t.server.sent[1].url.path, endsWith('/api/v1/user/voice/turn'));
      expect(t.server.body(1), {'session': 's-1', 'text': 'نبي نمشي لجامعة مصراتة', 'auto': true, 'apps': true, 'lat': 32.3754, 'lng': 15.0921});
      // the server did not know the place: the phone's own search answered, once
      expect(t.looked, ['جامعة مصراتة']);
      expect(t.server.body(2), {
        'session': 's-1',
        'found': {'query': 'جامعة مصراتة', 'name': 'جامعة مصراتة', 'address': 'جامعة مصراتة، مصراتة، ليبيا', 'lat': 32.3601, 'lng': 15.0712},
        'lat': 32.3754,
        'lng': 15.0921,
      });

      expect(t.session.say, 'من مكانك إلى جامعة مصراتة · نأكدوا؟');
      expect(t.session.stage, 'confirm');
      expect(t.session.waitsForYes, isTrue);
      expect(t.session.order.to!.name, 'جامعة مصراتة');
      expect(t.session.order.from!.here, isTrue);
      t.mouth.finish();
      await _settle();

      t.server.answers.add(_done);
      t.ears.hear('ايوا');
      await _settle();
      expect(t.server.body(3)['text'], 'ايوا');
      expect(t.session.say, 'تمام، جهّزتلك المشوار. شوف السعر واضغط اطلب.');
      expect(t.done, isEmpty, reason: 'he hears the last line before the screen changes');
      t.mouth.finish();
      await _settle();
      expect(t.session.phase, VoicePhase.done);
      expect(t.done.single.to!.lat, 32.3601);
      expect(t.done.single.from!.text, 'شارع طرابلس، مصراتة');
      expect(t.ears.open, isFalse, reason: 'nothing more to hear');
      expect(t.server.sent.length, 4);
    });

    test('the two buttons of the read-back: «نأكدوا» confirms, «لا، عاود» starts again', () async {
      final t = _Talk();
      await t.greeted();
      t.server.answers.add(_readBack);
      t.ears.hear('جامعة مصراتة');
      await _settle();
      expect(t.session.waitsForYes, isTrue);

      // «لا، عاود» while the read-back is still being said: the clip stops, the server hears «لا»
      t.server.answers.add(_reply('ask_to', 'باهي، نعاودوا. لوين تبي تمشي؟'));
      unawaited(t.session.refuse());
      await _settle();
      expect(t.server.body(2), containsPair('text', 'لا'));
      expect(t.session.stage, 'ask_to');
      expect(t.session.waitsForYes, isFalse);
      expect(t.session.order.empty, isTrue);
      t.mouth.finish();
      await _settle();

      t.server.answers.add(_readBack);
      t.ears.hear('جامعة مصراتة');
      await _settle();
      t.server.answers.add(_done);
      unawaited(t.session.confirm());
      await _settle();
      expect(t.server.sent.last.url.path, endsWith('/api/v1/user/voice/confirm'));
      expect(t.server.body(4), {'session': 's-1', 'auto': true});
      t.mouth.finish();
      await _settle();
      expect(t.done.length, 1);
      // a second press does nothing
      await t.session.confirm();
      expect(t.server.sent.length, 5);
    });

    test('what the server did not understand is asked again, and the microphone opens again', () async {
      final t = _Talk();
      await t.greeted();
      t.server.answers.add(_reply('unclear', 'سامحني، ما فهمتش عليك. قولّي اسم المكان اللي تبي تمشيله.'));
      t.ears.hear('لو سمحت يا كابتن');
      await _settle();
      expect(t.session.stage, 'unclear');
      expect(t.session.say, startsWith('سامحني، ما فهمتش عليك'));
      expect(t.session.waitsForYes, isFalse);
      t.mouth.finish();
      await _settle();
      expect(t.session.phase, VoicePhase.listening);
      expect(t.ears.listens, 2);
    });

    test('a line with no clip is on screen and told to the screen reader; the talk goes on', () async {
      final t = _Talk();
      t.server.answers.add(_reply('ask_to', 'أهلين! معاك تاكسيستا. لوين تبي تمشي؟', audio: null));
      unawaited(t.session.start(fast: false));
      await _settle();
      expect(t.mouth.played, isEmpty);
      expect(t.session.talking, isFalse);
      expect(t.announced, ['أهلين! معاك تاكسيستا. لوين تبي تمشي؟']);
      expect(t.session.phase, VoicePhase.listening);

      // a clip that will not play is the same
      t.mouth.works = false;
      t.server.answers.add(_reply('ask_from', 'وين نجيك؟'));
      t.ears.hear('نبي نمشي لجامعة مصراتة');
      await _settle();
      expect(t.announced.last, 'وين نجيك؟');
      expect(t.session.phase, VoicePhase.listening);
    });

    test('with a screen reader the microphone waits until the line was read', () async {
      final server = FakeServer()..answers.add(_reply('ask_to', 'لوين تبي تمشي؟', audio: null));
      final ears = FakeEars();
      final waits = <String>[];
      final session = VoiceSession(api: server.api, ears: ears, mouth: FakeMouth(), here: () => _here, find: (_) async => null, onDone: (_) {}, quiet: (text) {
        waits.add(text);
        return const Duration(milliseconds: 40);
      });
      unawaited(session.start(fast: false));
      await _settle();
      expect(waits, ['لوين تبي تمشي؟']);
      expect(ears.open, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      await _settle();
      expect(ears.open, isTrue);
      session.dispose();
    });

    test('no microphone permission: he is told, and typing still orders the ride', () async {
      final t = _Talk()..ears.allowed = false;
      await t.greeted();
      expect(t.session.micOk, isFalse);
      expect(t.session.phase, VoicePhase.idle);
      expect(t.session.note, VoiceSession.noMic);
      expect(t.ears.listens, 0);

      t.server.answers.add(_readBack);
      unawaited(t.session.type('  نبي نمشي لجامعة مصراتة '));
      await _settle();
      expect(t.server.body(1)['text'], 'نبي نمشي لجامعة مصراتة');
      expect(t.session.heard, 'نبي نمشي لجامعة مصراتة');
      expect(t.session.waitsForYes, isTrue);
      t.mouth.finish();
      await _settle();
      // still no microphone: asked again (he may have allowed it in the settings), not opened
      expect(t.ears.asked, 2);
      expect(t.session.phase, VoicePhase.idle);
      t.server.answers.add(_done);
      unawaited(t.session.confirm());
      await _settle();
      t.mouth.finish();
      await _settle();
      expect(t.done.length, 1);

      // allowed later: the button opens the microphone
      final u = _Talk()..ears.allowed = false;
      await u.greeted();
      u.ears.allowed = true;
      unawaited(u.session.micTap());
      await _settle();
      expect(u.session.phase, VoicePhase.listening);
      expect(u.session.note, isNull);
    });

    test('the read-back in recorded pieces: one after the other; a piece that fails gives way to the short line', () async {
      final t = _Talk();
      await t.greeted();
      final back = {
        'session': 's-1', 'stage': 'confirm', 'say': 'من مكانك إلى جامعة مصراتة · نأكدوا؟', 'audio': 'https://t/short',
        'parts': ['https://t/from', 'https://t/to', 'bad', 'https://t/ok'], 'order': const <String, Object>{},
      };
      expect(VoiceReply.parse(back)!.parts, ['https://t/from', 'https://t/to', 'https://t/ok']);
      t.server.answers.add(back);
      t.ears.hear('لجامعة مصراتة');
      await _settle();
      for (var i = 0; i < 3; i++) {
        expect(t.session.talking, isTrue);
        t.mouth.finish();
        await _settle();
      }
      expect(t.mouth.played.skip(1).toList(), ['https://t/from', 'https://t/to', 'https://t/ok']);
      expect(t.session.talking, isFalse);
      expect(t.session.phase, VoicePhase.listening);
    });

    test('silence: the question once more, then the goodbye, then it waits for his press', () async {
      final t = _Talk();
      await t.greeted();
      t.ears.silence();
      await _settle();
      expect(t.session.phase, VoicePhase.speaking, reason: 'asked again once');
      t.mouth.finish();
      await _settle();
      expect(t.session.phase, VoicePhase.listening);
      t.ears.silence();
      await _settle();
      t.mouth.finish();
      await _settle();
      expect(t.session.phase, VoicePhase.idle);
      expect(t.session.say, VoiceSession.byeText('يا تاكسيستا'));
      expect(t.ears.listens, 2);
      t.ears.listens = 1;
      expect(t.server.sent.length, 1, reason: 'nothing is sent for silence');
      unawaited(t.session.micTap());
      await _settle();
      expect(t.session.phase, VoicePhase.listening);
      expect(t.ears.listens, 2);
      // pressing while it listens ends the sentence with what was heard
      t.ears.partial('سوق منير');
      t.server.answers.add(_reply('find', '', audio: null, find: {'slot': 'to', 'query': 'سوق منير'}));
      t.server.answers.add(_reply('ask_to', 'ما لقيتش المكان هذا. قولّي اسم مكان معروف قريب منه، ولا اكتبه.'));
      unawaited(t.session.micTap());
      await _settle();
      expect(t.ears.stops, 1);
      expect(t.server.body(1)['text'], 'سوق منير');
      // the phone's search did not find it: the server is told so
      expect(t.server.body(2)['found'], {'query': 'سوق منير', 'none': true});
      expect(t.session.say, startsWith('ما لقيتش المكان هذا'));
    });

    test('pressing the microphone while the captain talks cuts the clip and listens', () async {
      final t = _Talk();
      t.server.answers.add(_hello);
      unawaited(t.session.start(fast: false));
      await _settle();
      expect(t.mouth.playing, isTrue);
      unawaited(t.session.micTap());
      await _settle();
      expect(t.mouth.playing, isFalse);
      expect(t.session.phase, VoicePhase.listening);
      expect(t.session.talking, isFalse);
      expect(t.ears.listens, 1, reason: 'the cut clip does not open a second microphone');
    });

    test('no connection: said plainly, and «جرّب مرة ثانية» greets again', () async {
      final t = _Talk();
      t.server.answers.add(500);
      unawaited(t.session.start(fast: false));
      await _settle();
      expect(t.session.phase, VoicePhase.failed);
      expect(t.session.say, VoiceSession.noNet);
      expect(t.announced, [VoiceSession.noNet]);
      expect(t.session.closed, isFalse);

      // «جرّب مرة ثانية» opens the talk the way it was opened (here: the greeting first)
      t.server.answers.add(_hello);
      unawaited(t.session.retry());
      await _settle();
      expect(t.session.phase, VoicePhase.speaking);
      expect(t.server.sent.length, 2);
      t.mouth.finish();
      await _settle();
      expect(t.session.phase, VoicePhase.listening);

      // the connection drops in the middle: the conversation is kept, the microphone opens again
      t.server.answers.add(500);
      t.ears.hear('جامعة مصراتة');
      await _settle();
      expect(t.session.phase, VoicePhase.failed);
      unawaited(t.session.retry());
      await _settle();
      expect(t.session.phase, VoicePhase.listening);
      t.server.answers.add(_readBack);
      t.ears.hear('جامعة مصراتة');
      await _settle();
      expect(t.server.body(3)['session'], 's-1');
      expect(t.session.waitsForYes, isTrue);
    });

    test('closed for this rider: one line, nothing to try', () async {
      final t = _Talk();
      t.server.answers.add(403);
      unawaited(t.session.start(fast: false));
      await _settle();
      expect(t.session.closed, isTrue);
      expect(t.session.say, VoiceSession.notOpen);
      await t.session.retry();
      await t.session.micTap();
      await t.session.type('جامعة مصراتة');
      expect(t.server.sent.length, 1);
    });

    test('the day\'s limit ends the talk quietly', () async {
      final t = _Talk();
      await t.greeted();
      t.server.answers.add(_reply('limit', 'كمّلنا كلام اليوم. اطلب مشوارك من الخريطة عادي، ونتلاقوا بكرة.'));
      t.ears.hear('جامعة مصراتة');
      await _settle();
      t.mouth.finish();
      await _settle();
      expect(t.session.phase, VoicePhase.idle);
      expect(t.ears.open, isFalse);
    });

    test('a server that keeps asking for places is stopped', () async {
      final t = _Talk(find: (_) async => null);
      await t.greeted();
      t.server.answers.addAll([for (var i = 0; i < 20; i++) _findUni]);
      t.ears.hear('جامعة مصراتة');
      await _settle();
      await _settle();
      expect(t.session.phase, VoicePhase.failed);
      expect(t.server.sent.length, 2 + VoiceSession.maxFinds);
    });

    test('leaving in the middle: the late answer changes nothing and nothing stays open', () async {
      final t = _Talk();
      await t.greeted();
      t.server.hold = Completer<void>();
      t.server.answers.add(_readBack);
      t.ears.hear('جامعة مصراتة');
      await _settle();
      expect(t.session.phase, VoicePhase.thinking);
      t.session.dispose();
      t.server.hold!.complete();
      await _settle();
      expect(t.mouth.disposed, isTrue);
      expect(t.mouth.played.length, 1, reason: 'the read-back is not played to an empty page');
      expect(t.done, isEmpty);
    });

    test('without his position nothing is sent as his place', () async {
      final t = _Talk(here: null);
      t.server.answers.add(_hello);
      unawaited(t.session.start(fast: false));
      await _settle();
      expect(t.server.sent.single.url.queryParameters.keys, ['apps'], reason: 'no lat/lng');
      t.mouth.finish();
      await _settle();
      t.server.answers.add(_reply('ask_from', 'وين نجيك؟', to: _uni));
      t.ears.hear('جامعة مصراتة');
      await _settle();
      expect(t.server.body(1), {'session': 's-1', 'text': 'جامعة مصراتة', 'auto': true, 'apps': true});
      expect(t.session.say, 'وين نجيك؟');
    });
  });

  group('the server\'s answers', () {
    test('an answer is read whole; a broken one is no answer', () {
      final r = VoiceReply.parse(_reply('confirm', 'x', from: _mine, to: _uni, stops: [_place('سوق منير', 32.37, 15.09)], service: 'moto'))!;
      expect([r.session, r.stage, r.audio, r.order.service], ['s-1', 'confirm', '${_clip}confirm', 'moto']);
      expect(r.order.stops.single.name, 'سوق منير');
      expect(r.findQuery, isNull);
      expect(VoiceReply.parse({'stage': 'confirm'}), isNull);
      expect(VoiceReply.parse('x'), isNull);
      // a clip must be a link; a place needs its point
      expect(VoiceReply.parse({..._hello, 'audio': 'javascript:1'})!.audio, isNull);
      expect(VoicePlace.parse({'name': 'x', 'lat': null, 'lng': 15}), isNull);
      expect(VoicePlace.parse({'name': 'x', 'address': '', 'lat': '32.1', 'lng': 15})!.text, 'x');
    });

    test('a page that is not JSON, or a 200 with nothing in it, is «no connection»', () async {
      final api = VoiceAssistantApi(headers: () => {}, client: MockClient((_) async => http.Response('<html>', 200)));
      expect((await api.hello(null)).reply, isNull);
      final empty = VoiceAssistantApi(headers: () => {}, client: MockClient((_) async => http.Response('{"success":true,"data":{}}', 200)));
      final a = await empty.turn(null, 'x', null);
      expect([a.reply, a.status, a.closed], [null, 0, false]);
      final thrown = VoiceAssistantApi(headers: () => {}, client: MockClient((_) async => throw const SocketException('off')));
      expect((await thrown.confirm('s')).status, 0);
    });
  });

  group('a place the city has not learned', () {
    late List<String> located;

    setUp(() {
      located = [];
      VoiceFinder.cityBox = (_) => '32.30,15.00|32.45,15.20';
      VoiceFinder.locate = (place, session) async {
        located.add(place.id);
        return place.lat == null ? null : LatLng(place.lat!, place.lng!);
      };
    });

    tearDown(() {
      VoiceFinder.search = (query, near, session) => PlaceSearch.find(query, near: near, session: session);
      VoiceFinder.locate = (place, session) => PlaceSearch.locate(place, session: session);
      VoiceFinder.cityBox = PlaceSearch.cityBox;
    });

    test('the city\'s first answer, with its name and its point', () async {
      String? asked;
      VoiceFinder.search = (query, near, session) async {
        asked = '$query@${near.latitude}';
        return const [
          FoundPlace(id: 'a', address: 'جامعة مصراتة، مصراتة، ليبيا', name: 'جامعة مصراتة', area: 'مصراتة', lat: 32.36, lng: 15.07),
          FoundPlace(id: 'b', address: 'جامعة طرابلس', lat: 32.85, lng: 13.2),
        ];
      };
      final found = await VoiceFinder.find(' جامعة مصراتة ', _here);
      expect(asked, 'جامعة مصراتة@32.3754');
      expect([found!.name, found.address, found.lat, found.lng], ['جامعة مصراتة', 'جامعة مصراتة، مصراتة، ليبيا', 32.36, 15.07]);
      expect(located, ['a'], reason: 'one lookup when the first answer is in the city');
    });

    test('an answer in another city is not his place; two lookups at most', () async {
      VoiceFinder.search = (_, __, ___) async => const [
            FoundPlace(id: 'far', address: 'سوق الجمعة، طرابلس', lat: 32.9, lng: 13.2),
            FoundPlace(id: 'near', address: 'سوق منير، مصراتة', lat: 32.37, lng: 15.09),
            FoundPlace(id: 'third', address: 'سوق ثالث', lat: 32.38, lng: 15.1),
          ];
      expect((await VoiceFinder.find('سوق', _here))!.address, 'سوق منير، مصراتة');
      expect(located, ['far', 'near']);

      located.clear();
      VoiceFinder.search = (_, __, ___) async => const [
            FoundPlace(id: 'x', address: 'بنغازي', lat: 32.1, lng: 20.1),
            FoundPlace(id: 'y', address: 'طرابلس', lat: 32.9, lng: 13.2),
            FoundPlace(id: 'z', address: 'مصراتة', lat: 32.37, lng: 15.09),
          ];
      expect(await VoiceFinder.find('سوق', _here), isNull);
      expect(located, ['x', 'y']);
    });

    test('no answer, no connection, a place with no point: not found', () async {
      VoiceFinder.search = (_, __, ___) async => null;
      expect(await VoiceFinder.find('سوق منير', _here), isNull);
      VoiceFinder.search = (_, __, ___) async => const [];
      expect(await VoiceFinder.find('سوق منير', _here), isNull);
      VoiceFinder.search = (_, __, ___) async => const [FoundPlace(id: 'p', address: 'سوق منير')];
      expect(await VoiceFinder.find('سوق منير', _here), isNull);
      expect(await VoiceFinder.find('   ', _here), isNull);
      // outside every city any answer will do
      VoiceFinder.cityBox = (_) => null;
      VoiceFinder.search = (_, __, ___) async => const [FoundPlace(id: 'q', address: 'مكان', lat: 30.0, lng: 14.0)];
      expect((await VoiceFinder.find('مكان', _here))!.lat, 30.0);
    });
  });

  group('the Arabic the phone listens in', () {
    test('Libya first, then the Arabic every phone has; the phone\'s own spelling is kept', () {
      expect(PhoneEars.pickLocale(['en_US', 'ar_EG', 'ar_SA', 'fr_FR']), 'ar_SA');
      expect(PhoneEars.pickLocale(['ar-SA', 'ar-LY', 'en-US']), 'ar-LY');
      expect(PhoneEars.pickLocale(['en-US', 'ar-EG']), 'ar-EG');
      expect(PhoneEars.pickLocale(['ar', 'en']), 'ar');
      expect(PhoneEars.pickLocale(['ar_MA']), 'ar_MA');
      expect(PhoneEars.pickLocale(['en_US', 'arn_CL']), 'ar_SA', reason: 'Mapuche is not Arabic');
      expect(PhoneEars.pickLocale(const []), 'ar_SA');
    });
  });

  group('from the confirmed order to the booking', () {
    late int opened;

    setUp(() {
      opened = 0;
      VoiceBooking.openBooking = (_) => opened++;
      TowApi.notifier.value = null;
    });

    Future<BuildContext> context(WidgetTester tester) async {
      late BuildContext ctx;
      await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) {
        ctx = c;
        return const SizedBox();
      })));
      return ctx;
    }

    testWidgets('a ride fills the app\'s own booking: his place, the stops in order, the destination last', (tester) async {
      final ctx = await context(tester);
      choosenTransportType = 1;
      final order = VoiceReply.parse(_reply('done', 'x', from: _mine, to: _uni, stops: [_place('سوق منير', 32.37, 15.09), _place('جزيرة العلم', 32.378, 15.094)]))!.order;
      expect(await VoiceBooking.open(ctx, order), isTrue);
      expect(opened, 1);
      expect([for (final a in addressList) '${a.id} ${a.type} ${a.address}'], [
        '1 pickup شارع طرابلس، مصراتة',
        '2 drop سوق منير، مصراتة',
        '3 drop جزيرة العلم، مصراتة',
        '4 drop جامعة مصراتة، مصراتة',
      ]);
      expect(addressList.first.pickup, isTrue);
      expect([addressList.first.name, addressList.first.number], ['سالم', '0910000000']);
      expect(addressList.first.latlng, const LatLng(32.3754, 15.0921));
      expect(addressList.last.latlng, const LatLng(32.3601, 15.0712));
      expect(choosenTransportType, 0);
    });

    test('owner 2026-12-19: the prices he just heard are the booking screen\'s, not a second quote', () async {
      bearerToken = [BearerClass(type: 'Bearer', token: 'test-token')];
      final asked = <http.Request>[];
      final order = VoiceReply.parse(_reply('choose', 'x', from: _mine, to: _uni))!.order;
      await http.runWithClient(() async {
        final choices = await VoiceBooking.quote(order);
        expect(choices.single.key, 'fixed');
        expect(asked, hasLength(1));
        final heard = VoiceBooking.takeQuote();
        expect(heard?.single['name'], 'تاكسيستا اقتصادي');
        expect(VoiceBooking.takeQuote(), isNull, reason: 'once');

        // another place, or older than 90 s: the screen asks the server itself
        await VoiceBooking.quote(order);
        addressList.last.latlng = const LatLng(32.30, 15.00);
        expect(VoiceBooking.takeQuote(), isNull);
        await VoiceBooking.quote(order);
        VoiceBooking.now = () => DateTime.now().add(const Duration(seconds: 91));
        expect(VoiceBooking.takeQuote(), isNull);
        VoiceBooking.now = DateTime.now;
      },
          () => MockClient((r) async {
                asked.add(r);
                return http.Response.bytes(
                    utf8.encode(jsonEncode({
                      'data': [
                        {'zone_type_id': 1, 'name': 'تاكسيستا اقتصادي', 'total': 12, 'currency': 'LYD', 'is_default': true},
                      ]
                    })),
                    200,
                    headers: {'content-type': 'application/json; charset=utf-8'});
              }));
      addressList.clear();
    });

    testWidgets('an order with a place missing opens nothing', (tester) async {
      final ctx = await context(tester);
      expect(await VoiceBooking.open(ctx, const VoiceOrder()), isFalse);
      expect(await VoiceBooking.open(ctx, VoiceOrder(from: VoicePlace.parse(_mine))), isFalse);
      // a service the city does not have on this phone: nothing opens, the page says so
      expect(await VoiceBooking.open(ctx, VoiceOrder(service: 'tow', from: VoicePlace.parse(_mine))), isFalse);
      TowApi.notifier.value = TowHome({'enabled': false});
      expect(await VoiceBooking.open(ctx, VoiceOrder(service: 'tow', from: VoicePlace.parse(_mine))), isFalse);
      expect(opened, 0);
      expect(addressList, isEmpty);
    });

    testWidgets('a parcel said by voice: the receiver, the code and the places go to the parcel page, which sends itself', (tester) async {
      final ctx = await context(tester);
      final order = VoiceReply.parse({
        ..._reply('choose', 'x', from: _mine, to: _uni, service: 'parcel'),
        'order': {
          'service': 'parcel', 'from': _mine, 'to': _uni, 'stops': [],
          'receiver': {'name': 'محمد', 'phone': '0912345678'}, 'code': false,
        },
      })!.order;
      expect([order.receiverName, order.receiverPhone, order.code], ['محمد', '0912345678', false]);
      VoiceOrder? opened;
      VoiceBooking.openParcel = (_, __, o) => opened = o;
      ParcelApi.notifier.value = ParcelHome({'enabled': true, 'currency': 'LYD'});
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(navigatorKey: nav, home: const SizedBox()));
      nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const SizedBox()));
      await tester.pumpAndSettle();
      VoiceBooking.book(nav.currentContext!, order, const VoiceChoice(key: 'parcel', index: 0, name: 'توصيل', price: '8 د.ل'));
      await tester.pumpAndSettle();
      expect(opened?.receiverPhone, '0912345678');
      ParcelApi.notifier.value = null;
      expect(ctx, isNotNull);
    });

    testWidgets('«مشوار مفتوح»: his pickup alone, the open ride\'s own screen, its own button pressed once', (tester) async {
      final ctx = await context(tester);
      var openRides = 0;
      VoiceBooking.openOpenRide = (_) => openRides++;
      final order = VoiceReply.parse(_reply('done', 'x', from: _mine, service: 'open'))!.order;
      expect(await VoiceBooking.open(ctx, order), isTrue);
      expect([openRides, opened], [1, 0]);
      expect([for (final a in addressList) a.type], ['pickup']);
      expect(VoiceBooking.pick(const [{'name': 'تاكسي'}], 0), 0);
      expect(VoiceBooking.covering, isTrue, reason: 'the price screen is covered while it presses');
      expect(VoiceBooking.pressPending, isTrue);
      expect(VoiceBooking.takePress(), isTrue);
      expect(VoiceBooking.takePress(), isFalse);
      expect(VoiceBooking.covering, isTrue, reason: 'until the search screen comes up over it');
    });

    testWidgets('chosen by voice: the screen opens on that service and presses its own button, once', (tester) async {
      final ctx = await context(tester);
      final services = [
        {'name': 'تاكسيستا نسائي', 'women_only': true, 'total': 11, 'currency': 'LYD'},
        {'name': 'تاكسيستا اقتصادي', 'pricing_mode': 'fixed', 'total': 12, 'currency': 'LYD', 'is_default': true},
        {'name': 'تاكسيستا مفاوضة', 'pricing_mode': 'bidding', 'total': 14, 'currency': 'LYD'},
        {'name': 'موتوسيكل', 'icon': 'map/icon/service-moto.png', 'total': 7, 'currency': 'LYD'},
        {'name': 'عائلي', 'pricing_mode': 'fixed', 'total': 20, 'currency': 'LYD'},
      ];
      final offered = VoiceBooking.choicesOf(services);
      expect([for (final c in offered) '${c.key}:${c.index}'], ['fixed:1', 'offer:2'], reason: 'never the women\'s or a second fixed one');
      expect(offered.first.price, contains('12'));
      expect([for (final c in VoiceBooking.choicesOf(services, moto: true)) c.index], [3]);

      final order = VoiceReply.parse(_reply('choose', 'x', from: _mine, to: _uni))!.order;
      VoiceBooking.book(ctx, order, offered.last);
      expect(opened, 1);
      expect(addressList.last.address, 'جامعة مصراتة، مصراتة');
      expect(VoiceBooking.takePress(), isFalse, reason: 'not before the prices are on screen');
      expect(VoiceBooking.pick(services, 1), 2);
      expect(VoiceBooking.takePress(), isTrue);
      expect(VoiceBooking.takePress(), isFalse, reason: 'once');
      expect(VoiceCompanion.on, isTrue, reason: 'the assistant goes on with him to the search screen');
      VoiceCompanion.end();
      expect(VoiceBooking.pick(services, 1), 1, reason: 'the next booking is an ordinary one');
    });

    for (final key in const ['fixed', 'offer']) {
      testWidgets('«${key == 'fixed' ? 'اقتصادي' : 'مفاوضة'}» by voice lands on the search: the trip\'s details confirm themselves once, the prices press the button once (owner 2026-12-18)',
          (tester) async {
        final ctx = await context(tester);
        final services = [
          {'name': 'تاكسيستا اقتصادي', 'pricing_mode': 'fixed', 'total': 12, 'currency': 'LYD', 'is_default': true},
          {'name': 'تاكسيستا مفاوضة', 'pricing_mode': 'bidding', 'total': 14, 'currency': 'LYD'},
        ];
        final c = VoiceBooking.choicesOf(services).firstWhere((c) => c.key == key);
        final order = VoiceReply.parse(_reply('choose', 'x', from: _mine, to: _uni))!.order;
        VoiceBooking.book(ctx, order, c);
        expect(opened, 1);
        VoiceCompanion.end();

        // the booking screen opens on the trip's details (its own first step): never seen, confirmed once
        expect(VoiceBooking.covering, isTrue, reason: 'the details are covered: «نبحثولك عن كابتن…»');
        expect(VoiceBooking.takePress(), isFalse, reason: 'no button before the prices');
        expect(VoiceBooking.takeConfirm(), isTrue);
        expect(VoiceBooking.takeConfirm(), isFalse, reason: 'once');
        expect(VoiceBooking.covering, isTrue, reason: 'still covered while the prices come');

        // the confirm asks the prices (etaRequest → pick): the service he said, then its button, once
        expect(VoiceBooking.pick(services, 0), c.index);
        expect(VoiceBooking.covering, isTrue);
        expect(VoiceBooking.takePress(), isTrue);
        expect(VoiceBooking.takePress(), isFalse, reason: 'once');
        expect(VoiceBooking.covering, isTrue, reason: 'until the search screen comes up over it');
      });
    }

    testWidgets('only a booking by voice confirms by itself: by hand (or the voice\'s «done») his own screen, and an old one expires',
        (tester) async {
      final ctx = await context(tester);
      var clock = DateTime(2030, 12, 18, 10); // nothing of the tests before is recent
      VoiceBooking.now = () => clock;
      final order = VoiceReply.parse(_reply('done', 'x', from: _mine, to: _uni))!.order;
      await VoiceBooking.open(ctx, order);
      expect(VoiceBooking.takeConfirm(), isFalse, reason: 'he sees the prices and presses himself');
      expect(VoiceBooking.covering, isFalse);

      VoiceBooking.book(ctx, order, const VoiceChoice(key: 'fixed', index: 0, name: 'تاكسيستا اقتصادي', price: '12 د.ل'));
      VoiceCompanion.end();
      clock = clock.add(const Duration(minutes: 2));
      expect(VoiceBooking.takeConfirm(), isFalse, reason: 'a booking left a while ago does not book now');
      expect(VoiceBooking.covering, isFalse);

      // a place we do not go to: the screen hands back to him (the cover goes at once)
      VoiceBooking.book(ctx, order, const VoiceChoice(key: 'fixed', index: 0, name: 'تاكسيستا اقتصادي', price: '12 د.ل'));
      VoiceCompanion.end();
      expect(VoiceBooking.takeConfirm(), isTrue);
      VoiceBooking.want(null);
      expect(VoiceBooking.covering, isFalse);
    });

    testWidgets('«نبي موتو»: the booking screen opens on the moto service, once', (tester) async {
      final ctx = await context(tester);
      final services = [
        {'name': 'تاكسي', 'icon': 'map/icon/car.png', 'is_default': true},
        {'name': 'موتوسيكل', 'icon': 'map/icon/service-moto.png'},
      ];
      expect(VoiceBooking.pick(services, 0), 0, reason: 'nothing was asked for by voice');
      final order = VoiceReply.parse(_reply('done', 'x', from: _mine, to: _uni, service: 'moto'))!.order;
      await VoiceBooking.open(ctx, order);
      expect(VoiceBooking.pick(services, 0), 1);
      expect(VoiceBooking.pick(services, 0), 0, reason: 'the next booking is an ordinary one');

      // a city with no moto keeps its own first service; a «قريبًا» one is never chosen
      await VoiceBooking.open(ctx, order);
      expect(VoiceBooking.pick([services.first], 0), 0);
      await VoiceBooking.open(ctx, order);
      expect(VoiceBooking.pick([services.first, {...services.last, 'coming_soon': true}], 0), 0);
      // a wish from an abandoned booking does not wait for tomorrow's
      var clock = DateTime(2026, 12, 14, 10);
      VoiceBooking.now = () => clock;
      await VoiceBooking.open(ctx, order);
      clock = clock.add(const Duration(minutes: 2));
      expect(VoiceBooking.pick(services, 0), 0);
      // a taxi order after a moto one clears the wish
      await VoiceBooking.open(ctx, order);
      await VoiceBooking.open(ctx, VoiceReply.parse(_reply('done', 'x', from: _mine, to: _uni))!.order);
      expect(VoiceBooking.pick(services, 0), 0);
    });

    test('the server says who sees the button', () {
      expect(VoiceBooking.available, isFalse);
      userDetails['voice_assistant'] = {'available': false};
      expect(VoiceBooking.available, isFalse);
      userDetails['voice_assistant'] = {'available': true};
      expect(VoiceBooking.available, isTrue);
      userDetails['voice_assistant'] = 'yes';
      expect(VoiceBooking.available, isFalse);
    });
  });

  group('the page', () {
    late FakeServer server;
    late FakeEars ears;
    late FakeMouth mouth;
    late List<VoiceOrder> done;

    setUp(() {
      server = FakeServer();
      ears = FakeEars();
      mouth = FakeMouth();
      done = [];
    });

    /// [fast] false: the greeting first, then the microphone (the order of a phone with a screen reader on)
    Future<void> open(WidgetTester tester, {bool? fast = false, VoiceHandOver? first, bool screenReader = false}) async {
      await tester.binding.setSurfaceSize(const Size(400, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(accessibleNavigation: screenReader), child: child!),
        home: VoiceAssistantPage(
          here: _here,
          near: _here,
          fast: fast,
          first: first,
          api: server.api,
          ears: ears,
          mouth: mouth,
          find: (_) async => const VoiceFound(name: 'جامعة مصراتة', address: 'جامعة مصراتة، مصراتة، ليبيا', lat: 32.3601, lng: 15.0712),
          onDone: (_, order) => done.add(order),
          quiet: (_) => Duration.zero,
        ),
      ));
    }

    /// lets the fake server answer and the page draw it
    Future<void> step(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();
    }

    testWidgets('the captain greets, listens, reads back, and the big «نأكدوا» opens the booking', (tester) async {
      final handle = tester.ensureSemantics();
      server.answers.add(_hello);
      await open(tester);
      await step(tester);

      expect(find.text('احكي مع تاكسيستا'), findsOneWidget);
      expect(find.text('أهلين! معاك تاكسيستا. لوين تبي تمشي؟'), findsOneWidget);
      expect(find.byType(VoiceMascot), findsOneWidget);
      expect(tester.widget<VoiceMascot>(find.byType(VoiceMascot)).talking, isTrue);
      expect(find.byKey(const ValueKey('voice-yes')), findsNothing);
      expect(find.byKey(const ValueKey('voice-text')), findsNothing, reason: 'the keyboard is behind its small button');
      expect(find.byKey(const ValueKey('voice-wake-card')), findsNothing, reason: 'the call from the home is not offered on this phone');

      mouth.finish();
      await step(tester);
      expect(find.text('نسمع فيك…'), findsOneWidget);
      expect(find.bySemanticsLabel('نسمع فيك. اضغط لما تكمّل'), findsOneWidget);
      expect(tester.widget<VoiceMascot>(find.byType(VoiceMascot)).talking, isFalse);

      ears.partial('نبي نمشي لجامعة');
      await tester.pump();
      expect(find.text('«نبي نمشي لجامعة»'), findsOneWidget);
      expect(find.bySemanticsLabel('سمعتك تقول: نبي نمشي لجامعة'), findsOneWidget);

      server.answers.addAll([_findUni, _readBack]);
      ears.hear('نبي نمشي لجامعة مصراتة');
      await step(tester);
      await step(tester);
      expect(find.text('من مكانك إلى جامعة مصراتة · نأكدوا؟'), findsOneWidget);
      expect(find.byKey(const ValueKey('voice-order')), findsOneWidget);
      expect(find.text('جامعة مصراتة'), findsOneWidget);

      // two big buttons, named for the screen reader without the tick
      final yes = find.byKey(const ValueKey('voice-yes')), no = find.byKey(const ValueKey('voice-no'));
      expect(find.text('نأكدوا ✅'), findsOneWidget);
      expect(find.text('لا، عاود'), findsOneWidget);
      expect(find.bySemanticsLabel('نأكدوا'), findsOneWidget);
      expect(tester.getSize(yes).height, greaterThanOrEqualTo(64));
      expect(tester.getSize(no).height, greaterThanOrEqualTo(64));
      expect(tester.getSize(yes).width, greaterThanOrEqualTo(150));
      expect(tester.getSize(find.byKey(const ValueKey('voice-mic'))), const Size(88, 88));
      expect(tester.getSize(find.byKey(const ValueKey('voice-keyboard'))).shortestSide, greaterThanOrEqualTo(48));
      expect(tester.getSize(find.byKey(const ValueKey('voice-close'))).shortestSide, greaterThanOrEqualTo(48));

      server.answers.add(_done);
      await tester.tap(yes);
      await step(tester);
      expect(find.text('تمام، جهّزتلك المشوار. شوف السعر واضغط اطلب.'), findsOneWidget);
      expect(done, isEmpty);
      mouth.finish();
      await step(tester);
      expect(done.single.to!.name, 'جامعة مصراتة');
      expect(tester.widget<VoiceMascot>(find.byType(VoiceMascot)).happy, isTrue);
      expect(find.byKey(const ValueKey('voice-yes')), findsNothing);
      handle.dispose();
    });

    testWidgets('«تقصد هذا المكان؟»: the place on the map, one tap answers', (tester) async {
      final sure = _reply('sure', 'تقصد «جزيرة العلم»؟ شوف المكان على الخريطة.', from: _mine, to: _place('جزيرة العلم', 32.38, 15.09));
      server.answers.addAll([_hello, sure]);
      await open(tester);
      await step(tester);
      mouth.finish();
      await step(tester);
      ears.hear('نبي نمشي لجزيرة العالم');
      await step(tester);
      expect(find.text('تقصد «جزيرة العلم»؟ شوف المكان على الخريطة.'), findsOneWidget);
      expect(find.byType(VoiceRouteMap), findsOneWidget);
      mouth.finish();
      await step(tester);
      server.answers.add(_readBack);
      await tester.tap(find.byKey(const ValueKey('voice-sure-yes')));
      await step(tester);
      expect(server.body(2)['text'], 'ايوا');
      expect(find.byKey(const ValueKey('voice-sure-yes')), findsNothing);
    });

    testWidgets('«لا، عاود» asks again from the start', (tester) async {
      server.answers.addAll([_hello, _readBack]);
      await open(tester);
      await step(tester);
      mouth.finish();
      await step(tester);
      ears.hear('جامعة مصراتة');
      await step(tester);
      server.answers.add(_reply('ask_to', 'باهي، نعاودوا. لوين تبي تمشي؟'));
      await tester.tap(find.byKey(const ValueKey('voice-no')));
      await step(tester);
      expect(find.text('باهي، نعاودوا. لوين تبي تمشي؟'), findsOneWidget);
      expect(find.byKey(const ValueKey('voice-yes')), findsNothing);
      expect(find.byKey(const ValueKey('voice-order')), findsNothing);
      expect(server.body(2)['text'], 'لا');
    });

    testWidgets('no microphone: the writing box is there by itself and orders the ride', (tester) async {
      ears.allowed = false;
      server.answers.add(_hello);
      await open(tester);
      await step(tester);
      mouth.finish();
      await step(tester);

      expect(find.text(VoiceSession.noMic), findsOneWidget);
      expect(find.byKey(const ValueKey('voice-text')), findsOneWidget);
      expect(find.text('اكتب وابعث'), findsOneWidget);

      server.answers.add(_readBack);
      await tester.enterText(find.byKey(const ValueKey('voice-text')), 'نبي نمشي لجامعة مصراتة');
      await tester.tap(find.byKey(const ValueKey('voice-send')));
      await step(tester);
      expect(server.body(1)['text'], 'نبي نمشي لجامعة مصراتة');
      expect(find.text('من مكانك إلى جامعة مصراتة · نأكدوا؟'), findsOneWidget);
      expect(find.byKey(const ValueKey('voice-yes')), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(const ValueKey('voice-text'))).controller!.text, isEmpty);
    });

    testWidgets('the small keyboard button lets him type while the microphone is allowed', (tester) async {
      server.answers.add(_hello);
      await open(tester);
      await step(tester);
      mouth.finish();
      await step(tester);
      expect(ears.open, isTrue);
      await tester.tap(find.byKey(const ValueKey('voice-keyboard')));
      await tester.pump();
      server.answers.add(_readBack);
      await tester.enterText(find.byKey(const ValueKey('voice-text')), 'جامعة مصراتة');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await step(tester);
      expect(ears.open, isFalse, reason: 'the open microphone is closed: one sentence, not two');
      expect(server.body(1)['text'], 'جامعة مصراتة');
      expect(find.byKey(const ValueKey('voice-yes')), findsOneWidget);
    });

    testWidgets('no connection: the line says so with one button to try again; closing leaves nothing open', (tester) async {
      server.answers.add(500);
      await open(tester);
      await step(tester);
      expect(find.text(VoiceSession.noNet), findsOneWidget);
      server.answers.add(_hello);
      await tester.tap(find.byKey(const ValueKey('voice-retry')));
      await step(tester);
      expect(find.text('أهلين! معاك تاكسيستا. لوين تبي تمشي؟'), findsOneWidget);

      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pump();
      expect(mouth.disposed, isTrue);
      expect(mouth.playing, isFalse);
    });

    testWidgets('closed for this rider: no microphone, no keyboard, no retry', (tester) async {
      server.answers.add(403);
      await open(tester);
      await step(tester);
      expect(find.text(VoiceSession.notOpen), findsOneWidget);
      expect(find.byKey(const ValueKey('voice-retry')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('voice-mic')));
      await step(tester);
      expect(server.sent.length, 1);
    });

    testWidgets('it hears at once: the page opens with the microphone on and the greeting in writing', (tester) async {
      server.answers.addAll([_hello, _readBack]);
      await open(tester, fast: null); // the phone decides: no screen reader here
      await step(tester);
      expect(ears.open, isTrue);
      expect(find.text('نسمع فيك…'), findsOneWidget);
      expect(find.text(VoiceSession.greeting), findsOneWidget);
      expect(mouth.played, isEmpty, reason: 'nothing is said over the open microphone');
      expect(tester.widget<VoiceMascot>(find.byType(VoiceMascot)).talking, isFalse);

      ears.partial('نبي نمشي');
      await tester.pump();
      expect(find.text('«نبي نمشي»'), findsOneWidget);
      ears.hear('نبي نمشي لجامعة مصراتة');
      await step(tester);
      expect(server.body(1)['session'], 's-1');
      expect(find.byKey(const ValueKey('voice-yes')), findsOneWidget);
    });

    testWidgets('with a screen reader on, the greeting comes first and the microphone after it', (tester) async {
      server.answers.add(_hello);
      await open(tester, fast: null, screenReader: true);
      await step(tester);
      expect(ears.open, isFalse);
      expect(mouth.played, ['${_clip}ask_to']);
      mouth.finish();
      await step(tester);
      expect(ears.open, isTrue);
    });

    testWidgets('called from the home: the page opens on his sentence, already listening', (tester) async {
      final over = VoiceHandOver('نبي نمشي');
      await open(tester, fast: null, first: over);
      await step(tester);
      expect(find.text('نسمع فيك…'), findsOneWidget);
      expect(find.text('«نبي نمشي»'), findsOneWidget);
      expect(server.sent, isEmpty);
      expect(ears.listens, 0, reason: 'the home\'s microphone is still his');

      server.answers.add(_readBack);
      over.finish('نبي نمشي لجامعة مصراتة');
      await step(tester);
      expect(server.body(0)['text'], 'نبي نمشي لجامعة مصراتة');
      expect(find.text('من مكانك إلى جامعة مصراتة · نأكدوا؟'), findsOneWidget);
      expect(find.byKey(const ValueKey('voice-yes')), findsOneWidget);
    });

    testWidgets('«اسمعني لما نقول يا تاكسيستا»: off until he reads what it means and says yes', (tester) async {
      VoiceWake.supported = () => true;
      server.answers.add(_hello);
      await open(tester);
      await step(tester);
      mouth.finish();
      await step(tester);

      final card = find.byKey(const ValueKey('voice-wake-card')), toggle = find.byKey(const ValueKey('voice-wake-switch'));
      Future<void> press(Finder what) async {
        await tester.ensureVisible(what);
        await tester.tap(what);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }

      expect(card, findsOneWidget);
      expect(find.text('اسمعني لما نقول «يا تاكسيستا»'), findsOneWidget);
      expect(tester.widget<Switch>(toggle).value, isFalse);
      expect(tester.getSize(toggle).height, greaterThanOrEqualTo(48));

      // «مش توا»: stays off, and he has decided once
      await press(toggle);
      expect(find.text('نسمعك لما تقول «يا تاكسيستا»؟'), findsOneWidget);
      expect(find.textContaining('والتطبيق مفتوح قدامك على الصفحة الرئيسية بس'), findsOneWidget);
      expect(VoiceWake.on.value, isFalse, reason: 'nothing is on before he accepts');
      await press(find.byKey(const ValueKey('voice-wake-later')));
      expect(VoiceWake.on.value, isFalse);
      expect(VoiceWake.asked, isTrue);

      // «فعّلها»: on, and kept on the phone
      await press(toggle);
      await press(find.byKey(const ValueKey('voice-wake-accept')));
      expect(VoiceWake.on.value, isTrue);
      expect(tester.widget<Switch>(toggle).value, isTrue);
      expect((await SharedPreferences.getInstance()).getBool('voice_wake_on'), isTrue);

      // off again with one press, no question
      await press(toggle);
      expect(VoiceWake.on.value, isFalse);
      expect(find.byKey(const ValueKey('voice-wake-accept')), findsNothing);
      expect((await SharedPreferences.getInstance()).getBool('voice_wake_on'), isFalse);

      // the read-back stays alone on the page
      server.answers.add(_readBack);
      ears.hear('جامعة مصراتة');
      await step(tester);
      expect(find.byKey(const ValueKey('voice-order')), findsOneWidget);
      expect(card, findsNothing);
    });

    testWidgets('the phone refuses the microphone: the switch stays off and he is told', (tester) async {
      VoiceWake.supported = () => true;
      ears.allowed = false;
      server.answers.add(_hello);
      await open(tester);
      await step(tester);
      mouth.finish();
      await step(tester);

      final toggle = find.byKey(const ValueKey('voice-wake-switch'));
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const ValueKey('voice-wake-accept')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(VoiceWake.on.value, isFalse);
      expect(tester.widget<Switch>(toggle).value, isFalse);
      expect(find.descendant(of: find.byType(SnackBar), matching: find.text(VoiceSession.noMic)), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
    });
  });

  group('the home button', () {
    testWidgets('a pill with a microphone, named for the screen reader, big enough to hit', (tester) async {
      final handle = tester.ensureSemantics();
      var taps = 0;
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: VoiceHomeButton(onTap: () => taps++)))));
      expect(find.text('احكي مع تاكسيستا'), findsOneWidget);
      expect(find.bySemanticsLabel('احكي مع تاكسيستا'), findsOneWidget);
      expect(tester.getSize(find.byKey(const ValueKey('voice-home-button'))).height, greaterThanOrEqualTo(48));
      await tester.tap(find.byKey(const ValueKey('voice-home-button')));
      expect(taps, 1);
      handle.dispose();
    });

    test('on the home only for a rider the server gave it to, beside the map\'s own button', () {
      final sheet = File('lib/pages/onTripPage/map_page/map_collapsed_sheet.dart').readAsStringSync();
      expect(RegExp(r'if \(VoiceBooking\.available\)\s+VoiceHomeEntry\(').hasMatch(sheet), isTrue);
      expect(sheet.contains('MapRecenterButton(onTap: recenterMap)'), isTrue);
      // «من هنا» is the phone's own place, never the map's centre
      expect(sheet.contains('here: () => currentLocation is LatLng ? currentLocation as LatLng : null, near: () => _homePickupPoint'), isTrue);
      // the booking screen asks once which service was asked for by voice
      expect('VoiceBooking.pick(etaDetails, choosenVehicle)'.allMatches(File('lib/functions/parts/routing_eta.dart').readAsStringSync()).length, 1);
    });
  });

  group('the captain\'s face', () {
    String frame(WidgetTester tester) => (tester.widget<Image>(find.byType(Image)).key! as ValueKey<String>).value;

    testWidgets('he blinks by himself and his mouth moves only while he talks', (tester) async {
      Widget face({bool talking = false, bool happy = false}) =>
          MaterialApp(home: Center(child: VoiceMascot(talking: talking, happy: happy, random: Random(7))));
      await tester.pumpWidget(face());
      expect(frame(tester), 'voice-mascot-base');
      final seen = <String>{};
      for (var i = 0; i < 320; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        seen.add(frame(tester));
      }
      expect(seen, containsAll(['voice-mascot-base', 'voice-mascot-blink']));
      expect(seen.intersection({'voice-mascot-ajar', 'voice-mascot-wide', 'voice-mascot-oo', 'voice-mascot-laugh'}), isEmpty);

      await tester.pumpWidget(face(talking: true));
      seen.clear();
      for (var i = 0; i < 24; i++) {
        seen.add(frame(tester));
        await tester.pump(const Duration(milliseconds: 125));
      }
      expect(seen, containsAll(['voice-mascot-ajar', 'voice-mascot-wide', 'voice-mascot-oo', 'voice-mascot-base']));
      expect(seen.contains('voice-mascot-blink'), isFalse);

      await tester.pumpWidget(face());
      expect(frame(tester), 'voice-mascot-base');
      await tester.pumpWidget(face(happy: true));
      expect(frame(tester), 'voice-mascot-laugh');
      await tester.pump(const Duration(seconds: 6));
      expect(frame(tester), 'voice-mascot-laugh');
    });

    testWidgets('a phone that asks for less motion gets a still face', (tester) async {
      await tester.pumpWidget(const MaterialApp(
          home: MediaQuery(data: MediaQueryData(disableAnimations: true), child: Center(child: VoiceMascot(talking: true)))));
      expect(frame(tester), 'voice-mascot-ajar');
      await tester.pump(const Duration(seconds: 3));
      expect(frame(tester), 'voice-mascot-ajar');
    });

    test('seven small drawings, registered with the app', () {
      expect(File('pubspec.yaml').readAsStringSync().contains('    - assets/voice/\n'), isTrue);
      for (final f in VoiceMascot.frames) {
        final file = File(VoiceMascot.asset(f));
        expect(file.existsSync(), isTrue, reason: f);
        expect(file.lengthSync(), lessThanOrEqualTo(30 * 1024), reason: f);
      }
      expect(VoiceMascot.mouth.toSet().difference(VoiceMascot.frames.toSet()), isEmpty);
    });
  });

  group('it hears at once', () {
    test('the microphone opens with the page, before the server answers; the greeting is not said over him', () async {
      final t = _Talk();
      t.server.hold = Completer<void>();
      t.server.answers.addAll([_hello, _readBack]);
      unawaited(t.session.start());
      await _settle();
      expect(t.session.phase, VoicePhase.listening);
      expect(t.ears.open, isTrue);
      expect(t.ears.modes, [VoiceListen.sentence]);
      expect(t.session.say, VoiceSession.greeting);
      expect(t.cues, 1, reason: 'a tick he can feel when the microphone opens');
      expect(t.server.sent.single.method, 'GET', reason: 'the greeting is asked for in the meantime');

      // the server answers while he is still thinking: nothing is played over the open microphone
      t.server.hold!.complete();
      t.server.hold = null;
      await _settle();
      expect(t.session.phase, VoicePhase.listening);
      expect(t.mouth.played, isEmpty);

      t.ears.partial('جامعة');
      expect(t.session.heard, 'جامعة');
      t.ears.hear('جامعة مصراتة');
      await _settle();
      expect(t.server.sent.length, 2);
      expect(t.server.body(1), containsPair('session', 's-1'));
      expect(t.server.body(1), containsPair('text', 'جامعة مصراتة'));
      expect(t.session.stage, 'confirm');
      expect(t.mouth.played, ['${_clip}confirm']);
    });

    test('he talks before the server has answered: his sentence waits for the conversation, then goes', () async {
      final t = _Talk();
      t.server.hold = Completer<void>();
      t.server.answers.addAll([_hello, _readBack]);
      unawaited(t.session.start());
      await _settle();
      t.ears.hear('جامعة مصراتة');
      await _settle();
      expect(t.session.phase, VoicePhase.thinking);
      expect(t.session.heard, 'جامعة مصراتة');
      expect(t.server.sent.length, 1);
      t.server.hold!.complete();
      t.server.hold = null;
      await _settle();
      expect(t.server.sent.length, 2);
      expect(t.server.body(1), containsPair('session', 's-1'));
      expect(t.session.stage, 'confirm');
      expect(t.mouth.played, ['${_clip}confirm'], reason: 'the greeting is never said after he already answered it');
    });

    test('he says nothing: the captain greets him aloud, then listens again', () async {
      final t = _Talk();
      t.server.answers.add(_hello);
      unawaited(t.session.start());
      await _settle();
      expect(t.ears.open, isTrue);
      t.ears.silence();
      await _settle();
      expect(t.session.phase, VoicePhase.speaking);
      expect(t.session.talking, isTrue);
      expect(t.mouth.played, ['${_clip}ask_to']);
      expect(t.ears.open, isFalse);
      t.mouth.finish();
      await _settle();
      expect(t.session.phase, VoicePhase.listening);
      expect(t.ears.listens, 2);
      expect(t.session.note, isNull);
    });

    test('no microphone: the greeting aloud, then the line that says to type', () async {
      final t = _Talk();
      t.ears.allowed = false;
      t.server.answers.add(_hello);
      unawaited(t.session.start());
      await _settle();
      expect(t.session.phase, VoicePhase.speaking);
      expect(t.ears.listens, 0);
      t.mouth.finish();
      await _settle();
      expect(t.session.phase, VoicePhase.idle);
      expect(t.session.note, VoiceSession.noMic);
    });

    test('closed for him, or no connection: the open microphone closes at once', () async {
      for (final status in [403, 500]) {
        final t = _Talk();
        t.server.hold = Completer<void>();
        t.server.answers.add(status);
        unawaited(t.session.start());
        await _settle();
        expect(t.ears.open, isTrue);
        t.server.hold!.complete();
        t.server.hold = null;
        await _settle();
        expect(t.ears.open, isFalse, reason: '$status');
        expect(t.session.phase, VoicePhase.failed, reason: '$status');
        expect(t.session.closed, status == 403);
        expect(t.session.say, status == 403 ? VoiceSession.notOpen : VoiceSession.noNet);
      }
    });

    test('the server said no while the phone was still asking for the microphone: it never opens', () async {
      final t = _Talk();
      t.ears.asking = Completer<void>();
      t.server.answers.add(403);
      unawaited(t.session.start());
      await _settle();
      t.ears.asking!.complete();
      await _settle();
      expect(t.ears.listens, 0);
      expect(t.session.phase, VoicePhase.failed);
      expect(t.session.closed, isTrue);
    });

    test('typing while the microphone is open closes it and uses the same conversation', () async {
      final t = _Talk();
      t.server.answers.addAll([_hello, _readBack]);
      unawaited(t.session.start());
      await _settle();
      unawaited(t.session.type('جامعة مصراتة'));
      await _settle();
      expect(t.ears.open, isFalse);
      expect(t.server.sent.length, 2);
      expect(t.server.body(1), containsPair('session', 's-1'));
      expect(t.session.stage, 'confirm');
    });

    test('a very long sentence is cut to what the server reads', () async {
      final t = _Talk();
      t.server.answers.addAll([_hello, _reply('unclear', 'سامحني، ما فهمتش عليك. قولّي اسم المكان اللي تبي تمشيله.')]);
      unawaited(t.session.start());
      await _settle();
      t.ears.hear(List.filled(120, 'كلام').join(' '));
      await _settle();
      expect((t.server.body(1)['text'] as String).length, VoiceSession.maxWords);
    });

    test('a sentence that began on the home screen goes on here: no greeting, no second microphone', () async {
      final t = _Talk();
      final over = VoiceHandOver('نبي');
      unawaited(t.session.start(first: over));
      await _settle();
      expect(t.session.phase, VoicePhase.listening);
      expect(t.session.heard, 'نبي');
      expect(t.session.say, VoiceSession.greeting);
      over.words.value = 'نبي نمشي للجامعة';
      expect(t.session.heard, 'نبي نمشي للجامعة');
      expect(t.server.sent, isEmpty);
      expect(t.ears.listens, 0);

      t.server.answers.addAll([_findUni, _readBack]);
      over.finish('نبي نمشي لجامعة مصراتة');
      await _settle();
      expect(t.server.sent.first.method, 'POST');
      expect(t.server.body(0)['text'], 'نبي نمشي لجامعة مصراتة');
      expect(t.server.body(0).containsKey('session'), isFalse, reason: 'the server opens the conversation for this sentence');
      expect(t.session.stage, 'confirm');
      expect(t.mouth.played, ['${_clip}confirm']);

      // the talk goes on in the conversation the server opened
      t.mouth.finish();
      await _settle();
      t.server.answers.add(_done);
      t.ears.hear('نعم');
      await _settle();
      expect(t.server.body(2), containsPair('session', 's-1'));
      expect(t.server.body(2), containsPair('text', 'نعم'));
    });

    test('he only called («يا تاكسيستا» and no more): the captain greets him aloud, then listens', () async {
      final t = _Talk();
      final over = VoiceHandOver('');
      t.server.answers.add(_hello);
      unawaited(t.session.start(first: over));
      await _settle();
      expect(t.session.phase, VoicePhase.listening, reason: 'the home\'s microphone is still his');
      expect(t.server.sent.single.method, 'GET', reason: 'the conversation is opened while he may still talk');
      over.finish('');
      await _settle();
      expect(t.server.sent.single.method, 'GET');
      expect(t.session.phase, VoicePhase.speaking);
      expect(t.mouth.played, ['${_clip}ask_to']);
      expect(t.ears.listens, 0);
      t.mouth.finish();
      await _settle();
      expect(t.session.phase, VoicePhase.listening);
      expect(t.ears.listens, 1);
    });

    test('owner 2026-12-19: the greeting kept from the last talk is said the moment he stops, before the server answers', () async {
      SharedPreferences.setMockInitialValues({
        'voice_hello_clip': jsonEncode({'say': 'أهلين! معاك تاكسيستا. لوين تبي تمشي؟', 'audio': '${_clip}kept', 'at': DateTime.now().toIso8601String()}),
      });
      final t = _Talk();
      t.server.hold = Completer<void>(); // a weak network: the server is slow
      t.server.answers.addAll([_hello, _readBack]);
      final over = VoiceHandOver('');
      unawaited(t.session.start(first: over));
      await _settle();
      over.finish('');
      await _settle();
      expect(t.mouth.played, ['${_clip}kept'], reason: 'from the phone itself: no trip to the server first');
      expect(t.session.phase, VoicePhase.speaking);
      expect(t.session.talking, isTrue);
      t.mouth.finish();
      await _settle();
      expect(t.ears.listens, 0, reason: 'the conversation is not open yet');
      t.server.hold!.complete();
      t.server.hold = null;
      await _settle();
      expect(t.session.phase, VoicePhase.listening);
      expect(t.mouth.played, ['${_clip}kept'], reason: 'never said twice');
      t.ears.hear('جامعة مصراتة');
      await _settle();
      expect(t.server.body(1), containsPair('session', 's-1'));
      expect(t.session.stage, 'confirm');
    });

    test('the greeting\'s clip is kept for the next call, and an old one is not used', () async {
      final t = _Talk();
      t.server.answers.add(_hello);
      unawaited(t.session.start());
      await _settle();
      final kept = await VoiceHello.load();
      expect(kept?.audio, '${_clip}ask_to');
      expect(kept?.say, 'أهلين! معاك تاكسيستا. لوين تبي تمشي؟');
      VoiceHello.now = () => DateTime.now().add(const Duration(hours: 31));
      expect(await VoiceHello.load(), isNull, reason: 'its signed link may be over');
      VoiceHello.now = DateTime.now;
      final warmed = <String>[];
      VoiceHello.warmer = warmed.addAll;
      await VoiceHello.warm();
      expect(warmed, ['${_clip}ask_to']);
      VoiceHello.warmer = ClipMouth.warm;
      t.session.dispose();
    });

    test('a kept clip that will not play gives way to the server\'s own greeting', () async {
      SharedPreferences.setMockInitialValues({
        'voice_hello_clip': jsonEncode({'say': 'أهلين!', 'audio': '${_clip}old', 'at': DateTime.now().toIso8601String()}),
      });
      final t = _Talk();
      t.mouth.works = false;
      t.server.hold = Completer<void>();
      t.server.answers.add(_hello);
      final over = VoiceHandOver('');
      unawaited(t.session.start(first: over));
      await _settle();
      over.finish('');
      await _settle();
      expect(t.mouth.played, ['${_clip}old']);
      t.server.hold!.complete();
      t.server.hold = null;
      await _settle();
      expect(t.mouth.played, ['${_clip}old', '${_clip}ask_to']);
    });

    test('closing the page closes its own microphone, and never one it did not open', () async {
      final t = _Talk();
      await t.greeted();
      expect(t.ears.open, isTrue);
      t.session.dispose();
      expect(t.ears.open, isFalse);

      // the answer is on screen and the home screen is already listening again for the call
      final u = _Talk();
      u.server.answers.add(_hello);
      unawaited(u.session.start(fast: false));
      await _settle();
      expect(u.session.phase, VoicePhase.speaking);
      final cancels = u.ears.cancels;
      u.session.dispose();
      expect(u.ears.cancels, cancels);
    });
  });

  test('the route on the map: a soft curve from his place through the stops to the destination', () {
    const a = VoicePlace(name: 'مكانك', address: '', lat: 32.37, lng: 15.09), b = VoicePlace(name: 'جزيرة العلم', address: '', lat: 32.38, lng: 15.10);
    final line = VoiceRouteMap.curve([a, b]);
    expect(line.length, 33);
    expect([line.first.latitude, line.first.longitude, line.last.latitude, line.last.longitude], [32.37, 15.09, 32.38, 15.10]);
    expect(VoiceRouteMap.curve([a, b, a]).length, 65, reason: 'a leg shares its first point with the one before');
    expect(VoiceRouteMap.stopsOf(const VoiceOrder(from: a, to: VoicePlace(name: 'x', address: '', lat: 0, lng: 0))).length, 1);
  });

  group('the mouth follows the sound (owner 2026-12-18)', () {
    test('a clip still arriving keeps the mouth closed; it moves when the sound starts and stops with it', () async {
      final t = _Talk();
      t.mouth.slow = true;
      var changes = 0;
      t.session.addListener(() => changes++);
      t.server.answers.add(_hello);
      unawaited(t.session.start(fast: false));
      await _settle();
      expect(t.session.phase, VoicePhase.speaking);
      expect(t.mouth.played, ['${_clip}ask_to']);
      expect(t.session.talking, isFalse, reason: 'no sound yet: the mouth does not go ahead of the voice');
      expect(t.mouth.fetched, contains('${_clip}ask_to'), reason: 'the clip is asked for before it is played');

      final before = changes;
      t.mouth.begin();
      expect(t.session.talking, isTrue);
      expect(changes, greaterThan(before), reason: 'the mascot is redrawn the moment the sound starts');

      t.mouth.finish();
      await _settle();
      expect(t.session.talking, isFalse);
      expect(t.session.phase, VoicePhase.listening);
    });

    test('a read-back: every piece is asked for at once, before the first plays; the mouth rests between pieces', () async {
      final t = _Talk();
      await t.greeted();
      t.mouth.slow = true;
      t.mouth.fetched.clear();
      t.server.answers.add({
        'session': 's-1', 'stage': 'confirm', 'say': 'من مكانك إلى جامعة مصراتة · نأكدوا؟', 'audio': 'https://t/short',
        'parts': ['https://t/from', 'https://t/to', 'https://t/ok'], 'order': const <String, Object>{},
      });
      t.ears.hear('لجامعة مصراتة');
      await _settle();
      expect(t.mouth.fetched, ['https://t/from', 'https://t/to', 'https://t/ok']);
      expect(t.mouth.fetched, isNot(contains('https://t/short')), reason: 'the whole line is only for a piece that will not play');
      for (var i = 0; i < 3; i++) {
        expect(t.session.talking, isFalse, reason: 'piece $i still arriving');
        t.mouth.begin();
        expect(t.session.talking, isTrue);
        t.mouth.finish();
        await _settle();
      }
      expect(t.session.talking, isFalse);
      expect(t.session.phase, VoicePhase.listening);
    });

    test('the clip\'s file name is the same on every run and differs from clip to clip', () {
      expect(ClipMouth.fileKey('https://t/a.mp3'), ClipMouth.fileKey('https://t/a.mp3'));
      expect(ClipMouth.fileKey('https://t/a.mp3'), isNot(ClipMouth.fileKey('https://t/b.mp3')));
      expect(ClipMouth.fileKey('https://t/a.mp3'), matches(RegExp(r'^[0-9a-f]+_15$')));
    });
  });

  group('after the yes it books by itself (owner 2026-12-15)', () {
    const fixed = VoiceChoice(key: 'fixed', index: 0, name: 'تاكسيستا اقتصادي', price: '12 د.ل');
    const offer = VoiceChoice(key: 'offer', index: 1, name: 'تاكسيستا مفاوضة', price: '14 د.ل');
    final choose = {
      ..._reply('choose', 'تحب اقتصادي ولا مفاوضة؟', from: _mine, to: _uni),
      'more': {'one': '${_clip}one', 'booked': '${_clip}booked'},
    };

    test('the prices are said, his word books that service with the app\'s own button', () async {
      final asked = <VoiceOrder>[];
      final t = _Talk(quote: (o) async {
        asked.add(o);
        return const [fixed, offer];
      });
      await t.greeted();
      t.server.answers.add(_readBack);
      t.ears.hear('نبي نمشي لجامعة مصراتة');
      await _settle();
      t.mouth.finish();
      await _settle();
      expect(t.server.body(1)['auto'], isTrue, reason: 'the newer app says it books by itself');

      t.server.answers.add(choose);
      t.ears.hear('ايوا');
      await _settle();
      expect(asked.single.to!.name, 'جامعة مصراتة');
      expect(t.session.say, 'تاكسيستا اقتصادي بـ12 د.ل ولا تاكسيستا مفاوضة بـ14 د.ل؟');
      expect(t.session.choices, [fixed, offer]);
      expect(t.mouth.played.last, '${_clip}choose');
      t.mouth.finish();
      await _settle();
      expect(t.session.phase, VoicePhase.listening);

      t.ears.hear('خلّيها مفاوضة');
      await _settle();
      expect(t.server.sent, hasLength(3), reason: 'his answer is understood on the phone');
      expect(t.session.say, VoiceSession.booked);
      expect(t.mouth.played.last, '${_clip}booked');
      expect(t.booked, isEmpty, reason: 'he hears it before the screen changes');
      t.mouth.finish();
      await _settle();
      expect(t.booked, [offer]);
      expect(t.session.phase, VoicePhase.done);
      expect(t.done, isEmpty);
    });

    test('owner 2026-12-19: booked, the screen comes up at once and «تمام…» goes on over it', () async {
      final carried = <VoiceReply>[];
      final t = _Talk(quote: (_) async => const [fixed, offer], carry: carried.add);
      await t.greeted();
      t.server.answers.add(_readBack);
      t.ears.hear('نبي نمشي لجامعة مصراتة');
      await _settle();
      t.mouth.finish();
      await _settle();
      t.server.answers.add(choose);
      t.ears.hear('ايوا');
      await _settle();
      t.mouth.finish();
      await _settle();
      t.ears.hear('مفاوضة');
      await _settle();
      expect(t.booked, [offer], reason: 'no wait for the clip');
      expect(carried.single.audio, '${_clip}booked');
      expect(carried.single.say, VoiceSession.booked);
      expect(t.mouth.played, isNot(contains('${_clip}booked')), reason: 'said once, by the one that stays');
      expect(t.session.phase, VoicePhase.done);
    });

    test('«تمام…» is on the phone before his word: it is fetched with the prices', () async {
      final t = _Talk(quote: (_) async => const [fixed, offer]);
      await t.greeted();
      t.server.answers.add(_readBack);
      t.ears.hear('نبي نمشي لجامعة مصراتة');
      await _settle();
      t.mouth.finish();
      await _settle();
      t.server.answers.add(choose);
      t.ears.hear('ايوا');
      await _settle();
      expect(t.mouth.fetched, contains('${_clip}booked'));
      expect(t.mouth.played, isNot(contains('${_clip}booked')), reason: 'fetched, not said yet');
      t.mouth.finish();
      await _settle();
      t.ears.hear('اقتصادي');
      await _settle();
      expect(t.mouth.played.last, '${_clip}booked');
    });

    test('the prices with their numbers play as recorded pieces in the same voice once the morning recorded them', () async {
      const f = VoiceChoice(key: 'fixed', index: 0, name: 'تاكسيستا اقتصادي', price: '12 د.ل', amount: 12, currency: 'LYD');
      const o = VoiceChoice(key: 'offer', index: 1, name: 'تاكسيستا مفاوضة', price: '14.5 د.ل', amount: 14.5, currency: 'LYD');
      final t = _Talk(quote: (_) async => const [f, o]);
      await t.greeted();
      t.server.answers.add(_readBack);
      t.ears.hear('نبي نمشي لجامعة مصراتة');
      await _settle();
      t.mouth.finish();
      await _settle();
      t.server.says.add({'say': 'تحب اقتصادي بـ12 ولا مفاوضة بـ14.5؟', 'parts': ['${_clip}p1', '${_clip}p2'], 'audio': '${_clip}choose'});
      t.server.answers.add(choose);
      t.ears.hear('ايوا');
      await _settle();
      expect(jsonDecode(t.server.said.single.body), {
        'kind': 'prices',
        'items': [
          {'key': 'fixed', 'price': 12.0},
          {'key': 'offer', 'price': 14.5}
        ],
        'currency': 'LYD'
      });
      expect(t.session.say, 'تاكسيستا اقتصادي بـ12 د.ل ولا تاكسيستا مفاوضة بـ14.5 د.ل؟', reason: 'the screen keeps the app\'s own names');
      expect(t.mouth.played.last, '${_clip}p1');
      t.mouth.finish();
      await _settle();
      expect(t.mouth.played.last, '${_clip}p2');
      t.mouth.finish();
      await _settle();
      expect(t.session.phase, VoicePhase.listening);
    });

    test('no price: the price screen as before; one service: «نطلبوه؟» and a yes books it', () async {
      final none = _Talk(quote: (_) async => const []);
      await none.greeted();
      none.server.answers.add(choose);
      none.ears.hear('ايوا');
      await _settle();
      expect(none.done, hasLength(1));
      expect(none.booked, isEmpty);

      final t = _Talk(quote: (_) async => const [fixed]);
      await t.greeted();
      t.server.answers.add(choose);
      t.ears.hear('ايوا');
      await _settle();
      expect(t.session.say, 'تاكسيستا اقتصادي بـ12 د.ل. نطلبوه؟');
      expect(t.mouth.played.last, '${_clip}one');
      t.mouth.finish();
      await _settle();
      t.ears.hear('ايوا اطلب');
      await _settle();
      t.mouth.finish();
      await _settle();
      expect(t.booked, [fixed]);
    });

    test('his favourite near: asked first with his name and the place, a yes books it to him first', () async {
      const salem = VoiceFav(id: 77, lat: 32.377, lng: 15.093, name: 'سالم', minutes: 4, near: 'سوق منير');
      final t = _Talk(quote: (_) async => const [fixed, offer], favourite: (_) async => salem);
      await t.greeted();
      t.server.answers.add({
        ...choose,
        'more': {'one': null, 'booked': '${_clip}booked', 'fav': '${_clip}fav'},
      });
      t.ears.hear('ايوا');
      await _settle();
      t.mouth.finish();
      await _settle();
      t.ears.hear('اقتصادي');
      await _settle();
      await _settle();
      expect(t.session.stage, 'fav');
      expect(t.session.fav, salem);
      expect(t.session.say, 'كابتنك المفضّل سالم قريب منك، قريب من سوق منير، 4 دقايق. نطلبوه هو الأول؟');
      expect(t.mouth.played.last, '${_clip}fav');
      t.mouth.finish();
      await _settle();
      t.ears.hear('ايوا هو');
      await _settle();
      t.mouth.finish();
      await _settle();
      expect(t.booked, [fixed]);
      expect(t.favs, [77]);

      // «لا»: booked as usual, the favourites' wait skipped
      final no = _Talk(quote: (_) async => const [fixed], favourite: (_) async => salem);
      await no.greeted();
      no.server.answers.add(choose);
      no.ears.hear('ايوا');
      await _settle();
      no.mouth.finish();
      await _settle();
      no.ears.hear('ايوا');
      await _settle();
      await _settle();
      no.mouth.finish();
      await _settle();
      unawaited(no.session.favAnswer(false));
      await _settle();
      no.mouth.finish();
      await _settle();
      expect(no.favs, [0]);
      expect(const VoiceFav(id: 1, lat: 0, lng: 0).line, 'كابتنك المفضّل قريب منك. نطلبوه هو الأول؟', reason: 'a hidden name, no place known');
    });

    test('the favourite asked about: free, placed, within 3 km, nearest first', () async {
      final order = VoiceReply.parse(_reply('choose', 'x', from: _mine, to: _uni))!.order;
      Map<String, dynamic> f(int id, double km, {bool busy = false, bool far = false, bool hidden = false}) =>
          {'driver_id': id, 'first_name': 'ك$id', 'name_hidden': hidden, 'distance_km': km, 'eta_minutes': 5, 'busy': busy, 'far': far, 'lat': 32.37, 'lng': 15.09};
      final asked = <String>[];
      Future<String?> near(double a, double b) async {
        asked.add('$a,$b');
        return 'سوق منير';
      }

      final got = await VoiceBooking.favourite(order,
          around: (_, __) async => {
                'favorites': [f(1, 1.0, busy: true), f(2, 0.8, far: true), f(3, 2.5, hidden: true), f(4, 1.0)]
              },
          near: near);
      expect([got!.id, got.name, got.near, got.minutes], [3, null, 'سوق منير', 5]);
      expect(await VoiceBooking.favourite(order, around: (_, __) async => {'favorites': [f(5, 3.4)]}, near: near), isNull);
      expect(await VoiceBooking.favourite(order, around: (_, __) async => null, near: near), isNull);
      FavoritesFirst.voice(77);
      expect(FavoritesFirst.takeVoice(), 77);
      expect(FavoritesFirst.takeVoice(), isNull, reason: 'once');
    });

    test('his words for a service', () {
      expect(VoiceChoice.heard('اقتصادي', const [fixed, offer]), fixed);
      expect(VoiceChoice.heard('المفاوضة يا خوي', const [fixed, offer]), offer);
      expect(VoiceChoice.heard('الثاني', const [fixed, offer]), offer);
      expect(VoiceChoice.heard('الأول', const [fixed, offer]), fixed);
      expect(VoiceChoice.heard('ايوا', const [fixed, offer]), isNull, reason: 'a yes chooses only when one fits');
      expect(VoiceChoice.heard('ايوا', const [fixed]), fixed);
      expect(VoiceChoice.refused('لا، خلاص'), isTrue);
      expect(VoiceChoice.refused('لازم اقتصادي'), isFalse);
    });
  });

  group('on the search screen (owner 2026-12-17)', () {
    final a = NearbyDriverCandidate(data: const {'id': 1, 'counter_offer': 13}, distance: 2200);
    final b = NearbyDriverCandidate(data: const {'id': 2, 'counter_offer': 15}, distance: 600);
    tearDown(() {
      VoiceCompanion.end();
      VoiceCompanion.api = VoiceAssistantApi.new;
      VoiceCompanion.mouth = ClipMouth.new;
      VoiceCompanion.ears = () => PhoneEars.shared;
      VoiceCompanion.accepted = () => userRequestData['accepted_at'] != null;
    });

    testWidgets('a fixed price: no offer to read, and once a captain takes it he still hears he is coming', (tester) async {
      final server = FakeServer(), mouth = FakeMouth();
      VoiceCompanion.api = () => server.api;
      VoiceCompanion.mouth = () => mouth;
      server.says.add({'say': 'الكابتن في طريقه ليك. جهّز روحك.', 'parts': [], 'audio': '${_clip}coming'});
      VoiceCompanion.start();
      await tester.pumpWidget(MaterialApp(home: VoiceCompanionCard.over(const SizedBox.expand(), drivers: const [], onAccept: (_) async => true)));
      expect(find.byKey(const Key('voice-companion-mic')), findsOneWidget, reason: 'he may say «نلغي» any time');
      var taken = true;
      VoiceCompanion.accepted = () => taken;
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pump();
      expect(jsonDecode(server.said.single.body)['kind'], 'coming');
      expect(mouth.played, ['${_clip}coming']);
      mouth.finish();
      expect(VoiceCompanion.on, isFalse);

      // cancelled: nothing said
      taken = false;
      VoiceCompanion.start();
      await tester.pumpWidget(MaterialApp(home: VoiceCompanionCard.over(const SizedBox.expand(), drivers: const [], onAccept: (_) async => true)));
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pump();
      expect(server.said, hasLength(1));
      expect(VoiceCompanion.on, isFalse);
    });

    test('the offers read cheapest first, and his words pick one', () {
      expect(VoiceCompanion.offersOf([b, a, NearbyDriverCandidate(data: const {'id': 3}, distance: 100)]), [a, b]);
      expect(VoiceCompanion.pick('الثاني', [a, b]), 1);
      expect(VoiceCompanion.pick('خوذ الأقرب', [a, b]), 1);
      expect(VoiceCompanion.pick('الأرخص', [a, b]), 0);
      expect(VoiceCompanion.pick('اقبل', [a]), 0);
      expect(VoiceCompanion.pick('ايوا', [a, b]), isNull, reason: 'a yes to two offers: which one is asked');
      expect(VoiceCompanion.pick('لا', [a]), isNull);
    });

    testWidgets('it reads the offers in its voice, hears «الثاني», accepts it and says the captain is coming', (tester) async {
      final server = FakeServer(), ears = FakeEars(), mouth = FakeMouth();
      VoiceCompanion.api = () => server.api;
      VoiceCompanion.ears = () => ears;
      VoiceCompanion.mouth = () => mouth;
      server.says.add({'say': 'وصلوك 2 عروض: الأول بـ13…', 'parts': ['${_clip}o1', '${_clip}o2'], 'audio': '${_clip}offers'});
      server.says.add({'say': 'الكابتن في طريقه ليك. يوصلك في 2 دقايق. جهّز روحك.', 'parts': [], 'audio': '${_clip}coming'});
      final accepted = <String>[];
      Widget screen(List<NearbyDriverCandidate> d) => MaterialApp(
          home: Scaffold(
              body: VoiceCompanionCard.over(const SizedBox.expand(), drivers: d, onAccept: (x) async {
            accepted.add(x.driverId);
            return true;
          })));

      await tester.pumpWidget(screen([a, b]));
      expect(find.byKey(const Key('voice-companion')), findsNothing, reason: 'only for a ride booked by voice');
      VoiceCompanion.start();
      await tester.pumpWidget(screen(const []));
      expect(find.byKey(const Key('voice-companion')), findsOneWidget);
      await tester.pumpWidget(screen([b, a]));
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(jsonDecode(server.said.single.body)['items'], [
        {'price': 13.0, 'km': 2.2},
        {'price': 15.0, 'km': 0.6}
      ]);
      expect(find.text('وصلوك 2 عروض: الأول بـ13…'), findsOneWidget);
      expect(mouth.played, ['${_clip}o1']);
      mouth.finish();
      await tester.pump();
      mouth.finish();
      await tester.pump();
      await tester.pump();
      expect(mouth.played, ['${_clip}o1', '${_clip}o2']);
      expect(ears.open, isTrue, reason: 'it listens for his choice');

      ears.hear('الثاني');
      await tester.pump();
      await tester.pump();
      expect(accepted, ['2']);
      await tester.pump();
      expect(jsonDecode(server.said.last.body), {'kind': 'coming', 'items': [], 'minutes': 2});
      expect(find.text('الكابتن في طريقه ليك. جهّز روحك.'), findsOneWidget);
      await tester.pump();
      expect(mouth.played.last, '${_clip}coming');
      mouth.finish();
      expect(VoiceCompanion.on, isFalse);
    });

  });

  group('«نبي نلغي» on the search screen (owner 2026-12-19)', () {
    const reasons = [
      {'id': 11, 'reason': 'غيرت رأيي'},
      {'id': 12, 'reason': 'أجرب التطبيق'},
      {'id': 13, 'reason': 'طوّل البحث وما لقيتش كابتن'},
      {'id': 14, 'reason': 'حطيت المكان غلط'},
    ];
    late FakeServer server;
    late FakeEars ears;
    late List<FakeMouth> mouths;
    late List<(String, bool?)> cancels;
    late List<String> quoted;
    Map? fee;
    String result = 'success';

    setUp(() {
      server = FakeServer();
      ears = FakeEars();
      mouths = [];
      cancels = [];
      quoted = [];
      fee = null;
      result = 'success';
      VoiceCompanion.forgetLines();
      VoiceCompanion.api = () => server.api;
      VoiceCompanion.ears = () => ears;
      VoiceCompanion.mouth = () {
        final m = FakeMouth();
        mouths.add(m);
        return m;
      };
      VoiceCompanion.rideId = () => '501';
      VoiceCompanion.quote = (id) async {
        quoted.add(id);
        return fee;
      };
      VoiceCompanion.reasons = () async => reasons;
      VoiceCompanion.listensAlways = () => true;
      VoiceCompanion.inCall = () => false;
      VoiceCompanion.accepted = () => false;
    });
    tearDown(() {
      VoiceCompanion.end();
      VoiceCompanion.forgetLines();
      VoiceCompanion.api = VoiceAssistantApi.new;
      VoiceCompanion.mouth = ClipMouth.new;
      VoiceCompanion.ears = () => PhoneEars.shared;
      VoiceCompanion.accepted = () => userRequestData['accepted_at'] != null;
      VoiceCompanion.rideId = () => userRequestData['id']?.toString();
      VoiceCompanion.quote = CancelQuote.fetch;
      VoiceCompanion.listensAlways = () => VoiceWake.supported();
    });

    Widget screen({List<NearbyDriverCandidate> drivers = const []}) => MaterialApp(
          home: Scaffold(
            body: VoiceCompanionCard.over(const SizedBox.expand(), drivers: drivers, onAccept: (_) async => true, onCancel: (reason, compensate) async {
              cancels.add((reason, compensate));
              return result;
            }),
          ),
        );

    Future<void> up(WidgetTester tester) async {
      VoiceCompanion.start();
      await tester.pumpWidget(screen());
      await tester.pump();
      await tester.pump();
    }

    String said(WidgetTester tester) => tester.widget<Text>(find.byKey(const Key('voice-companion-text'))).data!;

    testWidgets('he says «نبي نلغي»: asked why, his reason matched to the list, cancelled with the app\'s own cancel', (tester) async {
      server.says.addAll([
        {'say': VoiceCompanion.lines['cancel_why'], 'parts': [], 'audio': '${_clip}why'},
        {'say': VoiceCompanion.lines['cancel_done'], 'parts': [], 'audio': '${_clip}done'},
      ]);
      await up(tester);
      expect(ears.modes.last, VoiceListen.wake, reason: 'the whole search, quietly, on the phone itself');
      expect(said(tester), contains('«نلغي»'), reason: 'he is told he can');

      ears.partial('نبي نلغي');
      await tester.pump(const Duration(milliseconds: 700));
      expect(ears.stops, 1, reason: 'acted on once his words stay still');
      await tester.pump();
      await tester.pump();
      expect(quoted, ['501'], reason: 'the fee asked first');
      expect(jsonDecode(server.said.first.body), containsPair('key', 'cancel_why'));
      expect(said(tester), VoiceCompanion.lines['cancel_why']);
      for (final r in reasons) {
        expect(find.byKey(ValueKey('voice-cancel-reason-${r['id']}')), findsOneWidget, reason: 'the app\'s own reasons on the card');
      }
      expect(find.byKey(const Key('voice-cancel-other')), findsOneWidget);
      expect(mouths.first.played, ['${_clip}why']);
      mouths.first.finish();
      await tester.pump();
      await tester.pump();
      expect(ears.modes.last, VoiceListen.sentence);

      ears.hear('حطيت العنوان غلط');
      await tester.pump();
      await tester.pump();
      expect(cancels, [('14', null)]);
      await tester.pump();
      expect(VoiceCompanion.on, isFalse);
      expect(mouths.last.played, ['${_clip}done'], reason: '«تمام، لغينا المشوار.» even as the screen goes');
      expect(said(tester), VoiceCompanion.lines['cancel_done']);
    });

    testWidgets('a fee: the server\'s words on the card, «نأكدوا؟», then «سبب آخر» with his own words', (tester) async {
      fee = {'applies': true, 'title': 'الكابتن قرّب منك', 'message': 'الإلغاء توا عليه 5 د.ل للكابتن.', 'mandatory': true, 'pay_label': 'كمّل الإلغاء', 'wait_label': 'خليها، نستنى الكابتن'};
      await up(tester);
      ears.hear('خلاص ما نبيش');
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.text('الكابتن قرّب منك\nالإلغاء توا عليه 5 د.ل للكابتن.'), findsOneWidget);
      expect(said(tester), VoiceCompanion.lines['cancel_fee']);
      expect(find.byKey(const Key('voice-cancel-pay')), findsOneWidget);
      expect(find.byKey(const Key('voice-cancel-wait')), findsOneWidget);
      expect(find.byKey(const Key('voice-cancel-free')), findsNothing);
      ears.hear('ايوا اكد');
      await tester.pump();
      await tester.pump();
      expect(said(tester), VoiceCompanion.lines['cancel_why'], reason: '«خلاص ما نبيش» names no reason: asked');
      ears.hear('سبب آخر');
      await tester.pump();
      await tester.pump();
      expect(said(tester), VoiceCompanion.lines['cancel_say']);
      ears.hear('عندي ظرف في البيت');
      await tester.pump();
      await tester.pump();
      expect(cancels, [('عندي ظرف في البيت', true)], reason: 'the fee accepted goes with the cancel');
    });

    testWidgets('«خليها» keeps the ride; silence twice keeps it too; the search goes on listening', (tester) async {
      await up(tester);
      ears.hear('ألغي');
      await tester.pump();
      await tester.pump();
      await tester.pump();
      ears.hear('لا لا خليها');
      await tester.pump();
      await tester.pump();
      expect(cancels, isEmpty);
      expect(said(tester), VoiceCompanion.lines['cancel_kept']);
      await tester.pump();
      expect(ears.modes.last, VoiceListen.wake, reason: 'back to listening for «نلغي»');

      ears.hear('نبي نلغي');
      await tester.pump();
      await tester.pump();
      await tester.pump();
      ears.silence();
      await tester.pump();
      await tester.pump();
      expect(said(tester), VoiceCompanion.lines['cancel_say']);
      ears.silence();
      await tester.pump();
      await tester.pump();
      expect(cancels, isEmpty, reason: 'it may never have been him');
      expect(said(tester), VoiceCompanion.lines['cancel_unheard']);
    });

    testWidgets('«ما نبيش نلغي», talk around him and «ما تلغيش» never start it', (tester) async {
      await up(tester);
      for (final words in ['ما نبيش نلغي', 'ما تلغيش', 'نبي قهوة', 'اللغة العربية صعبة']) {
        ears.partial(words);
        await tester.pump(const Duration(seconds: 1));
        ears.hear(words);
        await tester.pump();
        await tester.pump();
      }
      expect(quoted, isEmpty);
      expect(find.byKey(const Key('voice-cancel-other')), findsNothing);
    });

    testWidgets('the reason already in his words skips the question; a tapped or typed reason cancels too; a failure keeps it', (tester) async {
      await up(tester);
      ears.hear('نبي نلغي حطيت المكان غلط');
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(cancels, [('14', null)]);

      // a reason tapped
      cancels.clear();
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await up(tester);
      ears.hear('الغيه');
      await tester.pump();
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('voice-cancel-reason-12')));
      await tester.pump();
      expect(cancels, [('12', null)]);

      // his own words typed; the server refuses: the ride stays and he hears so
      cancels.clear();
      result = 'failed';
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await up(tester);
      ears.hear('كنسل');
      await tester.pump();
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const Key('voice-cancel-other')));
      await tester.pump();
      await tester.enterText(find.byKey(const Key('voice-cancel-text')), 'تأخرت على موعد');
      await tester.tap(find.byKey(const Key('voice-cancel-send')));
      await tester.pump();
      await tester.pump();
      expect(cancels, [('تأخرت على موعد', null)]);
      expect(said(tester), VoiceCompanion.lines['cancel_failed']);
      expect(VoiceCompanion.on, isTrue);
    });

    testWidgets('said in the assistant\'s page while the search runs: the card starts with it', (tester) async {
      VoiceCompanion.start(cancel: 'نبي نلغي');
      await tester.pumpWidget(screen());
      await tester.pump();
      await tester.pump();
      expect(quoted, ['501']);
      expect(find.byKey(const ValueKey('voice-cancel-reason-11')), findsOneWidget);
    });

    test('the assistant\'s page hands «نبي نلغي» to the search screen, and the booked line no longer holds the booking', () async {
      final handed = <String>[];
      final t = _Talk(onCancelSearch: (w) {
        if (!VoiceCancel.wants(w)) return false;
        handed.add(w);
        return true;
      });
      await t.greeted();
      t.ears.hear('نبي نلغي المشوار');
      await _settle();
      expect(handed, ['نبي نلغي المشوار']);
      expect(t.server.sent.where((r) => r.method == 'POST'), isEmpty, reason: 'never sent to the talk');
      expect(t.session.phase, VoicePhase.done);
    });
  });

  group('the call («يا تاكسيستا», «نبي تاكسي»)', () {
    String? rest(String said) => VoiceWake.match(said)?.rest;

    test('«يا تاكسيستا» anywhere in what he says; what follows it is the first sentence', () {
      expect(rest('يا تاكسيستا'), '');
      expect(rest('يا تاكسيستا نبي نمشي للجامعة'), 'نبي نمشي للجامعة');
      expect(rest('يا تاكسيستا، نبي نمشي للجامعة.'), 'نبي نمشي للجامعة');
      expect(rest('يَا تَاكْسِيسْتَا وصلني للسوق'), 'وصلني للسوق');
      expect(rest('والله زحمة اليوم يا تاكسيستا خوذني للمستشفى'), 'خوذني للمستشفى');
      expect(rest('ياتاكسيستا خوذني للمستشفى'), 'خوذني للمستشفى');
      expect(rest('يا تاكسي ستا نبي نروح للحوش'), 'نبي نروح للحوش');
      expect(rest('ya taxista'), '');
      // owner 2026-12-17: the phone cuts the name in two and mishears its end
      expect(rest('يا تاكسي استاذ نبي نمشي للسوق'), 'نبي نمشي للسوق');
      expect(rest('تكسي سته خوذني للجامعة'), 'خوذني للجامعة');
      expect(rest('يا تاكس سيستا'), '');
      expect(rest('ya taxi sta'), '');
      // owner 2026-12-19: «يا تاكسي» calls (the phone loses the end of the name); «تاكسي» without «يا» never does
      expect(rest('يا تاكسي وين انت'), 'وين انت');
    });

    test('«تاكسيستا» as his first word, after a greeting or not', () {
      expect(rest('تاكسيستا'), '');
      expect(rest('تاكسيستا وصلني للسوق'), 'وصلني للسوق');
      expect(rest('مرحبا تاكسيستا'), '');
      expect(rest('السلام عليكم تاكسيستا نبي نمشي للمطار'), 'نبي نمشي للمطار');
      expect(rest('Taxista'), '');
      expect(rest('taxista نبي نمشي للمطار'), 'نبي نمشي للمطار');
    });

    test('the phone may write the name its own way', () {
      for (final name in ['تاكسيستا', 'تكسيستا', 'تاكسستا', 'تاكسيسته', 'تاكسيستى', 'طاكسيستا', 'تاكسيسطا', 'تاكسيشتا', 'taxista', 'Taxista', 'taksista', 'taxsta']) {
        expect(VoiceWake.isTaxista(VoiceWake.norm(name)), isTrue, reason: name);
        expect(rest('يا $name نبي نمشي للسوق'), 'نبي نمشي للسوق', reason: name);
        expect(rest('$name نبي نمشي للسوق'), 'نبي نمشي للسوق', reason: name);
      }
      for (final other in ['تاكسي', 'تاكسيات', 'تكاسي', 'التاكسي', 'تاكسيين', 'taxi', 'taxis', 'تونس', '']) {
        expect(VoiceWake.isTaxista(VoiceWake.norm(other)), isFalse, reason: other);
      }
      expect(VoiceWake.distance('تاكسيستا', 'تاكسيشتا'), 1);
      expect(VoiceWake.distance('تاكسيستا', 'تاكسيات'), 2);
    });

    test('«نبي تاكسي» is a call too, and stays in the sentence: it is the request itself', () {
      expect(rest('نبي تاكسي'), 'نبي تاكسي');
      expect(rest('نبّي تاكسي'), 'نبي تاكسي');
      expect(rest('نبي تاكسي للجامعة'), 'نبي تاكسي للجامعة');
      expect(rest('والله اليوم نبي تاكسي للمطار'), 'نبي تاكسي للمطار');
      expect(rest('يا تاكسيستا نبي تاكسي'), 'نبي تاكسي');
      expect(rest('يا تاكسيستا نبي تاكسي للجامعة'), 'نبي تاكسي للجامعة');
      expect(rest('نبو تاكسي من هنا للمطار'), 'نبو تاكسي من هنا للمطار');
    });

    test('talk around the phone does not call', () {
      for (final said in [
        '',
        'احكي مع تاكسيستا',
        'مكتب تاكسيستا وين',
        'نزلت تطبيق تاكسيستا أمس',
        'تاكسي',
        'يا سالم وين التاكسي',
        'نبي نمشي للجامعة',
        'نبي تاكسيات',
        'ركبت تاكسي اليوم',
        'نبي قهوة',
      ]) {
        expect(VoiceWake.match(said), isNull, reason: said);
      }
    });

    test('the name with his request right after it calls wherever it is said: talk around him never hides it (owner 2026-12-18)', () {
      expect(rest('والله زحمة تاكسيستا نبي نمشي للسوق'), 'نبي نمشي للسوق');
      expect(rest('شغّل التلفزيون تكسيستا وصلني للجامعة'), 'وصلني للجامعة');
      expect(rest('الجو حار اليوم تاكسي ستا خوذني للمطار'), 'خوذني للمطار');
      expect(rest('hello taxista نبي نمشي للمطار'), 'نبي نمشي للمطار');
      expect(rest('ok texista نبي نمشي'), 'نبي نمشي', reason: 'one letter off in Latin too');
      expect(rest('والله زحمة تاكسيستا احجز لي'), 'احجز لي');
      for (final said in [
        'مشيت مع تاكسيستا نبي نرجع',
        'نزلت تطبيق تاكسيستا نبي نجربه',
        'مكتب تاكسيستا وين',
        'كباتن تاكسيستا نبي نشكرهم',
        'ركبت تاكسي استاذ نمشي',
        'الجو حار تاكسيستا',
      ]) {
        expect(VoiceWake.match(said), isNull, reason: said);
      }
    });

    test('«يا كابتن», «كابتن تاكسيستا» and his own words call too', () async {
      expect(rest('يا كابتن'), '');
      expect(rest('يا كابتن تاكسيستا نبي نمشي للجامعة'), 'نبي نمشي للجامعة');
      expect(rest('ياكابتن وصلني للسوق'), 'وصلني للسوق');
      expect(rest('كابتن تاكسيستا وصلني للسوق'), 'وصلني للسوق');
      expect(VoiceWake.match('كابتن وين انت'), isNull);
      expect(VoiceWake.match('يا صاحبي نبي نمشي للسوق', own: 'يا صاحبي')?.rest, 'نبي نمشي للسوق');
      expect(VoiceWake.match('صاحبي نبي نمشي للسوق', own: 'صاحبي')?.rest, 'نبي نمشي للسوق');
      expect(VoiceWake.match('نبي نمشي مع صاحبي', own: 'صاحبي'), isNull);
      await VoiceWake.setWord('  يا صاحبي!  ');
      expect(VoiceWake.callWord, 'يا صاحبي');
      await VoiceWake.setWord('');
      expect(VoiceWake.callWord, 'يا تاكسيستا');
    });

    test('his own switch: off until he turns it on, and remembered on the phone', () async {
      await VoiceWake.load();
      expect(VoiceWake.on.value, isFalse);
      expect(VoiceWake.asked, isFalse);
      await VoiceWake.set(true);
      expect(VoiceWake.on.value, isTrue);
      VoiceWake.on.value = false;
      VoiceWake.asked = false;
      await VoiceWake.load();
      expect(VoiceWake.on.value, isTrue);
      expect(VoiceWake.asked, isTrue);
      await VoiceWake.set(false);
      VoiceWake.on.value = true;
      await VoiceWake.load();
      expect(VoiceWake.on.value, isFalse);
      expect(VoiceWake.asked, isTrue, reason: 'he decided once: the page stops pointing at the switch');
    });
  });

  group('the home listens for the call', () {
    late FakeEars ears;
    late ValueNotifier<bool> call;
    late List<VoiceHandOver?> opened;
    late Completer<void> page;

    setUp(() {
      ears = FakeEars();
      call = ValueNotifier(false);
      opened = [];
      userDetails['voice_assistant'] = {'available': true};
      VoiceWake.supported = () => true;
    });

    Widget home() => MaterialApp(
          home: Scaffold(
            body: Center(
              child: VoiceHomeEntry(
                here: () => _here,
                near: () => _here,
                ears: ears,
                calls: call,
                inCall: () => call.value,
                open: (context, first) {
                  opened.add(first);
                  return (page = Completer<void>()).future; // made here: inside the test's own clock
                },
              ),
            ),
          ),
        );

    /// he turned the switch on (the home reads it from the phone when it opens)
    void turnOn() {
      SharedPreferences.setMockInitialValues({'voice_wake_on': true, 'voice_wake_asked': true});
      VoiceWake.on.value = true;
    }

    /// the home waits a breath before it listens
    Future<void> breathe(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(VoiceHomeEntry.breath);
      await tester.pump();
    }

    /// nothing of the listening is left behind (its timers too)
    Future<void> leave(WidgetTester tester) async {
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pump(const Duration(seconds: 12));
    }

    final dot = find.byKey(const ValueKey('voice-home-listening'));

    testWidgets('off until he turns it on: the recogniser is prepared, the microphone stays closed', (tester) async {
      await tester.pumpWidget(home());
      await breathe(tester);
      expect(ears.warmed, 1, reason: 'ready for his first press, only when the permission is already there');
      expect(ears.asked, 0, reason: 'the home never asks for the microphone');
      expect(ears.listens, 0);
      expect(dot, findsNothing);

      await tester.tap(find.byKey(const ValueKey('voice-home-button')));
      await tester.pump();
      expect(opened, [null]);
      await leave(tester);
    });

    testWidgets('on: «يا تاكسيستا نبي نمشي للجامعة» opens the assistant, and the rest is his first sentence', (tester) async {
      turnOn();
      await tester.pumpWidget(home());
      await breathe(tester);
      expect(ears.listens, 1);
      expect(ears.modes, [VoiceListen.wake]);
      expect(dot, findsOneWidget);

      ears.partial('والله زحمة');
      await tester.pump();
      expect(opened, isEmpty);

      ears.partial('والله زحمة يا تاكسيستا');
      await tester.pump();
      expect(opened.length, 1, reason: 'the moment it hears the call');
      final over = opened.single!;
      expect(over.words.value, '');
      expect(dot, findsNothing);
      expect(ears.open, isTrue, reason: 'the same sentence goes on: he is still talking');

      ears.partial('والله زحمة يا تاكسيستا نبي نمشي');
      expect(over.words.value, 'نبي نمشي');
      ears.partial('والله زحمة يا تاكسيستا نبي نمشي للجامعة');
      expect(over.words.value, 'نبي نمشي للجامعة');
      expect(over.finished, isFalse);

      // he pauses: the sentence is over, no button
      await tester.pump(PhoneEars.pause);
      await tester.pump();
      expect(ears.stops, 1);
      expect(over.finished, isTrue);
      expect(await over.done, 'نبي نمشي للجامعة');

      // while the assistant is open the home does not listen; it does again when he comes back
      await tester.pump(const Duration(seconds: 5));
      expect(ears.listens, 1);
      page.complete();
      await breathe(tester);
      expect(ears.listens, 2);
      expect(dot, findsOneWidget);
      await leave(tester);
    });

    testWidgets('he only calls: the assistant answers at once; words that come right after go on as his sentence (owner 2026-12-19)', (tester) async {
      expect(VoiceHomeEntry.callWait, lessThan(const Duration(seconds: 1)), reason: 'very fast: under a second after his last word');
      turnOn();
      await tester.pumpWidget(home());
      await breathe(tester);
      ears.partial('يا تاكسيستا');
      await tester.pump();
      final over = opened.single!;
      await tester.pump(VoiceHomeEntry.callWait - const Duration(milliseconds: 100));
      expect(ears.stops, 0, reason: 'he is still in the flow of his call');
      ears.partial('يا تاكسيستا وصلني للسوق');
      expect(over.words.value, 'وصلني للسوق');
      await tester.pump(VoiceHomeEntry.callWait);
      expect(ears.stops, 0, reason: 'a sentence gets the pause of a sentence');
      await tester.pump(PhoneEars.pause);
      await tester.pump();
      expect(ears.stops, 1);
      expect(await over.done, 'وصلني للسوق');
      await leave(tester);

      // he says no more at all: the page is told so the moment he stops
      await tester.pumpWidget(home());
      await breathe(tester);
      ears.partial('يا تاكسيستا');
      await tester.pump();
      await tester.pump(VoiceHomeEntry.callWait - const Duration(milliseconds: 100));
      expect(ears.stops, 1);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      expect(ears.stops, 2, reason: 'then the assistant answers aloud: no silence after his call');
      expect(await opened.last!.done, '');
      await leave(tester);

      // «نبي تاكسي» alone is the call itself: greeted the same way
      await tester.pumpWidget(home());
      await breathe(tester);
      ears.partial('نبي تاكسي');
      await tester.pump();
      expect(opened.last!.words.value, 'نبي تاكسي');
      expect(VoiceHomeEntry.wantWait, lessThan(PhoneEars.unfinished), reason: 'no longer the 2.6 s of a sentence left hanging');
      await tester.pump(VoiceHomeEntry.wantWait);
      await tester.pump();
      expect(await opened.last!.done, '', reason: 'the greeting asks where to: «لوين تبي تمشي؟»');
      await leave(tester);
    });

    testWidgets('the call in the recogniser\'s other guesses wakes it too, and a near miss is kept on the phone only', (tester) async {
      turnOn();
      VoiceWake.missed.value = null;
      await tester.pumpWidget(home());
      await breathe(tester);
      ears.partial('قلت تكسيه سيدي');
      await tester.pump();
      expect(opened, isEmpty);
      await tester.pump(VoiceHomeEntry.gap);
      expect(VoiceWake.missed.value, 'قلت تكسيه سيدي', reason: 'shown in the call-word sheet, never sent anywhere');
      expect((await SharedPreferences.getInstance()).getString('voice_wake_missed'), 'قلت تكسيه سيدي');

      ears.partial('يا تكسيه سيدي');
      ears.others(['يا تاكسيستا', 'يا تكسي سيدي']);
      await tester.pump();
      expect(opened.length, 1, reason: 'Apple\'s second guess had the call');
      await leave(tester);
    });

    testWidgets('«نبي تاكسي للجامعة» calls too', (tester) async {
      turnOn();
      await tester.pumpWidget(home());
      await breathe(tester);
      ears.partial('نبي تاكسي');
      await tester.pump();
      expect(opened.single!.words.value, 'نبي تاكسي');
      ears.hear('نبي تاكسي للجامعة');
      await tester.pump();
      expect(await opened.single!.done, 'نبي تاكسي للجامعة');
      await leave(tester);
    });

    testWidgets('«تاكسيستا» calls only as the first word of what he says: after a pause, a new start', (tester) async {
      turnOn();
      await tester.pumpWidget(home());
      await breathe(tester);
      ears.partial('أمس مشيت مع تاكسيستا');
      await tester.pump();
      expect(opened, isEmpty);
      await tester.pump(VoiceHomeEntry.gap);
      ears.partial('أمس مشيت مع تاكسيستا تاكسيستا وصلني للسوق');
      await tester.pump();
      expect(opened.single!.words.value, 'وصلني للسوق');
      await leave(tester);
    });

    testWidgets('the microphone closes when the home is covered, in a call, and when the app leaves the front', (tester) async {
      turnOn();
      await tester.pumpWidget(home());
      await breathe(tester);
      expect(ears.open, isTrue);

      // another page over the home (a chat, the recorder's sheet, a game, a video)
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('دردشة')))));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(ears.open, isFalse);
      await tester.pump(const Duration(seconds: 5));
      expect(ears.open, isFalse);
      nav.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await breathe(tester);
      expect(ears.open, isTrue);

      // a call (ringing or answered)
      call.value = true;
      await tester.pump();
      expect(ears.open, isFalse);
      await tester.pump(const Duration(seconds: 5));
      expect(ears.open, isFalse);
      call.value = false;
      await breathe(tester);
      expect(ears.open, isTrue);

      // the app leaves the front
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(ears.open, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 5));
      expect(ears.open, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await breathe(tester);
      expect(ears.open, isTrue);

      // he turns the switch off
      VoiceWake.on.value = false;
      await tester.pump();
      expect(ears.open, isFalse);
      VoiceWake.on.value = true;
      await breathe(tester);
      expect(ears.open, isTrue);

      // the home screen is left: never a microphone after it
      await leave(tester);
      expect(ears.open, isFalse);
      final listens = ears.listens;
      await tester.pump(const Duration(seconds: 30));
      expect(ears.listens, listens);
    });

    testWidgets('it listens again at once when the phone ends a session; a recogniser that will not start is tried a little later each time, never given up (owner 2026-12-18)',
        (tester) async {
      turnOn();
      await tester.pumpWidget(home());
      await breathe(tester);
      // a long quiet session ends (the phone allows about a minute): the next one starts at once, no gap
      await tester.pump(const Duration(seconds: 50));
      ears.silence();
      await tester.pump();
      await tester.pump();
      expect(ears.listens, 2);
      expect(ears.open, isTrue, reason: 'no gap for a call to fall in');

      // a short session that heard talk (the phone closed a sentence): again at once too
      ears.partial('والله زحمة اليوم');
      ears.silence();
      await tester.pump();
      await tester.pump();
      expect(ears.listens, 3);
      expect(ears.open, isTrue);

      // sessions that end at once with nothing heard: 300 ms, 600, 1.2 s… never more than 30 s, never given up
      expect([for (var q = 0; q <= 9; q++) VoiceHomeEntry.retryAfter(q).inMilliseconds], [0, 300, 600, 1200, 2400, 4800, 9600, 19200, 30000, 30000]);
      for (final wait in const [300, 600, 1200, 2400]) {
        ears.silence();
        await tester.pump();
        await tester.pump(Duration(milliseconds: wait - 50));
        expect(ears.open, isFalse, reason: 'not before $wait ms');
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump();
        expect(ears.open, isTrue, reason: 'again after $wait ms');
      }
      for (var i = 0; i < 6; i++) {
        ears.silence();
        await tester.pump();
        await tester.pump(VoiceHomeEntry.retryMost);
        await tester.pump();
      }
      expect(ears.open, isTrue, reason: 'still trying');
      expect(dot, findsOneWidget);

      // a session that runs puts the waits back
      await tester.pump(const Duration(seconds: 2));
      ears.silence();
      await tester.pump();
      await tester.pump();
      expect(ears.open, isTrue);
      await leave(tester);
    });

    test('a phone that cannot recognise on the device is told apart from a passing failure', () {
      expect(PhoneEars.noOnDevice(ListenFailedException('on device recognition is not supported on this device')), isTrue);
      expect(PhoneEars.noOnDevice(ListenFailedException('Failed to listen')), isFalse);
      expect(PhoneEars.noOnDevice(StateError('busy')), isFalse);
    });

    testWidgets('never without the permission, on a phone where it is not offered, or for a rider without the assistant', (tester) async {
      turnOn();
      ears.granted = false; // he took the microphone back in the phone's settings
      await tester.pumpWidget(home());
      await breathe(tester);
      expect(VoiceWake.on.value, isTrue);
      expect(ears.listens, 0);
      expect(ears.asked, 0);
      await leave(tester);

      ears.granted = true;
      VoiceWake.supported = () => false;
      await tester.pumpWidget(home());
      await breathe(tester);
      expect(VoiceWake.on.value, isTrue);
      expect(ears.listens, 0);
      await leave(tester);

      VoiceWake.supported = () => true;
      userDetails['voice_assistant'] = {'available': false};
      await tester.pumpWidget(home());
      await breathe(tester);
      expect(ears.listens, 0);
      await leave(tester);

      // the same rider, the same phone, once all three are there: it listens
      userDetails['voice_assistant'] = {'available': true};
      await tester.pumpWidget(home());
      await breathe(tester);
      expect(ears.listens, 1);
      await leave(tester);
    });
  });

  group('the phone\'s recogniser', () {
    const channel = MethodChannel('plugin.csdcorp.com/speech_to_text');
    final calls = <MethodCall>[];
    var permitted = false;
    var onDeviceWorks = false;
    var refuses = false;

    Future<void> says(WidgetTester tester, String method, Object arguments) => tester.binding.defaultBinaryMessenger
        .handlePlatformMessage(channel.name, const StandardMethodCodec().encodeMethodCall(MethodCall(method, arguments)), (_) {});

    Future<void> words(WidgetTester tester, String text, {bool last = false}) => says(
        tester,
        'textRecognition',
        jsonEncode({
          'alternates': [
            {'recognizedWords': text, 'confidence': 0.9}
          ],
          'resultType': last ? 2 : 0,
        }));

    void plug(WidgetTester tester) {
      calls.clear();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        switch (call.method) {
          case 'has_permission':
            return permitted;
          case 'initialize':
            return true;
          case 'locales':
            return ['en_US:English (United States)', 'ar_EG:Arabic (Egypt)', 'ar_SA:Arabic (Saudi Arabia)'];
          case 'listen':
            if ((call.arguments as Map)['onDevice'] == true && !onDeviceWorks) {
              throw PlatformException(code: 'onDeviceError', message: 'on device recognition is not supported');
            }
            if (refuses) return false; // Apple's, while its last session is still closing: no error, no listening
            scheduleMicrotask(() => says(tester, 'notifyStatus', 'listening'));
            return true;
          default:
            return null;
        }
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    }

    List<String> methods() => [for (final c in calls) c.method];
    Map<dynamic, dynamic> listened() => calls.lastWhere((c) => c.method == 'listen').arguments as Map<dynamic, dynamic>;

    // one recogniser for the whole app: these run in order
    testWidgets('prepared ahead only when he already allowed the microphone: the home never shows the phone\'s question', (tester) async {
      plug(tester);
      permitted = false;
      expect(await PhoneEars.shared.warm(), isFalse);
      expect(methods(), ['has_permission']);

      permitted = true;
      expect(await PhoneEars.shared.warm(), isTrue);
      expect(methods(), ['has_permission', 'has_permission', 'initialize', 'locales']);
      calls.clear();
      expect(await PhoneEars.shared.warm(), isTrue);
      expect(await PhoneEars.shared.ready(), isTrue);
      expect(calls, isEmpty, reason: 'ready: his first press has nothing to wait for');
    });

    testWidgets('his words show as he talks, and the sentence goes about a second after he stops', (tester) async {
      plug(tester);
      final seen = <String>[];
      String? sentence;
      unawaited(PhoneEars.shared.listen(onWords: seen.add).then((s) => sentence = s));
      await tester.pump();
      final asked = listened();
      expect(asked['localeId'], 'ar_SA', reason: 'the Arabic nearest to Libya that the phone has');
      expect(asked['partialResults'], isTrue);
      expect(asked['onDevice'], isFalse);

      await words(tester, 'نبي نمشي');
      await tester.pump(const Duration(milliseconds: 800));
      await words(tester, 'نبي نمشي للجامعة');
      expect(seen, ['نبي نمشي', 'نبي نمشي للجامعة']);
      await tester.pump(const Duration(milliseconds: 1100));
      expect(sentence, isNull, reason: 'he is still inside his pause');
      await tester.pump(const Duration(milliseconds: 150));
      expect(sentence, 'نبي نمشي للجامعة');
      expect(methods(), contains('stop'));
      expect(PhoneEars.pause, const Duration(milliseconds: 1200));
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('the next sentence waits until the one before has really ended, and never takes its last words', (tester) async {
      plug(tester);
      String? first;
      unawaited(PhoneEars.shared.listen(onWords: (_) {}).then((s) => first = s));
      await tester.pump();
      await words(tester, 'جامعة مصراتة');
      await tester.pump(PhoneEars.pause);
      expect(first, 'جامعة مصراتة');
      expect(methods().where((m) => m == 'listen').length, 1);

      // the answer came at once: the microphone is asked for again right away
      final seen = <String>[];
      String? second;
      unawaited(PhoneEars.shared.listen(onWords: seen.add).then((s) => second = s));
      await tester.pump(const Duration(milliseconds: 300));
      await words(tester, 'جامعة مصراتة', last: true); // the first sentence's last words, late
      await tester.pump();
      expect(methods().where((m) => m == 'listen').length, 1, reason: 'not started yet');
      expect(seen, isEmpty);
      expect(second, isNull);
      await tester.pump(PhoneEars.afterStop);
      expect(methods().where((m) => m == 'listen').length, 2);
      await words(tester, 'نعم', last: true);
      await tester.pump();
      expect(second, 'نعم');
      await PhoneEars.shared.cancel();
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('silence ends the sentence empty; the recogniser\'s own last word ends it at once', (tester) async {
      plug(tester);
      String? sentence;
      unawaited(PhoneEars.shared.listen(onWords: (_) {}).then((s) => sentence = s));
      await tester.pump();
      await tester.pump(PhoneEars.firstWord);
      await tester.pump(const Duration(seconds: 1));
      expect(sentence, '');

      String? next;
      unawaited(PhoneEars.shared.listen(onWords: (_) {}).then((s) => next = s));
      await tester.pump(PhoneEars.afterCancel);
      await words(tester, 'جامعة مصراتة', last: true);
      await tester.pump();
      expect(next, 'جامعة مصراتة');
      await PhoneEars.shared.cancel(); // what the next sentence does first
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('waiting for the call: on the phone itself where it can, a long quiet session, no pause rule', (tester) async {
      plug(tester);
      onDeviceWorks = false;
      expect(PhoneEars.shared.onDevice, isTrue);
      final seen = <String>[];
      String? sentence;
      unawaited(PhoneEars.shared.listen(onWords: seen.add, mode: VoiceListen.wake).then((s) => sentence = s));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      // this phone cannot: asked once on the device, then through the phone's own service, and not asked again
      final listens = [for (final c in calls) if (c.method == 'listen') (c.arguments as Map)['onDevice']];
      expect(listens, [true, false]);
      expect(PhoneEars.shared.onDevice, isFalse);
      expect(listened()['pauseFor'], isNull);
      expect(listened()['listenFor'], 55000);

      await words(tester, 'يا تاكسيستا');
      await tester.pump(const Duration(seconds: 5));
      expect(sentence, isNull, reason: 'the home ends this session itself');
      expect(seen, ['يا تاكسيستا']);
      await PhoneEars.shared.stop();
      await tester.pump(const Duration(seconds: 1));
      expect(sentence, 'يا تاكسيستا');

      String? thrown;
      unawaited(PhoneEars.shared.listen(onWords: (_) {}, mode: VoiceListen.wake).then((s) => thrown = s));
      await tester.pump();
      await words(tester, 'كلام');
      await PhoneEars.shared.cancel();
      await tester.pump();
      expect(thrown, '', reason: 'a cancelled session is thrown away');
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('a recogniser that quietly refuses to start ends the session empty at once, so the home asks again (owner 2026-12-18)',
        (tester) async {
      plug(tester);
      refuses = true;
      addTearDown(() => refuses = false);
      String? sentence;
      unawaited(PhoneEars.shared.listen(onWords: (_) {}, mode: VoiceListen.wake).then((s) => sentence = s));
      await tester.pump();
      await tester.pump(PhoneEars.startFor - const Duration(milliseconds: 100));
      expect(sentence, isNull);
      await tester.pump(const Duration(milliseconds: 100));
      expect(sentence, '', reason: 'not a whole minute deaf');
      expect(methods().last, 'cancel');

      // one that starts is left alone
      refuses = false;
      String? next;
      unawaited(PhoneEars.shared.listen(onWords: (_) {}, mode: VoiceListen.wake).then((s) => next = s));
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      expect(next, isNull);
      await PhoneEars.shared.cancel();
      await tester.pump(const Duration(seconds: 3));
    });
  });

  group('the phone\'s permissions and the words', () {
    test('iOS says what the microphone and the recognition are for; Android may reach its recogniser', () {
      final plist = File('ios/Runner/Info.plist').readAsStringSync();
      // both in the rider's own Arabic first, then in English for the store's reviewer
      final speech = RegExp(r'<key>NSSpeechRecognitionUsageDescription</key>\s*<string>([^<]*)</string>').firstMatch(plist)!.group(1)!;
      expect(speech, allOf(startsWith('تاكسيستا يحوّل كلامك لنص'), contains('وين تبي تمشي'), contains('where you want to go'), contains('does not keep the recording')));
      final mic = RegExp(r'<key>NSMicrophoneUsageDescription</key>\s*<string>([^<]*)</string>').firstMatch(plist)!.group(1)!;
      expect(mic, allOf(startsWith('تاكسيستا يستعمل المايك'), contains('مكالماتك'), contains('الرسائل الصوتية'), contains('وين تبي تمشي'), contains('يا تاكسيستا')));
      expect(mic, allOf(contains('voice calls'), contains('voice messages'), contains('where you want to go'), contains('while the app is open')));
      for (final text in [speech, mic]) {
        for (final never in ['شغال', 'أيوه', 'شو ', 'رحلة']) {
          expect(text.contains(never), isFalse, reason: never);
        }
      }
      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest.contains('android.permission.RECORD_AUDIO'), isTrue);
      expect(RegExp(r'<queries>\s*<intent>\s*<action android:name="android.speech.RecognitionService" />\s*</intent>\s*</queries>').hasMatch(manifest), isTrue);
    });

    test('the owner\'s words: Libyan, «مشوار», blue', () {
      final files = Directory('lib/voice_assistant').listSync().whereType<File>().where((f) => f.path.endsWith('.dart')).toList();
      expect(files.length, greaterThanOrEqualTo(8));
      for (final f in files) {
        final code = f.readAsStringSync();
        for (final never in ['شغال', 'شغّال', 'أيوه', 'شو ', 'رحلة', 'رحلت']) {
          expect(code.contains(never), isFalse, reason: '${f.path}: $never');
        }
        expect(RegExp(r'Colors\.(orange|deepOrange|amber)|0xFFF(F|9)[5-9A]').hasMatch(code), isFalse, reason: '${f.path}: Taxista is blue');
      }
    });
  });

  group('blind mode and the pages (owner 2026-12-17)', () {
    test('the hello asks for the pages, and says blind mode when it is on', () async {
      final t = _Talk();
      await t.greeted();
      expect(t.server.sent.first.url.queryParameters['apps'], '1');
      expect(t.server.sent.first.url.queryParameters.containsKey('blind'), isFalse);

      VoiceBlind.on.value = true;
      final b = _Talk();
      await b.greeted();
      expect(b.server.sent.first.url.queryParameters['blind'], '1');
      t.server.answers.add(_readBack);
      t.ears.hear('نبي نمشي لجامعة مصراتة');
      await _settle();
      expect(t.server.body(1)['apps'], isTrue);
    });

    test('«قداش في محفظتي؟»: the balance is said, then his wallet opens', () async {
      final t = _Talk();
      await t.greeted();
      t.server.answers.add({..._reply('app', 'في محفظتك 25 د.ل. فتحتلك المحفظة.'), 'app': 'wallet'});
      t.ears.hear('قداش في محفظتي؟');
      await _settle();
      expect(t.session.say, 'في محفظتك 25 د.ل. فتحتلك المحفظة.');
      expect(t.apps, isEmpty, reason: 'the line first');
      t.mouth.finish();
      await _settle();
      expect(t.apps, ['wallet']);
      expect(t.session.phase, VoicePhase.done);
      expect(t.ears.listens, 1, reason: 'no microphone after the page opened');
    });

    test('every page he may name has its screen', () {
      for (final app in ['wallet', 'history', 'support', 'settings', 'profile', 'notifications']) {
        expect(VoiceApps.pageOf(app), isNotNull, reason: app);
      }
      expect(VoiceApps.pageOf('nothing'), isNull);
    });

    test('a quote that fails once is asked again before the price screen', () async {
      var calls = 0;
      const fixed = VoiceChoice(key: 'fixed', index: 0, name: 'تاكسيستا اقتصادي', price: '12 د.ل');
      final t = _Talk(quote: (_) async => ++calls == 1 ? const [] : const [fixed]);
      await t.greeted();
      t.server.answers.add({..._reply('choose', 'تحب اقتصادي ولا مفاوضة؟', from: _mine, to: _uni), 'more': {'one': '${_clip}one'}});
      t.ears.hear('ايوا');
      await _settle();
      await _settle();
      expect(calls, 2);
      expect(t.done, isEmpty, reason: 'no price screen');
      expect(t.session.say, 'تاكسيستا اقتصادي بـ12 د.ل. نطلبوه؟');
    });

    test('«نبحثولك عن كابتن» once booked', () {
      expect(VoiceSession.booked, 'تمام، نبحثولك عن كابتن توا.');
    });

    test('a sentence that stops on «لـ…» or a place word waits for the place', () {
      expect(PhoneEars.pauseAfter('نبي نمشي لي'), PhoneEars.unfinished);
      expect(PhoneEars.pauseAfter('نبي نمشي'), PhoneEars.unfinished);
      expect(PhoneEars.pauseAfter('في جزيرة اسمها'), PhoneEars.unfinished);
      expect(PhoneEars.pauseAfter('نبي نمشي لجزيرة العلم'), PhoneEars.pause);
      expect(PhoneEars.pauseAfter('ايوا'), PhoneEars.unfinished, reason: 'one short word: he may go on');
      expect(PhoneEars.pauseAfter('نبي نمشي لجزيرة العلم', blind: true), PhoneEars.pause + const Duration(milliseconds: 700));
    });

    test('«نبي تكسى», «نبي طكسي», «نبيتاكسي» call it; «تاكسيستا» is not «تاكسي»', () {
      for (final said in ['نبي تكسى', 'نبي طكسي', 'نبي تاكسى لجزيرة العلم', 'نبيتاكسي لسوق منير', 'ابي تكسي', 'نبي تاكسه']) {
        expect(VoiceWake.match(said, own: ''), isNotNull, reason: said);
      }
      // a word the server would not know goes on as «نبي تاكسي»
      expect(VoiceWake.match('نبي طكسي لجزيرة العلم', own: '')!.rest, 'نبي تاكسي لجزيرة العلم');
      expect(VoiceWake.match('نبيتاكسي لسوق منير', own: '')!.rest, 'نبي تاكسي لسوق منير');
      expect(VoiceWake.isTaxi('تاكسيستا'), isFalse);
      expect(VoiceWake.match('نبي تفاحة', own: ''), isNull);
      expect(VoiceWake.match('نبي نمشي للسوق', own: ''), isNull);
    });

    test('blind mode is kept on the phone', () async {
      await VoiceBlind.set(true);
      VoiceBlind.reset();
      await VoiceBlind.load();
      expect(VoiceBlind.on.value, isTrue);
    });

    testWidgets('blind mode: the assistant opens by itself once when the home comes up', (tester) async {
      userDetails['voice_assistant'] = {'available': true};
      SharedPreferences.setMockInitialValues({'voice_blind_on': true});
      final opened = <VoiceHandOver?>[];
      Widget home() => MaterialApp(
            home: Scaffold(
              body: VoiceHomeEntry(
                here: () => _here,
                near: () => _here,
                ears: FakeEars(),
                calls: ValueNotifier(false),
                inCall: () => false,
                open: (context, first) async => opened.add(first),
              ),
            ),
          );
      await tester.pumpWidget(home());
      await tester.pump();
      await tester.pump(VoiceHomeEntry.blindWait);
      await tester.pump();
      expect(opened, [null]);

      // not again in this run of the app
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pumpWidget(home());
      await tester.pump(VoiceHomeEntry.blindWait * 2);
      expect(opened, hasLength(1));
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pump(const Duration(seconds: 12));
    });
  });

  group('his complaint, his thanks (owner 2026-12-17)', () {
    test('«عندي شكوى»: his long story is heard to its end, then «بعتت شكوتك» and the page closes', () async {
      final t = _Talk();
      await t.greeted();
      t.server.answers.add(_reply('complaint', 'تفضل، شنو هي شكوتك؟ قولها وأنا نبعتها للإدارة.'));
      t.ears.hear('عندي شكوى');
      await _settle();
      t.mouth.finish();
      await _settle();
      expect(t.ears.modes.last, VoiceListen.long, reason: 'a complaint is a long story');

      t.server.answers.add(_reply('complaint_sent', 'تمام، بعتت شكوتك للإدارة، وراح يتواصلوا معاك خلال أربعة وعشرين ساعة.'));
      t.ears.hear('الكابتن كان يسوق بسرعة وما وقفش وين قلتله');
      await _settle();
      expect(t.server.body(2)['text'], 'الكابتن كان يسوق بسرعة وما وقفش وين قلتله');
      expect(t.byes, 0, reason: 'the line first');
      final listens = t.ears.listens;
      t.mouth.finish();
      await _settle();
      expect(t.byes, 1);
      expect(t.session.phase, VoicePhase.idle);
      expect(t.ears.listens, listens, reason: 'no microphone after it was sent');
    });

    test('«شكرا»: «العفو!» and the page closes', () async {
      final t = _Talk();
      await t.greeted();
      t.server.answers.add(_reply('end', 'العفو! في خدمتك ديما.'));
      t.ears.hear('شكرا');
      await _settle();
      t.mouth.finish();
      await _settle();
      expect(t.byes, 1);
    });

    test('«وين الكابتن؟»: the answer, then it listens again', () async {
      final t = _Talk();
      await t.greeted();
      t.server.answers.add(_reply('info', 'الكابتن محمد جاي ليك. السيارة أبيض، رقمها 5-12345.', audio: null));
      t.ears.hear('وين الكابتن؟');
      await _settle();
      expect(t.announced, contains('الكابتن محمد جاي ليك. السيارة أبيض، رقمها 5-12345.'), reason: 'no clip: the screen reader says it');
      await _settle();
      expect(t.ears.modes.last, VoiceListen.sentence);
      expect(t.byes, 0);
    });
  });
}
