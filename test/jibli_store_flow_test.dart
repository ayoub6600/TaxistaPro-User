import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taxista/functions/intercity_api.dart' show IcPlace;
import 'package:taxista/jibli/jibli_api.dart';
import 'package:taxista/jibli/jibli_call_page.dart';
import 'package:taxista/jibli/jibli_call_session.dart';
import 'package:taxista/jibli/jibli_call_voice.dart';
import 'package:taxista/jibli/jibli_call_watch.dart';
import 'package:taxista/jibli/jibli_cart.dart';
import 'package:taxista/jibli/jibli_checkout_page.dart';
import 'package:taxista/jibli/jibli_home_view.dart';
import 'package:taxista/jibli/jibli_missing_card.dart';
import 'package:taxista/jibli/jibli_models.dart';
import 'package:taxista/jibli/jibli_order_page.dart';
import 'package:taxista/jibli/jibli_store_page.dart';

import 'jibli_fakes.dart';

/// «المحل والكابتن مع بعض» on the rider's app (docs/jibli_api.md §13; design/jibli/store_flow/sim): the choice on
/// the checkout, who collects, the store's tile, a missing item's card, the assistant's call, and how it ends.
/// Every test of «keys missing» proves the screens of a server without the store flow stay as they were.

const _here = IcPlace(32.35, 15.1, 'شارع طرابلس');

Finder _key(String k) => find.byKey(ValueKey(k));

String _text(WidgetTester t, String key) => t.widget<Text>(_key(key)).data ?? '';

void _phone(WidgetTester t) {
  t.view.physicalSize = const Size(1170, 2532);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
}

