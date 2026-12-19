import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:taxista/functions/functions.dart' show AddressList, addMidStopsToRoute;
import 'package:taxista/pages/onTripPage/map_page.dart' show addressList;
import 'package:taxista/functions/open_ride_sheet.dart';
import 'package:taxista/trips/mid_stops.dart';
import 'package:taxista/trips/open_steps.dart';
import 'package:taxista/trips/where_now_page.dart';

const _info = {'enabled': true, 'can_add': true, 'max': 3, 'left': 3, 'meter': false, 'free_minutes': 5, 'per_min': 0.5, 'max_minutes': 60, 'currency': 'د.ل'};

Future<void> _pump(WidgetTester t, Widget child, {Size size = const Size(420, 900)}) async {
  t.view.physicalSize = size * 3;
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: SingleChildScrollView(child: child)))));
}

Map<String, dynamic> _openRide({List<Map<String, dynamic>> legs = const [], Object? endAsk}) => {
      'id': 'r-9',
      'is_trip_start': 1,
      'is_completed': 0,
      'requested_currency_symbol': 'LYD',
      'open_ride': {'opening': 5, 'included_km': 2, 'per_km': 1.5, 'currency': 'LYD', 'currency_label': 'د.ل', 'wait_free_minutes': 2, 'wait_per_min': 0.5},
      'open_steps': {
        'enabled': true,
        'start': {'address': 'شارع طرابلس، مصراتة', 'at': '2026-12-05T18:02:00'},
        'legs': legs,
        'current': legs.isEmpty || legs.last['state'] == 'done' ? null : legs.last,
        'nav_max': 6,
        'end_ask_at': endAsk,
      },
    };

