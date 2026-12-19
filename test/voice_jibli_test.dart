import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:taxista/jibli/jibli_ui.dart';
import 'package:taxista/voice_assistant/voice_assistant_api.dart';
import 'package:taxista/voice_assistant/voice_assistant_page.dart';
import 'package:taxista/voice_assistant/voice_jibli.dart';
import 'package:taxista/voice_assistant/voice_route_map.dart';
import 'package:taxista/voice_assistant/voice_session.dart';

import 'voice_fakes.dart';

/// «جيب لي» by voice in the rider app (owner 2026-12-19): the server leads the talk and says what the screen shows;
/// the app draws it, sends a tap on a card as a «pick», and opens the order page once it is placed.

const _here = LatLng(32.3705, 15.0905);

final _market = {'id': 7, 'name': 'ماركت النصر', 'kind_id': 1, 'kind': 'مواد غذائية', 'km': 0.1, 'hours': {'open_now': true, 'today': '', 'set': false}};
final _pharmacy = {'id': 9, 'name': 'صيدلية النعاس', 'kind_id': 2, 'kind': 'صيدلية', 'km': 0.3, 'hours': {'open_now': true, 'today': '', 'set': false}};
final _milk = {'id': 31, 'name': 'حليب النسيم 1 لتر', 'category': 'ألبان', 'price': '4.50'};
final _rice = {'id': 32, 'name': 'رز 5 كيلو', 'category': 'بقوليات', 'price': '25.00'};

Map<String, dynamic> _jibli(String step, {List<Map<String, dynamic>> kinds = const [], List<Map<String, dynamic>> stores = const [], Map<String, dynamic>? store,
        List<Map<String, dynamic>> items = const [], List<Map<String, dynamic>> basket = const [], num goods = 0, Map<String, dynamic>? drop, String? pay, int? order}) =>
    {
      'step': step,
      'kinds': kinds,
      'stores': stores,
      'store': store,
      'items': items,
      'basket': basket,
      'goods': goods,
      'cap': store == null ? null : 100,
      'mode': 'store',
      'point': null,
      'drop': drop,
      'pay': pay,
      'quote': pay == null ? null : {'goods': goods, 'fare': 8, 'to_pay': null},
      'order_id': order,
      'currency': 'LYD',
    };

Map<String, dynamic> _reply(String stage, String say, {Map<String, dynamic>? jibli}) => {
      'session': 's-1',
      'stage': stage,
      'say': say,
      'audio': null,
      'order': {'service': 'taxi', 'from': null, 'to': null, 'stops': []},
      'find': null,
      'left': 30,
      if (jibli != null) 'jibli': jibli,
    };

final _hello = _reply('ask_to', 'أهلين! معاك تاكسيستا. لوين تبي تمشي؟');
final _kinds = _reply('jibli_kind', 'من وين تبي تجيبها؟ مواد غذائية ولا صيدليات ولا قطع غيار وزيوت ولا مكان ثاني؟',
    jibli: _jibli('kind', kinds: [
      {'key': 'food', 'id': 1, 'name': 'مواد غذائية', 'stores': 1},
      {'key': 'pharmacy', 'id': 2, 'name': 'صيدلية', 'stores': 1},
    ]));
final _stores = _reply('jibli_store', 'من أنهي محل؟ قول اسمه، ولا الأول ولا الثاني.', jibli: _jibli('store', stores: [_market, _pharmacy]));
final _items = _reply('jibli_items', 'شن تبي من ماركت النصر؟ قول الحاجة والعدد، ولا اختارها من القائمة.', jibli: _jibli('items', store: _market, items: [_milk, _rice]));
final _more = _reply('jibli_more', 'زدتلك زوز حليب النسيم 1 لتر. السلة تقريبًا 9 د.ل. تزيد حاجة؟',
    jibli: _jibli('more', store: _market, items: [_milk, _rice], basket: [
      {'id': 31, 'name': 'حليب النسيم 1 لتر', 'qty': 2, 'price': 4.5, 'total': 9, 'free': false},
    ], goods: 9));
final _confirm = _reply('jibli_confirm', 'من ماركت النصر: زوز حليب النسيم 1 لتر. البضاعة تقريبًا 9 د.ل، والتوصيل 8 د.ل. نجيبوها لمكانك، والدفع كاش. نأكدوا الطلب؟',
    jibli: _jibli('confirm', store: _market, basket: [
      {'id': 31, 'name': 'حليب النسيم 1 لتر', 'qty': 2, 'price': 4.5, 'total': 9, 'free': false},
    ], goods: 9, drop: {'name': 'مكانك', 'address': 'شارع طرابلس', 'lat': 32.37, 'lng': 15.09, 'kind': 'here'}, pay: 'cash'));
final _placed = _reply('jibli_placed', 'تمام! راهم يجيبولك طلبك لمكانك.', jibli: _jibli('placed', store: _market, goods: 9, order: 55));

