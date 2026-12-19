import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taxista/functions/functions.dart';
import 'package:taxista/games/waiting_games.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation/waiting/request_menu.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation/waiting/waiting_search.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation/waiting/waiting_sheet.dart';
import 'package:taxista/pages/onTripPage/invoice.dart';
import 'package:taxista/pages/onTripPage/invoice_receipt.dart';
import 'package:taxista/pages/onTripPage/widgets/cancellation_sheet.dart';
import 'package:taxista/translations/translation.dart';

/// a made-up ride as the server sends it (no real names or phones)
Map<String, dynamic> _ride(
        {String pay = '1',
        int paid = 0,
        Map<String, dynamic> bill = const {},
        Map<String, dynamic> extra = const {}}) =>
    {
      'id': 'ride-1',
      'request_number': 'REQ_000512',
      'is_rental': false,
      'is_bid_ride': 0,
      'total_distance': '0.71',
      'unit': 'KM',
      'total_time': 0,
      'pick_address': '93FR+H87، مصراتة، ليبيا',
      'drop_address': 'شارع طرابلس، مصراتة',
      'payment_opt': pay,
      'is_paid': paid,
      'payment_type': 'cash,wallet',
      'requested_currency_symbol': 'LYD',
      'driverDetail': {
        'data': {
          'name': 'أحمد علي',
          'profile_picture': '',
          'car_make_name': 'تويوتا',
          'car_model_name': 'كورولا',
          'car_color': 'أبيض'
        }
      },
      'requestBill': {
        'data': {
          'base_price': 5,
          'distance_price': 3.5,
          'time_price': 1.5,
          'waiting_charge': 0,
          'cancellation_fee': 0,
          'admin_commision': 0,
          'promo_discount': null,
          'service_tax': 0,
          'total_amount': 10,
          'wallet_paid_amount': 0,
          'cash_due_amount': 10,
          'requested_currency_symbol': 'LYD',
          ...bill,
        }
      },
      ...extra,
    };

/// stands in for a game (a web game cannot run in a test)
class _BoardGame extends TaxistaGame {
  const _BoardGame();
  @override
  String get id => 'board';
  @override
  String get title => 'لعبة';
  @override
  String get pitch => 'لعبة للاختبار';
  @override
  IconData get icon => Icons.grid_view_rounded;
  @override
  String get badge => 'لعبة';
  @override
  Widget build(BuildContext context, GameSession session) => const _BoardView();
}