void main() {
  var rings = 0;
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() {
    rings = 0;
    MidStopSound.ring = () => rings++;
  });
  tearDown(MidStopState.clear);

  group('«وقفة في النص» reads', () {
    test('the rider may add a stop only when the server says so, and while stops are left', () {
      final ride = {'mid_stop': _info, 'is_completed': 0};
      expect(MidStops.canAdd(ride), isTrue);
      expect(MidStops.canAdd({'mid_stop': null}), isFalse, reason: 'feature off in this city');
      expect(MidStops.canAdd({'mid_stop': {..._info, 'can_add': false}}), isFalse);
      expect(MidStops.canAdd({'mid_stop': {..._info, 'left': 0}}), isFalse, reason: 'three stops already');
      expect(MidStops.canAdd({...ride, 'is_completed': 1}), isFalse);
    });

    test('stops come in their order; booked request_stops keep the destination as the last one', () {
      final ride = {
        'mid_stops': [
          {'id': 12, 'order': 2, 'address': 'ب'},
          {'id': 11, 'order': 1, 'address': 'أ'},
        ],
      };
      expect(MidStops.of(ride).map((s) => s['id']), [11, 12]);
      final raw = [
        {'id': 1, 'address': 'محطة'},
        {'id': 11, 'address': 'أ'},
        {'id': 30, 'address': 'ج', 'kind': 'mid'},
        {'id': 2, 'address': 'الوجهة'},
      ];
      expect(MidStops.bookedStops(raw, ride).map((s) => (s as Map)['id']), [1, 2]);
    });

    test('wording: minutes, km, the clock and the wait rule', () {
      expect(MidStops.minutes(1), 'دقيقة');
      expect(MidStops.minutes(2), 'دقيقتين');
      expect(MidStops.minutes(5), '5 دقائق');
      expect(MidStops.minutes(15), '15 دقيقة');
      expect(MidStops.km(2.3), '2.3');
      expect(MidStops.km(2.0), '2');
      expect(MidStops.clock(108), '1:48');
      expect(MidStops.waitLine(_info, 'LYD'), 'في الوقفة: أول 5 دقائق ببلاش، بعدها 0.50 د.ل للدقيقة.');
      expect(MidStops.waitLine({..._info, 'meter': true}, 'LYD'), 'في الوقفة: العداد يحسب الوقوف زي العادة.');
    });

    test('the stop\'s wait: 5 free minutes, then 0.50 a minute, never past 60', () {
      final at = DateTime(2026, 12, 5, 18);
      final stop = {'arrived_ms': at.millisecondsSinceEpoch};
      var w = MidStops.wait(stop, _info, at.add(const Duration(minutes: 3, seconds: 12)));
      expect(w.freeLeft, 108);
      expect(w.charge, 0);
      w = MidStops.wait(stop, _info, at.add(const Duration(minutes: 9, seconds: 30)));
      expect(w.paidMinutes, 4);
      expect(w.charge, 2.0);
      w = MidStops.wait(stop, _info, at.add(const Duration(hours: 3)));
      expect(w.paidMinutes, 60);
      w = MidStops.wait({...stop, 'left_ms': at.add(const Duration(minutes: 7)).millisecondsSinceEpoch}, _info, at.add(const Duration(hours: 1)));
      expect(w.paidMinutes, 2, reason: 'the wait stops when the captain leaves the stop');
    });

    test('the stop goes on the route between the pickup and the destination', () {
      addressList
        ..clear()
        ..add(AddressList(id: '1', type: 'pickup', pickup: true, address: 'الركوب', latlng: const LatLng(32.37, 15.09)))
        ..add(AddressList(id: '2', type: 'drop', pickup: false, address: 'الوجهة', latlng: const LatLng(32.39, 15.11)));
      final ride = {
        'mid_stops': [
          {'id': 11, 'order': 1, 'address': 'صيدلية النور', 'lat': 32.38, 'lng': 15.10},
        ],
      };
      addMidStopsToRoute(ride);
      addMidStopsToRoute(ride);
      expect(addressList.map((a) => a.id), ['1', 'mid-11', '2'], reason: 'once, before the destination');
      addressList.clear();
    });

    test('pushes: stop_change, open_next, open_long read the ride again; the app tells the server it answers stops', () {
      expect(StopsPush.features, containsAll(['mid_stops', 'open_steps']));
      final ride = {'id': 9};
      expect(StopsPush.isCurrent({'push_type': 'stop_change', 'request_id': '9'}, ride), isTrue);
      expect(StopsPush.isCurrent({'push_type': 'open_next', 'request_id': '9'}, ride), isTrue);
      expect(StopsPush.isCurrent({'push_type': 'open_long'}, ride), isTrue);
      expect(StopsPush.isCurrent({'push_type': 'stop_change', 'request_id': '8'}, ride), isFalse, reason: 'another ride');
      expect(StopsPush.isCurrent({'push_type': 'general'}, ride), isFalse);
    });

    test('the captain\'s pending stop comes with the ride; the map redraws when the stops change', () {
      var moved = 0;
      void count() => moved++;
      MidStopState.moved.addListener(count);
      addTearDown(() => MidStopState.moved.removeListener(count));
      MidStopState.fromRide({'id': 5, 'stop_change': {'id': 3, 'status': 'pending'}, 'mid_stops': []});
      expect(MidStopState.pending.value?['id'], 3);
      MidStopState.fromRide({'id': 5, 'stop_change': null, 'mid_stops': [{'id': 40, 'order': 1}]});
      expect(MidStopState.pending.value, isNull);
      expect(moved, 1);
      MidStopState.fromRide({'id': 5, 'stop_change': null, 'mid_stops': [{'id': 40, 'order': 1}]});
      expect(moved, 1, reason: 'nothing changed');
    });
  });

  group('«وقفة في النص» widgets', () {
    testWidgets('«+ زيد وقفة في النص · لين 3»', (t) async {
      var taps = 0;
      await _pump(t, AddMidStopRow(info: _info, onTap: () => taps++));
      expect(find.text('زيد وقفة في النص'), findsOneWidget);
      expect(find.text('لين 3'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('mid-stop-add')));
      expect(taps, 1);
      await _pump(t, AddMidStopRow(info: const {'max': 3, 'left': 2}, onTap: () {}));
      expect(find.text('باقي 2'), findsOneWidget);
    });

    testWidgets('the confirm sheet: the stop, the way, the new price and why, the wait rule, «زيد الوقفة»', (t) async {
      bool? answer;
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => answer = await showModalBottomSheet<bool>(
                context: context,
                isScrollControlled: true,
                builder: (_) => const MidStopConfirmSheet(
                  stopAddress: 'صيدلية النور، شارع بنغازي',
                  fromAddress: 'جامعة مصراتة',
                  toAddress: 'الكورنيش',
                  quote: {'fare_before': 19, 'fare_after': 22, 'extra': 3, 'extra_km': 2.3, 'meter': false, 'free_minutes': 5, 'per_min': 0.5},
                  info: _info,
                  currency: 'LYD',
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(find.text('الوقفة الجديدة'), findsOneWidget);
      expect(find.text('جامعة مصراتة ← صيدلية النور ← الكورنيش'), findsOneWidget);
      expect(find.text('السعر الجديد 22 د.ل'), findsOneWidget);
      expect(find.text('زيادة 3 د.ل لأن الطريق زاد 2.3 كم'), findsOneWidget);
      expect(find.textContaining('أول 5 دقائق ببلاش، بعدها 0.50 د.ل للدقيقة.'), findsOneWidget);
      expect(find.textContaining('الكابتن يتبلّغ وطول يتوجّه للوقفة.'), findsOneWidget);
      expect(find.text('رجوع'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('mid-stop-confirm')));
      await t.pumpAndSettle();
      expect(answer, isTrue);
    });

    testWidgets('the confirm sheet on a meter ride: no new price', (t) async {
      await _pump(t, const MidStopConfirmSheet(stopAddress: 'محل', fromAddress: 'أ', toAddress: 'ب', quote: {'meter': true}, info: _info, currency: 'LYD'));
      expect(find.text('المشوار بالعداد'), findsOneWidget);
      expect(find.textContaining('السعر الجديد'), findsNothing);
    });

    testWidgets('the captain\'s stop: the way, 15 ← 18, +2.3 كم, the two answers, the sound, and the countdown', (t) async {
      MidStopState.pending.value = {'id': 3, 'status': 'pending'};
      await _pump(
        t,
        const MidStopProposalCard(
          change: {'id': 3, 'by': 'captain', 'status': 'pending', 'address': 'صيدلية النور', 'fare_before': 15, 'fare_after': 18, 'extra': 3, 'extra_km': 2.3, 'seconds_left': 112, 'meter': false},
          currency: 'LYD',
          dropAddress: 'الكورنيش',
          info: _info,
        ),
      );
      expect(find.text('الكابتن زاد وقفة في النص'), findsOneWidget);
      expect(find.text('1:52'), findsOneWidget);
      expect(find.text('15 د.ل ← 18 د.ل'), findsOneWidget);
      expect(find.text('+2.3 كم'), findsOneWidget);
      expect(find.text('زيادة 3 د.ل'), findsOneWidget);
      expect(find.text('الكورنيش'), findsOneWidget);
      expect(find.text('مش موافق'), findsOneWidget);
      expect(find.text('موافق'), findsOneWidget);
      expect(rings, 1, reason: 'a sound with the card');
      await t.pump(const Duration(seconds: 1));
      expect(find.text('1:51'), findsOneWidget);
    });

    testWidgets('no answer in time: the card goes and nothing changes', (t) async {
      MidStopState.pending.value = {'id': 3, 'status': 'pending'};
      await _pump(t, const MidStopProposalCard(change: {'id': 3, 'address': 'محل', 'fare_before': 15, 'fare_after': 15, 'extra': 0, 'seconds_left': 2}, currency: 'LYD'));
      expect(find.text('نفس السعر 15 د.ل'), findsOneWidget);
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
      expect(MidStopState.pending.value, isNull);
    });

    testWidgets('the stop timer: the free minutes left, then the minutes and money', (t) async {
      final at = DateTime(2026, 12, 5, 18);
      var now = at.add(const Duration(minutes: 3, seconds: 12));
      await _pump(t, MidStopTimerCard(stop: {'id': 1, 'address': 'صيدلية النور', 'arrived_ms': at.millisecondsSinceEpoch, 'state': 'here'}, info: _info, currency: 'LYD', now: () => now));
      expect(find.text('باقي 1:48 ببلاش'), findsOneWidget);
      expect(find.text('3:12'), findsOneWidget);
      expect(find.textContaining('لين 60 دقيقة'), findsOneWidget);
      now = at.add(const Duration(minutes: 9, seconds: 5));
      await t.pump(const Duration(seconds: 1));
      expect(find.text('4 د × 0.50 د.ل = 2 د.ل'), findsOneWidget);
    });

    testWidgets('invoice lines: «وقفة في النص +3 د.ل» and the wait at the stop', (t) async {
      await _pump(
        t,
        const MidStopInvoiceLines(ride: {
          'requested_currency_symbol': 'LYD',
          'mid_stop': _info,
          'mid_stops': [
            {'id': 1, 'order': 1, 'address': 'صيدلية النور، شارع بنغازي', 'extra': 3, 'wait_minutes': 7, 'wait_charge': 1},
          ],
        }),
      );
      expect(find.text('وقفة في النص · صيدلية النور'), findsOneWidget);
      expect(find.text('+3 د.ل'), findsOneWidget);
      expect(find.text('انتظار في الوقفة · 7 د'), findsOneWidget);
      expect(find.text('1 د.ل'), findsOneWidget);
    });
  });

  group('«مشوار مفتوح» step by step', () {
    testWidgets('the sheet: the name, how it goes, the meter and the standing rule, the 4 steps', (t) async {
      const terms = {'city': 'مصراتة', 'opening': 5, 'included_km': 2, 'per_km': 1.5, 'currency_label': 'د.ل', 'wait_free_minutes': 2, 'wait_per_min': 0.5};
      await _pump(t, const OpenRideSheet(terms: terms));
      expect(find.text('مشوار مفتوح'), findsOneWidget);
      expect(find.text('تمشي وين تبي، وتختار المكان الجاي من التطبيق'), findsOneWidget);
      expect(find.text('المشوار داخل حدود مصراتة فقط، ولا يخرج عنها'), findsOneWidget);
      expect(find.text('الوقوف: أول دقيقتين ببلاش، بعدها 0.50 د.ل للدقيقة'), findsOneWidget);
      for (final s in ['تركب', 'تختار المكان', 'الكابتن يتوجّه', 'اللي بعده']) {
        expect(find.text(s), findsOneWidget);
      }
      await _pump(t, const OpenRideSheet(terms: {'city': 'مصراتة', 'opening': 5, 'included_km': 2, 'per_km': 1.5, 'currency_label': 'د.ل'}));
      expect(find.byKey(const ValueKey('open-ride-wait')), findsNothing, reason: 'an old server sends no standing rule');
    });

    test('the meter: opening with its km, each km after, the standing minutes after the free ones', () {
      final m = OpenMeter.of({'opening': 5, 'included_km': 2, 'per_km': 1.5, 'wait_free_minutes': 2, 'wait_per_min': 0.5}, km: 5.1, standSeconds: 4 * 60 + 20);
      expect(m.extraKm, closeTo(3.1, 1e-9));
      expect(m.distanceMoney, 4.65);
      expect(m.standMin, 4);
      expect(m.paidMin, 2);
      expect(m.standMoney, 1);
      expect(m.total, 10.65);
      expect(OpenMeter.of(const {'opening': 5, 'included_km': 2, 'per_km': 1.5}, km: 1, standSeconds: 600).total, 5, reason: 'no standing rule = no money');
      expect(OpenSteps.toPlace('مطعم الريف، شارع طرابلس'), 'لمطعم الريف');
      expect(OpenSteps.toPlace('الكورنيش'), 'للكورنيش');
    });

    testWidgets('«وين ماشي توا؟»: the chips search near the car, nearest first; «امشي لهنا» sends it', (t) async {
      final queries = <String>[];
      WhereNowPlace? sent;
      await t.pumpWidget(MaterialApp(
        home: WhereNowPage(
          rideId: 'r-9',
          meterText: 'العداد 12.40 د.ل',
          car: (lat: 32.37, lng: 15.09),
          myPlaces: const [WhereNowPlace(name: 'البيت', address: 'الزروق', lat: 32.35, lng: 15.05, km: 4.2, icon: '🏠')],
          search: (q) async {
            queries.add(q);
            return const [
              WhereNowPlace(name: 'مطعم البحر', address: 'الكورنيش', placeId: 'b', km: 3.4),
              WhereNowPlace(name: 'مطعم الريف', address: 'شارع طرابلس', placeId: 'a', km: 1.2),
            ];
          },
          resolve: (p) async => p.at(32.38, 15.10),
          send: (p) async {
            sent = p;
            return (true, '');
          },
        ),
      ));
      expect(find.text('وين ماشي توا؟'), findsOneWidget);
      expect(find.text('العداد 12.40 د.ل'), findsOneWidget);
      for (final c in ['مطاعم', 'صيدلية', 'قهوة', 'سوق', 'بنزينة']) {
        expect(find.text(c), findsOneWidget);
      }
      for (final e in ['🍽', '💊', '☕', '🛒', '⛽']) {
        expect(find.text(e), findsOneWidget);
      }
      expect(find.text('أماكنك'), findsOneWidget);
      expect(find.text('البيت'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('where-now-chip-مطاعم')));
      await t.pump(const Duration(milliseconds: 500));
      await t.pump();
      expect(queries, ['مطعم'], reason: 'one search after the pause');
      expect(find.text('قريب من السيارة'), findsOneWidget);
      final near = t.getTopLeft(find.text('مطعم الريف')).dy;
      final far = t.getTopLeft(find.text('مطعم البحر')).dy;
      expect(near, lessThan(far), reason: 'nearest to the car first');
      await t.tap(find.text('مطعم الريف'));
      await t.pump();
      expect(find.text('مطعم الريف · 1.2 كم'), findsOneWidget);
      expect(find.text('🍽'), findsWidgets);
      expect(find.text('العداد يكمّل بنفس الحساب. ما فيش سعر جديد.'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('where-now-go')));
      await t.pumpAndSettle();
      expect(sent?.name, 'مطعم الريف');
      expect(sent?.lat, 32.38);
      expect(sent?.icon, '🍽');
    });

    testWidgets('outside the city: the server\'s reason shows and nothing is sent', (t) async {
      await t.pumpWidget(MaterialApp(
        home: WhereNowPage(
          rideId: 'r-9',
          meterText: 'العداد 8 د.ل',
          myPlaces: const [WhereNowPlace(name: 'زليتن', address: 'زليتن', lat: 32.46, lng: 14.56, km: 40)],
          send: (p) async => (false, 'المكان هذا برا حدود مصراتة. الرحلة المفتوحة داخل المدينة بس.'),
        ),
      ));
      await t.tap(find.text('زليتن').first);
      await t.pump();
      await t.tap(find.byKey(const ValueKey('where-now-go')));
      await t.pump();
      expect(find.text('المكان هذا برا حدود مصراتة. الرحلة المفتوحة داخل المدينة بس.'), findsOneWidget);
      expect(find.byType(WhereNowPage), findsOneWidget, reason: 'the page stays');
    });

    test('his places: home and work first, then the recent ones, with km from the car', () {
      final places = WhereNowPage.placesOf(
        [
          {'address_name': 'Home', 'pick_address': 'الزروق، مصراتة', 'pick_lat': 32.35, 'pick_lng': 15.05},
          {'address_name': 'الشغل', 'pick_address': 'الميناء', 'pick_lat': '32.38', 'pick_lng': '15.21'},
        ],
        [
          {'address': 'سوق الثلاثاء، مصراتة', 'latlng': [32.37, 15.10]},
        ],
        (lat: 32.37, lng: 15.09),
      );
      expect(places.map((p) => p.icon), ['🏠', '💼', '🕘']);
      expect(places.last.name, 'سوق الثلاثاء');
      expect(places.first.km, isNotNull);
    });

    testWidgets('the trip sheet: going to, the meter, «وين ماشي بعدها؟», «مشوارك», «خلّص المشوار هنا»', (t) async {
      final ride = _openRide(legs: [
        {'id': 1, 'seq': 1, 'address': 'صيدلية النور', 'icon': '💊', 'state': 'done', 'arrived_at': '2026-12-05T18:10:00', 'wait_minutes': 4, 'km_at_arrival': 2.1},
        {'id': 2, 'seq': 2, 'address': 'مطعم الريف، شارع طرابلس', 'icon': '🍽', 'state': 'next', 'lat': 32.38, 'lng': 15.10},
      ]);
      await _pump(t, OpenTripPanel(ride: ride, onWhereNow: () {}, car: (lat: 32.37, lng: 15.09), meterOverride: (km: 5.1, standSeconds: 240), now: () => DateTime(2026, 12, 5, 18, 20)));
      expect(find.text('في الطريق لمطعم الريف'), findsOneWidget);
      expect(find.textContaining('توصل تقريبًا'), findsOneWidget);
      expect(find.text('العداد تقريبًا'), findsOneWidget);
      expect(find.text('10.65 د.ل'), findsOneWidget);
      expect(find.text('5.1 كم'), findsOneWidget);
      expect(find.text('وقوف 4 د'), findsOneWidget);
      expect(find.text('وين ماشي بعدها؟'), findsOneWidget);
      expect(find.text('+ زيد مكان'), findsOneWidget);
      expect(find.text('مشوارك'), findsOneWidget);
      expect(find.text('الانطلاق'), findsOneWidget);
      expect(find.text('وقفة 4 دقائق · 2.1 كم'), findsOneWidget);
      expect(find.textContaining('توا في الطريق · باقي'), findsOneWidget);
      expect(find.text('خلّص المشوار هنا'), findsOneWidget);
    });

    testWidgets('no place yet: the big «وين ماشي توا؟» card; after «خلّص المشوار هنا» the calm note', (t) async {
      var opened = 0;
      await _pump(t, OpenTripPanel(ride: _openRide(), onWhereNow: () => opened++, meterOverride: (km: 1, standSeconds: 0)));
      expect(find.text('وين ماشي توا؟'), findsOneWidget);
      expect(find.text('العداد 5 د.ل'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('open-where-now')));
      expect(opened, 1);
      await _pump(t, OpenTripPanel(ride: _openRide(endAsk: '2026-12-05T18:40:00'), onWhereNow: () {}, meterOverride: (km: 1, standSeconds: 0)));
      expect(find.byKey(const ValueKey('open-end-ask')), findsNothing);
      expect(find.text('بعتنا للكابتن إنك تبي تخلّص هنا. يوقف في بلاصة مناسبة ويخلّص المشوار.'), findsOneWidget);
    });

    testWidgets('the end: «المشوار خلص», 3 places, km, minutes, the meter lines and the total', (t) async {
      final ride = {
        ..._openRide(legs: [
          {'id': 1, 'seq': 1, 'address': 'صيدلية النور', 'icon': '💊', 'state': 'done', 'arrived_at': '2026-12-05T18:10:00', 'wait_minutes': 4, 'km_at_arrival': 2.1},
          {'id': 2, 'seq': 2, 'address': 'مطعم الريف', 'icon': '🍽', 'state': 'done', 'arrived_at': '2026-12-05T18:30:00', 'wait_minutes': 12, 'km_at_arrival': 5.1},
          {'id': 3, 'seq': 3, 'address': 'البيت، الزروق', 'state': 'here', 'arrived_at': '2026-12-05T18:55:00'},
        ]),
        'is_completed': 1,
        'payment_opt': '1',
        'driverDetail': {'data': {'name': 'محمد علي'}},
        'requestBill': {
          'data': {
            'requested_currency_symbol': 'LYD',
            'total_distance': 9.6,
            'total_time': 53,
            'base_price': 5,
            'distance_price': 11.4,
            'waiting_charge': 3,
            'calculated_waiting_time': 6,
            'waiting_charge_per_min': 0.5,
            'total_amount': 19.4,
          },
        },
      };
      await _pump(t, OpenRideInvoiceCard(ride: ride));
      expect(find.text('المشوار خلص'), findsOneWidget);
      expect(find.text('مشوار مفتوح مع الكابتن محمد'), findsOneWidget);
      expect(find.text('3 أماكن'), findsOneWidget);
      expect(find.text('9.6 كم'), findsOneWidget);
      expect(find.text('53 دقيقة'), findsOneWidget);
      expect(find.text('النهاية'), findsOneWidget);
      expect(find.text('فتح العداد (يشمل أول 2 كم)'), findsOneWidget);
      expect(find.text('7.6 كم زيادة × 1.50'), findsOneWidget);
      expect(find.text('المجموع · نقدًا'), findsOneWidget);
      expect(find.text('19.40 د.ل'), findsOneWidget);
    });
  });
}
