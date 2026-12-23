import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:taxista/functions/functions.dart';
import 'package:taxista/history/history_entry.dart';
import 'package:taxista/history/rides_log_page.dart';
import 'package:taxista/pages/NavigatorPages/history_again.dart';

/// a history row as `GET request/history` sends it (the market's clock, Libya)
Map<String, Object?> row(
  int id, {
  String kind = 'ride',
  String day = '19/12/2026',
  String at = '19th Dec 09:10 AM',
  bool done = false,
  bool cancelled = false,
  String method = '1',
  bool accepted = true,
  Map? jibli,
  Map? parcel,
  Map? tow,
  Map? freight,
  bool outStation = false,
}) =>
    {
      'id': 'r$id',
      'service_kind': kind,
      'createded_at_with_date': day,
      'converted_created_at': at,
      'market_utc_offset_seconds': 7200,
      'is_completed': done ? 1 : 0,
      'is_cancelled': cancelled ? 1 : 0,
      'cancel_method': cancelled ? method : null,
      'accepted_at': accepted ? '19th Dec 09:12 AM' : null,
      'payment_opt': '1',
      'requested_currency_code': 'LYD',
      'requestBill': done ? {'data': {'total_amount': 8}} : null,
      'driverDetail': accepted ? {'data': {'name': 'خالد محمد', 'rating': 4.8}} : null,
      'pick_lat': 32.37,
      'pick_lng': 15.09,
      'pick_address': 'ميدان النصر، مصراتة',
      'drop_lat': 32.33,
      'drop_lng': 15.06,
      'drop_address': 'جامعة مصراتة، مصراتة',
      'is_out_station': outStation ? 1 : 0,
      if (jibli != null) 'jibli': jibli,
      if (parcel != null) 'parcel': parcel,
      if (tow != null) 'tow': tow,
      if (freight != null) 'freight': freight,
    };

Map<String, Object?> jibliBlock(int id, String status, {String store = 'صيدلية العاصمة'}) => {
      'order_id': id,
      'status': status,
      'store': {'name': store},
      'items_count': 3,
      'names': ['باراسيتامول', 'فيتامين سي', 'معقّم'],
      'pay': 'cash',
      'to_collect': 39,
    };

