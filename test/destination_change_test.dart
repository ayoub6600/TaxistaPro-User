import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taxista/trips/destination_change.dart';

void main() {
  tearDown(DestinationChangeState.clear);

  test('the rider may change the destination once a captain accepted, until the ride ends', () {
    final ride = {'accepted_at': '2026-11-29 10:00:00', 'is_completed': 0, 'is_cancelled': 0, 'drop_lat': 32.39};
    expect(DestinationChangeState.mayChange(ride), isTrue);
    expect(DestinationChangeState.mayChange({...ride, 'accepted_at': null}), isFalse, reason: 'nobody accepted yet');
    expect(DestinationChangeState.mayChange({...ride, 'is_completed': 1}), isFalse);
    expect(DestinationChangeState.mayChange({...ride, 'is_out_station': 1}), isFalse, reason: 'intercity keeps its own route');
    expect(DestinationChangeState.mayChange({...ride, 'drop_lat': null}), isFalse, reason: 'a ride without a destination');
  });

  test('the captain\'s change comes with the ride while it waits', () {
    DestinationChangeState.fromRide({'destination_change': {'id': 7, 'status': 'pending', 'fare_after': 21, 'extra': 5}});
    expect(DestinationChangeState.pending.value?['id'], 7);
    DestinationChangeState.fromRide({'destination_change': null});
    expect(DestinationChangeState.pending.value, isNull);
  });

  testWidgets('«الكابتن عدّل الوجهة»: where, the new price and the two answers', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: DestinationProposalCard(
        change: {'id': 7, 'status': 'pending', 'to_address': 'جامعة مصراتة', 'fare_before': 16, 'fare_after': 21, 'extra': 5, 'seconds_left': 90}, currency: 'LYD'))));
    expect(find.text('الكابتن عدّل الوجهة'), findsOneWidget);
    expect(find.textContaining('جامعة مصراتة'), findsOneWidget);
    expect(find.textContaining('زيادة'), findsOneWidget);
    expect(find.byKey(const ValueKey('destination-accept')), findsOneWidget);
    expect(find.byKey(const ValueKey('destination-refuse')), findsOneWidget);
    expect(find.text('1:30'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('1:29'), findsOneWidget);
  });
}
