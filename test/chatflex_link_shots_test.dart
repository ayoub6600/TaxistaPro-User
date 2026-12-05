// Renders «ربط شات فلكس» and «التطبيقات المربوطة» to PNG for review (not a regression test).
// Skipped unless SHOTS_OUT is set:
//   SHOTS_OUT=/path/to/dir flutter test test/chatflex_link_shots_test.dart --tags shots
@Tags(['shots'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:taxista/chatflex/chatflex_link.dart';
import 'package:taxista/styles/styles.dart';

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
  // Cairo is fetched at run time in the app; a system face with Arabic stands in
  const arabic = '/System/Library/Fonts/Supplemental/Arial Unicode.ttf';
  for (final name in ['Cairo', 'Cairo_regular', 'Cairo_500', 'Cairo_600', 'Cairo_700', 'Cairo_800', 'Cairo_900', 'Roboto', 'SFArabic']) {
    await load(name, arabic);
  }
}

final GlobalKey _frame = GlobalKey();

Future<void> _phone(WidgetTester t) async {
  t.view.physicalSize = const Size(1170, 2532);
  t.view.devicePixelRatio = 3;
  t.view.padding = const FakeViewPadding(top: 47 * 3, bottom: 34 * 3);
  addTearDown(t.view.reset);
}

Widget _app(Widget home) => RepaintBoundary(
      key: _frame,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'Roboto', fontFamilyFallback: const ['SFArabic'], useMaterial3: true),
        home: home,
      ),
    );

Future<void> _save(WidgetTester t, String name) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
  await t.runAsync(() async {
    final image = await (_frame.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

const _redirect = 'https://chatflex.aljidartech.com/api/v1/links/taxista/callback';

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await _fonts();
  });

  for (final dark in [false, true]) {
    final tag = dark ? 'dark' : 'light';

    testWidgets('consent $tag', (t) async {
      isDarkTheme = dark;
      await _phone(t);
      await t.pumpWidget(_app(ChatFlexLinkPage(state: 's', redirect: _redirect, riderName: 'راكب تاكسيستا',
          decide: (s, r, a) async => {'data': {'redirect_url': '$_redirect?code=x&state=s'}}, open: (u) async => true)));
      await _save(t, '01_consent_$tag');
      await t.tap(find.byKey(const ValueKey('chatflex-allow')));
      await t.pump();
      await _save(t, '02_linked_$tag');
    }, skip: _out == null);

    testWidgets('linked apps $tag', (t) async {
      isDarkTheme = dark;
      await _phone(t);
      await t.pumpWidget(_app(LinkedAppsPage(
          load: () async => [
                {'id': 1, 'title': 'شات فلكس', 'linked_at': '2026-12-05 23:40:00', 'last_used_at': '2026-12-06 08:10:00'}
              ],
          unlink: (id) async => true)));
      await _save(t, '03_linked_apps_$tag');
      await t.pumpWidget(_app(LinkedAppsPage(key: const ValueKey('empty'), load: () async => const [], unlink: (id) async => true)));
      await _save(t, '04_linked_apps_empty_$tag');
    }, skip: _out == null);
  }
}
