import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taxista/functions/functions.dart' as app;
import 'package:taxista/pages/onTripPage/booking_confirmation.dart';
import 'package:taxista/pages/onTripPage/invoice_receipt.dart';
import 'package:taxista/pages/onTripPage/map_page.dart' show addressList, choosenTransportType;
import 'package:taxista/passengers/passenger_count.dart';
import 'package:taxista/passengers/passengers_ask_card.dart';

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(utf8.encode(jsonEncode(body)), status,
    headers: {'content-type': 'application/json; charset=utf-8'});

/// the server's answer for a service: the plain price 11, the 4th passenger +2
Map<String, dynamic> quote({int chosen = 1, int max = 4, int included = 3, double fee = 2, String id = 'economy'}) {
  final extra = chosen > included ? (chosen - included) * fee : 0.0;
  return {
    'zone_type_id': id,
    'name': 'تاكسيستا اقتصادي',
    'currency': 'LYD',
    'total': 11 + extra,
    'passengers': {'max': max, 'included': included, 'fee': fee, 'chosen': chosen, 'fee_now': extra},
  };
}

Widget host(Widget child) =>
    MaterialApp(home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: Center(child: SizedBox(width: 380, child: child)))));

String noteOn(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('passengers-note'))).data!;

String countOn(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('passengers-count'))).data!;

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() {
    PassengerCount.reset();
    PassengerCount.reprice = () async {};
    // this phone already read the one-time note (its own test below starts from a new phone)
    SharedPreferences.setMockInitialValues({PassengerNote.key: true});
    PassengerNote.resetForTest();
  });

  test('a service without «عدد الركاب»: an old server, junk, a city where it is off', () {
    for (final raw in [null, 'x', 4, const <String, dynamic>{}, {'max': 1, 'included': 1}, {'max': 'abc', 'included': 3}, {'max': 4}]) {
      expect(PassengerOffer.of({'passengers': raw}), isNull, reason: '$raw');
    }
    expect(PassengerOffer.of(null), isNull);
    expect(PassengerOffer.of({'name': 'موتوسيكل'}), isNull);
    final offer = PassengerOffer.of(quote())!;
    expect([offer.max, offer.included, offer.fee, offer.chosen, offer.feeNow], [4, 3, 2.0, 1, 0.0]);
    expect([for (var n = 1; n <= 5; n++) offer.feeFor(n)], [0, 0, 0, 2, 2], reason: 'never above the max');
  });

  test('the words come from the server numbers', () {
    expect(PassengerOffer.of(quote())!.note('LYD'), 'حتى 3 أنفار بنفس السعر · النفر الرابع \u2066+2\u2069 د.ل');
    expect(PassengerOffer.of(quote(max: 6, included: 2, fee: 1.5))!.note('EGP'), 'حتى نفرين بنفس السعر · كل نفر زيادة \u2066+1.50\u2069 ج.م');
    expect(PassengerOffer.of(quote(max: 4, included: 4))!.note('LYD'), 'حتى 4 أنفار بنفس السعر');
    expect(PassengerOffer.of(quote(fee: 0))!.note('LYD'), 'حتى 4 أنفار بنفس السعر');
    expect(PassengerOffer.of(quote(chosen: 4))!.paidNote(4, 'LYD'), 'النفر الرابع \u2066+2\u2069 د.ل، محسوبة في السعر');
    expect([for (final n in [1, 2, 3, 4, 11]) PassengerWords.count(n)], ['نفر واحد', 'نفرين', '3 أنفار', '4 أنفار', '11 نفر']);
  });

  testWidgets('the row: 1 by default, + up to the max, the price asked again only when it changes', (tester) async {
    var service = quote();
    var asked = <int>[];
    PassengerCount.reprice = () async {
      asked.add(PassengerCount.chosen.value);
      service = quote(chosen: PassengerCount.chosen.value);
    };
    await tester.pumpWidget(host(PassengerCountRow(service: () => service)));
    expect(find.text('عدد الأنفار'), findsOneWidget);
    expect(countOn(tester), '1');
    expect(noteOn(tester), 'حتى 3 أنفار بنفس السعر · النفر الرابع \u2066+2\u2069 د.ل');

    // − does nothing at one
    await tester.tap(find.byKey(const ValueKey('passengers-minus')));
    await tester.pump();
    expect(countOn(tester), '1');

    await tester.tap(find.byKey(const ValueKey('passengers-plus')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('passengers-plus')));
    await tester.pump();
    expect(countOn(tester), '3');
    expect(asked, isEmpty, reason: 'up to 3 the price is the same: no new quote');

    await tester.tap(find.byKey(const ValueKey('passengers-plus')));
    await tester.pumpAndSettle();
    expect(countOn(tester), '4');
    expect(asked, [4], reason: 'the 4th pays: the server prices it');
    expect(service['total'], 13);
    expect(noteOn(tester), 'النفر الرابع \u2066+2\u2069 د.ل، محسوبة في السعر');

    // + does nothing at the max
    await tester.tap(find.byKey(const ValueKey('passengers-plus')));
    await tester.pumpAndSettle();
    expect(countOn(tester), '4');
    expect(asked, [4]);

    await tester.tap(find.byKey(const ValueKey('passengers-minus')));
    await tester.pumpAndSettle();
    expect(countOn(tester), '3');
    expect(asked, [4, 3], reason: 'back to 3: the plain price is asked again');
    expect(service['total'], 11);
  });

  testWidgets('the new price never arrives: the count goes back, and he is told', (tester) async {
    var service = quote();
    PassengerCount.chosen.value = 3;
    PassengerCount.reprice = () async => throw Exception('no network');
    await tester.pumpWidget(host(PassengerCountRow(service: () => service)));
    await tester.tap(find.byKey(const ValueKey('passengers-plus')));
    await tester.pumpAndSettle();
    expect(countOn(tester), '3', reason: 'the price on the screen is still the one for 3');
    expect(noteOn(tester), 'السعر ما تحدّثش، عاود جرّب');
    expect(PassengerCount.forBooking(service), 3);

    // the next tap works again
    PassengerCount.reprice = () async => service = quote(chosen: PassengerCount.chosen.value);
    await tester.tap(find.byKey(const ValueKey('passengers-plus')));
    await tester.pumpAndSettle();
    expect(countOn(tester), '4');
    expect(PassengerCount.failed.value, isFalse);
  });

  testWidgets('nothing on a service that has no «عدد الركاب»; a smaller service shows its own max', (tester) async {
    Map<String, dynamic> service = {'zone_type_id': 'moto', 'name': 'موتوسيكل', 'total': 5};
    await tester.pumpWidget(host(PassengerCountRow(service: () => service)));
    expect(find.byKey(const ValueKey('passengers-row')), findsNothing);

    PassengerCount.chosen.value = 4;
    service = quote(max: 3, included: 3);
    await tester.pumpWidget(host(PassengerCountRow(service: () => service)));
    expect(countOn(tester), '3');
    expect(PassengerCount.forBooking(service), 3);
  });

  test('the booking carries the count, only where the service offers it', () {
    Map<String, dynamic> ride() => {'pick_lat': 32.37, 'pick_lng': 15.09, 'drop_lat': 32.39, 'drop_lng': 15.11, 'vehicle_type': 'economy'};

    // an old server or a service without it: the body is the one of today
    final plain = ride();
    PassengerCount.addTo(plain, {'zone_type_id': 'economy', 'total': 11});
    expect(plain.containsKey('passengers'), isFalse);

    // one passenger is said too (the rider saw the row)
    final one = ride();
    PassengerCount.addTo(one, quote());
    expect(one['passengers'], 1);

    PassengerCount.chosen.value = 4;
    final four = ride();
    PassengerCount.addTo(four, quote(chosen: 4));
    expect(four['passengers'], 4);

    // «مفاوضة» and a fixed price build the same body: a fresh quote is asked for the same count
    expect(immediateOfferQuoteInput(four)['passengers'], 4);
    expect(immediateOfferQuoteInput(one).containsKey('passengers'), isFalse);

    // a price on the screen without the fee never books a count that pays it
    final stale = ride();
    PassengerCount.addTo(stale, quote(chosen: 1));
    expect(stale['passengers'], 3);

    // never a rental, a trip between cities, a delivery, an open ride, or over a count already there
    for (final extra in [
      {'rental_pack_id': 7},
      {'is_out_station': true},
      {'goods_type_id': '3'},
      {'passengers': 2},
    ]) {
      final body = {...ride(), ...extra};
      PassengerCount.addTo(body, quote(chosen: 4));
      expect(body['passengers'], extra['passengers'], reason: '$extra');
    }
    final open = {'pick_lat': 32.37, 'pick_lng': 15.09, 'vehicle_type': 'economy'};
    PassengerCount.addTo(open, quote(chosen: 4));
    expect(open.containsKey('passengers'), isFalse);

    // the same for a body already encoded
    expect(jsonDecode(PassengerCount.withCount(jsonEncode(ride()), quote(chosen: 4)))['passengers'], 4);
    expect(PassengerCount.withCount(jsonEncode(ride()), {'total': 11}), jsonEncode(ride()));
    expect(PassengerCount.withCount('not json', quote(chosen: 4)), 'not json');
  });

  group('against a mocked server', () {
    late List<http.Request> requests;

    setUp(() {
      requests = [];
      app.bearerToken = [app.BearerClass(type: 'Bearer', token: 'test-token')];
      app.languageDirection = 'rtl';
      app.choosenLanguage = 'ar';
      choosenTransportType = 0;
      promoCode = '';
      addCoupon = false;
      app.dropStopList.clear();
      addressList
        ..clear()
        ..add(app.AddressList(id: '1', type: 'pickup', pickup: true, address: 'الركوب', latlng: const LatLng(32.37, 15.09)))
        ..add(app.AddressList(id: '2', type: 'drop', pickup: false, address: 'الوجهة', latlng: const LatLng(32.39, 15.11)));
      app.etaDetails = [quote(), {'zone_type_id': 'moto', 'name': 'موتوسيكل', 'total': 5}];
      choosenVehicle = 0;
    });

    tearDown(() {
      app.etaDetails = [];
      addressList.clear();
      choosenVehicle = null;
    });

    test('the quote request says the count, and the chosen service gets the price for it', () async {
      await http.runWithClient(() async {
        // one passenger: the request of an app without the feature
        await app.refreshEtaPrices();
        expect(jsonDecode(requests.single.body).containsKey('passengers'), isFalse);

        PassengerCount.chosen.value = 4;
        await app.refreshEtaPrices();
        expect(requests.last.url.path, endsWith('api/v1/request/eta'));
        expect(jsonDecode(requests.last.body)['passengers'], 4);
        expect(app.etaDetails[0]['total'], 13);
        expect(app.etaDetails[0]['passengers']['fee_now'], 2);
        expect(choosenVehicle, 0, reason: 'the chosen service stays chosen');

        // a coupon already accepted stays on the prices asked again
        expect(jsonDecode(requests.last.body).containsKey('promo_code'), isFalse);
        promoKey.text = 'EID10';
        promoStatus = 1;
        await app.refreshEtaPrices();
        expect(jsonDecode(requests.last.body)['promo_code'], 'EID10');
        expect(jsonDecode(requests.last.body)['passengers'], 4);
        promoStatus = null;
        promoKey.text = '';

        // a delivery never says it
        choosenTransportType = 1;
        await app.refreshEtaPrices();
        expect(jsonDecode(requests.last.body).containsKey('passengers'), isFalse);
      }, () => MockClient((request) async {
            requests.add(request);
            final asked = jsonDecode(request.body)['passengers'];
            return _json({
              'data': [quote(chosen: asked is int ? asked : 1), {'zone_type_id': 'moto', 'name': 'موتوسيكل', 'total': 5}],
            });
          }));
    });

    test('a ride for later carries the count in its request body', () async {
      PassengerCount.chosen.value = 4;
      app.etaDetails[0] = quote(chosen: 4);
      final body = jsonEncode({
        'pick_lat': 32.37,
        'pick_lng': 15.09,
        'drop_lat': 32.39,
        'drop_lng': 15.11,
        'vehicle_type': 'economy',
        'is_later': true,
        'request_eta_amount': 13,
      });
      await http.runWithClient(() async {
        await app.createRequestLater(body, 'api/v1/request/create');
        expect(requests.single.url.path, endsWith('api/v1/request/create'));
        expect(jsonDecode(requests.single.body)['passengers'], 4);
        expect(jsonDecode(requests.single.body)['request_eta_amount'], 13);

        // the motorcycle chosen: nothing is added
        choosenVehicle = 1;
        await app.createRequestLater(body, 'api/v1/request/create');
        expect(jsonDecode(requests.last.body).containsKey('passengers'), isFalse);
      }, () => MockClient((request) async {
            requests.add(request);
            return _json({'success': false, 'message': 'test stop'}, 422);
          }));
    });
  });

  test('on the ride: «👥 4 أنفار · +2 د.ل», nothing under two', () {
    expect(PassengerChip.words({'passengers': null, 'passengers_fee': 0}), isNull);
    expect(PassengerChip.words({'passengers': 1, 'passengers_fee': 0}), isNull);
    expect(PassengerChip.words({}), isNull, reason: 'an old server');
    expect(PassengerChip.words({'passengers': 3, 'passengers_fee': 0}), '👥 3 أنفار');
    expect(PassengerChip.words({'passengers': 2, 'passengers_fee': '0.00'}), '👥 نفرين');
    expect(PassengerChip.words({'passengers': 4, 'passengers_fee': 2, 'requested_currency_symbol': 'LYD'}), '👥 4 أنفار · \u2066+2\u2069 د.ل');
  });

  testWidgets('the chip shows on a ride of four and hides on a ride of one', (tester) async {
    await tester.pumpWidget(host(const PassengerChip(ride: {'passengers': 4, 'passengers_fee': 2, 'requested_currency_symbol': 'LYD'})));
    expect(find.text('👥 4 أنفار · \u2066+2\u2069 د.ل'), findsOneWidget);
    await tester.pumpWidget(host(const PassengerChip(ride: {'passengers': 1, 'passengers_fee': 0})));
    expect(find.byKey(const ValueKey('passengers-chip')), findsNothing);
  });

  test('the invoice: «· 4 أنفار» after the service and the fee on its own line', () {
    Map<String, dynamic> ride([Map<String, dynamic> extra = const {}]) => {
          'vehicle_type_name': 'تاكسيستا اقتصادي',
          'requested_currency_symbol': 'LYD',
          'payment_opt': '1',
          'is_bid_ride': 0,
          'requestBill': {
            'data': {'base_price': 11, 'distance_price': 0, 'time_price': 0, 'total_amount': 13, 'requested_currency_symbol': 'LYD'},
          },
          ...extra,
        };
    final four = RideReceiptModel.fromRide(ride({'passengers': 4, 'passengers_fee': 2}), arabic: true);
    expect(four.service, 'تاكسيستا اقتصادي · 4 أنفار');
    final fee = four.lines.singleWhere((l) => l.label == 'زيادة الأنفار (4 أنفار)');
    expect(fee.value, '\u2066+2\u2069 د.ل');

    final three = RideReceiptModel.fromRide(ride({'passengers': 3, 'passengers_fee': 0}), arabic: true);
    expect(three.service, 'تاكسيستا اقتصادي · 3 أنفار');
    expect(three.lines.where((l) => l.label.contains('زيادة')), isEmpty);

    final old = RideReceiptModel.fromRide(ride(), arabic: true);
    expect(old.service, 'تاكسيستا اقتصادي');
    expect(old.lines.where((l) => l.label.contains('زيادة')), isEmpty);
  });

  // ---------------------------------------------------------------- the one-time note

  testWidgets('the note shows ONE time only, with the city\'s numbers, then never again', (tester) async {
    SharedPreferences.setMockInitialValues({});
    PassengerNote.resetForTest();
    await tester.pumpWidget(host(PassengerCountRow(service: () => quote(max: 6))));
    await tester.pumpAndSettle();
    expect(find.text('المشوار يشيل لعند 3 أنفار. لو أكثر، زيد العدد قبل ما تطلب، وكل نفر زيادة بـ2 دينار، والكابتن يعرف من الأول.'), findsOneWidget);
    expect((await SharedPreferences.getInstance()).getBool(PassengerNote.key), isTrue, reason: 'kept as seen at once');
    await tester.tap(find.byKey(const ValueKey('passengers-first-note-ok')));
    await tester.pump();
    expect(find.byKey(const ValueKey('passengers-first-note')), findsNothing);
    expect(find.byKey(const ValueKey('passengers-row')), findsOneWidget, reason: 'the row stays');

    // the next booking, or the next launch of the app: never again
    PassengerNote.resetForTest();
    await tester.pumpWidget(host(PassengerCountRow(service: () => quote(max: 6))));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('passengers-first-note')), findsNothing);
  });

  test('the note follows the city\'s numbers', () {
    expect(PassengerOffer.of(quote(max: 6, included: 2, fee: 1.5))!.firstNote('EGP'),
        'المشوار يشيل لعند نفرين. لو أكثر، زيد العدد قبل ما تطلب، وكل نفر زيادة بـ1.50 جنيه، والكابتن يعرف من الأول.');
    expect(PassengerOffer.of(quote(fee: 0))!.firstNote('LYD'), 'لو أكثر من نفر، زيد العدد قبل ما تطلب، والكابتن يعرف من الأول.');
  });

  testWidgets('no note on a service without «عدد الركاب»', (tester) async {
    SharedPreferences.setMockInitialValues({});
    PassengerNote.resetForTest();
    await tester.pumpWidget(host(PassengerCountRow(service: () => {'zone_type_id': 'moto', 'total': 7})));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('passengers-first-note')), findsNothing);
    expect((await SharedPreferences.getInstance()).getBool(PassengerNote.key), isNull, reason: 'still to be seen where it applies');
  });

  // ---------------------------------------------------------------- the captain's count on the live ride

  Map<String, dynamic> live(Map<String, dynamic> change) => {
        'id': 'r9',
        'requested_currency_code': 'LYD',
        'passengers': 3,
        'passengers_fee': 0,
        'passengers_change': {'id': 51, 'status': 'pending', 'passengers': 5, 'extra': 4, 'seconds_left': 300, ...change},
      };

  test('the card only for a count waiting for him', () {
    expect(PassengersAskCard.shows(live({})), isTrue);
    expect(PassengersAskCard.question(live({})), 'الكابتن يقول إنكم 5 أنفار · يزيد 4 دينار · موافق؟');
    expect(PassengersAskCard.question(live({'extra': 0})), 'الكابتن يقول إنكم 5 أنفار · بدون زيادة في السعر · موافق؟');
    for (final c in [{'status': 'applied'}, {'status': 'refused'}, {'status': 'expired'}, {'seconds_left': 0}]) {
      expect(PassengersAskCard.shows(live(c)), isFalse, reason: '$c');
    }
    expect(PassengersAskCard.shows({...live({}), 'is_completed': 1}), isFalse);
    expect(PassengersAskCard.shows({'id': 'r9'}), isFalse, reason: 'an old server');
  });

  testWidgets('«موافق» answers the server and reads the ride again; an error is said on the card', (tester) async {
    final said = <String>[];
    var reads = 0;
    PassengersAskApi.answer = (id, accept) async {
      said.add('$id:$accept');
      return said.length == 1 ? 'فات الوقت على الطلب هذا.' : null;
    };
    addTearDown(() => PassengersAskApi.answer = (id, accept) async => null);
    await tester.pumpWidget(host(PassengersAskCard(ride: live({}), onAnswered: () async => reads++)));
    expect(find.text('الكابتن يقول إنكم 5 أنفار · يزيد 4 دينار · موافق؟'), findsOneWidget);
    expect(find.text('5:00'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('passengers-ask-yes')));
    await tester.pump();
    expect(find.text('فات الوقت على الطلب هذا.'), findsOneWidget);
    expect(reads, 0);
    await tester.tap(find.byKey(const ValueKey('passengers-ask-no')));
    await tester.pump();
    expect(said, ['51:true', '51:false']);
    expect(reads, 1);
    expect(find.byKey(const ValueKey('passengers-ask-card')), findsNothing);
  });

  testWidgets('five minutes without an answer: the card goes and the ride is read again', (tester) async {
    var reads = 0;
    await tester.pumpWidget(host(PassengersAskCard(ride: live({'seconds_left': 2}), onAnswered: () async => reads++)));
    await tester.pump(const Duration(seconds: 3));
    expect(find.byKey(const ValueKey('passengers-ask-card')), findsNothing);
    expect(reads, 1);
  });
}
