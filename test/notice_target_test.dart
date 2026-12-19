import 'package:flutter_test/flutter_test.dart';
import 'package:taxista/pages/NavigatorPages/notice_target.dart';

/// The lines of «الإشعارات» as the server lists them (InboxNotificationTransformer: push_type + request_id), with
/// the push types riders really received on prod in the last 30 days.
Map<String, dynamic> line(String type, {String? request, String title = 'عنوان', String body = 'نص', Object? data}) => {
      'id': 1,
      'title': title,
      'body': body,
      'push_type': type,
      'request_id': request,
      'is_read': false,
      'converted_created_at': '19th Dec 10:00 AM',
      if (data != null) 'data': data,
    };

void main() {
  const ride = '8d09d637-9556-443b-add5-980aa9464198';

  NoticeDest dest(Map n) => noticeTarget(n).dest;

  test('a message from the administration opens the chat with it', () {
    expect(dest(line('admin_chat_message')), NoticeDest.adminChat);
    expect(dest(line('admin_call_missed')), NoticeDest.adminChat);
  });

  test('gifts: the daily gift (personal + notification_enum or only its words), a gold gift, a reward', () {
    expect(dest(line('gold_gift', request: ride)), NoticeDest.gifts);
    expect(dest(line('personal', data: {'notification_enum': 'daily_gift'})), NoticeDest.gifts);
    expect(dest(line('personal', data: {'campaign_id': 4, 'type': 'promotion_award'})), NoticeDest.gifts);
    expect(dest(line('personal', title: '🎁 2 دينار هدية اليوم')), NoticeDest.gifts);
    expect(dest(line('personal', title: '⏳ هديتك تخلص الليلة')), NoticeDest.gifts);
    expect(dest(line('personal', title: 'وصلتك مكافأة تاكسيستا')), NoticeDest.gifts);
  });

  test('wallet: a top-up, money the administration added, change, a transfer, LYPay', () {
    for (final t in ['wallet_topup', 'wallet_admin', 'change_return', 'transfer_received']) {
      expect(dest(line(t, request: ride)), NoticeDest.wallet, reason: t);
    }
    expect(dest(line('personal', data: {'type': 'lypay_topup', 'reference': 'x', 'status': 'ok'})), NoticeDest.wallet);
  });

  test('ride pushes lead to that ride (its screen while live, its details once ended)', () {
    for (final t in [
      'driver-near',
      'ride_counter_offer',
      'supply_gap_rider',
      'trip_accepted',
      'arrival-ask',
      'ride-extended',
      'driver-replaced',
      'pickup-change',
      'destination_change',
      'ride_meter',
      'recovery_driver_ready',
      'chat_reaction',
      'instant_ride_on_account',
      'admin_booked_request',
      'open_next',
    ]) {
      final target = noticeTarget(line(t, request: ride));
      expect(target.dest, NoticeDest.ride, reason: t);
      expect(target.requestId, ride, reason: t);
    }
    // a personal push about a ride (an older server put only request_id)
    expect(dest(line('personal', request: ride)), NoticeDest.ride);
  });

  test('a ride push without its ride keeps the sheet', () {
    expect(dest(line('driver-near')), NoticeDest.none);
    expect(dest(line('personal', title: 'الكابتن وصل')), NoticeDest.none);
  });

  test('booked rides go to «المشاوير القادمة», recurring to its page', () {
    for (final t in ['scheduled-ride', 'scheduled-ride-offer', 'scheduled-opened-early', 'scheduled-replacement']) {
      expect(dest(line(t, request: ride)), NoticeDest.scheduled, reason: t);
    }
    expect(noticeTarget(line('scheduled-ride', request: ride)).requestId, ride);
    expect(dest(line('recurring-ride')), NoticeDest.recurring);
    final recurring = noticeTarget(line('recurring-ride', data: {'recurring_id': 'abc', 'occurrence_id': 7}));
    expect(recurring.dest, NoticeDest.recurring);
    expect(recurring.data['recurring_id'], 'abc');
  });

  test('«جيب لي»: the order when the line names it, else the ride it is', () {
    final withOrder = noticeTarget(line('jibli_cancelled', request: ride, data: {'order_id': '12', 'type': 'jibli'}));
    expect(withOrder.dest, NoticeDest.jibli);
    expect(withOrder.id, 12);
    final noOrder = noticeTarget(line('jibli_delivered', request: ride));
    expect(noOrder.dest, NoticeDest.jibli);
    expect(noOrder.id, isNull);
    expect(noOrder.requestId, ride);
  });

  test('contests and posts open the feed, on the post when the line names it', () {
    expect(dest(line('contest_result')), NoticeDest.contests);
    expect(noticeTarget(line('contest_result', data: {'post_id': 145})).id, 145);
    expect(dest(line('media_post')), NoticeDest.posts);
    expect(noticeTarget(line('media_post', data: '{"post_id":"9"}')).id, 9);
  });

  test('a travel request opens it; without its request there is nothing to open', () {
    expect(dest(line('intercity_reopened', request: ride)), NoticeDest.intercity);
    expect(dest(line('intercity_reopened')), NoticeDest.none);
  });

  test('nudges to book again lead home; ambassadors to their page', () {
    expect(dest(line('retry_nudge', data: {'kind': 'bidding'})), NoticeDest.home);
    expect(dest(line('cancel_offer_nearest')), NoticeDest.home);
    expect(dest(line('cancel_reopen')), NoticeDest.home);
    expect(dest(line('ambassadors')), NoticeDest.ambassadors);
  });

  test('captain-app features and unknown kinds keep the sheet', () {
    for (final t in ['group_message', 'group_call_quiet', 'live', 'partners', 'general', 'something_new']) {
      expect(dest(line(t)), NoticeDest.none, reason: t);
    }
  });

  test('noticeData merges the push data (a map or its JSON) under the line keys', () {
    final d = noticeData({'push_type': 'media_post', 'data': '{"post_id":3,"push_type":"old"}'});
    expect(d['post_id'], 3);
    expect(d['push_type'], 'media_post');
    expect(noticeData({'data': 'not json'}), isEmpty);
  });
}