final _now = DateTime.utc(2026, 12, 19, 10); // 12:00 in Misrata

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() {
    choosenLanguage = 'ar';
    languageDirection = 'rtl';
    userRequestData = {};
    HistoryAgain.run = null;
    HistoryAgain.busy = () => false;
  });

  group('an entry', () {
    test('a finished ride: «مشوار · A ← B», paid, the captain, the time', () {
      final e = HistoryEntry.of(row(1, done: true));
      expect(e.group, HistoryGroup.ride);
      expect(e.status, HistoryStatus.done);
      expect(e.title, 'مشوار · ميدان النصر ← جامعة مصراتة');
      expect(e.statusLabel, 'تمت');
      expect(e.meta, '9:10 ص · كاش 8 د.ل · الكابتن خالد ★ 4.8');
      expect(e.line, isNull);
      expect(e.againLabel, 'اطلبه مرة ثانية');
      expect(e.dayLabel(_now), 'اليوم');
    });

    test('a «جيب لي» order: its basket in a few words, «وصلت»; nobody took it: «ما لقيناش كابتن», the basket kept, «جرّب تاني»', () {
      final done = HistoryEntry.of(row(2, done: true, at: '19th Dec 02:31 PM', jibli: jibliBlock(40, 'delivered')));
      expect(done.group, HistoryGroup.jibli);
      expect(done.title, 'جيب لي · صيدلية العاصمة');
      expect(done.statusLabel, 'وصلت');
      expect(done.line, 'باراسيتامول + فيتامين سي + معقّم · 3 أصناف');
      expect(done.meta, '2:31 م · كاش 39 د.ل · الكابتن خالد ★ 4.8');
      expect(done.again, HistoryAgainKind.jibli);

      final none = HistoryEntry.of(row(3, cancelled: true, method: '0', accepted: false, day: '18/12/2026', jibli: {...jibliBlock(41, 'expired'), 'names': []}));
      expect(none.status, HistoryStatus.none);
      expect(none.statusLabel, 'ما تمّش');
      expect(none.line, '3 أصناف · السلة محفوظة');
      expect(none.againLabel, 'جرّب تاني');
      expect(none.dayLabel(_now), 'أمس');
      expect(none.meta, isNot(contains('الكابتن')));
    });

    test('a parcel cancelled before a captain took it; a ride nobody took; the captain cancelled', () {
      final p = HistoryEntry.of(row(4, kind: 'parcel', cancelled: true, accepted: false, at: '18th Dec 06:40 PM', parcel: {'receiver_name': 'أحمد', 'size_label': 'متوسط'}));
      expect(p.title, 'طرد لأحمد · متوسط');
      expect(p.statusLabel, 'ألغيت');
      expect(p.line, 'ألغيته قبل ما يقبل كابتن · ما دفعت شي');
      expect(p.meta, '6:40 م · ميدان النصر ← جامعة مصراتة', reason: 'no money, no captain; the route, since the title does not carry it');
      expect(p.color, const Color(0xff0D9488), reason: 'teal, never orange');

      final none = HistoryEntry.of(row(5, cancelled: true, method: '0', accepted: false));
      expect(none.status, HistoryStatus.none);
      expect(none.line, 'ما قبلهش حتى كابتن · ما دفعت شي');

      final captain = HistoryEntry.of(row(6, cancelled: true, method: '2'));
      expect([captain.status, captain.statusLabel], [HistoryStatus.cancelled, 'الكابتن لغاه']);
      expect(captain.line, isNull);
    });

    test('tow, moving and a trip between cities, each its own words; older days by date', () {
      expect(HistoryEntry.of(row(7, kind: 'tow', done: true, tow: {'condition_label': 'عطل'})).title, 'ونش · عطل');
      expect(HistoryEntry.of(row(8, kind: 'freight', done: true, freight: {'class_label': 'نص نقل'})).title, 'نقل · نص نقل');
      final trip = HistoryEntry.of(row(9, kind: 'intercity', done: true, outStation: true, day: '02/12/2026'));
      expect(trip.title, 'سفر · ميدان النصر ← جامعة مصراتة');
      expect(trip.dayLabel(_now), '2 ديسمبر');
      expect(HistoryEntry.of(row(10, day: '30/11/2025')).dayLabel(_now), '30 نوفمبر 2025');
      expect(HistoryEntry.of(row(11)).status, HistoryStatus.active);
    });
  });

  group('the filters', () {
    final all = [
      row(1, done: true),
      row(2, done: true, jibli: jibliBlock(40, 'delivered')),
      row(3, cancelled: true, method: '0', accepted: false, day: '18/12/2026', jibli: jibliBlock(41, 'expired')),
      row(4, kind: 'parcel', cancelled: true, accepted: false, day: '18/12/2026', parcel: {'receiver_name': 'أحمد'}),
      row(5, kind: 'tow', done: true, day: '10/12/2026'),
      row(6), // still running: never listed
    ].map(HistoryEntry.of).toList();

    List<String> ids(HistoryFilter f) => [for (final e in all) if (f.keeps(e)) e.id];

    test('by service and by status, both at once', () {
      expect(ids(const HistoryFilter()), ['r1', 'r2', 'r3', 'r4', 'r5']);
      expect(ids(const HistoryFilter(group: HistoryGroup.jibli)), ['r2', 'r3']);
      expect(ids(const HistoryFilter(group: HistoryGroup.parcel)), ['r4']);
      expect(ids(const HistoryFilter(status: HistoryStatus.done)), ['r1', 'r2', 'r5']);
      expect(ids(const HistoryFilter(status: HistoryStatus.none)), ['r3']);
      expect(ids(const HistoryFilter(group: HistoryGroup.jibli, status: HistoryStatus.done)), ['r2']);
    });

    test('a header before each day; «نقل» only once he has a move', () {
      final rows = const HistoryFilter().rows(all, _now);
      expect([for (final r in rows) r is String ? r : (r as HistoryEntry).id], ['اليوم', 'r1', 'r2', 'أمس', 'r3', 'r4', '10 ديسمبر', 'r5']);
      expect([for (final g in HistoryFilter.groupsFor(all)) g.$2], ['الكل', 'مشاوير', 'توصيل', 'جيب لي', 'ونش']);
      expect(HistoryFilter.groupsFor([...all, HistoryEntry.of(row(9, kind: 'freight'))]).last.$2, 'نقل');
    });
  });

  group('«اطلبه مرة ثانية»', () {
    test('each service opens its own page filled from the old order', () {
      final ride = HistoryAgain.plan(HistoryEntry.of(row(1, done: true)))!;
      expect([ride.kind, ride.pick!.address, ride.drop!.lat], [HistoryAgainKind.ride, 'ميدان النصر، مصراتة', 32.33]);

      final parcel = HistoryAgain.plan(HistoryEntry.of(row(2, kind: 'parcel', parcel: {'receiver_name': 'أحمد', 'receiver_phone': '0912345678', 'size': 'medium'})))!;
      expect(parcel.kind, HistoryAgainKind.parcel);
      expect(parcel.fill, {'receiver_name': 'أحمد', 'receiver_phone': '0912345678', 'size': 'medium'});

      final tow = HistoryAgain.plan(HistoryEntry.of(row(3, kind: 'tow', tow: {'condition': 'breakdown', 'car_type': 'sedan'})))!;
      expect([tow.kind, tow.fill], [HistoryAgainKind.tow, {'condition': 'breakdown', 'car': 'sedan'}]);

      final move = HistoryAgain.plan(HistoryEntry.of(row(4, kind: 'freight', freight: {'class': 'van', 'category': 'furniture'})))!;
      expect([move.kind, move.fill], [HistoryAgainKind.freight, {'vehicle': 'van', 'category': 'furniture'}]);

      expect(HistoryAgain.plan(HistoryEntry.of(row(5, kind: 'intercity', outStation: true)))!.kind, HistoryAgainKind.intercity);
      final basket = HistoryAgain.plan(HistoryEntry.of(row(6, jibli: jibliBlock(44, 'expired'))))!;
      expect([basket.kind, basket.jibliId], [HistoryAgainKind.jibli, 44]);

      expect(HistoryAgain.plan(HistoryEntry.of({...row(7), 'is_rental': true})), isNull);
      expect(HistoryAgain.plan(HistoryEntry.of({...row(8), 'drop_lat': null})), isNull, reason: 'a ride with no destination');
    });

    testWidgets('with an order still running: the new sentence, nothing opens', (t) async {
      HistoryAgain.busy = () => true;
      final opened = <HistoryAgainKind>[];
      HistoryAgain.run = (_, p) async => opened.add(p.kind);
      await t.pumpWidget(MaterialApp(
        home: Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => HistoryAgain.open(c, row(1, done: true)), child: const Text('go')))),
      ));
      await t.tap(find.text('go'));
      await t.pump();
      expect(find.text('عندك طلب ماشي توّا. كمّله أو ألغيه الأول.'), findsOneWidget);
      expect(opened, isEmpty);
    });
  });

  group('the page', () {
    late List<int> asked;
    late List<String> opened;

    setUp(() {
      asked = [];
      opened = [];
      HistoryAgain.run = (_, p) async => opened.add('again ${p.kind.name}');
      RidesLogPage.details = (_, e, all) => opened.add('details ${e.id} of ${all.length}');
    });
    tearDown(() => RidesLogPage.details = null);

    Future<void> tap(WidgetTester t, String key) async {
      await t.ensureVisible(find.byKey(ValueKey(key)));
      await t.pump();
      await t.tap(find.byKey(ValueKey(key)));
      await t.pump();
    }

    Future<void> open(WidgetTester t, Map<int, HistoryPage> pages) async {
      t.view.physicalSize = const Size(390, 844) * 3;
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      HistoryPage.fetch = (p) async {
        asked.add(p);
        return pages[p] ?? const HistoryPage([]);
      };
      await t.pumpWidget(MaterialApp(home: RidesLogPage(now: () => _now)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
    }

    testWidgets('one list, two rows of filters, the cards and their buttons', (t) async {
      await open(t, {
        1: HistoryPage([
          row(1, done: true),
          row(2, done: true, jibli: jibliBlock(40, 'delivered')),
          row(3, cancelled: true, method: '0', accepted: false, day: '18/12/2026', jibli: jibliBlock(41, 'expired', store: 'ماركت النصر')),
          row(4, kind: 'parcel', cancelled: true, accepted: false, day: '18/12/2026', parcel: {'receiver_name': 'أحمد', 'size_label': 'متوسط'}),
        ]),
      });
      expect(find.text('سجل المشاوير'), findsOneWidget);
      for (final chip in ['الكل', 'مشاوير', 'توصيل', 'جيب لي', 'ونش', 'كلها', 'تمت', 'ألغيت', 'ما تمّش']) {
        expect(find.text(chip), findsWidgets, reason: chip);
      }
      expect(find.text('نقل'), findsNothing);
      expect(find.text('اليوم'), findsOneWidget);
      expect(find.text('أمس'), findsOneWidget);
      expect(find.text('مشوار · ميدان النصر ← جامعة مصراتة'), findsOneWidget);
      expect(find.text('جيب لي · صيدلية العاصمة'), findsOneWidget);
      expect(find.text('5 أصناف · السلة محفوظة'), findsNothing);
      expect(find.text('باراسيتامول + فيتامين سي + معقّم · 3 أصناف · السلة محفوظة'), findsOneWidget);
      expect(find.text('جرّب تاني'), findsOneWidget);
      expect(asked, [1], reason: 'one page of 20 covers it (the server said no more)');

      await tap(t, 'history-again-r1');
      await tap(t, 'history-details-r2');
      expect(opened, ['again ride', 'details r2 of 4']);

      await tap(t, 'history-group-jibli');
      expect(find.text('مشوار · ميدان النصر ← جامعة مصراتة'), findsNothing);
      expect(find.text('جيب لي · ماركت النصر'), findsOneWidget);
      await tap(t, 'history-status-done');
      expect(find.text('جيب لي · ماركت النصر'), findsNothing);
      expect(find.text('جيب لي · صيدلية العاصمة'), findsOneWidget);
      await tap(t, 'history-group-tow');
      expect(find.text('ما فيش طلبات هنا'), findsOneWidget);
    });

    testWidgets('a filter with few cards brings the next pages by itself; a page that fails says so and can be tried again', (t) async {
      final many = [for (var i = 0; i < 20; i++) row(100 + i, done: true)];
      await open(t, {
        1: HistoryPage(many, more: true),
        2: const HistoryPage([], error: 'ما قدرناش نجيبوا السجل. تأكد من الإنترنت وجرّب مرة ثانية.'),
      });
      expect(asked, [1], reason: '20 cards are enough to start');
      await tap(t, 'history-group-jibli');
      await t.pump();
      expect(asked, [1, 2]);
      expect(find.byKey(const ValueKey('history-error')), findsOneWidget);

      HistoryPage.fetch = (p) async {
        asked.add(p);
        return HistoryPage([row(200, done: true, jibli: jibliBlock(50, 'delivered'))]);
      };
      await t.tap(find.text('جرّب'));
      await t.pump();
      await t.pump();
      expect(asked, [1, 2, 2]);
      expect(find.text('جيب لي · صيدلية العاصمة'), findsOneWidget);
    });

    testWidgets('while the first page comes: card-shaped shimmer, no spinner', (t) async {
      HistoryPage.fetch = (_) => Future.delayed(const Duration(seconds: 1), () => const HistoryPage([]));
      await t.pumpWidget(MaterialApp(home: RidesLogPage(now: () => _now)));
      await t.pump();
      expect(find.byKey(const ValueKey('history-loading')), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await t.pump(const Duration(seconds: 1));
      await t.pump();
      expect(find.text('ما عندكش طلبات لين توّا'), findsOneWidget);
    });
  });
}
