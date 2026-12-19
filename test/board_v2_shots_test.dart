// Renders the board v2 rider screens that have no shots file of their own (history, the cancel sheet) to PNG
// for review (not a regression test). Skipped unless SHOTS_OUT is set:
//   SHOTS_OUT=$HOME/Documents/ChatGPT/design/jibli_v2/built/board flutter test test/board_v2_shots_test.dart --tags shots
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
import 'package:taxista/functions/functions.dart';
import 'package:taxista/history/rides_log_page.dart';
import 'package:taxista/jibli/jibli_cancel.dart';
import 'package:taxista/jibli/jibli_models.dart';
import 'package:taxista/pages/NavigatorPages/history_again.dart';

import 'board_v2_history_test.dart' show row, jibliBlock;
import 'jibli_fakes.dart';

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
      theme: ThemeData(fontFamily: 'Cairo', useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff0873FF)).copyWith(primary: const Color(0xff0873FF))),
      home: Directionality(textDirection: TextDirection.rtl, child: body),
    ),
  ));
  await t.pump(const Duration(milliseconds: 300));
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

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await _fonts();
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    choosenLanguage = 'ar';
    languageDirection = 'rtl';
    HistoryAgain.busy = () => false;
  });

  final skip = _out == null ? 'SHOTS_OUT not set' : null;

  final rows = HistoryPage([
    row(1, done: true),
    row(2, done: true, jibli: jibliBlock(40, 'delivered')),
    row(3, kind: 'parcel', done: true, parcel: {'receiver_name': 'أحمد', 'size_label': 'متوسط'}),
    row(4, cancelled: true, method: '0', accepted: false, day: '18/12/2026', at: '18th Dec 07:40 PM', jibli: jibliBlock(41, 'expired', store: 'ماركت النصر')),
    row(5, kind: 'tow', done: true, day: '18/12/2026', at: '18th Dec 02:15 PM', tow: {'condition_label': 'ما تشتغلش'}),
    row(6, cancelled: true, day: '02/12/2026', at: '2nd Dec 11:05 AM', outStation: true),
  ]);

  testWidgets('history 1 «سجل المشاوير»', (t) async {
    HistoryPage.fetch = (_) async => rows;
    await _shot(t, const RidesLogPage(), 'history_1_all');
  }, skip: skip != null);

  testWidgets('history 2 filtered: جيب لي', (t) async {
    HistoryPage.fetch = (_) async => rows;
    await _shot(t, const RidesLogPage(), 'history_2_jibli', then: () async {
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.byKey(const ValueKey('history-group-jibli')));
    });
  }, skip: skip != null);

  testWidgets('cancel 1 «جيب لي» while searching, «نبي نزيد حاجات» picked', (t) async {
    final o = JibliOrder.of(orderJson(add: addJson()));
    await _shot(
      t,
      Builder(builder: (c) => Scaffold(body: Center(child: TextButton(onPressed: () => JibliCancel.ask(c, o, onAdd: () {}, onCancel: (_) async => true), child: const Text('x'))))),
      'cancel_1_jibli_add_instead',
      then: () async {
        await t.tap(find.text('x'));
        for (var i = 0; i < 8; i++) {
          await t.pump(const Duration(milliseconds: 150));
        }
        await t.tap(find.byKey(const ValueKey('cancel-reason-add')));
      },
    );
  }, skip: skip != null);
}
