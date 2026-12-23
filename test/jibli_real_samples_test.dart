import 'dart:convert';
import 'dart:io';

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
import 'package:taxista/jibli/jibli_live.dart';
import 'package:taxista/jibli/jibli_missing_card.dart';
import 'package:taxista/jibli/jibli_models.dart';
import 'package:taxista/jibli/jibli_order_page.dart';
import 'package:taxista/jibli/jibli_store_flow.dart';
import 'package:taxista/jibli/jibli_store_page.dart';

import 'jibli_fakes.dart';

/// «المحل والكابتن مع بعض» against the SERVER'S OWN answers: `test/fixtures/jibli_v13/*.json` are copies of
/// `docs/fixtures/jibli_v13` in the server's repository (written by its JibliStoreFlowFixturesTest from the real
/// endpoints, the switch on). Every body goes through [JibliApi.read], the reader of every real response, then
/// through the models and the screens. The fixtures are never edited here: a mismatch is fixed in the app.

const _here = IcPlace(32.35, 15.1, 'شارع طرابلس');

String _body(String name) => File('test/fixtures/jibli_v13/$name.json').readAsStringSync();

/// a real answer as the app receives it
JibliAnswer _real(String name, {int status = 200}) => JibliApi.read(status, _body(name));

JibliOrder _order(String name) => JibliOrder.of(_real(name).data);

