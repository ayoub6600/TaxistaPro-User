import 'package:flutter_test/flutter_test.dart';
import 'package:taxista/trips/in_trip_wait_pill.dart';

void main() {
  test('owner 12-10: the rider sees the paid standing inside the trip, only once a minute is counted', () {
    expect(InTripWaitPill.line(0), isNull);
    expect(InTripWaitPill.line(59), isNull);
    expect(InTripWaitPill.line(180), '⏱ انتظار داخل المشوار: 3 د');
    expect(InTripWaitPill.of({'id': 'r1', 'is_trip_start': 0}), isNull);
    expect(InTripWaitPill.of({'id': 'r1', 'is_trip_start': 1, 'is_completed': 1}), isNull);
    expect(InTripWaitPill.of({'id': 'r1', 'is_trip_start': 1}), isNotNull);
  });
}
