import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taxista/functions/functions.dart' show userRequestData;
import 'package:taxista/functions/intercity_api.dart' show IcPlace, IntercityResult;
import 'package:taxista/functions/parcel_api.dart';
import 'package:taxista/jibli/jibli_cart.dart';
import 'package:taxista/jibli/jibli_checkout_page.dart';
import 'package:taxista/jibli/jibli_handoff.dart';
import 'package:taxista/jibli/jibli_home_view.dart';
import 'package:taxista/jibli/jibli_live.dart';
import 'package:taxista/jibli/jibli_models.dart';
import 'package:taxista/jibli/jibli_near_page.dart';
import 'package:taxista/jibli/jibli_order_page.dart';
import 'package:taxista/jibli/jibli_store_page.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation.dart';
import 'package:taxista/pages/onTripPage/home_sheet/home_services.dart';
import 'package:taxista/pages/onTripPage/invoice.dart';
import 'package:taxista/pages/parcels/parcel_page.dart';

import 'jibli_fakes.dart';

const _here = IcPlace(32.35, 15.1, 'شارع طرابلس');

ParcelHome _parcels() => ParcelHome({
      'enabled': true, 'city': 'مصراتة', 'currency': 'LYD',
      'sizes': [
        {'size': 'small', 'base': 5, 'per_km': 0.5},
        {'size': 'medium', 'base': 7, 'per_km': 0.6},
        {'size': 'large', 'base': 10, 'per_km': 0.8},
      ],
    });

JibliHome _home([Map? json]) => JibliHome.of(json ?? homeJson());

JibliStore get _store => _home().stores.first;

Finder _key(String k) => find.byKey(ValueKey(k));

/// a phone-sized screen
void _phone(WidgetTester t) {
  t.view.physicalSize = const Size(1170, 2532);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
}

/// page routes and sheets finish (the search rings never stop, so no pumpAndSettle there)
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

