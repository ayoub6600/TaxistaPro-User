import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation/raise_sent_burst.dart';

/// Owner 2026-12-14: a rider who raises his price should feel he did something strong.
void main() {
  test('it says how many captains just saw the new price, and never a number it does not have', () {
    expect(RaiseSentBurst.reached(null), 'وصل توا للكباتن القريبين منك');
    expect(RaiseSentBurst.reached(0), 'وصل توا للكباتن القريبين منك');
    expect(RaiseSentBurst.reached(1), 'وصل توا لكابتن قريب منك');
    expect(RaiseSentBurst.reached(2), 'وصل توا لكابتنين قريبين منك');
    expect(RaiseSentBurst.reached(4), 'وصل توا لـ 4 كباتن قريبين منك');
    expect(RaiseSentBurst.reached(14), 'وصل توا لـ 14 كابتن قريب منك');
  });

  testWidgets('it shows the new price above the screen, lets touches through, and takes itself away', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () {
                taps++;
                if (taps == 1) RaiseSentBurst.show(context, fare: '15', currency: 'د.ل', told: 4);
              },
              child: const Text('raise'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('raise'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('سعرك صار 15 د.ل'), findsOneWidget);
    expect(find.text('وصل توا لـ 4 كباتن قريبين منك'), findsOneWidget);
    await tester.tap(find.text('raise'), warnIfMissed: false);
    expect(taps, 2, reason: 'the screen under it still answers');
    await tester.pump(const Duration(milliseconds: 2500));
    await tester.pump();
    expect(find.byKey(const ValueKey('raise-sent')), findsNothing);
  });
}
