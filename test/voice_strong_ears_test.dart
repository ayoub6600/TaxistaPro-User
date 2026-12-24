import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taxista/voice_assistant/voice_ears.dart';
import 'package:taxista/voice_assistant/voice_strong_ears.dart';

import 'voice_fakes.dart';

class _Tape implements VoiceTape {
  void Function(double db)? level;
  int starts = 0, stops = 0, drops = 0;
  bool broken = false, may = true;

  @override
  Future<bool> allowed() async => may;

  @override
  Future<void> start(void Function(double db) onLevel) async {
    if (broken) throw StateError('no microphone');
    starts++;
    level = onLevel;
  }

  @override
  Future<Uint8List?> stop() async {
    stops++;
    return Uint8List.fromList([1, 2, 3]);
  }

  @override
  Future<void> drop() async => drops++;

  void say(double db, int ms) {
    for (var i = 0; i < ms; i += 100) {
      level!(db);
    }
  }
}

/// how long the listening ran, in ms, for these [loudness, ms] stretches; and whether he spoke
(int, bool) run(List<(double, int)> sound, {VoiceListen mode = VoiceListen.sentence}) {
  final p = VoicePause(mode: mode);
  var at = 0;
  for (final (db, ms) in sound) {
    for (var i = 0; i < ms; i += 100) {
      at += 100;
      if (p.hear(db)) return (at, p.spoke);
    }
  }
  return (-1, p.spoke);
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    StrongEars.now = DateTime.now;
    await StrongEars.set(true);
  });
  tearDown(() => StrongEars.set(false));

  test('a sentence ends at a real pause, in a quiet room and in a noisy car', () {
    expect(run([(-60, 500), (-22, 2000), (-60, 3000)]), (3800, true));
    expect(run([(-38, 500), (-20, 2000), (-38, 3000)]), (3800, true), reason: 'the hum of a car is not speech');
    // he starts at once, before the quiet of the place is known
    expect(run([(-20, 1500), (-55, 3000)]), (2800, true));
    // a breath in the middle does not cut him
    expect(run([(-60, 300), (-22, 1000), (-58, 800), (-22, 1000), (-58, 3000)]), (4400, true));
  });

  test('silence, a hum and a knock are nobody', () {
    expect(run([(-60, 9000)]), (6000, false));
    expect(run([(-35, 9000)]), (6000, false));
    expect(run([(-60, 1000), (-10, 100), (-60, 9000)]), (6000, false));
  });

  test('a complaint waits longer, and nothing records for ever', () {
    expect(run([(-60, 300), (-22, 3000), (-60, 9000)], mode: VoiceListen.long), (5800, true));
    expect(run([(-60, 300), (-22, 99000)]).$1, 15000);
  });

  test('the server writes his words; silence is never sent', () async {
    final phone = FakeEars(), tape = _Tape();
    final sent = <int>[];
    final ears = StrongEars(phone: phone, tape: tape, send: (s) async {
      sent.add(s.length);
      return 'نبي نمشي للمقاصبة';
    });
    expect(await ears.ready(), isTrue);
    expect(phone.asked, 0);
    final shown = <String>[];
    var words = ears.listen(onWords: shown.add);
    await pumpEventQueue();
    tape
      ..say(-60, 300)
      ..say(-20, 1500)
      ..say(-60, 1500);
    expect(await words, 'نبي نمشي للمقاصبة');
    expect(shown, [StrongEars.writing, 'نبي نمشي للمقاصبة']);
    expect(phone.listens, 0);

    words = ears.listen(onWords: shown.add);
    await pumpEventQueue();
    tape.say(-60, 7000);
    expect(await words, '');
    expect(sent, [3]);
    expect(tape.drops, 1);
  });

  test('stop sends what he said so far; cancel throws it away', () async {
    final tape = _Tape();
    var sent = 0;
    final ears = StrongEars(phone: FakeEars(), tape: tape, send: (_) async {
      sent++;
      return 'عباد';
    });
    var words = ears.listen(onWords: (_) {});
    await pumpEventQueue();
    tape
      ..say(-60, 300)
      ..say(-20, 800);
    await ears.stop();
    expect(await words, 'عباد');
    words = ears.listen(onWords: (_) {});
    await pumpEventQueue();
    tape
      ..say(-60, 300)
      ..say(-20, 800);
    await ears.cancel();
    expect(await words, '');
    expect(sent, 1);
  });

  test('a cancel while the server writes: its late words are nobody\'s', () async {
    final tape = _Tape(), answer = Completer<String?>();
    final ears = StrongEars(phone: FakeEars(), tape: tape, send: (_) => answer.future);
    final words = ears.listen(onWords: (_) {});
    await pumpEventQueue();
    tape
      ..say(-20, 800)
      ..say(-70, 2000);
    await pumpEventQueue();
    await ears.cancel();
    answer.complete('كرزاز');
    expect(await words, '');
  });

  test('the server cannot listen: the phone hears the next one, then the strong ear is tried again', () async {
    final phone = FakeEars(), tape = _Tape();
    var clock = DateTime(2026, 12, 24, 12);
    StrongEars.now = () => clock;
    final ears = StrongEars(phone: phone, tape: tape, send: (_) async => null);
    var words = ears.listen(onWords: (_) {});
    await pumpEventQueue();
    tape
      ..say(-20, 800)
      ..say(-70, 2000);
    expect(await words, '');
    words = ears.listen(onWords: (_) {});
    await pumpEventQueue();
    phone.hear('يدر');
    expect(await words, 'يدر');
    clock = clock.add(const Duration(minutes: 4));
    unawaited(ears.listen(onWords: (_) {}));
    await pumpEventQueue();
    expect(tape.starts, 2);
    await ears.cancel();
  });

  test('a microphone that will not record, a closed server and the wake word: the phone\'s ear', () async {
    final phone = FakeEars(), tape = _Tape()..broken = true;
    final ears = StrongEars(phone: phone, tape: tape, send: (_) async => 'x');
    var words = ears.listen(onWords: (_) {});
    await pumpEventQueue();
    phone.hear('الرملة');
    expect(await words, 'الرملة');

    await StrongEars.set(false);
    final other = StrongEars(phone: phone, tape: _Tape(), send: (_) async => 'x');
    words = other.listen(onWords: (_) {});
    await pumpEventQueue();
    phone.hear('عباد');
    expect(await words, 'عباد');

    await StrongEars.set(true);
    unawaited(other.listen(onWords: (_) {}, mode: VoiceListen.wake));
    await pumpEventQueue();
    expect(phone.modes.last, VoiceListen.wake);
  });
}
