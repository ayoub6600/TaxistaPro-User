import 'package:flutter_test/flutter_test.dart';
import 'package:taxista/trips/rider_live_share.dart';

void main() {
  test('owner 12-10: the rider shares his place from the acceptance until the trip starts', () {
    expect(RiderLiveShare.active({'id': 'r', 'accepted_at': null}), isFalse);
    expect(RiderLiveShare.active({'id': 'r', 'accepted_at': 'x', 'is_trip_start': 0}), isTrue);
    expect(RiderLiveShare.active({'id': 'r', 'accepted_at': 'x', 'is_trip_start': 1}), isFalse);
    expect(RiderLiveShare.active({'id': 'r', 'accepted_at': 'x', 'is_cancelled': 1}), isFalse);
    RiderLiveShare.reset();
    final t = DateTime(2026, 12, 10, 20);
    expect(RiderLiveShare.due(t, 32.37, 15.09), isTrue);
  });
}
