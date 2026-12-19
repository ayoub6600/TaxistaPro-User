import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' show CameraPosition, LatLng;
import 'package:taxista/pages/onTripPage/booking_confirmation/waiting/waiting_camera.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation/waiting/waiting_screen.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation/waiting/waiting_search.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation/waiting/waiting_sheet.dart';

/// The rider's «واحد واحد» waiting screen (board approved 2026-12-03): what the
/// server's requests/<id>/search child turns into, and today's screen whenever
/// there is no such child or one this app cannot read.
const _pickup = LatLng(32.3754, 15.0925);
final _now = DateTime.fromMillisecondsSinceEpoch(1796306887 * 1000);
const _until = 1796306887 + 14; // 14 s of a 20 s turn left

Map<Object?, Object?> _car(double lat, double lng, [int bearing = 0]) => {'lat': lat, 'lng': lng, 'bearing': bearing};

/// as the Firebase plugin hands it over (ints where the JSON had whole numbers)
Map<Object?, Object?> _turn1() => {
      'v': 1,
      'stage': 'turn',
      'turn': 1,
      'seconds': 20,
      'until': _until,
      'car': _car(32.3862, 15.0925, 225),
      'km': 1.2,
      'min': 4,
      'others': [_car(32.3934, 15.0925, 270), _car(32.4204, 15.0925, 315)],
    };

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('the server child', () {
    test('a turn: the car that rings, its 20 s, how far, the near cars dimmed', () {
      final s = WaitingSearch.fromRtdb(_turn1())!;
      expect(s.stage, WaitingStage.turn);
      expect([s.turn, s.seconds, s.until], [1, 20, _until]);
      expect(s.car, const WaitingCar(32.3862, 15.0925, 225));
      expect([s.km, s.minutes], [1.2, 4]);
      expect(s.ringing, [const WaitingCar(32.3862, 15.0925, 225)]);
      expect(s.dimmed, hasLength(2));
      expect(s.framed, [s.car], reason: 'the camera: the rider and the car that rings');
    });

    test('owner 12-12: a captain finishing a trip near the rider: his minutes left are said, then when he comes', () {
      final s = WaitingSearch.fromRtdb({..._turn1(), 'busy': 5, 'min': 9})!;
      expect(s.title(), 'طلبك يرن عند كابتن يكمّل في مشوار قريب منك');
      expect(s.subtitle(), 'باقيله 5 دقايق · يوصلك في 9 دقايق');
      expect(WaitingSearch.fromRtdb(_turn1())!.title(), 'طلبك يرن عند أقرب كابتن', reason: 'a free captain as before');
    });

    test('everyone: how many captains have it, their cars ring, the rest dimmed; a gapped list comes as a map', () {
      final s = WaitingSearch.fromRtdb({
        'v': '1',
        'stage': 'everyone',
        'count': 5,
        'cars': {'10': _car(32.40, 15.10), '0': _car(32.38, 15.09), '2': _car(32.39, 15.08)},
        'others': [_car(32.41, 15.11)],
      })!;
      expect(s.stage, WaitingStage.everyone);
      expect(s.count, 5);
      expect(s.ringing.map((c) => c.lat), [32.38, 32.39, 32.40], reason: 'nearest first, by the list index');
      expect(s.dimmed, [const WaitingCar(32.41, 15.11)]);
      expect(s.chip(), '5 كباتن يشوفوه تو');
    });

    test('accepted: the winner, how far and how long', () {
      final s = WaitingSearch.fromRtdb({'v': 1, 'stage': 'accepted', 'car': _car(32.4204, 15.0925, 315), 'km': 5, 'min': 13})!;
      expect(s.stage, WaitingStage.accepted);
      expect(s.car, const WaitingCar(32.4204, 15.0925, 315));
      expect(s.subtitle(), 'يوصلك في 13 دقيقة · 5 كم');
      expect(s.ringing, isEmpty);
      expect(s.dimmed, isEmpty);
    });

    test('no child, another version, an unknown stage or a turn without its clock: today\'s screen stays', () {
      expect(WaitingSearch.fromRtdb(null), isNull, reason: 'offers, other dispatch modes, an older server');
      expect(WaitingSearch.fromRtdb('turn'), isNull);
      expect(WaitingSearch.fromRtdb(const []), isNull);
      expect(WaitingSearch.fromRtdb({..._turn1(), 'v': 2}), isNull, reason: 'a newer contract than this app reads');
      expect(WaitingSearch.fromRtdb({..._turn1()}..remove('v')), isNull);
      expect(WaitingSearch.fromRtdb({..._turn1(), 'stage': 'waves'}), isNull);
      expect(WaitingSearch.fromRtdb({..._turn1()}..remove('until')), isNull);
      expect(WaitingSearch.fromRtdb({..._turn1(), 'seconds': 0}), isNull);
    });

    test('a place that is not one is left out, never drawn at 0,0', () {
      final s = WaitingSearch.fromRtdb({
        ..._turn1(),
        'car': {'lat': 0, 'lng': 0},
        'others': [_car(32.39, 15.09), 'x', {'lat': 'north'}, _car(91, 15)],
      })!;
      expect(s.car, isNull);
      expect(s.ringing, isEmpty);
      expect(s.dimmed, [const WaitingCar(32.39, 15.09)]);
    });

    test('after the accept: the server\'s car, else the car whose turn it was, else where the captain is', () {
      final turn = WaitingSearch.fromRtdb(_turn1())!;
      expect(turn.accepted().car, turn.car);
      expect(turn.accepted().subtitle(), 'يوصلك في 4 دقايق · 1.2 كم');
      final all = WaitingSearch.fromRtdb({'v': 1, 'stage': 'everyone', 'count': 3})!;
      expect(all.accepted().car, isNull, reason: 'any of them could have taken it');
      expect(all.accepted(where: const WaitingCar(32.4, 15.1)).car, const WaitingCar(32.4, 15.1));
      expect(all.accepted().subtitle(), '', reason: 'no distance known: no line');
      final server = WaitingSearch.fromRtdb({'v': 1, 'stage': 'accepted', 'car': _car(32.42, 15.09)})!;
      expect(server.accepted(where: const WaitingCar(1, 1)).car, const WaitingCar(32.42, 15.09));
    });
  });

  group('what the rider reads (the board)', () {
    test('titles, lines, the bubble and the chip', () {
      final turn1 = WaitingSearch.fromRtdb(_turn1())!;
      final turn2 = WaitingSearch.fromRtdb({..._turn1(), 'turn': 2, 'seconds': 10, 'km': 1.7, 'min': 5})!;
      final all = WaitingSearch.fromRtdb({'v': 1, 'stage': 'everyone', 'count': 5})!;
      expect(turn1.title(), 'طلبك يرن عند أقرب كابتن');
      expect(turn1.subtitle(), 'على بعد 1.2 كم · يوصلك في 4 دقايق');
      expect(turn2.title(), 'طلبك يرن عند الكابتن اللي بعده');
      expect(turn2.subtitle(), 'على بعد 1.7 كم · يوصلك في 5 دقايق');
      expect(all.title(), 'طلبك عند كل الكباتن القريبين');
      expect(all.subtitle(), 'أول واحد يقبل ياخذ المشوار');
      expect(turn1.accepted().title(), 'قبل طلبك وجاي لك');
      expect(WaitingSearch.bubble(14), 'يرن عنده · 14 ث');
      expect(turn1.chip(), isNull, reason: 'the count only at the all-captains stage');
    });

    test('Arabic counts', () {
      String? chip(int n) => WaitingSearch(stage: WaitingStage.everyone, count: n).chip();
      expect(chip(0), isNull, reason: 'nobody near: no chip');
      expect(chip(1), 'كابتن واحد يشوفه تو');
      expect(chip(2), 'كابتنين يشوفوه تو');
      expect(chip(7), '7 كباتن يشوفوه تو');
      expect(chip(14), '14 كابتن يشوفوه تو');
      expect([waitingMinutes(1), waitingMinutes(2), waitingMinutes(4), waitingMinutes(13)],
          ['دقيقة', 'دقيقتين', '4 دقايق', '13 دقيقة']);
      expect([waitingKm(0.8), waitingKm(1.25), waitingKm(5.0), waitingKm(9.96), waitingKm(12.4)], ['0.8', '1.3', '5', '10', '12']);
    });

    test('never the words the owner does not use', () {
      final all = <String>[
        for (final s in [
          WaitingSearch.fromRtdb(_turn1())!,
          WaitingSearch.fromRtdb({..._turn1(), 'turn': 2})!,
          for (final n in [1, 2, 5, 14]) WaitingSearch(stage: WaitingStage.everyone, count: n),
          WaitingSearch.fromRtdb(_turn1())!.accepted(),
        ]) ...[s.title(), s.subtitle(), s.chip() ?? ''],
        WaitingSearch.bubble(9),
        ...WaitingSteps.labelsAr,
      ];
      for (final word in ['شغال', 'أيوه', 'شو']) {
        expect(all.where((t) => t.split(RegExp(r'[\s·]+')).contains(word)), isEmpty, reason: word);
      }
    });

    test('the 4-step bar: nearest, next, everyone, then all four lit on accept', () {
      final turn1 = WaitingSearch.fromRtdb(_turn1())!;
      expect(turn1.step, 0);
      expect(WaitingSearch.fromRtdb({..._turn1(), 'turn': 2})!.step, 1);
      expect(const WaitingSearch(stage: WaitingStage.everyone).step, 2);
      expect(turn1.accepted().step, 4);
    });

    test('the seconds and the ring drain with the clock, never below 0 nor above the turn', () {
      final s = WaitingSearch.fromRtdb(_turn1())!;
      expect(s.secondsLeft(_now), 14);
      expect(s.fractionLeft(_now), closeTo(0.7, 1e-9));
      expect(s.secondsLeft(_now.add(const Duration(milliseconds: 13200))), 1);
      expect(s.secondsLeft(_now.add(const Duration(seconds: 40))), 0);
      expect(s.fractionLeft(_now.add(const Duration(seconds: 40))), 0);
      expect(s.secondsLeft(_now.subtract(const Duration(minutes: 5))), 20, reason: 'a phone clock behind the server');
    });
  });

  group('the camera', () {
    const size = Size(390, 844);
    const padding = EdgeInsets.only(top: 131, bottom: 380);

    test('a place and back; the camera target sits in the middle of the padded map', () {
      for (final p in const [LatLng(32.3754, 15.0925), LatLng(-33.9, 151.2), LatLng(0, 0)]) {
        final back = worldToLatLng(worldPoint(p));
        expect(back.latitude, closeTo(p.latitude, 1e-9));
        expect(back.longitude, closeTo(p.longitude, 1e-9));
      }
      const view = MapView(camera: CameraPosition(target: _pickup, zoom: 15), size: size, padding: padding);
      expect(view.project(_pickup), const Offset(195, 131 + (844 - 131 - 380) / 2));
      // one zoom level = twice the distance on screen
      const car = LatLng(32.3862, 15.0925);
      final d15 = view.project(car) - view.anchor;
      final d16 = const MapView(camera: CameraPosition(target: _pickup, zoom: 16), size: size, padding: padding).project(car) - view.anchor;
      expect(d16.dy, closeTo(2 * d15.dy, 1e-6));
      expect(d15.dy, lessThan(0), reason: 'north is up');
    });

    test('the rider and the ringing car fit above the sheet, room on top for the bubble', () {
      final turn = WaitingSearch.fromRtdb(_turn1())!;
      final points = WaitingTurnsScreen.framedPoints(turn, _pickup);
      expect(points, [_pickup, const LatLng(32.3862, 15.0925)]);
      final camera = fitCamera(points, size, padding);
      final view = MapView(camera: camera, size: size, padding: padding);
      for (final p in points) {
        final at = view.project(p);
        expect(at.dx, inInclusiveRange(48, 390 - 48));
        expect(at.dy, inInclusiveRange(131 + 74, 844 - 380 - 30), reason: 'the bubble sits 74 above the car');
      }
    });

    test('every near car at the all-captains stage: the map zooms out; one car next to the rider: not too close', () {
      final turn = fitCamera(WaitingTurnsScreen.framedPoints(WaitingSearch.fromRtdb(_turn1())!, _pickup), size, padding);
      final everyone = WaitingSearch.fromRtdb({
        'v': 1,
        'stage': 'everyone',
        'count': 3,
        'cars': [_car(32.3862, 15.0925), _car(32.3934, 15.0725), _car(32.4204, 15.1125)],
      })!;
      final all = fitCamera(WaitingTurnsScreen.framedPoints(everyone, _pickup), size, padding);
      expect(all.zoom, lessThan(turn.zoom));
      final view = MapView(camera: all, size: size, padding: padding);
      for (final c in everyone.cars) {
        final at = view.project(LatLng(c.lat, c.lng));
        expect(at.dy, inInclusiveRange(131, 844 - 380), reason: 'every ringing car above the sheet');
      }
      final next = fitCamera([_pickup, const LatLng(32.3756, 15.0926)], size, padding);
      expect(next.zoom, 16.5);
    });
  });

  group('the screen', () {
    final turn1 = WaitingSearch.fromRtdb(_turn1())!;

    Future<void> phone(WidgetTester t) async {
      t.view.physicalSize = const Size(1170, 2532);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
    }

    Widget app(Widget child) => MaterialApp(home: Scaffold(body: child));

    testWidgets('the sheet of a turn: title, distance, 4 steps, price and «⋮»', (t) async {
      await phone(t);
      var menu = 0;
      await t.pumpWidget(app(Align(
        alignment: Alignment.bottomCenter,
        child: WaitingSheet(search: turn1, price: '10.00 د.ل', onMore: () => menu++),
      )));
      expect(find.text('طلبك يرن عند أقرب كابتن'), findsOneWidget);
      expect(find.text('على بعد 1.2 كم · يوصلك في 4 دقايق'), findsOneWidget);
      for (final label in WaitingSteps.labelsAr) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('سعر المشوار'), findsOneWidget);
      expect(find.text('10.00 د.ل'), findsOneWidget);
      expect(find.textContaining('يشوفوه'), findsNothing);
      // «إلغاء» is no longer in the price row (owner 2026-12-05): it is behind «⋮»
      expect(find.text('إلغاء'), findsNothing);
      await t.tap(find.byIcon(Icons.more_vert_rounded));
      expect(menu, 1);
    });

    testWidgets('everyone: the count chip; the games slot keeps its place', (t) async {
      await phone(t);
      await t.pumpWidget(app(const Align(
        alignment: Alignment.bottomCenter,
        child: WaitingSheet(
          search: WaitingSearch(stage: WaitingStage.everyone, count: 5),
          price: '10.00 د.ل',
          games: Text('العب وأنت تستنى'),
        ),
      )));
      expect(find.text('طلبك عند كل الكباتن القريبين'), findsOneWidget);
      expect(find.text('5 كباتن يشوفوه تو'), findsOneWidget);
      expect(find.text('العب وأنت تستنى'), findsOneWidget);
    });

    testWidgets('accepted: ✓, «قبل طلبك وجاي لك», the captain next; no price, no «⋮»', (t) async {
      await phone(t);
      await t.pumpWidget(app(Align(
        alignment: Alignment.bottomCenter,
        child: WaitingSheet(search: turn1.accepted(), price: '10.00 د.ل', onMore: () {}),
      )));
      await t.pumpAndSettle();
      expect(find.text('قبل طلبك وجاي لك'), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(find.text('بعد لحظة تطلعلك بيانات الكابتن والسيارة ورقم اللوحة'), findsOneWidget);
      expect(find.text('إلغاء'), findsNothing);
      expect(find.byIcon(Icons.more_vert_rounded), findsNothing);
      expect(find.text('سعر المشوار'), findsNothing);
    });

    /// the host as the booking screen is: the map padding follows the sheet, the camera goes where asked
    final sheet = ValueNotifier<double>(300);
    setUp(() => sheet.value = 300);
    Widget host(WaitingSearch search, ValueNotifier<CameraPosition?> camera, List<CameraPosition> asked) {
      return app(ValueListenableBuilder<double>(
        valueListenable: sheet,
        builder: (context, height, _) => WaitingTurnsScreen(
          search: search,
          camera: camera,
          mapPadding: EdgeInsets.only(top: 131, bottom: height),
          pickup: _pickup,
          price: '10.00 د.ل',
          clock: () => _now,
          animate: false,
          onSheetHeight: (h) => sheet.value = h,
          onCamera: (c) {
            asked.add(c);
            camera.value = c;
          },
        ),
      ));
    }

    Iterable<Opacity> cars(WidgetTester t, double opacity) => t
        .widgetList<Opacity>(find.byType(Opacity))
        .where((o) => o.opacity == opacity && find.descendant(of: find.byWidget(o), matching: find.byType(Image)).evaluate().isNotEmpty);

    testWidgets('a turn on the map: the camera frames the rider and the car, «يرن عنده · 14 ث», the others dimmed', (t) async {
      await phone(t);
      final camera = ValueNotifier<CameraPosition?>(null);
      final asked = <CameraPosition>[];
      final withFar = WaitingSearch.fromRtdb({
        ..._turn1(),
        'others': [..._turn1()['others']! as List, _car(32.6500, 15.0925)],
      })!;
      await t.pumpWidget(host(withFar, camera, asked));
      expect(find.byType(Image), findsNothing, reason: 'nothing over the map before the camera is known');
      await t.pump();
      await t.pump();
      await t.pump();
      expect(asked, hasLength(1), reason: 'once the map took the sheet\'s height');
      expect(find.text('يرن عنده · 14 ث'), findsOneWidget);
      expect(cars(t, 1), hasLength(1));
      expect(cars(t, 0.35), hasLength(2), reason: 'the near cars dimmed around; the one 30 km up is off the map, not drawn');

      // the next captain's turn: the camera glides to his car
      final turn2 = WaitingSearch.fromRtdb({..._turn1(), 'turn': 2, 'seconds': 10, 'until': _until - 7, 'car': _car(32.3800, 15.0800)})!;
      await t.pumpWidget(host(turn2, camera, asked));
      await t.pump();
      await t.pump();
      expect(asked, hasLength(2));
      expect(find.text('يرن عنده · 7 ث'), findsOneWidget);
      expect(find.text('طلبك يرن عند الكابتن اللي بعده'), findsOneWidget);
      // the same turn again (a rebuild): the camera stays
      await t.pumpWidget(host(turn2, camera, asked));
      await t.pump();
      expect(asked, hasLength(2));
    });

    testWidgets('everyone rings; the accept: one green car with ✓, nothing dimmed', (t) async {
      await phone(t);
      final camera = ValueNotifier<CameraPosition?>(null);
      final asked = <CameraPosition>[];
      final all = WaitingSearch.fromRtdb({
        'v': 1,
        'stage': 'everyone',
        'count': 3,
        'cars': [_car(32.3862, 15.0925), _car(32.3934, 15.0725), _car(32.4204, 15.1125)],
        'others': [_car(32.3700, 15.1000)],
      })!;
      await t.pumpWidget(host(all, camera, asked));
      await t.pump();
      await t.pump();
      await t.pump();
      expect(cars(t, 1), hasLength(3));
      expect(cars(t, 0.35), hasLength(1));
      expect(find.textContaining('يرن عنده'), findsNothing, reason: 'no countdown at the all-captains stage');
      expect(find.text('3 كباتن يشوفوه تو'), findsOneWidget);

      await t.pumpWidget(host(WaitingSearch.fromRtdb({'v': 1, 'stage': 'accepted', 'car': _car(32.3934, 15.0725), 'km': 2, 'min': 6})!, camera, asked));
      await t.pumpAndSettle();
      expect(cars(t, 1), hasLength(1));
      expect(cars(t, 0.35), isEmpty);
      expect(find.byIcon(Icons.check_rounded), findsNWidgets(2), reason: 'on the car and in the sheet');
      expect(find.text('قبل طلبك وجاي لك'), findsOneWidget);
      expect(asked, hasLength(2), reason: 'from every car to the rider and the winner, once');
      final view = MapView(camera: asked.last, size: const Size(390, 844), padding: EdgeInsets.only(top: 131, bottom: sheet.value));
      for (final p in const [_pickup, LatLng(32.3934, 15.0725)]) {
        final at = view.project(p);
        expect(at.dx, inInclusiveRange(48, 390 - 48));
        expect(at.dy, inInclusiveRange(131 + 74, 844 - sheet.value - 30));
      }
    });
  });
}
