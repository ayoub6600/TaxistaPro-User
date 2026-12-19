import 'dart:convert';

/// Where a line of «الإشعارات» leads when it is tapped: the same place the system push opens.
enum NoticeDest {
  /// «إدارة تاكسيستا»: the chat with the administration
  adminChat,

  /// «هداياي»: the daily gift, a gold gift, a reward
  gifts,

  /// the wallet: a top-up, money the administration added, change a captain returned, a transfer
  wallet,

  /// a ride: its screen while it goes on, its details once it ended
  ride,

  /// «الرحلات القادمة»
  scheduled,

  /// «مشاويري المتكررة» (one schedule when the line names it)
  recurring,

  /// a «جيب لي» order
  jibli,

  /// «مسابقات تاكسيستا» (one post when the line names it)
  contests,

  /// «منشورات تاكسيستا» (one post when the line names it)
  posts,

  /// one travel request between cities
  intercity,

  /// «سفراء تاكسيستا»
  ambassadors,

  /// the home page: a nudge to book again («ما لقيتش كابتن؟», «نطلبلك كابتن أقرب؟»)
  home,

  /// nothing in this app: the text in a sheet, as before
  none,
}

class NoticeTarget {
  const NoticeTarget(this.dest, {this.requestId, this.id, this.data = const {}});

  final NoticeDest dest;

  /// the ride (request uuid) the line is about
  final String? requestId;

  /// the post, the «جيب لي» order… the line names
  final int? id;

  /// everything the line carries (push_type, request_id, and the push's ids the server lists in its `data`)
  final Map<String, dynamic> data;

  static const nothing = NoticeTarget(NoticeDest.none);

  @override
  String toString() => 'NoticeTarget($dest, request: $requestId, id: $id)';
}

/// personal pushes that are gifts: the daily gift, a growth gift or rescue, a promotion reward
const _giftEnums = {'daily_gift', 'growth_gift', 'growth_rescue', 'promotion_award'};

/// money in the wallet
const _walletTypes = {'wallet_topup', 'wallet_admin', 'change_return', 'lypay_topup'};

/// pushes about one ride (they all carry its request_id)
const _rideTypes = {
  'driver-near',
  'trip_accepted',
  'arrival-ask',
  'ride-extended',
  'ride_counter_offer',
  'supply_gap_rider',
  'driver-replaced',
  'pickup-change',
  'destination_change',
  'ride_meter',
  'passengers_change',
  'recovery_driver_ready',
  'chat_reaction',
  'instant_ride_on_account',
  'admin_booked_request',
  'open_next',
};

/// a booked ride for later
const _scheduledTypes = {'scheduled-ride', 'scheduled-ride-offer', 'scheduled-opened-early', 'scheduled-replacement'};

/// «ابحث مرة ثانية» kinds of nudges: the place to act on them is the home page
const _homeTypes = {'retry_nudge', 'cancel_offer_nearest', 'cancel_reopen'};

/// captain-app features (groups, «لايف الكباتن», partners): no page for them in the rider app, even with their ids
const _captainOnly = {'group_message', 'group_call_quiet', 'live', 'partners'};

/// The line's own keys and the push's ids the server lists with it (`data`: post_id, order_id, recurring_id, chat_id,
/// message_id…; a map, its JSON text, or {} / [] for an older line). A schedule's id has one name for every page
/// (recurring_uuid → recurring_id), a «جيب لي» order too (jibli_order_id → order_id).
Map<String, dynamic> noticeData(Map n) {
  final out = <String, dynamic>{};
  final raw = n['data'];
  Object? decoded = raw;
  if (raw is String && raw.trim().startsWith('{')) {
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      decoded = null;
    }
  }
  if (decoded is Map) {
    decoded.forEach((k, v) {
      if (v != null) out['$k'] = v;
    });
  }
  n.forEach((k, v) {
    if (k != 'data' && v != null) out['$k'] = v;
  });
  out['recurring_id'] ??= out['recurring_uuid'];
  out['order_id'] ??= out['jibli_order_id'];
  out.removeWhere((k, v) => v == null);
  return out;
}

String? _text(Map d, String key) {
  final v = d[key];
  if (v == null) return null;
  final s = '$v'.trim();
  return s.isEmpty || s == 'null' ? null : s;
}

int? _int(Map d, String key) => int.tryParse(_text(d, key) ?? '');

/// A line of «الإشعارات» → where it leads. Pure: the tests read it, notice_open.dart acts on it.
NoticeTarget noticeTarget(Map n) {
  final d = noticeData(n);
  final type = (_text(d, 'push_type') ?? '').toLowerCase();
  final request = _text(d, 'request_id');
  NoticeTarget to(NoticeDest dest, {int? id}) => NoticeTarget(dest, requestId: request, id: id, data: d);

  if (type == 'admin_chat_message' || type == 'admin_call_missed') return to(NoticeDest.adminChat);
  if (type.startsWith('jibli_') || _text(d, 'type') == 'jibli') return to(NoticeDest.jibli, id: _int(d, 'order_id'));
  if (type == 'contest_result') return to(NoticeDest.contests, id: _int(d, 'post_id'));
  if (type == 'media_post') return to(NoticeDest.posts, id: _int(d, 'post_id'));
  if (type.startsWith('intercity_')) return request == null ? NoticeTarget.nothing : to(NoticeDest.intercity);
  if (type == 'recurring-ride' || _text(d, 'recurring_id') != null) return to(NoticeDest.recurring);
  if (_scheduledTypes.contains(type)) return to(NoticeDest.scheduled);
  final money = _walletTypes.contains(type) || type.startsWith('transfer') || type.contains('wallet');
  if (money) return to(NoticeDest.wallet);
  if (type.contains('gift') || type.contains('reward')) return to(NoticeDest.gifts);
  if (type == 'ambassadors') return to(NoticeDest.ambassadors);
  if (_homeTypes.contains(type)) return to(NoticeDest.home);
  if (_captainOnly.contains(type)) return NoticeTarget.nothing;
  if (_rideTypes.contains(type)) return request == null ? NoticeTarget.nothing : to(NoticeDest.ride);

  // «personal»: the push had no push_type. The daily gift says so in notification_enum (a campaign reward in
  // type); a server that lists only the text gets a gift known by its words.
  final kind = (_text(d, 'notification_enum') ?? _text(d, 'type') ?? '').toLowerCase();
  if (_giftEnums.contains(kind)) return to(NoticeDest.gifts);
  if (kind == 'lypay_topup') return to(NoticeDest.wallet);
  if (request != null) return to(NoticeDest.ride);
  if (type == 'personal' || type.isEmpty) {
    final words = '${d['title'] ?? ''} ${d['body'] ?? ''}';
    if (RegExp('هدي(ة|تك)|مكافأة').hasMatch(words)) return to(NoticeDest.gifts);
  }
  return NoticeTarget.nothing;
}
