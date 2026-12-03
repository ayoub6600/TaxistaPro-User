// Renders the «واحد واحد» waiting screen to PNG for review (not a regression test). Skipped unless SHOTS_OUT is set:
//   SHOTS_OUT=/path/to/dir SHOTS_MAP=/path/to/board_map.png flutter test test/waiting_turns_shots_test.dart --tags shots
// SHOTS_MAP: the board's map picture (1280x1082, the rider's feet at 638,722); without it the map is plain.
@Tags(['shots'])
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' show CameraPosition, LatLng;
import 'package:taxista/games/ride_host.dart';
import 'package:taxista/games/waiting_games.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation/waiting/waiting_camera.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation/waiting/waiting_screen.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation/waiting/waiting_search.dart';

final String? _out = Platform.environment['SHOTS_OUT'];
final String? _mapFile = Platform.environment['SHOTS_MAP'];

/// The board's scene: its map picture drawn 640x541 at zoom [_zoom], the rider's feet at [_rider], five cars on
/// its roads (x, y, heading).
const double _zoom = 14.5;
const Offset _rider = Offset(319, 361);
const Size _picture = Size(640, 541);
const _pickup = LatLng(32.3754, 15.0925);
const _cars = {
  'A': (384.0, 426.0, 317),
  'D': (200.0, 415.0, 48),
  'E': (280.0, 157.0, 95),
  'B': (148.0, 157.0, 130),
  'C': (472.0, 118.0, 139),
};

LatLng _at(Offset p) {
  final scale = math.pow(2, _zoom).toDouble();
  return worldToLatLng(worldPoint(_pickup) + (p - _rider) / scale);
}

Map<String, Object> _car(String key) {
  final (x, y, heading) = _cars[key]!;
  final p = _at(Offset(x, y));
  return {'lat': p.latitude, 'lng': p.longitude, 'bearing': heading};
}

final _now = DateTime.fromMillisecondsSinceEpoch(1796306887 * 1000);

Future<void> _fonts() async {
  Future<void> load(String family, String path) async {
    final file = File(path);
    if (!file.existsSync()) return;
    final loader = FontLoader(family)..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
    await loader.load();
  }

  final root = Platform.environment['FLUTTER_ROOT'] ?? '/opt/homebrew/Caskroom/flutter/3.32.4/flutter';
  await load('MaterialIcons', '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  for (final w in ['Regular', 'Medium', 'Bold', 'Black']) {
    await load('Roboto', '$root/bin/cache/artifacts/material_fonts/Roboto-$w.ttf');
  }
  // Cairo is fetched at run time in the app; here a system face with Arabic AND Latin digits stands in for it
  const arabic = '/System/Library/Fonts/Supplemental/Arial Unicode.ttf';
  for (final name in ['Cairo', 'Cairo_regular', 'Cairo_500', 'Cairo_600', 'Cairo_700', 'Cairo_800', 'Cairo_900']) {
    await load(name, arabic);
  }
  await load('SFArabic', arabic);
}

/// The map under the screen: the board's picture where the camera puts it.
class _BoardMap extends StatelessWidget {
  const _BoardMap({required this.camera, required this.padding, this.image});

  final ValueListenable<CameraPosition?> camera;
  final EdgeInsets padding;
  final Uint8List? image;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => ValueListenableBuilder<CameraPosition?>(
          valueListenable: camera,
          builder: (context, position, _) {
            if (position == null || image == null) return const ColoredBox(color: Color(0xffF1EEE8));
            final view = MapView(camera: position, size: box.biggest, padding: padding);
            final rect = Rect.fromPoints(view.project(_at(Offset.zero)), view.project(_at(_picture.bottomRight(Offset.zero))));
            return ColoredBox(
              color: const Color(0xffF1EEE8),
              child: Stack(children: [
                Positioned.fromRect(rect: rect, child: Image.memory(image!, fit: BoxFit.fill, gaplessPlayback: true)),
              ]),
            );
          },
        ),
      );
}

final GlobalKey _frame = GlobalKey();

