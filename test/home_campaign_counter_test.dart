import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:taxista/pages/onTripPage/map_page/widgets/home_campaign_counter.dart';

Map<String, dynamic> _rides({int done = 0, int target = 100, num reward = 100, String period = 'campaign', bool more = true}) => {
      'id': 'c100',
      'name': '100 رحلة = 100 دينار',
      'type': 'rides',
      'reward_amount': reward,
      'currency_symbol': 'د.ل',
      'required_rides': target,
      'completed_rides': done,
      'count_period': period,
      'period_ends_at': '2027-02-12T23:59:00+02:00',
      'can_earn_more': more,
      'reward_label': 'رصيد مشاوير',
    };

const _signup = {'id': 's1', 'type': 'signup_bonus', 'reward_amount': 10, 'signup_bonus_credited': true};

Future<void> _pump(WidgetTester t, List<Map<String, dynamic>> campaigns, {void Function(BuildContext)? onMore}) async {
  await t.pumpWidget(MaterialApp(
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(body: Column(children: [HomeCampaignCounters(campaigns: campaigns, rtl: true, onMore: onMore)])),
    ),
  ));
  await t.pumpAndSettle();
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('home: the campaign is only its counter circle, no long line', (t) async {
    await _pump(t, [_rides(done: 7)]);
    expect(t.takeException(), isNull);
    expect(find.byType(RideProgressRing), findsOneWidget);
    expect(find.text('7'), findsOneWidget);
    expect(find.textContaining('أكملت'), findsNothing);
    expect(find.textContaining('المكافأة'), findsNothing);
    expect(find.textContaining('100 رحلة'), findsNothing);
    expect(t.getSize(find.byType(RideProgressRing)).width, lessThanOrEqualTo(56));
    expect(find.bySemanticsLabel('كمّلت 7 من 100. اضغط للتفاصيل'), findsOneWidget);
  });

  testWidgets('a tap opens the sheet: «100 مشوار = 100 دينار», done, left, reward, then «مكافآتي»', (t) async {
    var more = 0;
    await _pump(t, [_rides(done: 0)], onMore: (_) => more++);
    await t.tap(find.byType(RideProgressRing));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.byType(CampaignCounterSheet), findsOneWidget);
    final sheet = find.byType(CampaignCounterSheet);
    expect(find.descendant(of: sheet, matching: find.text('100 مشوار = 100 دينار')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('كمّلت')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('0')), findsNWidgets(2)); // the big ring and «كمّلت»
    expect(find.descendant(of: sheet, matching: find.text('باقي')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('100')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('المكافأة')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('100 دينار')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('رصيد مشاوير')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.textContaining('آخر يوم:')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.textContaining('رحلة')), findsNothing);
    await t.tap(find.text('مكافآتي'));
    await t.pumpAndSettle();
    expect(more, 1);
    expect(find.byType(CampaignCounterSheet), findsNothing);
  });

  testWidgets('the other campaign of the carousel gets its own circle; a weekly one says so', (t) async {
    final fifth = {..._rides(done: 3, target: 5, reward: 5, period: 'week'), 'id': 'c5', 'name': 'الرحلة الخامسة'};
    await _pump(t, [_rides(done: 12), fifth, _signup]);
    expect(find.byType(RideProgressRing), findsNWidgets(2));
    expect(find.byIcon(Icons.card_giftcard_rounded), findsOneWidget);
    await t.tap(find.text('3'));
    await t.pumpAndSettle();
    expect(find.text('5 مشاوير = 5 دينار'), findsOneWidget);
    expect(find.textContaining('العدّ يرجع من الصفر كل أسبوع'), findsOneWidget);
    expect(find.text('2'), findsOneWidget); // left
  });

  testWidgets('a reached campaign and the welcome gift explain themselves', (t) async {
    await _pump(t, [_rides(done: 100)]);
    await t.tap(find.byType(RideProgressRing));
    await t.pumpAndSettle();
    expect(find.text('خذيت مكافأة الحملة هذي'), findsOneWidget);
    Navigator.of(t.element(find.byType(CampaignCounterSheet))).pop();
    await t.pumpAndSettle();

    await _pump(t, [_rides(done: 5, target: 5, period: 'week')]);
    await t.tap(find.byType(RideProgressRing));
    await t.pumpAndSettle();
    expect(find.text('خذيت مكافأة الأسبوع هذا'), findsOneWidget);
    Navigator.of(t.element(find.byType(CampaignCounterSheet))).pop();
    await t.pumpAndSettle();

    await _pump(t, [Map<String, dynamic>.from(_signup)]);
    await t.tap(find.byIcon(Icons.card_giftcard_rounded));
    await t.pumpAndSettle();
    expect(find.text('أضفنا 10 دينار لمحفظتك'), findsOneWidget);
    expect(find.text('تنخصم وحدها من أول مشوار'), findsOneWidget);
    expect(find.text('كمّلت'), findsNothing);
  });

  testWidgets('nothing more to earn (can_earn_more false): no fresh 0/100 circle on the home', (t) async {
    await _pump(t, [_rides(done: 0, more: false), Map<String, dynamic>.from(_signup)]);
    expect(find.byType(RideProgressRing), findsNothing);
    expect(find.byIcon(Icons.card_giftcard_rounded), findsOneWidget, reason: 'the other campaigns stay');
    await _pump(t, [_rides(done: 0)]);
    expect(find.byType(RideProgressRing), findsOneWidget, reason: 'a payload without the flag, or true, counts as before');
  });

  testWidgets('the campaign\'s own counting rules show in the sheet, under done, left and reward', (t) async {
    const rules = 'يتحسب المشوار المكتمل بس، ومن 3 كم وفوق.';
    await _pump(t, [{..._rides(done: 12), 'counting_rules': rules}]);
    await t.tap(find.byType(RideProgressRing));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('كيف نحسبوا المشاوير'), findsOneWidget);
    expect(find.text(rules), findsOneWidget);
    final terms = t.getTopLeft(find.byKey(const Key('campaign-terms'))).dy;
    expect(terms, greaterThan(t.getTopLeft(find.text('باقي')).dy));
    expect(terms, lessThan(t.getTopLeft(find.text('مكافآتي')).dy));
  });

  test('the rules: whichever field the server sends, his language first, a list one line each', () {
    expect(HomeCampaign(_rides(), rtl: true).terms, isNull);
    expect(HomeCampaign({..._rides(), 'terms': '  '}, rtl: true).terms, isNull);
    expect(HomeCampaign({..._rides(), 'terms': 'مشاوير مكتملة'}, rtl: true).terms, 'مشاوير مكتملة');
    expect(HomeCampaign({..._rides(), 'rules': ['مكتملة', '', 'من 3 كم']}, rtl: true).terms, '• مكتملة\n• من 3 كم');
    expect(HomeCampaign({..._rides(), 'counting_rules': {'ar': 'عربي', 'en': 'English'}}, rtl: false).terms, 'English');
    expect(HomeCampaign({..._rides(), 'terms': 'عام', 'terms_ar': 'ليبي'}, rtl: true).terms, 'ليبي');
  });

  test('money and words: decimals kept, other markets keep their own currency', () {
    expect(HomeCampaign({..._rides(reward: 2.5)}, rtl: true).reward, '2.50 دينار');
    expect(HomeCampaign({..._rides(), 'currency_symbol': 'ج.م'}, rtl: true).reward, '100 جنيه');
    expect(HomeCampaign(_rides(target: 1), rtl: true).headline, '1 مشوار = 100 دينار');
    expect(HomeCampaign({..._rides(target: 1), 'type': 'comeback', 'name': 'عرض العودة'}, rtl: true).headline, 'عرض العودة');
    expect(HomeCampaign(_rides(), rtl: false).headline, '100 rides = 100 LYD');
  });
}
