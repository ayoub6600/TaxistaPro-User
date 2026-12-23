import 'package:flutter_test/flutter_test.dart';
import 'package:taxista/functions/functions.dart';

/// «تاكسيستا اقتصادي» is the rider's first choice, not «تاكسيستا مفاوضة» (owner 2026-12-22)
void main() {
  test('economy (fixed price) is chosen over a bidding default', () {
    final services = [
      {'name': 'تاكسيستا مفاوضة', 'pricing_mode': 'bidding', 'total': 14, 'is_default': true},
      {'name': 'تاكسيستا اقتصادي', 'pricing_mode': 'fixed', 'total': 12},
    ];
    expect(economyServiceIndex(services), 1);
    expect(defaultServiceIndex(services), 1);
  });

  test('no economy service: the server default stays, else the first', () {
    expect(defaultServiceIndex([
      {'name': 'تاكسي', 'total': 10},
      {'name': 'عائلي', 'total': 20, 'is_default': true},
    ]), 1);
    expect(defaultServiceIndex([
      {'name': 'تاكسي', 'total': 10},
      {'name': 'عائلي', 'total': 20},
    ]), 0);
  });

  test('an economy service that bids is never the default', () {
    expect(economyServiceIndex([
      {'name': 'اقتصادي مفاوضة', 'enable_bidding': true},
    ]), -1);
    expect(economyServiceIndex([
      {'name': 'تاكسيستا اقتصادي', 'pricing_mode': 'bidding'},
    ]), -1);
  });
}
