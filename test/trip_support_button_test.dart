import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation/widgets/trip_support_button.dart';

/// Owner 2026-12-14: «أثناء الرحلة المفروض فيه نظام تواصل مع خدمة العملاء… من الزبون أو من السائق».
void main() {
  testWidgets('one tap tells Taxista which ride it is and opens the chat', (tester) async {
    final told = <String>[];
    final was = TripSupportButton.tell;
    TripSupportButton.tell = (id) async => told.add(id);
    addTearDown(() => TripSupportButton.tell = was);
    var opened = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Directionality(textDirection: TextDirection.rtl, child: TripSupportButton(rideId: 'ride-1', onOpen: (_) => opened++))),
    ));
    expect(find.text('خدمة العملاء'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('trip-support')));
    await tester.pump();
    expect(told, ['ride-1']);
    expect(opened, 1);
    expect(tester.takeException(), isNull);
  });
}
