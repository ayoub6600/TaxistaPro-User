import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:taxista/functions/functions.dart' show choosenLanguage, languageDirection, upcomingScheduledRides;
import 'package:taxista/pages/NavigatorPages/upcoming_scheduled_rides.dart';
import 'package:taxista/trips/driver_changed.dart';
import 'package:taxista/trips/driver_changed_card.dart';

/// «تبدّل كابتن رحلتك» (board «اعطي رحلتك لكابتن» 6/6ب, approved 2026-12-05): a captain handed the
/// rider's booking to another captain; the rider is told on the home screen, says «تمام» or cancels
/// for free with the app's own scheduled cancel.
final _now = DateTime(2026, 12, 5, 21, 0);

String _raw(DateTime t) => t.toIso8601String().substring(0, 19);

Map<String, dynamic> _ride(String id,
        {Object? changed = const {'name': 'علي', 'car': 'كيا ريو فضي', 'rating': 4.9, 'at': '2026-12-05T20:40:00'},
        DateTime? start,
        String status = 'reserved',
        Object? driverId = 77}) =>
    {
      'id': id,
      'request_number': 'REQ_000800',
      'is_later': 1,
      'is_cancelled': 0,
      'is_completed': 0,
      'driver_id': driverId,
      'scheduled_status': status,
      'trip_start_time_raw': _raw(start ?? DateTime(2026, 12, 6, 7, 30)),
      if (changed != null) 'driver_changed': changed,
    };

Widget _home(List<Object?> rides, {void Function(DriverChange)? onCancel}) => MaterialApp(
      home: Scaffold(
        body: Directionality(
          textDirection: TextDirection.rtl,
          child: DriverChangedHomeCard(rides: rides, now: _now, onCancel: onCancel ?? (_) {}),
        ),
      ),
    );