Future<void> _settle(WidgetTester t, [int frames = 4]) async {
  for (var i = 0; i < frames; i++) {
    await t.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pump();
  await t.tap(f);
  await _settle(t);
}

/// a tap and only the answer's microtasks: what the screen shows the moment the server answered
Future<void> _touch(WidgetTester t, Finder f) async {
  await t.tap(f);
  await t.pump();
  await t.pump(const Duration(milliseconds: 20));
}

String _clip(String name) => '$tunaClip/$name.mp3';

/// the case once settled, as the order's `cases` keep it
Map<String, Object?> _done(String result, String line, {String by = 'rider', String? via}) => caseJson(status: 'done', result: result, line: line, resolvedBy: by, via: via);

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('the contract §13', () {
    test('a server without the store flow: nothing of §13 is read, nothing is on', () {
      final h = JibliHome.of(homeJson());
      expect(h.rules.storeFlow, isFalse);
      expect(h.missingPrefs, isEmpty);
      expect(JibliMissingPref.first(h.missingPrefs), isNull);
      expect(h.stores.map((s) => s.fulfilMode), ['', '']);
      final q = JibliQuote.of(quoteJson());
      expect(q.feeSplit, isFalse);
      expect(q.shopLine, '');
      final o = JibliOrder.of(orderJson(status: 'shopping'));
      expect(o.storeFlow, isFalse);
      expect(o.storePrepares, isFalse);
      expect(o.missing, isNull);
      expect(o.openCase, isNull);
      expect(o.money.feeSplit, isFalse);
    });

    test('the store flow reads whole: who collects, the fee in two, the store\'s clock, the case with its answers and its call', () {
      final h = JibliHome.of(storeHomeJson());
      expect(h.rules.storeFlow, isTrue);
      expect(h.rules.captainShopExtra, 2);
      expect(h.stores.map((s) => s.fulfilMode), ['store', 'captain']);
      expect(h.missingPrefs.map((p) => p.key), ['ask', 'swap', 'drop']);
      expect(JibliMissingPref.first(h.missingPrefs), 'ask');

      final q = JibliQuote.of(storeQuoteJson());
      expect(q.feeSplit, isTrue);
      expect([q.feeBase, q.shopExtra, q.serviceFee], [3, 2, 5]);
      expect(q.shopLine, contains('+2.00'));
      expect(JibliQuote.of(storeQuoteJson(mode: 'store')).feeSplit, isFalse, reason: 'no extra: one line as always');
      expect(q.withWallet(shortBy: 4).shopLine, q.shopLine, reason: 'a refusal keeps the rest of the quote');

      final o = JibliOrder.of(storeOrderJson(open: caseJson()));
      expect(o.storeFlow, isTrue);
      expect(o.storePrepares, isTrue);
      expect(o.storeState, 'ringing');
      expect(o.storeTimes!.secondsLeft, 95);
      expect(o.shopLine, 'نستنوا ماركت النصر يأكّد طلبك…');
      expect(o.missing!.pref, 'ask');
      final c = o.openCase!;
      expect([c.id, c.itemId, c.status, c.waiting, c.onCall], [5, 33, 'card', true, false]);
      expect(c.item.words, contains('تونة 160 غرام'));
      expect(c.proposed!.productId, 302);
      expect(c.alternatives.map((a) => a.productId), [303]);
      expect(c.options.map((x) => x.action), ['accept', 'accept', 'remove', 'cancel'], reason: 'the server\'s order');
      expect(c.option('cancel')!.note, 'ترجعلك فلوسك كاملة');
      expect(c.left, inInclusiveRange(59, 60));
      final call = c.call!;
      expect(call.lines.length, 5);
      expect(call.sentence(call.lines[2]), 'تونة 160 غرام مش موجودة في ماركت النصر.', reason: 'the subtitle is the whole sentence of the clip\'s group');
      expect(call.reply('remove').text, contains('شلناها'));
      expect(call.keywords['second'], contains('الثاني'));

      // after a timeout the captain collects; a settled case is no longer waiting
      final late = JibliOrder.of(storeOrderJson(fulfil: 'captain', storeState: 'timeout', open: null, cases: [_done('removed', 'شلناها من الطلب.')]));
      expect(late.storePrepares, isFalse);
      expect(late.openCase, isNull);
      expect(late.missing!.finished.single.removed, isTrue);
      expect(late.missing!.ofItem(33)!.done, isTrue);
    });

    test('what he says on the call: the case\'s own words, whole words only, the last thing said wins', () {
      final k = JibliCase.of(caseJson()).call!.keywords;
      String? m(String said) => MissingCallWords.match(said, k);
      expect(m('بدّلها'), 'accept');
      expect(m('بدلها يا خوي'), 'accept');
      expect(m('تمام'), 'accept');
      expect(m('الثاني'), 'second');
      expect(m('بدّلها بالثاني'), isNot('remove'));
      expect(m('تمام، البديل الثاني'), 'second');
      expect(m('شيلها'), 'remove');
      expect(m('تمام… لا، شيلها'), 'remove');
      expect(m('أَلْغِي الطلب'), 'cancel', reason: 'marks and hamzas do not matter');
      expect(m('إلغاء'), 'cancel');
      expect(m('ما تلغيش'), isNull, reason: '«تلغيش» is not «الغي»');
      expect(m('شن الجو اليوم'), isNull);
      expect(m(''), isNull);

      // no substitute: the yes-words are in `remove`, and there is no second
      final none = JibliCase.of(caseJson(substitute: false));
      expect(MissingCallWords.match('تمام', {'accept': [], 'second': [], 'remove': ['تمام', 'باهي', 'كمّل'], 'cancel': ['ألغي']}), 'remove');
      expect(JibliCallSession.optionFor(none, 'second'), isNull);
      expect(JibliCallSession.optionFor(none, 'accept'), isNull);
      expect(JibliCallSession.optionFor(none, 'remove')!.label, 'كمّل من غيرها');
      final c = JibliCase.of(caseJson());
      expect(JibliCallSession.optionFor(c, 'second')!.productId, 303, reason: '`second` = options[1]');
      expect(JibliCallSession.optionFor(c, 'accept')!.productId, 302);
      expect(JibliCallSession.optionFor(c, null), isNull);
    });

    test('a missing item\'s pushes are known; any other «جيب لي» push is not', () {
      expect(JibliCallWatch.handles({'push_type': 'jibli_missing', 'order_id': '56', 'case_id': '5'}), isTrue);
      expect(JibliCallWatch.handles({'push_type': 'jibli_missing_call', 'order_id': '56', 'case_id': '5', 'ring': '1'}), isTrue);
      expect(JibliCallWatch.handles({'push_type': 'jibli_missing_done', 'order_id': '56'}), isFalse);
      expect(JibliCallWatch.handles({'push_type': 'jibli_delivered', 'order_id': '56'}), isFalse);
      expect(JibliCallWatch.handles({'push_type': 'jibli_missing'}), isFalse);
    });
  });

  group('screens', () {
    late JibliRig rig;
    setUp(() => rig = JibliRig());
    tearDown(() => rig.dispose());

    Widget app(Widget home) => MaterialApp(navigatorKey: rig.nav, home: home);

    /// the countdowns follow the test's clock; the slow safety read stays out of their way (the fake server
    /// gives the same `seconds_left` on every read)
    void clock(WidgetTester t) {
      JbClock.now = () => t.binding.clock.now();
      JibliOrderPage.poll = const Duration(hours: 1);
      addTearDown(() => JibliOrderPage.poll = const Duration(seconds: 20));
    }

    JibliCart cartOf(JibliHome h) => JibliCart.of(mode: 'store', store: h.stores.first, rules: h.rules)..add(JibliCatalog.of(catalogJson()).items.first);

    // ------------------------------------------------------------------ 1. the checkout

    testWidgets('1 · checkout: «لو صنف مش موجود؟ · ابعت لي» is one closed row; open it shows the server\'s three; the choice goes with the quote and the order', (t) async {
      _phone(t);
      final h = JibliHome.of(storeHomeJson());
      rig.api.quoteA = ok(storeQuoteJson());
      await t.pumpWidget(app(JibliCheckoutPage(home: h, cart: cartOf(h), here: _here)));
      await _settle(t);

      expect(find.text('لو صنف مش موجود؟'), findsOneWidget);
      expect(_text(t, 'jb-missing-pref-now'), 'ابعت لي', reason: 'the server\'s default');
      for (final k in ['ask', 'swap', 'drop']) {
        expect(_key('jb-missing-pref-$k'), findsNothing, reason: 'closed until he taps it');
      }
      expect(rig.api.lastQuote!['missing_pref'], 'ask');

      // who collects: the fee in two lines and the server's line under the button
      expect(find.text('خدمة الكابتن'), findsOneWidget);
      expect(find.text('زيادة: الكابتن يشري بروحه'), findsOneWidget);
      expect(_text(t, 'jb-shop-extra'), '2.00');
      expect(_text(t, 'jb-hold'), '95 د.ل');
      expect(_text(t, 'jb-shop-line'), 'الكابتن يشري بروحه من الرفوف: +2.00 د.ل على الخدمة');

      await _tap(t, _key('jb-missing-pref-row'));
      expect(find.text('بدّلها بالشبيه'), findsOneWidget);
      expect(find.text('نفس النوع وقريب في السعر، من غير ما نسألك.'), findsOneWidget);
      expect(find.text('يتشال الصنف ويرجعلك ثمنه.'), findsOneWidget);
      final quotes = rig.api.count('quote');
      await _tap(t, _key('jb-missing-pref-drop'));
      expect(_text(t, 'jb-missing-pref-now'), 'شيلها');
      expect(_key('jb-missing-pref-swap'), findsNothing, reason: 'a choice closes the row again');
      expect(rig.api.count('quote'), quotes, reason: 'the price does not depend on it');

      await _tap(t, _key('jb-order'));
      expect(rig.api.lastOrder!['missing_pref'], 'drop');
      expect(find.byType(JibliOrderPage), findsOneWidget);
    });

    testWidgets('1 · keys missing: no row, no `missing_pref` in the quote or the order, the fee in one line, nothing under the button', (t) async {
      _phone(t);
      final h = JibliHome.of(homeJson());
      await t.pumpWidget(app(JibliCheckoutPage(home: h, cart: cartOf(h), here: _here)));
      await _settle(t);
      expect(_key('jb-missing-pref'), findsNothing);
      expect(find.textContaining('مش موجود'), findsNothing);
      expect(_key('jb-shop-line'), findsNothing);
      expect(_key('jb-shop-extra'), findsNothing);
      expect(find.text('خدمة الكابتن'), findsOneWidget);
      expect(rig.api.lastQuote!.containsKey('missing_pref'), isFalse);
      await _tap(t, _key('jb-order'));
      expect(rig.api.lastOrder!.containsKey('missing_pref'), isFalse);
    });

    testWidgets('1 · a store that prepares: no extra line, its own sentence under the button; a cash order shows the split too', (t) async {
      _phone(t);
      final h = JibliHome.of({...storeHomeJson(), 'cash': cashJson()});
      rig.api.quoteBy = (b) => ok(b['pay'] == 'cash' ? storeQuoteJson(cash: cashJson(), payCash: true) : storeQuoteJson(mode: 'store', cash: cashJson()));
      await t.pumpWidget(app(JibliCheckoutPage(home: h, cart: cartOf(h), here: _here)));
      await _settle(t);
      expect(_key('jb-shop-extra'), findsNothing);
      expect(_text(t, 'jb-shop-line'), 'ماركت النصر يجهّز طلبك، والكابتن يستلمه جاهز.');
      await _tap(t, _key('jb-pay-cash'));
      expect(_key('jb-cash-box'), findsOneWidget);
      expect(_text(t, 'jb-shop-extra'), '2.00');
      expect(rig.api.lastQuote!['missing_pref'], 'ask');
    });

    // ------------------------------------------------------------------ 2. who collects, on a store

    testWidgets('2 · a store\'s card and its page say «المحل يجهّز» or «الكابتن يشري»; nothing where the server does not say', (t) async {
      _phone(t);
      final h = JibliHome.of(storeHomeJson());
      await t.pumpWidget(app(JibliHomeView(home: h, here: _here)));
      await _settle(t);
      expect(find.text('المحل يجهّز'), findsOneWidget);
      expect(find.text('الكابتن يشري'), findsOneWidget);

      // the store's page: its own answer, else what its card said
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(app(JibliStorePage(home: h, store: h.stores.first, here: _here)));
      await _settle(t);
      expect(_key('jb-fulfil-store'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      rig.api.storeA = ok({...catalogJson(), 'store': {...catalogJson()['store'] as Map, 'fulfil_mode': 'captain'}});
      await t.pumpWidget(app(JibliStorePage(home: h, store: h.stores.first, here: _here)));
      await _settle(t);
      expect(_key('jb-fulfil-captain'), findsOneWidget);
      expect(_key('jb-fulfil-store'), findsNothing);

      // keys missing
      await t.pumpWidget(const SizedBox());
      rig.api.storeA = ok(catalogJson());
      final old = JibliHome.of(homeJson());
      await t.pumpWidget(app(JibliHomeView(home: old, here: _here)));
      await _settle(t);
      expect(find.text('المحل يجهّز'), findsNothing);
      expect(find.text('الكابتن يشري'), findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(app(JibliStorePage(home: old, store: old.stores.first, here: _here)));
      await _settle(t);
      expect(_key('jb-fulfil-store'), findsNothing);
      expect(_key('jb-fulfil-captain'), findsNothing);
    });

    // ------------------------------------------------------------------ 3. tracking

    testWidgets('3 · tracking: the store\'s tile rings with its countdown, then «ما ردّش» when its time passes; the server\'s line replaces the old one', (t) async {
      _phone(t);
      clock(t);
      rig.api.showA = ok(storeOrderJson());
      await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
      await _settle(t);
      expect(_key('jb-store-box'), findsOneWidget);
      expect(_key('jb-store-tile-ringing'), findsOneWidget);
      expect(find.text('وصله الطلب، ويرنّ عنده'), findsOneWidget);
      expect(find.text('ندوّروا على الأقرب ليك'), findsOneWidget);
      expect(find.text('نستنوا ماركت النصر يأكّد طلبك…'), findsOneWidget, reason: 'the header\'s line, once');
      expect(find.textContaining('المحل ما يشوف شي'), findsNothing, reason: 'not true any more: the store got the order');
      expect(_text(t, 'jb-store-clock'), startsWith('1:3'));
      await t.pump(const Duration(seconds: 30));
      expect(_text(t, 'jb-store-clock'), startsWith('1:0'), reason: 'it ticks by itself');
      expect(rig.api.count('show'), 1, reason: 'a ticking clock reads nothing');

      // the ring runs out on this phone: the order is read again, the server says timeout
      final reads = rig.api.count('show');
      rig.api.showA = ok(storeOrderJson(fulfil: 'captain', storeState: 'timeout', version: 2));
      await t.pump(const Duration(seconds: 70));
      await _settle(t);
      expect(rig.api.count('show'), greaterThan(reads));
      expect(_key('jb-store-tile-timeout'), findsOneWidget);
      expect(find.text('ما ردّش. الكابتن يشري بروحه'), findsOneWidget);
      expect(_key('jb-store-clock'), findsNothing);
      expect(find.textContaining('والسعر ما يتغيرش'), findsOneWidget);
    });

    testWidgets('3 · tracking: accepted, ready, handed over, and a captain order, each with its two tiles and the server\'s line', (t) async {
      _phone(t);
      Future<void> show(Map<String, Object?> o) async {
        await t.pumpWidget(const SizedBox());
        rig.api.showA = ok(o);
        await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
        await _settle(t);
      }

      await show(storeOrderJson(status: 'to_store', storeState: 'accepted'));
      expect(find.text('أكّد ويجهّز في أغراضك'), findsOneWidget);
      expect(find.text('سالم في الطريق للمحل'), findsOneWidget);
      expect(_text(t, 'jb-shop-line'), 'ماركت النصر يجهّز طلبك، والكابتن يستلمه جاهز.');

      await show(storeOrderJson(status: 'shopping', storeState: 'ready'));
      expect(find.text('أغراضك جاهزة عند الكاشير'), findsOneWidget);
      expect(find.text('سالم في المحل'), findsOneWidget);
      expect(_text(t, 'jb-status'), 'الكابتن في المحل يستلم أغراضك', reason: 'the server\'s own label: he does not collect the list himself');
      expect(find.text('أغراضك جاهزة عند ماركت النصر.'), findsOneWidget, reason: 'who collects, once, under the title');

      // the captain collects: the server's label and its line, nothing of ours
      await show(storeOrderJson(status: 'shopping', fulfil: 'captain', storeState: null));
      expect(_text(t, 'jb-status'), 'الكابتن في المحل يجمع القائمة');
      expect(_text(t, 'jb-shop-line'), 'الكابتن يشري بروحه من الرفوف.');

      await show(storeOrderJson(status: 'to_rider', storeState: 'ready', confirmed: {'amount': 62, 'at': 'x'}, code: '4821'));
      expect(find.text('سلّم الأغراض للكابتن'), findsOneWidget);
      expect(find.text('سالم جايك بأغراضك'), findsOneWidget);

      await show(storeOrderJson(status: 'shopping', fulfil: 'captain', storeState: null));
      expect(_key('jb-store-tile-captain'), findsOneWidget);
      expect(find.text('الكابتن يشري أغراضك بروحه'), findsOneWidget);
      expect(find.text('سالم يجمع في أغراضك'), findsOneWidget);
      expect(find.text('الكابتن في المحل يجمع القائمة'), findsOneWidget);
      expect(_text(t, 'jb-shop-line'), 'الكابتن يشري بروحه من الرفوف.');

      await show(storeOrderJson(status: 'to_rider', fulfil: 'captain', storeState: null, code: '4821'));
      expect(find.text('الكابتن شرى أغراضك وطلع'), findsOneWidget);

      // settled missing items: one line each, as the server wrote it
      await show(storeOrderJson(status: 'shopping', storeState: 'accepted', cases: [_done('removed', 'ما رديتش على البطاقة ولا على المكالمة. شلناها من الطلب.', by: 'auto')]));
      expect(_key('jb-case-line-5'), findsOneWidget);
      expect(find.textContaining('ما رديتش على البطاقة ولا على المكالمة'), findsOneWidget);
    });

    testWidgets('3 · keys missing: the order\'s screens are exactly as before (no tiles, the old line, no card, no call)', (t) async {
      _phone(t);
      rig.api.showA = ok(orderJson());
      await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
      await _settle(t);
      expect(_key('jb-store-box'), findsNothing);
      expect(find.textContaining('المحل ما يشوف شي لين يجيه الكابتن'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      rig.api.showA = ok(orderJson(status: 'shopping', version: 4));
      await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
      await _settle(t);
      expect(_key('jb-store-box'), findsNothing);
      expect(_key('jb-shop-line'), findsNothing);
      expect(find.text('الكابتن في المحل يجمع القائمة'), findsOneWidget);
      expect(find.byType(JibliMissingCard), findsNothing);
      expect(find.byType(JibliCallPage), findsNothing);
      expect(rig.ring.log, isEmpty);
    });

    // ------------------------------------------------------------------ 4. the missing item's card

    testWidgets('4 · the card comes up once over the order: title, line, the substitute, the alternative, «شيل الصنف», «ألغي الطلب كامل», the ring; «قبول البديل» answers by the card', (t) async {
      _phone(t);
      clock(t);
      rig.api.showA = ok(storeOrderJson(status: 'to_store', storeState: 'accepted', open: caseJson(), version: 3));
      await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
      await _settle(t);
      expect(find.byType(JibliMissingSheet), findsOneWidget);
      expect(_key('jb-missing-5'), findsOneWidget, reason: 'raised as a sheet, not drawn a second time under it');
      expect(_text(t, 'jb-missing-title'), 'تونة 160 غرام مش موجودة');
      expect(find.text('المحل يقترح بديل. اختار توّا.'), findsOneWidget);
      expect(find.text('البديل المقترح'), findsOneWidget);
      expect(find.text('تونة الوفاء 160 غ ×3'), findsOneWidget);
      expect(find.text('بزيادة 0.50 د.ل للقطعة'), findsOneWidget);
      expect(find.text('16.50 د.ل'), findsOneWidget, reason: 'the line\'s price: 5.50 × 3');
      expect(find.text('أو اختار غيره بضغطة:'), findsOneWidget);
      expect(find.text('تونة ريو 160 غ'), findsOneWidget);
      expect(find.text('قبول البديل'), findsOneWidget);
      expect(find.text('شيل الصنف'), findsOneWidget);
      expect(find.text('ألغي الطلب كامل'), findsOneWidget);
      expect(find.text('ترجعلك فلوسك كاملة'), findsOneWidget);
      expect(_text(t, 'jb-missing-hint'), 'ما رديتش؟ يتصل بيك مساعد تاكسيستا.');
      expect(_key('jb-missing-clock'), findsOneWidget);
      // the server's order, top to bottom
      final ys = [for (final k in ['jb-missing-proposed', 'jb-miss-alt-0', 'jb-miss-accept', 'jb-miss-remove']) t.getTopLeft(_key(k)).dy];
      expect(ys, orderedEquals([...ys]..sort()));
      expect(find.text('يستنى ردّك'), findsNothing, reason: 'the basket is short before the captain shops');

      rig.api.missingA = ok(storeOrderJson(status: 'to_store', storeState: 'accepted', version: 4, cases: [_done('accepted', 'تبدّلت بـ«تونة الوفاء 160 غ» كيف ما اخترت.', via: 'card')]));
      await _tap(t, _key('jb-miss-accept'));
      expect(rig.api.log, contains('missing 56/5 accept 302 card'));
      expect(find.byType(JibliMissingSheet), findsNothing, reason: 'answered: the sheet leaves by itself');
      expect(find.byType(JibliMissingCard), findsNothing);
      expect(find.textContaining('تبدّلت بـ«تونة الوفاء 160 غ» كيف ما اخترت.'), findsOneWidget);
    });

    testWidgets('4 · the card\'s refusals: a short wallet opens the top-up and keeps the case; `cap` and `queued` say the server\'s line; `gone` reads the order again', (t) async {
      _phone(t);
      clock(t);
      rig.api.showA = ok(storeOrderJson(status: 'shopping', storeState: 'accepted', open: caseJson(), version: 3));
      await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
      await _settle(t);

      rig.api.missingBy = (a, p, v) => no('low_balance', 'رصيدك ما يكفيش', {'short_by': 1.5, 'hold': 1.5, 'balance': 0, 'currency': 'LYD'});
      await _tap(t, _key('jb-miss-alt-0'));
      expect(rig.api.log, contains('missing 56/5 accept 303 card'));
      expect(find.text('رصيدك ما يكفيش للبديل'), findsOneWidget);
      expect(_key('jb-reduce'), findsNothing);
      await _tap(t, _key('jb-topup'));
      expect(rig.opened, contains('wallet'));
      expect(_key('jb-missing-5'), findsOneWidget, reason: 'the case stays open: he taps again after topping up');

      rig.api.missingBy = (a, p, v) => no('cap', 'البديل يطلّع البضاعة فوق حد الطلب.');
      await _tap(t, _key('jb-miss-accept'));
      expect(find.text('البديل يطلّع البضاعة فوق حد الطلب.'), findsOneWidget);
      expect(_key('jb-missing-5'), findsOneWidget);

      // settled meanwhile (the clock, another phone): the server says gone, the order is read again
      final reads = rig.api.count('show');
      rig.api.missingBy = (a, p, v) => const JibliAnswer(false, 'الصنف هذا تسكّر.', code: 'gone', status: 409);
      rig.api.showA = ok(storeOrderJson(status: 'shopping', storeState: 'accepted', version: 5, cases: [_done('removed', 'شلناها من الطلب.', by: 'auto')]));
      await _tap(t, _key('jb-miss-remove'));
      expect(rig.api.log, contains('missing 56/5 remove - card'));
      expect(rig.api.count('show'), greaterThan(reads));
      expect(find.byType(JibliMissingCard), findsNothing);
      expect(find.text('تشال'), findsOneWidget, reason: 'the line left the order');
    });

    testWidgets('4 · slid away, the card stays at the top of the order; no substitute: only «كمّل من غيرها» and the cancel; its time over reads the order again', (t) async {
      _phone(t);
      clock(t);
      rig.api.showA = ok(storeOrderJson(status: 'shopping', storeState: 'accepted', open: caseJson(substitute: false, secondsLeft: 40), version: 3));
      await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
      await _settle(t);
      expect(find.byType(JibliMissingSheet), findsOneWidget);
      expect(find.text('ما فيش بديل ليها. نكمّلوا من غيرها ولا تلغي الطلب؟'), findsOneWidget);
      expect(_key('jb-miss-accept'), findsNothing);
      expect(find.text('كمّل من غيرها'), findsOneWidget);
      expect(find.text('يستنى ردّك'), findsOneWidget, reason: 'the line waits for him in the captain\'s list');

      await t.tapAt(const Offset(30, 60)); // outside the sheet
      await _settle(t);
      expect(find.byType(JibliMissingSheet), findsNothing);
      expect(_key('jb-missing-5'), findsOneWidget, reason: 'the same card, in the order');

      // the card's time passes: the server moves on to the assistant's call
      final reads = rig.api.count('show');
      rig.api.showA = ok(storeOrderJson(status: 'shopping', storeState: 'accepted', open: caseJson(substitute: false, status: 'calling', secondsLeft: 30), version: 4));
      await t.pump(const Duration(seconds: 41));
      await _settle(t);
      expect(rig.api.count('show'), greaterThan(reads));
      expect(find.byType(JibliCallPage), findsOneWidget);
      expect(find.byType(JibliMissingSheet), findsNothing, reason: 'never raised again for the same case');
    });

    testWidgets('4 · push `jibli_missing` tapped: its order opens with the card; the order already open is only read again', (t) async {
      _phone(t);
      rig.api.showA = ok(storeOrderJson(status: 'to_store', storeState: 'accepted', open: caseJson(), version: 3));
      await t.pumpWidget(app(const Scaffold(body: Text('HOME'))));
      JibliCallWatch.opened({'push_type': 'jibli_missing', 'order_id': '56', 'case_id': '5'});
      await _settle(t);
      expect(find.byType(JibliOrderPage), findsOneWidget);
      expect(_key('jb-missing-5'), findsOneWidget);

      final reads = rig.api.count('show');
      JibliCallWatch.opened({'push_type': 'jibli_missing', 'order_id': '56', 'case_id': '5'});
      await _settle(t);
      expect(find.byType(JibliOrderPage), findsOneWidget, reason: 'not a second screen');
      expect(rig.api.count('show'), reads + 1);

      // the same push with the app open: the banner stays (false); the order comes up only when no screen of it is open
      expect(JibliCallWatch.pushed({'push_type': 'jibli_missing', 'order_id': '56', 'case_id': '5'}), isFalse);
      await _settle(t);
      expect(find.byType(JibliOrderPage), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      JibliCallWatch.reset();
      await t.pumpWidget(app(const Scaffold(body: Text('HOME'))));
      expect(JibliCallWatch.pushed({'push_type': 'jibli_missing', 'order_id': '56', 'case_id': '5'}), isFalse);
      await _settle(t);
      expect(find.byType(JibliOrderPage), findsOneWidget);
      expect(_key('jb-missing-5'), findsOneWidget);
      rig.nav.currentState!.pop(); // the card's sheet
      rig.nav.currentState!.pop(); // the order
      await _settle(t);
      JibliCallWatch.pushed({'push_type': 'jibli_missing', 'order_id': '56', 'case_id': '5'});
      await _settle(t);
      expect(find.byType(JibliOrderPage), findsNothing, reason: 'once per case: he closed it himself');
    });

    testWidgets('4 · what the case does not offer is not there: no «ألغي الطلب كامل» once the store confirmed; a cash order shows the server\'s own notes', (t) async {
      _phone(t);
      rig.api.showA = ok(storeOrderJson(status: 'shopping', storeState: 'ready', pay: 'cash', open: caseJson(cancel: false, cash: true), version: 3));
      await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
      await _settle(t);
      expect(_key('jb-missing-5'), findsOneWidget);
      expect(_key('jb-miss-cancel'), findsNothing);
      expect(find.text('ألغي الطلب كامل'), findsNothing);
      expect(find.text('ما تدفعش ثمنه'), findsOneWidget, reason: 'the server\'s cash note, not ours');
      expect(find.textContaining('يرجعلك'), findsNothing);
      expect(find.textContaining('من محفظتك'), findsNothing, reason: 'cash: no raise is held');
    });

    // ------------------------------------------------------------------ 5. the assistant's call

    Map<String, Object?> calling({int left = 30, bool audio = true, int version = 4}) =>
        storeOrderJson(status: 'shopping', storeState: 'accepted', open: caseJson(status: 'calling', secondsLeft: left, audio: audio), version: version);
    Map<String, Object?> talking({int left = 120, bool audio = true, bool substitute = true, int version = 5}) =>
        storeOrderJson(status: 'shopping', storeState: 'accepted', open: caseJson(status: 'talking', secondsLeft: left, audio: audio, substitute: substitute), version: version);
    Map<String, Object?> settled(String result, String line, {int version = 6, String by = 'rider'}) =>
        storeOrderJson(status: 'shopping', storeState: 'accepted', version: version, cases: [_done(result, line, by: by)]);

    testWidgets('5 · the call: it rings over the order with «ارفض» and «رد»; answered, the clips play in order with their sentences, the answers always there; a tap answers by the call, the reply is said, it closes', (t) async {
      _phone(t);
      clock(t);
      rig.api.showA = ok(calling());
      await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
      await _settle(t);
      expect(find.byType(JibliCallPage), findsOneWidget);
      expect(_key('jb-call-ringing'), findsOneWidget);
      expect(rig.ring.log, ['start']);
      expect(_text(t, 'jb-call-title'), 'مساعد تاكسيستا');
      expect(find.text('يتصل بيك بخصوص صنف ناقص في طلبك'), findsOneWidget);
      expect(find.text('ارفض'), findsOneWidget);
      expect(find.text('رد'), findsOneWidget);
      expect(_text(t, 'jb-call-hint'), 'ما رديتش؟ نشيلوا الصنف ونرجعولك ثمنه، وطلبك يكمل.');
      expect(find.byType(JibliMissingSheet), findsNothing, reason: 'the call took over: no card over it');

      rig.api.callBy = (e) => ok(talking());
      rig.api.showA = ok(talking());
      await _touch(t, _key('jb-call-answer'));
      expect(rig.api.log, contains('call 56/5 answered'));
      expect(rig.ring.ringing, isFalse);
      expect(_key('jb-call-talking'), findsOneWidget);
      expect(_text(t, 'jb-call-subtitle'), 'السلام عليكم، معاك مساعد تاكسيستا.');
      // the answers are there from the first second
      expect(find.text('بدّلها · تونة الوفاء 160 غ'), findsOneWidget);
      expect(find.text('بدّلها · تونة ريو 160 غ'), findsOneWidget);
      expect(find.text('شيل الصنف'), findsWidgets);
      expect(find.text('ألغي الطلب كامل'), findsWidgets);
      expect(_text(t, 'jb-call-how'), 'اختار بضغطة:', reason: 'this phone does not listen');
      expect(find.text('الصنف الناقص'), findsOneWidget);
      expect(_key('jb-call-clock'), findsOneWidget);

      await t.pump(const Duration(milliseconds: 310));
      expect(_text(t, 'jb-call-subtitle'), 'تونة 160 غرام مش موجودة في ماركت النصر.');
      await t.pump(const Duration(milliseconds: 310));
      expect(_text(t, 'jb-call-subtitle'), 'تونة 160 غرام مش موجودة في ماركت النصر.', reason: 'two clips, one sentence');
      await _settle(t, 6);
      expect(rig.mouth.played, [for (final c in ['hello', 'item', 'missing', 'swap', 'or']) _clip(c)]);
      expect(rig.mouth.fetched, contains(_clip('r-remove')), reason: 'the replies are fetched ahead');
      expect(_text(t, 'jb-call-subtitle'), 'ولا نشيلوها ونرجعولك ثمنها؟ ولا تلغي الطلب كامل؟');

      rig.api.missingBy = (a, p, v) => ok(settled('removed', 'شلناها من الطلب.'));
      rig.api.showA = ok(settled('removed', 'شلناها من الطلب.'));
      await _touch(t, _key('jb-call-remove'));
      expect(rig.api.log, contains('missing 56/5 remove - call'));
      expect(_text(t, 'jb-call-said'), 'أنت: شيل الصنف');
      expect(_text(t, 'jb-call-subtitle'), 'تمام، شلناها من الطلب. في أمان الله.');
      expect(rig.mouth.played.last, _clip('r-remove'));
      expect(_key('jb-call-remove'), findsNothing, reason: 'answered: no buttons left to tap twice');
      await t.pump(const Duration(seconds: 3));
      await _settle(t);
      expect(find.byType(JibliCallPage), findsNothing);
      expect(rig.mouth.disposed, isTrue);
      expect(find.text('شلناها من الطلب.'), findsWidgets, reason: 'the result, on the order under it');
      expect(find.text('تشال'), findsOneWidget);
    });

    testWidgets('5 · «ارفض» removes the line now; a ring nobody answered closes by itself with the server\'s line', (t) async {
      _phone(t);
      clock(t);
      rig.api.showA = ok(calling());
      await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
      await _settle(t);
      rig.api.callBy = (e) => ok(settled('removed', 'شلناها من الطلب.', by: 'auto'));
      rig.api.showA = ok(settled('removed', 'شلناها من الطلب.', by: 'auto'));
      await _tap(t, _key('jb-call-decline'));
      expect(rig.api.log, contains('call 56/5 declined'));
      expect(find.byType(JibliCallPage), findsNothing);
      expect(rig.ring.ringing, isFalse);
      expect(find.text('شلناها من الطلب.'), findsWidgets);

      // another order, nobody answers: the ring's time passes, the server settled it
      await t.pumpWidget(const SizedBox());
      JibliCallWatch.reset();
      rig.api.callBy = null;
      rig.api.showA = ok(calling(left: 20));
      await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
      await _settle(t);
      expect(find.byType(JibliCallPage), findsOneWidget);
      const line = 'ما رديتش على البطاقة ولا على المكالمة. شلناها من الطلب.';
      rig.api.showA = ok(settled('removed', line, by: 'auto', version: 9));
      await t.pump(const Duration(seconds: 21));
      await _settle(t);
      expect(find.byType(JibliCallPage), findsNothing);
      expect(rig.ring.ringing, isFalse);
      expect(find.textContaining('ما رديتش على البطاقة ولا على المكالمة'), findsWidgets);
      expect(rig.api.count('call '), 1, reason: 'no decline is sent for a ring that ran out');
    });

    testWidgets('5 · clips not recorded yet: the sentences are shown about 3 s each, nothing is played; the talk\'s time over closes the call', (t) async {
      _phone(t);
      clock(t);
      rig.api.showA = ok(talking(audio: false, left: 60));
      await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(_key('jb-call-talking'), findsOneWidget, reason: 'already answered (the app came back): no ring');
      expect(rig.ring.log, isEmpty);
      expect(_text(t, 'jb-call-subtitle'), 'السلام عليكم، معاك مساعد تاكسيستا.');
      await t.pump(const Duration(milliseconds: 2500));
      expect(_text(t, 'jb-call-subtitle'), 'السلام عليكم، معاك مساعد تاكسيستا.');
      await t.pump(const Duration(milliseconds: 700));
      expect(_text(t, 'jb-call-subtitle'), 'تونة 160 غرام مش موجودة في ماركت النصر.');
      await t.pump(const Duration(seconds: 3));
      expect(_text(t, 'jb-call-subtitle'), 'تحب نبدلوها بـتونة الوفاء 160 غ، بزيادة نص دينار للقطعة؟');
      await t.pump(const Duration(seconds: 3));
      expect(_text(t, 'jb-call-subtitle'), 'ولا نشيلوها ونرجعولك ثمنها؟ ولا تلغي الطلب كامل؟');
      expect(rig.mouth.played, isEmpty);

      rig.api.showA = ok(settled('removed', 'شلناها من الطلب.', by: 'auto', version: 9));
      await t.pump(const Duration(seconds: 55));
      await _settle(t);
      expect(find.byType(JibliCallPage), findsNothing);
    });

    testWidgets('5 · on any screen: push `jibli_missing_call` in the open app raises the call (no banner); with the order\'s screen gone, a new version on Firebase raises it too', (t) async {
      _phone(t);
      clock(t);
      await t.pumpWidget(app(const Scaffold(body: Text('HOME'))));
      rig.api.showA = ok(calling());
      expect(JibliCallWatch.pushed({'push_type': 'jibli_delivered', 'order_id': '56'}), isFalse);
      expect(JibliCallWatch.pushed({'push_type': 'jibli_missing_call', 'order_id': '56', 'case_id': '5', 'ring': '1'}), isTrue);
      await _settle(t);
      expect(find.byType(JibliCallPage), findsOneWidget);
      expect(find.text('HOME'), findsOneWidget, reason: 'over the screen he was on');
      expect(rig.ring.log, ['start']);
      // the same push again: one call, not two
      JibliCallWatch.pushed({'push_type': 'jibli_missing_call', 'order_id': '56', 'case_id': '5', 'ring': '1'});
      await _settle(t);
      expect(find.byType(JibliCallPage), findsOneWidget);
      rig.api.callBy = (e) => ok(settled('removed', 'شلناها من الطلب.', by: 'auto'));
      rig.api.showA = ok(settled('removed', 'شلناها من الطلب.', by: 'auto'));
      await _tap(t, _key('jb-call-decline'));
      expect(find.byType(JibliCallPage), findsNothing);
      expect(find.text('شلناها من الطلب.'), findsOneWidget, reason: 'the result line on the screen under the call');

      // the order's screen was open and is gone; the order still runs: its node is followed
      await t.pumpWidget(const SizedBox());
      JibliCallWatch.reset();
      rig.api.showA = ok(storeOrderJson(status: 'shopping', storeState: 'accepted', version: 3));
      await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
      await _settle(t);
      await t.pumpWidget(app(const Scaffold(body: Text('WALLET'))));
      await _settle(t);
      expect(find.byType(JibliOrderPage), findsNothing);
      rig.api.showA = ok(storeOrderJson(id: 56, status: 'shopping', storeState: 'accepted', open: caseJson(id: 8, status: 'calling', secondsLeft: 30), version: 7));
      rig.live.add({'v': 7});
      await _settle(t);
      expect(find.byType(JibliCallPage), findsOneWidget);
      expect(find.text('WALLET'), findsOneWidget);
    });

    testWidgets('5 · voice: after the clips he is heard; «شيلها» answers by voice; nobody listens while a clip plays', (t) async {
      _phone(t);
      clock(t);
      rig.ears
        ..can = true
        ..mouth = rig.mouth
        ..say.add('لا لا، شيلها');
      rig.api.showA = ok(talking());
      rig.api.missingBy = (a, p, v) => ok(settled('removed', 'شلناها من الطلب.'));
      await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(_text(t, 'jb-call-how'), 'قولها بصوتك، أو اضغط:');
      expect(rig.ears.listens, 0, reason: 'not while the assistant talks');
      await t.pump(const Duration(milliseconds: 1500));
      expect(rig.ears.listens, 1);
      expect(_key('jb-call-listening'), findsOneWidget);
      rig.api.showA = ok(settled('removed', 'شلناها من الطلب.'));
      await t.pump(const Duration(milliseconds: 450));
      await t.pump(const Duration(milliseconds: 50));
      expect(rig.api.log, contains('missing 56/5 remove - voice'));
      expect(_text(t, 'jb-call-said'), 'أنت: لا لا، شيلها');
      expect(rig.ears.overClip, isFalse);
      await t.pump(const Duration(seconds: 3));
      await _settle(t);
      expect(find.byType(JibliCallPage), findsNothing);
    });

    testWidgets('5 · voice: nothing understood → «ما فهمتش عليك» once and one more listen, then the buttons only; a tap while it listens stops the microphone', (t) async {
      _phone(t);
      clock(t);
      rig.ears
        ..can = true
        ..mouth = rig.mouth
        ..say.addAll(['شن الجو اليوم', 'ما نعرفش والله']);
      rig.api.showA = ok(talking());
      await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 1600)); // the five clips
      await t.pump(const Duration(milliseconds: 450)); // the first listen
      await t.pump(const Duration(milliseconds: 50));
      expect(_text(t, 'jb-call-subtitle'), 'ما فهمتش عليك. قولي: بدّلها، شيلها، ولا ألغي؟');
      expect(rig.mouth.played.last, _clip('r-unclear'));
      expect(rig.ears.listens, 1, reason: 'not while «ما فهمتش عليك» plays');
      await t.pump(const Duration(milliseconds: 350));
      expect(rig.ears.listens, 2);
      await t.pump(const Duration(seconds: 2));
      expect(rig.ears.listens, 2, reason: 'two tries, no more');
      expect(rig.mouth.played.where((c) => c == _clip('r-unclear')).length, 1, reason: 'said once');
      expect(rig.api.count('missing'), 0);
      expect(rig.ears.overClip, isFalse);
      expect(_key('jb-call-accept'), findsOneWidget, reason: 'the buttons never left');

      rig.api.missingBy = (a, p, v) => ok(settled('accepted', 'تبدّلت بـ«تونة الوفاء 160 غ» كيف ما اخترت.'));
      rig.api.showA = ok(settled('accepted', 'تبدّلت بـ«تونة الوفاء 160 غ» كيف ما اخترت.'));
      await _touch(t, _key('jb-call-accept'));
      expect(rig.api.log, contains('missing 56/5 accept 302 call'));
      expect(_text(t, 'jb-call-said'), 'أنت: بدّلها');
      await t.pump(const Duration(seconds: 3));
      await _settle(t);
      expect(find.byType(JibliCallPage), findsNothing);

      // a tap while the phone listens: the microphone stops, the tap is the answer
      await t.pumpWidget(const SizedBox());
      JibliCallWatch.reset();
      rig.api.log.clear();
      rig.ears
        ..takes = const Duration(seconds: 8)
        ..say.add('شيلها');
      rig.api.showA = ok(talking());
      rig.api.missingBy = (a, p, v) => ok(settled('cancelled', 'لغيت الطلب.'));
      await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 1700));
      expect(_key('jb-call-listening'), findsOneWidget);
      await _touch(t, _key('jb-call-cancel'));
      expect(rig.api.log.where((l) => l.startsWith('missing')), ['missing 56/5 cancel - call']);
      await t.pump(const Duration(seconds: 9));
      expect(rig.api.count('missing'), 1, reason: 'what he said after his tap answers nothing');
    });

    testWidgets('5 · the call offers only what the case offers: no cancel button and «ألغي» matches nothing; with no substitute «تمام» means «كمّل من غيرها»', (t) async {
      _phone(t);
      clock(t);
      rig.ears
        ..can = true
        ..mouth = rig.mouth
        ..say.addAll(['ألغي الطلب', 'تمام']);
      rig.api.showA = ok(storeOrderJson(status: 'shopping', storeState: 'ready', open: caseJson(status: 'talking', secondsLeft: 120, substitute: false, cancel: false), version: 5));
      rig.api.missingBy = (a, p, v) => ok(settled('removed', 'شلناها من الطلب.'));
      await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(_key('jb-call-cancel'), findsNothing);
      expect(_key('jb-call-accept'), findsNothing);
      expect(_key('jb-call-remove'), findsOneWidget);
      await t.pump(const Duration(milliseconds: 1500)); // the clips
      await t.pump(const Duration(milliseconds: 450)); // «ألغي الطلب»: not offered, so not understood
      await t.pump(const Duration(milliseconds: 50));
      expect(rig.api.count('missing'), 0);
      expect(rig.mouth.played.last, _clip('r-unclear'));
      rig.api.showA = ok(settled('removed', 'شلناها من الطلب.'));
      await t.pump(const Duration(milliseconds: 350)); // «ما فهمتش عليك»
      await t.pump(const Duration(milliseconds: 450)); // «تمام»
      await t.pump(const Duration(milliseconds: 50));
      expect(rig.api.log, contains('missing 56/5 remove - voice'));
      await t.pump(const Duration(seconds: 3));
      await _settle(t);
      expect(find.byType(JibliCallPage), findsNothing);
    });

    testWidgets('5 · a call without keywords is never listened to: the buttons only', (t) async {
      _phone(t);
      clock(t);
      rig.ears
        ..can = true
        ..mouth = rig.mouth;
      final kase = caseJson(status: 'talking', secondsLeft: 120);
      (kase['call'] as Map)['keywords'] = <String, Object?>{};
      rig.api.showA = ok(storeOrderJson(status: 'shopping', storeState: 'ready', open: kase, version: 5));
      await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      await t.pump(const Duration(seconds: 3));
      expect(rig.ears.listens, 0);
      expect(find.text('اختار بضغطة:'), findsOneWidget);
      expect(_key('jb-call-accept'), findsOneWidget);
      rig.api.callBy = (e) => ok(settled('removed', 'شلناها من الطلب.', by: 'auto'));
      rig.api.showA = ok(settled('removed', 'شلناها من الطلب.', by: 'auto'));
      await _tap(t, _key('jb-call-end'));
      expect(find.byType(JibliCallPage), findsNothing);
    });

    testWidgets('5 · on the call a short wallet opens the top-up and the call stays; the red button while talking removes the line', (t) async {
      _phone(t);
      clock(t);
      rig.api.showA = ok(talking());
      await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
      await _settle(t);
      rig.api.missingBy = (a, p, v) => no('low_balance', 'رصيدك ما يكفيش', {'short_by': 1.5, 'hold': 1.5, 'balance': 0, 'currency': 'LYD'});
      await _tap(t, _key('jb-call-alt-0'));
      expect(rig.api.log, contains('missing 56/5 accept 303 call'));
      expect(find.text('رصيدك ما يكفيش للبديل'), findsOneWidget);
      await _tap(t, _key('jb-topup'));
      expect(rig.opened, contains('wallet'));
      expect(find.byType(JibliCallPage), findsOneWidget);

      rig.api.missingBy = (a, p, v) => no('cap', 'البديل يطلّع البضاعة فوق حد الطلب.');
      await _tap(t, _key('jb-call-accept'));
      expect(_text(t, 'jb-call-problem'), 'البديل يطلّع البضاعة فوق حد الطلب.');

      rig.api.callBy = (e) => ok(settled('removed', 'شلناها من الطلب.', by: 'auto'));
      rig.api.showA = ok(settled('removed', 'شلناها من الطلب.', by: 'auto'));
      await _tap(t, _key('jb-call-end'));
      expect(rig.api.log, contains('call 56/5 declined'));
      expect(find.byType(JibliCallPage), findsNothing);

      // hung up in the middle of a sentence on a slow network: the assistant stops talking at once
      await t.pumpWidget(const SizedBox());
      JibliCallWatch.reset();
      rig.mouth.played.clear();
      rig.api
        ..callTakes = const Duration(seconds: 2)
        ..showA = ok(talking());
      await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(rig.mouth.playing, isTrue);
      await t.tap(_key('jb-call-end'));
      await t.pump(const Duration(seconds: 1));
      expect(rig.mouth.playing, isFalse);
      expect(rig.mouth.played.length, 1, reason: 'no next clip while the hang-up is on its way');
      rig.api.showA = ok(settled('removed', 'شلناها من الطلب.', by: 'auto'));
      await t.pump(const Duration(milliseconds: 1500));
      await _settle(t);
      expect(find.byType(JibliCallPage), findsNothing);
    });

    // ------------------------------------------------------------------ 6. how it ends

    testWidgets('6 · results: the bill keeps the settled items and the fee in two lines; «ألغي الطلب كامل» shows his line and the money back, never the code', (t) async {
      _phone(t);
      final delivered = storeOrderJson(
        status: 'delivered', fulfil: 'captain', storeState: null, version: 9, confirmed: {'amount': 62, 'at': 'x'}, fin: {'goods': 62, 'fare': 11, 'paid': 73, 'returned': 22},
        cases: [_done('accepted', 'تبدّلت بـ«تونة الوفاء 160 غ» كيف ما اخترت.')],
      );
      rig.api.showA = ok(delivered);
      await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
      await _settle(t);
      expect(find.text('وصلت أغراضك ✓'), findsOneWidget);
      expect(_key('jb-cases'), findsOneWidget);
      expect(find.textContaining('تبدّلت بـ«تونة الوفاء 160 غ»'), findsOneWidget);
      expect(find.text('زيادة: الكابتن يشري بروحه'), findsOneWidget);
      expect(_text(t, 'jb-shop-extra'), '2.00');

      await t.pumpWidget(const SizedBox());
      rig.api.showA = ok(storeOrderJson(status: 'cancelled', storeState: 'accepted', version: 9, cancelReason: 'missing_item', cases: [_done('cancelled', 'لغيت الطلب.')]));
      await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
      await _settle(t);
      expect(find.text('الطلب تلغى'), findsWidgets);
      expect(_text(t, 'jb-status'), 'تونة 160 غرام مش موجودة', reason: 'the header says «الطلب تلغى» once; the card says which item');
      expect(_text(t, 'jb-missed-line'), 'لغيت الطلب.');
      expect(find.text('الطلب تلغى'), findsOneWidget);
      expect(find.descendant(of: _key('jb-money-back'), matching: find.text('رجعتلك 93 د.ل كاملة للمحفظة.')), findsOneWidget);
      expect(find.text('missing_item'), findsNothing);
      expect(find.textContaining('الحساب يتسكّر عن طريق الدعم'), findsNothing);

      await t.pumpWidget(const SizedBox());
      rig.api.showA = ok(storeOrderJson(status: 'cancelled', storeState: 'accepted', version: 9, pay: 'cash', cancelReason: 'missing_item', cases: [_done('cancelled', 'لغيت الطلب.')]));
      await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
      await _settle(t);
      expect(_key('jb-money-back'), findsNothing);
      expect(find.text('ما انحجز شي من محفظتك.'), findsOneWidget);

      // any other reason is printed as before
      await t.pumpWidget(const SizedBox());
      rig.api.showA = ok({...orderJson(status: 'cancelled', version: 9), 'cancel_reason': 'غيّرت رأيي'});
      await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
      await _settle(t);
      expect(find.text('غيّرت رأيي'), findsOneWidget);
      expect(_key('jb-missed-line'), findsNothing);
    });

    testWidgets('6 · «جرّب تاني» carries the order\'s own «لو صنف مش موجود؟»; an order without one sends none', (t) async {
      _phone(t);
      rig.api.showA = ok(storeOrderJson(status: 'expired', storeState: 'timeout', fulfil: 'captain', pref: 'swap', version: 3));
      await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
      await _settle(t);
      await _tap(t, _key('jb-retry'));
      expect(rig.api.log, contains('retry 56'));
      expect(rig.api.lastRetryPref, 'swap');

      await t.pumpWidget(const SizedBox());
      rig.api.lastRetryPref = 'x';
      rig.api.showA = ok(orderJson(status: 'expired', version: 3));
      await t.pumpWidget(app(const JibliOrderPage(orderId: 56)));
      await _settle(t);
      await _tap(t, _key('jb-retry'));
      expect(rig.api.lastRetryPref, isNull);
    });

    test('the wire: the answer and the call go where §13.5 says, `missing_pref` only when there is one', () async {
      final sent = <(String, Map<String, Object?>)>[];
      JibliApi.wire = (path, body) async {
        sent.add((path, body));
        return ok(const {});
      };
      addTearDown(() => JibliApi.wire = null);
      final api = JibliApi();
      await api.answerMissing(56, 5, action: 'accept', productId: 302, via: 'card');
      await api.answerMissing(56, 5, action: 'remove', via: 'voice');
      await api.missingCall(56, 5, 'answered');
      await api.retry(56, 'k1');
      await api.retry(56, 'k2', missingPref: 'drop');
      await api.retry(56, 'k3', missingPref: '');
      expect(sent.map((s) => s.$1), ['jibli/orders/56/missing/5/answer', 'jibli/orders/56/missing/5/answer', 'jibli/orders/56/missing/5/call', for (var i = 0; i < 3; i++) 'jibli/orders/56/retry']);
      expect(sent[0].$2, {'action': 'accept', 'product_id': 302, 'via': 'card'});
      expect(sent[1].$2, {'action': 'remove', 'product_id': null, 'via': 'voice'});
      expect(sent[2].$2, {'event': 'answered'});
      expect(sent[3].$2.containsKey('missing_pref'), isFalse);
      expect(sent[4].$2['missing_pref'], 'drop');
      expect(sent[5].$2.containsKey('missing_pref'), isFalse);
    });
  });
}
