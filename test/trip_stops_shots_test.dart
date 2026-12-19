// Renders «وقفة في النص» and «رحلة مفتوحة» step by step on the rider's screens to PNG for review (not a
// regression test). Skipped unless SHOTS_OUT is set:
//   SHOTS_OUT=/path/to/dir flutter test test/trip_stops_shots_test.dart --tags shots
// The map is a drawing (Google Maps does not draw in tests); the cards are the app's own widgets.
@Tags(['shots'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:taxista/functions/open_ride_sheet.dart';
import 'package:taxista/trips/mid_stops.dart';
import 'package:taxista/trips/open_steps.dart';
import 'package:taxista/trips/where_now_page.dart';

final String? _out = Platform.environment['SHOTS_OUT'];

Future<void> _fonts() async {
  Future<void> load(String family, String path) async {
    final file = File(path);
    if (!file.existsSync()) return;
    try {
      await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())))).load();
    } catch (_) {}
  }

  final root = Platform.environment['FLUTTER_ROOT'] ?? '/opt/homebrew/Caskroom/flutter/3.32.4/flutter';
  await load('MaterialIcons', '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  const both = '/System/Library/Fonts/Supplemental/Arial Unicode.ttf';
  for (final name in ['Cairo', 'Cairo_regular', 'Cairo_500', 'Cairo_600', 'Cairo_700', 'Cairo_800', 'Cairo_900', 'NotoSans', 'NotoSans_700', 'NotoSans_800', 'NotoSans_900', 'Roboto', 'SFArabic']) {
    await load(name, both);
  }
  await load('Emoji', '/System/Library/Fonts/Apple Color Emoji.ttc');
}

final GlobalKey _frame = GlobalKey();

Future<void> _shot(WidgetTester t, Widget body, String name, {Future<void> Function()? then}) async {
  t.view.physicalSize = const Size(1179, 2556);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  debugDisableShadows = false; // real shadows, not the test's black outlines (set back below)
  await t.pumpWidget(RepaintBoundary(
    key: _frame,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Cairo', fontFamilyFallback: const ['Emoji'], useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff0873FF)).copyWith(primary: const Color(0xff0873FF), surface: Colors.white)),
      home: Directionality(textDirection: TextDirection.rtl, child: body),
    ),
  ));
  await t.pump(const Duration(milliseconds: 200));
  if (then != null) await then();
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 120));
  }
  await t.runAsync(() async {
    final image = await (_frame.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
  debugDisableShadows = true;
}

const _info = {'enabled': true, 'can_add': true, 'max': 3, 'left': 2, 'meter': false, 'free_minutes': 5, 'per_min': 0.5, 'max_minutes': 60, 'currency': 'د.ل'};

/// a drawn street map: blocks, a main road, the route through the given points (fractions of the box)
class _Map extends StatelessWidget {
  const _Map({required this.route, this.marks = const []});

  final List<Offset> route;
  final List<(Offset, Widget)> marks;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) => Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(child: CustomPaint(painter: _MapPainter(route))),
          for (final m in marks)
            Positioned(left: m.$1.dx * c.maxWidth - 20, top: m.$1.dy * c.maxHeight - 20, width: 40, height: 40, child: Center(child: m.$2)),
        ]),
      );
}

class _MapPainter extends CustomPainter {
  _MapPainter(this.route);

  final List<Offset> route;

  @override
  void paint(Canvas canvas, Size s) {
    canvas.drawRect(Offset.zero & s, Paint()..color = const Color(0xffEEF1F5));
    final block = Paint()..color = const Color(0xffE2E7EE);
    for (var y = 0.0; y < s.height; y += 92) {
      for (var x = ((y ~/ 92).isEven ? 0.0 : -40.0); x < s.width; x += 118) {
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x + 14, y + 14, 90, 64), const Radius.circular(8)), block);
      }
    }
    final road = Paint()
      ..color = Colors.white
      ..strokeWidth = 14
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(0, s.height * .62), Offset(s.width, s.height * .48), road);
    canvas.drawLine(Offset(s.width * .3, 0), Offset(s.width * .42, s.height), road);
    canvas.drawRect(Rect.fromLTWH(s.width * .66, s.height * .08, s.width * .28, s.height * .16), Paint()..color = const Color(0xffD4EFD9));
    canvas.drawRect(Rect.fromLTWH(0, s.height * .86, s.width, s.height * .14), Paint()..color = const Color(0xffCFE3F7));
    if (route.length > 1) {
      final p = Path()..moveTo(route.first.dx * s.width, route.first.dy * s.height);
      for (final o in route.skip(1)) {
        p.lineTo(o.dx * s.width, o.dy * s.height);
      }
      canvas.drawPath(
          p,
          Paint()
            ..color = const Color(0xff1677FF)
            ..strokeWidth = 6
            ..style = PaintingStyle.stroke
            ..strokeJoin = StrokeJoin.round
            ..strokeCap = StrokeCap.round);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

Widget _dot(Color c, String label) => Container(
      width: 30,
      height: 30,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)]),
      child: Text(label, style: const TextStyle(fontSize: 13, color: Colors.white)),
    );

