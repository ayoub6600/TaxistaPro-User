import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:taxista/functions/functions.dart';
import 'package:taxista/functions/rider_rides.dart';
import 'package:taxista/growth/daily_gift/service_gift.dart';
import 'package:taxista/pages/onTripPage/home/live_rides_card.dart';

/// Owner 2026-12-13: several rides at the same time. The server names its newest ride; the screen shows the one he
/// is looking at, and the others wait in their cards.
Map<String, dynamic> _ride(String id, {String? captain, int started = 0, int later = 0, int done = 0}) => {
      'id': id,
      'is_later': later,
      'is_trip_start': started,
      'is_completed': done,
      'drop_address': 'شارع طرابلس، مصراتة',
      if (captain != null) ...{
        'driver_id': 5,
        'accepted_at': '10:00',
        'driverDetail': {
          'data': {'name': captain, 'car_number': '5-1234'}
        },
      },
    };

Map<String, dynamic> _user({Map? on, Map? meta, int max = 3}) => {
      'id': 1,
      'rider_active_ride_limit': 2,
      'rider_active_ride_max': max,
      'onTripRequest': on == null ? null : {'data': on},
      'metaRequest': meta == null ? null : {'data': meta},
    };

void main() {
  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    userDetails = _user();
    RiderRides.settle(userDetails, read: null, open: null);
    RiderRides.aside.clear();
    RiderRides.ended = null;
    userRequestData = {};
    activeRiderBookings = [];
  });

  test('a ride he left does not open again by itself; its card opens it', () {
    RiderRides.aside.add('a');
    final u = _user(on: _ride('a', captain: 'أحمد'));
    expect(RiderRides.settle(u, read: null, open: null), isTrue);
    expect(u['onTripRequest'], isNull);
    // asked for by its card (it is not aside any more)
    RiderRides.aside.remove('a');
    final v = _user(on: _ride('a', captain: 'أحمد'));
    expect(RiderRides.settle(v, read: 'a', open: null), isTrue);
    expect(v['onTripRequest'], isNotNull);
  });

  test('a late answer about the ride he left never touches the page he is on', () {
    RiderRides.aside.add('a');
    final u = _user(on: _ride('a', captain: 'أحمد'));
    expect(RiderRides.settle(u, read: 'a', open: 'b'), isFalse);
  });

  test('the ride on the screen stays his own: another one searching is not shown in its place', () {
    userRequestData = _ride('b');
    expect(RiderRides.reading(null), 'b');
    final u = _user(meta: _ride('c')); // b was cancelled meanwhile
    expect(RiderRides.settle(u, read: 'b', open: 'b'), isTrue);
    expect(u['metaRequest'], isNull);
    // finished: the account is read without it (the bill is closed)
    userRequestData = _ride('b', done: 1);
    expect(RiderRides.reading(null), isNull);
  });

  test('a ride opened while the account was being read is not wiped by that answer', () {
    userRequestData = _ride('b');
    expect(RiderRides.settle(_user(on: _ride('c')), read: null, open: 'b'), isFalse);
    userRequestData = _ride('b', done: 1);
    expect(RiderRides.settle(_user(), read: null, open: 'b'), isTrue);
  });

  test('one ride at a time: nothing changes', () {
    userDetails = _user(max: 1);
    RiderRides.aside.add('a');
    final u = _user(on: _ride('a'), max: 1);
    expect(RiderRides.settle(u, read: null, open: null), isTrue);
    expect(u['onTripRequest'], isNotNull);
    expect(RiderRides.reading(null), isNull);
    expect(RiderRides.canLeave, isFalse);
  });

  test('on the home page every live ride is a card; the one that finished shows its bill', () {
    final before = [_ride('a', captain: 'أحمد', started: 1), _ride('s', later: 1)];
    RiderRides.listed(const [], before);
    expect(RiderRides.aside, {'a'});
    RiderRides.listed(before, [before.last]);
    expect(RiderRides.ended, 'a');
    // the one he followed on its own page to the end showed its bill there
    RiderRides.ended = null;
    userRequestData = _ride('a', captain: 'أحمد', started: 1);
    expect(RiderRides.reading(null), 'a');
    userRequestData = {};
    RiderRides.listed(before, [before.last]);
    expect(RiderRides.ended, isNull);
    // a search that ended has no bill
    RiderRides.ended = null;
    RiderRides.listed([_ride('x')], const []);
    expect(RiderRides.ended, isNull);
  });

  test('the button says what the card says: the gift is off the fare', () {
    const gift = ServiceGiftQuote(minor: 200, words: '2 دينار');
    expect(fareAfterGift({}, 10, gift), 8);
    expect(fareAfterGift({}, 10, null), 10);
    expect(fareAfterGift({'signup_bonus_available': true, 'signup_bonus_amount': 5}, 10, gift), 5);
    expect(fareAfterGift({}, 1, gift), 0);
  });

  testWidgets('the cards: who comes, where to, one tap', (t) async {
    final opened = <String>[];
    activeRiderBookings = [_ride('a', captain: 'أحمد علي'), _ride('b'), _ride('c', captain: 'سالم', started: 1), _ride('s', later: 1)];
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Directionality(textDirection: TextDirection.rtl, child: LiveRidesCard(rides: RiderRides.live, onOpen: opened.add)))));
    expect(find.text('كابتنك أحمد في الطريق ليك'), findsOneWidget);
    expect(find.text('إلى شارع طرابلس · \u20665-1234\u2069'), findsNWidgets(2));
    expect(find.text('ندوروا على كابتن قريب منك'), findsOneWidget);
    expect(find.text('المشوار ماشي مع سالم'), findsOneWidget);
    expect(find.byKey(const ValueKey('live-ride-s')), findsNothing);
    await t.tap(find.byKey(const ValueKey('live-ride-b')));
    expect(opened, ['b']);
  });
}
