// Renders the rider's side of «تاكسيستا مفاوضة» and «مش أنا» to PNG for review (not a regression test).
// Skipped unless SHOTS_OUT is set:
//   SHOTS_OUT=/path/to/dir flutter test test/negotiation_instant_rider_shots_test.dart --tags shots
// Files land in $SHOTS_OUT/negotiation/ and $SHOTS_OUT/instant/.
@Tags(['shots'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:taxista/negotiation/auto_accept_my_price.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation/searching/nearby_driver_selection.dart';
import 'package:taxista/trips/instant_not_me.dart';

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
  for (final name in ['Cairo', 'Cairo_regular', 'Cairo_500', 'Cairo_600', 'Cairo_700', 'Cairo_800', 'Cairo_900', 'SFArabic', 'Roboto']) {
    await load(name, both);
  }
  await load('Emoji', '/System/Library/Fonts/Apple Color Emoji.ttc');
}

final GlobalKey _frame = GlobalKey();

Future<void> _shot(WidgetTester t, Widget body, String name, {Future<void> Function()? then}) async {
  t.view.physicalSize = const Size(1206, 2622);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(RepaintBoundary(
    key: _frame,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Cairo', fontFamilyFallback: const ['SFArabic', 'Emoji'], useMaterial3: true),
      home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(backgroundColor: const Color(0xffE8EDF2), body: body)),
    ),
  ));
  await t.pump(const Duration(milliseconds: 200));
  if (then != null) await then();
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 120));
  }
  await t.runAsync(() async {
    final image = await (_frame.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 1.5);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

Text _title(String s) => Text(s, style: GoogleFonts.cairo(fontSize: 18, fontWeight: FontWeight.w900, color: const Color(0xff102A56)));

/// the bottom of the request screen: the switch above «أرسل عرضك»
Widget _requestBottom(Widget row) => Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _title('تاكسيستا مفاوضة · سعرك 16 د.ل'),
          const SizedBox(height: 12),
          row,
          const SizedBox(height: 10),
          Container(
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              gradient: const LinearGradient(colors: [Color(0xff1677FF), Color(0xff18C1D6)]),
            ),
            child: Text('أرسل عرضك · 16 د.ل', style: GoogleFonts.cairo(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.w800)),
          ),
        ]),
      ),
    );

Widget _rideSheet(Widget card) => Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _title('في الطريق لوجهتك'),
          Text('كيا سيراتو · فضي', style: GoogleFonts.cairo(fontSize: 13, fontWeight: FontWeight.w600, color: const Color(0xff5B6B86))),
          const SizedBox(height: 10),
          card,
        ]),
      ),
    );

void main() {
  final skip = _out == null;

  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    if (_out != null) await _fonts();
  });

  testWidgets('rider offers with a yes at his price', (t) async {
    await _shot(
        t,
        SafeArea(
          child: ListView(padding: const EdgeInsets.all(14), children: [
            _title('العروض على سعرك 16 د.ل'),
            const SizedBox(height: 10),
            offerCardV2ForTest(
              driver: const NearbyDriverCandidate(data: {
                'id': '7', 'name': 'سالم', 'counter_offer': 16, 'counter_offer_base': 16, 'at_rider_price': 1, 'rating': 4.9,
                'driver_completed_rides_count': 312, 'vehicle_make': 'كيا', 'vehicle_model': 'سيراتو', 'vehicle_year': 2019, 'vehicle_color': 'فضي',
              }, distance: 1500),
              myFare: 16,
              leftRatio: 0.8,
            ),
            const SizedBox(height: 12),
            offerCardV2ForTest(
              driver: const NearbyDriverCandidate(data: {
                'id': '8', 'name': 'أحمد', 'counter_offer': 18, 'counter_offer_base': 16, 'rating': 4.7, 'driver_completed_rides_count': 120,
                'vehicle_make': 'هيونداي', 'vehicle_model': 'إلنترا', 'vehicle_color': 'أسود',
              }, distance: 900),
              myFare: 16,
              leftRatio: 0.55,
            ),
          ]),
        ),
        'negotiation/rider_01_offers_yes_at_my_price');
  }, skip: skip);

  testWidgets('rider switch off', (t) async {
    await _shot(
        t,
        _requestBottom(AutoAcceptMyPriceRow(
            initial: const NegotiationChoice(riderPicks: true, switchAllowed: true, autoAccept: false), load: () async => null, save: (_) async => null)),
        'negotiation/rider_02_auto_accept_off');
  }, skip: skip);

  testWidgets('rider switch on', (t) async {
    await _shot(
        t,
        _requestBottom(AutoAcceptMyPriceRow(
            initial: const NegotiationChoice(riderPicks: true, switchAllowed: true, autoAccept: true), load: () async => null, save: (_) async => null)),
        'negotiation/rider_03_auto_accept_on');
  }, skip: skip);

  testWidgets('rider not-me card', (t) async {
    await _shot(t, _rideSheet(InstantNotMeCard(requestId: 'r-1', captain: 'سالم', report: (_) async => (true, ''))), 'instant/rider_01_not_me_card');
  }, skip: skip);

  testWidgets('rider not-me asks once', (t) async {
    await _shot(t, _rideSheet(InstantNotMeCard(requestId: 'r-2', captain: 'سالم', report: (_) async => (true, ''))), 'instant/rider_02_not_me_confirm',
        then: () async {
      await t.tap(find.byKey(const ValueKey('instant_not_me')));
      await t.pump(const Duration(milliseconds: 400));
    });
  }, skip: skip);

  testWidgets('rider not-me done', (t) async {
    await _shot(
        t,
        _rideSheet(InstantNotMeCard(
            requestId: 'r-3', captain: 'سالم', report: (_) async => (true, 'شكرًا. شلنا الرحلة من حسابك وما يتخصم منك شي. فريق تاكسيستا يراجعها.'))),
        'instant/rider_03_not_me_done', then: () async {
      await t.tap(find.byKey(const ValueKey('instant_not_me')));
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.byKey(const ValueKey('instant_not_me_sure')));
      await t.pump(const Duration(milliseconds: 400));
    });
  }, skip: skip);
}
