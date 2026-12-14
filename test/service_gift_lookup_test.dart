import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taxista/growth/daily_gift/service_gift.dart';

/// 2026-12-14: the shared question was removed with an arrow, `whenComplete(() => _asking.remove(key))`. The arrow
/// returns the removed future - the very one being awaited - so it waited for itself and the gift never reached
/// the service card. (The captain app's voice notes hung the same way.)
void main() {
  tearDown(() => ServiceGiftLookup.preview = null);

  Widget lookup(double fare) => MaterialApp(
        home: ServiceGiftLookup(
          zoneTypeId: 'z1',
          fare: fare,
          bidding: false,
          coupon: false,
          later: false,
          builder: (_, q) => Text(q == null ? 'no gift' : 'gift ${q.words}', textDirection: TextDirection.rtl),
        ),
      );

  testWidgets('the gift the server answers reaches the card', (tester) async {
    final answer = Completer<Map<String, dynamic>?>();
    var asked = 0;
    ServiceGiftLookup.preview = () {
      asked++;
      return answer.future;
    };
    await tester.pumpWidget(lookup(18));
    expect(find.text('no gift'), findsOneWidget);
    answer.complete({'gift_minor': 500, 'gift_words': '5 دينار'});
    await tester.pumpAndSettle();
    expect(find.text('gift 5 دينار'), findsOneWidget);
    expect(asked, 1);
  });

  testWidgets('no answer, no gift, and the next fare asks again', (tester) async {
    var asked = 0;
    ServiceGiftLookup.preview = () async {
      asked++;
      return null;
    };
    await tester.pumpWidget(lookup(21));
    await tester.pumpAndSettle();
    expect(find.text('no gift'), findsOneWidget);
    await tester.pumpWidget(lookup(22));
    await tester.pumpAndSettle();
    expect(asked, 2);
  });
}
