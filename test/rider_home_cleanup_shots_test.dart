// Renders the cleaned rider home (owner 2026-12-18) to PNG for review (not a regression test). Skipped unless SHOTS_OUT is set:
//   SHOTS_OUT=/path/to/dir flutter test test/rider_home_cleanup_shots_test.dart --tags shots
// The map is a plain drawing; the counters, the count pill and the home sheet are the app's own widgets.
@Tags(['shots'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taxista/pages/onTripPage/home_sheet/home_services.dart';
import 'package:taxista/pages/onTripPage/home_sheet/rider_home_sheet.dart';
import 'package:taxista/pages/onTripPage/map_page/widgets/home_campaign_counter.dart';
import 'package:taxista/pages/onTripPage/map_page/widgets/map_floating_menu_button.dart';
import 'package:taxista/pages/onTripPage/widgets/rider_mascot_marker.dart';
import 'package:taxista/supply/home_captains.dart';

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
}

final GlobalKey _frame = GlobalKey();

Future<void> _shot(WidgetTester t, Widget body, String name, {Future<void> Function()? then}) async {
  t.view.physicalSize = const Size(1179, 2556);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  debugDisableShadows = false;
  await t.pumpWidget(RepaintBoundary(
    key: _frame,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Cairo', useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff0873FF)).copyWith(primary: const Color(0xff0873FF), surface: Colors.white)),
      home: MediaQuery(
        data: const MediaQueryData(size: Size(393, 852), padding: EdgeInsets.only(top: 59, bottom: 34), devicePixelRatio: 3),
        child: Directionality(textDirection: TextDirection.rtl, child: body),
      ),
    ),
  ));
  await t.runAsync(() => precacheImage(const AssetImage(riderMascotAsset), _frame.currentContext!));
  await t.pump(const Duration(milliseconds: 300));
  if (then != null) await then();
  for (var i = 0; i < 10; i++) {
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

/// a quiet street map behind the home
class _Streets extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xffEEF1F4));
    final park = Paint()..color = const Color(0xffDDEFD9);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(size.width * .55, size.height * .18, 120, 90), const Radius.circular(10)), park);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(20, size.height * .52, 90, 70), const Radius.circular(10)), park);
    final road = Paint()
      ..color = Colors.white
      ..strokeWidth = 12
      ..style = PaintingStyle.stroke;
    final small = Paint()
      ..color = Colors.white
      ..strokeWidth = 6
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(0, size.height * .30), Offset(size.width, size.height * .26), road);
    canvas.drawLine(Offset(size.width * .38, 0), Offset(size.width * .46, size.height), road);
    canvas.drawLine(Offset(0, size.height * .62), Offset(size.width, size.height * .70), road);
    for (var i = 1; i < 6; i++) {
      canvas.drawLine(Offset(size.width * i / 6, 0), Offset(size.width * i / 6 + 30, size.height), small);
      canvas.drawLine(Offset(0, size.height * i / 7), Offset(size.width, size.height * i / 7 + 20), small);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

Map<String, dynamic> _campaign(String id, String name, int done, int target, num reward, String period) => {
      'id': id,
      'name': name,
      'type': 'rides',
      'reward_amount': reward,
      'currency_symbol': 'د.ل',
      'required_rides': target,
      'completed_rides': done,
      'count_period': period,
      'period_ends_at': '2027-02-12T23:59:00+02:00',
      'can_earn_more': true,
      'reward_label': 'رصيد مشاوير',
    };

final _campaigns = [
  // the rules text is a sample: the server sends the campaign's own words
  {
    ..._campaign('c100', '100 رحلة = 100 دينار', 0, 100, 100, 'campaign'),
    'counting_rules': 'يتحسب كل مشوار كمّلته من أول يوم في الحملة. المكافأة تنزل في محفظتك أول ما توصل 100 مشوار.',
  },
  _campaign('c5', 'الرحلة الخامسة', 3, 5, 5, 'week'),
];

Widget _home() {
  final services = HomeServices.build(
    rtl: true,
    onRideWithoutDestination: () {},
    onSoon: (_) {},
    onTravel: () {},
    onDelivery: () {},
    deliveryName: 'توصيل',
  );
  return Builder(
    builder: (context) {
      final top = MediaQuery.of(context).padding.top;
      return Scaffold(
        body: Stack(children: [
          Positioned.fill(child: CustomPaint(painter: _Streets())),
          Positioned.fill(
            child: Column(children: [
              const Spacer(flex: 5),
              Image.asset(riderMascotAsset, width: riderMascotWidth, height: riderMascotHeight, fit: BoxFit.contain),
              const Spacer(flex: 6),
            ]),
          ),
          Positioned(
            top: top + 20,
            left: 18,
            right: 18,
            child: Row(children: [
              MapFloatingMenuButton(onTap: () {}),
              const Spacer(),
              MapFloatingMenuButton(icon: Icons.notifications_none_rounded, label: 'الإشعارات', onTap: () {}),
            ]),
          ),
          Positioned(
            top: top + 72,
            left: 6,
            right: 6,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
              child: HomeCampaignCounters(campaigns: _campaigns, rtl: true, onMore: (_) {}),
            ),
          ),
          Positioned.fill(
            child: RiderHomeSheet(
              services: services,
              onWhereTo: () {},
              onPlaces: () {},
              above: (_, __) => const Column(mainAxisSize: MainAxisSize.min, children: [HomeCaptainsChip(), HomeNoCaptainsLine()]),
            ),
          ),
        ]),
      );
    },
  );
}

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await _fonts();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    // the server's default now: the count pill, no empty card
    homeCaptainsInfo.value = {
      'enabled': true,
      'total_text': '170 كابتن تاكسيستا في مصراتة',
      'empty_title': 'ما فيش كابتن متصل قريب منك توا',
      'empty_line': 'أكثر وقت فيه كباتن متصلين: من 8:30 لين 10:30 الصبح',
      'show_empty': false,
    };
    homeNearCars.value = 0;
  });
  tearDown(() => homeCaptainsInfo.value = null);

  final skip = _out == null ? 'SHOTS_OUT not set' : null;

  testWidgets('1 home: compact counters, the count pill, no empty card', (t) => _shot(t, _home(), '1_home_compact'), skip: skip != null);

  testWidgets('2 home: the 100 counter tapped', (t) => _shot(t, _home(), '2_home_counter_sheet', then: () async {
        await t.tap(find.byType(RideProgressRing).first);
        await t.pump(const Duration(milliseconds: 400));
      }), skip: skip != null);

  testWidgets('3 home: the weekly counter tapped', (t) => _shot(t, _home(), '3_home_weekly_sheet', then: () async {
        await t.tap(find.byType(RideProgressRing).last);
        await t.pump(const Duration(milliseconds: 400));
      }), skip: skip != null);
}
