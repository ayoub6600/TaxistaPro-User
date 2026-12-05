import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation/widgets/vehicle_service_card.dart';
import 'package:taxista/widgets/surcharge_chip.dart';

Widget host(Widget child) => MaterialApp(home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: Center(child: SizedBox(width: 380, child: child)))));

const night = {
  'pct': 20,
  'label': '+20% بعد منتصف الليل',
  'explain': 'من 23:00 لين 05:00 الأسعار تزيد 20% في كل الخدمات.',
  'reasons': [
    {'type': 'night', 'pct': 20, 'text': 'بعد منتصف الليل'},
  ],
};

const both = {
  'pct': 40,
  'label': '+40% (الليل والطقس)',
  'explain': '+20% بعد منتصف الليل و+20% بسبب الطقس الصعب في مصراتة، المجموع +40%.',
  'reasons': [
    {'type': 'night', 'pct': 20, 'text': 'بعد منتصف الليل'},
    {'type': 'weather', 'pct': 20, 'text': 'سوء الأحوال الجوية'},
  ],
};

Map<String, dynamic> service([Object? surcharge]) =>
    {'name': 'تاكسيستا', 'pricing_mode': 'fixed', 'currency': 'LYD', 'total': 18, 'transport_type': 'taxi', 'icon': '', 'surcharge': surcharge};

void main() {
  test('an old server, nothing, junk or 0% is no surcharge', () {
    for (final raw in [null, 'x', 12, const <String, dynamic>{}, {'pct': 0}, {'pct': 'abc'}, {'pct': -5}]) {
      expect(SurchargeInfo.from(raw), isNull, reason: '$raw');
    }
    expect(SurchargeInfo.from({'pct': '20', 'reasons': 'bad'})!.chip, '+20%', reason: 'no reasons: just the percent');
  });

  test('the words: the moon, the rain, or both', () {
    expect(SurchargeInfo.from(night)!.chip, '🌙 +20% بعد منتصف الليل');
    expect(SurchargeInfo.from({...night, 'reasons': [{'type': 'weather', 'pct': 20, 'text': 'سوء الأحوال الجوية'}]})!.chip, '🌧️ +20% سوء الأحوال الجوية');
    final s = SurchargeInfo.from(both)!;
    expect([s.chip, s.both, s.pct], ['🌙🌧️ +40%', true, 40]);
    expect(SurchargeInfo.from({'pct': 12.5, 'reasons': [{'type': 'night', 'pct': 12.5, 'text': 'ليل'}]})!.chip, '🌙 +12.5% ليل');
  });

  testWidgets('the card shows the chip under the price, and one tap says why', (tester) async {
    await tester.pumpWidget(host(VehicleServiceCard(service: service(night), selected: true, arrivalText: '', offerFareLabel: 'عرض')));
    expect(find.text('18 د.ل'), findsOneWidget, reason: 'the price itself is the server\'s, already with the surcharge');
    expect(find.text(SurchargeInfo.isolate('🌙 +20% بعد منتصف الليل')), findsOneWidget);
    expect(find.textContaining('من 23:00'), findsNothing);
    await tester.tap(find.text(SurchargeInfo.isolate('🌙 +20% بعد منتصف الليل')));
    await tester.pumpAndSettle();
    expect(find.text(SurchargeInfo.isolate('من 23:00 لين 05:00 الأسعار تزيد 20% في كل الخدمات.')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no surcharge field (an old server) or none now: the card as before', (tester) async {
    for (final raw in [null, {'pct': 0}]) {
      await tester.pumpWidget(host(VehicleServiceCard(service: service(raw), selected: true, arrivalText: '', offerFareLabel: 'عرض')));
      expect(find.byKey(const ValueKey('surcharge-chip')), findsNothing);
    }
    await tester.pumpWidget(host(const SurchargeChip(raw: null)));
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('both reasons fit a narrow card', (tester) async {
    await tester.pumpWidget(host(SizedBox(width: 300, child: VehicleServiceCard(service: service(both), selected: false, arrivalText: '3 د', offerFareLabel: 'عرض'))));
    expect(find.text('🌙🌧️ \u2066+40%\u2069'), findsOneWidget, reason: '«+40%» stays one piece in Arabic');
    expect(tester.takeException(), isNull);
  });
}