Future<void> _settle() async {
  for (var i = 0; i < 12; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    VoiceRouteMap.tiles = false;
    JbPhoto.provider = (_) => null;
  });

  test('the screen of a basket is read from the server, every part of it', () {
    final v = VoiceJibliView.parse(_confirm['jibli'])!;
    expect(v.step, 'confirm');
    expect(v.store!.name, 'ماركت النصر');
    expect([v.basket.single.qty, v.basket.single.name, v.basket.single.free], [2, 'حليب النسيم 1 لتر', false]);
    expect([v.goods, v.fare, v.pay, v.drop, v.dropKind], [9, 8, 'cash', 'مكانك', 'here']);
    expect(VoiceJibliView.parse(_kinds['jibli'])!.kinds.map((k) => k.key), ['food', 'pharmacy']);
    expect(VoiceJibliView.parse(null), isNull);
    expect(VoiceReply.parse(_hello)!.jibli, isNull, reason: 'a ride talk has no basket');
  });

  group('the talk', () {
    late FakeServer server;
    late FakeEars ears;
    late FakeMouth mouth;
    late List<int> opened;
    late VoiceSession session;

    setUp(() {
      server = FakeServer();
      ears = FakeEars();
      mouth = FakeMouth();
      opened = [];
      session = VoiceSession(
        api: server.api,
        ears: ears,
        mouth: mouth,
        here: () => _here,
        find: (_) async => null,
        onDone: (_) {},
        onJibli: opened.add,
      );
    });

    tearDown(() => session.dispose());

    test('words and taps fill the basket, the yes places it and its page opens', () async {
      server.answers.addAll([_hello, _kinds]);
      unawaited(session.start(fast: false));
      await _settle();
      mouth.finish();
      await _settle();

      ears.hear('جيبولي حاجة');
      await _settle();
      expect(server.body(1)['text'], 'جيبولي حاجة');
      expect(server.body(1)['jibli'], true, reason: 'the app says it shows «جيب لي» by voice');
      expect(session.stage, 'jibli_kind');
      expect(session.jibli!.kinds, hasLength(2));

      // a tap is the same as saying it, and it is no sentence
      server.answers.add(_stores);
      unawaited(session.pick('kind', 1));
      await _settle();
      expect(server.body(2)['pick'], {'type': 'kind', 'id': 1});
      expect(server.body(2).containsKey('text'), isFalse);
      expect(session.jibli!.stores.map((s) => s.name), ['ماركت النصر', 'صيدلية النعاس']);

      server.answers.add(_items);
      unawaited(session.pick('store', 7));
      await _settle();
      expect(session.jibli!.items.map((i) => i.id), [31, 32]);

      server.answers.add(_more);
      unawaited(session.type('زوز حليب'));
      await _settle();
      expect(session.jibli!.goods, 9);

      server.answers.add(_confirm);
      unawaited(session.type('خلاص'));
      await _settle();
      expect(session.jibliYes, isTrue);
      expect(session.waitsForYes, isFalse, reason: 'the ride\'s yes is another endpoint');

      server.answers.add(_placed);
      unawaited(session.type('نأكدوا'));
      await _settle();
      expect(opened, [55]);
      expect(session.phase, VoicePhase.done);
      expect(server.sent.map((r) => r.url.path.split('/').last), everyElement(anyOf('hello', 'turn')), reason: 'the server places the order itself: no confirm call');
    });

    test('a tap with no basket open sends nothing', () async {
      server.answers.add(_hello);
      unawaited(session.start(fast: false));
      await _settle();
      mouth.finish();
      await _settle();
      final before = server.sent.length;
      unawaited(session.pick('store', 7));
      expect(server.sent.length, before);
    });
  });

  group('the page', () {
    late FakeServer server;
    late FakeEars ears;
    late FakeMouth mouth;
    late List<int> opened;
    late void Function(BuildContext, int) keep;

    setUp(() {
      server = FakeServer();
      ears = FakeEars();
      mouth = FakeMouth();
      opened = [];
      keep = VoiceAssistantPage.openJibli;
      VoiceAssistantPage.openJibli = (_, id) => opened.add(id);
    });

    tearDown(() => VoiceAssistantPage.openJibli = keep);

    Future<void> open(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
        home: VoiceAssistantPage(here: _here, near: _here, fast: false, api: server.api, ears: ears, mouth: mouth, find: (_) async => null, quiet: (_) => Duration.zero),
      ));
    }

    Future<void> step(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();
    }

    testWidgets('the cards are tapped or said, the buttons answer, and the placed order opens its page', (tester) async {
      server.answers.addAll([_hello, _stores]);
      await open(tester);
      await step(tester);
      mouth.finish();
      await step(tester);

      ears.hear('جيبولي حاجة من المواد الغذائية');
      await step(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(VoiceJibliPanel), findsOneWidget);
      expect(find.text('ماركت النصر'), findsOneWidget);
      expect(find.text('صيدلية النعاس'), findsOneWidget);
      expect(find.bySemanticsLabel('1. ماركت النصر'), findsOneWidget);

      server.answers.add(_items);
      await tester.tap(find.byKey(const ValueKey('voice-jibli-store-7')));
      await step(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(server.body(2)['pick'], {'type': 'store', 'id': 7});
      expect(find.byKey(const ValueKey('voice-jibli-item-31')), findsOneWidget);

      server.answers.add(_more);
      await tester.tap(find.byKey(const ValueKey('voice-jibli-item-31')));
      await step(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(server.body(3)['pick'], {'type': 'item', 'id': 31});
      expect(find.byKey(const ValueKey('voice-jibli-goods')), findsOneWidget);
      expect(find.text('خلاص، كمّل'), findsOneWidget);

      server.answers.add(_confirm);
      await tester.tap(find.byKey(const ValueKey('voice-jibli-yes-jibli_more')));
      await step(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(server.body(4)['text'], 'خلاص');
      expect(find.text('نأكدوا ✅'), findsOneWidget);
      expect(find.text('كاش للكابتن'), findsOneWidget, reason: 'how he pays is on the basket card');

      server.answers.add(_placed);
      await tester.tap(find.byKey(const ValueKey('voice-jibli-yes-jibli_confirm')));
      await step(tester);
      expect(server.body(5)['text'], 'نأكدوا');
      expect(opened, [55]);
      expect(find.text('نفتحولك الطلب…'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
