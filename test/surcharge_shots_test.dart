// Renders «الزيادات (الليل والطقس)» on the rider's screens to PNG for review (not a regression test). Skipped
// unless SHOTS_OUT is set:
//   SHOTS_OUT=/path/to/dir flutter test test/surcharge_shots_test.dart --tags shots
@Tags(['shots'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation/widgets/vehicle_service_card.dart';
import 'package:taxista/widgets/surcharge_chip.dart';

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
  for (final name in ['Cairo', 'Cairo_regular', 'Cairo_500', 'Cairo_600', 'Cairo_700', 'Cairo_800', 'Cairo_900', 'Roboto', 'SFArabic']) {
    await load(name, both);
  }
  // the phone draws the 🌙 / 🌧️ with its own emoji font
  await load('Emoji', '/System/Library/Fonts/Apple Color Emoji.ttc');
}

const _night = {
  'pct': 20,
  'label': '+20% بعد منتصف الليل',
  'explain': 'من 23:00 لين 05:00 الأسعار تزيد 20% في كل الخدمات.',
  'reasons': [
    {'type': 'night', 'pct': 20, 'text': 'بعد منتصف الليل'},
  ],
};
const _weather = {
  'pct': 20,
  'label': '+20% سوء الأحوال الجوية',
  'explain': 'الطقس صعب في مصراتة توا، فالأسعار زايدة 20% لين يتحسن.',
  'reasons': [
    {'type': 'weather', 'pct': 20, 'text': 'سوء الأحوال الجوية'},
  ],
};
const _both = {
  'pct': 40,
  'label': '+40% (الليل والطقس)',
  'explain': '+20% بعد منتصف الليل و+20% بسبب الطقس الصعب في مصراتة، المجموع +40%.',
  'reasons': [
    {'type': 'night', 'pct': 20, 'text': 'بعد منتصف الليل'},
    {'type': 'weather', 'pct': 20, 'text': 'سوء الأحوال الجوية'},
  ],
};

Map<String, dynamic> _service(String name, num total, Object? surcharge, {bool popular = false, String capacity = '4'}) => {
      'name': name, 'pricing_mode': 'fixed', 'currency': 'LYD', 'total': total, 'transport_type': 'taxi', 'icon': '', 'capacity': capacity,
      'is_default': popular, 'surcharge': surcharge,
    };

final GlobalKey _frame = GlobalKey();

Future<void> _shot(WidgetTester t, Widget body, String name, {Future<void> Function()? then}) async {
  t.view.physicalSize = const Size(1179, 2556);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(RepaintBoundary(
    key: _frame,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Cairo', fontFamilyFallback: const ['Emoji'], useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff0873FF)).copyWith(primary: const Color(0xff0873FF), surface: Colors.white)),
      home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(backgroundColor: const Color(0xffF4F6FA), body: body)),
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
}

Widget _sheet(String title, List<Widget> children) => ListView(padding: const EdgeInsets.fromLTRB(16, 70, 16, 30), children: [
      Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Color(0xff102A56))),
      const SizedBox(height: 4),
      const Text('مصراتة · الساعة 23:40', style: TextStyle(fontSize: 13, color: Color(0xff7B8BA8), fontWeight: FontWeight.w600)),
      const SizedBox(height: 16),
      for (final c in children) ...[c, const SizedBox(height: 10)],
    ]);

Widget _card(Map<String, dynamic> s, {bool selected = false}) =>
    VehicleServiceCard(service: s, selected: selected, arrivalText: '4 دقايق', offerFareLabel: 'اعرض سعرك');

/// the active ride's fare badge, as on the trip sheet, with the chip under it
Widget _activeRide(Object surcharge) => ListView(padding: const EdgeInsets.fromLTRB(16, 70, 16, 30), children: [
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('الكابتن جاي لك', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Color(0xff102A56))),
          const SizedBox(height: 4),
          const Text('يوصل بعد 4 دقايق · تويوتا كورولا بيضاء', style: TextStyle(fontSize: 13, color: Color(0xff7B8BA8), fontWeight: FontWeight.w600)),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: const Color(0xffEEF5FF), borderRadius: BorderRadius.circular(16)),
            child: const Row(children: [
              Icon(Icons.payments_outlined, color: Color(0xff0873FF), size: 20),
              SizedBox(width: 8),
              Expanded(child: Text('سعر المشوار', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xff102A56)))),
              Text('25.2 د.ل', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: Color(0xff102A56))),
            ]),
          ),
          const SizedBox(height: 10),
          SurchargeChip(raw: surcharge, alignEnd: false, initiallyOpen: true),
        ]),
      ),
    ]);

void main() {
  final skip = _out == null;
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await _fonts();
  });

  testWidgets('rider_1_service_list_night', (t) async {
    await _shot(t, _sheet('اختار الخدمة', [
      _card(_service('تاكسيستا اقتصادي', 18, _night, popular: true), selected: true),
      _card(_service('تاكسيستا مريح', 24, _night)),
      _card(_service('موتوسيكل', 9.6, _night, capacity: '1')),
    ]), 'rider_1_service_list_night');
  }, skip: skip);

  testWidgets('rider_2_service_weather_tapped', (t) async {
    await _shot(t, _sheet('اختار الخدمة', [
      _card(_service('تاكسيستا اقتصادي', 18, _weather, popular: true), selected: true),
      _card(_service('تاكسيستا مريح', 24, _weather)),
    ]), 'rider_2_service_weather_tapped', then: () async {
      await t.tap(find.textContaining('سوء الأحوال الجوية').first);
    });
  }, skip: skip);

  testWidgets('rider_3_service_both_40', (t) async {
    await _shot(t, _sheet('اختار الخدمة', [
      _card(_service('تاكسيستا اقتصادي', 21, _both, popular: true), selected: true),
      _card(_service('تاكسيستا مريح', 28, _both)),
      _card(_service('تاكسيستا اقتصادي (قبل)', 15, null)),
    ]), 'rider_3_service_both_40', then: () async {
      await t.tap(find.textContaining('40%').first);
    });
  }, skip: skip);

  testWidgets('rider_4_active_ride_chip', (t) async {
    await _shot(t, _activeRide(_both), 'rider_4_active_ride_chip');
  }, skip: skip);
}
