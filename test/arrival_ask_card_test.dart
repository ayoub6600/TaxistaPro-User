import 'package:flutter_test/flutter_test.dart';
import 'package:taxista/trips/arrival_ask_card.dart';

void main() {
  test('owner 12-10: «الكابتن وصلك؟» shows while the ask is fresh and unanswered', () {
    final now = DateTime.fromMillisecondsSinceEpoch(1000000000000);
    final at = now.millisecondsSinceEpoch - 60000;
    expect(ArrivalAskCard.open({'at': at, 'answer': ''}, now), isTrue);
    expect(ArrivalAskCard.open({'at': at, 'answer': 'yes'}, now), isFalse);
    expect(ArrivalAskCard.open({'at': now.millisecondsSinceEpoch - 11 * 60000, 'answer': ''}, now), isFalse);
    expect(ArrivalAskCard.open(null, now), isFalse);
    expect(ArrivalAskCard.of({'id': 'r', 'accepted_at': 'x', 'is_driver_arrived': 1}), isNull);
    expect(ArrivalAskCard.of({'id': 'r', 'accepted_at': 'x', 'is_driver_arrived': 0}), isNotNull);
  });
}
