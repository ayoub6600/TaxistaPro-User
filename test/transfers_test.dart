import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:taxista/functions/functions.dart';
import 'package:taxista/pages/NavigatorPages/walletpage.dart';
import 'package:taxista/transfers/transfer_api.dart';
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

  group('the page', () {
    late List<http.Request> calls;

    List<Map<String, dynamic>> bodies(String tail) =>
        [for (final c in calls) if (c.url.path.endsWith(tail)) Map<String, dynamic>.from(jsonDecode(c.body) as Map)];

    void server({
      Map<String, dynamic>? state,
      http.Response Function()? lookup,
      List<http.Response Function()> sends = const [],
    }) {
      calls = [];
      var sent = 0;
      TransferApi.client = MockClient((request) async {
        calls.add(request);
        final path = request.url.path;
        expect(request.headers['Accept'], 'application/json');
        if (request.method == 'GET' && path.endsWith('/api/v1/user/transfers')) return okData(state ?? fakeState());
        if (path.endsWith('/api/v1/user/transfers/lookup')) return (lookup ?? () => okData({'accounts': [fakeCaptain]}))();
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

    Future<void> fill(WidgetTester t, String phone, String amount) async {
      await t.enterText(find.byKey(const ValueKey('transfer-phone')), phone);
      await t.enterText(find.byKey(const ValueKey('transfer-amount')), amount);
      await t.pump();
    }

    testWidgets('phone + amount → captain to check → a retried send keeps its key and fee → receipt', (t) async {
      server(sends: [
        () => http.Response('<html>Bad gateway</html>', 502),
        () => okData(fakeReceipt()),
      ]);
      await open(t);
      expect(find.text('تحويل لكابتن'), findsOneWidget);
      expect(find.text('رقم الكابتن'), findsOneWidget);
      expect(find.text('تقدر تحوّل لين 99.50 د.ل اليوم · باقي 10 تحويلات'), findsOneWidget);
      expect(find.text('فلوس الهدايا والعروض (20 د.ل) ما تتحولش'), findsOneWidget);

      await fill(t, '٠٩١٢٣٤٥٦٧٨', '٥٠');
      expect(find.text('50 د.ل'), findsOneWidget);
      expect(find.text('رسوم التحويل ${ltr('1%')}'), findsOneWidget);
      expect(find.text('0.50 د.ل'), findsOneWidget);
      expect(find.text('50.50 د.ل'), findsOneWidget);

      await t.tap(find.text('كمّل'));
      await t.pumpAndSettle();
      expect(bodies('/lookup').single, {'phone': '0912345678'});

      // the confirm card: full name, role, phone, car, and the amount with its fee
      expect(find.text('سالم علي الفيتوري'), findsOneWidget);
      expect(find.text('كابتن'), findsOneWidget);
      expect(find.text('0912345678'), findsOneWidget);
      expect(find.text(TransferAccount.fromJson(fakeCaptain).car!.display!), findsOneWidget);
      expect(withoutMarks(TransferAccount.fromJson(fakeCaptain).car!.display!), 'السيارة: Hyundai Elantra · أبيض · لوحة 5-123456');
      expect(find.text('50.50 د.ل'), findsOneWidget);
      expect(find.text('مش هو؟ رجوع'), findsOneWidget);
      expect(bodies('/send'), isEmpty, reason: 'no money moves before the confirm tap');

      await t.tap(find.text('حوّل 50 د.ل لـسالم'));
      await t.pumpAndSettle();
      expect(find.text('صار خلل. جرّب مرة ثانية.'), findsOneWidget);
      expect(find.text('حوّل 50 د.ل لـسالم'), findsOneWidget, reason: 'he stays on the confirm card to retry');

      await t.tap(find.text('حوّل 50 د.ل لـسالم'));
      await t.pumpAndSettle();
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
      expect(find.text('2026-12-17 14:05'), findsOneWidget);
      await t.tap(find.text('تمام'));
      await t.pumpAndSettle();
      expect(popped, isTrue);
    });

    testWidgets('changing the amount after going back makes a new key', (t) async {
      server(sends: [() => http.Response('', 500), () => http.Response('', 500)]);
      await open(t);
      await fill(t, '0912345678', '50');
      await t.tap(find.text('كمّل'));
      await t.pumpAndSettle();
      await t.tap(find.text('حوّل 50 د.ل لـسالم'));
      await t.pumpAndSettle();
      await t.tap(find.text('مش هو؟ رجوع'));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('transfer-amount')), '40');
      await t.pump();
      await t.tap(find.text('كمّل'));
      await t.pumpAndSettle();
      await t.tap(find.text('حوّل 40 د.ل لـسالم'));
      await t.pumpAndSettle();
      final sends = bodies('/send');
      expect(sends.length, 2);
      expect(sends[1]['client_key'], isNot(sends[0]['client_key']));
      expect(sends[1]['fee'], 0.4);
    });

    testWidgets('the gate can stop the send', (t) async {
      server(sends: [() => okData(fakeReceipt())]);
      TransferConfirmGate.instance = _NoGate();
      await open(t);
      await fill(t, '0912345678', '50');
      await t.tap(find.text('كمّل'));
      await t.pumpAndSettle();
      await t.tap(find.text('حوّل 50 د.ل لـسالم'));
      await t.pumpAndSettle();
      expect(bodies('/send'), isEmpty);
      expect(find.text('حوّل 50 د.ل لـسالم'), findsOneWidget);
    });

    testWidgets('a number with two accounts: he picks one', (t) async {
      server(
        state: fakeState(toRoles: ['driver', 'rider']),
        lookup: () => okData({'accounts': [fakeCaptain, fakeRiderAccount]}),
        sends: [() => okData(fakeReceipt(role: 'rider'))],
      );
      await open(t);
      expect(find.text('رقم الكابتن أو الزبون'), findsOneWidget);
      await fill(t, '0912345678', '50');
      await t.tap(find.text('كمّل'));
      await t.pumpAndSettle();
      expect(find.text('الرقم هذا عليه حسابين. اختار منو تبي تحوّله:'), findsOneWidget);
      expect(find.text('حوّل لحساب الكابتن'), findsOneWidget);
      await t.tap(find.text('حوّل لحساب الزبون'));
      await t.pumpAndSettle();
      expect(find.text('زبون'), findsOneWidget);
      expect(find.textContaining('السيارة'), findsNothing);
      await t.tap(find.text('حوّل 50 د.ل لـسالم'));
      await t.pumpAndSettle();
      expect(bodies('/send').single['role'], 'rider');
      expect(find.text('رقم العملية TR-000012'), findsOneWidget);
    });

    testWidgets('the server\'s refusal is shown as it wrote it', (t) async {
      server(lookup: () => refused(404, 'الرقم هذا مش رقم كابتن في تاكسيستا.'));
      await open(t);
      await fill(t, '0921111111', '50');
      await t.tap(find.text('كمّل'));
      await t.pumpAndSettle();
      expect(find.text('الرقم هذا مش رقم كابتن في تاكسيستا.'), findsOneWidget);
      expect(find.text('كمّل'), findsOneWidget);
    });

    testWidgets('a local refusal is shown without asking the server', (t) async {
      server(state: fakeState(dailyLeft: 30));
      await open(t);
      await fill(t, '0912345678', '50');
      await t.tap(find.text('كمّل'));
      await t.pumpAndSettle();
      expect(find.text('وصلت حد اليوم: تقدر تحوّل 30 د.ل بس لين بكرة.'), findsOneWidget);
      expect(bodies('/lookup'), isEmpty);
    });

    testWidgets('360 px wide, text ×1.3, a long name: nothing overflows', (t) async {
      server(
          lookup: () => okData({
                'accounts': [
                  {...fakeCaptain, 'name': 'عبد الرحمن محمد سالم علي الفيتوري المصراتي الطرابلسي'}
                ]
              }),
          sends: [
            () => okData({...fakeReceipt(amount: 99.5, fee: 1, balance: 20), 'first_name': 'عبدالرحمنالمصراتيالطرابلسي'})
          ]);
      await open(t, size: const Size(360, 740), textScale: 1.3);
      await fill(t, '0912345678', '99.5');
      expect(t.takeException(), isNull);
      await t.tap(find.text('كمّل'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('transfer-receiver-name')), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.tap(find.text('حوّل 99.50 د.ل لـعبد'));
      await t.pumpAndSettle();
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
