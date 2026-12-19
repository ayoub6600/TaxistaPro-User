import 'dart:async';

import 'package:flutter/material.dart';

import '../../ambassadors/ambassadors_pages.dart';
import '../../contests/contests_pages.dart' show ContestLink;
import '../../functions/functions.dart';
import '../../functions/rider_rides.dart';
import '../../functions/support_chat_link.dart';
import '../../growth/my_gifts_page.dart';
import '../../jibli/jibli_order_page.dart';
import '../../posts/posts_pages.dart' show PostLink;
import '../intercity/intercity_link.dart';
import '../onTripPage/booking_confirmation.dart';
import '../onTripPage/invoice.dart';
import '../onTripPage/map_page.dart';
import '../recurring/recurring_rides_page.dart';
import 'historydetails.dart';
import 'notice_target.dart';
import 'upcoming_scheduled_rides.dart';
import 'walletpage.dart';

/// Opens the place a line of «الإشعارات» leads to, through the same pages and links a tapped push uses.
/// False when there is nothing to open (the page then shows the text in its sheet).
Future<bool> openNotice(BuildContext context, NoticeTarget t) async {
  final nav = Navigator.of(context);
  void push(Widget page) => nav.push(MaterialPageRoute(builder: (_) => page));
  switch (t.dest) {
    case NoticeDest.none:
      return false;
    case NoticeDest.adminChat:
      // his own line: the conversation always opens (on that message when the line names it); the chat_id check is for
      // a push that may belong to another account signed in on this phone
      SupportChatLink.open({'push_type': SupportChatLink.chatPush, ...t.data}..remove('chat_id'));
      return true;
    case NoticeDest.wallet:
      push(const WalletPage());
      return true;
    case NoticeDest.gifts:
      push(const MyGiftsPage());
      return true;
    case NoticeDest.ambassadors:
      push(const AmbassadorsPage());
      return true;
    case NoticeDest.contests:
      ContestLink.openPush({'post_id': t.id});
      return true;
    case NoticeDest.posts:
      PostLink.openPush({'post_id': t.id});
      return true;
    case NoticeDest.recurring:
      if (t.data['recurring_id'] != null) {
        RecurringLink.open(t.data);
      } else {
        push(const RecurringRidesPage());
      }
      return true;
    case NoticeDest.intercity:
      IntercityLink.openPush({'push_type': 'intercity_reopened', 'request_id': t.requestId});
      return true;
    case NoticeDest.home:
      nav.pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const Maps()), (_) => false);
      return true;
    case NoticeDest.jibli:
      if (t.id != null) {
        unawaited(JibliOrderPage.open(context, t.id!));
        return true;
      }
      return t.requestId != null && context.mounted && await NoticeRide.open(context, t.requestId!);
    case NoticeDest.scheduled:
      final id = t.requestId;
      if (id != null && await NoticeRide.isLive(id) && context.mounted) return NoticeRide.open(context, id);
      return _pushTrue(nav, UpcomingScheduledRidesPage(focusRideId: t.requestId));
    case NoticeDest.ride:
      return t.requestId != null && await NoticeRide.open(context, t.requestId!);
  }
}

bool _pushTrue(NavigatorState nav, Widget page) {
  nav.push(MaterialPageRoute(builder: (_) => page));
  return true;
}

/// One ride from a notification: its screen while it goes on (as its card on the home page opens it), its
/// details once it ended, «الرحلات القادمة» while it waits for its day.
class NoticeRide {
  NoticeRide._();

  static bool _same(Object? ride, String id) => RiderRides.idOf(ride) == id;

  /// the ride on the screen, or one of the rides going on at the same time (read again first)
  static Future<bool> isLive(String id) async {
    if (_same(userRequestData, id) && userRequestData['is_completed'] != 1) return true;
    try {
      await getActiveRiderBookings();
    } catch (_) {}
    return RiderRides.live.any((r) => _same(r, id));
  }

  static bool _booked(String id) => RiderRides.booked.any((r) => _same(r, id));

  static Future<bool> open(BuildContext context, String id) async {
    final nav = Navigator.of(context);
    if (await isLive(id)) {
      if (!await RiderRides.open(id)) return false;
      final Widget page;
      if (userRequestData['is_completed'] == 1) {
        page = const Invoice();
      } else {
        ismulitipleride = true; // else the booking screen clears a ride that has its captain
        page = BookingConfirmation(
            type: userRequestData['is_rental'] == true ? 1 : (userRequestData['drop_address'] == null ? 2 : null));
      }
      nav.pushAndRemoveUntil(MaterialPageRoute(builder: (_) => page), (_) => false);
      return true;
    }
    if (_booked(id)) return _pushTrue(nav, UpcomingScheduledRidesPage(focusRideId: id));
    final index = await findInHistory(id);
    if (index == null) return false;
    selectedHistory = index;
    return _pushTrue(nav, const HistoryDetails());
  }

  /// the ride's place in [myHistory] (finished rides, then cancelled ones, two pages each: a notification is recent)
  static Future<int?> findInHistory(String id) async {
    for (final filter in const ['is_completed=1', 'is_cancelled=1']) {
      historyFiltter = filter;
      if (await getHistory() != 'success') continue;
      for (var page = 1; page <= 2; page++) {
        final i = myHistory.indexWhere((r) => r is Map && '${r['id']}' == id);
        if (i >= 0) return i;
        final p = myHistoryPage['pagination'];
        if (p is! Map || (p['current_page'] ?? 0) >= (p['total_pages'] ?? 0)) break;
        if (await getHistoryPages('$filter&page=${p['current_page'] + 1}') != 'success') break;
      }
    }
    return null;
  }
}
