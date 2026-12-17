// Renders the rider's «تحويل» screens to PNG for review (not a regression test). Skipped unless SHOTS_OUT is set:
//   SHOTS_OUT=$HOME/Documents/ChatGPT/design/transfers_screens flutter test test/transfers_shots_test.dart --tags shots
@Tags(['shots'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:taxista/functions/functions.dart';
import 'package:taxista/pages/NavigatorPages/walletpage.dart';
import 'package:taxista/styles/styles.dart';
import 'package:taxista/transfers/transfer_api.dart';
import 'package:taxista/transfers/transfer_models.dart';
import 'package:taxista/transfers/transfer_page.dart';

import 'transfers_fakes.dart';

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
  for (final w in ['Regular', 'Medium', 'Bold', 'Black']) {
    await load('Roboto', '$root/bin/cache/artifacts/material_fonts/Roboto-$w.ttf');
  }
  // Cairo / Noto are fetched at run time in the app; a system face with Arabic AND Latin digits stands in
  const arabic = '/System/Library/Fonts/Supplemental/Arial Unicode.ttf';
  for (final name in [
    'Cairo', 'Cairo_regular', 'Cairo_500', 'Cairo_600', 'Cairo_700', 'Cairo_800', 'Cairo_900', //
    'NotoSans', 'NotoSans_regular', 'NotoSans_500', 'NotoSans_600', 'NotoSans_700', 'NotoSans_800', 'SFArabic',
  ]) {
    await load(name, arabic);
  }
}

final GlobalKey _frame = GlobalKey();

/// a 360-px-wide Android phone: the narrowest the riders use
Future<void> _phone(WidgetTester t) async {
  t.view.physicalSize = const Size(1080, 2340);
  t.view.devicePixelRatio = 3;
  t.view.padding = const FakeViewPadding(top: 24 * 3, bottom: 16 * 3);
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
    File('$_out/rider_$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  final skip = _out == null;
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await _fonts();
  });
  setUp(() {
    choosenLanguage = 'ar';
    languageDirection = 'rtl';
    buttonColor = theme;
  });
  tearDown(() => TransferApi.client = null);

  void server({Map<String, dynamic>? state, http.Response Function()? lookup}) {
    TransferApi.client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path.endsWith('/user/transfers')) return okData(state ?? fakeState());
      if (path.endsWith('/transfers/lookup')) return (lookup ?? () => okData({'accounts': [fakeCaptain]}))();
      if (path.endsWith('/transfers/send')) return okData(fakeReceipt());
      return http.Response('', 404);
    });
  }

  Future<void> form(WidgetTester t, {String phone = '0912345678', String amount = '50'}) async {
    await _phone(t);
    await t.pumpWidget(_app(const TransferPage()));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('transfer-phone')), phone);
    await t.enterText(find.byKey(const ValueKey('transfer-amount')), amount);
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
  }

  Future<void> next(WidgetTester t, String label) async {
    await t.tap(find.text(label));
    await t.pumpAndSettle();
  }

  testWidgets('wallet', (t) async {
    await _phone(t);
    await t.pumpWidget(_app(Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: page,
        body: SafeArea(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 16, 0),
              child: Row(children: [
                IconButton(
                  onPressed: () {},
                  icon: Icon(Icons.arrow_back_rounded, color: textColor),
                  style: IconButton.styleFrom(backgroundColor: textColor.withValues(alpha: .05), fixedSize: const Size(44, 44)),
                ),
                const SizedBox(width: 8),
                Text('المحفظة', style: GoogleFonts.cairo(color: textColor, fontSize: 21, fontWeight: FontWeight.w800)),
              ]),
            ),
            WalletBalanceCard(
              balance: '120.50',
              symbol: 'د.ل',
              transfers: TransferState.fromJson(fakeState()),
              onAddMoney: () {},
              onTransfer: () {},
              onRewards: () {},
            ),
          ]),
        ),
      ),
    )));
    await _save(t, 'wallet');
  }, skip: skip);

  testWidgets('phone + amount', (t) async {
    server();
    await form(t);
    await _save(t, 'phone_amount');
  }, skip: skip);

  testWidgets('confirm a captain', (t) async {
    server();
    await form(t);
    await next(t, 'كمّل');
    await _save(t, 'confirm_captain');
    await next(t, 'حوّل 50 د.ل لـسالم');
    await _save(t, 'receipt');
  }, skip: skip);

  testWidgets('refused: not a captain', (t) async {
    server(lookup: () => refused(404, 'الرقم هذا مش رقم كابتن في تاكسيستا.'));
    await form(t, phone: '0921111111');
    await next(t, 'كمّل');
    await _save(t, 'refuse_not_captain');
  }, skip: skip);

  testWidgets('refused: the day', (t) async {
    final state = fakeState(dailyLeft: 30, sendable: 30);
    server(state: state);
    await form(t);
    await next(t, 'كمّل');
    await _save(t, 'refuse_daily');
  }, skip: skip);

  testWidgets('refused: gift money', (t) async {
    server();
    await form(t, amount: '100');
    await next(t, 'كمّل');
    await _save(t, 'refuse_promo');
  }, skip: skip);

  testWidgets('refused: the balance', (t) async {
    final state = fakeState(balance: 30.25, gift: 0, sendable: 29.95);
    server(state: state);
    await form(t);
    await next(t, 'كمّل');
    await _save(t, 'refuse_balance');
  }, skip: skip);
}