void main() {
  final sent = <String>[];

  setUp(() {
    DriverChangeState.seen.value = <String>{};
    sent.clear();
    DriverChangeState.send = (id) async {
      sent.add(id);
      return true;
    };
  });

  tearDown(() => DriverChangeState.send = DriverChangeApi.seen);

  group('reading driver_changed', () {
    test('the new captain, his car and stars, and the ride\'s time', () {
      final c = DriverChange.fromRide(_ride('r1'))!;
      expect(c.requestId, 'r1');
      expect(c.name, 'علي');
      expect(c.car, 'كيا ريو فضي');
      expect(c.rating, 4.9);
      expect(c.ratingText, '4.9');
      expect(c.title(now: _now), 'تبدّل كابتن مشوارك (بكرة 7:30)');
      expect(c.details, ['الكابتن علي', 'كيا ريو فضي']);
      expect(c.canCancel, isTrue);
    });

    test('no driver_changed, or an empty / null / false one: nothing', () {
      expect(DriverChange.fromRide(_ride('r1', changed: null)), isNull);
      expect(DriverChange.fromRide({..._ride('r1'), 'driver_changed': null}), isNull);
      expect(DriverChange.fromRide({..._ride('r1'), 'driver_changed': false}), isNull);
      expect(DriverChange.fromRide({..._ride('r1'), 'driver_changed': 0}), isNull);
      expect(DriverChange.fromRide({..._ride('r1'), 'driver_changed': const []}), isNull, reason: 'PHP\'s empty array');
      expect(DriverChange.fromRide({..._ride('r1'), 'driver_changed': const {}}), isNull);
      expect(DriverChange.fromRide(null), isNull);
      expect(DriverChange.fromRide('nope'), isNull);
      expect(DriverChange.fromRide({'driver_changed': {'name': 'علي'}}), isNull, reason: 'no ride id');
    });

    test('missing fields show nothing in their place', () {
      final c = DriverChange.fromRide(_ride('r1', changed: {'name': 'علي', 'rating': null, 'car': ''}))!;
      expect(c.details, ['الكابتن علي']);
      expect(c.ratingText, isNull);
      final bare = DriverChange.fromRide({'id': 9, 'driver_changed': {'at': 'x'}})!;
      expect(bare.details, isEmpty);
      expect(bare.title(now: _now), 'تبدّل كابتن مشوارك', reason: 'no time on the ride: no «(…)»');
      expect(DriverChange.fromRide(_ride('r1', changed: {'name': 'علي', 'rating': 0}))!.ratingText, isNull);
      expect(DriverChange.fromRide(_ride('r1', changed: {'rating': '4.86'}))!.ratingText, '4.9');
    });

    test('a ride no longer waiting for its captain shows nothing', () {
      expect(DriverChange.fromRide({..._ride('r1'), 'is_cancelled': 1}), isNull);
      expect(DriverChange.fromRide({..._ride('r1'), 'is_completed': true}), isNull);
      expect(DriverChange.fromRide({..._ride('r1'), 'is_driver_started': 1}), isNull);
      expect(DriverChange.fromRide({..._ride('r1'), 'is_later': 0}), isNull, reason: 'activated: the live ride screen has it');
      for (final status in ['active', 'completed', 'cancelled', 'expired']) {
        expect(DriverChange.fromRide(_ride('r1', status: status)), isNull, reason: status);
      }
      expect(DriverChange.fromRide(_ride('r1', driverId: null)), isNull, reason: 'no captain on it any more');
    });

    test('«ready»: the list\'s cancel is closed, so only «تمام»', () {
      expect(DriverChange.fromRide(_ride('r1', status: 'ready'))!.canCancel, isFalse);
      expect(scheduledRideManageable({'scheduled_status': 'reserved'}), isTrue);
      expect(scheduledRideManageable({'scheduled_status': 'ready'}), isFalse);
      expect(scheduledRideManageable({'scheduled_status': 'active'}), isFalse);
    });

    test('today, tomorrow, a later day', () {
      String when(DateTime t) => DriverChange(requestId: '1', start: t).whenLabel(now: _now);
      expect(when(DateTime(2026, 12, 5, 22, 15)), 'اليوم 10:15');
      expect(when(DateTime(2026, 12, 6, 7, 30)), 'بكرة 7:30');
      expect(when(DateTime(2026, 12, 8, 12, 5)), 'الثلاثاء 12:05');
    });

    test('the earliest ride first, one card per ride, both lists together', () {
      final later = _ride('r2', start: DateTime(2026, 12, 7, 9, 0), changed: {'name': 'أحمد', 'at': 'a2'});
      final sooner = _ride('r1');
      expect(DriverChangeState.pending([later, sooner, {...sooner}]).map((c) => c.requestId), ['r1', 'r2']);
      expect(DriverChangeState.firstPending([later, sooner])!.name, 'علي');
      // the scheduled list has it, the open bookings list does not: still shown
      expect(DriverChangeState.firstPending([_ride('r1'), _ride('r1', changed: null)])!.requestId, 'r1');
      // either list saying the ride was cancelled wins
      expect(DriverChangeState.firstPending([_ride('r1'), {..._ride('r1', changed: null), 'is_cancelled': 1}]), isNull);
      expect(DriverChangeState.pending([{}, null, 5, _ride('r3', changed: null)]), isEmpty);
    });

    test('a second change of the same ride is a new card', () {
      final first = DriverChange.fromRide(_ride('r1'))!;
      DriverChangeState.seen.value = {first.key};
      expect(DriverChangeState.firstPending([_ride('r1')]), isNull);
      final again = _ride('r1', changed: {'name': 'سالم', 'at': '2026-12-05T21:10:00'});
      expect(DriverChangeState.firstPending([again])!.name, 'سالم');
    });
  });

  group('the home card', () {
    testWidgets('shown: title, captain · car · stars, «تمام» and «إلغاء ببلاش»', (tester) async {
      await tester.pumpWidget(_home([_ride('r1')]));
      expect(find.byKey(const ValueKey('driver-changed-card')), findsOneWidget);
      expect(find.text('تبدّل كابتن مشوارك (بكرة 7:30)'), findsOneWidget);
      final line = tester.widget<RichText>(find.descendant(of: find.byKey(const ValueKey('driver-changed-line')), matching: find.byType(RichText)).first);
      expect(line.text.toPlainText(includePlaceholders: false), 'الكابتن علي · كيا ريو فضي ·  4.9');
      expect(find.byIcon(Icons.star_rounded), findsOneWidget);
      expect(find.text('تمام'), findsOneWidget);
      expect(find.text('إلغاء ببلاش'), findsOneWidget);
      expect(Directionality.of(tester.element(find.text('تمام'))), TextDirection.rtl);
    });

    testWidgets('hidden: no driver_changed, nothing on the home screen', (tester) async {
      await tester.pumpWidget(_home([_ride('r1', changed: null), {}]));
      expect(find.byKey(const ValueKey('driver-changed-card')), findsNothing);
      expect(find.text('تمام'), findsNothing);
      await tester.pumpWidget(_home(const []));
      expect(find.byKey(const ValueKey('driver-changed-card')), findsNothing);
    });

    testWidgets('hidden: the ride was cancelled', (tester) async {
      await tester.pumpWidget(_home([{..._ride('r1'), 'is_cancelled': 1, 'scheduled_status': 'cancelled'}]));
      expect(find.byKey(const ValueKey('driver-changed-card')), findsNothing);
    });

    testWidgets('«تمام» tells the server, then hides the card', (tester) async {
      final reply = Completer<bool>();
      DriverChangeState.send = (id) {
        sent.add(id);
        return reply.future;
      };
      await tester.pumpWidget(_home([_ride('r1')]));
      await tester.tap(find.byKey(const ValueKey('driver-changed-ok')));
      await tester.pump();
      expect(sent, ['r1']);
      // waiting for the server: still there, its buttons resting
      expect(find.byKey(const ValueKey('driver-changed-card')), findsOneWidget);
      expect(find.byKey(const ValueKey('busy-line')), findsOneWidget, reason: 'the slim line under «تمام», no spinner');
      reply.complete(true);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('driver-changed-card')), findsNothing);
      expect(DriverChangeState.seen.value, contains('r1|2026-12-05T20:40:00'));
      // the same payload again (the server not read yet): stays hidden
      await tester.pumpWidget(_home([_ride('r1')]));
      expect(find.byKey(const ValueKey('driver-changed-card')), findsNothing);
    });

    testWidgets('«تمام» with no connection still hides it here', (tester) async {
      DriverChangeState.send = (id) async => throw const SocketException('offline');
      await tester.pumpWidget(_home([_ride('r1')]));
      await tester.tap(find.byKey(const ValueKey('driver-changed-ok')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('driver-changed-card')), findsNothing);
    });

    testWidgets('«تمام» on the first ride shows the next one', (tester) async {
      final next = _ride('r2', start: DateTime(2026, 12, 7, 9, 0), changed: {'name': 'أحمد', 'at': 'a2'});
      await tester.pumpWidget(_home([_ride('r1'), next]));
      expect(find.text('تبدّل كابتن مشوارك (بكرة 7:30)'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('driver-changed-ok')));
      await tester.pumpAndSettle();
      expect(find.text('تبدّل كابتن مشوارك (الاثنين 9:00)'), findsOneWidget);
      expect(sent, ['r1']);
    });

    testWidgets('«إلغاء ببلاش» hands the ride to the app\'s cancel; the card stays', (tester) async {
      DriverChange? asked;
      await tester.pumpWidget(_home([_ride('r1')], onCancel: (c) => asked = c));
      await tester.tap(find.byKey(const ValueKey('driver-changed-cancel')));
      await tester.pump();
      expect(asked?.requestId, 'r1');
      expect(sent, isEmpty);
      expect(find.byKey(const ValueKey('driver-changed-card')), findsOneWidget);
    });

    testWidgets('a «ready» ride: only «تمام»', (tester) async {
      await tester.pumpWidget(_home([_ride('r1', status: 'ready')]));
      expect(find.byKey(const ValueKey('driver-changed-ok')), findsOneWidget);
      expect(find.byKey(const ValueKey('driver-changed-cancel')), findsNothing);
    });

    testWidgets('a narrow phone: no overflow with a long name and car', (tester) async {
      tester.view.physicalSize = const Size(320 * 3, 640 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_home([
        _ride('r1', changed: {'name': 'عبدالرحمن محمد الطاهر', 'car': 'تويوتا كورولا 2019 · أبيض لؤلؤي · 5-123456', 'rating': 4.75, 'at': 'a'}),
      ]));
      expect(tester.takeException(), isNull);
      expect(find.text('إلغاء ببلاش'), findsOneWidget);
    });
  });

  group('«المشاوير القادمة»', () {
    setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
    setUp(() {
      choosenLanguage = 'ar';
      languageDirection = 'rtl';
    });
    tearDown(() {
      upcomingScheduledRides = [];
      choosenLanguage = '';
      languageDirection = '';
    });

    Map<String, dynamic> listed({Object? changed = const {'name': 'علي', 'car': 'كيا ريو فضي', 'rating': 4.9, 'at': 'a1'}}) {
      final t = DateTime.now().add(const Duration(days: 1));
      return {
        ..._ride('r1', changed: changed, start: DateTime(t.year, t.month, t.day, 7, 30)),
        'driverDetail': {'data': {'name': 'علي', 'profile_picture': null}},
      };
    }

    Future<void> open(WidgetTester tester, Widget page) async {
      tester.view.physicalSize = const Size(400 * 3, 900 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: page));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    // the page's 30 s ticker ends with it
    Future<void> close(WidgetTester tester) => tester.pumpWidget(const SizedBox());

    testWidgets('the ride shows the change; «إلغاء ببلاش» asks the list\'s own cancel question', (tester) async {
      upcomingScheduledRides = [listed()];
      await open(tester, const UpcomingScheduledRidesPage());
      expect(find.textContaining('تبدّل كابتن مشوارك'), findsOneWidget);
      expect(find.text('هل أنت متأكد من أنك تريد إلغاء المشوار؟'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('driver-changed-cancel')));
      await tester.pump();
      expect(find.text('هل أنت متأكد من أنك تريد إلغاء المشوار؟'), findsOneWidget);
      expect(find.text('نعم، ألغِ المشوار'), findsOneWidget);
      await close(tester);
    });

    testWidgets('opened by the home card\'s «إلغاء ببلاش»: the cancel question at once', (tester) async {
      upcomingScheduledRides = [listed()];
      await open(tester, const UpcomingScheduledRidesPage(cancelRideId: 'r1'));
      expect(find.text('هل أنت متأكد من أنك تريد إلغاء المشوار؟'), findsOneWidget);
      await close(tester);
    });

    testWidgets('«تمام» in the list hides it; no driver_changed shows nothing', (tester) async {
      upcomingScheduledRides = [listed()];
      await open(tester, const UpcomingScheduledRidesPage(focusRideId: 'r1'));
      await tester.tap(find.byKey(const ValueKey('driver-changed-ok')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(sent, ['r1']);
      expect(find.textContaining('تبدّل كابتن مشوارك'), findsNothing);
      await close(tester);

      DriverChangeState.seen.value = <String>{};
      upcomingScheduledRides = [listed(changed: null)];
      await open(tester, const UpcomingScheduledRidesPage());
      expect(find.byKey(const ValueKey('driver-changed-card')), findsNothing);
      expect(find.text('إلغاء المشوار'), findsOneWidget, reason: 'the ride card as before');
      await close(tester);
    });
  });

  group('the push', () {
    test('only «scheduled-ride» with driver_changed', () {
      expect(DriverChangePush.handles({'push_type': 'scheduled-ride', 'driver_changed': '1', 'request_id': '55'}), isTrue);
      expect(DriverChangePush.handles({'push_type': 'scheduled-ride', 'driver_changed': true}), isTrue);
      expect(DriverChangePush.handles({'push_type': 'scheduled-ride', 'request_id': '55'}), isFalse, reason: 'the other scheduled pushes stay as they are');
      expect(DriverChangePush.handles({'push_type': 'scheduled-ride', 'driver_changed': '0'}), isFalse);
      expect(DriverChangePush.handles({'push_type': 'scheduled-ride-offer', 'driver_changed': '1'}), isFalse);
      expect(DriverChangePush.handles(null), isFalse);
    });

    test('a tapped push opens that ride once', () {
      expect(DriverChangePush.takeOpen(), isNull);
      DriverChangePush.requestOpen({'push_type': 'scheduled-ride', 'driver_changed': '1', 'request_id': '55'});
      expect(DriverChangePush.takeOpen()?.rideId, '55');
      expect(DriverChangePush.takeOpen(), isNull);
      DriverChangePush.requestOpen({'push_type': 'scheduled-ride', 'driver_changed': '1'});
      final open = DriverChangePush.takeOpen();
      expect(open, isNotNull, reason: 'no ride id: the list still opens');
      expect(open!.rideId, isNull);
    });

    test('wired: the three push entries, the home screen and the scheduled list', () {
      String read(String path) => File(path).readAsStringSync();
      final n = read('lib/functions/notifications.dart');
      expect('DriverChangePush.handles(message.data)'.allMatches(n).length, 3);
      expect('_handleDriverChangedPush(message.data, opened: true)'.allMatches(n).length, 2);
      expect(read('lib/pages/onTripPage/map_page/map_view.dart').contains('DriverChangePush.takeOpen()'), isTrue);
      final sheet = read('lib/pages/onTripPage/map_page/map_collapsed_sheet.dart');
      expect(sheet.contains('DriverChangedHomeCard(rides: DriverChangeState.homeRides'), isTrue);
      expect(sheet.contains('UpcomingScheduledRidesPage(cancelRideId: change.requestId)'), isTrue);
      final page = read('lib/pages/NavigatorPages/upcoming_scheduled_rides.dart');
      expect(page.contains('DriverChangeState.pendingIn(item)'), isTrue);
      expect(page.contains('_askCancel(item)'), isTrue, reason: '«إلغاء ببلاش» is the list\'s own cancel question');
      expect(page.contains('cancelLaterRequest(cancelId)'), isTrue);
    });

    test('the endpoint', () {
      final src = File('lib/trips/driver_changed.dart').readAsStringSync();
      expect(src.contains("api/v1/request/scheduled/\$requestId/driver-change-seen"), isTrue);
    });

    test('plain Libyan words only', () {
      for (final path in ['lib/trips/driver_changed.dart', 'lib/trips/driver_changed_card.dart']) {
        final src = File(path).readAsStringSync();
        for (final word in ['شغال', 'أيوه', 'شو ']) {
          expect(src.contains(word), isFalse, reason: '$word in $path');
        }
      }
    });
  });
}