const Widget _car = Text('🚕', style: TextStyle(fontSize: 26));

/// the ride screen: the map, then the white sheet with its cards
Widget _rideScreen({required Widget map, required String title, required String line, required List<Widget> cards, double mapShare = .36}) =>
    Scaffold(
      backgroundColor: const Color(0xffEEF1F5),
      body: LayoutBuilder(
        builder: (context, c) => Stack(children: [
          Positioned(left: 0, right: 0, top: 0, height: c.maxHeight * (mapShare + .06), child: map),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            top: c.maxHeight * mapShare,
            child: Container(
              decoration: const BoxDecoration(color: Color(0xffF6F8FB), borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 10, 16, 30), children: [
                Center(child: Container(width: 60, height: 5, decoration: BoxDecoration(color: const Color(0xffCBD5E1), borderRadius: BorderRadius.circular(5)))),
                const SizedBox(height: 10),
                Text(title, style: GoogleFonts.cairo(fontSize: 21, fontWeight: FontWeight.w800, color: const Color(0xff102A56))),
                Text(line, style: GoogleFonts.cairo(fontSize: 13, color: const Color(0xff7B8BA8))),
                const SizedBox(height: 12),
                for (final w in cards) ...[w, const SizedBox(height: 12)],
              ]),
            ),
          ),
        ]),
      ),
    );

Widget _card(Widget child) => Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22), border: Border.all(color: const Color(0x11102A56))),
      child: child,
    );

/// the trip card as on the ride sheet: «من», the stop rows, «+ زيد وقفة في النص», «إلى»
Widget _routeCard(List<Map<String, dynamic>> stops, {bool add = true}) {
  Widget row(Color dot, Widget body, {bool last = false}) => IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 18,
            child: Column(children: [
              const SizedBox(height: 5),
              if (dot != Colors.transparent)
                Container(width: 11, height: 11, decoration: BoxDecoration(shape: BoxShape.circle, color: dot, border: Border.all(color: Colors.white, width: 2)))
              else
                const SizedBox(height: 11),
              if (!last) Expanded(child: Container(width: 2, margin: const EdgeInsets.symmetric(vertical: 3), color: const Color(0x1F102A56))),
            ]),
          ),
          const SizedBox(width: 10),
          Expanded(child: Padding(padding: EdgeInsets.only(bottom: last ? 0 : 12), child: body)),
        ]),
      );
  Widget place(String label, String address) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: GoogleFonts.cairo(fontSize: 11.5, fontWeight: FontWeight.w700, color: const Color(0x80102A56))),
        Text(address, style: GoogleFonts.cairo(fontSize: 13.5, fontWeight: FontWeight.w700, color: const Color(0xff102A56))),
      ]);
  final firstNext = stops.indexWhere((s) => s['state'] == 'next');
  return _card(Column(children: [
    row(const Color(0xff16A34A), place('من', 'جامعة مصراتة، شارع الجامعة')),
    for (var i = 0; i < stops.length; i++)
      row(stops[i]['state'] == 'done' ? const Color(0xffCBD5E1) : const Color(0xffF59E0B), MidStopRouteRow(stop: stops[i], index: i, first: i == firstNext)),
    if (add) row(Colors.transparent, AddMidStopRow(info: {..._info, 'left': 3 - stops.length}, onTap: () {})),
    row(const Color(0xffE0243A), place('إلى', 'الكورنيش، مصراتة'), last: true),
  ]));
}

Widget _fare(String amount, String sub) => _card(Row(children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('سعر المشوار', style: GoogleFonts.cairo(fontSize: 12, fontWeight: FontWeight.w700, color: const Color(0xff7B8BA8))),
          Text(sub, style: GoogleFonts.cairo(fontSize: 12, color: const Color(0xff7B8BA8))),
        ]),
      ),
      Text(amount, style: GoogleFonts.cairo(fontSize: 20, fontWeight: FontWeight.w900, color: const Color(0xff102A56))),
    ]));

Map<String, dynamic> _openRide(List<Map<String, dynamic>> legs) => {
      'id': 'r-9',
      'is_trip_start': 1,
      'requested_currency_symbol': 'LYD',
      'open_ride': {'opening': 5, 'included_km': 2, 'per_km': 1.5, 'currency': 'LYD', 'currency_label': 'د.ل', 'wait_free_minutes': 2, 'wait_per_min': 0.5},
      'open_steps': {
        'enabled': true,
        'start': {'address': 'شارع طرابلس، مصراتة', 'at': '2026-12-05T18:02:00'},
        'legs': legs,
        'current': legs.isEmpty ? null : legs.last,
        'nav_max': 6,
        'end_ask_at': null,
      },
    };

