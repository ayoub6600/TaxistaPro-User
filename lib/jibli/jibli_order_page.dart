import 'dart:async';
import 'dart:math' as math;

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';

import '../functions/calls/admin_call_controller.dart';
import '../functions/functions.dart' show getUserDetails;
import '../functions/live_activity.dart';
import '../functions/live_queries.dart';
import '../functions/tr.dart';
import '../pages/chatPage/trip_chat_page.dart';
import '../pages/intercity/intercity_style.dart';
import '../pages/onTripPage/map_page.dart' show Maps;
import '../widgets/cancel_sheet.dart';
import '../widgets/loading.dart';
import 'jibli_actions.dart';
import 'jibli_add.dart';
import 'jibli_again.dart';
import 'jibli_api.dart';
import 'jibli_call_watch.dart';
import 'jibli_cancel.dart';
import 'jibli_live.dart';
import 'jibli_missing_card.dart';
import 'jibli_goods_by.dart';
import 'jibli_models.dart';
import 'jibli_store_flow.dart';
import 'jibli_track.dart';
import 'jibli_track_frame.dart';
import 'jibli_track_map.dart';
import 'jibli_ui.dart';

/// One «جيب لي» order, from «ندوّروا على كابتن…» to the receipt (design board A): the real map with «من» (the store)
/// and «إلى» (his door) and the captain's car, a glass sheet with the live state (Firebase `jibli-orders/{id}`, a
/// push, or a slow poll re-read it), the captain's asks answered with one tap, the chat and the free call, the
/// delivery code, and the bill. Once a captain accepts there is NO cancel: «تواصل مع الدعم» only.
class JibliOrderPage extends StatefulWidget {
  const JibliOrderPage({super.key, required this.orderId, this.first});

  final int orderId;

  /// the order as the last answer gave it (shown at once, then read again)
  final JibliOrder? first;

  /// [fresh]: right after ordering — the pages before it go, the home stays under it
  static Future<void> open(BuildContext context, int id, {JibliOrder? first, bool fresh = false}) {
    final route = MaterialPageRoute<void>(builder: (_) => JibliOrderPage(orderId: id, first: first));
    if (fresh) return Navigator.of(context).pushAndRemoveUntil(route, (r) => r.isFirst);
    return Navigator.of(context).push(route);
  }

  /// tests replace what leaves the page
  static void Function(BuildContext context) goHome =
      (c) => Navigator.of(c).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const Maps()), (_) => false);
  static void Function(BuildContext context, JibliOrder o) openChat = (c, o) => Navigator.of(c).push(MaterialPageRoute(
      builder: (_) => TripChatPage(
          requestId: o.requestId,
          driverName: o.captain?.name ?? '',
          driverPhoto: (o.captain?.photo ?? '').isEmpty ? null : o.captain!.photo,
          details: [o.captain?.car ?? '', o.captain?.plate ?? ''].where((e) => e.isNotEmpty).join(' · '))));
  static Future<String?> Function(String requestId) callCaptain = (id) => AdminCallController.instance.callDriver(requestId: id);

  /// «اطلبه مرة ثانية» on the bill
  static Future<void> Function(BuildContext context, JibliOrder o) again = JibliAgain.open;

  /// the captain's Firebase node (`l`, `bearing`, his navigation's minutes): shared with the ride screen's listener
  static Stream<Object?> Function(int driverId) captainNode = (id) => LiveQueries.watchQuery(
        'driver-node:$id',
        () => FirebaseDatabase.instance.ref('drivers/driver_$id'),
      ).map((e) => e.snapshot.value);

  /// the map itself (tests draw a plain box: no platform view)
  static Widget Function(JibliTrackMap map) mapView = (m) => m;

  /// the app's own ride read again (the home and the ride screen follow it): when the order ends and after the stars
  static Future<void> Function() syncRide = () async {
    try {
      await getUserDetails().timeout(const Duration(seconds: 8));
    } catch (_) {}
  };

  /// after his stars: the lock-screen card goes and the finished ride leaves the profile
  static Future<void> Function(String requestId) afterRated = (id) async {
    unawaited(LiveActivity.endRide(id));
    await syncRide();
  };

  /// the slow safety read while the order is open (Firebase and pushes do the real work)
  static Duration poll = const Duration(seconds: 20);

  @override
  State<JibliOrderPage> createState() => _JibliOrderPageState();
}

class _JibliOrderPageState extends State<JibliOrderPage> with WidgetsBindingObserver {
  late JibliOrder? _o = widget.first;
  late int _id = widget.orderId;
  String? _error;
  bool _loading = false;
  bool _again = false;
  StreamSubscription<Object?>? _live;
  Timer? _tick;
  Timer? _poll;
  DateTime? _deadline;
  DateTime? _addUntil;
  int? _askBusy;
  bool _retrying = false;
  bool _supporting = false;
  bool _calling = false;
  bool _reordering = false;
  /// five from the start (owner 2026-12-25): a tap only changes them, «إرسال التقييم» sends them
  int _stars = 5;
  bool _rated = false;
  bool _rating = false;
  bool _synced = false;
  bool _leaving = false;

  // a missing item (§13.5): the order as the raised card follows it, the answer on its way, the cards already raised
  final _orderNow = ValueNotifier<JibliOrder?>(null);
  final _missSending = ValueNotifier<String?>(null);
  final Set<int> _sheetSeen = {};
  int? _sheetCase;

  // the captain on the map
  StreamSubscription<Object?>? _carSub;
  int? _carFor;
  JbPoint? _car;
  double? _bearing;
  Map? _carNode;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    JibliLive.pokes.addListener(_poked);
    JibliCallWatch.pageOpened(_id);
    _listen();
    if (_o != null) _took(_o!);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    JibliLive.pokes.removeListener(_poked);
    JibliCallWatch.pageClosed(_id, _o);
    _live?.cancel();
    _carSub?.cancel();
    _tick?.cancel();
    _poll?.cancel();
    _orderNow.dispose();
    _missSending.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  void _poked() {
    if (JibliLive.lastPoked == _id) _load();
  }

  void _listen() {
    _live?.cancel();
    _live = JibliLive.watch(_id, shown: () => _o?.version ?? -1, onChange: _load);
  }

  /// another order now (a retry): the screen follows it
  void _follow(JibliOrder o) {
    if (o.id != _id) {
      JibliCallWatch.pageClosed(_id, null);
      JibliCallWatch.pageOpened(o.id);
    }
    _id = o.id;
    _o = o;
    _listen();
    _took(o);
  }

  Future<void> _load() async {
    if (_loading) {
      _again = true;
      return;
    }
    _loading = true;
    final a = await JibliApi.instance.show(_id);
    _loading = false;
    if (!mounted) return;
    if (a.ok) {
      final o = JibliOrder.of(a.data);
      setState(() {
        _o = o;
        _error = null;
      });
      _took(o);
    } else if (_o == null) {
      setState(() => _error = a.message);
    }
    if (_again) {
      _again = false;
      unawaited(_load());
    }
  }

