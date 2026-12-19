import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:taxista/functions/functions.dart';
import 'package:taxista/pages/NavigatorPages/walletpage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taxista/transfers/transfer_api.dart';
import 'package:taxista/transfers/transfer_book.dart';
import 'package:taxista/transfers/transfer_confirm_gate.dart';
import 'package:taxista/transfers/transfer_models.dart';
import 'package:taxista/transfers/transfer_page.dart';

import 'transfers_fakes.dart';

/// «تحويل» in the rider app: the fee to the cent, the server's refusal order, and the page from
/// phone + amount to the receipt against a mocked server.
void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() {
    choosenLanguage = 'ar';
    languageDirection = 'rtl';
    TransferConfirmGate.instance = const PassThroughConfirmGate();
  });
  tearDown(() => TransferApi.client = null);

  group('the fee', () {
    test('1% rounded up to 0.01, like the server', () {
      expect(TransferMoney.fee(50, 1), 0.5);
      expect(TransferMoney.fee(0.25, 1), 0.01);
      expect(TransferMoney.fee(12.34, 1), 0.13);
      expect(TransferMoney.fee(99.99, 1), 1.0);
      expect(TransferMoney.fee(50, 0), 0);
      expect(TransferMoney.total(50, 1), 50.5);
      expect(TransferMoney.total(12.34, 1), 12.47);
    });

    test('money is written 50 / 0.50 / 12.34 د.ل', () {
      expect(TransferMoney.format(50), '50 د.ل');
      expect(TransferMoney.format(0.5), '0.50 د.ل');
      expect(TransferMoney.format(12.34), '12.34 د.ل');
      expect(TransferMoney.format(120.5), '120.50 د.ل');
      expect(TransferMoney.percent(1), '1%');
      expect(TransferMoney.percent(0.5), '0.5%');
    });
  });

  group('what he types', () {
    test('Arabic digits, «٫» or «,» as the point, two decimals at most', () {
      expect(TransferMoney.parseAmount('٥٠'), 50);
      expect(TransferMoney.parseAmount('١٢٫٣٤'), 12.34);
      expect(TransferMoney.parseAmount('12,5'), 12.5);
      expect(TransferMoney.parseAmount(' 0.25 '), 0.25);
      expect(TransferMoney.parseAmount('7.'), 7);
      expect(TransferMoney.parseAmount('.5'), 0.5);
      expect(TransferMoney.parseAmount('1.234'), isNull);
      expect(TransferMoney.parseAmount('1.2.3'), isNull);
      expect(TransferMoney.parseAmount('abc'), isNull);
      expect(TransferMoney.parseAmount(''), isNull);
    });

    test('the phone as the server wants it', () {
      expect(TransferMoney.normalizePhone('٠٩١ ٢٣٤-٥٦٧٨'), '0912345678');
      expect(TransferMoney.normalizePhone('+218 91 234 5678'), '+218912345678');
    });
  });

  group('refusals before any call, in the server\'s order', () {
    TransferState s({num balance = 120.5, num gift = 20, num sendable = 99.5, num dailyLeft = 100, int countLeft = 10}) =>
        TransferState.fromJson(fakeState(balance: balance, gift: gift, sendable: sendable, dailyLeft: dailyLeft, countLeft: countLeft));

    test('each rule with its words', () {
      expect(s().refusal(0.2), 'أقل تحويل 0.25 د.ل.');
      expect(s(countLeft: 0).refusal(5), 'وصلت 10 تحويلات اليوم. تقدر تحوّل من بكرة.');
      expect(s(dailyLeft: 30).refusal(50), 'وصلت حد اليوم: تقدر تحوّل 30 د.ل بس لين بكرة.');
      expect(s(dailyLeft: 0).refusal(5), 'وصلت حد اليوم (100 د.ل). تقدر تحوّل من بكرة.');
      expect(s(balance: 30.25, gift: 0, sendable: 29.95).refusal(50), 'رصيدك ناقص، اشحن الأول.');
      expect(s().refusal(100), 'فلوس الهدايا والعروض ما تتحولش. تقدر تحوّل 99.50 د.ل.');
      expect(s().refusal(99.5), isNull);
      expect(s().refusal(0.25), isNull);
    });

    test('the first broken rule wins', () {
      // too small AND no transfers left: the minimum is said first
      expect(s(countLeft: 0).refusal(0.1), 'أقل تحويل 0.25 د.ل.');
      // no transfers left AND over the day: the count is said first
      expect(s(countLeft: 0, dailyLeft: 0).refusal(5), 'وصلت 10 تحويلات اليوم. تقدر تحوّل من بكرة.');
      // over the day AND short of money: the day is said first
      expect(s(dailyLeft: 20, balance: 10, gift: 0).refusal(50), 'وصلت حد اليوم: تقدر تحوّل 20 د.ل بس لين بكرة.');
      // short of money AND gift money: the balance is said first
      expect(s(balance: 40, gift: 20).refusal(45), 'رصيدك ناقص، اشحن الأول.');
    });
  });

  group('reading the server', () {
    test('numbers may come as strings; a missing car is no car', () {
      final s = TransferState.fromJson({
        ...fakeState(),
        'offered': '1',
        'fee_percent': '1',
        'balance': '120.50',
        'sendable': '99.50',
        'count_left': '7',
        'lines': [
          {'id': '12', 'receipt': 'TR-000012', 'direction': 'in', 'name': 'سالم', 'amount': '50', 'fee': '0.50', 'total': '50.50', 'at': '2026-12-17 14:05', 'reversed': 0},
        ],
      });
      expect(s.offered, isTrue);
      expect(s.balance, 120.5);
      expect(s.sendable, 99.5);
      expect(s.countLeft, 7);
      expect(s.lines.single.outgoing, isFalse);
      expect(s.lines.single.total, 50.5);

      final noCar = TransferAccount.fromJson({...fakeCaptain, 'car': null});
      expect(noCar.car, isNull);
      expect(TransferAccount.fromJson({...fakeCaptain}..remove('car')).car, isNull);
      final partial = TransferAccount.fromJson({...fakeCaptain, 'car': {'make': 'Hyundai', 'model': '', 'color': null, 'plate': '5-123456'}});
      expect(partial.car!.line, 'السيارة: Hyundai · لوحة 5-123456');
      expect(TransferAccount.fromJson(fakeCaptain).firstName, 'سالم');

      final r = TransferReceipt.fromJson({...fakeReceipt(), 'amount': '50', 'balance': '70.00', 'first_name': null});
      expect(r.amount, 50);
      expect(r.balance, 70);
      expect(r.firstName, 'سالم');
    });

    test('a 5xx or an answer without JSON is «صار خلل»; a refusal is the server\'s sentence', () async {
      TransferApi.client = MockClient((_) async => http.Response('<html>502</html>', 502));
      expect((await TransferApi.state()).error, 'صار خلل. جرّب مرة ثانية.');
      TransferApi.client = MockClient((_) async => jsonResponse(401, {'message': 'Unauthenticated.'}));
      expect((await TransferApi.state()).error, 'صار خلل. جرّب مرة ثانية.');
      TransferApi.client = MockClient((_) async => refused(429, 'استنّى شوية وجرّب.'));
      expect((await TransferApi.lookup('0912345678')).error, 'استنّى شوية وجرّب.');
      TransferApi.client = MockClient((_) async => throw http.ClientException('no route'));
      expect((await TransferApi.state()).error, 'ما فيش اتصال. جرّب مرة ثانية.');
    });

    test('client keys look like rid-<ms>-<10 base36>', () {
      final key = TransferApi.newClientKey();
      expect(RegExp(r'^rid-\d{13}-[0-9a-z]{10}$').hasMatch(key), isTrue, reason: key);
      expect(TransferApi.newClientKey(), isNot(key));
    });
  });

  group('the number and the book', () {
    test('a Libyan mobile: complete at 10 digits, Arabic digits and +218 fine, what is left while typing', () {
      expect(TransferPhone.complete('٠٩١٢٣٤٥٦٧٨'), '0912345678');
      expect(TransferPhone.complete('091 234 5678'), '0912345678');
      expect(TransferPhone.complete('+218912345678'), '0912345678');
      expect(TransferPhone.complete('00218912345678'), '0912345678');
      expect(TransferPhone.complete('091234567'), isNull);
      expect(TransferPhone.complete('0812345678'), isNull);
      expect(TransferPhone.left('0912345'), 3);
      expect(TransferPhone.left('٠٩'), 8);
      expect(TransferPhone.left('0912345678'), isNull);
      expect(TransferPhone.left('01012345678'), isNull, reason: 'not a Libyan mobile: the «كمّل» button');
      expect(TransferPhone.leftText(3), 'باقي 3 أرقام');
      expect(TransferPhone.leftText(2), 'باقي رقمين');
      expect(TransferPhone.leftText(1), 'باقي رقم واحد');
    });

    test('favourites: up to 8, kept per account on this phone; recents from here and the server\'s lines with a number', () async {
      SharedPreferences.setMockInitialValues({});
      final b = await TransferBook.load('7');
      TransferContact c(int i) => TransferContact(phone: '09100000$i$i', name: 'كابتن $i');
      for (var i = 0; i < 8; i++) {
        expect(await b.toggle(c(i)), isNull);
      }
      expect(await b.toggle(c(9)), 'المفضلين كملوا (8). شيل واحد الأول.', reason: 'full at 8');
      expect(await b.toggle(c(0)), isNull, reason: 'the star again takes it off');
      expect(b.favourites.length, 7);
      await b.remember(const TransferContact(phone: '0912345678', name: 'سالم علي', amount: 50, at: 2000));
      expect((await TransferBook.load('7')).favourites.length, 7);
      expect((await TransferBook.load('7')).recent.single.amount, 50);
      expect((await TransferBook.load('8')).favourites, isEmpty, reason: 'another account on the same phone sees nothing');

      final lines = [
        TransferLine.fromJson({'id': 1, 'direction': 'out', 'name': 'علي', 'amount': 20, 'at': '2026-12-12 10:00', 'phone': '0923456789'}),
        TransferLine.fromJson({'id': 2, 'direction': 'out', 'name': 'بلا رقم', 'amount': 5, 'at': '2026-12-13 10:00'}),
        TransferLine.fromJson({'id': 3, 'direction': 'in', 'name': 'جاني', 'amount': 5, 'at': '2026-12-14 10:00', 'phone': '0931111111'}),
        TransferLine.fromJson({'id': 4, 'direction': 'out', 'name': 'سالم', 'amount': 30, 'at': '2026-12-15 10:00', 'phone': '0912345678'}),
      ];
      final recents = b.recents(lines);
      expect([for (final r in recents) r.phone], ['0923456789', '0912345678'], reason: 'newest first, one per person, only what has a number');
      expect([for (final m in b.matching('09123', recents)) m.name], ['سالم علي']);
      expect(b.matching('09', recents), isEmpty, reason: 'three digits before guessing');
    });
  });

  group('the page', () {
    late List<http.Request> calls;

    List<Map<String, dynamic>> bodies(String tail) =>
        [for (final c in calls) if (c.method == 'POST' && c.url.path.endsWith(tail)) Map<String, dynamic>.from(jsonDecode(c.body) as Map)];

    void server({
      Map<String, dynamic>? state,
      http.Response Function(Map body)? lookup,
      List<http.Response Function()> sends = const [],
      List<Map<String, dynamic>>? accountFavourites,
    }) {
      calls = [];
      var sent = 0;
      TransferApi.client = MockClient((request) async {
        calls.add(request);
        final path = request.url.path;
        expect(request.headers['Accept'], 'application/json');
        if (request.method == 'GET' && path.endsWith('/api/v1/user/transfers')) return okData(state ?? fakeState());
        // a server with favourites on the account (null: an older one, 404)
        final favs = accountFavourites;
        if (favs != null && path.contains('/api/v1/user/transfers/favourites')) {
          if (request.method == 'POST') {
            final phone = (jsonDecode(request.body) as Map)['phone'];
            favs.removeWhere((f) => f['phone'] == phone);
            if (!path.endsWith('/remove')) favs.add({'phone': phone, 'role': 'driver', 'first_name': 'سالم', 'found': true});
          }
          return okData({'favourites': favs, 'max': 12});
        }
        if (path.endsWith('/api/v1/user/transfers/lookup')) return (lookup ?? (_) => okData({'accounts': [fakeCaptain]}))(jsonDecode(request.body) as Map);
        if (path.endsWith('/api/v1/user/transfers/send')) return sends[sent++]();
        return http.Response('not found', 404);
      });
    }

    bool? popped;

    Future<void> open(WidgetTester t, {Size size = const Size(390, 844), double textScale = 1}) async {
      popped = null;
      t.view.physicalSize = size * 3;
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        builder: (context, child) =>
            MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)), child: child!),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async =>
                    popped = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const TransferPage())),
                child: const Text('افتح'),
              ),
            ),
          ),
        ),
      ));
      await t.tap(find.text('افتح'));
      await t.pumpAndSettle();
    }

    /// the number, then the wait after the last digit
    Future<void> phone(WidgetTester t, String phone) async {
      await t.enterText(find.byKey(const ValueKey('transfer-phone')), phone);
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
    }

    Future<void> amount(WidgetTester t, String amount) async {
      await t.enterText(find.byKey(const ValueKey('transfer-amount')), amount);
      await t.pump();
    }

    Future<void> tap(WidgetTester t, Finder f) async {
      await t.ensureVisible(f);
      await t.pump();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    setUp(() => SharedPreferences.setMockInitialValues({}));

    testWidgets('the name shows by itself once the number is complete; a retried send keeps its key and fee; the receipt', (t) async {
      server(sends: [
        () => http.Response('<html>Bad gateway</html>', 502),
        () => okData(fakeReceipt()),
      ]);
      await open(t);
      expect(find.text('تحويل لكابتن'), findsOneWidget);
      expect(find.text('رقم الكابتن'), findsOneWidget);
      expect(find.text('تقدر تحوّل لين 99.50 د.ل اليوم · باقي 10 تحويلات'), findsOneWidget);
      expect(find.text('فلوس الهدايا والعروض (20 د.ل) ما تتحولش'), findsOneWidget);
      expect(find.text('آخر من حوّلتلهم'), findsNothing);

      await t.enterText(find.byKey(const ValueKey('transfer-phone')), '٠٩١٢٣٤٥');
      await t.pump(const Duration(milliseconds: 600));
      expect(find.text('باقي 3 أرقام'), findsOneWidget);
      expect(bodies('/lookup'), isEmpty, reason: 'nothing is asked before the number is complete');

      await phone(t, '٠٩١٢٣٤٥٦٧٨');
      expect(bodies('/lookup').single, {'phone': '0912345678', 'auto': true});
      expect(find.text('سالم علي الفيتوري'), findsOneWidget);
      expect(find.text('كابتن'), findsOneWidget);
      expect(find.text('0912345678'), findsOneWidget);
      expect(find.text(TransferAccount.fromJson(fakeCaptain).car!.display!), findsOneWidget);
      expect(withoutMarks(TransferAccount.fromJson(fakeCaptain).car!.display!), 'السيارة: Hyundai Elantra · أبيض · لوحة 5-123456');
      expect(find.text('حطه في المفضلين بالنجمة'), findsOneWidget);
      expect(find.text('حوّل لسالم'), findsOneWidget, reason: 'the amount is still missing');

      await amount(t, '٥٠');
      expect(find.text('رسوم التحويل ${ltr('1%')}'), findsOneWidget);
      expect(find.text('0.50 د.ل'), findsOneWidget);
      expect(find.text('50.50 د.ل'), findsOneWidget);
      expect(bodies('/send'), isEmpty, reason: 'no money moves before the tap');

      await tap(t, find.text('حوّل 50 د.ل لسالم'));
      expect(find.text('صار خلل. جرّب مرة ثانية.'), findsOneWidget);
      await tap(t, find.text('حوّل 50 د.ل لسالم'));
      final sends = bodies('/send');
      expect(sends.length, 2);
      expect(sends[0]['client_key'], isNotEmpty);
      expect(sends[1]['client_key'], sends[0]['client_key'], reason: 'a retry is the same transfer');
      for (final b in sends) {
        expect(b['phone'], '0912345678');
        expect(b['role'], 'driver');
        expect(b['amount'], 50);
        expect(b['fee'], 0.5, reason: 'the fee he was shown');
      }

      expect(find.text('وصلت 50 د.ل لـسالم'), findsOneWidget);
      expect(find.text('رقم العملية TR-000012'), findsOneWidget);
      expect(find.text('70 د.ل'), findsOneWidget);
      await tap(t, find.text('تمام'));
      expect(popped, isTrue);

      // «آخر من حوّلتلهم» next time: «حوّل تاني» fills the number and the amount
      await t.pumpWidget(const SizedBox());
      await open(t);
      expect(find.text('آخر من حوّلتلهم'), findsOneWidget);
      await tap(t, find.byKey(const ValueKey('transfer-again-0912345678')));
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      expect(find.text('حوّل 50 د.ل لسالم'), findsOneWidget);
    });

    testWidgets('typing on cancels the wait: only the last complete number is asked', (t) async {
      server();
      await open(t);
      await t.enterText(find.byKey(const ValueKey('transfer-phone')), '0912345679');
      await t.pump(const Duration(milliseconds: 200));
      await phone(t, '0912345678');
      expect(bodies('/lookup'), [{'phone': '0912345678', 'auto': true}]);
    });

    testWidgets('the day\'s 20 numbers: the server\'s words, then «كمّل» as before', (t) async {
      server(lookup: (b) => b['auto'] == true
          ? jsonResponse(429, {'success': false, 'message': 'شفت 20 رقم اليوم. كمّل بالزر: اكتب الرقم واضغط «كمّل».', 'data': {'code': 'lookup_limit', 'per_day': 20}})
          : okData({'accounts': [fakeCaptain]}));
      await open(t);
      await phone(t, '0912345678');
      expect(find.byKey(const ValueKey('transfer-limit')), findsOneWidget);
      expect(find.textContaining('شفت 20 رقم اليوم'), findsOneWidget);
      expect(find.byKey(const ValueKey('transfer-error')), findsNothing, reason: 'a note, not an error');
      await tap(t, find.text('كمّل'));
      expect(bodies('/lookup').last, {'phone': '0912345678'});
      expect(find.text('سالم علي الفيتوري'), findsOneWidget);
    });

    testWidgets('a number with two accounts: he picks one', (t) async {
      server(
        state: fakeState(toRoles: ['driver', 'rider']),
        lookup: (_) => okData({'accounts': [fakeCaptain, fakeRiderAccount]}),
        sends: [() => okData(fakeReceipt(role: 'rider'))],
      );
      await open(t);
      expect(find.text('رقم الكابتن أو الزبون'), findsOneWidget);
      await phone(t, '0912345678');
      await amount(t, '50');
      expect(find.text('الرقم هذا عليه حسابين. اختار منو تبي تحوّله:'), findsOneWidget);
      expect(find.text('حساب الكابتن'), findsOneWidget);
      await tap(t, find.text('حساب الزبون'));
      expect(find.text('زبون'), findsOneWidget);
      expect(find.textContaining('السيارة'), findsNothing);
      await tap(t, find.text('حوّل 50 د.ل لسالم'));
      expect(bodies('/send').single['role'], 'rider');
      expect(find.text('رقم العملية TR-000012'), findsOneWidget);
    });

    testWidgets('not a captain: the server\'s sentence', (t) async {
      server(lookup: (_) => refused(404, 'الرقم هذا مش رقم كابتن في تاكسيستا.'));
      await open(t);
      await phone(t, '0921111111');
      expect(find.text('الرقم هذا مش رقم كابتن في تاكسيستا.'), findsOneWidget);
      expect(find.text('حوّل'), findsOneWidget);
    });

    testWidgets('a local refusal shows as he types and nothing is sent', (t) async {
      server(state: fakeState(dailyLeft: 30));
      await open(t);
      await phone(t, '0912345678');
      await amount(t, '50');
      expect(find.text('وصلت حد اليوم: تقدر تحوّل 30 د.ل بس لين بكرة.'), findsOneWidget);
      await t.tap(find.text('حوّل لسالم'));
      await t.pumpAndSettle();
      expect(bodies('/send'), isEmpty);
    });

    testWidgets('the quick amounts, the star, and the favourite on top next time', (t) async {
      server();
      await open(t);
      await phone(t, '0912345678');
      await tap(t, find.byKey(const ValueKey('transfer-quick-20')));
      expect(find.text('حوّل 20 د.ل لسالم'), findsOneWidget);
      await tap(t, find.byKey(const ValueKey('transfer-star')));
      expect(find.text('سالم في المفضلين · يبان فوق في المرة الجاية'), findsOneWidget);

      await t.pumpWidget(const SizedBox());
      await open(t);
      expect(find.text('المفضلين'), findsOneWidget);
      await tap(t, find.byKey(const ValueKey('transfer-fav-0912345678')));
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      expect(find.text('سالم علي الفيتوري'), findsOneWidget);

      // typing a known number's start shows it
      await t.enterText(find.byKey(const ValueKey('transfer-phone')), '09123');
      await t.pump();
      expect(find.text('يطابق اللي حوّلتلهم'), findsOneWidget);
      await tap(t, find.byKey(const ValueKey('transfer-pick-0912345678')));
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('transfer-receiver')), findsOneWidget);
    });

    testWidgets('favourites on the account: the star goes to the server, and a new phone shows them on top', (t) async {
      final account = <Map<String, dynamic>>[];
      server(accountFavourites: account);
      await open(t);
      expect(find.text('المفضلين'), findsNothing);
      await phone(t, '0912345678');
      await tap(t, find.byKey(const ValueKey('transfer-star')));
      expect(find.text('سالم في المفضلين · يبان فوق في المرة الجاية'), findsOneWidget);
      expect(bodies('/transfers/favourites').single, {'phone': '0912345678', 'role': 'driver'});
      expect(account.single['phone'], '0912345678');

      // another phone: nothing kept here, the account brings them
      SharedPreferences.setMockInitialValues({});
      await t.pumpWidget(const SizedBox());
      await open(t);
      expect(find.text('المفضلين'), findsOneWidget);
      expect(find.byKey(const ValueKey('transfer-fav-0912345678')), findsOneWidget);
      await tap(t, find.byKey(const ValueKey('transfer-fav-0912345678')));
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      expect(find.text('سالم علي الفيتوري'), findsOneWidget);
      await tap(t, find.byKey(const ValueKey('transfer-star')));
      expect(find.text('شلنا سالم من المفضلين'), findsOneWidget);
      expect(account, isEmpty);
      expect(bodies('/transfers/favourites/remove').single, {'phone': '0912345678'});
    });

    testWidgets('changing the amount makes a new key; the gate can stop the send', (t) async {
      server(sends: [() => http.Response('', 500), () => http.Response('', 500)]);
      await open(t);
      await phone(t, '0912345678');
      await amount(t, '50');
      await tap(t, find.text('حوّل 50 د.ل لسالم'));
      await amount(t, '40');
      await tap(t, find.text('حوّل 40 د.ل لسالم'));
      final sends = bodies('/send');
      expect(sends.length, 2);
      expect(sends[1]['client_key'], isNot(sends[0]['client_key']));
      expect(sends[1]['fee'], 0.4);

      TransferConfirmGate.instance = _NoGate();
      await tap(t, find.text('حوّل 40 د.ل لسالم'));
      expect(bodies('/send').length, 2);
    });

    testWidgets('360 px wide, text ×1.3, a long name: nothing overflows', (t) async {
      server(
          lookup: (_) => okData({
                'accounts': [
                  {...fakeCaptain, 'name': 'عبد الرحمن محمد سالم علي الفيتوري المصراتي الطرابلسي'}
                ]
              }),
          sends: [
            () => okData({...fakeReceipt(amount: 99.5, fee: 1, balance: 20), 'first_name': 'عبدالرحمنالمصراتيالطرابلسي'})
          ]);
      await open(t, size: const Size(360, 740), textScale: 1.3);
      await phone(t, '0912345678');
      await amount(t, '99.5');
      expect(t.takeException(), isNull);
      expect(find.byKey(const ValueKey('transfer-receiver-name')), findsOneWidget);
      await tap(t, find.text('حوّل 99.50 د.ل لعبد'));
      expect(find.text('رقم العملية TR-000012'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });

  group('the wallet', () {
    Future<List<String>> pumpCard(WidgetTester t, TransferState? state) async {
      final taps = <String>[];
      await t.pumpWidget(MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: WalletBalanceCard(
              balance: '120.5',
              symbol: 'د.ل',
              transfers: state,
              onAddMoney: () => taps.add('add'),
              onTransfer: () => taps.add('transfer'),
              onRewards: () => taps.add('rewards'),
            ),
          ),
        ),
      ));
      return taps;
    }

    testWidgets('«تحويل» says «قريبًا» and why when the server does not offer it', (t) async {
      final taps = await pumpCard(t, TransferState.fromJson(fakeState(offered: false, whyNot: 'التحويل يفتح قريب في مدينتك.')));
      expect(find.text('قريبًا'), findsOneWidget);
      await t.tap(find.text('تحويل'));
      await t.pump();
      expect(find.text('التحويل يفتح قريب في مدينتك.'), findsOneWidget);
      expect(taps, isEmpty);
    });

    testWidgets('before the server answers it stays «قريبًا»', (t) async {
      await pumpCard(t, null);
      expect(find.text('قريبًا'), findsOneWidget);
      await t.tap(find.text('تحويل'));
      await t.pump();
      expect(find.text('تحويل الفلوس بين الحسابات قريبًا.'), findsOneWidget);
    });

    testWidgets('offered: the action is live and opens the transfer', (t) async {
      final taps = await pumpCard(t, TransferState.fromJson(fakeState()));
      expect(find.text('قريبًا'), findsNothing);
      await t.tap(find.text('تحويل'));
      await t.pump();
      expect(taps, ['transfer']);
    });
  });
}

class _NoGate extends TransferConfirmGate {
  @override
  Future<bool> confirm(BuildContext context, {required double amount, required double total, required String receiverName}) async =>
      false;
}
