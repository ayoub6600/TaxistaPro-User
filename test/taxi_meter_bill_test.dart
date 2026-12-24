import 'package:flutter_test/flutter_test.dart';
import 'package:taxista/trips/taxi_meter.dart';

/// Same table as the captain app. The meter shows the bill's own number. The server works the same table out through the real end of a ride
/// (tests/Feature/Rides/OpenRideMeterTest.php, test_the_meter_of_the_captains_app_and_the_bill_are_one_number):
/// a number changed here must change there.
const _terms = {
  'state': 'on', 'opening': 11, 'included_km': 6, 'per_km': 1.15, 'per_min': 0, 'wait_free_minutes': 2, 'wait_per_min': 0.5,
  'pickup_over': 2, 'airport_fee': 0, 'surcharge_pct': 0, 'passengers_fee': 0, 'old_fee': 0,
};

double _fare(Map<String, Object> more, double km, int stood, int minutes) =>
    TaxiMeterMath.fare(TaxiMeterTerms.from({..._terms, ...more})!, km: km, standSeconds: stood * 60, tripMinutes: minutes);

void main() {
  // name: (more terms, trip minutes, km, standing minutes, the server's bill)
  const cases = <String, (Map<String, Object>, int, double, int, double)>{
    'whole km, no standing': ({'round': true}, 30, 12.00, 0, 18),
    'a part of a km, 3 standing minutes': ({'round': true}, 30, 8.40, 3, 16),
    'the same, not rounded': ({'round': false}, 30, 8.40, 3, 15.26),
    'REQ_001126: the cap cuts 30 to 13': ({'round': true}, 25, 9.74, 30, 23),
    'the cap, not rounded': ({'round': false}, 25, 9.74, 30, 21.80),
    'the night 10%, a half cent up': ({'round': false, 'surcharge_pct': 10}, 30, 9.00, 3, 17.40),
    'by the minute': ({'round': true, 'per_min': 0.13}, 30, 6.80, 0, 17),
    'the fourth passenger': ({'round': true, 'passengers_fee': 2}, 30, 8.40, 3, 18),
  };
  cases.forEach((name, c) {
    test(name, () => expect(_fare(c.$1, c.$3, c.$4, c.$2), c.$5));
  });

  test('only the whole is rounded up: 11 + 3.45 + 1.50 is 16, not 11 + 4 + 2 = 17', () {
    expect(_fare({'round': true}, 8.4, 3, 30), 16);
  });

  test('REQ_002074: 10 for 5 km, 1.15 after, 17.33 km, 4 free standing minutes → 25', () {
    final t = TaxiMeterTerms.from({..._terms, 'opening': 10, 'included_km': 5, 'pickup_over': -3, 'wait_free_minutes': 2, 'round': true})!;
    expect(TaxiMeterMath.fare(t, km: 17.33, standSeconds: 4 * 60, tripMinutes: 31), 25);
  });

  test('the km are the two decimals the end of the ride sends', () {
    // 8.0049 is sent as 8.00: two whole extra km, not three
    expect(_fare({'round': true}, 8.0049, 0, 30), 14);
  });

  test('an old cancellation fee goes on top of the rounded fare', () {
    expect(_fare({'round': true, 'old_fee': 2.5}, 8.4, 3, 30), 19);
    expect(_fare({'round': false, 'old_fee': 2.5}, 8.4, 3, 30), 17.76);
  });

  test('the standing: whole minutes from the first full one, never more than the trip had time for', () {
    expect(TaxiMeterMath.standingMinutes(0, 60, 30), 0);
    expect(TaxiMeterMath.standingMinutes(0, 185, 30), 3);
    expect(TaxiMeterMath.standingMinutes(9.74, 30 * 60, 25), 13);
    expect(TaxiMeterMath.standingMinutes(40, 30 * 60, 25), 0);
    expect(TaxiMeterMath.standingMinutes(9.74, 30 * 60, null), 30, reason: 'an older server sends no start');
  });
}
