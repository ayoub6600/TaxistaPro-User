// Renders the rider's screens of «المحل والكابتن مع بعض» (contract §13) to PNG, to be LOOKED at next to the design
// simulator (design/jibli/store_flow/sim). Not a regression test. Skipped unless SHOTS_OUT is set:
//   SHOTS_OUT=/path/to/dir flutter test test/jibli_store_flow_shots_test.dart --tags shots
// Every screen is fed the server's own answers (test/fixtures/jibli_v13, never edited). Where the samples have no
// such case (a substitute alone, photos, a talking call with five answers) a real sample is changed in memory and
// the test says so. The map is the simulator's picture: the phone draws Google's.
@Tags(['shots'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taxista/functions/intercity_api.dart' show IcPlace;
import 'package:taxista/jibli/jibli_api.dart';
import 'package:taxista/jibli/jibli_call_page.dart';
import 'package:taxista/jibli/jibli_call_watch.dart';
import 'package:taxista/jibli/jibli_cart.dart';
import 'package:taxista/jibli/jibli_checkout_page.dart';
import 'package:taxista/jibli/jibli_home_view.dart';
import 'package:taxista/jibli/jibli_missing_card.dart';
import 'package:taxista/jibli/jibli_models.dart';
import 'package:taxista/jibli/jibli_order_page.dart';
import 'package:taxista/jibli/jibli_store_page.dart';
import 'package:taxista/jibli/jibli_ui.dart';
import 'package:taxista/widgets/glass.dart';

import 'jibli_fakes.dart';

final String? _out = Platform.environment['SHOTS_OUT'];
final String _home = Platform.environment['HOME'] ?? '';
final String _seed = '$_home/Documents/ChatGPT/design/jibli/seed/images';
final String _map = '$_home/Documents/ChatGPT/design/jibli/store_flow/sim/map.jpg';

const _here = IcPlace(32.37, 15.13, 'البيت · شارع طرابلس');
const _phone = Size(390, 844);
const _small = Size(360, 640);

String _body(String name) => File('test/fixtures/jibli_v13/$name.json').readAsStringSync();

/// a real answer as the app receives it
JibliAnswer _real(String name, {int status = 200}) => JibliApi.read(status, _body(name));

/// a real answer changed in memory (the file is never touched)
JibliAnswer _changed(String name, void Function(Map<String, dynamic> data) edit) {
  final body = jsonDecode(_body(name)) as Map<String, dynamic>;
  edit(body['data'] as Map<String, dynamic>);
  return JibliApi.read(200, jsonEncode(body));
}

/// the open case of a real order, in both places the server writes it
List<Map<String, dynamic>> _cases(Map<String, dynamic> data) {
  final m = data['missing'] as Map<String, dynamic>;
  final open = m['open'] as Map<String, dynamic>;
  return [open, for (final c in m['cases'] as List) if ((c as Map)['id'] == open['id']) c as Map<String, dynamic>];
}

Finder _key(String k) => find.byKey(ValueKey(k));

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

/// the pictures decoded for real (outside the fake clock) before a screen asks for them
Future<void> _pictures(WidgetTester t) => t.runAsync(() async {
      final files = [File(_map), File('assets/images/taxista_icon.png'), ...Directory(_seed).listSync().whereType<File>()];
      for (final f in files) {
        if (!f.existsSync()) continue;
        final done = Completer<void>();
        final ImageProvider image = f.path.startsWith('assets/') ? AssetImage(f.path) as ImageProvider : FileImage(f);
        final stream = image.resolve(ImageConfiguration.empty);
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
    JibliOrderPage.mapView = (m) => SizedBox.expand(child: Image(image: FileImage(File(_map)), fit: BoxFit.cover, alignment: Alignment.topCenter));
  });
  tearDown(() {
    JibliOrderPage.poll = const Duration(seconds: 20);
    Glass.blurs = () => defaultTargetPlatform == TargetPlatform.iOS;
    debugDisableShadows = true;
    rig.dispose();
  });

  final skip = _out == null;

  Future<void> settle(WidgetTester t, [int frames = 6]) async {
    for (var i = 0; i < frames; i++) {
      await t.pump(const Duration(milliseconds: 120));
    }
  }

  Future<void> save(WidgetTester t, String name) => t.runAsync(() async {
        final image = await (_frame.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$_out/$name.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(png!.buffer.asUint8List());
      });

  /// [body] on a phone of [size], then [then], then the picture
  Future<void> shot(WidgetTester t, Widget body, String name, {Size size = _phone, Future<void> Function()? then}) async {
    t.view.physicalSize = size * 3;
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    debugDisableShadows = false;
    JbClock.now = () => t.binding.clock.now();
    JibliOrderPage.poll = const Duration(hours: 1);
    await _pictures(t);
    await t.pumpWidget(RepaintBoundary(
      key: _frame,
      child: MaterialApp(
        navigatorKey: rig.nav,
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
            fontFamily: 'Cairo',
            fontFamilyFallback: const ['Emoji'],
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff0873FF)).copyWith(primary: const Color(0xff0873FF), surface: Colors.white)),
        home: Directionality(textDirection: TextDirection.rtl, child: body),
      ),
    ));
    await t.pump(const Duration(milliseconds: 300));
    await settle(t);
    if (then != null) await then();
    await settle(t);
    await save(t, name);
    debugDisableShadows = true;
    // leave nothing running for the next picture
    await t.pumpWidget(const SizedBox());
    JibliCallWatch.reset();
    await t.pump(const Duration(seconds: 5));
  }

  Widget order(JibliAnswer a, {int id = 1}) {
    rig.api.showA = a;
    return JibliOrderPage(orderId: id);
  }

  // ------------------------------------------------------------------ checkout

  JibliHome home() => JibliHome.of(_real('rider_home').data);

  /// the basket of the real quote: 63 of goods
  JibliCart basket() {
    final h = home();
    final items = JibliCatalog.of(_real('rider_store').data).items;
    JibliProduct by(String name) => items.firstWhere((i) => i.name == name);
    final c = JibliCart.of(mode: 'store', store: h.stores.first, rules: h.rules);
    for (final (name, qty) in [('تونة 160 غرام', 3), ('حليب النسيم 1 لتر', 2), ('رز 5 كيلو', 1), ('زيت ذرة 1.8 لتر', 1)]) {
      for (var i = 0; i < qty; i++) {
        c.add(by(name));
      }
    }
    return c;
  }

  Widget checkout(String quote) {
    rig.api.quoteA = _real(quote);
    return JibliCheckoutPage(home: home(), cart: basket(), here: _here);
  }

  Future<void> down(WidgetTester t, double by) async {
    await t.drag(find.byType(ListView).first, Offset(0, -by));
    await t.pump(const Duration(milliseconds: 300));
  }

  testWidgets('01 checkout: «لو صنف مش موجود؟» closed', (t) async => shot(t, checkout('rider_quote_store'), '01_checkout_row_closed'), skip: skip);

  testWidgets('02 checkout: the row opened, three choices', (t) async {
    await shot(t, checkout('rider_quote_store'), '02_checkout_row_open', then: () async {
      await t.tap(_key('jb-missing-pref-row'));
    });
  }, skip: skip);

  testWidgets('03 checkout: the fee lines where the captain shops (3 + 2) and his line', (t) async {
    await shot(t, checkout('rider_quote_captain'), '03_checkout_fees_captain', then: () => down(t, 600));
  }, skip: skip);

  testWidgets('04 checkout: the fee lines where the store prepares and its line', (t) async {
    await shot(t, checkout('rider_quote_store'), '04_checkout_fees_store', then: () => down(t, 600));
  }, skip: skip);

  testWidgets('05 a store on the hub and its page: «المحل يجهّز»', (t) async {
    await shot(t, Scaffold(backgroundColor: Jb.page, body: SafeArea(child: JibliHomeView(home: home(), here: _here))), '05_hub_store_prepares');
    rig.api.storeA = _real('rider_store');
    await shot(t, JibliStorePage(home: home(), store: home().stores.first, here: _here), '06_store_page_prepares');
  }, skip: skip);

  // ------------------------------------------------------------------ tracking

  /// a real order still looking for a captain, its search clock put back on its own `until` (five minutes after
  /// the order): the samples' `search.seconds_left` was counted from the day they were written, months of seconds
  JibliAnswer searching(String name) => _changed(name, (d) => (d['search'] as Map)['seconds_left'] = 300);

  testWidgets('07 tracking: the store rings', (t) async => shot(t, order(searching('rider_order_ringing')), '07_track_store_ringing'), skip: skip);
  testWidgets('08 tracking: the store accepted', (t) async => shot(t, order(searching('rider_order_accepted')), '08_track_store_accepted'), skip: skip);
  testWidgets('09 tracking: ready at the cashier', (t) async => shot(t, order(_real('rider_order_ready')), '09_track_store_ready'), skip: skip);
  testWidgets('10 tracking: the store did not answer', (t) async => shot(t, order(_real('rider_order_timeout')), '10_track_store_timeout'), skip: skip);

  // ------------------------------------------------------------------ the missing card

  /// the real card with the pilot's photos on its lines (the samples have none)
  JibliAnswer withPhotos() => _changed('rider_order_case_card', (d) {
        for (final c in _cases(d)) {
          (c['item'] as Map)['photo'] = 'seed:grocery_09.jpg';
          (c['substitute'] as Map)['photo'] = 'seed:grocery_10.jpg';
          final photos = ['seed:grocery_10.jpg', 'seed:grocery_11.jpg', 'seed:grocery_12.jpg'];
          var i = 0;
          for (final o in c['options'] as List) {
            if ((o as Map)['action'] == 'accept') o['photo'] = photos[i++ % photos.length];
          }
        }
      });

  /// the real card with its proposed substitute only
  JibliAnswer alone() => _changed('rider_order_case_card', (d) {
        for (final c in _cases(d)) {
          (c['options'] as List).removeWhere((o) => (o as Map)['action'] == 'accept' && o['proposed'] != true);
        }
      });

  testWidgets('11 the card over the map: a substitute and two others (the real sample)', (t) async => shot(t, order(_real('rider_order_case_card')), '11_card_sheet_alternatives'), skip: skip);
  testWidgets('12 the card: the substitute alone', (t) async => shot(t, order(alone()), '12_card_sheet_substitute'), skip: skip);
  testWidgets('13 the card: no substitute', (t) async => shot(t, order(_real('rider_order_case_card_nosub')), '13_card_sheet_none'), skip: skip);
  testWidgets('14 the card: a cash order', (t) async => shot(t, order(_real('rider_order_case_card_cash'), id: 2), '14_card_sheet_cash'), skip: skip);
  testWidgets('15 the card: with photos', (t) async => shot(t, order(withPhotos()), '15_card_sheet_photos'), skip: skip);
  testWidgets('16 the card slid away: it stays at the top of the order', (t) async {
    await shot(t, order(_real('rider_order_case_card')), '16_card_in_order', then: () async {
      rig.nav.currentState!.pop();
    });
  }, skip: skip);
  testWidgets('17 the card over the map: the glass of an iPhone', (t) async {
    Glass.blurs = () => true;
    await shot(t, order(_real('rider_order_case_card')), '17_card_sheet_glass');
  }, skip: skip);

  // ------------------------------------------------------------------ the assistant's call

  /// the real card once the assistant talks (the samples' talking call has no substitute)
  JibliAnswer talkingFive() => _changed('rider_order_case_card', (d) {
        for (final c in _cases(d)) {
          c
            ..['status'] = 'talking'
            ..['seconds_left'] = 60;
        }
      });

  testWidgets('18 the call rings', (t) async => shot(t, order(_real('rider_order_case_calling')), '18_call_ringing'), skip: skip);

  testWidgets('19 the call rings: the glass of an iPhone', (t) async {
    Glass.blurs = () => true;
    await shot(t, order(_real('rider_order_case_calling')), '19_call_ringing_glass');
  }, skip: skip);

  testWidgets('20 the call talks: no substitute (the real sample)', (t) async {
    await shot(t, order(_real('rider_order_case_calling')), '20_call_talking_none', then: () async {
      rig.api.callA = _real('rider_order_case_talking');
      rig.api.showA = _real('rider_order_case_talking');
      await t.tap(_key('jb-call-answer'));
      await t.pump(const Duration(milliseconds: 3200));
    });
  }, skip: skip);

  testWidgets('21 the call talks: five answers', (t) async {
    await shot(t, order(talkingFive()), '21_call_talking_five', then: () async {
      await t.pump(const Duration(milliseconds: 6400));
    });
  }, skip: skip);

  testWidgets('22 the call listens (a phone that hears: line B)', (t) async {
    rig.ears
      ..can = true
      ..takes = const Duration(minutes: 1);
    await shot(t, order(talkingFive()), '22_call_listening', then: () async {
      // the sentences are said (about 3 s each, no clip yet), then it listens
      for (var i = 0; i < 16 && find.byKey(const ValueKey('jb-call-listening')).evaluate().isEmpty; i++) {
        await t.pump(const Duration(seconds: 1));
      }
    });
  }, skip: skip);

  testWidgets('23 the call: his answer and the assistant\'s reply', (t) async {
    await shot(t, order(_real('rider_order_case_calling')), '23_call_reply', then: () async {
      rig.api.callA = _real('rider_order_case_talking');
      rig.api.showA = _real('rider_order_case_talking');
      await t.tap(_key('jb-call-answer'));
      await t.pump(const Duration(milliseconds: 400));
      rig.api.missingA = _real('rider_order_case_done_removed_auto');
      rig.api.showA = _real('rider_order_case_done_removed_auto');
      await t.tap(_key('jb-call-remove'));
      await t.pump(const Duration(milliseconds: 300));
    });
  }, skip: skip);

  testWidgets('24 after the call: what happened, on the order', (t) async {
    await shot(t, order(_real('rider_order_case_calling')), '24_call_result_line', then: () async {
      rig.api.callA = _real('rider_order_case_done_removed_auto');
      rig.api.showA = _real('rider_order_case_done_removed_auto');
      await t.tap(_key('jb-call-decline'));
      await t.pump(const Duration(milliseconds: 1200));
    });
  }, skip: skip);

  // ------------------------------------------------------------------ after the answer

  Future<void> list(WidgetTester t, [double by = 260]) async {
    await t.drag(find.byType(Scrollable).last, Offset(0, -by));
    await t.pump(const Duration(milliseconds: 300));
  }

  testWidgets('25 the order: a swapped line', (t) async => shot(t, order(_real('rider_order_case_done_accepted')), '25_order_line_swapped'), skip: skip);
  testWidgets('26 the order: a swapped line, the list', (t) async => shot(t, order(_real('rider_order_case_done_accepted')), '26_order_line_swapped_list', then: () => list(t)), skip: skip);
  testWidgets('27 the order: a removed line', (t) async => shot(t, order(_real('rider_order_case_done_removed_auto')), '27_order_line_removed'), skip: skip);
  testWidgets('28 the order: a removed line, the list', (t) async => shot(t, order(_real('rider_order_case_done_removed_auto')), '28_order_line_removed_list', then: () => list(t)), skip: skip);
  testWidgets('29 cancelled for a missing item', (t) async => shot(t, order(_real('rider_order_cancelled_missing')), '29_cancelled_missing'), skip: skip);

  testWidgets('30 a short wallet for the substitute', (t) async {
    await shot(t, order(_real('rider_order_case_card')), '30_low_balance', then: () async {
      rig.api.missingA = _real('rider_answer_low_balance', status: 422);
      await t.tap(_key('jb-miss-alt-1'));
    });
  }, skip: skip);

  // ------------------------------------------------------------------ a small phone, the densest screens

  testWidgets('31 small phone: the card with two others', (t) async => shot(t, order(_real('rider_order_case_card')), '31_small_card_sheet', size: _small), skip: skip);
  testWidgets('32 small phone: the call with five answers', (t) async {
    await shot(t, order(talkingFive()), '32_small_call_talking_five', size: _small, then: () async {
      await t.pump(const Duration(milliseconds: 6400));
    });
  }, skip: skip);
  testWidgets('33 small phone: tracking, ready', (t) async => shot(t, order(_real('rider_order_ready')), '33_small_track_ready', size: _small), skip: skip);
  testWidgets('34 small phone: checkout, the row open', (t) async {
    await shot(t, checkout('rider_quote_store'), '34_small_checkout_row_open', size: _small, then: () async {
      await t.ensureVisible(_key('jb-missing-pref-row'));
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(_key('jb-missing-pref-row'));
    });
  }, skip: skip);
  testWidgets('35 small phone: the card in the order', (t) async {
    await shot(t, order(_real('rider_order_case_card')), '35_small_card_in_order', size: _small, then: () async {
      rig.nav.currentState!.pop();
    });
  }, skip: skip);
  testWidgets('36 small phone: the call rings', (t) async => shot(t, order(_real('rider_order_case_calling')), '36_small_call_ringing', size: _small), skip: skip);

  // keep the imports of the pieces these pictures are about
  test('the pieces exist', () => expect([JibliMissingCard, JibliCallPage].length, 2));
}
