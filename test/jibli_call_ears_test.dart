import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taxista/jibli/jibli_api.dart';
import 'package:taxista/jibli/jibli_call_ears.dart';
import 'package:taxista/jibli/jibli_call_page.dart';
import 'package:taxista/jibli/jibli_call_session.dart';
import 'package:taxista/jibli/jibli_call_voice.dart';
import 'package:taxista/jibli/jibli_models.dart';
import 'package:taxista/jibli/jibli_order_page.dart';
import 'package:taxista/voice_assistant/voice_ears.dart';

import 'jibli_fakes.dart' hide FakeEars, FakeMouth;
import 'voice_fakes.dart' show FakeEars;

/// «جيب لي», the assistant's call about a missing item (contract §13.5) on the line of the app that has the
/// phone's recogniser: he answers by voice. The recogniser here is the voice assistant's own fake.

Finder _key(String k) => find.byKey(ValueKey(k));

void _phone(WidgetTester t) {
  t.view.physicalSize = const Size(1170, 2532);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
}

/// the reply is said, the goodbye stays a moment, the page leaves
Future<void> _closes(WidgetTester t) async {
  await t.pump(const Duration(seconds: 4));
  for (var i = 0; i < 4; i++) {
    await t.pump(const Duration(milliseconds: 200));
  }
  expect(find.byType(JibliCallPage), findsNothing);
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  late List<String> Function(String) wordsBefore;
  setUp(() => wordsBefore = MissingCallWords.words);
  tearDown(() {
    MissingCallWords.words = wordsBefore;
    MissingCallEars.make = () => const NoEars();
  });

  group('the phone\'s recogniser as the call\'s ears', () {
    test('never the phone\'s own question over a call: only a microphone already allowed is used', () async {
      final phone = FakeEars();
      final ears = PhoneCallEars(ears: phone);
      expect(await ears.ready(), isTrue);
      expect(phone.warmed, 1);
      expect(phone.asked, 0, reason: 'ready() would show the permission question');
      phone.granted = false;
      expect(await ears.ready(), isFalse);
      expect(phone.asked, 0);
    });

    test('one sentence, in the mode of a sentence said to the assistant', () async {
      final phone = FakeEars();
      final ears = PhoneCallEars(ears: phone);
      final said = ears.hear();
      expect(phone.modes, [VoiceListen.sentence]);
      phone.hear('شيلها');
      expect(await said, 'شيلها');
      final nothing = ears.hear();
      phone.silence();
      expect(await nothing, '');
    });

    testWidgets('an answer ends the sentence once it stays still; words that keep coming are waited for', (t) async {
      final phone = FakeEars();
      final ears = PhoneCallEars(ears: phone);
      String? got;
      ears.hear(enough: (w) => w.contains('تمام') || w.contains('شيلها')).then((w) => got = w);
      phone.partial('ايه');
      await t.pump(const Duration(seconds: 1));
      expect(phone.stops, 0, reason: 'no answer in it yet');
      phone.partial('ايه تمام');
      await t.pump(const Duration(milliseconds: 500));
      phone.partial('ايه تمام لا شيلها');
      await t.pump(const Duration(milliseconds: 500));
      expect(phone.stops, 0, reason: 'he was still talking');
      await t.pump(const Duration(milliseconds: 250));
      expect(phone.stops, 1);
      expect(got, 'ايه تمام لا شيلها');
      await t.pump(const Duration(seconds: 2));
      expect(phone.stops, 1, reason: 'nothing left running after the sentence');
    });

    test('quiet ends this call\'s sentence only, never another screen\'s', () async {
      final phone = FakeEars();
      final ears = PhoneCallEars(ears: phone);
      await ears.quiet();
      expect(phone.cancels, 0, reason: 'the assistant\'s page may be the one listening');
      final said = ears.hear();
      await ears.quiet();
      expect(phone.cancels, 1);
      expect(await said, '');
      await ears.quiet();
      expect(phone.cancels, 1);
    });

    test('installed: the call hears with the phone, and compares words like the voice assistant does', () {
      PhoneCallEars.install();
      expect(MissingCallEars.make(), isA<PhoneCallEars>());
      expect(MissingCallWords.words('بدِّلها، يا أُستاذ!'), ['بدلها', 'يا', 'استاذ']);
      const words = {
        'accept': ['بدّلها', 'تمام'],
        'second': ['الثاني'],
        'remove': ['شيلها'],
        'cancel': ['ألغي', 'إلغاء'],
      };
      expect(MissingCallWords.match('الغاء', words), 'cancel');
      expect(MissingCallWords.match('إلغاء الطلب', words), 'cancel');
      expect(MissingCallWords.match('ما تلغيش', words), isNull, reason: 'whole words only');
      expect(MissingCallWords.match('تمام، بدلها', words), 'accept');
      expect(MissingCallWords.match('الثاني تمام', words), 'second');
      expect(MissingCallWords.match('تمام… لا، شيلها', words), 'remove');
      expect(MissingCallWords.match('مرحبا', words), isNull);
    });

    test('the server\'s real keywords, compared the assistant\'s way: with a substitute and without one', () {
      PhoneCallEars.install();
      JibliCase real(String name) => JibliOrder.of(JibliApi.read(200, File('test/fixtures/jibli_v13/$name.json').readAsStringSync()).data).openCase!;
      final card = real('rider_order_case_card');
      final words = card.call!.keywords;
      expect(MissingCallWords.match('باهي بدّلها', words), 'accept');
      expect(MissingCallWords.match('أوكي', words), 'accept');
      expect(MissingCallWords.match('إيه نعم', words), 'accept');
      expect(MissingCallWords.match('لا، الثانية', words), 'second');
      expect(MissingCallWords.match('نحّيها', words), 'remove');
      expect(MissingCallWords.match('كمل من غيرها', words), 'remove');
      expect(MissingCallWords.match('إلغاء', words), 'cancel');
      expect(MissingCallWords.match('الغي الطلب كامل', words), 'cancel');
      expect(MissingCallWords.match('شن قلت؟', words), isNull);
      expect(JibliCallSession.optionFor(card, MissingCallWords.match('الثاني', words))!.productId, 9);

      // no substitute: nothing to accept, the yes-words mean «كمّل من غيرها»
      final none = real('rider_order_case_talking');
      expect(MissingCallWords.match('تمام', none.call!.keywords), 'remove');
      expect(MissingCallWords.match('أوكي كمّلوا', none.call!.keywords), 'remove');
      expect(JibliCallSession.optionFor(none, MissingCallWords.match('ماشي', none.call!.keywords))!.label, 'كمّل من غيرها');
      expect(MissingCallWords.match('بدّلها', none.call!.keywords), isNull);
    });
  });

  group('the call answered by voice', () {
    late JibliRig rig;
    late FakeEars phone;

    setUp(() {
      rig = JibliRig();
      phone = FakeEars();
      PhoneCallEars.install();
      MissingCallEars.make = () => PhoneCallEars(ears: phone);
    });
    tearDown(() {
      JibliOrderPage.poll = const Duration(seconds: 20);
      rig.dispose();
    });

    Widget app(Widget home) => MaterialApp(navigatorKey: rig.nav, home: home);

    void clock(WidgetTester t) {
      JbClock.now = () => t.binding.clock.now();
      JibliOrderPage.poll = const Duration(hours: 1);
    }

    String clip(String name) => '$tunaClip/$name.mp3';

    Map<String, Object?> talking({bool substitute = true, bool cancel = true}) => storeOrderJson(
        status: 'shopping', storeState: 'accepted', open: caseJson(status: 'talking', secondsLeft: 120, substitute: substitute, cancel: cancel), version: 5);
    Map<String, Object?> settled(String result, String line) =>
        storeOrderJson(status: 'shopping', storeState: 'accepted', version: 6, cases: [caseJson(status: 'done', result: result, line: line, via: 'voice')]);

    Future<void> open(WidgetTester t, Map<String, Object?> order) async {
      _phone(t);
      clock(t);
      rig.api.showA = ok(order);
      await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(find.byType(JibliCallPage), findsOneWidget);
    }

    testWidgets('he is heard only after the clips; «تمام» answers by voice, its reply is said, the call closes', (t) async {
      await open(t, talking());
      expect(phone.asked, 0);
      expect(phone.warmed, 1);
      // the assistant's sentences first: the microphone stays shut under them
      for (var i = 0; i < 4; i++) {
        expect(rig.mouth.playing, isTrue);
        expect(phone.open, isFalse, reason: 'never while a clip plays');
        await t.pump(const Duration(milliseconds: 300));
      }
      await t.pump(const Duration(milliseconds: 600));
      expect(rig.mouth.playing, isFalse);
      expect(phone.open, isTrue);
      expect(phone.modes, [VoiceListen.sentence]);
      expect(t.widget<Text>(_key('jb-call-how')).data, 'نسمع فيك… قولها، أو اضغط:');

      rig.api.missingBy = (a, p, v) => ok(settled('accepted', 'بدّلناها بتونة الوفاء 160 غ.'));
      rig.api.showA = ok(settled('accepted', 'بدّلناها بتونة الوفاء 160 غ.'));
      phone.partial('تمام');
      await t.pump(const Duration(milliseconds: 750)); // his word stayed still: the sentence is over
      await t.pump(const Duration(milliseconds: 50));
      expect(phone.stops, 1);
      expect(rig.api.log, contains('missing 56/5 accept 302 voice'));
      expect(rig.mouth.played.last, clip('r-accept'));
      expect(phone.open, isFalse, reason: 'the reply is not listened to');
      await _closes(t);
      expect(phone.listens, 1);
    });

    testWidgets('not understood: «ما فهمتش عليك» once with the microphone shut, heard again, then the buttons only', (t) async {
      await open(t, talking());
      await t.pump(const Duration(milliseconds: 1800));
      expect(phone.open, isTrue);
      phone.hear('شن الجو اليوم');
      await t.pump(const Duration(milliseconds: 50));
      expect(rig.api.count('missing'), 0);
      expect(rig.mouth.played.last, clip('r-unclear'));
      expect(rig.mouth.playing, isTrue);
      expect(phone.open, isFalse, reason: 'never while a clip plays');
      await t.pump(const Duration(milliseconds: 400));
      expect(phone.open, isTrue);
      expect(phone.listens, 2);
      phone.silence();
      await t.pump(const Duration(seconds: 2));
      expect(phone.listens, 2, reason: 'two tries, no more');
      expect(phone.open, isFalse);
      expect(find.byType(JibliCallPage), findsOneWidget, reason: 'the buttons still answer');
      expect(_key('jb-call-remove'), findsOneWidget);

      rig.api.missingBy = (a, p, v) => ok(settled('removed', 'شلناها من الطلب.'));
      rig.api.showA = ok(settled('removed', 'شلناها من الطلب.'));
      await t.tap(_key('jb-call-remove'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(rig.api.log, contains('missing 56/5 remove - call'));
      await _closes(t);
    });

    testWidgets('a button while he is listened to shuts the microphone and answers by the call', (t) async {
      await open(t, talking());
      await t.pump(const Duration(milliseconds: 1800));
      expect(phone.open, isTrue);
      rig.api.missingBy = (a, p, v) => ok(settled('removed', 'شلناها من الطلب.'));
      rig.api.showA = ok(settled('removed', 'شلناها من الطلب.'));
      await t.tap(_key('jb-call-remove'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(phone.open, isFalse);
      expect(phone.cancels, 1);
      expect(rig.api.log, contains('missing 56/5 remove - call'));
      expect(rig.api.log.where((l) => l.contains('voice')), isEmpty);
      await _closes(t);
      expect(phone.listens, 1);
    });

    testWidgets('a word of an answer the case does not offer is not an answer; with no substitute «تمام» is «كمّل من غيرها»', (t) async {
      await open(t, talking(substitute: false, cancel: false));
      expect(_key('jb-call-cancel'), findsNothing);
      await t.pump(const Duration(milliseconds: 1800));
      expect(phone.open, isTrue);
      phone.partial('ألغي الطلب');
      await t.pump(const Duration(seconds: 1));
      expect(phone.stops, 0, reason: 'not an answer of this case: the sentence is left to end by itself');
      phone.hear('ألغي الطلب');
      await t.pump(const Duration(milliseconds: 50));
      expect(rig.api.count('missing'), 0);
      await t.pump(const Duration(milliseconds: 400)); // «ما فهمتش عليك»
      expect(phone.open, isTrue);
      rig.api.missingBy = (a, p, v) => ok(settled('removed', 'شلناها من الطلب.'));
      rig.api.showA = ok(settled('removed', 'شلناها من الطلب.'));
      phone.hear('تمام');
      await t.pump(const Duration(milliseconds: 50));
      expect(rig.api.log, contains('missing 56/5 remove - voice'));
      await _closes(t);
    });

    testWidgets('a rider who never allowed the microphone gets the buttons, and is asked nothing', (t) async {
      phone.granted = false;
      await open(t, talking());
      await t.pump(const Duration(seconds: 3));
      expect(phone.asked, 0);
      expect(phone.listens, 0);
      expect(t.widget<Text>(_key('jb-call-how')).data, 'اختار بضغطة:');
      rig.api.missingBy = (a, p, v) => ok(settled('removed', 'شلناها من الطلب.'));
      rig.api.showA = ok(settled('removed', 'شلناها من الطلب.'));
      await t.tap(_key('jb-call-remove'));
      await t.pump();
      await _closes(t);
    });
  });
}
