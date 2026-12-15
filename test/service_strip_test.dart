import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taxista/functions/functions.dart' show etaDetails;
import 'package:taxista/pages/onTripPage/booking_confirmation/widgets/service_strip.dart';

void main() {
  testWidgets('the other services: small, in one row, a tap picks one', (tester) async {
    etaDetails
      ..clear()
      ..addAll([
        {'name': 'اقتصادي', 'total': 12, 'currency': 'LYD'},
        {'name': 'مفاوضة', 'total': 14, 'currency': 'LYD'},
        {'name': 'موتو', 'total': 7.5, 'currency': 'LYD'},
        {'name': 'توصيل', 'total': 9, 'has_discount': true, 'discounted_totel': 8, 'currency': 'LYD'},
      ]);
    int? picked;
    await tester.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: ServiceStrip(indexes: const [2, 3], onPick: (i) => picked = i)),
      ),
    ));
    expect(find.text('موتو'), findsOneWidget);
    expect(find.text('اقتصادي'), findsNothing);
    expect(find.textContaining('8'), findsOneWidget, reason: 'the price after the discount');
    await tester.tap(find.byKey(const ValueKey('service-strip-3')));
    expect(picked, 3);
    etaDetails.clear();
  });
}
