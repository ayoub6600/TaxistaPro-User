// Renders the end-of-ride screen and the searching sheet to PNG for review (not a regression test).
// Skipped unless SHOTS_OUT is set:
//   SHOTS_OUT=/path/to/dir SHOTS_PREFIX=after flutter test test/rider_polish_shots_test.dart --tags shots
@Tags(['shots'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taxista/functions/functions.dart';
import 'package:taxista/games/ride_host.dart';
import 'package:taxista/games/waiting_games.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation/waiting/request_menu.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation/waiting/waiting_screen.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation/waiting/waiting_search.dart';
import 'package:taxista/pages/onTripPage/invoice.dart';
import 'package:taxista/pages/onTripPage/widgets/cancellation_sheet.dart';
import 'package:taxista/styles/styles.dart';
import 'package:taxista/translations/translation.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' show CameraPosition, LatLng;

final String? _out = Platform.environment['SHOTS_OUT'];
final String _prefix = Platform.environment['SHOTS_PREFIX'] ?? 'after';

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
    'NotoSans', 'NotoSans_regular', 'NotoSans_500', 'NotoSans_600', 'NotoSans_700', 'SFArabic',
  ]) {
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
      child: ScreenUtilInit(
        designSize: const Size(360, 690),
        minTextAdapt: true,
        splitScreenMode: true,
        builder: (_, __) => MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: 'Roboto', fontFamilyFallback: const ['SFArabic'], useMaterial3: true),
          home: home,
        ),
      ),
    );

