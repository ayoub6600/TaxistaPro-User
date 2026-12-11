import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taxista/search_rounds/search_rounds.dart';

void main() {
  const now = 1000;
  Map round(int n, {bool ended = false}) => {
        'v': 1, 'round': n, 'of': 3, 'seconds': 40, 'until': now + 25, 'ended': ended,
        'can_again': true, 'can_raise': true, 'step': 2, 'next_fare': 14, 'currency': 'د.ل',
      };

  test('owner 12-11: the server child, and what is left of the search', () {
    expect(SearchRounds.from({'v': 2, 'round': 1, 'of': 3, 'seconds': 40}), isNull, reason: 'a newer contract keeps today\'s screen');
    final r = SearchRounds.from(round(2))!;
    expect(r.left(now), 25);
    expect(r.totalLeft(now), 25 + 40 + 60);
    expect(SearchRounds.from(round(3, ended: true))!.totalLeft(now), 60);
  });

  testWidgets('owner 12-11: «المحاولة 2 من 3», then the three choices; «زيد وعاود» asks the server', (t) async {
    final ctrl = StreamController<Object?>();
    SearchRounds.source = (_) => ctrl.stream;
    final sent = <bool>[];
    SearchRounds.send = (id, raise) async {
      sent.add(raise);
      return null;
    };
    int? restarted;
    var later = 0;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Stack(children: [
      Positioned.fill(child: SearchRoundsLayer(rideId: 'r1', clock: () => now, onRestart: (s) => restarted = s, onLater: () async => later++)),
    ]))));
    ctrl.add(round(2));
    await t.pump();
    expect(find.text('🔄 نعاودوا في طلبك · المحاولة 2 من 3 · 25 ث'), findsOneWidget);
    ctrl.add(round(3, ended: true));
    await t.pump();
    await t.pump();
    expect(find.byKey(const ValueKey('rounds-choice')), findsOneWidget);
    expect(find.text('زيد 2 د.ل وعاود (14 د.ل)'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('rounds-raise')));
    await t.pump();
    expect(sent, [true]);
    expect(restarted, 3 * 40 + 60);
    await t.tap(find.byKey(const ValueKey('rounds-later')));
    await t.pump();
    expect(later, 1);
    await ctrl.close();
    await t.pumpWidget(const SizedBox());
  });
}
