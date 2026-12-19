// «تاكسيستا مفاوضة» and «الرحلة الفورية» on the rider's side (owner 2026-12-05):
//  - a captain's yes at the rider's own price is an offer in his list: «✓ قبل سعرك», «لا، شكرًا»;
//  - «قبول تلقائي لو كابتن قبل سعري»: only while the admin allows it, OFF until he turns it on, saved on the server;
//  - a street ride a captain started on his number: «مش أنا» on the ride screen.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:taxista/negotiation/auto_accept_my_price.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation/searching/nearby_driver_selection.dart';
import 'package:taxista/trips/instant_not_me.dart';

Future<void> _pump(WidgetTester t, Widget child) async {
  t.view.physicalSize = const Size(402, 874);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: Padding(padding: const EdgeInsets.all(12), child: child)))));
  await t.pump();
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('his yes at the rider\'s price in the offer list', () {
    test('the flag the server writes, or the price at the rider\'s own', () {
      expect(const NearbyDriverCandidate(data: {'counter_offer': 16, 'counter_offer_base': 16, 'at_rider_price': 1}, distance: 1).atRiderPrice, isTrue);
      expect(const NearbyDriverCandidate(data: {'counter_offer': '16.00', 'counter_offer_base': '16'}, distance: 1).atRiderPrice, isTrue,
          reason: 'an older server: the same price is a yes');
      expect(const NearbyDriverCandidate(data: {'counter_offer': 18, 'counter_offer_base': 16}, distance: 1).atRiderPrice, isFalse);
      expect(const NearbyDriverCandidate(data: {'counter_offer': 18}, distance: 1).atRiderPrice, isFalse);
    });

    test('the offers list keeps the flag from bid-meta', () {
      final merged = prioritizeTargetedDrivers(const [], null, {
        'driver_7': {'driver_id': '7', 'driver_name': 'سالم بن علي', 'price': 16, 'base_price': 16, 'at_rider_price': 1, 'offer_type': 'accept', 'is_rejected': 'none'},
        'driver_8': {'driver_id': '8', 'driver_name': 'أحمد', 'price': 18, 'base_price': 16, 'is_rejected': 'none'},
        'driver_9': {'driver_id': '9', 'price': 16, 'base_price': 16, 'at_rider_price': 1, 'is_rejected': 'by_user'},
      });
      final byId = {for (final d in merged) d.driverId: d};
      expect(byId.keys.toSet(), {'7', '8'}, reason: 'a closed offer is not shown');
      expect([byId['7']!.atRiderPrice, byId['7']!.counterOffer, byId['7']!.name], [true, 16, 'سالم']);
      expect(byId['8']!.atRiderPrice, isFalse);
    });

    testWidgets('the card: «✓ قبل سعرك», accept at his price, and a polite no', (t) async {
      var no = 0;
      await _pump(
          t,
          offerCardV2ForTest(
            driver: const NearbyDriverCandidate(data: {'id': '7', 'name': 'سالم', 'counter_offer': 16, 'counter_offer_base': 16, 'at_rider_price': 1}, distance: 1500),
            myFare: 16,
            onTooHigh: () => no++,
          ));
      expect(find.text('✓ قبل سعرك'), findsOneWidget);
      expect(find.text('لا، شكرًا'), findsOneWidget);
      expect(find.text('غالي شوية'), findsNothing);
      expect(find.text('قبول بـ 16'), findsOneWidget);
      await t.tap(find.text('لا، شكرًا'));
      expect(no, 1);
    });

    testWidgets('a higher price keeps «غالي شوية» and «+2 على سعرك»', (t) async {
      await _pump(
          t,
          offerCardV2ForTest(
            driver: const NearbyDriverCandidate(data: {'id': '8', 'name': 'أحمد', 'counter_offer': 18, 'counter_offer_base': 16}, distance: 1500),
            myFare: 16,
          ));
      expect(find.text('غالي شوية'), findsOneWidget);
      expect(find.textContaining('+2 على سعرك'), findsOneWidget);
      expect(find.text('✓ قبل سعرك'), findsNothing);
    });

    testWidgets('his favourite keeps its heart even at his price', (t) async {
      await _pump(
          t,
          offerCardV2ForTest(
            driver: const NearbyDriverCandidate(data: {'id': '7', 'counter_offer': 16, 'counter_offer_base': 16, 'at_rider_price': 1, 'favorite': true}, distance: 1500),
            myFare: 16,
            badge: 'favorite',
          ));
      expect(find.text('❤ سائقك المفضل'), findsOneWidget);
      expect(find.text('لا، شكرًا'), findsOneWidget);
    });
  });

  group('«قبول تلقائي لو كابتن قبل سعري»', () {
    test('what the server says', () {
      final c = NegotiationChoice.from({'success': true, 'data': {'rider_picks': true, 'switch_allowed': true, 'auto_accept_my_price': false}})!;
      expect([c.riderPicks, c.switchAllowed, c.autoAccept, c.showSwitch], [true, true, false, true]);
      expect(NegotiationChoice.from({'data': {'rider_picks': true, 'switch_allowed': false, 'auto_accept_my_price': true}})!.showSwitch, isFalse);
      expect(NegotiationChoice.from({'data': {'rider_picks': false, 'switch_allowed': false, 'auto_accept_my_price': false}})!.showSwitch, isFalse);
      expect(NegotiationChoice.from({'data': {}}), isNull, reason: 'an older server: nothing to show');
      expect(NegotiationChoice.from('x'), isNull);
    });

    testWidgets('nothing while the admin does not allow it, or the server cannot be read', (t) async {
      await _pump(t, AutoAcceptMyPriceRow(load: () async => null));
      expect(find.byKey(const ValueKey('auto_accept_my_price')), findsNothing);
      await _pump(
          t,
          AutoAcceptMyPriceRow(
              key: UniqueKey(), load: () async => const NegotiationChoice(riderPicks: true, switchAllowed: false, autoAccept: false)));
      await t.pump();
      expect(find.byKey(const ValueKey('auto_accept_my_price')), findsNothing);
    });

    testWidgets('OFF by default; turning it on saves it and says what it means', (t) async {
      final saved = <bool>[];
      await _pump(
          t,
          AutoAcceptMyPriceRow(
            load: () async => const NegotiationChoice(riderPicks: true, switchAllowed: true, autoAccept: false),
            save: (on) async {
              saved.add(on);
              return null;
            },
          ));
      await t.pump();
      expect(find.text('قبول تلقائي لو كابتن قبل سعري'), findsOneWidget);
      expect(find.text('تشوف كل العروض وتختار انت.'), findsOneWidget);
      expect(t.widget<Switch>(find.byType(Switch)).value, isFalse);
      await t.tap(find.byType(Switch));
      await t.pump();
      await t.pump();
      expect(saved, [true]);
      expect(t.widget<Switch>(find.byType(Switch)).value, isTrue);
      expect(find.text('أول كابتن يقبل سعرك ياخذ المشوار على طول.'), findsOneWidget);
    });

    testWidgets('a save that does not go through puts the switch back and says why', (t) async {
      await _pump(
          t,
          AutoAcceptMyPriceRow(
            load: () async => const NegotiationChoice(riderPicks: true, switchAllowed: true, autoAccept: false),
            save: (on) async => 'القبول التلقائي مش متاح توا.',
          ));
      await t.pump();
      await t.tap(find.byType(Switch));
      await t.pump();
      await t.pump();
      expect(t.widget<Switch>(find.byType(Switch)).value, isFalse);
      expect(find.text('القبول التلقائي مش متاح توا.'), findsOneWidget);
    });
  });

  group('«مش أنا»', () {
    setUp(InstantNotMeCard.answered.clear);

    test('only on an instant ride, and not again once answered', () {
      expect(InstantNotMeCard.of({'id': 'r-1', 'instant_ride': false}), isNull);
      expect(InstantNotMeCard.of({'id': 'r-1'}), isNull);
      final card = InstantNotMeCard.of({
        'id': 'r-1',
        'instant_ride': 1,
        'driverDetail': {
          'data': {'name': 'سالم بن علي'},
        },
      })!;
      expect([card.requestId, card.captain], ['r-1', 'سالم']);
      InstantNotMeCard.answered.add('r-1');
      expect(InstantNotMeCard.of({'id': 'r-1', 'instant_ride': true}), isNull);
      expect(InstantNotMeApi.handles({'push_type': 'instant_ride_on_account'}), isTrue);
      expect(InstantNotMeApi.handles({'push_type': 'general'}), isFalse);
    });

    testWidgets('«مش أنا» asks once, then tells the server and reads the ride again', (t) async {
      final told = <String>[];
      var reread = 0;
      await _pump(
          t,
          InstantNotMeCard(
            requestId: 'r-1',
            captain: 'سالم',
            report: (id) async {
              told.add(id);
              return (true, 'شكرًا. شلنا الرحلة من حسابك.');
            },
            onReported: () => reread++,
          ));
      expect(find.text('🚕 الكابتن سالم بدأ هذا المشوار برقمك'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('instant_not_me')));
      await t.pumpAndSettle();
      expect(find.text('المشوار هذا مش ليك؟'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('instant_not_me_sure')));
      await t.pumpAndSettle();
      expect(told, ['r-1']);
      expect(reread, 1);
      expect(find.text('شكرًا. شلنا الرحلة من حسابك.'), findsOneWidget);
      expect(find.byKey(const ValueKey('instant_not_me')), findsNothing);
      expect(InstantNotMeCard.answered, contains('r-1'));
    });

    testWidgets('«رجوع» sends nothing; «تمام، أنا» hides it', (t) async {
      final told = <String>[];
      await _pump(
          t,
          InstantNotMeCard(
            requestId: 'r-2',
            report: (id) async {
              told.add(id);
              return (true, '');
            },
          ));
      await t.tap(find.byKey(const ValueKey('instant_not_me')));
      await t.pumpAndSettle();
      await t.tap(find.text('رجوع'));
      await t.pumpAndSettle();
      expect(told, isEmpty);
      await t.tap(find.byKey(const ValueKey('instant_its_me')));
      await t.pump();
      expect(find.byKey(const ValueKey('instant_not_me_card')), findsNothing);
      expect(InstantNotMeCard.answered, contains('r-2'));
    });

    testWidgets('a report that does not go through keeps the buttons', (t) async {
      await _pump(
          t,
          InstantNotMeCard(
            requestId: 'r-3',
            report: (id) async => (false, 'ما قدرناش نوصلوا ردك. جرّب مرة ثانية.'),
          ));
      await t.tap(find.byKey(const ValueKey('instant_not_me')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('instant_not_me_sure')));
      await t.pumpAndSettle();
      expect(find.text('ما قدرناش نوصلوا ردك. جرّب مرة ثانية.'), findsOneWidget);
      expect(find.byKey(const ValueKey('instant_not_me')), findsOneWidget);
      expect(InstantNotMeCard.answered, isNot(contains('r-3')));
    });
  });
}