void main() {
  final skip = _out == null;
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    MidStopSound.ring = () {};
    await _fonts();
  });

  testWidgets('rider_add_stop_sheet', (t) async {
    await _shot(
      t,
      Stack(children: [
        Positioned.fill(
          child: _rideScreen(
            map: const _Map(route: [Offset(.2, .75), Offset(.5, .5), Offset(.8, .2)], marks: [(Offset(.2, .75), _car)]),
            title: 'في الطريق إلى وجهتك',
            line: 'الكابتن محمد · تويوتا كورولا بيضاء',
            cards: [_fare('19 د.ل', 'نقدًا للكابتن'), _routeCard(const [])],
          ),
        ),
        Positioned.fill(child: Container(color: Colors.black38)),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Material(
            color: Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            child: Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 20),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(width: 42, height: 5, margin: const EdgeInsets.only(bottom: 12), decoration: BoxDecoration(color: const Color(0xffE3E9F2), borderRadius: BorderRadius.circular(9))),
                const MidStopConfirmSheet(
                  stopAddress: 'صيدلية النور، شارع بنغازي',
                  fromAddress: 'جامعة مصراتة',
                  toAddress: 'الكورنيش',
                  quote: {'fare_before': 19, 'fare_after': 22, 'extra': 3, 'extra_km': 2.3, 'meter': false, 'free_minutes': 5, 'per_min': 0.5},
                  info: _info,
                  currency: 'LYD',
                ),
              ]),
            ),
          ),
        ),
      ]),
      'rider_add_stop_sheet',
    );
  }, skip: skip);

  testWidgets('rider_stop_accept_sheet', (t) async {
    MidStopState.pending.value = {'id': 3};
    await _shot(
      t,
      Stack(children: [
        Positioned.fill(
          child: _rideScreen(
            map: const _Map(route: [Offset(.2, .75), Offset(.5, .5), Offset(.8, .2)], marks: [(Offset(.3, .66), _car)]),
            title: 'في الطريق إلى وجهتك',
            line: 'الكابتن محمد · تويوتا كورولا بيضاء',
            cards: [_fare('15 د.ل', 'نقدًا للكابتن'), _routeCard(const [])],
          ),
        ),
        const Positioned(
          top: 70,
          left: 16,
          right: 16,
          child: MidStopProposalCard(
            change: {'id': 3, 'by': 'captain', 'status': 'pending', 'address': 'صيدلية النور، شارع بنغازي', 'fare_before': 15, 'fare_after': 18, 'extra': 3, 'extra_km': 2.3, 'seconds_left': 112, 'meter': false},
            currency: 'LYD',
            dropAddress: 'الكورنيش، مصراتة',
            info: _info,
          ),
        ),
      ]),
      'rider_stop_accept_sheet',
    );
    MidStopState.clear();
  }, skip: skip);

  testWidgets('rider_stop_on_map', (t) async {
    final now = DateTime.now();
    final stop = {
      'id': 11,
      'order': 1,
      'address': 'صيدلية النور، شارع بنغازي',
      'state': 'here',
      'arrived_ms': now.subtract(const Duration(minutes: 3, seconds: 12)).millisecondsSinceEpoch,
    };
    await _shot(
      t,
      _rideScreen(
        mapShare: .4,
        map: _Map(route: const [Offset(.15, .8), Offset(.48, .52), Offset(.85, .2)], marks: [
          (const Offset(.15, .8), _dot(const Color(0xff16A36A), '●')),
          (const Offset(.48, .52), const MidStopDot(label: '1', size: 34)),
          (const Offset(.53, .47), _car),
          (const Offset(.85, .2), _dot(const Color(0xff1677FF), '🏁')),
        ]),
        title: 'الكابتن يستناك في الوقفة',
        line: 'صيدلية النور',
        cards: [
          MidStopTimerCard(stop: stop, info: _info, currency: 'LYD', now: () => now),
          _fare('22 د.ل', 'فيها وقفة في النص +3 د.ل'),
          _routeCard([stop]),
        ],
      ),
      'rider_stop_on_map',
    );
  }, skip: skip);

  testWidgets('rider_open_ride_sheet', (t) async {
    await _shot(
      t,
      const Scaffold(
        backgroundColor: Colors.black38,
        body: Align(
          alignment: Alignment.bottomCenter,
          child: SingleChildScrollView(
            child: OpenRideSheet(terms: {
              'city': 'مصراتة',
              'opening': 5,
              'included_km': 2,
              'per_km': 1.5,
              'currency_label': 'د.ل',
              'wait_free_minutes': 2,
              'wait_per_min': 0.5,
            }),
          ),
        ),
      ),
      'rider_open_ride_sheet',
    );
  }, skip: skip);

  testWidgets('rider_open_where_now_search', (t) async {
    await _shot(
      t,
      WhereNowPage(
        rideId: 'r-9',
        meterText: 'العداد 12.40 د.ل',
        car: (lat: 32.37, lng: 15.09),
        myPlaces: const [
          WhereNowPlace(name: 'البيت', address: 'الزروق، مصراتة', lat: 32.35, lng: 15.05, km: 4.2, icon: '🏠'),
          WhereNowPlace(name: 'الشغل', address: 'ميناء قصر أحمد', lat: 32.38, lng: 15.21, km: 9.8, icon: '💼'),
          WhereNowPlace(name: 'سوق الثلاثاء', address: 'وسط البلاد', lat: 32.37, lng: 15.10, km: 1.9, icon: '🕘'),
        ],
        search: (q) async => const [
          WhereNowPlace(name: 'مطعم البحر', address: 'الكورنيش', placeId: 'b', km: 3.4),
          WhereNowPlace(name: 'مطعم الريف', address: 'شارع طرابلس', placeId: 'a', km: 1.2),
          WhereNowPlace(name: 'مطعم الشيف', address: 'شارع بنغازي', placeId: 'c', km: 2.6),
        ],
        resolve: (p) async => p.at(32.38, 15.10),
        send: (p) async => (true, ''),
      ),
      'rider_open_where_now_search',
      then: () async {
        await t.tap(find.byKey(const ValueKey('where-now-chip-مطاعم')));
        await t.pump(const Duration(milliseconds: 500));
        await t.pump();
        await t.tap(find.text('مطعم الريف'));
        await t.pump();
      },
    );
  }, skip: skip);

  testWidgets('rider_open_trip_sheet', (t) async {
    final ride = _openRide([
      {'id': 1, 'seq': 1, 'address': 'صيدلية النور', 'icon': '💊', 'state': 'done', 'arrived_at': '2026-12-05T18:10:00', 'wait_minutes': 4, 'km_at_arrival': 2.1},
      {'id': 2, 'seq': 2, 'address': 'مطعم الريف، شارع طرابلس', 'icon': '🍽', 'state': 'next', 'lat': 32.38, 'lng': 15.10},
    ]);
    await _shot(
      t,
      _rideScreen(
        mapShare: .3,
        map: _Map(route: const [Offset(.3, .7), Offset(.7, .3)], marks: [
          (const Offset(.3, .7), _car),
          (const Offset(.7, .3), _dot(const Color(0xff1677FF), '🍽')),
        ]),
        title: 'مشوار مفتوح',
        line: 'تختار المكان الجاي من التطبيق، والعداد يحسب بالكيلو والوقوف.',
        cards: [
          _card(OpenTripPanel(
            ride: ride,
            chip: false,
            onWhereNow: () {},
            car: (lat: 32.372, lng: 15.092),
            meterOverride: (km: 5.1, standSeconds: 240),
            now: () => DateTime(2026, 12, 5, 18, 22),
          )),
        ],
      ),
      'rider_open_trip_sheet',
    );
  }, skip: skip);

  testWidgets('rider_open_invoice', (t) async {
    final ride = {
      ..._openRide([
        {'id': 1, 'seq': 1, 'address': 'صيدلية النور', 'icon': '💊', 'state': 'done', 'arrived_at': '2026-12-05T18:10:00', 'wait_minutes': 4, 'km_at_arrival': 2.1},
        {'id': 2, 'seq': 2, 'address': 'مطعم الريف', 'icon': '🍽', 'state': 'done', 'arrived_at': '2026-12-05T18:30:00', 'wait_minutes': 12, 'km_at_arrival': 5.1},
        {'id': 3, 'seq': 3, 'address': 'البيت، الزروق', 'icon': '🏠', 'state': 'here', 'arrived_at': '2026-12-05T18:55:00'},
      ]),
      'is_completed': 1,
      'payment_opt': '1',
      'driverDetail': {'data': {'name': 'محمد'}},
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
    await _shot(
      t,
      Scaffold(
        backgroundColor: const Color(0xffF6F8FB),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 70, 16, 30), children: [
          Center(child: Text('ملخص المشوار', style: GoogleFonts.cairo(fontSize: 17, fontWeight: FontWeight.w900, color: const Color(0xff102A56)))),
          const SizedBox(height: 16),
          OpenRideInvoiceCard(ride: ride),
        ]),
      ),
      'rider_open_invoice',
    );
  }, skip: skip);
}