  /// the clocks follow the state: the search countdown only while searching, the slow read only while open
  void _took(JibliOrder o) {
    final w = o.waitingAddition;
    _addUntil = w?.secondsLeft == null ? null : DateTime.now().add(Duration(seconds: w!.secondsLeft!));
    if (o.status == 'searching') {
      _deadline = o.secondsLeft != null ? DateTime.now().add(Duration(seconds: o.secondsLeft!)) : o.searchUntil?.toLocal();
    }
    if (o.status == 'searching' || _addUntil != null) {
      _tick ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() {});
        // the store's 3 minutes are over: the server settles the addition on the next read
        if (_addUntil != null && !DateTime.now().isBefore(_addUntil!)) {
          _addUntil = null;
          _load();
        }
      });
    } else {
      _tick?.cancel();
      _tick = null;
    }
    if (o.isFinal) {
      _poll?.cancel();
      _poll = null;
      if (!_synced) {
        _synced = true;
        unawaited(JibliOrderPage.syncRide());
      }
    } else {
      _poll ??= Timer.periodic(JibliOrderPage.poll, (_) => _load());
    }
    _watchCar(o);
    // a missing item: the raised card follows the order, the assistant's call comes over any screen
    _orderNow.value = o;
    JibliCallWatch.took(o);
    _raiseCard(o);
  }

  /// A case starts: its card comes up once as a sheet over this screen (never over the chat or the wallet opened
  /// from it). Slid away, the same card stays at the top of the order.
  void _raiseCard(JibliOrder o) {
    final c = o.openCase;
    if (c == null || c.status != 'card' || _sheetSeen.contains(c.id)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _sheetSeen.contains(c.id)) return;
      final now = _o?.openCase;
      if (now == null || now.id != c.id || now.status != 'card') return;
      if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
      _sheetSeen.add(c.id);
      setState(() => _sheetCase = c.id);
      unawaited(JibliMissingSheet.show(context, caseId: c.id, order: _orderNow, sending: _missSending, onOption: _answerMissing, onOver: _load).whenComplete(() {
        if (mounted) setState(() => _sheetCase = null);
      }));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// his answer on the card: the substitute, another one, «شيل الصنف», «ألغي الطلب كامل»
  Future<void> _answerMissing(JibliCase c, JibliCaseOption option) async {
    if (_missSending.value != null) return;
    _missSending.value = JibliMissingCard.keyOf(option);
    final r = await JibliApi.instance.answerMissing(_id, c.id, action: option.action, productId: option.productId, via: 'card');
    if (!mounted) return;
    _missSending.value = null;
    if (r.ok) return _show(r);
    // a short wallet: the usual top-up path, the case stays open; anything else is the server's own line
    await JibliMissingFlow.refused(context, r, _cur);
    unawaited(_load());
  }

  /// the captain's car while he works on the order; one shared listener, and the screen redraws only when he
  /// really moved or turned
  void _watchCar(JibliOrder o) {
    final id = const {'to_store', 'shopping', 'to_rider'}.contains(o.status) ? o.captain?.driverId : null;
    if (id == _carFor) return;
    _carSub?.cancel();
    _carSub = null;
    _carFor = id;
    if (id == null) {
      _car = null;
      _carNode = null;
      return;
    }
    try {
      _carSub = JibliOrderPage.captainNode(id).listen((v) {
        final p = JibliTrack.carOf(v);
        if (p == null || !mounted) return;
        final b = JibliTrack.bearingOf(v);
        _carNode = v is Map ? v : null;
        final moved = _car == null || JibliTrack.meters(_car!, p) > 6 || ((b ?? 0) - (_bearing ?? 0)).abs() > 12;
        if (moved) {
          setState(() {
            _car = p;
            _bearing = b;
          });
        }
      }, onError: (_) {});
    } catch (_) {}
  }

  void _back() {
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
    } else {
      JibliOrderPage.goHome(context);
    }
  }

  Future<void> _home() async {
    if (_leaving) return;
    _leaving = true;
    // the home must not find the finished order still open and bring this screen back
    await JibliOrderPage.syncRide();
    if (mounted) JibliOrderPage.goHome(context);
    _leaving = false;
  }

  // ---------------------------------------------------------------- actions

  void _show(JibliAnswer r) {
    setState(() => _o = JibliOrder.of(r.data));
    _took(_o!);
  }

  Future<void> _answer(JibliAsk a, bool yes) async {
    if (_askBusy != null) return;
    setState(() => _askBusy = a.id);
    final r = await JibliApi.instance.answerAsk(_id, a.id, yes);
    if (!mounted) return;
    setState(() => _askBusy = null);
    if (r.ok) return _show(r);
    if (r.code == 'low_balance') {
      await JibliShortSheet.show(context, answer: r, currency: _o?.money.currency ?? 'LYD', reduce: false);
    } else if (mounted) {
      JibliActions.say(context, r.message);
    }
    unawaited(_load());
  }

  bool _sentBusy = false;

  /// «حوّلت للمحل ✓»
  Future<void> _goodsSent() async {
    if (_sentBusy) return;
    setState(() => _sentBusy = true);
    final r = await JibliApi.instance.goodsSent(_id);
    if (!mounted) return;
    setState(() => _sentBusy = false);
    if (r.ok) return _show(r);
    JibliActions.say(context, r.message);
    unawaited(_load());
  }

  /// the goods he settles with the shop himself: first on the sheet
  List<Widget> _goodsBy(JibliOrder o) => [
        if (o.goodsBy case final g?) ...[
          JibliGoodsByCard(goods: g, currency: _cur, waiting: o.status == 'shopping', busy: _sentBusy, onSent: _goodsSent),
          const SizedBox(height: 10),
        ],
      ];

  /// the free cancel (before a captain accepts): the glass sheet with the reasons
  Future<void> _cancel() async {
    final o = _o;
    if (o == null) return;
    await JibliCancel.ask(context, o, onAdd: o.canAdd ? _add : null, onCancel: (c) async {
      final r = await JibliApi.instance.cancel(_id, JibliCancel.reasonFor(c));
      if (!mounted) return false;
      if (r.ok) {
        _show(r);
        if (c.voice != null) unawaited(CancelVoice.send('jibli', '$_id', c.voice!));
        return true;
      }
      JibliActions.say(context, r.message);
      unawaited(_load());
      return true;
    });
  }

  /// «زيد حاجة» (board D): the same store's list, «طلبك بعد الزيادة», then the order as the server sent it back
  Future<void> _add() async {
    final o = _o;
    if (o == null || !o.canAdd) return;
    final n = await JibliAddPage.open(context, o);
    if (n == null || !mounted) return;
    setState(() => _o = n);
    _took(n);
  }

  /// the addition's card (the store's 3 minutes, then its answer) and, while he may add, «زيد حاجة»
  List<Widget> _additions(JibliOrder o, {bool button = true}) {
    final a = JibliAdditionCard.of(o);
    return [
      if (a != null) ...[
        JibliAdditionCard(
          order: o,
          addition: a,
          left: _addUntil == null ? null : math.max(0, _addUntil!.difference(DateTime.now()).inSeconds),
          onDone: () => setState(() => JibliAdditionCard.seen.add(a.id)),
          onChat: o.captain == null ? null : () => JibliOrderPage.openChat(context, o),
        ),
        const SizedBox(height: 10),
      ],
      if (button && o.canAdd) ...[
        JbButton(
          key: const ValueKey('jb-add'),
          text: tr('زيد حاجة', 'Add something'),
          icon: Icons.add_rounded,
          style: JbButtonStyle.outline,
          height: 46,
          trailing: o.add?.room == null ? null : 'باقيلك ${Jb.money(o.add!.room!, _cur)}',
          onTap: _add,
        ),
        const SizedBox(height: 10),
      ],
    ];
  }

  /// after a captain accepted: what the problem is, then support with the order
  Future<void> _support() async {
    final o = _o;
    if (o == null || _supporting) return;
    if (o.isFinal) {
      setState(() => _supporting = true);
      await JibliActions.support(context, _id);
      if (mounted) setState(() => _supporting = false);
      return;
    }
    await JibliCancel.support(context, o, onCall: _call, onSupport: (text, c) async {
      final nav = Navigator.of(context);
      await JibliActions.support(context, _id, text: text, voice: c.voice, before: () => nav.pop());
    });
  }

  Future<void> _retry() async {
    final o = _o;
    if (o == null || _retrying) return;
    setState(() => _retrying = true);
    final a = await JibliApi.instance.retry(o.id, JibliActions.newKey(), missingPref: o.missing?.pref);
    if (!mounted) return;
    setState(() => _retrying = false);
    if (!a.ok) {
      if (a.code == 'low_balance') {
        await JibliShortSheet.show(context, answer: a, currency: o.money.currency, reduce: false);
      } else {
        JibliActions.say(context, a.message);
      }
      return;
    }
    final n = JibliOrder.of(a.data);
    if (n.droppedItems.isNotEmpty) {
      JibliActions.say(context, tr('شلنا من السلة: ${n.droppedItems.join('، ')} (ما عادوش في المحل).', 'Removed from the basket: ${n.droppedItems.join(', ')} (no longer in the store).'));
    }
    setState(() => _follow(n));
  }

  Future<void> _reorder() async {
    final o = _o;
    if (o == null || _reordering) return;
    setState(() => _reordering = true);
    await JibliOrderPage.again(context, o);
    if (mounted) setState(() => _reordering = false);
  }

  Future<void> _call() async {
    final o = _o;
    if (o == null || _calling) return;
    setState(() => _calling = true);
    final problem = await JibliOrderPage.callCaptain(o.requestId);
    if (!mounted) return;
    setState(() => _calling = false);
    if (problem != null) JibliActions.say(context, problem);
  }

  Future<void> _rate() async {
    final o = _o;
    if (o == null || _rated || _rating) return;
    setState(() => _rating = true);
    final a = await JibliApi.instance.rate(o.requestId, _stars);
    if (!mounted) return;
    // rated before (the lock screen, or this page opened again): it is done, not a problem
    final done = a.ok || a.message.contains('already reviewed');
    setState(() {
      _rating = false;
      _rated = done;
    });
    if (done) {
      unawaited(JibliOrderPage.afterRated(o.requestId));
    } else {
      JibliActions.say(context, a.message);
    }
  }

  // ---------------------------------------------------------------- screens

  @override
  Widget build(BuildContext context) {
    final o = _o;
    if (o == null) {
      return JbPage(
        title: tr('طلب جيب لي', 'Bring-me order'),
        onBack: _back,
        body: _error == null
            ? const SkeletonPage()
            : Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(_error!, textAlign: TextAlign.center, style: Jb.t(14, c: Jb.sub)),
                    const SizedBox(height: 12),
                    JbButton(text: tr('عاود', 'Retry'), icon: Icons.refresh_rounded, style: JbButtonStyle.outline, height: 44, onTap: _load),
                  ]),
                ),
              ),
      );
    }
    final phase = JibliTrack.phase(o, car: _car);
    final (header, children, bottom, fraction) = switch (phase) {
      JibliPhase.searching => _searching(o),
      JibliPhase.toStore => _toStore(o),
      JibliPhase.shopping => _shopping(o),
      JibliPhase.toRider || JibliPhase.atDoor => _toRider(o, phase == JibliPhase.atDoor),
      JibliPhase.delivered => _delivered(o),
      JibliPhase.expired => _expired(o),
      JibliPhase.ended => _cancelled(o),
    };
    // a missing item waits for him: its card first (not twice while it is up as a sheet)
    final open = o.openCase;
    final card = open != null && open.waiting && !o.isFinal && _sheetCase != open.id ? open : null;
    return JibliTrackFrame(
      title: tr('جيب لي · ${o.placeName}', 'Bring me · ${o.placeName}'),
      onBack: phase == JibliPhase.delivered ? _home : _back,
      maxFraction: card == null ? fraction : math.max(fraction, .66),
      onRefresh: o.isFinal ? null : _load,
      map: (bottomInset, topInset) => JibliOrderPage.mapView(JibliTrackMap(
        from: o.from,
        to: o.drop,
        phase: phase,
        car: _car,
        bearing: _bearing,
        fromLabel: o.placeName.isEmpty ? tr('من', 'From') : o.placeName,
        toLabel: tr('إلى', 'To'),
        topInset: topInset,
        bottomInset: bottomInset,
      )),
      header: header,
      bottom: bottom,
      children: card == null
          ? children
          : [
              ValueListenableBuilder<String?>(
                valueListenable: _missSending,
                builder: (_, sending, __) => JibliMissingCard(kase: card, currency: _cur, cash: o.isCash, sending: sending, onOption: (opt) => _answerMissing(card, opt), onOver: _load),
              ),
              const SizedBox(height: 10),
              ...children,
            ],
    );
  }

  /// §13 on the order: the store's tile and the captain's, the server's line, the missing items already settled.
  /// Nothing on an order without the store flow.
  List<Widget> _storeBox(JibliOrder o, {bool door = false, bool line = true, bool gapAfter = false}) => [
        if (o.storeFlow) ...[
          if (!gapAfter) const SizedBox(height: 10),
          JibliStoreBox(order: o, door: door, line: line, onOver: _load),
          if (gapAfter) const SizedBox(height: 10),
        ] else if ((o.missing?.finished ?? const []).isNotEmpty) ...[
          if (!gapAfter) const SizedBox(height: 10),
          JibliCaseLines(order: o),
          if (gapAfter) const SizedBox(height: 10),
        ],
      ];

  String get _cur => _o?.money.currency ?? 'LYD';

  int? _eta(JibliOrder o) => JibliTrack.minutes(car: _car, to: JibliTrack.target(o), driverNode: _carNode, rideId: o.requestId);

  /// the sheet's top line: the state, a short line, and something at the end (the countdown, the minutes)
  Widget _head(String title, {String? line, Key? lineKey, Widget? end, Key? key = const ValueKey('jb-status')}) => Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, key: key, style: Jb.t(19, w: FontWeight.w900, h: 1.3)),
            if ((line ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(line!, key: lineKey, style: Jb.t(13, c: Jb.sub))),
          ]),
        ),
        if (end != null) ...[const SizedBox(width: 10), end],
      ]);

  /// «4 دقايق» in a round blue badge
  Widget _minutes(int? m) => m == null
      ? const SizedBox.shrink()
      : Container(
          key: const ValueKey('jb-eta'),
          width: 58,
          height: 58,
          alignment: Alignment.center,
          decoration: const BoxDecoration(color: Jb.blueBg, shape: BoxShape.circle),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('$m', style: Jb.t(20, w: FontWeight.w900, c: Jb.blue, h: 1.1)),
            Text(tr('دقيقة', 'min'), style: Jb.t(10.5, w: FontWeight.w800, c: Jb.blue, h: 1.1)),
          ]),
        );

  static String _inMinutes(int m) => m <= 1 ? tr('دقيقة', '1 minute') : (m == 2 ? tr('دقيقتين', '2 minutes') : (m <= 10 ? tr('$m دقايق', '$m minutes') : tr('$m دقيقة', '$m minutes')));

  /// «كاش · تقريبًا 79 د.ل» on a cash order: what he pays the captain at the door
  Widget _cashChip(JibliOrder o) => JbChip(
      key: const ValueKey('jb-cash-chip'),
      o.cashExact ? tr('كاش · ${Jb.money(o.cashTotal, _cur)}', 'Cash · ${Jb.money(o.cashTotal, _cur)}') : tr('كاش · تقريبًا ${Jb.money(o.cashTotal, _cur)}', 'Cash · about ${Jb.money(o.cashTotal, _cur)}'),
      tone: JbTone.green,
      icon: Icons.payments_rounded);

  /// «تدفع كاش عند الباب ........ 79 د.ل»
  Widget _cashLine(JibliOrder o, {bool total = false}) => JbKv(
      tr('تدفع كاش عند الباب', 'Cash at the door'),
      Jb.money(o.cashTotal, _cur),
      hint: o.cashExact ? tr('(بالضبط)', '(exact)') : tr('(تقريبًا)', '(about)'),
      total: total,
      size: 13.5,
      valueColor: total ? Jb.green : null,
      valueKey: const ValueKey('jb-to-collect'));

  (Widget, List<Widget>, Widget?, double) _searching(JibliOrder o) {
    final left = _deadline == null ? null : math.max(0, _deadline!.difference(DateTime.now()).inSeconds);
    final total = o.searchUntil != null && o.createdAt != null ? math.max(60, o.searchUntil!.difference(o.createdAt!).inSeconds) : 300;
    final minutes = (total / 60).round();
    final rings = JibliTrack.rings(o);
    final ring = JibliTrack.ring(o, DateTime.now());
    return (
      _head(
        o.statusLabel.isNotEmpty ? o.statusLabel : tr('ندوّروا على كابتن قريب من ${o.placeName}…', 'Looking for a captain near ${o.placeName}…'),
        // with the store flow the server says who collects; before it the store saw nothing until the captain came
        line: o.storeFlow && o.shopLine.isNotEmpty
            ? o.shopLine
            : tr('الطلب يمشي للكباتن أول. المحل ما يشوف شي لين يجيه الكابتن.', 'The order goes to captains first. The store sees nothing until the captain arrives.'),
        end: left == null ? null : CountdownRing(key: const ValueKey('jb-countdown'), left: left, total: total, size: 62),
      ),
      [
        ..._goodsBy(o),
        ..._storeBox(o, line: false, gapAfter: true),
        Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text(tr('نوسّعوا البحث:', 'Widening the search:'), style: Jb.t(12.5, w: FontWeight.w800, c: Jb.sub)),
          for (var i = 0; i < rings.length; i++)
            JbChip(key: ValueKey('jb-ring-$i'), tr('${IcStyle.money(rings[i])} كم', '${IcStyle.money(rings[i])} km'), tone: i == ring ? JbTone.blue : (i < ring ? JbTone.green : JbTone.grey)),
        ]),
        const SizedBox(height: 10),
        Wrap(spacing: 6, runSpacing: 6, children: [
          if (o.isCash) _cashChip(o) else JbChip(tr('حجزنا ${Jb.money(o.money.held, _cur)}', 'Held ${Jb.money(o.money.held, _cur)}'), icon: Icons.lock_rounded),
        ]),
        const SizedBox(height: 10),
        JbNote(o.isCash
            ? tr('لو ما قبلش حد في $minutes دقايق، الطلب يتلغى بروحه. كاش: ما انحجز شي من محفظتك.', 'If nobody accepts in $minutes minutes, the order ends by itself. Cash: nothing was held from your wallet.')
            : tr('لو ما قبلش حد في $minutes دقايق، الطلب يتلغى بروحه والـ${IcStyle.money(o.money.held)} ترجعلك كاملة.',
                'If nobody accepts in $minutes minutes, the order ends by itself and ${IcStyle.money(o.money.held)} comes back in full.')),
        const SizedBox(height: 12),
        ..._additions(o),
        _basketSummary(o),
      ],
      o.canCancel ? JbButton(key: const ValueKey('jb-cancel'), text: tr('ألغي الطلب · مجاني', 'Cancel the order · free'), style: JbButtonStyle.plain, onTap: _cancel) : null,
      .5,
    );
  }

  (Widget, List<Widget>, Widget?, double) _toStore(JibliOrder o) {
    final name = o.captain?.name ?? '';
    final eta = _eta(o);
    return (
      _head(tr('الكابتن $name قبل طلبك', 'Captain $name accepted your order'),
          line: eta == null ? tr('في الطريق لـ${o.placeName}', 'On the way to ${o.placeName}') : tr('في الطريق لـ${o.placeName} · يوصلها في ${_inMinutes(eta)}', 'On the way to ${o.placeName} · there in ${_inMinutes(eta)}'),
          end: _minutes(eta)),
      [
        ..._goodsBy(o),
        _steps(o),
        ..._storeBox(o),
        const SizedBox(height: 10),
        _captainCard(o),
        const SizedBox(height: 8),
        if (o.isCash) _cashLine(o) else JbKv(tr('محجوز من محفظتك', 'Held from your wallet'), Jb.money(o.money.held, _cur), size: 13),
        Text(tr('تقدر تكلمه وتبعتله صور من المحادثة', 'You can talk to him and send photos in the chat'), style: Jb.t(12.5, c: Jb.sub)),
        const SizedBox(height: 12),
        ..._additions(o),
        _basketSummary(o),
      ],
      _supportButton(o),
      .5,
    );
  }

  (Widget, List<Widget>, Widget?, double) _shopping(JibliOrder o) {
    final asks = o.openAsks;
    final counted = o.counted;
    // the server's count when it gives one
    final of = o.foundOf > 0 ? o.foundOf : counted.length;
    final done = o.foundOf > 0 ? o.foundDone : counted.where((i) => i.state == 'found' || i.state == 'missing').length;
    // with the store flow the title is the server's own label («يستلم أغراضك» where the store prepares, «يجمع
    // القائمة» where the captain collects) and who collects is its `shop_line`, said once under it (not again in
    // the tiles' box). An order without the store flow reads as it always did.
    final flow = o.storeFlow && o.statusLabel.isNotEmpty;
    final who = o.storeFlow && o.shopLine.isNotEmpty;
    return (
      _head(flow ? o.statusLabel : tr('الكابتن في المحل يجمع القائمة', 'The captain is collecting the list'),
          line: who ? o.shopLine : (flow ? null : (o.statusLabel.isNotEmpty ? o.statusLabel : tr('في ${o.placeName}', 'At ${o.placeName}'))),
          lineKey: who ? const ValueKey('jb-shop-line') : null,
          end: _round2(done, of)),
      [
        ..._goodsBy(o),
        _steps(o),
        ..._storeBox(o, line: !who),
        const SizedBox(height: 10),
        for (final a in asks) ...[_askCard(o, a), const SizedBox(height: 10)],
        if (o.storeConfirmed != null) ...[
          JbNote(tr('${o.placeName} أكّد: ${Jb.money(o.storeConfirmed!, _cur)} بسعر تاكسيستا', '${o.placeName} confirmed ${Jb.money(o.storeConfirmed!, _cur)} at Taxista prices'),
              kind: JbNoteKind.ok, icon: Icons.check_circle_rounded),
          const SizedBox(height: 10),
        ],
        JbCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(tr('لقى $done من $of', 'Found $done of $of'), key: const ValueKey('jb-found'), style: Jb.t(15, w: FontWeight.w900))),
              JbChip(tr('مباشر', 'Live')),
            ]),
            const SizedBox(height: 8),
            SlimProgress(value: of == 0 ? 0 : (done / of).clamp(0.0, 1.0), height: 5),
            const SizedBox(height: 4),
            for (final i in o.items) _itemRow(o, i),
          ]),
        ),
        for (final r in o.receipts) ...[const SizedBox(height: 10), _receiptCard(r)],
        const SizedBox(height: 10),
        _captainCard(o),
        const SizedBox(height: 10),
        _spentBox(o),
      ],
      _supportButton(o),
      .62,
    );
  }

  /// «2/4» while he shops
  Widget _round2(int done, int of) => of == 0 ? const SizedBox.shrink() : CountdownRing(left: of - done, total: of, size: 58, label: '$done/$of');

  (Widget, List<Widget>, Widget?, double) _toRider(JibliOrder o, bool door) {
    final name = o.captain?.name ?? '';
    final pay = o.money.spentTotal + o.money.fare;
    final back = math.max(0, o.money.held - pay);
    final eta = door ? null : _eta(o);
    return (
      door
          ? _head(tr('الكابتن عند الباب', 'The captain is at your door'), line: tr('اطلع استلم أغراضك', 'Go out and get your things'), key: const ValueKey('jb-status'), end: const Icon(Icons.waving_hand_rounded, color: Jb.blue, size: 34))
          : _head(tr('الكابتن $name جاي لعندك بأغراضك', 'Captain $name is bringing your things'),
              line: eta == null ? null : tr('يوصل في ${_inMinutes(eta)}', 'Arrives in ${_inMinutes(eta)}'), end: _minutes(eta)),
      [
        ..._goodsBy(o),
        _steps(o),
        ..._storeBox(o, door: door),
        const SizedBox(height: 10),
        if (o.deliveryCode.isNotEmpty) ...[
          JbHero(
            child: Column(children: [
              Text(door ? tr('عطيه الكود', 'Give him the code') : tr('كود التسليم', 'Delivery code'), style: Jb.t(13, c: Colors.white.withValues(alpha: .85))),
              const SizedBox(height: 8),
              JbCode(o.deliveryCode, key: const ValueKey('jb-delivery-code'), dark: true),
              const SizedBox(height: 8),
              Text(tr('عطيه للكابتن لما تستلم أغراضك. من غير الكود ما يقدرش يسلّم.', 'Give it to the captain when you get your things. Without it he cannot hand over.'),
                  textAlign: TextAlign.center, style: Jb.t(12, c: Colors.white.withValues(alpha: .85))),
            ]),
          ),
          const SizedBox(height: 10),
        ],
        if (o.isCash) ...[
          _cashLine(o, total: true),
          Text(door ? tr('جهّز كاش للكابتن. ما يتخصمش شي من محفظتك.', 'Have cash ready for the captain. Nothing comes off your wallet.') : tr('جهّز المبلغ كاش للكابتن. ما يتخصمش شي من محفظتك.', 'Have it ready in cash for the captain. Nothing comes off your wallet.'),
              style: Jb.t(12, c: Jb.sub)),
        ] else ...[
          JbKv(o.goodsBy != null ? tr('أجرة الكابتن من محفظتك', 'The captain\'s fare, from your wallet') : tr('تدفع تقريبًا', 'You pay, about'), Jb.money(pay, _cur), size: 13.5),
          if (back > 0 || o.goodsBy == null) JbKv(tr('يرجعلك من الحجز', 'Back from the hold'), Jb.money(back, _cur), valueColor: Jb.green, size: 13.5),
        ],
        const SizedBox(height: 8),
        _captainCard(o),
        for (final a in o.openAsks) ...[const SizedBox(height: 10), _askCard(o, a)],
      ],
      _supportButton(o),
      .55,
    );
  }

  (Widget, List<Widget>, Widget?, double) _delivered(JibliOrder o) {
    final m = o.money;
    final paid = m.paid ?? (m.spentTotal + m.fare);
    final back = m.returned ?? math.max(0, m.held - paid);
    final photos = [for (final r in o.receipts) if (r.photo.isNotEmpty) r];
    return (
      _head(tr('وصلت أغراضك ✓', 'Your things arrived ✓'), line: tr('جيب لي · الكابتن ${o.captain?.name ?? ''}', 'Bring me · captain ${o.captain?.name ?? ''}'), key: null),
      [
        JbCard(
          child: Column(children: [
            if (o.goodsBy != null) JbKv(tr('الأغراض · حاسبت المحل بنفسك', 'Goods · you paid the shop'), Jb.two(o.goodsBy!.amount)),
            if (m.spentStore > 0) JbKv(tr('${o.placeName} (سعر تاكسيستا)', '${o.placeName} (Taxista price)'), Jb.two(m.spentStore)),
            for (final r in o.receipts) JbKv(tr('${r.storeName.isEmpty ? 'محل قريب' : r.storeName} · بالإيصال', '${r.storeName.isEmpty ? 'A shop near' : r.storeName} · receipt'), Jb.two(r.amount)),
            JbKv(m.km == null ? tr('توصيل', 'Delivery') : tr('توصيل · ${IcStyle.money(m.km!)} كم', 'Delivery · ${IcStyle.money(m.km!)} km'), Jb.two(m.delivery)),
            if (m.feeSplit) ...[
              JbKv(tr('خدمة الكابتن', 'Captain\'s fee'), Jb.two(m.feeBase!)),
              JbKv(JibliStoreWords.extra, Jb.two(m.shopExtra!), valueKey: const ValueKey('jb-shop-extra')),
            ] else
              JbKv(tr('خدمة الكابتن', 'Captain\'s fee'), Jb.two(m.serviceFee)),
            JbKv(o.isCash ? tr('دفعت كاش', 'You paid in cash') : tr('دفعت', 'You paid'), Jb.money(o.isCash ? (m.paid ?? o.cashTotal) : paid, _cur),
                total: true, valueColor: Jb.ink, valueKey: const ValueKey('jb-paid')),
          ]),
        ),
        if ((o.missing?.finished ?? const []).isNotEmpty) ...[
          const SizedBox(height: 10),
          JbCard(key: const ValueKey('jb-cases'), flat: true, border: Border.all(color: Jb.line), child: JibliCaseLines(order: o)),
        ],
        const SizedBox(height: 10),
        if (o.isCash)
          JbNote(tr('دفعت للكابتن كاش. ما تحرّك شي من محفظتك.', 'You paid the captain in cash. Nothing moved in your wallet.'), kind: JbNoteKind.ok)
        else
          JbNote(tr('كان محجوز ${Jb.two(m.held)} · رجعلك ${Jb.money(back, _cur)} للمحفظة', 'Held ${Jb.two(m.held)} · ${Jb.money(back, _cur)} back to your wallet'), kind: JbNoteKind.ok),
        if (photos.isNotEmpty) ...[
          const SizedBox(height: 10),
          JbCard(
            onTap: () => _photos(photos),
            child: Row(children: [
              const Icon(Icons.receipt_long_rounded, color: Jb.blue),
              const SizedBox(width: 8),
              Expanded(child: Text(tr('الإيصال والصور', 'Receipts and photos'), style: Jb.t(14, w: FontWeight.w900))),
              JbChip('${photos.length}'),
            ]),
          ),
        ],
        const SizedBox(height: 10),
        JbCard(
          child: Column(children: [
            Text(_rated ? tr('شكرًا! وصلنا تقييمك 🙂', 'Thanks! We got your rating 🙂') : tr('قيّم الكابتن ${o.captain?.name ?? ''}', 'Rate captain ${o.captain?.name ?? ''}'),
                style: Jb.t(15, w: FontWeight.w900)),
            const SizedBox(height: 6),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (var s = 1; s <= 5; s++)
                  InkWell(
                    key: ValueKey('jb-star-$s'),
                    onTap: _rated || _rating ? null : () => setState(() => _stars = s),
                    customBorder: const CircleBorder(),
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Icon(s <= _stars ? Icons.star_rounded : Icons.star_outline_rounded, size: 38, color: const Color(0xffFAC500)),
                    ),
                  ),
              ]),
            ),
            if (!_rated) ...[
              Text(tr('غيّر النجوم لو تبي، وبعدها ابعت', 'Change the stars if you like, then send'), style: Jb.t(12, c: Jb.sub)),
              const SizedBox(height: 10),
              JbButton(key: const ValueKey('jb-rate-send'), text: tr('إرسال التقييم', 'Send rating'), busy: _rating, onTap: _rate),
            ],
          ]),
        ),
        const SizedBox(height: 10),
        JbButton(key: const ValueKey('jb-again'), text: tr('اطلبه مرة ثانية', 'Order it again'), icon: Icons.repeat_rounded, style: JbButtonStyle.outline, busy: _reordering, onTap: _reorder),
        const SizedBox(height: 4),
        _supportLink(o),
      ],
      JbButton(key: const ValueKey('jb-home'), text: tr('رجوع للرئيسية', 'Back to home'), style: _rated ? JbButtonStyle.filled : JbButtonStyle.plain, onTap: _home),
      .62,
    );
  }

  (Widget, List<Widget>, Widget?, double) _expired(JibliOrder o) => (
        _head(tr('ما لقيناش كابتن متاح توّا', 'No captain is free right now'),
            line: o.isCash
                ? tr('الطلب تلغى بروحه. سلتك محفوظة: جرّب تاني بلمسة.', 'The order ended by itself. Your basket is saved: try again with one tap.')
                : tr('الطلب تلغى بروحه، ورجعنالك ${Jb.money(o.money.held, _cur)} كاملة. سلتك محفوظة: جرّب تاني بلمسة.', 'The order ended by itself and ${Jb.money(o.money.held, _cur)} came back in full. Your basket is saved: try again with one tap.')),
        [
          JbNote(tr('ما عليك حتى رسوم. نفس السلة ونفس المكان، وما نحجزوا من جديد إلا لما تضغط «جرّب تاني».', 'No fee at all. Same basket, same place; nothing is held again until you tap «Try again».'),
              kind: JbNoteKind.ok, icon: Icons.account_balance_wallet_rounded),
          const SizedBox(height: 12),
          _basketSummary(o),
        ],
        Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          JbButton(key: const ValueKey('jb-retry'), text: tr('جرّب تاني', 'Try again'), icon: Icons.refresh_rounded, busy: _retrying, onTap: _retry),
          const SizedBox(height: 8),
          JbButton(key: const ValueKey('jb-keep'), text: tr('خلّي السلة محفوظة', 'Keep the basket saved'), style: JbButtonStyle.plain, onTap: _back),
        ]),
        .45,
      );

  (Widget, List<Widget>, Widget?, double) _cancelled(JibliOrder o) {
    final before = !o.accepted;
    final title = o.status == 'refused' ? tr('رفضت استلام الطلب', 'You refused the order') : tr('الطلب تلغى', 'The order was cancelled');
    // «ألغي الطلب كامل» for a missing item (§13.5): his own cancel, allowed after a captain accepted, the whole hold back
    final missed = o.cancelReason == 'missing_item';
    final lost = o.missing?.cancelledCase;
    // the case's own words: which item («… مش موجودة») and what happened («لغيت الطلب.»)
    final lostTitle = lost?.title ?? '', lostLine = lost?.line ?? '';
    // a cancelled order holds nothing any more (`held` 0) and has no bill: the amount is said only when the server gives one
    final back = o.money.returned ?? o.money.held;
    return (
      _head(title, key: null),
      [
        if (missed)
          // the header already says «الطلب تلغى»: the card says which item, and what he chose
          JbCard(
            child: Row(children: [
              Container(
                width: 38,
                height: 38,
                decoration: const BoxDecoration(color: Jb.redBg, shape: BoxShape.circle),
                child: const Icon(Icons.close_rounded, color: Jb.red, size: 20),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(lostTitle.isEmpty ? (o.statusLabel.isEmpty ? title : o.statusLabel) : lostTitle, key: const ValueKey('jb-status'), style: Jb.t(15.5, w: FontWeight.w900, h: 1.4)),
                  Text(lostLine.isEmpty ? tr('لغيت الطلب بسبب صنف ناقص.', 'You cancelled the order for a missing item.') : lostLine, key: const ValueKey('jb-missed-line'), style: Jb.t(13, c: Jb.sub)),
                ]),
              ),
            ]),
          )
        else
          JbCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(o.statusLabel.isEmpty ? tr('الطلب تلغى', 'The order was cancelled') : o.statusLabel, key: const ValueKey('jb-status'), style: Jb.t(16, w: FontWeight.w900)),
              if (o.cancelReason.isNotEmpty) Text(o.cancelReason, style: Jb.t(13, c: Jb.sub)),
            ]),
          ),
        const SizedBox(height: 10),
        if (o.status == 'refused')
          JbNote(
              key: const ValueKey('jb-refused-note'),
              tr('أجرة الكابتن (${Jb.money(o.money.fare, _cur)}) تتحسب عليك وتندفع مع أول مشوار كاش، والكاش في جيب لي توقف عليك. لو فيه غلط كلّم الدعم.',
                  'The captain\'s fare (${Jb.money(o.money.fare, _cur)}) is a debt paid with your next cash ride, and cash here is closed for you. Talk to support if this is wrong.'),
              kind: JbNoteKind.warn)
        else if ((before || missed) && o.isCash)
          JbNote(tr('ما انحجز شي من محفظتك.', 'Nothing was held from your wallet.'), kind: JbNoteKind.ok)
        else if (missed)
          JbNote(
              key: const ValueKey('jb-money-back'),
              back > 0
                  ? tr('رجعتلك ${Jb.money(back, _cur)} كاملة للمحفظة.', '${Jb.money(back, _cur)} came back to your wallet in full.')
                  : tr('رجعتلك فلوسك كاملة للمحفظة.', 'Your money came back to your wallet in full.'),
              kind: JbNoteKind.ok)
        else if (before)
          JbNote(tr('رجعنالك ${Jb.money(o.money.held, _cur)} كاملة للمحفظة.', '${Jb.money(o.money.held, _cur)} came back to your wallet in full.'), kind: JbNoteKind.ok)
        else
          JbNote(tr('الحساب يتسكّر عن طريق الدعم. لو عندك سؤال كلّمنا.', 'Support settles the account. Talk to us if you have a question.')),
        const SizedBox(height: 10),
        if (!before) _supportLink(o),
        if (before) _basketSummary(o),
      ],
      o.canRetry
          ? JbButton(key: const ValueKey('jb-retry'), text: tr('جرّب تاني', 'Try again'), icon: Icons.refresh_rounded, busy: _retrying, onTap: _retry)
          : JbButton(key: const ValueKey('jb-home'), text: tr('رجوع للرئيسية', 'Back to home'), style: JbButtonStyle.plain, onTap: _home),
      .5,
    );
  }

  // ---------------------------------------------------------------- pieces

  Widget _steps(JibliOrder o) {
    final steps = o.steps.isNotEmpty
        ? [for (final s in o.steps) (s.label, s.state)]
        : [(tr('للمحل', 'To the store'), 'now'), (tr('في المحل', 'In the store'), 'next'), (tr('لعندك', 'To you'), 'next')];
    return JbSteps(steps: steps);
  }

  Widget _captainCard(JibliOrder o) {
    final c = o.captain;
    return JbCard(
      flat: true,
      border: Border.all(color: Jb.line),
      padding: const EdgeInsets.all(11),
      child: Row(children: [
        Stack(children: [
          JbPhoto(url: c?.photo ?? '', size: 46, radius: 23, emoji: '🧑‍✈️', background: const Color(0xffE4E9F2)),
          PositionedDirectional(
            end: 1,
            bottom: 1,
            child: Container(width: 11, height: 11, decoration: BoxDecoration(color: const Color(0xff22C55E), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2))),
          ),
        ]),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(child: Text(tr('الكابتن ${c?.name ?? ''}', 'Captain ${c?.name ?? ''}'), maxLines: 1, overflow: TextOverflow.ellipsis, style: Jb.t(15.5, w: FontWeight.w900))),
              if (c?.rating != null) ...[
                const SizedBox(width: 6),
                const Icon(Icons.star_rounded, size: 14, color: Color(0xffFAC500)),
                Text(IcStyle.money(c!.rating!), style: Jb.t(12, c: Jb.sub)),
              ],
            ]),
            Text([c?.car ?? '', c?.plate ?? ''].where((e) => e.isNotEmpty).join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: Jb.t(12, c: Jb.sub)),
          ]),
        ),
        _round(const ValueKey('jb-chat'), Icons.chat_bubble_rounded, Jb.blueBg, Jb.blue, tr('محادثة', 'Chat'), () => JibliOrderPage.openChat(context, o)),
        const SizedBox(width: 8),
        _round(const ValueKey('jb-call'), Icons.call_rounded, Jb.call, Colors.white, tr('اتصل', 'Call'), _calling ? null : _call),
      ]),
    );
  }

  Widget _round(Key key, IconData icon, Color bg, Color fg, String label, VoidCallback? onTap) => Semantics(
        button: true,
        label: label,
        child: Material(
          color: bg,
          shape: const CircleBorder(),
          child: InkWell(key: key, customBorder: const CircleBorder(), onTap: onTap, child: SizedBox.square(dimension: 40, child: Icon(icon, color: fg, size: 20))),
        ),
      );

  /// the bottom of every screen after a captain accepted: why there is no cancel, and support
  Widget _supportButton(JibliOrder o) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(o.cancelHint.isNotEmpty ? o.cancelHint : tr('الكابتن قبل طلبك. لو فيه مشكلة كلّم الدعم.', 'The captain accepted. If there is a problem, talk to support.'),
            textAlign: TextAlign.center, style: Jb.t(11.5, c: Jb.sub)),
        const SizedBox(height: 6),
        JbButton(key: const ValueKey('jb-support'), text: tr('تواصل مع الدعم', 'Contact support'), icon: Icons.support_agent_rounded, style: JbButtonStyle.plain, height: 48, busy: _supporting, onTap: _support),
      ]);

  Widget _supportLink(JibliOrder o) => Center(
        child: TextButton.icon(
          key: const ValueKey('jb-support'),
          onPressed: _supporting ? null : _support,
          icon: const Icon(Icons.support_agent_rounded, size: 18, color: Jb.blue),
          label: Text(tr('فيه مشكلة في الطلب؟ تواصل مع الدعم', 'A problem with the order? Contact support'), style: Jb.t(13, w: FontWeight.w900, c: Jb.blue)),
        ),
      );

  /// «الكابتن زاد صنف: تونة ×3 · فوق المحجوز بـ 3 د.ل» with «موافق» and «لا»
  Widget _askCard(JibliOrder o, JibliAsk a) {
    final item = o.itemOf(a.itemId);
    final replaced = item?.replacesItemId != null ? o.itemOf(item!.replacesItemId) : null;
    final title = a.kind == 'raise'
        ? tr('الكابتن يطلب زيادة ${Jb.money(a.amount, _cur)} للبضاعة', 'The captain asks ${Jb.money(a.amount, _cur)} more for the goods')
        : replaced != null
            ? tr('بديل: ${item!.name}${item.qty > 1 ? ' ×${item.qty}' : ''} بدل ${replaced.name}', 'Swap: ${item.name}${item.qty > 1 ? ' ×${item.qty}' : ''} for ${replaced.name}')
            : tr('الكابتن زاد صنف: ${item?.name ?? a.note}${(item?.qty ?? 1) > 1 ? ' ×${item!.qty}' : ''}', 'The captain added: ${item?.name ?? a.note}${(item?.qty ?? 1) > 1 ? ' ×${item!.qty}' : ''}');
    final line = a.kind == 'raise'
        ? (a.note.isEmpty ? tr('الأسعار زادت على التقدير', 'Prices came above the estimate') : '«${a.note}»')
        : o.isCash
            ? tr('تقريبًا ${Jb.money(item?.estimate ?? a.amount, _cur)} · فوق اللي وافقت عليه بـ ${Jb.money(a.amount, _cur)}',
                'About ${Jb.money(item?.estimate ?? a.amount, _cur)} · ${Jb.money(a.amount, _cur)} over what you agreed')
            : tr('تقريبًا ${Jb.money(item?.estimate ?? a.amount, _cur)} · هذا فوق المحجوز بـ ${Jb.money(a.amount, _cur)}',
                'About ${Jb.money(item?.estimate ?? a.amount, _cur)} · ${Jb.money(a.amount, _cur)} over the hold');
    final busy = _askBusy == a.id;
    return JbHero(
      key: ValueKey('jb-ask-${a.id}'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          if (item != null && item.photo.isNotEmpty)
            JbPhoto(url: item.photo, size: 40, radius: 12, background: Colors.white.withValues(alpha: .15))
          else
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: .15), borderRadius: BorderRadius.circular(12)),
              child: Text(a.kind == 'raise' ? '💸' : '🛒', style: const TextStyle(fontSize: 20)),
            ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: Jb.t(15, w: FontWeight.w900, c: Colors.white)),
              Text(line, style: Jb.t(12, c: Colors.white.withValues(alpha: .85))),
            ]),
          ),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: _heroButton(ValueKey('jb-approve-${a.id}'), busy ? null : () => _answer(a, true), Icons.check_rounded,
                o.isCash ? tr('موافق · +${Jb.money(a.amount, _cur)} كاش', 'OK · +${Jb.money(a.amount, _cur)} cash') : tr('موافق · نزيدوا ${Jb.money(a.amount, _cur)}', 'OK · add ${Jb.money(a.amount, _cur)}'), true),
          ),
          const SizedBox(width: 8),
          SizedBox(width: 96, child: _heroButton(ValueKey('jb-decline-${a.id}'), busy ? null : () => _answer(a, false), Icons.close_rounded, tr('لا', 'No'), false)),
        ]),
        const SizedBox(height: 8),
        Text(
            o.isCash
                ? tr('بعد الموافقة: تدفع كاش تقريبًا ${Jb.money(o.cashTotal + a.amount, _cur)} (حد البضاعة ${IcStyle.money(o.money.goodsCap)})',
                    'After OK: about ${Jb.money(o.cashTotal + a.amount, _cur)} in cash (goods limit ${IcStyle.money(o.money.goodsCap)})')
                : tr('بعد الموافقة: محجوز ${Jb.money(o.money.held + a.amount, _cur)} (حد البضاعة ${IcStyle.money(o.money.goodsCap)})',
                    'After OK: ${Jb.money(o.money.held + a.amount, _cur)} held (goods limit ${IcStyle.money(o.money.goodsCap)})'),
            style: Jb.t(11.5, c: Colors.white.withValues(alpha: .85))),
      ]),
    );
  }

  Widget _heroButton(Key key, VoidCallback? onTap, IconData icon, String text, bool main) => Material(
        color: main ? Colors.white : Colors.white.withValues(alpha: .14),
        borderRadius: BorderRadius.circular(13),
        child: InkWell(
          key: key,
          onTap: onTap,
          borderRadius: BorderRadius.circular(13),
          child: SizedBox(
            height: 44,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (onTap == null)
                PulseDot(size: 16, color: main ? Jb.navy2 : Colors.white)
              else
                Icon(icon, size: 18, color: main ? Jb.navy2 : Colors.white),
              const SizedBox(width: 6),
              Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: Jb.t(14, w: FontWeight.w900, c: main ? Jb.navy2 : Colors.white))),
            ]),
          ),
        ),
      );

  /// one item with what the captain did with it
  Widget _itemRow(JibliOrder o, JibliItem i) {
    if (i.approval == 'declined') return const SizedBox.shrink();
    final swappedAway = i.state == 'replaced';
    // a missing item's case (§13.5): it waits for him, or it left the order
    final kase = o.missing?.ofItem(i.id);
    // it left the order for good: struck out, as the simulator's list
    final gone = !swappedAway && kase != null && kase.removed;
    final (box, chip, tone) = switch (i) {
      _ when swappedAway => (_Box.none, tr('تبدّل', 'Swapped'), JbTone.grey),
      _ when kase != null && !kase.done => (_Box.wait, tr('يستنى ردّك', 'Waiting for your answer'), JbTone.amber),
      _ when kase != null && kase.removed => (_Box.no, tr('تشال', 'Removed'), JbTone.red),
      _ when i.approval == 'asked' => (_Box.wait, tr('يستنى موافقتك', 'Waiting for you'), JbTone.amber),
      _ when i.state == 'found' => (_Box.ok, tr('لقاه', 'Found'), JbTone.green),
      _ when i.state == 'missing' => (_Box.no, tr('مافيش', 'Missing'), JbTone.red),
      _ when i.source == 'near' && o.mode == 'store' => (_Box.none, tr('من محل قريب', 'From a shop near'), JbTone.grey),
      _ => (_Box.wait, tr('يدوّر', 'Looking'), JbTone.amber),
    };
    final extra = [
      if (i.replacesItemId != null) tr('بديل', 'swap'),
      if (i.addedBy == 'captain' && i.replacesItemId == null) tr('زيادة', 'extra'),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xffEEF1F6)))),
      child: Row(children: [
        _check(box),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            '${i.name}${i.qty > 1 ? ' ×${i.qty}' : ''}${extra.isEmpty ? '' : ' (${extra.join('، ')})'}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Jb.t(13, w: FontWeight.w900, c: swappedAway ? Jb.grey : (gone ? Jb.sub : Jb.ink)).copyWith(decoration: swappedAway || gone ? TextDecoration.lineThrough : null),
          ),
        ),
        const SizedBox(width: 6),
        JbChip(chip, tone: tone),
      ]),
    );
  }

  Widget _check(_Box b) {
    final (bg, border, icon, color) = switch (b) {
      _Box.ok => (Jb.green, Jb.green, Icons.check_rounded, Colors.white),
      _Box.wait => (Jb.amberBg, Jb.amber, Icons.hourglass_top_rounded, Jb.amber),
      _Box.no => (Jb.redBg, Jb.red, Icons.close_rounded, Jb.red),
      _Box.none => (Colors.white, const Color(0xffC5CEDD), null, Colors.white),
    };
    return Container(
      width: 26,
      height: 26,
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8), border: Border.all(color: border, width: 2)),
      child: icon == null ? null : Icon(icon, size: 15, color: color),
    );
  }

  Widget _receiptCard(JibliReceipt r) => JbCard(
        key: ValueKey('jb-receipt-${r.id}'),
        padding: const EdgeInsets.all(11),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.receipt_long_rounded, color: Jb.blue, size: 22),
            const SizedBox(width: 6),
            Expanded(child: Text(tr('إيصال من ${r.storeName.isEmpty ? 'محل قريب' : r.storeName}', 'Receipt from ${r.storeName.isEmpty ? 'a shop near' : r.storeName}'), style: Jb.t(14.5, w: FontWeight.w900))),
            JbChip(tr('من جيب الكابتن', 'Captain paid'), tone: JbTone.amber),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            InkWell(onTap: r.photo.isEmpty ? null : () => _photos([r]), child: JbPhoto(url: r.photo, size: 84, emoji: '🧾', background: const Color(0xff3A3F4B), radius: 12)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('المبلغ في الإيصال', 'Amount on the receipt'), style: Jb.t(12.5, c: Jb.sub)),
                Text(Jb.money(r.amount, _cur), style: Jb.t(24, w: FontWeight.w900, h: 1.3)),
                Text(tr('ترجعله من حجزك بالضبط لما تستلم. ما فيش زيادة عليه.', 'Paid back from your hold exactly when you receive. Nothing added.'), style: Jb.t(11.5, c: Jb.sub)),
              ]),
            ),
          ]),
        ]),
      );

  Widget _spentBox(JibliOrder o) {
    final m = o.money;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(color: Jb.box, borderRadius: BorderRadius.circular(16)),
      child: Column(children: [
        if (o.mode == 'store') JbKv(tr('من ${o.placeName}', 'From ${o.placeName}'), o.storeConfirmed == null ? tr('لما يأكّد المحل', 'when the store confirms') : Jb.two(m.spentStore), size: 13),
        if (o.goodsBy != null)
          JbKv(tr('الأغراض · بينك وبين المحل', 'Goods · you and the shop'), Jb.two(o.goodsBy!.amount), size: 13)
        else if (m.spentReceipts > 0 || o.items.any((i) => i.source == 'near')) JbKv(tr('بالإيصال (محل قريب)', 'By receipt (shop near)'), m.spentReceipts > 0 ? Jb.two(m.spentReceipts) : tr('بعد الإيصال', 'after the receipt'), size: 13),
        if (o.isCash) _cashLine(o, total: true) else JbKv(tr('محجوز', 'Held'), Jb.money(m.held, _cur), total: true, valueColor: Jb.ink),
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
              o.goodsBy != null
                  ? tr('هنا أجرة الكابتن بس.', 'Here only the captain\'s fare.')
                  : o.isCash
                  ? tr('كاش: تدفع للكابتن عند الباب بس اللي جابه + التوصيل.', 'Cash: at the door you pay only what he brought + delivery.')
                  : tr('تدفع بس اللي يجيبه، والباقي يرجعلك.', 'You pay only what he brings; the rest comes back.'),
              style: Jb.t(11.5, c: Jb.sub)),
        ),
      ]),
    );
  }

  /// the basket, short, while nobody shops yet
  Widget _basketSummary(JibliOrder o) {
    final items = o.counted;
    if (items.isEmpty) return const SizedBox.shrink();
    return JbCard(
      flat: true,
      border: Border.all(color: Jb.line),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(tr('سلتك · ${JibliAddWords.count(items.length)}', 'Your basket · ${items.length} items'), style: Jb.t(14, w: FontWeight.w900))),
          Text(tr('تقريبًا ${Jb.money(o.money.goodsEstimate, _cur)}', 'about ${Jb.money(o.money.goodsEstimate, _cur)}'), style: Jb.t(13, w: FontWeight.w900, c: Jb.blue)),
        ]),
        const SizedBox(height: 4),
        for (final i in items.take(6))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 1.5),
            child: Row(children: [
              Expanded(
                child: Text('${i.name}${i.qty > 1 ? ' ×${i.qty}' : ''}${i.source == 'near' && o.mode == 'store' ? tr(' · من محل قريب', ' · shop near') : ''}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: Jb.t(12.5, c: Jb.ink)),
              ),
              Text(Jb.money(i.estimate, _cur), style: Jb.t(12, c: Jb.sub)),
            ]),
          ),
        if (items.length > 6) Text(tr('+ ${items.length - 6} أصناف ثانية', '+ ${items.length - 6} more'), style: Jb.t(12, c: Jb.sub)),
      ]),
    );
  }

  void _photos(List<JibliReceipt> list) => Navigator.of(context).push(MaterialPageRoute(
        fullscreenDialog: true,
        builder: (c) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: Text(tr('الإيصالات', 'Receipts'), style: Jb.t(16, w: FontWeight.w900, c: Colors.white))),
          body: PageView(children: [
            for (final r in list)
              InteractiveViewer(
                child: Center(child: JbPhoto(url: r.photo, width: double.infinity, height: double.infinity, emoji: '🧾', background: Colors.black, radius: 0)),
              ),
          ]),
        ),
      ));
}

enum _Box { ok, wait, no, none }
