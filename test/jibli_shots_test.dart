// Renders every «جيب لي» rider screen to PNG for review (not a regression test). Skipped unless SHOTS_OUT is set:
//   SHOTS_OUT=/path/to/dir flutter test test/jibli_shots_test.dart --tags shots
// Product photos come from the pilot seed (design/jibli/seed/images); the map is the app's own drawing.
@Tags(['shots'])
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taxista/functions/intercity_api.dart' show IcPlace, IntercityResult;
import 'package:taxista/functions/parcel_api.dart';
import 'package:taxista/jibli/jibli_actions.dart';
import 'package:taxista/jibli/jibli_add.dart';
import 'package:taxista/jibli/jibli_cart.dart';
import 'package:taxista/jibli/jibli_checkout_page.dart';
import 'package:taxista/jibli/jibli_item_sheet.dart';
import 'package:taxista/jibli/jibli_models.dart';
import 'package:taxista/jibli/jibli_near_page.dart';
import 'package:taxista/jibli/jibli_order_page.dart';
import 'package:taxista/jibli/jibli_store_page.dart';
import 'package:taxista/jibli/jibli_ui.dart';
import 'package:taxista/pages/intercity/intercity_style.dart' show IcRoutePainter;
import 'package:taxista/pages/parcels/parcel_page.dart';

import 'jibli_fakes.dart';

final String? _out = Platform.environment['SHOTS_OUT'];
final String _seed = '${Platform.environment['HOME']}/Documents/ChatGPT/design/jibli/seed/images';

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
  await load('Apple Color Emoji', '/System/Library/Fonts/Apple Color Emoji.ttc');
}

final GlobalKey _frame = GlobalKey();

/// the seed photos decoded for real (outside the fake clock) before any screen asks for them: the screens then
/// find them in the image cache
Future<void> _photos(WidgetTester t) => t.runAsync(() async {
      for (final f in Directory(_seed).listSync().whereType<File>()) {
        final done = Completer<void>();
        final stream = FileImage(f).resolve(ImageConfiguration.empty);
        late final ImageStreamListener l;
        l = ImageStreamListener((_, __) {
          if (!done.isCompleted) done.complete();
          stream.removeListener(l);
        }, onError: (_, __) {
          if (!done.isCompleted) done.complete();
        });
        stream.addListener(l);
        await done.future.timeout(const Duration(seconds: 5), onTimeout: () {});
      }
    });

