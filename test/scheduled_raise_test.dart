import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taxista/trips/scheduled_raise.dart';

void main() {
  test('owner 12-11: only the steps that still fit, nothing when the server says no', () {
    expect(ScheduledRaise.from({'scheduled_raise': {'can': false, 'steps': [2, 5], 'left': 10}}), isNull);
    expect(ScheduledRaise.from({}), isNull);
    expect(ScheduledRaise.from({'scheduled_raise': {'can': true, 'steps': [2, 5], 'left': 3}})!.steps, [2]);
    expect(ScheduledRaise.from({'scheduled_raise': {'can': true, 'steps': [2, 5], 'left': 1}}), isNull);
  });

  testWidgets('owner 12-11: «زيد +2» asks the server, then the list reads again', (t) async {
    final sent = <double>[];
    ScheduledRaise.send = (id, add) async {
      sent.add(add);
      return null;
    };
    var reloaded = 0;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ScheduledRaiseRow(
                rideId: 'r1', raise: ScheduledRaise.from({'scheduled_raise': {'can': true, 'steps': [2, 5], 'left': 10}})!, onRaised: () async => reloaded++))));
    expect(find.text('ما قبلهاش حد بعد'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('scheduled-raise-5')));
    await t.pump();
    expect(sent, [5]);
    expect(reloaded, 1);
  });
}
