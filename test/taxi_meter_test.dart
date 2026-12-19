import 'dart:io';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taxista/trips/taxi_meter.dart';

const misrata = {
  'state': 'on', 'opening': 11, 'included_km': 6, 'per_km': 1.15, 'per_min': 0, 'wait_free_minutes': 2, 'wait_per_min': 0.25, 'pickup_over': -5,
  'airport_fee': 0, 'surcharge_pct': 0, 'round': false, 'currency_label': 'د.ل',
};

void main() {
  test('owner 12-11: the rider\'s meter is the captain\'s and the bill\'s', () {
    final t = TaxiMeterTerms.from(misrata)!;
    expect(TaxiMeterMath.fare(t, km: 9.4, standSeconds: 60), 14.91);
    expect(TaxiMeterMath.fare(TaxiMeterTerms.from({...misrata, 'round': true, 'pickup_over': 0})!, km: 9.4, standSeconds: 0), 16);
  });

  testWidgets('owner 12-11: the meter on the trip screen reads the captain\'s numbers', (t) async {
    final feed = StreamController<({double km, int standSeconds})>();
    TaxiMeterFeed.watch = (_) => feed.stream;
    final card = TaxiMeterRideCard.of({'id': 'r1', 'is_trip_start': 1, 'is_completed': 0, 'meter': misrata})!;
    expect(TaxiMeterRideCard.of({'id': 'r1', 'is_trip_start': 0, 'meter': misrata}), isNull, reason: 'only once the trip started');
    expect(TaxiMeterRideCard.of({'id': 'r1', 'is_trip_start': 1, 'meter': {...misrata, 'state': 'asked'}}), isNull);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: card)));
    feed.add((km: 9.4, standSeconds: 60));
    await t.pump();
    expect(find.text('14.91'), findsOneWidget);
    expect(find.text('مشوار بالعداد · نفس الرقم اللي عند الكابتن'), findsOneWidget);
    await feed.close();
  });

  testWidgets('owner 12-11: «موافق، خليها بالعداد» answers once and the ride is read again', (t) async {
    final said = <bool>[];
    TaxiMeterApi.answer = (id, yes) async {
      said.add(yes);
      return null;
    };
    var reloaded = 0;
    final ride = {'id': 'r2', 'is_trip_start': 1, 'meter': {...misrata, 'state': 'asked', 'quote': 12}};
    expect(MeterAskCard.shows(ride), isTrue);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: MeterAskCard(ride: ride, onAnswered: () async => reloaded++))));
    expect(find.textContaining('السعر المتفق 12 د.ل يتلغى'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('meter-yes')));
    await t.pump();
    expect(said, [true]);
    expect(reloaded, 1);
  });

  testWidgets('owner 12-13: the open ride alone shows the meter rates, with nothing to choose', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: OpenRideMeterNote(terms: Map.of(misrata)..remove('state')))));
    expect(find.textContaining('بالعداد · فتحة 11'), findsOneWidget);
    expect(find.textContaining('تشمل 6 كم، بعدها 1.15 د.ل للكيلو.\nالوقوف: أول دقيقتين ببلاش'), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
    final page = File('lib/pages/onTripPage/booking_confirmation/booking_confirmation_booking_controls.dart').readAsStringSync();
    expect(page, contains("widget.type == 2 && choosenVehicle != null"));
    expect(page, isNot(contains("['meter']")), reason: 'never on a ride with a destination');
  });
}