class _BoardView extends StatelessWidget {
  const _BoardView();
  @override
  Widget build(BuildContext context) => const ColoredBox(color: Colors.green);
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    GamesTheme.useGoogleFonts = false;
    GameProgress.instance.resetForTest();
    WaitingGamesConfig.loadFrom(null, tryoutBuild: true);
    choosenLanguage = 'ar';
    languageDirection = 'rtl';
    tripStops = [];
  });

  Future<void> phone(WidgetTester t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
  }

  group('end of ride: the words', () {
    test('a plus-code in front of an address goes; only a code reads «النقطة على الخريطة»', () {
      expect(receiptAddress('93FR+H87، مصراتة، ليبيا'), 'مصراتة، ليبيا');
      expect(receiptAddress('8G7V+2QM مصراتة'), 'مصراتة');
      expect(receiptAddress('93FR+H87'), 'النقطة على الخريطة');
      expect(receiptAddress('93FR+H87، '), 'النقطة على الخريطة');
      expect(receiptAddress(null), 'النقطة على الخريطة');
      expect(receiptAddress('شارع طرابلس، مصراتة'), 'شارع طرابلس، مصراتة');
      // a code later in the text is the address itself: kept
      expect(receiptAddress('قرب 93FR+H87'), 'قرب 93FR+H87');
      expect(receiptAddress('93FR+H87', arabic: false), 'Point on the map');
    });

    test('under a minute is «أقل من دقيقة», never «0 دقيقة»', () {
      expect(receiptMinutes(0), 'أقل من دقيقة');
      expect(receiptMinutes('0.4'), 'أقل من دقيقة');
      expect(receiptMinutes(null), 'أقل من دقيقة');
      expect(receiptMinutes(1), 'دقيقة');
      expect(receiptMinutes('2'), 'دقيقتين');
      expect(receiptMinutes(5), '5 دقائق');
      expect(receiptMinutes(12), '12 دقيقة');
      expect(receiptMinutes(0, arabic: false), 'Under a minute');
    });

    test('distance «0.71 كم»; none when the server has none', () {
      expect(receiptDistance('0.71', 'KM'), '0.71 كم');
      expect(receiptDistance('1,234.50', 'KM'), '1234.5 كم');
      expect(receiptDistance('3', 'MILES'), '3.00 ميل');
      expect(receiptDistance('0.00', 'KM'), isNull);
      expect(receiptDistance(null, 'KM'), isNull);
    });

    test('cash: «ادفع للكابتن نقدًا 10 د.ل», the fare lines, the total', () {
      final m = RideReceiptModel.fromRide(_ride(), arabic: true);
      expect(m.amountTitle, 'ادفع للكابتن نقدًا');
      expect(m.amount, '10 د.ل');
      expect(m.chip, 'نقدًا');
      expect(m.pay, ReceiptPay.cash);
      expect(m.pickup, 'مصراتة، ليبيا');
      expect(m.minutes, 'أقل من دقيقة');
      expect(m.carLine, 'تويوتا · كورولا · أبيض');
      expect(m.lines.map((l) => l.label), ['الأجرة الأساسية', 'سعر المسافة', 'سعر الوقت']);
      expect(m.total, '10 د.ل');
      // the captain said he got it: past tense
      expect(RideReceiptModel.fromRide(_ride(paid: 1), arabic: true).amountTitle, 'دفعت للكابتن نقدًا');
    });

    test('wallet, wallet + cash, card', () {
      final wallet = RideReceiptModel.fromRide(
          _ride(pay: '2', paid: 1, bill: {'wallet_paid_amount': 10, 'cash_due_amount': 0}),
          arabic: true);
      expect(wallet.amountTitle, 'دُفعت من محفظتك');
      expect(wallet.amount, '10 د.ل');
      expect(wallet.chip, 'المحفظة');

      final split = RideReceiptModel.fromRide(_ride(pay: '3', bill: {'wallet_paid_amount': 6, 'cash_due_amount': 4}),
          arabic: true);
      expect(split.amountTitle, 'ادفع للكابتن نقدًا');
      expect(split.amount, '4 د.ل');
      expect(split.chip, 'المحفظة + نقدًا');
      expect(split.notes, ['دُفع من محفظتك: 6 د.ل', 'إجمالي الأجرة: 10 د.ل']);

      final card = RideReceiptModel.fromRide(_ride(pay: '0'), arabic: true);
      expect(card.amountTitle, 'تدفعها بالبطاقة');
      expect(card.chip, 'البطاقة');
    });

    test('owner 12-10: the waiting inside the trip has its own line; an older bill keeps one line', () {
      final m = RideReceiptModel.fromRide(
          _ride(bill: {'waiting_charge': 14.5, 'calculated_waiting_time': 29, 'wait_inside_minutes': 25, 'wait_inside_charge': 12.5}),
          arabic: true);
      final byLabel = {for (final l in m.lines) l.label: l};
      expect(byLabel['الانتظار قبل المشوار (4 د)']!.value, '2 د.ل');
      expect(byLabel['انتظار داخل المشوار (25 د)']!.value, '12.50 د.ل');
      expect(byLabel.keys.where((k) => k.startsWith('الانتظار (')), isEmpty);
      // all of it inside: no «قبل الرحلة» line
      final inside = RideReceiptModel.fromRide(
          _ride(bill: {'waiting_charge': 5, 'calculated_waiting_time': 10, 'wait_inside_minutes': 10, 'wait_inside_charge': 5}),
          arabic: true);
      expect(inside.lines.map((l) => l.label).where((l) => l.contains('انتظار')), ['انتظار داخل المشوار (10 د)']);
      // a bill from before 12-10 (no inside part): the one line as before
      final old = RideReceiptModel.fromRide(_ride(bill: {'waiting_charge': 3, 'calculated_waiting_time': 6}), arabic: true);
      expect(old.lines.map((l) => l.label).where((l) => l.contains('انتظار')), ['الانتظار (6 د)']);
    });

    test('the old balance, the discount, the earlier fee and the agreed-price discount stay', () {
      final m = RideReceiptModel.fromRide(
          _ride(bill: {
            'prior_balance_collected': 4,
            'promo_discount': 2,
            'cancellation_fee': 3,
            'negotiated_fare_adjustment': -1.5,
          }),
          arabic: true);
      expect(m.amountTitle, 'تدفع للكابتن نقدًا');
      expect(m.amount, '14 د.ل');
      expect(m.notes, ['أجرة المشوار 10 د.ل']);
      expect(m.priorNote, 'رصيد سابق عليك 4 د.ل');
      final byLabel = {for (final l in m.lines) l.label: l};
      expect(byLabel['الخصم']!.value, '\u2066-2\u2069 د.ل'); // «-2 د.ل», the sign kept with the number
      expect(byLabel['خصم السعر المتفق عليه']!.value, '\u2066-1.50\u2069 د.ل');
      expect(byLabel['الخصم']!.discount, isTrue);
      expect(byLabel['رسوم إلغاء سابق']!.value, '3 د.ل');
      expect(byLabel['خصم السعر المتفق عليه']!.discount, isTrue);
    });

    test('a ride with an agreed price: the amount, no fare lines', () {
      final m = RideReceiptModel.fromRide(
          _ride(extra: {'is_bid_ride': 1, 'accepted_ride_fare': 12}, bill: {'total_amount': 12}),
          arabic: true);
      expect(m.amount, '12 د.ل');
      expect(m.lines, isEmpty);
    });

    test('the stops before the drop are listed, the drop is not repeated', () {
      final m = RideReceiptModel.fromRide(_ride(), arabic: true, stops: [
        {'address': '93FR+H87، الكورنيش'},
        {'address': 'شارع طرابلس، مصراتة'},
      ]);
      expect(m.stops, ['الكورنيش']);
    });

    test('«وقفة في النص»: each stop and its wait; the plain waiting line is without it', () {
      final m = RideReceiptModel.fromRide(
          _ride(bill: {
            'waiting_charge': 2.5,
            'calculated_waiting_time': 7
          }, extra: {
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
          }),
          arabic: true);
      final lines = {for (final l in m.lines) l.label: l.value};
      expect(lines['وقفة في النص · صيدلية النور'], '\u2066+3\u2069 د.ل');
      expect(lines['انتظار في الوقفة · 4 د'], '1.50 د.ل');
      expect(lines['الانتظار'], '1 د.ل');
      expect(lines.keys.where((k) => k.startsWith('الانتظار (')), isEmpty);
    });
  });

  group('end of ride: the screen', () {
    Widget host(Widget child) => MaterialApp(home: child);

    testWidgets('one clear button «قيّم الكابتن», no «اختر طريقة الدفع», no «0 دقيقة», no plus-code', (t) async {
      await phone(t);
      var rated = 0;
      await t.pumpWidget(host(RideReceipt(
        model: RideReceiptModel.fromRide(_ride(), arabic: true),
        primaryLabel: 'قيّم الكابتن',
        onPrimary: () => rated++,
      )));
      expect(find.text('اختر طريقة الدفع'), findsNothing);
      expect(find.textContaining('0 دقيقة'), findsNothing);
      expect(find.text('أقل من دقيقة'), findsOneWidget);
      expect(find.textContaining('93FR+H87'), findsNothing);
      expect(find.text('مصراتة، ليبيا'), findsOneWidget);
      expect(find.text('ادفع للكابتن نقدًا'), findsOneWidget);
      expect(find.text('10 د.ل'), findsWidgets);
      expect(find.byKey(const ValueKey('receipt-link')), findsNothing);
      await t.tap(find.text('قيّم الكابتن'));
      expect(rated, 1);
    });

    testWidgets('the fare lines open in place; the ride number copies', (t) async {
      await phone(t);
      String? copied;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
        return null;
      });
      addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await t.pumpWidget(host(RideReceipt(
        model: RideReceiptModel.fromRide(_ride(), arabic: true),
        primaryLabel: 'قيّم الكابتن',
        onPrimary: () {},
      )));
      expect(find.text('الأجرة الأساسية'), findsNothing);
      await t.tap(find.byKey(const ValueKey('receipt-fare-toggle')));
      await t.pumpAndSettle();
      expect(find.text('الأجرة الأساسية'), findsOneWidget);
      expect(find.text('الإجمالي'), findsOneWidget);

      await t.ensureVisible(find.byKey(const ValueKey('receipt-copy')));
      await t.tap(find.byKey(const ValueKey('receipt-copy')));
      await t.pump();
      expect(copied, 'REQ_000512');
      expect(find.text('اتنسخ'), findsOneWidget);
      await t.pump(const Duration(seconds: 3));
      expect(find.text('اتنسخ'), findsNothing);
    });

    testWidgets('the invoice page: cash goes straight to the rating; an unpaid card ride pays, with a small link',
        (t) async {
      await phone(t);
      Widget page() => ScreenUtilInit(
            designSize: const Size(360, 690),
            builder: (_, __) => const MaterialApp(home: Invoice()),
          );
      userRequestData = _ride();
      await t.pumpWidget(page());
      expect(find.text('قيّم الكابتن'), findsOneWidget);
      expect(find.text('اختر طريقة الدفع'), findsNothing);
      expect(find.text('غيّر طريقة الدفع'), findsNothing);

      userRequestData = _ride(pay: '0');
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(page());
      expect(find.text('ادفع بالبطاقة'), findsOneWidget);
      expect(find.text('قيّم الكابتن'), findsNothing);
      await t.tap(find.text('غيّر طريقة الدفع'));
      await t.pump();
      expect(find.text(languages['ar']['text_paymentmethod']), findsOneWidget);
      userRequestData = {};
    });

    testWidgets('an open ride («مشوار مفتوح») keeps its own card in place of the route and the fare', (t) async {
      await phone(t);
      userRequestData = _ride(extra: {
        'open_ride': {'opening': 5, 'included_km': 2, 'per_km': 1.5, 'wait_free_minutes': 2, 'wait_per_min': 0.5},
        'open_steps': {
          'enabled': true,
          'start': {'address': 'شارع طرابلس، مصراتة', 'at': '2026-12-05T18:02:00'},
          'legs': [
            {'seq': 1, 'address': 'صيدلية النور، شارع بنغازي', 'state': 'done', 'arrived_at': '2026-12-05T18:10:00'},
          ],
        },
      });
      await t.pumpWidget(ScreenUtilInit(
        designSize: const Size(360, 690),
        builder: (_, __) => const MaterialApp(home: Invoice()),
      ));
      expect(find.byKey(const ValueKey('open-invoice')), findsOneWidget);
      expect(find.byKey(const ValueKey('receipt-fare-toggle')), findsNothing);
      expect(find.text('قيّم الكابتن'), findsOneWidget);
      userRequestData = {};
    });
  });

  group('searching sheet', () {
    testWidgets('«⋮» on top, the price takes the full width, no «إلغاء» in its row', (t) async {
      await phone(t);
      var menu = 0;
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: WaitingSheet(
              search: const WaitingSearch(stage: WaitingStage.everyone, count: 5),
              price: '10 د.ل',
              onMore: () => menu++,
            ),
          ),
        ),
      ));
      expect(find.text('إلغاء'), findsNothing);
      final price = t.getRect(find.ancestor(of: find.text('سعر المشوار'), matching: find.byType(Container)).first);
      expect(price.width, closeTo(390 - 40, 0.5)); // the sheet's width less its padding
      // «⋮» sits above the price, at the title's end
      final more = t.getRect(find.byIcon(Icons.more_vert_rounded));
      expect(more.bottom, lessThan(price.top));
      await t.tap(find.byIcon(Icons.more_vert_rounded));
      expect(menu, 1);
    });

    testWidgets('the menu: «إلغاء الطلب» in red closes itself, then opens the cancel flow', (t) async {
      await phone(t);
      var cancelled = 0;
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => SearchingRequestMenu.show(context, rtl: true, onCancel: () => cancelled++),
              child: const Text('⋮'),
            ),
          ),
        ),
      ));
      await t.tap(find.text('⋮'));
      await t.pumpAndSettle();
      final title = t.widget<Text>(find.text('إلغاء الطلب'));
      expect(title.style!.color, const Color(0xffD92D20));
      await t.tap(find.text('إلغاء الطلب'));
      await t.pumpAndSettle();
      expect(cancelled, 1);
      expect(find.text('إلغاء الطلب'), findsNothing);
    });
  });

  group('the cancel confirm over the game', () {
    Widget scene({required bool cancelling, required WaitingGamesController controller}) => ScreenUtilInit(
          designSize: const Size(360, 690),
          builder: (_, __) => MaterialApp(
            home: Scaffold(
              body: GamesCover(
                covered: cancelling,
                child: Stack(children: [
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: WaitingSheet(
                      search: const WaitingSearch(stage: WaitingStage.everyone, count: 5),
                      price: '10 د.ل',
                      onMore: () {},
                      games: WaitingGamesBox(
                          status: ValueNotifier(_status), controller: controller, height: 200, onClose: () {}),
                    ),
                  ),
                  if (cancelling)
                    CancellationSheet(
                      reasons: const [
                        {'id': '1', 'reason': 'غيّرت رأيي'},
                      ],
                      selectedReasonId: '1',
                      otherValue: 'others',
                      copy: Map<String, dynamic>.from(languages['ar']),
                      errorText: '',
                      onReasonSelected: (_) {},
                      onCustomReasonChanged: (_) {},
                      onKeepRide: () {},
                      onConfirmCancellation: () async {},
                    ),
                ]),
              ),
            ),
          ),
        );

    testWidgets('no rounded clip sits over the game (iOS cut the sheet above a web game to it)', (t) async {
      await phone(t);
      final controller = WaitingGamesController()..play(const _BoardGame());
      addTearDown(controller.dispose);
      await t.pumpWidget(scene(cancelling: false, controller: controller));
      expect(find.byType(_BoardView), findsOneWidget);
      expect(find.ancestor(of: find.byType(_BoardView), matching: find.byType(ClipRRect)), findsNothing);
      expect(find.ancestor(of: find.byType(_BoardView), matching: find.byType(ClipPath)), findsNothing);
      expect(find.ancestor(of: find.byType(_BoardView), matching: find.byType(ClipRect)), findsWidgets);
    });

    testWidgets('the confirm opens: the game pauses and steps aside; both buttons work; closed: the game is back',
        (t) async {
      await phone(t);
      final controller = WaitingGamesController()..play(const _BoardGame());
      addTearDown(controller.dispose);
      await t.pumpWidget(scene(cancelling: false, controller: controller));
      controller.tapToStart();
      await t.pump();
      expect(controller.session!.paused.value, isFalse);

      await t.pumpWidget(scene(cancelling: true, controller: controller));
      expect(controller.session!.paused.value, isTrue);
      expect(find.byType(_BoardView), findsNothing);
      expect(find.text('اللعبة واقفة لحظة'), findsOneWidget);
      // the confirm's two buttons are on top and take the taps
      expect(t.getRect(find.byKey(const ValueKey('ride-cancel-keep'))).isEmpty, isFalse);
      await t.tap(find.byKey(const ValueKey('ride-cancel-keep')));
      await t.tap(find.byKey(const ValueKey('ride-cancel-confirm')));

      await t.pumpWidget(scene(cancelling: false, controller: controller));
      expect(find.byType(_BoardView), findsOneWidget);
      expect(find.text('اضغط باش تكمّل'), findsOneWidget);
    });

    testWidgets('a menu pushed over the box (the «⋮» sheet) steps the game aside too', (t) async {
      await phone(t);
      final controller = WaitingGamesController()..play(const _BoardGame());
      addTearDown(controller.dispose);
      await t.pumpWidget(scene(cancelling: false, controller: controller));
      final context = t.element(find.byType(WaitingGamesBox));
      SearchingRequestMenu.show(context, rtl: true, onCancel: () {});
      await t.pumpAndSettle();
      expect(find.byType(_BoardView), findsNothing);
      expect(controller.session!.paused.value, isTrue);
      Navigator.of(context).pop();
      await t.pumpAndSettle();
      expect(find.byType(_BoardView), findsOneWidget);
    });
  });
}

final _status = RideGameStatus(phase: 'searching', onBackToTrip: () {});
