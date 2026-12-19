import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taxista/jibli/jibli_add.dart';
import 'package:taxista/jibli/jibli_models.dart';
import 'package:taxista/jibli/jibli_order_page.dart';
import 'package:taxista/jibli/jibli_ui.dart';

import 'jibli_fakes.dart';

Finder _key(String k) => find.byKey(ValueKey(k));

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

JibliOrder _order({String status = 'to_store', String pay = 'wallet', Map? add, List<Map<String, Object?>> additions = const []}) =>
    JibliOrder.of(orderJson(status: status, pay: pay, add: add ?? addJson(), additions: additions));

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    JibliAdditionCard.seen.clear();
  });

  group('«زيد حاجة»: the order and its words', () {
    test('the button only while searching or on the way to the store, and only when the server says so', () {
      expect(_order(status: 'searching').canAdd, isTrue);
      expect(_order().canAdd, isTrue);
      expect(_order(status: 'shopping').canAdd, isFalse, reason: 'at the store he talks to the captain');
      expect(_order(add: addJson(can: false, code: 'addition_waiting')).canAdd, isFalse);
      expect(JibliOrder.of(orderJson(status: 'to_store')).canAdd, isFalse, reason: 'an older server sends no «add»');

      final o = _order(add: addJson(room: 75, linesLeft: 8), additions: [additionJson(status: 'accepted'), additionJson(id: 10)]);
      expect(o.add!.room, 75);
      expect(o.add!.linesLeft, 8);
      expect(o.add!.waitStore, isTrue);
      expect(o.waitingAddition!.id, 10);
      expect(o.additions.first.items.length, 2);
    });

    test('a line still waiting for the store is not counted in the basket', () {
      final o = JibliOrder.of(orderJson(items: [
        {'id': 31, 'name': 'أرز 5 كيلو', 'qty': 1, 'estimate': 25, 'state': 'found', 'approval': 'ok'},
        {'id': 77, 'name': 'بيض طبق 30', 'qty': 1, 'estimate': 12, 'state': 'waiting', 'approval': 'pending', 'addition_id': 9},
      ]));
      expect(o.counted.map((i) => i.name), ['أرز 5 كيلو']);
    });

    test('the words of the board: the button, the hold, the short wallet, the limits', () {
      expect(JibliAddWords.button(2, 19, 'LYD'), 'زيد صنفين · تقريبًا 19 د.ل');
      expect(JibliAddWords.button(1, 18, 'LYD'), 'زيد صنف واحد · تقريبًا 18 د.ل');
      expect(JibliAddWords.button(3, 30, 'LYD'), 'زيد 3 أصناف · تقريبًا 30 د.ل');

      final q = JibliAddQuote.of(addQuoteJson());
      expect(JibliAddWords.hold(q), 'نحجزوا 22.80 د.ل زيادة (19 + 20%)');
      const short = JibliAddQuote(goodsAdded: 19, reserve: 3.8, hold: 22.8, balance: 16, shortBy: 6.8);
      expect(JibliAddWords.short(short), 'الزيادة تحتاج 22.80 د.ل (19 + 20%) وعندك 16 د.ل. ناقصك 6.80 د.ل.');

      expect(JibliAddWords.limit(_order(pay: 'cash')), 'الكاش لين 100 د.ل بضاعة');
      expect(JibliAddWords.limit(_order()), 'حد الطلب 100 د.ل بضاعة');
      expect(JibliAddWords.until(_order()), 'لين ما يوصل الكابتن سالم للمحل');
      expect(JibliAddWords.until(_order(status: 'searching')), 'قبل ما يقبل كابتن: تدخل للطلب على طول');

      final cash = _order(pay: 'cash', add: addJson(room: 30));
      expect(JibliAddWords.over(cash, 38), 'بعد الزيادة تولي 108 د.ل. نقّص 8 د.ل باش تكمّل كاش.');
    });

    test('the store\'s answer on the order screen', () {
      final o = _order();
      expect(JibliAddWords.card(o, JibliAddition.of(additionJson()))!.$1, 'زدت صنفين · نستنوا رد المحل');

      final all = JibliAddWords.card(
          o,
          JibliAddition.of(additionJson(status: 'accepted', items: [
            {'id': 77, 'name': 'بيض طبق 30', 'qty': 1, 'estimate': 12, 'answer': 'found'},
            {'id': 78, 'name': 'فيتامين سي', 'qty': 1, 'estimate': 7, 'answer': 'found'},
          ])))!;
      expect(all.$1, 'المحل وافق');
      expect(all.$3, JbTone.green);

      final part = JibliAddWords.card(
          o,
          JibliAddition.of(additionJson(status: 'accepted', items: [
            {'id': 77, 'name': 'فيتامين سي', 'qty': 1, 'estimate': 12, 'answer': 'found'},
            {'id': 78, 'name': 'معقّم يدين 250 مل', 'qty': 1, 'estimate': 7, 'answer': 'missing'},
          ])))!;
      expect(part.$1, 'المحل رفض صنف');
      expect(part.$2, 'معقّم يدين 250 مل مش موجود. شلناه، وما انحسب عليك. فيتامين سي تزاد عادي.');

      expect(JibliAddWords.card(o, JibliAddition.of(additionJson(status: 'unanswered')))!.$2,
          'زدناها للقائمة، والكابتن يشوف بروحه في المحل. اللي ما يلقاهش ما تدفعهش.');
      expect(JibliAddWords.card(o, JibliAddition.of(additionJson(status: 'refused', released: 22.8)))!.$2, contains('رجعنالك 22.80 د.ل'));
      expect(JibliAddWords.card(o, JibliAddition.of(additionJson(status: 'void'))), isNull);
      expect(JibliAddWords.problem(no('at_store', 'x')), startsWith('ما عادش تقدر تزيد'));
      expect(JibliAddWords.to('صيدلية العاصمة'), 'لصيدلية العاصمة');
      expect(JibliAddWords.to('الرائدة'), 'للرائدة');
    });
  });

  group('«زيد حاجة» on the screen', () {
    late JibliRig rig;
    setUp(() => rig = JibliRig());
    tearDown(() => rig.dispose());

    Future<void> open(WidgetTester t, Map<String, Object?> order) async {
      _phone(t);
      rig.api.showA = ok(order);
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(const MaterialApp(home: JibliOrderPage(orderId: 56)));
      await _settle(t);
    }

    testWidgets('on the way to the store: pick from the same store, «طلبك بعد الزيادة», then the store\'s 3 minutes', (t) async {
      await open(t, orderJson(status: 'to_store', add: addJson()));
      expect(_key('jb-add'), findsOneWidget);

      await _tap(t, _key('jb-add'));
      expect(find.text('زيد من ماركت النصر'), findsOneWidget);
      expect(find.text('لين ما يوصل الكابتن سالم للمحل'), findsOneWidget);
      expect(find.text('حد الطلب 100 د.ل بضاعة'), findsOneWidget);
      expect(find.text('باقيلك 75 د.ل'), findsOneWidget);
      expect(rig.api.log, contains('store 3'));

      await _tap(t, _key('jb-add-plus-14'));
      await _tap(t, _key('jb-add-plus-13'));
      expect(find.text('زيد صنفين · تقريبًا 22 د.ل'), findsOneWidget);
      expect(find.text('باقيلك 53 د.ل'), findsOneWidget);

      await _tap(t, _key('jb-add-next'));
      expect(rig.api.lastAddItems, [
        {'item_id': 14, 'qty': 1},
        {'item_id': 13, 'qty': 1},
      ]);
      expect(_key('jb-add-summary'), findsOneWidget);
      expect(find.text('طلبك بعد الزيادة'), findsOneWidget);
      expect(find.text('توصيل وخدمة (ما تتبدّلش)'), findsOneWidget);
      expect(find.text('نحجزوا 22.80 د.ل زيادة (19 + 20%)'), findsOneWidget);
      expect(find.textContaining('نبعتوها لماركت النصر تأكّد إنها موجودة'), findsOneWidget);

      await _tap(t, _key('jb-add-send'));
      expect(rig.api.count('add 56'), 1);
      expect(rig.api.keys.single, isNotEmpty);
      expect(_key('jb-add-summary'), findsNothing);
      expect(_key('jb-addition-waiting'), findsOneWidget);
      expect(find.text('زدت صنفين · نستنوا رد المحل'), findsOneWidget);
      expect(_key('jb-addition-clock'), findsOneWidget);
      expect(_key('jb-add'), findsNothing, reason: 'one addition at a time');
    });

    testWidgets('cash: the limit, what he pays at the door, and over the limit he cannot go on', (t) async {
      rig.api.addQuoteA = ok(addQuoteJson(pay: 'cash'));
      await open(t, orderJson(status: 'searching', pay: 'cash', add: addJson(room: 20)));
      await _tap(t, _key('jb-add'));
      expect(find.text('الكاش لين 100 د.ل بضاعة'), findsOneWidget);
      expect(find.text('قبل ما يقبل كابتن: تدخل للطلب على طول'), findsOneWidget);

      await _tap(t, _key('jb-add-plus-11'));
      expect(_key('jb-add-over'), findsOneWidget);
      expect(find.text('بعد الزيادة تولي 95 د.ل. نقّص 5 د.ل باش تكمّل كاش.'), findsOneWidget);
      await _tap(t, _key('jb-add-next'));
      expect(rig.api.count('add-quote'), 0);

      await _tap(t, _key('jb-add-less-11'));
      await _tap(t, _key('jb-add-plus-14'));
      await _tap(t, _key('jb-add-next'));
      expect(find.text('تدفع كاش عند الباب (تقريبًا)'), findsOneWidget);
      expect(find.text('98 د.ل'), findsOneWidget);
    });

    testWidgets('a short wallet: «رصيدك ما يكفيش للزيادة» with its numbers, and nothing is sent', (t) async {
      rig.api.addQuoteA = ok({...addQuoteJson(shortBy: 6.8), 'balance': 16});
      await open(t, orderJson(status: 'to_store', add: addJson()));
      await _tap(t, _key('jb-add'));
      await _tap(t, _key('jb-add-plus-14'));
      await _tap(t, _key('jb-add-next'));
      expect(find.text('رصيدك ما يكفيش للزيادة'), findsOneWidget);
      expect(find.text('الزيادة تحتاج 22.80 د.ل (19 + 20%) وعندك 16 د.ل. ناقصك 6.80 د.ل.'), findsOneWidget);
      expect(find.text('نقّص'), findsOneWidget);
      expect(rig.api.count('add 56'), 0);
    });

    testWidgets('at the store: no button; the cancel reason «نبي نزيد حاجات» opens «زيد حاجة» while searching', (t) async {
      await open(t, orderJson(status: 'shopping', add: addJson()));
      expect(_key('jb-add'), findsNothing);

      await open(t, orderJson(status: 'searching', add: addJson()));
      await _tap(t, _key('jb-cancel'));
      await _tap(t, _key('cancel-reason-add'));
      expect(_key('jb-add-instead'), findsOneWidget);
      await _tap(t, _key('jb-add-from-cancel'));
      expect(find.text('زيد من ماركت النصر'), findsOneWidget);
      expect(rig.api.lastCancelReason, isNull);
    });

    testWidgets('the store\'s answer: one line missing, «خلّي الكابتن يشوف بديل», and «تمام» puts it away', (t) async {
      await open(
          t,
          orderJson(status: 'to_store', add: addJson(), additions: [
            additionJson(status: 'accepted', items: [
              {'id': 77, 'name': 'فيتامين سي', 'qty': 1, 'estimate': 12, 'answer': 'found'},
              {'id': 78, 'name': 'معقّم يدين 250 مل', 'qty': 1, 'estimate': 7, 'answer': 'missing'},
            ]),
          ]));
      expect(_key('jb-addition-accepted'), findsOneWidget);
      expect(find.text('المحل رفض صنف'), findsOneWidget);
      expect(_key('jb-addition-chat'), findsOneWidget);

      await _tap(t, _key('jb-addition-ok'));
      expect(_key('jb-addition-accepted'), findsNothing);
      expect(_key('jb-add'), findsOneWidget, reason: 'a second addition is still allowed');
    });
  });
}
