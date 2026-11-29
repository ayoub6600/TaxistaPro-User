import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation/widgets/vehicle_service_card.dart';
import 'package:taxista/pages/parcels/parcel_options.dart';
import 'package:taxista/women/women_ride.dart';
import 'package:taxista/functions/parcel_api.dart';

Widget host(Widget child) => MaterialApp(home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: Center(child: SizedBox(width: 380, child: child)))));

Map<String, dynamic> women({bool ask = true}) => {
      'name': 'تاكسيستا نسائي', 'pricing_mode': 'fixed', 'currency': 'LYD', 'total': 16, 'transport_type': 'taxi', 'icon': '',
      'women_only': true, 'ask_passenger': ask, 'short_description': ask ? 'السائقات في الغالب يوصلن النساء والأطفال.' : 'السائقة امرأة',
      'passenger_options': ask
          ? [
              {'key': 'woman', 'label': 'امرأة (مش أنا)'},
              {'key': 'with_woman', 'label': 'أنا ومعاي امرأة'},
              {'key': 'child', 'label': 'طفل أو أطفال'},
            ]
          : [],
    };

void main() {
  tearDown(() => WomenRide.passenger = null);

  test('a man is asked who rides; a woman and the other services are not', () {
    expect(WomenRide.asksPassenger(women()), isTrue);
    expect(WomenRide.asksPassenger(women(ask: false)), isFalse);
    expect(WomenRide.isWomen(women(ask: false)), isTrue);
    expect(WomenRide.isWomen({'name': 'تاكسيستا اقتصادي'}), isFalse);
    expect(WomenRide.options(women()).map((o) => o['key']), ['woman', 'with_woman', 'child']);
    expect(WomenRide.options({'women_only': true}).length, 3, reason: 'the three the owner chose when the server sends none');
  });

  test('who rides goes into the booking only when he chose it', () {
    final body = jsonEncode({'vehicle_type': 'zt-1', 'pick_lat': 32.3});
    expect(WomenRide.withPassenger(body), body);
    WomenRide.passenger = 'with_woman';
    expect(jsonDecode(WomenRide.withPassenger(body)), {'vehicle_type': 'zt-1', 'pick_lat': 32.3, 'women_passenger': 'with_woman'});
    expect(WomenRide.withPassenger('not json'), 'not json');
  });

  testWidgets('«مين الراكب؟»: he picks one and confirms; closing it sends nothing', (tester) async {
    String? got = 'untouched';
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => Scaffold(body: TextButton(onPressed: () async => got = await WomenRide.askWhoRides(context, women()), child: const Text('اطلب'))))));
    await tester.tap(find.text('اطلب'));
    await tester.pumpAndSettle();
    expect(find.text('مين الراكب؟'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('women-passenger-child')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('women-passenger-confirm')));
    await tester.pumpAndSettle();
    expect(got, 'child');

    await tester.tap(find.text('اطلب'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(20, 20)); // outside the sheet
    await tester.pumpAndSettle();
    expect(got, isNull);
  });

  testWidgets('the women service card says «سائقة» and reads the man\'s note', (tester) async {
    await tester.pumpWidget(host(VehicleServiceCard(service: women(), selected: true, arrivalText: '', offerFareLabel: 'فاوض')));
    expect(find.byKey(const ValueKey('women-service-pill')), findsOneWidget);
    expect(find.text('السائقات في الغالب يوصلن النساء والأطفال.'), findsOneWidget);
    await tester.pumpWidget(host(const VehicleServiceCard(service: {'name': 'تاكسيستا اقتصادي', 'pricing_mode': 'fixed', 'currency': 'LYD', 'total': 15, 'transport_type': 'taxi', 'icon': ''},
        selected: false, arrivalText: '', offerFareLabel: 'فاوض')));
    expect(find.byKey(const ValueKey('women-service-pill')), findsNothing);
  });

  testWidgets('parcels: «سائقة» at the same price, only where the server offers it', (tester) async {
    var female = false;
    await tester.pumpWidget(host(StatefulBuilder(builder: (context, set) => ParcelCaptainChoice(female: female, onChanged: (v) => set(() => female = v)))));
    expect(find.byKey(const ValueKey('parcel-captain-note')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('parcel-captain-female')));
    await tester.pump();
    expect(female, isTrue);
    expect(find.byKey(const ValueKey('parcel-captain-note')), findsOneWidget);
    expect(ParcelHome({'female_captain_option': true}).femaleCaptainOption, isTrue);
    expect(ParcelHome({}).femaleCaptainOption, isFalse);
  });

  testWidgets('«قريبًا»: the card says «قريبًا» and «بلّغني» instead of a price, and is never the default', (tester) async {
    final soon = {...women(), 'coming_soon': true, 'soon_title': 'قريبًا', 'soon_notify': false};
    expect(WomenRide.isSoon(soon), isTrue);
    expect(WomenRide.isSoon(women()), isFalse);
    expect(WomenRide.isSoon({'coming_soon': true}), isFalse, reason: 'only a women service');
    final economy = {'name': 'تاكسيستا اقتصادي', 'total': 15};
    expect(WomenRide.firstBookable([soon, economy], 0), 1);
    expect(WomenRide.firstBookable([economy, soon], 0), 0);
    expect(WomenRide.firstBookable([economy, soon], 1), 0);
    await tester.pumpWidget(host(VehicleServiceCard(service: soon, selected: false, arrivalText: '3 دقائق', offerFareLabel: 'فاوض')));
    expect(find.byKey(const ValueKey('women-soon-pill')), findsOneWidget);
    expect(find.text('بلّغني'), findsOneWidget);
    expect(find.text('3 دقائق'), findsNothing, reason: 'no arrival time for a service nobody books yet');
    await tester.pumpWidget(host(VehicleServiceCard(service: {...soon, 'soon_notify': true}, selected: false, arrivalText: '', offerFareLabel: 'فاوض')));
    expect(find.text('بنبلّغك'), findsOneWidget);
  });
}