Future<void> _save(WidgetTester t, String name) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
  await t.runAsync(() async {
    final image = await (_frame.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/${_prefix}_$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

/// a made-up ride as the server sends it (no real names or phones)
Map<String, dynamic> _ride(String paymentOpt,
        {Map<String, dynamic> bill = const {}, Map<String, dynamic> extra = const {}}) =>
    {
      'id': 'shots-ride-1',
      'request_number': 'REQ_000512',
      'is_rental': false,
      'is_bid_ride': 0,
      'is_completed': 1,
      'total_distance': '0.71',
      'unit': 'KM',
      'total_time': 0,
      'pick_address': '93FR+H87، مصراتة، ليبيا',
      'drop_address': '93GV+2QM، شارع طرابلس، مصراتة، ليبيا',
      'payment_opt': paymentOpt,
      'is_paid': paymentOpt == '2' ? 1 : 0,
      'payment_type': 'cash,wallet',
      'requested_currency_symbol': 'LYD',
      'vehicle_type_name': 'تاكسيستا اقتصادي',
      'driverDetail': {
        'data': {
          'name': 'أحمد علي',
          'profile_picture': '',
          'car_make_name': 'تويوتا',
          'car_model_name': 'كورولا',
          'car_color': 'أبيض',
          'car_number': '5-123456',
        }
      },
      'requestBill': {
        'data': {
          'base_price': 5,
          'distance_price': 3.5,
          'time_price': 1.5,
          'waiting_charge': 0,
          'waiting_charge_per_min': 0.5,
          'calculated_waiting_time': 0,
          'cancellation_fee': 0,
          'airport_surge_fee': 0,
          'admin_commision': 0,
          'promo_discount': null,
          'service_tax': 0,
          'total_amount': 10,
          'wallet_paid_amount': paymentOpt == '2' ? 10 : 0,
          'cash_due_amount': paymentOpt == '2' ? 0 : 10,
          'requested_currency_symbol': 'LYD',
          ...bill,
        }
      },
      ...extra,
    };

/// stands in for the server's «الشكبة» web game: a card table drawn here (a web view cannot draw in a test)
class _TableGame extends TaxistaGame {
  const _TableGame();
  @override
  String get id => 'shkobba';
  @override
  String get title => 'الشكبة';
  @override
  String get pitch => 'العب شكبة وأنت تستنى';
  @override
  IconData get icon => Icons.grid_view_rounded;
  @override
  String get badge => 'الشكبة';
  @override
  Widget build(BuildContext context, GameSession session) => CustomPaint(painter: _TablePainter());
}

class _TablePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xff0F5A3A));
    final card = Paint()..color = Colors.white;
    final red = Paint()..color = const Color(0xffC62828);
    for (var i = 0; i < 4; i++) {
      final r = RRect.fromRectAndRadius(
          Rect.fromLTWH(size.width * (0.18 + i * 0.17), size.height * 0.3, size.width * 0.13, size.height * 0.4),
          const Radius.circular(6));
      canvas.drawRRect(r, card);
      canvas.drawCircle(r.center, 7, red);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

void main() {
  final skip = _out == null;
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await _fonts();
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    GamesTheme.useGoogleFonts = false;
    GameProgress.instance.resetForTest();
    WaitingGamesConfig.loadFrom(null, tryoutBuild: true);
    choosenLanguage = 'ar';
    languageDirection = 'rtl';
    tripStops = [];
    buttonColor = theme; // as the app sets it at start (light theme)
  });

  Future<void> invoice(WidgetTester t, String paymentOpt, String name,
      {Map<String, dynamic> bill = const {},
      Map<String, dynamic> extra = const {},
      bool openFare = false,
      bool scroll = false}) async {
    await _phone(t);
    final errors = FlutterError.onError;
    FlutterError.onError = (d) {
      if ('${d.exception}'.contains('HTTP') || '${d.exception}'.contains('NetworkImage')) return; // the photo
      errors?.call(d);
    };
    addTearDown(() => FlutterError.onError = errors);
    userRequestData = _ride(paymentOpt, bill: bill, extra: extra);
    await t.pumpWidget(_app(const Invoice()));
    if (openFare) {
      await t.tap(find.text('تفاصيل الأجرة'));
      await t.pumpAndSettle();
    }
    if (scroll) {
      await t.drag(find.byType(ListView), const Offset(0, -500));
      await t.pumpAndSettle();
    }
    await _save(t, name);
    userRequestData = {};
  }

  testWidgets('invoice cash', (t) => invoice(t, '1', '1_invoice_cash'), skip: skip);
  testWidgets('invoice cash, fare open', (t) => invoice(t, '1', '1b_invoice_cash_fare_open', openFare: true),
      skip: skip);
  testWidgets(
      'invoice cash with an old balance and a discount',
      (t) => invoice(t, '1', '1c_invoice_old_balance_discount',
          bill: {'prior_balance_collected': 4, 'promo_discount': 2, 'total_amount': 8, 'cash_due_amount': 8},
          openFare: true,
          scroll: true),
      skip: skip);
  testWidgets('invoice wallet', (t) => invoice(t, '2', '2_invoice_wallet'), skip: skip);
  testWidgets(
      'invoice with a stop on the way («وقفة في النص»)',
      (t) => invoice(t, '1', '1d_invoice_mid_stop',
          bill: {'waiting_charge': 2.5, 'calculated_waiting_time': 7, 'total_amount': 15.5, 'cash_due_amount': 15.5},
          extra: {
            'mid_stop': {'enabled': true},
            'mid_stops': [
              {
                'id': 7,
                'order': 1,
                'address': 'صيدلية النور، شارع بنغازي',
                'extra': 3,
                'wait_charge': 1.5,
                'wait_minutes': 4
              },
            ],
          },
          openFare: true,
          scroll: true),
      skip: skip);
  testWidgets(
      'invoice of an open ride («مشوار مفتوح»)',
      (t) => invoice(t, '1', '1e_invoice_open_ride', bill: {
            'total_distance': 4.6,
            'total_time': 23,
            'base_price': 5,
            'distance_price': 3.9,
            'time_price': 0,
            'waiting_charge': 1.5,
            'calculated_waiting_time': 3,
            'total_amount': 10.4,
            'cash_due_amount': 10.4
          }, extra: {
            'total_distance': 4.6,
            'total_time': 23,
            'open_ride': {'opening': 5, 'included_km': 2, 'per_km': 1.5, 'wait_free_minutes': 2, 'wait_per_min': 0.5},
            'open_steps': {
              'enabled': true,
              'start': {'address': 'شارع طرابلس، مصراتة', 'at': '2026-12-05T18:02:00'},
              'legs': [
                {
                  'seq': 1,
                  'address': 'صيدلية النور، شارع بنغازي',
                  'state': 'done',
                  'arrived_at': '2026-12-05T18:10:00'
                },
                {'seq': 2, 'address': 'سوق الذهب، مصراتة', 'state': 'done', 'arrived_at': '2026-12-05T18:25:00'},
              ],
            },
          }),
      skip: skip);

  /// the waiting screen as the booking screen hosts it: [over] is its cancel sheet (the screen covers the games then)
  Widget waiting({bool box = true, Widget? over}) {
    final controller = WaitingGamesController()..play(const _TableGame());
    return Scaffold(
      body: GamesCover(
        covered: over != null,
        child: Stack(children: [
          const Positioned.fill(child: ColoredBox(color: Color(0xffE9EEF3))),
          Positioned.fill(
            child: WaitingTurnsScreen(
              search: const WaitingSearch(stage: WaitingStage.everyone, count: 5),
              camera: ValueNotifier<CameraPosition?>(null),
              mapPadding: const EdgeInsets.only(top: 131, bottom: 420),
              pickup: const LatLng(32.3754, 15.0925),
              price: '10 د.ل',
              onMenu: () {},
              animate: false,
              games: box
                  ? WaitingGamesBox(status: RideGamesHost.status, controller: controller, height: 200, onClose: () {})
                  : PlayWhileWaitingButton(onTap: () {}),
            ).withMore(),
          ),
          if (over != null) over,
        ]),
      ),
    );
  }

  Widget cancelSheet() => CancellationSheet(
        // five reasons, as the admin's list has about that many
        reasons: const [
          {'id': '1', 'reason': 'لقيت وسيلة ثانية'},
          {'id': '2', 'reason': 'غيّرت رأيي'},
          {'id': '3', 'reason': 'الكابتن بعيد'},
          {'id': '4', 'reason': 'طلبت بالغلط'},
          {'id': '5', 'reason': 'السعر غالي'},
        ],
        selectedReasonId: '2',
        otherValue: 'others',
        copy: Map<String, dynamic>.from(languages['ar']),
        errorText: '',
        onReasonSelected: (_) {},
        onCustomReasonChanged: (_) {},
        onKeepRide: () {},
        onConfirmCancellation: () async {},
      );

  testWidgets('searching sheet', (t) async {
    await _phone(t);
    await t.pumpWidget(_app(waiting(box: false)));
    await _save(t, '3_searching_sheet');
  }, skip: skip);

  testWidgets('searching sheet, game open', (t) async {
    await _phone(t);
    await t.pumpWidget(_app(waiting()));
    await _save(t, '3b_searching_sheet_game_open');
  }, skip: skip);

  testWidgets('the ⋮ menu open', (t) async {
    await _phone(t);
    await t.pumpWidget(_app(waiting()));
    await t.tap(find.byIcon(Icons.more_vert_rounded));
    await t.pumpAndSettle();
    await _save(t, '4_more_menu_open');
  }, skip: skip);

  testWidgets('cancel confirm over the game', (t) async {
    await _phone(t);
    await t.pumpWidget(_app(waiting(over: cancelSheet())));
    await _save(t, '5_cancel_over_game');
  }, skip: skip);
}

extension on WaitingTurnsScreen {
  /// «⋮» opens the request's menu, as the booking screen does
  Widget withMore() => Builder(
        builder: (context) => WaitingTurnsScreen(
          search: search,
          camera: camera,
          mapPadding: mapPadding,
          pickup: pickup,
          price: price,
          onMenu: onMenu,
          animate: animate,
          games: games,
          onMore: () => SearchingRequestMenu.show(context, rtl: true, onCancel: () {}),
        ),
      );
}