/// the data of a real push, by its type and who it is for
Map<String, dynamic> _push(String type, {String to = 'rider'}) {
  for (final p in jsonDecode(_body('push_samples')) as List) {
    if (p['push_type'] == type && p['to'] == to) return Map<String, dynamic>.from(p['data'] as Map);
  }
  throw StateError('no $type push for $to in the samples');
}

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

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('the real answers, read', () {
    test('home: the switch, the extra, who collects on a store, and «لو صنف مش موجود؟» with its default', () {
      final a = _real('rider_home');
      expect(a.ok, isTrue);
      final h = JibliHome.of(a.data);
      expect(h.rules.storeFlow, isTrue);
      expect(h.rules.captainShopExtra, 2);
      expect(h.stores.single.name, 'ماركت النصر');
      expect(h.stores.single.fulfilMode, 'store');
      expect([for (final p in h.missingPrefs) p.key], ['ask', 'swap', 'drop']);
      expect([for (final p in h.missingPrefs) p.label], ['ابعت لي', 'بدّلها بالشبيه', 'شيلها']);
      expect(h.missingPrefs.first.note, 'توصلك بطاقة فيها البديل وتختار أنت. ما رديتش؟ يتصل بيك مساعد تاكسيستا.');
      expect([for (final p in h.missingPrefs) p.isDefault], [true, false, false]);
      expect(JibliMissingPref.first(h.missingPrefs), 'ask');
    });

    test('a store\'s page: its own `fulfil_mode`', () {
      final c = JibliCatalog.of(_real('rider_store').data);
      expect(c.store.fulfilMode, 'store');
      expect(c.items.length, 7);
      expect(JibliFulfilHint.words(c.store.fulfilMode), 'المحل يجهّز');
    });

    test('the quotes: the store prepares (no extra) and the captain shops (3 + 2), each with its line', () {
      final s = JibliQuote.of(_real('rider_quote_store').data);
      expect(s.fulfilMode, 'store');
      expect(s.serviceFee, 3);
      expect(s.feeBase, 3);
      expect(s.shopExtra, 0);
      expect(s.feeSplit, isFalse);
      expect(s.shopLine, 'ماركت النصر يجهّز طلبك، والكابتن يستلمه جاهز.');
      expect(s.hold, 84.6);

      final c = JibliQuote.of(_real('rider_quote_captain').data);
      expect(c.fulfilMode, 'captain');
      expect(c.serviceFee, 5);
      expect(c.feeBase, 3);
      expect(c.shopExtra, 2);
      expect(c.feeSplit, isTrue);
      expect(c.shopLine, 'الكابتن يشري بروحه من الرفوف: +2.00 د.ل على الخدمة');
      expect(c.hold, 86.6);
    });

    test('the store\'s answer on an order: ringing with its seconds, accepted, ready, timeout', () {
      final now = DateTime(2027, 4, 5, 10);
      JbClock.now = () => now;
      addTearDown(() => JbClock.now = DateTime.now);

      final ringing = _order('rider_order_ringing');
      expect(ringing.status, 'searching');
      expect(ringing.fulfilMode, 'store');
      expect(ringing.storeState, 'ringing');
      expect(ringing.storeTimes!.secondsLeft, 120);
      expect(ringing.storeTimes!.until, now.add(const Duration(seconds: 120)));
      expect(ringing.shopLine, 'نستنوا ماركت النصر يأكّد طلبك…');
      expect(ringing.money.shopLine, 'ماركت النصر يجهّز طلبك، والكابتن يستلمه جاهز.');
      expect(ringing.storeFlow, isTrue);
      expect(ringing.storePrepares, isTrue);
      expect(ringing.missing!.pref, 'ask');
      expect(ringing.missing!.open, isNull);
      expect(ringing.missing!.cases, isEmpty);
      expect(JibliStoreWords.store(ringing).$2, 'وصله الطلب، ويرنّ عنده');

      final accepted = _order('rider_order_accepted');
      expect(accepted.storeState, 'accepted');
      expect(accepted.storeTimes!.secondsLeft, isNull);
      expect(accepted.storeTimes!.until, isNull);
      expect(accepted.storeTimes!.acceptedAt, isNotNull);
      expect(accepted.shopLine, 'ماركت النصر يجهّز طلبك، والكابتن يستلمه جاهز.');
      expect(JibliStoreWords.store(accepted).$2, 'أكّد ويجهّز في أغراضك');

      final ready = _order('rider_order_ready');
      expect(ready.status, 'shopping');
      expect(ready.storeState, 'ready');
      expect(ready.storeTimes!.readyAt, isNotNull);
      expect(ready.shopLine, 'أغراضك جاهزة عند ماركت النصر.');
      expect(JibliStoreWords.store(ready).$2, 'أغراضك جاهزة عند الكاشير');
      expect(JibliStoreWords.captain(ready).$2, 'سالم في المحل');

      // the store did not answer: the captain collects now, and the price did not change
      final late = _order('rider_order_timeout');
      expect(late.fulfilMode, 'captain');
      expect(late.storeState, 'timeout');
      expect(late.storeTimes!.timeoutAt, isNotNull);
      expect(late.storePrepares, isFalse);
      expect(late.shopLine, 'ماركت النصر ما أكّدش. الكابتن يجمع أغراضك من الرفوف بروحه، والسعر ما يتغيرش.');
      expect(late.money.serviceFee, 3);
      expect(late.money.shopExtra, 0);
      expect(late.money.feeSplit, isFalse);
      expect(JibliStoreWords.store(late).$2, 'ما ردّش. الكابتن يشري بروحه');
    });

    test('a case on its card: the answers in the server\'s order, its call, its words, its clock', () {
      final now = DateTime(2027, 4, 5, 10);
      JbClock.now = () => now;
      addTearDown(() => JbClock.now = DateTime.now);

      final o = _order('rider_order_case_card');
      expect(o.status, 'to_store');
      expect(o.storeState, 'accepted');
      expect(o.items.first.state, 'missing', reason: 'a line with a case is `missing` from the report on');
      expect(o.money.goodsEstimate, 48, reason: 'the missing line is left out until he answers');
      expect(o.missing!.cases.length, 1, reason: 'the open case is in the list too');

      final c = o.openCase!;
      expect(c.id, 1);
      expect(c.itemId, 1);
      expect(c.status, 'card');
      expect(c.waiting, isTrue);
      expect(c.onCall, isFalse);
      expect(c.reportedBy, 'store');
      expect(c.title, 'تونة 160 غرام مش موجودة');
      expect(c.line, 'المحل يقترح بديل. اختار توّا.');
      expect(c.hint, 'ما رديتش خلال دقيقة؟ يتصل بيك مساعد تاكسيستا ويسألك.');
      expect(c.item.words, 'تونة 160 غرام ×3');
      expect(c.item.unitPrice, 5);
      expect(c.item.total, 15);
      expect(c.substitute, 'تونة الوفاء 160 غ');
      expect(c.chosen, '');
      expect(c.secondsLeft, 60);
      expect(c.left, 60);

      expect([for (final x in c.options) x.action], ['accept', 'accept', 'accept', 'remove', 'cancel']);
      expect([for (final x in c.options) x.productId], [8, 9, 10, null, null]);
      expect([for (final x in c.options) x.label], ['قبول البديل', 'تونة ريو ماري 160 غ', 'تونة كبيرة 400 غ', 'شيل الصنف', 'ألغي الطلب كامل']);
      expect([for (final x in c.options) x.note], ['بزيادة 0.50 د.ل للقطعة', 'بنفس السعر', 'بزيادة 4.00 د.ل للقطعة', 'ثمنه 15.00 د.ل ما ينحسبش عليك', 'ترجعلك فلوسك كاملة']);
      expect([for (final x in c.options.take(3)) x.price], [5.5, 5, 9]);
      expect([for (final x in c.options.take(3)) x.delta], [0.5, 0, 4]);
      expect([for (final x in c.options) x.raise], [0, 0, 0, 0, 0]);
      expect(c.proposed!.productId, 8);
      expect(c.proposed!.product, 'تونة الوفاء 160 غ');
      expect([for (final x in c.alternatives) x.productId], [9, 10]);

      final call = c.call!;
      expect(call.title, 'مساعد تاكسيستا');
      expect(call.sub, 'يتصل بيك بخصوص صنف ناقص في طلبك');
      expect(call.hint, 'ما رديتش؟ نشيلوا الصنف، وطلبك يكمل.');
      expect([for (final l in call.lines) l.group], [1, 2, 2, 2, 2, 3, 3, 3, 3, 3, 4]);
      expect(call.lines.every((l) => l.audio.isEmpty), isTrue, reason: '`audio` is null until the clip is recorded');
      expect(call.text.length, 4);
      expect(call.sentence(call.lines[3]), 'بخصوص طلبك من ماركت النصر: تونة 160 غرام مش موجودة.', reason: 'the subtitle is the whole sentence of the clip\'s group');
      expect(call.sentence(call.lines.last), 'ولا نشيلوها ونرجعولك ثمنها؟ ولا تلغي الطلب كامل؟');
      expect(call.replies.keys, ['accept', 'remove', 'cancel', 'unclear']);
      expect(call.reply('accept').text, 'تمام، بدّلناها. طلبك ماشي، في أمان الله.');
      expect(call.reply('unclear').text, 'ما فهمتش عليك. قول: بدّلها، ولا شيلها، ولا ألغي الطلب.');
      expect(call.reply('accept').audio, '');
      expect(call.hasKeywords, isTrue);
      expect(MissingCallWords.match('باهي بدلها', call.keywords), 'accept');
      expect(MissingCallWords.match('لا الثاني', call.keywords), 'second');
      expect(MissingCallWords.match('شيلها', call.keywords), 'remove');
      expect(MissingCallWords.match('الغي الطلب', call.keywords), 'cancel');
      expect(JibliCallSession.optionFor(c, 'accept')!.productId, 8);
      expect(JibliCallSession.optionFor(c, 'second')!.productId, 9);
    });

    test('the call ringing and answered, no substitute: «كمّل من غيرها», no accept anywhere, «تمام» is remove', () {
      final now = DateTime(2027, 4, 5, 10, 1);
      JbClock.now = () => now;
      addTearDown(() => JbClock.now = DateTime.now);

      final o = _order('rider_order_case_calling');
      // a captain order: no store answer, the short line on the order and the one with the amount in the money
      expect(o.fulfilMode, 'captain');
      expect(o.storeState, '');
      expect(o.storeTimes, isNotNull);
      expect(o.storeTimes!.until, isNull);
      expect(o.storeFlow, isTrue);
      expect(o.storePrepares, isFalse);
      expect(o.shopLine, 'الكابتن يشري بروحه من الرفوف.');
      expect(o.money.shopLine, 'الكابتن يشري بروحه من الرفوف: +2.00 د.ل على الخدمة');
      expect(o.money.feeBase, 3);
      expect(o.money.shopExtra, 2);
      expect(o.money.feeSplit, isTrue);
      expect(o.items[1].state, 'missing');

      final c = o.openCase!;
      expect(c.status, 'calling');
      expect(c.onCall, isTrue);
      expect(c.reportedBy, 'captain');
      expect(c.left, 25, reason: '`seconds_left` counts the ring');
      expect(c.hint, 'ما رديتش؟ نشيلوا الصنف، وطلبك يكمل.');
      expect(c.substitute, '');
      expect(c.proposed, isNull);
      expect([for (final x in c.options) x.action], ['remove', 'cancel']);
      expect(c.option('remove')!.label, 'كمّل من غيرها');
      expect(c.option('remove')!.note, 'ثمنه 9.00 د.ل ما ينحسبش عليك');
      final call = c.call!;
      expect([for (final l in call.lines) l.group], [1, 2, 2, 2, 2, 3]);
      expect(call.text.length, 3);
      expect(call.replies.containsKey('accept'), isFalse);
      expect(call.reply('accept').text, '');
      expect(call.keywords['accept'], isEmpty);
      expect(call.keywords['second'], isEmpty);
      expect(MissingCallWords.match('تمام', call.keywords), 'remove');
      expect(MissingCallWords.match('كمّل', call.keywords), 'remove');
      expect(JibliCallSession.optionFor(c, 'accept'), isNull);
      expect(JibliCallSession.optionFor(c, 'second'), isNull);

      final t = _order('rider_order_case_talking').openCase!;
      expect(t.status, 'talking');
      expect(t.onCall, isTrue);
      expect(t.left, 60, reason: '`seconds_left` counts the talk');
    });

    test('a cash order\'s case: the server\'s own notes and reply, nothing held', () {
      final o = _order('rider_order_case_card_cash');
      expect(o.isCash, isTrue);
      expect(o.money.held, 0);
      expect(o.toCollect!.total, 59);
      final c = o.openCase!;
      expect(c.line, 'الكابتن يقترح بديل. اختار توّا.');
      expect(c.option('remove')!.note, 'ما تدفعش ثمنه');
      expect(c.option('cancel')!.note, 'يتلغى الطلب كله');
      expect(c.call!.reply('cancel').text, 'تمام، لغينا الطلب. في أمان الله.');
      // a cash call promises no money back: its last sentence is the server's, shown as given
      expect(c.call!.text.last, 'ولا نشيلوها من الطلب؟ ولا تلغي الطلب كامل؟');
      expect(c.call!.sentence(c.call!.lines.last), 'ولا نشيلوها من الطلب؟ ولا تلغي الطلب كامل؟');
      expect(c.call!.lines.last.text, 'ولا نشيلوها من الطلب؟ ولا تلغي الطلب كامل؟');
      expect(c.options.every((x) => x.raise == 0), isTrue);

      final n = _order('rider_order_case_card_nosub').openCase!;
      expect(n.status, 'card');
      expect([for (final x in n.options) x.label], ['كمّل من غيرها', 'ألغي الطلب كامل']);
      expect(n.line, 'ما فيش بديل ليها. نكمّلوا من غيرها ولا تلغي الطلب؟');
    });

    test('settled cases: no answers, no call, `chosen` is a name; swapped and removed lines; the cancelled order', () {
      final a = _order('rider_order_case_done_accepted');
      expect(a.openCase, isNull);
      final swapped = a.missing!.cases.single;
      expect(swapped.done, isTrue);
      expect(swapped.swapped, isTrue);
      expect(swapped.resolvedBy, 'rider');
      expect(swapped.via, 'card');
      expect(swapped.chosen, 'تونة الوفاء 160 غ');
      expect(swapped.substitute, 'تونة الوفاء 160 غ');
      expect(swapped.options, isEmpty);
      expect(swapped.call, isNull);
      expect(swapped.left, isNull);
      expect(swapped.line, 'تبدّلت بـ«تونة الوفاء 160 غ» كيف ما اخترت.');
      expect(a.missing!.finished.single.id, 1);
      expect(a.items.first.state, 'replaced');
      expect(a.items.last.name, 'تونة الوفاء 160 غ');
      expect(a.missing!.ofItem(1)!.swapped, isTrue);

      final r = _order('rider_order_case_done_removed_auto');
      final removed = r.missing!.cases.single;
      expect(removed.removed, isTrue);
      expect(removed.resolvedBy, 'auto');
      expect(removed.via, 'call');
      expect(removed.chosen, '');
      expect(removed.line, 'ما رديتش على البطاقة ولا على المكالمة. شلناها من الطلب.');
      expect(r.items[1].state, 'missing');
      expect(r.missing!.ofItem(2)!.removed, isTrue);

      final x = _order('rider_order_cancelled_missing');
      expect(x.status, 'cancelled');
      expect(x.isFinal, isTrue);
      expect(x.cancelledBy, 'rider');
      expect(x.cancelReason, 'missing_item');
      expect(x.missing!.cases.length, 2);
      expect(x.missing!.cancelledCase!.id, 2);
      expect(x.missing!.cancelledCase!.title, 'تونة 160 غرام مش موجودة');
      expect(x.missing!.cancelledCase!.line, 'لغيت الطلب.');
      expect(x.money.held, 0, reason: 'a cancelled order holds nothing: no amount to print');
      expect(x.money.returned, isNull);
    });

    test('the refusals: `low_balance` carries its numbers at the top, `gone` its line', () {
      final short = _real('rider_answer_low_balance', status: 422);
      expect(short.ok, isFalse);
      expect(short.code, 'low_balance');
      expect(short.message, 'رصيدك ما يكفيش. ناقصك 28 د.ل. اشحن محفظتك ولا نقّص السلة.');
      expect(jbNum(short.data['short_by']), 28);
      expect(jbNum(short.data['hold']), 31.4);
      expect(jbNum(short.data['balance']), 3.4);
      expect(jbStr(short.data['currency']), 'LYD');

      final gone = _real('rider_answer_gone', status: 409);
      expect(gone.ok, isFalse);
      expect(gone.code, 'gone');
      expect(gone.message, 'الصنف هذا تسكّر.');
    });

    test('the pushes: every value a string; the rider\'s carry the order; only the card and the call are a missing item\'s', () {
      final all = jsonDecode(_body('push_samples')) as List;
      final mine = [for (final p in all) if (p['to'] == 'rider') p as Map];
      expect({for (final p in mine) p['push_type']}, {'jibli_missing', 'jibli_missing_call', 'jibli_missing_done', 'jibli_store_accepted', 'jibli_store_timeout'});
      for (final p in mine) {
        final data = p['data'] as Map;
        expect(data.values.every((v) => v is String), isTrue, reason: '${p['push_type']}');
        expect(data['type'], 'jibli');
        expect(data['push_type'], p['push_type']);
        expect(int.tryParse('${data['order_id']}'), isNotNull);
        expect('${data['request_id']}', isNotEmpty);
        // every one of them makes the order's screen read its order again
        final before = JibliLive.pokes.value;
        JibliLive.push(data);
        expect(JibliLive.pokes.value, before + 1, reason: '${p['push_type']}');
        expect(JibliLive.lastPoked, int.parse('${data['order_id']}'));
        final missing = const {'jibli_missing', 'jibli_missing_call'}.contains(p['push_type']);
        expect(JibliCallWatch.handles(data), missing, reason: '${p['push_type']}');
        if (missing) expect(int.tryParse('${data['case_id']}'), isNotNull);
      }
      final call = _push('jibli_missing_call');
      expect(call['ring'], '1');
      expect(call['ring_seconds'], '25');
      expect(call['case_id'], '1');
      expect(_push('jibli_missing_done')['case_id'], '1');
      // the store's and the captain's pushes are not this app's missing-item pushes
      expect(JibliCallWatch.handles(_push('jibli_missing_answered', to: 'store')), isFalse);
      expect(JibliCallWatch.handles(_push('jibli_missing_wait', to: 'captain')), isFalse);
    });
  });

  group('the real answers, on the screens', () {
    late JibliRig rig;
    setUp(() => rig = JibliRig());
    tearDown(() {
      JibliOrderPage.poll = const Duration(seconds: 20);
      rig.dispose();
    });

    Widget app(Widget home) => MaterialApp(navigatorKey: rig.nav, home: home);

    void clock(WidgetTester t) {
      JbClock.now = () => t.binding.clock.now();
      JibliOrderPage.poll = const Duration(hours: 1);
    }

    Future<void> show(WidgetTester t, String sample, {int id = 1}) async {
      _phone(t);
      clock(t);
      rig.api.showA = _real(sample);
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(app(JibliOrderPage(orderId: id)));
      await _settle(t);
    }

    testWidgets('checkout: the closed «لو صنف مش موجود؟ · ابعت لي» row, the store\'s line; a captain quote shows 3 + 2 and its line', (t) async {
      _phone(t);
      final h = JibliHome.of(_real('rider_home').data);
      final catalog = JibliCatalog.of(_real('rider_store').data);
      JibliCart cart() => JibliCart.of(mode: 'store', store: h.stores.first, rules: h.rules)..add(catalog.items[3]);
      rig.api.quoteA = _real('rider_quote_store');
      await t.pumpWidget(app(JibliCheckoutPage(home: h, cart: cart(), here: _here)));
      await _settle(t);
      expect(find.text('لو صنف مش موجود؟'), findsOneWidget);
      expect(_text(t, 'jb-missing-pref-now'), 'ابعت لي');
      for (final k in ['ask', 'swap', 'drop']) {
        expect(_key('jb-missing-pref-$k'), findsNothing, reason: 'closed until he taps it');
      }
      expect(rig.api.lastQuote!['missing_pref'], 'ask');
      expect(_text(t, 'jb-shop-line'), 'ماركت النصر يجهّز طلبك، والكابتن يستلمه جاهز.');
      expect(_key('jb-shop-extra'), findsNothing, reason: 'the store prepares: no extra');
      expect(_text(t, 'jb-hold'), '84.60 د.ل');

      await _tap(t, _key('jb-missing-pref-row'));
      expect(find.text('بدّلها بالشبيه'), findsOneWidget);
      expect(find.text('شيلها'), findsOneWidget);
      expect(find.text('توصلك بطاقة فيها البديل وتختار أنت. ما رديتش؟ يتصل بيك مساعد تاكسيستا.'), findsOneWidget);
      expect(find.text('نفس النوع وقريب في السعر، من غير ما نسألك.'), findsOneWidget);
      expect(find.text('يتشال الصنف ويرجعلك ثمنه.'), findsOneWidget);
      await _tap(t, _key('jb-missing-pref-swap'));
      // the row closed again (the list is shorter now: the row sits just above the top of the screen)
      expect(find.byKey(const ValueKey('jb-missing-pref-swap'), skipOffstage: false), findsNothing);
      expect(t.widget<Text>(find.byKey(const ValueKey('jb-missing-pref-now'), skipOffstage: false)).data, 'بدّلها بالشبيه');

      // the captain shops himself: the fee in two lines, the line with its amount
      await t.pumpWidget(const SizedBox());
      rig.api.quoteA = _real('rider_quote_captain');
      await t.pumpWidget(app(JibliCheckoutPage(home: h, cart: cart(), here: _here)));
      await _settle(t);
      expect(find.text('زيادة: الكابتن يشري بروحه'), findsOneWidget);
      expect(_text(t, 'jb-shop-extra'), '2.00');
      expect(_text(t, 'jb-shop-line'), 'الكابتن يشري بروحه من الرفوف: +2.00 د.ل على الخدمة');
      expect(_text(t, 'jb-hold'), '86.60 د.ل');
    });

    testWidgets('a store: «المحل يجهّز» on its card and on its page', (t) async {
      _phone(t);
      final h = JibliHome.of(_real('rider_home').data);
      await t.pumpWidget(app(JibliHomeView(home: h, here: _here)));
      await _settle(t);
      expect(find.text('المحل يجهّز'), findsOneWidget);
      expect(find.text('الكابتن يشري'), findsNothing);

      rig.api.storeA = _real('rider_store');
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(app(JibliStorePage(home: h, store: h.stores.first, here: _here)));
      await _settle(t);
      expect(_key('jb-fulfil-store'), findsOneWidget);
    });

    testWidgets('tracking: the store rings with 2:00, accepted, ready, and the timeout, each with the server\'s line', (t) async {
      await show(t, 'rider_order_ringing');
      expect(_key('jb-store-tile-ringing'), findsOneWidget);
      expect(_text(t, 'jb-store-clock'), '2:00');
      expect(find.text('نستنوا ماركت النصر يأكّد طلبك…'), findsOneWidget, reason: 'the server\'s line, once');
      expect(find.text('وصله الطلب، ويرنّ عنده'), findsOneWidget);
      expect(find.byType(JibliMissingSheet), findsNothing);
      await t.pump(const Duration(seconds: 30));
      expect(_text(t, 'jb-store-clock'), '1:30');

      await show(t, 'rider_order_accepted');
      expect(_key('jb-store-tile-accepted'), findsOneWidget);
      expect(_key('jb-store-clock'), findsNothing);
      expect(find.text('ماركت النصر يجهّز طلبك، والكابتن يستلمه جاهز.'), findsOneWidget);

      await show(t, 'rider_order_timeout');
      expect(_key('jb-store-tile-timeout'), findsOneWidget);
      expect(find.text('ما ردّش. الكابتن يشري بروحه'), findsOneWidget);
      expect(_text(t, 'jb-shop-line'), 'ماركت النصر ما أكّدش. الكابتن يجمع أغراضك من الرفوف بروحه، والسعر ما يتغيرش.');

      await show(t, 'rider_order_ready');
      expect(_key('jb-store-tile-ready'), findsOneWidget);
      expect(find.text('أغراضك جاهزة عند الكاشير'), findsOneWidget);
      expect(_text(t, 'jb-shop-line'), 'أغراضك جاهزة عند ماركت النصر.');
      // the title is the server's own label, and who collects its `shop_line`, once
      expect(_order('rider_order_ready').statusLabel, 'الكابتن في المحل يستلم أغراضك');
      expect(_text(t, 'jb-status'), 'الكابتن في المحل يستلم أغراضك');
      expect(find.text('الكابتن في المحل يستلم أغراضك'), findsOneWidget);
      expect(find.text('الكابتن في المحل يجمع القائمة'), findsNothing, reason: 'the store prepared it: nobody collects a list');
      expect(find.text('أغراضك جاهزة عند ماركت النصر.'), findsOneWidget, reason: 'said once');
      // the item he swapped earlier: its line, and the old one marked
      expect(_key('jb-case-line-1'), findsOneWidget);
      expect(find.textContaining('تبدّلت بـ«تونة الوفاء 160 غ» كيف ما اخترت.', findRichText: true), findsOneWidget);

      // the captain collects: the label and the line the server gives for that
      await show(t, 'rider_order_case_done_removed_auto');
      expect(_text(t, 'jb-status'), 'الكابتن في المحل يجمع القائمة');
      expect(_text(t, 'jb-shop-line'), 'الكابتن يشري بروحه من الرفوف.');
      expect(find.text('الكابتن يشري أغراضك بروحه'), findsOneWidget);
    });

    testWidgets('the card: title, line, the substitute with its note, the two others, «شيل الصنف», «ألغي الطلب كامل», the hint, 1:00; the real refusals', (t) async {
      await show(t, 'rider_order_case_card');
      expect(find.byType(JibliMissingSheet), findsOneWidget);
      expect(_key('jb-missing-1'), findsOneWidget);
      expect(_text(t, 'jb-missing-title'), 'تونة 160 غرام مش موجودة');
      expect(find.text('المحل يقترح بديل. اختار توّا.'), findsOneWidget);
      expect(t.widget<JibliLightRing>(_key('jb-missing-clock')).left, 60);
      expect(find.descendant(of: _key('jb-missing-clock'), matching: find.text('1:00')), findsOneWidget);
      expect(find.descendant(of: _key('jb-missing-proposed'), matching: find.text('تونة الوفاء 160 غ ×3')), findsOneWidget);
      expect(find.descendant(of: _key('jb-missing-proposed'), matching: find.text('16.50 د.ل')), findsOneWidget, reason: '5.5 × 3');
      expect(find.textContaining('بزيادة 0.50 د.ل للقطعة'), findsOneWidget);
      expect(find.text('قبول البديل'), findsOneWidget);
      expect(_key('jb-miss-alt-0'), findsOneWidget);
      expect(_key('jb-miss-alt-1'), findsOneWidget);
      expect(find.text('تونة ريو ماري 160 غ'), findsOneWidget);
      expect(find.text('تونة كبيرة 400 غ'), findsOneWidget);
      expect(find.textContaining('بنفس السعر'), findsOneWidget);
      expect(find.textContaining('بزيادة 4.00 د.ل للقطعة'), findsOneWidget);
      expect(find.text('شيل الصنف'), findsOneWidget);
      expect(find.text('ثمنه 15.00 د.ل ما ينحسبش عليك'), findsOneWidget);
      expect(find.text('ألغي الطلب كامل'), findsOneWidget);
      expect(find.text('ترجعلك فلوسك كاملة'), findsOneWidget);
      expect(_text(t, 'jb-missing-hint'), 'ما رديتش خلال دقيقة؟ يتصل بيك مساعد تاكسيستا ويسألك.');
      expect(find.descendant(of: _key('jb-missing-1'), matching: find.textContaining('من محفظتك')), findsNothing, reason: '`raise` is 0: nothing more is held');

      // a short wallet, as the server really says it: the top-up, the case stays
      rig.api.missingA = _real('rider_answer_low_balance', status: 422);
      await _tap(t, _key('jb-miss-alt-1'));
      expect(rig.api.log, contains('missing 1/1 accept 10 card'));
      expect(find.text('رصيدك ما يكفيش للبديل'), findsOneWidget);
      expect(find.textContaining('ناقصك 28 د.ل'), findsOneWidget);
      rig.nav.currentState!.pop();
      await _settle(t);
      expect(_key('jb-missing-1'), findsOneWidget);

      // `gone`: the server's line, and the order is read again
      rig.api.missingA = _real('rider_answer_gone', status: 409);
      rig.api.showA = _real('rider_order_case_done_accepted');
      final reads = rig.api.count('show');
      await _tap(t, _key('jb-miss-accept'));
      expect(rig.api.log, contains('missing 1/1 accept 8 card'));
      expect(find.text('الصنف هذا تسكّر.'), findsOneWidget);
      expect(rig.api.count('show'), greaterThan(reads));
      await _settle(t);
      expect(_key('jb-missing-1'), findsNothing, reason: 'the case is settled: its card left');
      expect(find.text('تبدّل'), findsOneWidget, reason: 'the old line');
    });

    testWidgets('the card with no substitute and on a cash order: only what the server offers, in its own words', (t) async {
      await show(t, 'rider_order_case_card_nosub');
      expect(_key('jb-missing-1'), findsOneWidget);
      expect(_key('jb-miss-accept'), findsNothing);
      expect(find.text('كمّل من غيرها'), findsOneWidget);
      expect(find.text('ثمنه 9.00 د.ل ما ينحسبش عليك'), findsOneWidget);
      expect(find.text('ألغي الطلب كامل'), findsOneWidget);
      expect(find.text('ما فيش بديل ليها. نكمّلوا من غيرها ولا تلغي الطلب؟'), findsOneWidget);

      await show(t, 'rider_order_case_card_cash', id: 2);
      expect(_key('jb-missing-2'), findsOneWidget);
      expect(find.text('الكابتن يقترح بديل. اختار توّا.'), findsOneWidget);
      expect(find.text('ما تدفعش ثمنه'), findsOneWidget);
      expect(find.text('يتلغى الطلب كله'), findsOneWidget);
      expect(find.descendant(of: _key('jb-missing-2'), matching: find.textContaining('ترجعلك')), findsNothing);
      expect(find.descendant(of: _key('jb-missing-2'), matching: find.textContaining('من محفظتك')), findsNothing);
    });

    testWidgets('the call: it rings with 0:25; answered, the sentences are shown (no clip yet) with «كمّل من غيرها» and the cancel only; nobody answers: it closes with the server\'s line', (t) async {
      await show(t, 'rider_order_case_calling');
      expect(find.byType(JibliCallPage), findsOneWidget);
      expect(_key('jb-call-ringing'), findsOneWidget);
      expect(rig.ring.log, ['start']);
      expect(_text(t, 'jb-call-title'), 'مساعد تاكسيستا');
      expect(find.text('يتصل بيك بخصوص صنف ناقص في طلبك'), findsOneWidget);
      expect(_text(t, 'jb-call-hint'), 'ما رديتش؟ نشيلوا الصنف، وطلبك يكمل.');
      expect(_text(t, 'jb-call-ring-clock'), '0:25');
      expect(find.byType(JibliMissingSheet), findsNothing);

      rig.api.callA = _real('rider_order_case_talking');
      rig.api.showA = _real('rider_order_case_talking');
      await t.tap(_key('jb-call-answer'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 20));
      expect(rig.api.log, contains('call 1/1 answered'));
      expect(rig.ring.ringing, isFalse);
      expect(_key('jb-call-talking'), findsOneWidget);
      expect(_text(t, 'jb-call-subtitle'), 'السلام عليكم ورحمة الله وبركاته، معاك مساعد تاكسيستا.');
      expect(_key('jb-call-accept'), findsNothing);
      expect(_key('jb-call-remove'), findsOneWidget);
      expect(_key('jb-call-cancel'), findsOneWidget);
      expect(find.text('كمّل من غيرها'), findsWidgets);
      expect(find.text('ألغي الطلب كامل'), findsWidgets);
      expect(find.descendant(of: _key('jb-call-talking'), matching: find.text('حليب النسيم 1 لتر ×2')), findsOneWidget);
      await t.pump(const Duration(milliseconds: 3100));
      expect(_text(t, 'jb-call-subtitle'), 'بخصوص طلبك من ماركت النصر: حليب النسيم 1 لتر مش موجودة.', reason: 'four clips, one sentence');
      await t.pump(const Duration(milliseconds: 3100));
      expect(_text(t, 'jb-call-subtitle'), 'ما فيش بديل ليها. نكملوا الطلب من غيرها ونرجعولك ثمنها، ولا تلغي الطلب كامل؟');
      expect(rig.mouth.played, isEmpty, reason: 'no clip is recorded yet: nothing to play');

      // he says nothing: the server removes the line, the call leaves with its words
      rig.api.showA = _real('rider_order_case_done_removed_auto');
      JibliLive.poke(1);
      await t.pump();
      await _settle(t, 20);
      expect(find.byType(JibliCallPage), findsNothing);
      expect(find.textContaining('ما رديتش على البطاقة ولا على المكالمة. شلناها من الطلب.', findRichText: true), findsWidgets);
      expect(find.text('تشال'), findsOneWidget, reason: 'the line that left the order');
    });

    testWidgets('a small phone: the real card and a call with five answers fit without overflow, every answer reachable', (t) async {
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      clock(t);
      // the tracking sheet with the store's tiles and the server's longer lines (these overflowed 360×640 and 375×667)
      for (final size in const [Size(360, 640), Size(375, 667), Size(320, 568)]) {
        t.view.physicalSize = size;
        for (final sample in ['rider_order_ready', 'rider_order_case_done_accepted', 'rider_order_timeout']) {
          rig.api.showA = _real(sample);
          await t.pumpWidget(const SizedBox());
          await t.pumpWidget(app(const JibliOrderPage(orderId: 1)));
          await _settle(t);
          expect(t.takeException(), isNull, reason: '$sample on $size');
          expect(_key('jb-store-box'), findsOneWidget);
        }
      }
      await t.pumpWidget(const SizedBox());
      t.view.physicalSize = const Size(320, 568);
      rig.api.showA = _real('rider_order_case_card');
      await t.pumpWidget(app(const JibliOrderPage(orderId: 1)));
      await _settle(t);
      expect(t.takeException(), isNull, reason: 'the order under the card: its details shrink, the action stays on the screen');
      expect(find.byType(JibliMissingSheet), findsOneWidget);
      for (final k in ['jb-miss-accept', 'jb-miss-alt-0', 'jb-miss-alt-1', 'jb-miss-remove', 'jb-miss-cancel']) {
        await t.ensureVisible(_key(k));
        await t.pump();
        expect(t.getRect(_key(k)).bottom, lessThanOrEqualTo(568), reason: k);
      }
      expect(t.takeException(), isNull);

      // the same case once the assistant talks (the real card, moved to `talking` here: the samples have no such call)
      final talking = jsonDecode(_body('rider_order_case_card')) as Map<String, dynamic>;
      for (final c in [talking['data']['missing']['open'], talking['data']['missing']['cases'][0]]) {
        (c as Map)
          ..['status'] = 'talking'
          ..['seconds_left'] = 60;
      }
      await t.pumpWidget(const SizedBox());
      JibliCallWatch.reset();
      rig.api.showA = JibliApi.read(200, jsonEncode(talking));
      await t.pumpWidget(app(const JibliOrderPage(orderId: 1)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(find.byType(JibliCallPage), findsOneWidget);
      for (final k in ['jb-call-accept', 'jb-call-alt-0', 'jb-call-alt-1', 'jb-call-remove', 'jb-call-cancel', 'jb-call-end']) {
        await t.ensureVisible(_key(k));
        await t.pump();
        expect(t.getRect(_key(k)).bottom, lessThanOrEqualTo(568), reason: k);
        expect(t.getRect(_key(k)).top, greaterThanOrEqualTo(0), reason: k);
      }
      expect(t.takeException(), isNull);
      rig.api.callA = _real('rider_order_case_done_removed_auto');
      rig.api.showA = _real('rider_order_case_done_removed_auto');
      await t.tap(_key('jb-call-end'));
      await _settle(t, 8);
      expect(find.byType(JibliCallPage), findsNothing);
    });

    testWidgets('«ألغي الطلب كامل»: the item, the server\'s line, the money back without a made-up amount, never the code', (t) async {
      await show(t, 'rider_order_cancelled_missing');
      expect(find.text('الطلب تلغى'), findsWidgets);
      expect(_text(t, 'jb-status'), 'تونة 160 غرام مش موجودة', reason: 'the header says «الطلب تلغى» once; the card says which item');
      expect(_text(t, 'jb-missed-line'), 'لغيت الطلب.');
      expect(find.text('الطلب تلغى'), findsOneWidget);
      expect(find.descendant(of: _key('jb-money-back'), matching: find.text('رجعتلك فلوسك كاملة للمحفظة.')), findsOneWidget);
      expect(find.textContaining('0 د.ل'), findsNothing, reason: 'a cancelled order holds nothing: `held` 0 is not what came back');
      expect(find.text('missing_item'), findsNothing);
      expect(find.byType(JibliCallPage), findsNothing);
      expect(find.byType(JibliMissingSheet), findsNothing);
    });

    testWidgets('the real pushes land where they should: the card\'s opens its order, the call\'s raises the call, the others only refresh', (t) async {
      _phone(t);
      clock(t);
      rig.api.showA = _real('rider_order_case_card');
      await t.pumpWidget(app(const Scaffold(body: Text('HOME'))));
      // tapped (from the background): the order of the push opens, its card comes up
      JibliCallWatch.opened(_push('jibli_missing'));
      await _settle(t);
      expect(find.byType(JibliOrderPage), findsOneWidget);
      expect(rig.api.log, contains('show 1'));
      expect(_key('jb-missing-1'), findsOneWidget);

      // the open app, on another screen: the call comes up by itself, without the banner
      await t.pumpWidget(const SizedBox());
      JibliCallWatch.reset();
      rig.api.showA = _real('rider_order_case_calling');
      await t.pumpWidget(app(const Scaffold(body: Text('HOME'))));
      expect(JibliCallWatch.pushed(_push('jibli_missing_call')), isTrue);
      await _settle(t);
      expect(find.byType(JibliCallPage), findsOneWidget);
      expect(_text(t, 'jb-call-title'), 'مساعد تاكسيستا');

      // the others keep their banner and open nothing: the order's own screen reads again
      for (final type in ['jibli_missing_done', 'jibli_store_accepted', 'jibli_store_timeout']) {
        expect(JibliCallWatch.pushed(_push(type)), isFalse, reason: type);
      }
      rig.api.callA = _real('rider_order_case_done_removed_auto');
      rig.api.showA = _real('rider_order_case_done_removed_auto');
      await _tap(t, _key('jb-call-decline'));
      await _settle(t, 8);
      expect(find.byType(JibliCallPage), findsNothing);
      expect(find.byType(JibliOrderPage), findsNothing, reason: 'no screen was opened by the other pushes');
    });
  });
}
