import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taxista/friend/friend_ride.dart';

void main() {
  tearDown(FriendRide.clear);

  test('owner 12-11: a friend goes in the booking as myself 0 + his number, once', () {
    final body = jsonEncode({'pick_lat': 32.3, 'vehicle_type': 'x'});
    expect(FriendRide.withFriend(body), body, reason: 'no friend: untouched');
    FriendRide.friend.value = (name: 'سالم', phone: '0912345678');
    final sent = jsonDecode(FriendRide.withFriend(body)) as Map;
    expect(sent['myself'], 0);
    expect(sent['contact_no_other'], '0912345678');
    expect(sent['pickup_poc_name'], 'سالم');
    expect(sent['pick_lat'], 32.3);
  });

  test('a phone needs 8 to 15 digits', () {
    expect(FriendRide.validPhone('091 234-5678'), isTrue);
    expect(FriendRide.validPhone('+218912345678'), isTrue);
    expect(FriendRide.validPhone('12ab'), isFalse);
  });

  testWidgets('the row asks, then names the rider with ✕', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: FriendRideRow())));
    expect(find.text('المشوار لشخص ثاني؟'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('friend-row')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('friend-name')), 'سالم');
    await t.enterText(find.byKey(const ValueKey('friend-phone')), '12');
    await t.tap(find.byKey(const ValueKey('friend-save')));
    await t.pumpAndSettle();
    expect(find.text('رقم التليفون مش صحيح.'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('friend-phone')), '0912345678');
    await t.tap(find.byKey(const ValueKey('friend-save')));
    await t.pumpAndSettle();
    expect(find.text('الراكب: سالم'), findsOneWidget);
    expect(find.textContaining('0912345678'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('friend-clear')));
    await t.pump();
    expect(find.text('المشوار لشخص ثاني؟'), findsOneWidget);
  });
}
