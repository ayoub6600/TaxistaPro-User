import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taxista/jibli/jibli_again.dart';
import 'package:taxista/jibli/jibli_cancel.dart';
import 'package:taxista/jibli/jibli_models.dart';
import 'package:taxista/jibli/jibli_order_page.dart';
import 'package:taxista/jibli/jibli_track.dart';
import 'package:taxista/pages/onTripPage/widgets/cancellation_sheet.dart';
import 'package:taxista/widgets/cancel_sheet.dart';

import 'jibli_fakes.dart';

Finder _key(String k) => find.byKey(ValueKey(k));

void _phone(WidgetTester t) {
  t.view.physicalSize = const Size(1170, 2532);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
}

Future<void> _settle(WidgetTester t, [int frames = 4]) async {
  for (var i = 0; i < frames; i++) {
    await t.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pump();
  await t.tap(f);
  await _settle(t);
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('cancel reasons', () {
    test('the server\'s label: the reason and its price apart (smart fees, the old guard, free)', () {
      expect(CancelReason.split('غيرت رأيي · 1 د.ل للكابتن'), ('غيرت رأيي', '1 د.ل للكابتن', ''));
      expect(CancelReason.split('أجرب التطبيق (ينخصم 2.5 دينار)'), ('أجرب التطبيق', 'ينخصم 2.5 دينار', ''));
      expect(CancelReason.split('أجرب التطبيق (مجاني مرة في الشهر)'), ('أجرب التطبيق', '', 'مجاني مرة في الشهر'));
      expect(CancelReason.split('الكابتن طلب مني ألغي'), ('الكابتن طلب مني ألغي', '', ''));
      expect(CancelReason.split('سبب (بين قوسين عادي)'), ('سبب (بين قوسين عادي)', '', ''));

      final r = CancelReason.fromServer({'id': 4, 'reason': 'غيرت رأيي · 1 د.ل للكابتن', 'treats_as_no_driver_found': true});
      expect(r.id, '4');
      expect(r.paid, isTrue);
      expect(r.feeShort, '1 د.ل');
      expect(r.recoverable, isTrue);
      expect(CancelReason.fromServer({'id': 5, 'reason': 'x (ينخصم 2.5 دينار)'}).feeShort, '2.5 دينار');
    });

    test('what goes to the server: the reason\'s words, what he typed under «سبب آخر», or nothing', () {
      const list = [CancelReason(id: '1', text: 'طوّل البحث')];
      expect(CancelReason.said(selected: '1', typed: '', reasons: list), 'طوّل البحث');
      expect(CancelReason.said(selected: 'others', typed: '  نسيت حاجة ', reasons: list), 'نسيت حاجة');
      expect(CancelReason.said(selected: '', typed: 'x', reasons: list), '');
      expect(JibliCancel.reasonFor(const CancelChoice(reasonId: '', text: '')), 'الزبون لغى قبل ما يقبل كابتن');
      expect(JibliCancel.reasonFor(const CancelChoice(reasonId: 'mind', text: 'غيّرت رأيي')), 'غيّرت رأيي');
      expect(JibliCancel.supportText(const CancelChoice(reasonId: 'late', text: 'الكابتن طوّل'), typed: 'من نص ساعة'), 'الكابتن طوّل · من نص ساعة');
      expect(JibliCancel.supportText(const CancelChoice(reasonId: 'others', text: 'كلام'), typed: 'كلام'), 'كلام');
      expect(JibliCancel.reasons(canAdd: false).any((r) => r.id == JibliCancel.addKey), isFalse);
      expect(JibliCancel.reasons(canAdd: true).any((r) => r.id == JibliCancel.addKey), isTrue);
    });
  });

  group('the ride\'s cancel sheet', () {
    Widget sheet({bool free = false, String selected = '', List<String>? log}) => MaterialApp(
          home: Scaffold(
            body: Stack(children: [
              CancellationSheet(
                reasons: const [
                  {'id': 1, 'reason': 'غيرت رأيي · 1 د.ل للكابتن'},
                  {'id': 2, 'reason': 'الكابتن طلب مني ألغي'},
                ],
                selectedReasonId: selected,
                otherValue: 'others',
                copy: const {'text_cancel_other_reason': 'سبب آخر'},
                errorText: '',
                free: free,
                captainLine: 'الكابتن خالد جاي ليك',
                onReasonSelected: (id) => log?.add('pick $id'),
                onCustomReasonChanged: (v) => log?.add('typed $v'),
                onKeepRide: () => log?.add('keep'),
                onConfirmCancellation: () async => log?.add('cancel'),
              ),
            ]),
          ),
        );

    testWidgets('before a captain: «الإلغاء مجاني»; after: the paid reason shows its price on the chip, the note and the button', (t) async {
      _phone(t);
      await t.pumpWidget(sheet(free: true));
      expect(_key('cancel-free'), findsOneWidget);
      expect(find.text('الإلغاء مجاني'), findsOneWidget);

      final log = <String>[];
      await t.pumpWidget(sheet(selected: '1', log: log));
      expect(_key('cancel-free'), findsNothing);
      expect(find.text('الكابتن خالد جاي ليك'), findsOneWidget);
      expect(find.text('فيه أسباب عليها رسوم صغيرة للكابتن'), findsOneWidget);
      expect(find.text('1 د.ل'), findsOneWidget, reason: 'the price on its own tag');
      expect(_key('cancel-fee-note'), findsOneWidget);
      expect(find.text('ألغي · 1 د.ل'), findsOneWidget);
      await t.tap(_key('ride-cancel-confirm'));
      await t.pump();
      expect(log, ['cancel']);

      await t.tap(_key('cancel-reason-2'));
      await t.pump();
      expect(log.last, 'pick 2');
      await t.tap(_key('cancel-reason-others'));
      await t.pump();
      expect(log.last, 'pick others', reason: 'the page keeps its own «other» value');
    });

    testWidgets('«سبب آخر» opens a box to write in; «خلّي المشوار» keeps the ride', (t) async {
      _phone(t);
      final log = <String>[];
      await t.pumpWidget(sheet(selected: 'others', log: log));
      expect(_key('cancel-other'), findsOneWidget);
      await t.enterText(_key('cancel-other'), 'نسيت حاجة');
      expect(log.last, 'typed نسيت حاجة');
      await t.tap(_key('ride-cancel-keep'));
      await t.pump();
      expect(log.last, 'keep');
    });
  });

  group('«جيب لي» tracking', () {
    late JibliRig rig;
    setUp(() => rig = JibliRig());
    tearDown(() => rig.dispose());

    test('the phase, «عند الباب» under 80 m, the search ring, the minutes, the captain\'s node', () {
      final o = JibliOrder.of(orderJson(status: 'to_rider'));
      expect(o.from, const JbPoint(32.37, 15.09));
      expect(o.drop, const JbPoint(32.35, 15.1));
      expect(JibliTrack.phase(o), JibliPhase.toRider);
      expect(JibliTrack.phase(o, car: const JbPoint(32.3504, 15.1003)), JibliPhase.atDoor);
      expect(JibliTrack.phase(o, car: const JbPoint(32.36, 15.1)), JibliPhase.toRider);
      expect(JibliTrack.phase(JibliOrder.of(orderJson(status: 'to_store')), car: const JbPoint(32.35, 15.1)), JibliPhase.toStore, reason: 'the door only counts on the way to him');

      final s = JibliOrder.of(orderJson());
      final at = s.createdAt!;
      expect(JibliTrack.ring(s, at.add(const Duration(seconds: 20))), 0);
      expect(JibliTrack.ring(s, at.add(const Duration(seconds: 70))), 1);
      expect(JibliTrack.ring(s, at.add(const Duration(minutes: 4))), 2);
      expect(JibliTrack.ring(JibliOrder.of({...orderJson(), 'search': {'seconds_left': 100, 'rings': [2, 4], 'ring': 1}}), at), 1);
      expect(JibliTrack.rings(JibliOrder.of({...orderJson(), 'search': {'rings': [2, 4]}})), [2, 4]);

      expect(JibliTrack.minutes(car: const JbPoint(32.37, 15.09), to: const JbPoint(32.35, 15.1)), inInclusiveRange(4, 8));
      final now = DateTime(2026, 12, 19, 10);
      expect(JibliTrack.minutes(car: const JbPoint(0.1, 0.1), to: const JbPoint(32.35, 15.1), driverNode: {'nav_eta_s': 180, 'nav_eta_at': now.millisecondsSinceEpoch, 'nav_ride': 'req-56'}, rideId: 'req-56', now: now), 3,
          reason: 'his own navigation wins');
      expect(JibliTrack.carOf({'l': [32.1, 15.2], 'bearing': 90}), const JbPoint(32.1, 15.2));
      expect(JibliTrack.carOf({'l': [0, 0]}), isNull);
      expect(JibliTrack.bearingOf({'bearing': 90}), 90);
      expect(JibliTrack.passedIndex(const [JbPoint(0, 0), JbPoint(0, 1), JbPoint(0, 2)], const JbPoint(0, 1.1)), 1);
    });

    testWidgets('searching: the rings 3 / 4 / 5 كم and the countdown; a reason picked goes with the free cancel', (t) async {
      _phone(t);
      rig.api.showA = ok(orderJson());
      await t.pumpWidget(const MaterialApp(home: JibliOrderPage(orderId: 56)));
      await _settle(t);
      expect(find.text('map searching'), findsOneWidget);
      expect(_key('jb-ring-0'), findsOneWidget);
      expect(find.text('5 كم'), findsOneWidget);
      expect(_key('jb-countdown'), findsOneWidget);

      await _tap(t, _key('jb-cancel'));
      expect(_key('jb-cancel-sheet'), findsOneWidget);
      expect(find.text('الإلغاء مجاني'), findsOneWidget);
      expect(_key('cancel-reason-add'), findsNothing, reason: '«نبي نزيد حاجات» only where the order can take more');
      await _tap(t, _key('cancel-reason-mind'));
      await _tap(t, _key('jb-cancel-yes'));
      expect(rig.api.lastCancelReason, 'غيّرت رأيي');
      expect(_key('jb-cancel-sheet'), findsNothing);
      expect(find.text('map ended'), findsOneWidget);
    });

    testWidgets('the captain\'s car on the map, his minutes, then «الكابتن عند الباب» close to the door', (t) async {
      _phone(t);
      rig.api.showA = ok(orderJson(status: 'to_store', version: 2));
      await t.pumpWidget(const MaterialApp(home: JibliOrderPage(orderId: 56)));
      await _settle(t);
      expect(find.text('map toStore'), findsOneWidget);
      rig.car.add({'l': [32.36, 15.08], 'bearing': 40});
      await _settle(t);
      expect(find.text('map toStore car'), findsOneWidget);
      expect(_key('jb-eta'), findsOneWidget);
      expect(find.textContaining('يوصلها في'), findsOneWidget);

      rig.api.showA = ok(orderJson(status: 'to_rider', version: 6, code: '4821'));
      rig.live.add({'v': 6});
      await _settle(t);
      expect(find.textContaining('جاي لعندك بأغراضك'), findsOneWidget);
      rig.car.add({'l': [32.3503, 15.1002]});
      await _settle(t);
      expect(find.text('الكابتن عند الباب'), findsOneWidget);
      expect(find.text('عطيه الكود'), findsOneWidget);
    });

    testWidgets('delivered: «اطلبه مرة ثانية» rebuilds the basket at today\'s prices and goes to «أكّد طلبك»', (t) async {
      _phone(t);
      rig.api.showA = ok(orderJson(status: 'delivered', version: 9, fin: {'goods': 85.5, 'fare': 9, 'paid': 94.5, 'returned': 1.5}));
      await t.pumpWidget(const MaterialApp(home: JibliOrderPage(orderId: 56)));
      await _settle(t);
      await _tap(t, _key('jb-again'));
      expect(rig.api.log, containsAll(['home', 'store 3']));
      expect(_key('jb-again-title'), findsOneWidget);
      await _tap(t, _key('jb-again-go'));
      expect(rig.opened.last, 'checkout أرز 5 كيلو×1, زيت ذرة 1.8 لتر×1, حليب 1 لتر×2, حفاضات مقاس 4×1');
    });
  });

  group('«اطلبه مرة ثانية» lines', () {
    test('today\'s price, a price that changed, an item gone from the list, his own lines', () {
      final o = JibliOrder.of(orderJson(items: [
        {'id': 1, 'item_id': 11, 'name': 'أرز 5 كيلو', 'qty': 2, 'unit_estimate': 25, 'estimate': 50},
        {'id': 2, 'item_id': 13, 'name': 'حليب 1 لتر', 'qty': 1, 'unit_estimate': 3.5, 'estimate': 3.5},
        {'id': 3, 'item_id': 99, 'name': 'جبنة', 'qty': 1, 'unit_estimate': 9, 'estimate': 9},
        {'id': 4, 'name': 'خبز تنور', 'qty': 3, 'unit_estimate': 1, 'estimate': 3},
        {'id': 5, 'name': 'تونة', 'qty': 1, 'unit_estimate': 5, 'estimate': 5, 'approval': 'declined'},
        {'id': 6, 'name': 'بيض طبق 30', 'qty': 1, 'unit_estimate': 18, 'estimate': 18, 'state': 'replaced'},
      ]));
      final lines = JibliAgain.lines(o, JibliCatalog.of(catalogJson()));
      expect(lines.map((l) => l.name), ['أرز 5 كيلو', 'حليب 1 لتر', 'جبنة', 'خبز تنور']);
      expect(lines[0].product?.id, 11);
      expect(lines[0].changed, isFalse);
      expect(lines[1].was, 3.5, reason: 'today it is 4');
      expect(lines[2].dropped, isTrue);
      expect(lines[3].product, isNull);
      expect(lines[3].estimate, 1);
    });
  });
}