Widget _app(Widget home) => MaterialApp(home: home);

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('the contract', () {
    test('an order reads whole: steps, items, asks, money, the captain, the code', () {
      final o = JibliOrder.of(orderJson(
        status: 'to_rider',
        confirmed: {'amount': 62, 'at': 'x'},
        receipts: [{'id': 4, 'amount': 23.5, 'store_name': 'صيدلية النور', 'photo': 'https://x/r.jpg', 'at': 'x'}],
        held: 96,
        code: '4821',
        asks: [{'id': 7, 'kind': 'item', 'item_id': 35, 'amount': 3, 'note': 'تونة ×3', 'status': 'approved', 'created_at': 'x'}],
      ));
      expect(o.status, 'to_rider');
      expect(o.accepted, isTrue);
      expect(o.canCancel, isFalse);
      expect(o.steps.map((s) => s.state), ['done', 'done', 'now']);
      expect(o.captain!.name, 'سالم');
      expect(o.deliveryCode, '4821');
      expect(o.storeConfirmed, 62);
      expect(o.money.spentTotal, 85.5);
      expect(o.money.held, 96);
      expect(o.openAsks, isEmpty);
      expect(o.counted.length, 4);
      expect(o.requestId, 'req-56');
    });

    test('the home: off hides everything; rules, kinds, stores, the saved basket and the open order', () {
      expect(JibliHome.of(const {'enabled': false}).enabled, isFalse);
      final h = _home(homeJson(saved: {'order_id': 55, 'mode': 'store', 'store_id': 3, 'items_count': 5, 'goods_estimate': 70}, open: {'id': 56, 'status': 'shopping', 'status_label': 'الكابتن في المحل'}));
      expect(h.enabled, isTrue);
      expect(h.rules.goodsCap, 100);
      expect(h.rules.nearRadiusM, 500);
      expect(h.kinds.length, 2);
      expect(h.stores.last.openNow, isFalse);
      expect(h.stores.first.hours, '8:00 - 23:00');
      expect(h.saved!.orderId, 55);
      expect(h.openOrderId, 56);
    });

    test('the quote says if the wallet is enough', () {
      expect(JibliQuote.of(quoteJson()).enough, isTrue);
      final short = JibliQuote.of(quoteJson(balance: 60));
      expect(short.enough, isFalse);
      expect(short.shortBy, 33);
    });

    test('the basket: catalog lines, his own lines (his price or the city\'s), the cap, the body', () {
      final h = _home();
      final cart = JibliCart.of(mode: 'store', store: _store, rules: h.rules);
      addTearDown(JibliCart.forgetAll);
      final c = JibliCatalog.of(catalogJson());
      cart.add(c.items[0]);
      cart.add(c.items[2]);
      cart.add(c.items[2]);
      cart.addLine(JibliLine.free(name: 'حفاضات مقاس 4', estimate: 21, photoId: 'jb/x.jpg', source: 'near'));
      cart.addLine(JibliLine.free(name: 'مناديل'));
      expect(cart.count, 4);
      expect(cart.estimate, 25 + 8 + 21 + 10);
      expect(cart.overCap, isFalse);
      expect(identical(JibliCart.of(mode: 'store', store: _store, rules: h.rules), cart), isTrue, reason: 'the basket stays while the app lives');
      expect(cart.items(), [
        {'item_id': 11, 'qty': 1},
        {'item_id': 13, 'qty': 2},
        {'name': 'حفاضات مقاس 4', 'qty': 1, 'estimate': 21, 'photo_id': 'jb/x.jpg', 'source': 'near'},
        {'name': 'مناديل', 'qty': 1, 'source': 'store'},
      ]);
      cart.addLine(JibliLine.free(name: 'لحم', qty: 2, estimate: 20));
      expect(cart.overCap, isTrue);
      final near = JibliCart.of(mode: 'near', rules: h.rules);
      near.addLine(JibliLine.free(name: 'خبز', source: 'store'));
      expect(near.items().single['source'], 'near', reason: 'in «أي محل قريب» every line is near');
    });

    test('a store with its own goods limit (the parts store 400) uses it, the others the country\'s', () {
      final h = _home();
      addTearDown(JibliCart.forgetAll);
      final parts = JibliStore.of({'id': 77, 'name': 'الرائدة لقطع غيار السيارات', 'goods_cap': 400});
      expect(parts.goodsCap, 400);
      final cart = JibliCart.of(mode: 'store', store: parts, rules: h.rules);
      cart.addLine(JibliLine.free(name: 'بطارية 70 أمبير', estimate: 280));
      expect(cart.cap, 400);
      expect(cart.overCap, isFalse);
      cart.addLine(JibliLine.free(name: 'إطار', estimate: 220));
      expect(cart.overCap, isTrue);
      final grocery = JibliStore.of({'id': 78, 'name': 'سوق منير', 'goods_cap': null});
      expect(grocery.goodsCap, isNull);
      expect(JibliCart.of(mode: 'store', store: grocery, rules: h.rules).cap, h.rules.goodsCap);
    });

    test('Firebase: a new version re-reads, the shown one does not; a «جيب لي» push pokes its order', () async {
      final live = StreamController<Object?>();
      JibliLive.source = (_) => live.stream;
      var reads = 0;
      final sub = JibliLive.watch(56, shown: () => 3, onChange: () => reads++);
      live.add({'v': 3, 'status': 'shopping'});
      live.add(null);
      live.add({'v': 4, 'status': 'shopping'});
      await Future<void>.delayed(Duration.zero);
      expect(reads, 1);
      await sub!.cancel();
      await live.close();
      final before = JibliLive.pokes.value;
      JibliLive.push({'push_type': 'ride_accepted', 'order_id': '56'});
      expect(JibliLive.pokes.value, before);
      JibliLive.push({'push_type': 'jibli_ask', 'type': 'jibli', 'order_id': '56'});
      expect(JibliLive.pokes.value, before + 1);
      expect(JibliLive.lastPoked, 56);
    });

    test('a ride with the server\'s jibli block opens the order screen, never the ride screen or the bill', () {
      addTearDown(() => userRequestData = {});
      userRequestData = {'id': 'req-56', 'jibli': {'order_id': 56, 'status': 'shopping'}};
      expect(JibliRide.orderOf(userRequestData), 56);
      expect(BookingConfirmation().createState(), isA<JibliHandoff<BookingConfirmation>>());
      expect(const Invoice().createState(), isA<JibliHandoff<Invoice>>());
      userRequestData = {'id': 'req-1'};
      expect(JibliRide.orderOf(userRequestData), isNull);
      expect(const Invoice().createState(), isNot(isA<JibliHandoff>()));
    });

    test('the home\'s «توصيل» button carries «جيب لي» where parcels are closed', () {
      final s = HomeServices.build(rtl: true, onRideWithoutDestination: () {}, onSoon: (_) {}, onDelivery: () {}, deliveryName: 'جيب لي');
      final b = s.firstWhere((e) => e.id == 'parcels');
      expect(b.label, 'جيب لي');
      expect(b.soon, isFalse);
    });
  });

  group('screens', () {
    late JibliRig rig;
    setUp(() => rig = JibliRig());
    tearDown(() => rig.dispose());

    testWidgets('«توصيل»: the «وصّل / جيب لي» tabs only where «جيب لي» is open; the tab shows our stores and «أي محل قريب»', (t) async {
      _phone(t);
      Widget page(JibliHome j) => _app(ParcelPage(
            home: _parcels(),
            pick: _here,
            map: (_, __) => const SizedBox.expand(),
            quote: (p, d, s) async => IntercityResult(true, '', {'price': 10, 'km': 3}),
            balance: () => 100,
            jibli: j,
          ));
      await t.pumpWidget(page(JibliHome.off));
      await t.pumpAndSettle();
      expect(_key('tab-jibli'), findsNothing);

      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(page(_home()));
      await t.pumpAndSettle();
      expect(_key('tab-send'), findsOneWidget);
      await t.tap(_key('tab-jibli'));
      await t.pumpAndSettle();
      expect(find.text('ماركت النصر'), findsOneWidget);
      expect(find.text('صيدلية النور'), findsOneWidget);
      expect(find.text('مسكّر توّا'), findsOneWidget);
      expect(_key('mode-near'), findsOneWidget);
      await t.tap(_key('tab-send'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('parcel-request')), findsOneWidget);
    });

    testWidgets('our store: prices «تقريبًا» with the crossed price, «زيد» then the stepper, his own line with a photo, the basket', (t) async {
      _phone(t);
      await t.pumpWidget(_app(JibliStorePage(home: _home(), store: _store, here: _here)));
      await _settle(t);
      expect(rig.api.log, contains('store 3'));
      expect(find.text('أرز 5 كيلو'), findsOneWidget);
      expect(find.textContaining('تقريبًا 25'), findsOneWidget);
      expect(_key('jb-basket'), findsOneWidget);
      expect(t.widget<InkWell>(find.descendant(of: _key('jb-basket'), matching: find.byType(InkWell)).first).onTap, isNull, reason: 'an empty basket goes nowhere');

      await _tap(t, _key('add-11'));
      await _tap(t, _key('add-13'));
      await _tap(t, _key('plus-13'));
      expect(t.widget<Text>(_key('qty-13')).data, '2');
      await _tap(t, _key('minus-13'));
      expect(t.widget<Text>(_key('qty-13')).data, '1');

      // «حاجة مش في القائمة؟»: a name, his price, a photo, from a shop near
      await _tap(t, _key('jb-off-list'));
      await t.enterText(_key('jb-item-name'), 'حفاضات مقاس 4');
      await t.enterText(_key('jb-item-price'), '٢١');
      await _tap(t, _key('jb-item-photo'));
      expect(rig.api.log, contains('photo /tmp/jibli-test-photo.jpg'));
      await _tap(t, _key('jb-src-near'));
      await _tap(t, _key('jb-item-done'));
      expect(find.text('حفاضات مقاس 4'), findsOneWidget);
      final cart = JibliCart.of(mode: 'store', store: _store, rules: _home().rules);
      expect(cart.items().last, {'name': 'حفاضات مقاس 4', 'qty': 1, 'estimate': 21, 'photo_id': 'jb/2026/12/p9.jpg', 'source': 'near'});
      expect(find.textContaining('السلة · 3 أصناف'), findsOneWidget);
      expect(find.textContaining('تقريبًا 50'), findsOneWidget);

      // past the goods cap the basket says so and stops
      cart.addLine(JibliLine.free(name: 'لحم', qty: 3, estimate: 20));
      await _settle(t);
      expect(_key('jb-basket-why'), findsOneWidget);
    });

    testWidgets('«أكّد طلبك»: the hold read from the server, «رصيدك يكفي ✓», one order (one key), then «ندوّروا على كابتن» with a free cancel', (t) async {
      _phone(t);
      final cart = JibliCart.of(mode: 'store', store: _store, rules: _home().rules);
      cart.add(JibliCatalog.of(catalogJson()).items.first);
      await t.pumpWidget(_app(JibliCheckoutPage(home: _home(), cart: cart, here: _here)));
      await _settle(t);
      expect(rig.api.lastQuote, {'mode': 'store', 'store_id': 3, 'drop': {'lat': 32.35, 'lng': 15.1, 'address': 'شارع طرابلس'}, 'items': [{'item_id': 11, 'qty': 1}]});
      expect(_key('jb-hold'), findsOneWidget);
      expect(find.text('رصيدك يكفي ✓'), findsOneWidget);
      expect(find.textContaining('اطلب · نحجزوا 93'), findsOneWidget);

      // the place it goes can change, and the hold is asked again
      await _tap(t, _key('jb-to'));
      expect(rig.chose, ['destination']);
      expect((rig.api.lastQuote!['drop'] as Map)['address'], 'بيتي');

      await t.enterText(_key('jb-note'), 'لو ما فيش جيب أي نوع');
      await _tap(t, _key('jb-order'));
      expect(rig.api.count('order'), 1);
      expect(rig.api.lastOrder!['client_key'], isNotEmpty);
      expect(rig.api.lastOrder!['note'], 'لو ما فيش جيب أي نوع');
      expect(cart.isEmpty, isTrue, reason: 'the basket went with the order');
      expect(find.byType(JibliOrderPage), findsOneWidget);
      expect(find.textContaining('ندوّروا على كابتن'), findsOneWidget);
      expect(find.textContaining('حجزنا 93'), findsOneWidget);
      expect(_key('jb-cancel'), findsOneWidget);

      await _tap(t, _key('jb-cancel'));
      await _tap(t, _key('jb-cancel-yes'));
      expect(rig.api.log, contains('cancel 56'));
      expect(find.text('الطلب تلغى'), findsWidgets);
      expect(find.textContaining('رجعنالك 93'), findsOneWidget);
    });

    testWidgets('a short wallet: «اشحن محفظتك» opens the wallet and asks again; a refusal on the order shows «رصيدك ما يكفيش»', (t) async {
      _phone(t);
      rig.api.quoteA = ok(quoteJson(balance: 60));
      final cart = JibliCart.of(mode: 'store', store: _store, rules: _home().rules);
      cart.add(JibliCatalog.of(catalogJson()).items.first);
      await t.pumpWidget(_app(JibliCheckoutPage(home: _home(), cart: cart, here: _here)));
      await _settle(t);
      expect(find.text('ما يكفيش'), findsOneWidget);
      expect(_key('jb-order'), findsNothing);
      await _tap(t, _key('jb-topup-main'));
      expect(rig.opened, ['wallet']);
      expect(rig.api.count('quote'), 2);

      // the wallet looked enough, but the server says no when ordering (the money moved meanwhile)
      rig.api.quoteA = ok(quoteJson());
      rig.api.orderA = no('low_balance', 'رصيدك ما يكفيش', {'short_by': 33, 'hold': 93, 'balance': 60, 'currency': 'LYD'});
      await t.drag(find.byType(ListView).first, const Offset(0, 400));
      await _settle(t, 8);
      await _tap(t, _key('jb-order'));
      expect(find.textContaining('الطلب يحتاج 93'), findsOneWidget);
      final first = rig.api.keys.single;
      await _tap(t, _key('jb-topup'));
      expect(rig.opened, ['wallet', 'wallet']);
      rig.api.orderA = ok(orderJson());
      await _tap(t, _key('jb-order'));
      expect(rig.api.keys.last, isNot(first), reason: 'a refused order is a new order next time');
    });

    testWidgets('«أي محل قريب»: nothing goes before the point; the point, the drop and his lines go to the hold', (t) async {
      _phone(t);
      await t.pumpWidget(_app(JibliNearPage(home: _home(), here: _here)));
      await _settle(t);
      expect(find.textContaining('500 م'), findsWidgets);
      await _tap(t, _key('jb-near-add'));
      await t.enterText(_key('jb-item-name'), 'خبز تنور');
      await _tap(t, _key('jb-item-done'));
      expect(find.text('حدد وين يشري الكابتن فوق.'), findsOneWidget);
      await _tap(t, _key('jb-from'));
      expect(rig.chose, ['pickup']);
      expect(_key('jb-basket-why'), findsNothing);
      await _tap(t, _key('jb-basket'));
      expect(find.byType(JibliCheckoutPage), findsOneWidget);
      expect(rig.api.lastQuote!['mode'], 'near');
      expect(rig.api.lastQuote!['point'], {'lat': 32.36, 'lng': 15.11, 'address': 'سوق الجمعة'});
      expect((rig.api.lastQuote!['drop'] as Map)['address'], 'بيتي');
      expect(rig.api.lastQuote!['items'], [{'name': 'خبز تنور', 'qty': 1, 'source': 'near'}]);
    });

    testWidgets('after a captain accepts: no cancel anywhere, «تواصل مع الدعم» sends the order then opens the chat; chat and call', (t) async {
      _phone(t);
      rig.api.showA = ok(orderJson(status: 'to_store', version: 2));
      await t.pumpWidget(_app(const JibliOrderPage(orderId: 56)));
      await _settle(t);
      expect(find.textContaining('الكابتن سالم قبل طلبك'), findsOneWidget);
      expect(_key('jb-cancel'), findsNothing);
      expect(find.textContaining('ألغي'), findsNothing);
      await _tap(t, _key('jb-support'));
      expect(rig.api.log, contains('support jibli 56'));
      expect(rig.opened, ['support-chat']);
      await _tap(t, _key('jb-chat'));
      await _tap(t, _key('jb-call'));
      expect(rig.opened, ['support-chat', 'chat req-56', 'call req-56']);
    });

    testWidgets('in the store: what he found live, the captain\'s ask in one tap, a short wallet on «موافق» shows the sheet', (t) async {
      _phone(t);
      final ask = {'id': 7, 'kind': 'item', 'item_id': 35, 'amount': 3, 'note': 'تونة ×3', 'status': 'asked', 'created_at': 'x'};
      final items = [
        ...(orderJson()['items'] as List).cast<Map<String, Object?>>(),
        {'id': 35, 'name': 'تونة', 'qty': 3, 'unit_estimate': 5, 'estimate': 15, 'photo': '', 'source': 'store', 'state': 'found', 'approval': 'asked', 'added_by': 'captain'},
      ];
      rig.api.showA = ok(orderJson(status: 'shopping', version: 4, items: items, asks: [ask], confirmed: {'amount': 62, 'at': 'x'}));
      await t.pumpWidget(_app(const JibliOrderPage(orderId: 56)));
      await _settle(t);
      expect(find.text('لقى 2 من 4'), findsOneWidget, reason: 'the server counts what was found');
      expect(find.textContaining('الكابتن زاد صنف: تونة ×3'), findsOneWidget);
      expect(find.textContaining('فوق المحجوز بـ 3'), findsOneWidget);
      expect(find.textContaining('أكّد: 62'), findsOneWidget);
      expect(find.text('يستنى موافقتك'), findsOneWidget);
      expect(_key('jb-cancel'), findsNothing);

      rig.api.askA = no('low_balance', 'رصيدك ما يكفيش', {'short_by': 2, 'hold': 3, 'balance': 1, 'currency': 'LYD'});
      await _tap(t, _key('jb-approve-7'));
      expect(rig.api.log, contains('approve 56/7'));
      expect(find.text('رصيدك ما يكفيش'), findsOneWidget);
      expect(_key('jb-reduce'), findsNothing, reason: 'an ask has nothing to reduce');
      await _tap(t, _key('jb-topup'));
      expect(rig.opened, ['wallet']);

      rig.api.askA = ok(orderJson(status: 'shopping', version: 5, held: 96, items: items.map((i) => i['id'] == 35 ? {...i, 'approval': 'ok'} : i).toList(), asks: [{...ask, 'status': 'approved'}]));
      await _tap(t, _key('jb-approve-7'));
      expect(_key('jb-ask-7'), findsNothing);
      expect(find.textContaining('96'), findsWidgets);
    });

    testWidgets('a new version on Firebase or a push re-reads the order; then the code, the bill and the stars', (t) async {
      _phone(t);
      rig.api.showA = ok(orderJson(status: 'to_store', version: 2));
      await t.pumpWidget(_app(const JibliOrderPage(orderId: 56)));
      await _settle(t);
      final reads = rig.api.count('show');
      rig.live.add({'v': 2});
      await _settle(t);
      expect(rig.api.count('show'), reads, reason: 'the shown version is not read again');

      rig.api.showA = ok(orderJson(status: 'to_rider', version: 6, code: '4821', confirmed: {'amount': 62, 'at': 'x'}, receipts: [{'id': 4, 'amount': 23.5, 'store_name': 'صيدلية النور', 'photo': '', 'at': 'x'}], held: 96));
      rig.live.add({'v': 6});
      await _settle(t);
      expect(rig.api.count('show'), reads + 1);
      expect(_key('jb-delivery-code'), findsOneWidget);
      expect(find.textContaining('من غير الكود ما يقدرش يسلّم'), findsOneWidget);
      expect(_key('jb-cancel'), findsNothing);

      rig.api.showA = ok(orderJson(status: 'delivered', version: 9, confirmed: {'amount': 62, 'at': 'x'}, receipts: [{'id': 4, 'amount': 23.5, 'store_name': 'صيدلية النور', 'photo': 'https://x/r.jpg', 'at': 'x'}], held: 96, fin: {'goods': 85.5, 'fare': 9, 'paid': 94.5, 'returned': 1.5}));
      JibliLive.push({'type': 'jibli', 'push_type': 'jibli_delivered', 'order_id': '56'});
      await _settle(t);
      expect(find.text('وصلت أغراضك ✓'), findsOneWidget);
      expect(t.widget<Text>(_key('jb-paid')).data, contains('94.50'));
      expect(find.textContaining('رجعلك 1.50'), findsOneWidget);
      expect(rig.opened, contains('sync'), reason: 'the app\'s own ride follows the end');
      await _tap(t, _key('jb-star-5'));
      expect(rig.api.log, contains('rate req-56 5'));
      expect(rig.opened, contains('rated req-56'));
      await _tap(t, _key('jb-home'));
      expect(find.text('HOME'), findsOneWidget);
    });

    testWidgets('no captain: «ما لقيناش كابتن متاح توّا», the money back, «جرّب تاني» books the same basket again', (t) async {
      _phone(t);
      rig.api.showA = ok(orderJson(status: 'expired', version: 3));
      await t.pumpWidget(_app(const JibliOrderPage(orderId: 56)));
      await _settle(t);
      expect(find.text('ما لقيناش كابتن متاح توّا'), findsOneWidget);
      expect(find.textContaining('93'), findsWidgets);
      expect(_key('jb-keep'), findsOneWidget);
      rig.api.retryA = ok({...orderJson(id: 57, version: 1), 'dropped_items': ['بيض طبق 30']});
      rig.api.showA = ok(orderJson(id: 57, version: 1));
      await _tap(t, _key('jb-retry'));
      expect(rig.api.log, contains('retry 56'));
      expect(find.textContaining('ندوّروا على كابتن'), findsOneWidget);
      expect(find.textContaining('بيض طبق 30'), findsOneWidget);
      expect(rig.api.log.where((l) => l.startsWith('show 56')).length, 1, reason: 'the screen follows the new order, not the old one');
      rig.live.add({'v': 2});
      await _settle(t);
      expect(rig.api.log.last, 'show 57');
    });

    testWidgets('the hub: an order under way opens; a saved basket retries with one tap', (t) async {
      _phone(t);
      rig.api.homeA = ok(homeJson(saved: {'order_id': 55, 'mode': 'store', 'store_id': 3, 'items_count': 5, 'goods_estimate': 70}));
      await t.pumpWidget(_app(JibliHomeView(home: JibliHome.of(homeJson(saved: {'order_id': 55, 'mode': 'store', 'store_id': 3, 'items_count': 5, 'goods_estimate': 70})), here: _here)));
      await t.pumpAndSettle();
      expect(find.text('سلتك محفوظة'), findsOneWidget);
      await _tap(t, _key('jb-saved-retry'));
      expect(rig.api.log, contains('retry 55'));
      expect(find.byType(JibliOrderPage), findsOneWidget);

      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(_app(JibliHomeView(home: JibliHome.of(homeJson(open: {'id': 56, 'status': 'shopping', 'status_label': 'الكابتن في المحل'})), here: _here)));
      await _settle(t);
      expect(find.text('طلبك ماشي توّا'), findsOneWidget);
      expect(_key('jb-saved'), findsNothing);
      await _tap(t, _key('jb-open-order'));
      expect(find.byType(JibliOrderPage), findsOneWidget);
    });
  });
}