Future<void> _shot(WidgetTester tester, WaitingSearch search, String name, {bool games = true}) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  tester.view.padding = const FakeViewPadding(top: 47 * 3, bottom: 34 * 3);
  addTearDown(tester.view.reset);
  final picture = _mapFile != null && File(_mapFile!).existsSync() ? File(_mapFile!).readAsBytesSync() : null;
  final camera = ValueNotifier<CameraPosition?>(null);
  final sheet = ValueNotifier<double>(380);
  await tester.pumpWidget(RepaintBoundary(
    key: _frame,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Roboto', fontFamilyFallback: const ['SFArabic'], useMaterial3: true),
      home: Scaffold(
        body: Builder(
          builder: (context) => ValueListenableBuilder<double>(
            valueListenable: sheet,
            builder: (context, height, _) {
              // as the booking screen sets the map: 10 % + the status bar on top, the sheet below
              final media = MediaQuery.of(context);
              final padding = EdgeInsets.only(top: media.size.height * 0.1 + media.padding.top, bottom: height);
              return Stack(children: [
                Positioned.fill(child: _BoardMap(camera: camera, padding: padding, image: picture)),
                Positioned.fill(
                  child: WaitingTurnsScreen(
                    search: search,
                    camera: camera,
                    mapPadding: padding,
                    pickup: _pickup,
                    price: '10.00 LYD',
                    games: games ? PlayWhileWaitingButton(onTap: () {}) : null,
                    clock: () => _now,
                    animate: false,
                    onSheetHeight: (h) => sheet.value = h,
                    onCamera: (c) => camera.value = c,
                  ),
                ),
              ]);
            },
          ),
        ),
      ),
    ),
  ));
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  if (picture != null) {
    await tester.runAsync(() => precacheImage(MemoryImage(picture), tester.element(find.byType(WaitingTurnsScreen))));
  }
  await tester.runAsync(() => precacheImage(const AssetImage('assets/images/top-taxi.png'), tester.element(find.byType(WaitingTurnsScreen))));
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump(const Duration(milliseconds: 120));
  }
  await tester.runAsync(() async {
    final boundary = _frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  final skip = _out == null ? 'set SHOTS_OUT to render the screens' : null;
  setUpAll(() async {
    if (skip != null) return;
    GoogleFonts.config.allowRuntimeFetching = false;
    WaitingGamesConfig.enabled = true;
    await _fonts();
  });
  tearDownAll(() => RideGamesHost.boxOpen = false);

  const until = 1796306887;
  testWidgets('01 the nearest captain rings, 14 s of 20 left', (t) async {
    await _shot(t, WaitingSearch.fromRtdb({
      'v': 1, 'stage': 'turn', 'turn': 1, 'seconds': 20, 'until': until + 14, 'car': _car('A'), 'km': 1.2, 'min': 4,
      'others': [_car('D'), _car('E'), _car('B'), _car('C')],
    })!, '01_turn1_nearest');
  }, skip: skip != null);

  testWidgets('02 the camera on the next captain, 7 s of 10 left', (t) async {
    await _shot(t, WaitingSearch.fromRtdb({
      'v': 1, 'stage': 'turn', 'turn': 2, 'seconds': 10, 'until': until + 7, 'car': _car('D'), 'km': 1.7, 'min': 5,
      'others': [_car('A'), _car('E'), _car('B'), _car('C')],
    })!, '02_turn2_next');
  }, skip: skip != null);

  testWidgets('03 every near captain rings', (t) async {
    await _shot(t, WaitingSearch.fromRtdb({
      'v': 1, 'stage': 'everyone', 'count': 5, 'cars': [_car('A'), _car('D'), _car('E'), _car('B'), _car('C')],
    })!, '03_everyone');
  }, skip: skip != null);

  testWidgets('04 accepted: green ring, the line, then the captain', (t) async {
    await _shot(t, WaitingSearch.fromRtdb({'v': 1, 'stage': 'accepted', 'car': _car('A'), 'km': 1.2, 'min': 4})!,
        '04_accepted', games: false);
  }, skip: skip != null);

  testWidgets('05 everyone, nobody can see it yet (nobody near): no chip, no rings', (t) async {
    await _shot(t, WaitingSearch.fromRtdb({'v': 1, 'stage': 'everyone', 'count': 0})!, '05_everyone_nobody');
  }, skip: skip != null);
}
