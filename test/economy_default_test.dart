import 'package:flutter_test/flutter_test.dart';
import 'package:taxista/functions/functions.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation.dart' show choosenVehicle;

/// «تاكسيستا اقتصادي» is the rider's first choice, not «تاكسيستا مفاوضة» (owner 2026-12-22)
void main() {
  test('economy (fixed price) is chosen over a bidding default', () {
    final services = [
      {'name': 'تاكسيستا مفاوضة', 'pricing_mode': 'bidding', 'total': 14, 'is_default': true},
      {'name': 'تاكسيستا اقتصادي', 'pricing_mode': 'fixed', 'total': 12},
    ];
    expect(economyServiceIndex(services), 1);
    expect(takeEtaDetails(services), isTrue);
    expect(choosenVehicle, 1);
  });

  test('no economy service: the server default stays', () {
    final services = [
      {'name': 'تاكسي', 'total': 10},
      {'name': 'عائلي', 'total': 20, 'is_default': true},
    ];
    expect(economyServiceIndex(services), -1);
    takeEtaDetails(services);
    expect(choosenVehicle, 1);
  });

  test('an economy service that bids or is «قريبًا» is never the default', () {
    expect(economyServiceIndex([
      {'name': 'اقتصادي مفاوضة', 'enable_bidding': true},
    ]), -1);
  });
}