Future<void> _shot(WidgetTester t, Widget body, String name, {Future<void> Function()? then}) async {
  t.view.physicalSize = const Size(1179, 2556);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  debugDisableShadows = false;
  await _photos(t);
  await t.pumpWidget(RepaintBoundary(
    key: _frame,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Cairo', fontFamilyFallback: const ['Emoji'], useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff0873FF)).copyWith(primary: const Color(0xff0873FF), surface: Colors.white)),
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

const _here = IcPlace(32.35, 15.1, 'البيت · شارع طرابلس');

String _img(String f) => 'seed:$f';

Map<String, Object?> _catalog() => {
      'store': {'id': 3, 'name': 'ماركت النصر', 'kind': 'مواد غذائية', 'address': 'ميدان النصر', 'lat': 32.37, 'lng': 15.09, 'photo': _img('grocery_12.jpg'), 'hours': {'open_now': true, 'today': '8:00 – 23:00'}},
      'categories': ['مواد غذائية', 'ألبان وبيض', 'منظفات'],
      'items': [
        {'id': 11, 'name': 'أرز 5 كيلو', 'category': 'مواد غذائية', 'photo': _img('grocery_01.jpg'), 'price': 25, 'normal_price': 27},
        {'id': 12, 'name': 'زيت ذرة 1.8 لتر', 'category': 'مواد غذائية', 'photo': _img('grocery_03.jpg'), 'price': 16},
        {'id': 13, 'name': 'حليب 1 لتر', 'category': 'ألبان وبيض', 'photo': _img('grocery_06.jpg'), 'price': 4, 'normal_price': 4.5},
        {'id': 14, 'name': 'بيض طبق 30', 'category': 'ألبان وبيض', 'photo': _img('grocery_07.jpg'), 'price': 18},
        {'id': 15, 'name': 'تن علبة', 'category': 'مواد غذائية', 'photo': _img('grocery_09.jpg'), 'price': 5},
        {'id': 16, 'name': 'مياه 6 × 1.5 لتر', 'category': 'مواد غذائية', 'photo': _img('grocery_12.jpg'), 'price': 6},
        {'id': 17, 'name': 'شاي 250 غرام', 'category': 'مواد غذائية', 'photo': _img('grocery_10.jpg'), 'price': 8},
        {'id': 18, 'name': 'منظّف غسيل 3 كيلو', 'category': 'منظفات', 'photo': _img('grocery_13.jpg'), 'price': 22, 'normal_price': 25},
      ],
    };

Map<String, Object?> _homeJson({Map? saved, Map? open}) {
  final h = homeJson(saved: saved, open: open);
  return {
    ...h,
    'kinds': [
      {'id': 1, 'name': 'مواد غذائية'},
      {'id': 2, 'name': 'صيدلية'},
      {'id': 3, 'name': 'قطع غيار'},
    ],
    'stores': [
      {'id': 3, 'name': 'ماركت النصر', 'kind_id': 1, 'kind': 'مواد غذائية', 'address': 'ميدان النصر', 'km': 1.1, 'photo': _img('grocery_12.jpg'), 'badge': 'سعر تاكسيستا', 'hours': {'open_now': true, 'today': '8:00 – 23:00'}},
      {'id': 4, 'name': 'صيدلية النور', 'kind_id': 2, 'kind': 'صيدلية', 'address': 'الزروق', 'km': 2.4, 'photo': _img('pharmacy_05.jpg'), 'badge': 'سعر تاكسيستا', 'hours': {'open_now': true, 'today': '9:00 – 24:00'}},
      {'id': 5, 'name': 'الرائدة لقطع غيار السيارات', 'kind_id': 3, 'kind': 'قطع غيار', 'address': 'طريق الساحل', 'km': 3.8, 'photo': _img('parts_01.jpg'), 'badge': 'سعر تاكسيستا', 'hours': {'open_now': false, 'today': '9:00 – 18:00'}},
    ],
  };
}

List<Map<String, Object?>> _items({bool asked = false, bool shopping = true}) => [
      {'id': 31, 'name': 'أرز 5 كيلو', 'qty': 1, 'unit_estimate': 25, 'estimate': 25, 'photo': _img('grocery_01.jpg'), 'source': 'store', 'state': shopping ? 'found' : 'waiting', 'approval': 'ok', 'added_by': 'rider'},
      {'id': 32, 'name': 'زيت ذرة 1.8 لتر', 'qty': 1, 'unit_estimate': 16, 'estimate': 16, 'photo': _img('grocery_03.jpg'), 'source': 'store', 'state': shopping ? 'found' : 'waiting', 'approval': 'ok', 'added_by': 'rider'},
      {'id': 33, 'name': 'حليب 1 لتر', 'qty': 2, 'unit_estimate': 4, 'estimate': 8, 'photo': _img('grocery_06.jpg'), 'source': 'store', 'state': shopping ? 'found' : 'waiting', 'approval': 'ok', 'added_by': 'rider'},
      {'id': 34, 'name': 'بيض طبق 30', 'qty': 1, 'unit_estimate': 18, 'estimate': 18, 'photo': _img('grocery_07.jpg'), 'source': 'store', 'state': 'missing', 'approval': 'ok', 'added_by': 'rider', 'replaced_by_item_id': null},
      {'id': 36, 'name': 'حفاضات مقاس 4', 'qty': 1, 'unit_estimate': 21, 'estimate': 21, 'photo': _img('pharmacy_08.jpg'), 'source': 'near', 'state': 'waiting', 'approval': 'ok', 'added_by': 'rider'},
      if (asked) {'id': 35, 'name': 'تونة', 'qty': 3, 'unit_estimate': 5, 'estimate': 15, 'photo': _img('grocery_09.jpg'), 'source': 'store', 'state': 'found', 'approval': 'asked', 'added_by': 'captain'},
    ];

Map<String, Object?> _order(String status, {List<Map<String, Object?>>? items, List<Map<String, Object?>> asks = const [], Map? confirmed, List<Map<String, Object?>> receipts = const [], num held = 93, Map? fin, String code = '', int found = 3, int of = 5}) => {
      ...orderJson(status: status, items: items ?? _items(shopping: status != 'searching' && status != 'to_store'), asks: asks, confirmed: confirmed, receipts: receipts, held: held, fin: fin, code: code),
      'found': {'done': found, 'of': of},
      'store': {'id': 3, 'name': 'ماركت النصر', 'kind': 'مواد غذائية', 'address': 'ميدان النصر', 'lat': 32.37, 'lng': 15.09, 'photo': ''},
      'status_label': switch (status) {
        'searching' => 'ندوّروا على كابتن قريب من ماركت النصر…',
        'shopping' => 'الكابتن في المحل يجمع القائمة',
        _ => '',
      },
    };

void main() {
  late JibliRig rig;

  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await _fonts();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    rig = JibliRig();
    JbPhoto.provider = (u) => u.startsWith('seed:') ? FileImage(File('$_seed/${u.substring(5)}')) : null;
    JibliItemSheet.pick = (_) async => '$_seed/pharmacy_08.jpg';
    rig.api.storeA = ok(_catalog());
    rig.api.homeA = ok(_homeJson());
  });
  tearDown(() => rig.dispose());

  final skip = _out == null ? 'SHOTS_OUT not set' : null;
  JibliHome home() => JibliHome.of(_homeJson());
  JibliStore store() => JibliCatalog.of(_catalog()).store;

  /// the basket of the simulator: 5 lines, about 70
  JibliCart basket() {
    final c = JibliCart.of(mode: 'store', store: store(), rules: home().rules);
    final p = JibliCatalog.of(_catalog()).items;
    c.add(p[0]);
    c.add(p[1]);
    c.add(p[2]);
    c.add(p[2]);
    c.addLine(JibliLine.free(name: 'حفاضات مقاس 4 زي اللي في الصورة', estimate: 21, photoId: 'jb/x.jpg', photoUrl: _img('pharmacy_08.jpg'), source: 'near'));
    return c;
  }

  Widget parcels({bool jibli = false}) => ParcelPage(
        home: ParcelHome({
          'enabled': true, 'city': 'مصراتة', 'currency': 'LYD', 'home_names': ['توصيل'],
          'sizes': [
            {'size': 'small', 'base': 5, 'per_km': 0.5},
            {'size': 'medium', 'base': 7, 'per_km': 0.6},
            {'size': 'large', 'base': 10, 'per_km': 0.8},
          ],
        }),
        pick: _here,
        map: (_, __) => CustomPaint(painter: IcRoutePainter()),
        quote: (p, d, s) async => IntercityResult(true, '', {'price': 10, 'km': 3}),
        balance: () => 120.5,
        jibli: home(),
        startJibli: jibli,
      );

  testWidgets('01 «توصيل» with the tabs (وصّل)', (t) async => _shot(t, parcels(), '01_tabs_send'), skip: skip != null);
  testWidgets('02 «جيب لي» hub', (t) async => _shot(t, parcels(jibli: true), '02_hub'), skip: skip != null);
  testWidgets('03 hub: saved basket', (t) async {
    rig.api.homeA = ok(_homeJson(saved: {'order_id': 55, 'mode': 'store', 'store_id': 3, 'items_count': 5, 'goods_estimate': 70}));
    await _shot(
        t,
        ParcelPage(
          home: ParcelHome({'enabled': true, 'city': 'مصراتة', 'currency': 'LYD', 'home_names': ['توصيل'], 'sizes': const []}),
          pick: _here,
          map: (_, __) => const SizedBox(),
          jibli: JibliHome.of(_homeJson(saved: {'order_id': 55, 'mode': 'store', 'store_id': 3, 'items_count': 5, 'goods_estimate': 70})),
          startJibli: true,
        ),
        '03_hub_saved');
  }, skip: skip != null);
  testWidgets('04 hub: order under way', (t) async {
    await _shot(
        t,
        ParcelPage(
          home: ParcelHome({'enabled': true, 'city': 'مصراتة', 'currency': 'LYD', 'home_names': ['توصيل'], 'sizes': const []}),
          pick: _here,
          map: (_, __) => const SizedBox(),
          jibli: JibliHome.of(_homeJson(open: {'id': 56, 'status': 'shopping', 'status_label': 'الكابتن سالم في ماركت النصر يجمع القائمة'})),
          startJibli: true,
        ),
        '04_hub_open_order');
  }, skip: skip != null);

  testWidgets('05 store catalog + basket', (t) async {
    basket();
    await _shot(t, JibliStorePage(home: home(), store: store(), here: _here), '05_store');
  }, skip: skip != null);

  testWidgets('06 store: scrolled to the grid', (t) async {
    basket();
    await _shot(t, JibliStorePage(home: home(), store: store(), here: _here), '06_store_grid', then: () async {
      await t.drag(find.byType(CustomScrollView), const Offset(0, -420));
    });
  }, skip: skip != null);

  testWidgets('07 off-list sheet', (t) async {
    await _shot(t, JibliStorePage(home: home(), store: store(), here: _here), '07_item_sheet', then: () async {
      await t.tap(find.byKey(const ValueKey('jb-off-list')));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 150));
      }
      await t.enterText(find.byKey(const ValueKey('jb-item-name')), 'حفاضات مقاس 4 زي اللي في الصورة');
      await t.enterText(find.byKey(const ValueKey('jb-item-price')), '21');
      await t.tap(find.byKey(const ValueKey('jb-item-photo')));
      await t.pump(const Duration(milliseconds: 150));
      await t.tap(find.byKey(const ValueKey('jb-src-near')));
      FocusManager.instance.primaryFocus?.unfocus();
    });
  }, skip: skip != null);

  testWidgets('08 near shop', (t) async {
    JibliNearPage.lastPoint = const IcPlace(32.36, 15.11, 'سوق الجمعة · قدام جامع الصحابة');
    final c = JibliCart.of(mode: 'near', rules: home().rules);
    c.addLine(JibliLine.free(name: 'دواء بانادول اكسترا', qty: 2, estimate: 6, photoUrl: _img('pharmacy_01.jpg')));
    c.addLine(JibliLine.free(name: 'حفاضات مقاس 4 زي اللي في الصورة', estimate: 21, photoUrl: _img('pharmacy_08.jpg')));
    c.addLine(JibliLine.free(name: 'خبز تنور'));
    await _shot(t, JibliNearPage(home: home(), here: _here), '08_near');
  }, skip: skip != null);

  // «البضاعة عليّ» (12-24): goods above 100 from any shop near
  Map<String, Object?> by(String kind, {bool sent = false, bool got = false, bool canSend = false}) => {
        'kind': kind, 'amount': 350, 'sent': sent, 'got': got, 'can_send': canSend,
        'label': kind == 'paid' ? 'مدفوعة للمحل' : (got ? 'الحوالة وصلت المحل' : (sent ? 'الزبون حوّل للمحل' : 'حوالة للمحل')),
        'rider_line': kind == 'paid' ? 'أنت دافع للمحل. الكابتن ياخذ الأغراض بس.' : (sent ? 'حوّلت ✓ الكابتن يتأكد من المحل' : 'لما الكابتن يوصل نقولولك، وتحوّل للمحل'),
      };
  JibliHome selfHome() => JibliHome.of(_homeJson()..['rules'] = {...homeJson()['rules'] as Map, 'self_pay_max': 1000});
  JibliCart dearCart(String? goodsBy) {
    final c = JibliCart.of(mode: 'near', rules: selfHome().rules)..clear();
    c.addLine(JibliLine.free(name: 'هاتف سامسونج A16', estimate: 350));
    return c..setGoodsBy(goodsBy);
  }

  const shop = IcPlace(32.36, 15.11, 'محل الهواتف · شارع طرابلس');
  Map<String, Object?> dearOrder(String status, Map goods) => {
        ...orderJson(status: status, mode: 'near', held: 9, items: [
          {'id': 31, 'name': 'هاتف سامسونج A16', 'qty': 1, 'unit_estimate': 350, 'estimate': 350, 'photo': '', 'source': 'near', 'state': 'waiting', 'approval': 'ok', 'added_by': 'rider'},
        ]),
        'found': {'done': 0, 'of': 1},
        'goods_by': goods,
      };

  testWidgets('own 1 near page: must choose', (t) async {
    JibliNearPage.lastPoint = shop;
    dearCart(null);
    await _shot(t, JibliNearPage(home: selfHome(), here: _here), 'own_1_choose');
  }, skip: skip != null);
  testWidgets('own 2 checkout: transfer', (t) async {
    rig.api.quoteA = ok({...quoteJson(hold: 9, cash: cashJson()), 'goods_estimate': 350, 'goods_hold': 0, 'reserve': 0, 'goods_by': 'transfer'});
    await _shot(t, JibliCheckoutPage(home: selfHome(), cart: dearCart('transfer'), here: _here, point: shop), 'own_2_checkout', then: () async {
      await t.drag(find.byType(ListView).first, const Offset(0, -420));
    });
  }, skip: skip != null);
  testWidgets('09 checkout, enough', (t) async {
    await _shot(t, JibliCheckoutPage(home: home(), cart: basket(), here: _here), '09_checkout');
  }, skip: skip != null);

  testWidgets('10 checkout, short', (t) async {
    rig.api.quoteA = ok(quoteJson(balance: 60));
    await _shot(t, JibliCheckoutPage(home: home(), cart: basket(), here: _here), '10_checkout_short', then: () async {
      await t.drag(find.byType(ListView).first, const Offset(0, -500));
    });
  }, skip: skip != null);

  testWidgets('11 short sheet', (t) async {
    await _shot(t, Builder(builder: (c) => Scaffold(body: Center(child: TextButton(onPressed: () => JibliShortSheet.show(c, answer: no('low_balance', '', {'hold': 93, 'balance': 60, 'short_by': 33})), child: const Text('x'))))), '11_short_sheet',
        then: () async {
      await t.tap(find.text('x'));
    });
  }, skip: skip != null);

  Widget order(Map<String, Object?> o) {
    rig.api.showA = ok(o);
    return JibliOrderPage(orderId: 56, first: JibliOrder.of(o));
  }

  testWidgets('own 3 order: transfer now', (t) async => _shot(t, order(dearOrder('shopping', by('transfer', canSend: true))), 'own_3_transfer_now'), skip: skip != null);
  testWidgets('own 4 order: paid', (t) async => _shot(t, order(dearOrder('to_store', by('paid'))), 'own_4_paid'), skip: skip != null);

  testWidgets('12 searching', (t) async => _shot(t, order(_order('searching')), '12_searching'), skip: skip != null);
  testWidgets('13 accepted', (t) async => _shot(t, order(_order('to_store')), '13_accepted'), skip: skip != null);
  testWidgets('14 shopping + ask', (t) async {
    final ask = {'id': 7, 'kind': 'item', 'item_id': 35, 'amount': 3, 'note': 'تونة ×3', 'status': 'asked', 'created_at': 'x'};
    await _shot(t, order(_order('shopping', items: _items(asked: true), asks: [ask], confirmed: {'amount': 62, 'at': 'x'}, found: 4, of: 6)), '14_shopping_ask');
  }, skip: skip != null);
  testWidgets('15 shopping + receipt', (t) async {
    await _shot(
        t,
        order(_order('shopping', confirmed: {'amount': 62, 'at': 'x'}, receipts: [{'id': 4, 'amount': 23.5, 'store_name': 'صيدلية النور', 'photo': _img('pharmacy_08.jpg'), 'at': 'x'}], held: 96, found: 4, of: 5)),
        '15_shopping_receipt', then: () async {
      await t.drag(find.byType(ListView).first, const Offset(0, -600));
    });
  }, skip: skip != null);
  testWidgets('16 handover code', (t) async {
    await _shot(t, order(_order('to_rider', code: '4821', confirmed: {'amount': 62, 'at': 'x'}, receipts: [{'id': 4, 'amount': 23.5, 'store_name': 'صيدلية النور', 'photo': '', 'at': 'x'}], held: 96)), '16_handover');
  }, skip: skip != null);
  testWidgets('17 delivered', (t) async {
    await _shot(
        t,
        order(_order('delivered',
            confirmed: {'amount': 62, 'at': 'x'},
            receipts: [{'id': 4, 'amount': 23.5, 'store_name': 'صيدلية النور', 'photo': _img('pharmacy_08.jpg'), 'at': 'x'}],
            held: 96,
            fin: {'goods': 85.5, 'fare': 9, 'paid': 94.5, 'returned': 1.5})),
        '17_delivered');
  }, skip: skip != null);
  testWidgets('18 no captain', (t) async => _shot(t, order(_order('expired')), '18_no_captain'), skip: skip != null);
  testWidgets('19 cancelled before a captain', (t) async => _shot(t, order({..._order('cancelled'), 'status_label': 'لغيت الطلب قبل ما يقبله كابتن'}), '19_cancelled'), skip: skip != null);

  // §10 cash «كاش» (render only these: --plain-name cash)
  void cashQuotes({Map? refuse}) => rig.api.quoteBy = (b) => ok(refuse != null
      ? quoteJson(cash: refuse)
      : {...quoteJson(cash: cashJson(), payCash: b['pay'] == 'cash'), 'to_pay': b['pay'] == 'cash' ? 79 : null});
  Future<void> toPayChoice(WidgetTester t) => t.drag(find.byType(ListView).first, const Offset(0, -420));

  testWidgets('cash 1 checkout: «كيف تدفع؟» on the wallet', (t) async {
    cashQuotes();
    await _shot(t, JibliCheckoutPage(home: home(), cart: basket(), here: _here), 'cash_1_checkout_choice', then: () => toPayChoice(t));
  }, skip: skip != null);

  testWidgets('cash 2 checkout: «كاش عند الاستلام» chosen', (t) async {
    cashQuotes();
    await _shot(t, JibliCheckoutPage(home: home(), cart: basket(), here: _here), 'cash_2_checkout_cash', then: () async {
      await toPayChoice(t);
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.byKey(const ValueKey('jb-pay-cash')));
    });
  }, skip: skip != null);

  testWidgets('cash 3 checkout: over 100, wallet only', (t) async {
    cashQuotes(refuse: cashJson(allowed: false, code: 'over_max', why: 'الكاش لين 100 د.ل بضاعة. فوقها ادفع من المحفظة.'));
    await _shot(t, JibliCheckoutPage(home: home(), cart: basket(), here: _here), 'cash_3_checkout_over_100', then: () => toPayChoice(t));
  }, skip: skip != null);

  // board D «زيد حاجة»
  Map<String, Object?> adding({List<Map<String, Object?>> additions = const [], bool can = true}) =>
      {..._order('to_store'), 'add': addJson(can: can, code: can ? null : 'addition_waiting'), 'additions': additions};
  final answered = additionJson(status: 'accepted', items: [
    {'id': 77, 'name': 'فيتامين سي', 'qty': 1, 'estimate': 12, 'answer': 'found'},
    {'id': 78, 'name': 'معقّم يدين 250 مل', 'qty': 1, 'estimate': 7, 'answer': 'missing'},
  ]);
  Future<void> picked(WidgetTester t) async {
    for (final k in ['jb-add-plus-14', 'jb-add-plus-15']) {
      await t.tap(find.byKey(ValueKey(k)));
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('add 1 order: «زيد حاجة»', (t) async => _shot(t, order(adding()), 'add_1_order_button', then: () async {
        await t.drag(find.byType(Scrollable).last, const Offset(0, -300));
        await t.pump(const Duration(milliseconds: 300));
      }), skip: skip != null);
  testWidgets('add 2 «زيد من ماركت النصر»', (t) async => _shot(t, JibliAddPage(order: JibliOrder.of(adding())), 'add_2_page', then: () => picked(t)), skip: skip != null);
  testWidgets('add 3 «طلبك بعد الزيادة»', (t) async => _shot(t, JibliAddPage(order: JibliOrder.of(adding())), 'add_3_summary', then: () async {
        await picked(t);
        await t.tap(find.byKey(const ValueKey('jb-add-next')));
        await t.pump(const Duration(milliseconds: 600));
      }), skip: skip != null);
  testWidgets('add 4 waiting for the store', (t) async => _shot(t, order(adding(can: false, additions: [additionJson()])), 'add_4_waiting'), skip: skip != null);
  testWidgets('add 5 one line missing', (t) async => _shot(t, order(adding(additions: [answered])), 'add_5_partial'), skip: skip != null);
  testWidgets('add 6 short wallet', (t) async {
    rig.api.addQuoteA = ok({...addQuoteJson(shortBy: 6.8), 'balance': 16});
    await _shot(t, JibliAddPage(order: JibliOrder.of(adding())), 'add_6_short', then: () async {
      await picked(t);
      await t.tap(find.byKey(const ValueKey('jb-add-next')));
      await t.pump(const Duration(milliseconds: 600));
    });
  }, skip: skip != null);

  testWidgets('cash 4 order searching', (t) async => _shot(t, order({..._order('searching', held: 0), 'pay': 'cash', 'to_collect': {'goods': 70, 'delivery': 6, 'service_fee': 3, 'total': 79, 'exact': false}}), 'cash_4_searching'), skip: skip != null);
  testWidgets('cash 5 order on its way', (t) async => _shot(
      t,
      order({
        ..._order('to_rider', held: 0, code: '7315', confirmed: {'amount': 62, 'at': 'x'}, receipts: [{'id': 4, 'amount': 23.5, 'store_name': 'صيدلية النور', 'photo': _img('pharmacy_08.jpg')}]),
        'pay': 'cash',
        'to_collect': {'goods': 85.5, 'delivery': 6, 'service_fee': 3, 'total': 94.5, 'exact': true},
      }),
      'cash_5_on_its_way'), skip: skip != null);
  testWidgets('cash 6 delivered', (t) async => _shot(
      t,
      order({
        ..._order('delivered', held: 0, confirmed: {'amount': 62, 'at': 'x'}, receipts: [{'id': 4, 'amount': 23.5, 'store_name': 'صيدلية النور', 'photo': _img('pharmacy_08.jpg')}], fin: {'goods': 85.5, 'fare': 9, 'paid': 94.5, 'returned': 0}),
        'pay': 'cash',
        'to_collect': {'goods': 85.5, 'delivery': 6, 'service_fee': 3, 'total': 94.5, 'exact': true},
      }),
      'cash_6_delivered'), skip: skip != null);
}
