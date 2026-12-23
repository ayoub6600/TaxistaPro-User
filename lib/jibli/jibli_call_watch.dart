import 'dart:async';

import 'package:flutter/material.dart';

import '../functions/calls/admin_call_controller.dart' show appNavigatorKey;
import '../functions/functions.dart' show bearerToken;
import 'jibli_actions.dart';
import 'jibli_api.dart';
import 'jibli_call_page.dart';
import 'jibli_live.dart';
import 'jibli_models.dart';
import 'jibli_order_page.dart';

/// The app-wide side of a missing item (contract §13.5, §13.7): the assistant's call is raised over whatever
/// screen the app is on, and a tapped push lands on its order.
///  * the order's own screen tells every order it reads ([took]): a case that is ringing or being talked raises
///    the call once;
///  * when that screen is gone while the order still runs, ONE light listener on its Firebase node keeps reading
///    it, so the call still comes on any screen;
///  * push `jibli_missing_call` in the open app raises the call, and `jibli_missing` opens the order (its card
///    comes up) when no screen of that order is open; tapped (also from a closed app), both open the order's
///    screen, which shows the card or takes the call.
class JibliCallWatch {
  JibliCallWatch._();

  /// the app's one navigator, and «signed in, the home is up» (tests give their own)
  static NavigatorState? Function() navigator = () => appNavigatorKey.currentState;
  static bool Function() ready = () => bearerToken.isNotEmpty;

  static Future<String?> Function(NavigatorState nav, JibliOrder order, int caseId) openCall = JibliCallPage.open;
  static void Function(NavigatorState nav, int orderId) openOrder = (nav, id) => nav.push(MaterialPageRoute<void>(builder: (_) => JibliOrderPage(orderId: id)));

  /// a tapped push is followed only this long after the tap
  static const fresh = Duration(minutes: 2);

  static final Set<int> _raised = {}; // cases whose call was already raised in this run
  static final Set<String> _carded = {}; // cases whose card already opened their order from a push
  static final Map<int, int> _pages = {}; // the order screens that are open, by order
  static int? _calling; // the case whose call is on the screen

  static int? _pendingOrder;
  static DateTime? _pendingAt;

  static StreamSubscription<Object?>? _follow;
  static int? _followed;
  static int _followedVersion = -1;
  static bool _reading = false;

  static bool _isCall(Map data) => '${data['push_type'] ?? ''}' == 'jibli_missing_call';
  static int? _orderOf(Map data) => int.tryParse('${data['order_id'] ?? ''}');

  /// a push about a missing item (its card, or the assistant's call)
  static bool handles(Map data) => const {'jibli_missing', 'jibli_missing_call'}.contains('${data['push_type'] ?? ''}') && _orderOf(data) != null;

  /// is the call of a case on the screen now
  static bool get onCall => _calling != null;

  // ------------------------------------------------------------------ the order's screen

  static void pageOpened(int orderId) {
    _pages[orderId] = (_pages[orderId] ?? 0) + 1;
    if (_pendingOrder == orderId) _pendingOrder = null; // the tapped push is where it wanted to be
    if (_followed == orderId) _unfollow();
  }

  /// [last]: the order as the screen last saw it; still running with a missing-item choice, it is followed on
  static void pageClosed(int orderId, JibliOrder? last) {
    final n = (_pages[orderId] ?? 1) - 1;
    if (n > 0) {
      _pages[orderId] = n;
      return;
    }
    _pages.remove(orderId);
    if (last != null && last.id == orderId && _worth(last)) _followOrder(last);
  }

  static bool _worth(JibliOrder o) => !o.isFinal && o.missing != null;

  /// Every order read anywhere comes through here: its call, if one is ringing or being talked, is raised once.
  static void took(JibliOrder o) {
    final c = o.openCase;
    if (c == null || !c.onCall || o.isFinal || _raised.contains(c.id) || _calling != null) return;
    final nav = navigator();
    if (nav == null || !nav.mounted) return;
    _raised.add(c.id);
    _calling = c.id;
    unawaited(() async {
      String? line;
      try {
        line = await openCall(nav, o, c.id);
      } catch (_) {
        // the navigator went away under it
      }
      _calling = null;
      // the screen under the call reads the order as the call left it, and says what happened
      JibliLive.poke(o.id);
      if (_followed == o.id) unawaited(_read(o.id));
      final context = nav.mounted ? nav.context : null;
      if ((line ?? '').isNotEmpty && context != null && context.mounted) JibliActions.say(context, line!);
    }());
  }

  // ------------------------------------------------------------------ the order with no screen

  static void _followOrder(JibliOrder o) {
    _unfollow();
    _followed = o.id;
    _followedVersion = o.version;
    _follow = JibliLive.watch(o.id, shown: () => _followedVersion, onChange: () => unawaited(_read(o.id)));
  }

  static void _unfollow() {
    unawaited(_follow?.cancel());
    _follow = null;
    _followed = null;
  }

  /// reads an order and takes it; true when it was read
  static Future<bool> _read(int orderId) async {
    if (_reading) return false;
    _reading = true;
    final JibliAnswer a;
    try {
      a = await JibliApi.instance.show(orderId);
    } catch (_) {
      return false;
    } finally {
      _reading = false;
    }
    if (!a.ok) return false;
    final o = JibliOrder.of(a.data);
    if (_followed == orderId) {
      _followedVersion = o.version;
      if (!_worth(o)) _unfollow();
    }
    took(o);
    return true;
  }

  // ------------------------------------------------------------------ pushes

  /// A push in the OPEN app. True: it is the assistant's call and the call itself is coming up, so the usual
  /// banner (and its sound over the ring) is skipped.
  static bool pushed(Map data) {
    if (!handles(data)) return false;
    final id = _orderOf(data);
    final nav = navigator();
    if (id == null || nav == null || !ready()) return false;
    if (!_isCall(data)) {
      // the card: it waits for his answer, so its order comes up (once per case) unless a screen of it is
      // already open (that one was poked and raises the card itself). The banner still tells him.
      if ((_pages[id] ?? 0) == 0 && _calling == null && _carded.add('$id/${data['case_id'] ?? ''}')) openOrder(nav, id);
      return false;
    }
    unawaited(() async {
      // the screen of that order, when open, was already poked and reads it too; one more try on a bad network
      if (await _read(id)) return;
      await Future<void>.delayed(const Duration(seconds: 2));
      await _read(id);
    }());
    return true;
  }

  /// A push about a missing item was TAPPED (the app in the background, or closed): its order opens once the
  /// app can show it.
  static void opened(Map data) {
    final id = _orderOf(data);
    if (id == null) return;
    _pendingOrder = id;
    _pendingAt = DateTime.now();
    flush();
  }

  /// the home is up (and right after a tap): the order of the tapped push opens
  static void flush() {
    final id = _pendingOrder;
    if (id == null) return;
    if (_pendingAt == null || DateTime.now().difference(_pendingAt!) > fresh) {
      _pendingOrder = null;
      return;
    }
    final nav = navigator();
    if (nav == null || !ready()) return;
    _pendingOrder = null;
    if ((_pages[id] ?? 0) > 0) {
      JibliLive.poke(id); // its screen is open: it reads the order and shows the card or the call
    } else {
      openOrder(nav, id);
    }
  }

  /// tests start clean
  @visibleForTesting
  static void reset() {
    _unfollow();
    _raised.clear();
    _carded.clear();
    _pages.clear();
    _calling = null;
    _pendingOrder = null;
    _pendingAt = null;
    _reading = false;
  }
}
