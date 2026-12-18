import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../functions/calls/admin_call_controller.dart';
import '../functions/functions.dart' show getUserDetails;
import '../functions/live_activity.dart';
import '../functions/tr.dart';
import '../pages/chatPage/trip_chat_page.dart';
import '../pages/intercity/intercity_style.dart';
import '../pages/onTripPage/map_page.dart' show Maps;
import 'jibli_actions.dart';
import 'jibli_api.dart';
import 'jibli_live.dart';
import 'jibli_models.dart';
import 'jibli_ui.dart';

/// One «جيب لي» order, from «ندوّروا على كابتن…» to the receipt: the live steps (Firebase `jibli-orders/{id}`, a
/// push, or a slow poll re-read it), the captain's asks answered with one tap, the chat and the free call, the
/// delivery code, and the bill. Once a captain accepts there is NO cancel button: «تواصل مع الدعم» only.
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
  int? _askBusy;
  bool _cancelling = false;
  bool _retrying = false;
  bool _supporting = false;
  bool _calling = false;
  int _stars = 0;
  bool _rated = false;
  bool _synced = false;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    JibliLive.pokes.addListener(_poked);
    _listen();
    if (_o != null) _took(_o!);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    JibliLive.pokes.removeListener(_poked);
    _live?.cancel();
    _tick?.cancel();
    _poll?.cancel();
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
    if (o.status == 'searching') {
      _deadline = o.secondsLeft != null ? DateTime.now().add(Duration(seconds: o.secondsLeft!)) : o.searchUntil?.toLocal();
      _tick ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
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

  Future<void> _answer(JibliAsk a, bool yes) async {
    if (_askBusy != null) return;
    setState(() => _askBusy = a.id);
    final r = await JibliApi.instance.answerAsk(_id, a.id, yes);
    if (!mounted) return;
    setState(() => _askBusy = null);
    if (r.ok) {
      setState(() => _o = JibliOrder.of(r.data));
      _took(_o!);
      return;
    }
    if (r.code == 'low_balance') {
      await JibliShortSheet.show(context, answer: r, currency: _o?.money.currency ?? 'LYD', reduce: false);
    } else {
      JibliActions.say(context, r.message);
    }
    unawaited(_load());
  }

  Future<void> _cancel() async {
    final o = _o;
    if (o == null || _cancelling) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => Directionality(
        textDirection: appRtl ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          title: Text(tr('نلغوا الطلب؟', 'Cancel the order?'), style: Jb.t(17, w: FontWeight.w900)),
          content: Text(
              o.isCash
                  ? tr('ما قبلهش حتى كابتن توّا، فالإلغاء مجاني.', 'No captain took it yet: it is free.')
                  : tr('ما قبلهش حتى كابتن توّا، فالإلغاء مجاني وترجعلك ${Jb.money(o.money.held, o.money.currency)} كاملة.', 'No captain took it yet: it is free and ${Jb.money(o.money.held, o.money.currency)} comes back in full.'),
              style: Jb.t(14, c: Jb.sub)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('لا، خليه', 'No, keep it'), style: Jb.t(14, w: FontWeight.w900, c: Jb.blue))),
            TextButton(key: const ValueKey('jb-cancel-yes'), onPressed: () => Navigator.pop(c, true), child: Text(tr('ألغيه', 'Cancel it'), style: Jb.t(14, w: FontWeight.w900, c: Jb.red))),
          ],
        ),
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _cancelling = true);
    final r = await JibliApi.instance.cancel(_id, tr('الزبون لغى قبل ما يقبل كابتن', 'Rider cancelled before acceptance'));
    if (!mounted) return;
    setState(() => _cancelling = false);
    if (r.ok) {
      setState(() => _o = JibliOrder.of(r.data));
      _took(_o!);
    } else {
      JibliActions.say(context, r.message);
      unawaited(_load());
    }
  }

  Future<void> _support() async {
    if (_supporting) return;
    setState(() => _supporting = true);
    await JibliActions.support(context, _id);
    if (mounted) setState(() => _supporting = false);
  }

  Future<void> _retry() async {
    final o = _o;
    if (o == null || _retrying) return;
    setState(() => _retrying = true);
    final a = await JibliApi.instance.retry(o.id, JibliActions.newKey());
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

  Future<void> _call() async {
    final o = _o;
    if (o == null || _calling) return;
    setState(() => _calling = true);
    final problem = await JibliOrderPage.callCaptain(o.requestId);
    if (!mounted) return;
    setState(() => _calling = false);
    if (problem != null) JibliActions.say(context, problem);
  }

  Future<void> _rate(int stars) async {
    final o = _o;
    if (o == null || _rated) return;
    setState(() => _stars = stars);
    final a = await JibliApi.instance.rate(o.requestId, stars);
    if (!mounted) return;
    if (a.ok) {
      setState(() => _rated = true);
      unawaited(JibliOrderPage.afterRated(o.requestId));
    } else {
      setState(() => _stars = 0);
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
        body: Center(
          child: _error == null
              ? const CircularProgressIndicator()
              : Padding(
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
    return switch (o.status) {
      'searching' => _searching(o),
      'to_store' => _toStore(o),
      'shopping' => _shopping(o),
      'to_rider' => _toRider(o),
      'delivered' => _delivered(o),
      'expired' => _expired(o),
      _ => _cancelled(o),
    };
  }

  String get _cur => _o?.money.currency ?? 'LYD';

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

  Widget _searching(JibliOrder o) {
    final left = _deadline == null ? null : math.max(0, _deadline!.difference(DateTime.now()).inSeconds);
    final total = o.searchUntil != null && o.createdAt != null ? math.max(60, o.searchUntil!.difference(o.createdAt!).inSeconds) : 300;
    final minutes = (total / 60).round();
    final mm = left == null ? '' : '${left ~/ 60}:${(left % 60).toString().padLeft(2, '0')}';
    return _MapFrame(
      title: tr('جيب لي · ${o.placeName}', 'Bring me · ${o.placeName}'),
      onBack: _back,
      searching: true,
      bottom: o.canCancel ? JbButton(key: const ValueKey('jb-cancel'), text: tr('ألغي الطلب (مجاني)', 'Cancel the order (free)'), style: JbButtonStyle.plain, busy: _cancelling, onTap: _cancel) : null,
      children: [
        Text(o.statusLabel.isNotEmpty ? o.statusLabel : tr('ندوّروا على كابتن قريب من ${o.placeName}…', 'Looking for a captain near ${o.placeName}…'),
            key: const ValueKey('jb-status'), style: Jb.t(18, w: FontWeight.w900)),
        Text(tr('الطلب يمشي للكباتن أول. المحل ما يشوفه إلا لما الكابتن يجيه.', 'The order goes to captains first. The store sees it only when the captain arrives.'),
            style: Jb.t(13, c: Jb.sub)),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(minHeight: 5, value: left == null ? null : (1 - left / total).clamp(0.02, 1.0), backgroundColor: const Color(0xffE6ECF5), color: Jb.blue),
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 6, runSpacing: 6, children: [
          if (o.isCash) _cashChip(o) else JbChip(tr('حجزنا ${Jb.money(o.money.held, _cur)}', 'Held ${Jb.money(o.money.held, _cur)}'), icon: Icons.lock_rounded),
          if (mm.isNotEmpty) JbChip(left == 0 ? tr('لحظة…', 'A moment…') : mm, tone: JbTone.grey, icon: Icons.timer_outlined),
        ]),
        const SizedBox(height: 10),
        JbNote(o.isCash
            ? tr('لو ما قبلش حد في $minutes دقايق، الطلب يتلغى بروحه. كاش: ما انحجز شي من محفظتك.', 'If nobody accepts in $minutes minutes, the order ends by itself. Cash: nothing was held from your wallet.')
            : tr('لو ما قبلش حد في $minutes دقايق، الطلب يتلغى بروحه والـ${IcStyle.money(o.money.held)} ترجعلك كاملة.',
                'If nobody accepts in $minutes minutes, the order ends by itself and ${IcStyle.money(o.money.held)} comes back in full.')),
        const SizedBox(height: 12),
        _basketSummary(o),
      ],
    );
  }

  Widget _toStore(JibliOrder o) {
    final name = o.captain?.name ?? '';
    return _MapFrame(
      title: tr('جيب لي · ${o.placeName}', 'Bring me · ${o.placeName}'),
      onBack: _back,
      bottom: _supportButton(o),
      children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('الكابتن $name قبل طلبك ✓', 'Captain $name accepted your order ✓'), key: const ValueKey('jb-status'), style: Jb.t(18, w: FontWeight.w900)),
              Text(tr('في الطريق لـ${o.placeName}', 'On the way to ${o.placeName}'), style: Jb.t(13, c: Jb.sub)),
            ]),
          ),
          JbChip(tr('جيب لي', 'Bring me')),
        ]),
        const SizedBox(height: 8),
        _steps(o),
        const SizedBox(height: 10),
        _captainCard(o),
        const SizedBox(height: 8),
        if (o.isCash) _cashLine(o) else JbKv(tr('محجوز من محفظتك', 'Held from your wallet'), Jb.money(o.money.held, _cur), size: 13),
        Row(children: [
          Expanded(child: Text(tr('تقدر تكلمه وتبعتله صور من المحادثة', 'You can talk to him and send photos in the chat'), style: Jb.t(13, c: Jb.sub))),
          const Icon(Icons.chat_bubble_rounded, size: 18, color: Jb.blue),
        ]),
        const SizedBox(height: 12),
        _basketSummary(o),
      ],
    );
  }

  Widget _shopping(JibliOrder o) {
    final asks = o.openAsks;
    final counted = o.counted;
    // the server's count when it gives one
    final of = o.foundOf > 0 ? o.foundOf : counted.length;
    final done = o.foundOf > 0 ? o.foundDone : counted.where((i) => i.state == 'found' || i.state == 'missing').length;
    return JbPage(
      title: tr('طلبك من ${o.placeName}', 'Your order from ${o.placeName}'),
      subtitle: o.statusLabel.isNotEmpty ? o.statusLabel : tr('الكابتن في المحل يجمع القائمة', 'The captain is collecting the list'),
      onBack: _back,
      bottom: _supportButton(o),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(14, 12, 14, 16), children: [
          _steps(o),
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
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(minHeight: 5, value: of == 0 ? 0 : (done / of).clamp(0.0, 1.0), backgroundColor: const Color(0xffE6ECF5), color: Jb.blue),
              ),
              const SizedBox(height: 4),
              for (final i in o.items) _itemRow(o, i),
            ]),
          ),
          for (final r in o.receipts) ...[const SizedBox(height: 10), _receiptCard(r)],
          const SizedBox(height: 10),
          _talkRow(o),
          const SizedBox(height: 10),
          _spentBox(o),
        ]),
      ),
    );
  }

  Widget _toRider(JibliOrder o) {
    final name = o.captain?.name ?? '';
    final pay = o.money.spentTotal + o.money.fare;
    final back = math.max(0, o.money.held - pay);
    return _MapFrame(
      title: tr('جيب لي · ${o.placeName}', 'Bring me · ${o.placeName}'),
      onBack: _back,
      bottom: _supportButton(o),
      children: [
        Text(tr('الكابتن $name جاي لعندك بأغراضك 🛍', 'Captain $name is bringing your things 🛍'), key: const ValueKey('jb-status'), style: Jb.t(18, w: FontWeight.w900)),
        const SizedBox(height: 8),
        _steps(o),
        const SizedBox(height: 10),
        if (o.deliveryCode.isNotEmpty) ...[
          JbHero(
            child: Column(children: [
              Text(tr('كود التسليم', 'Delivery code'), style: Jb.t(13, c: Colors.white.withValues(alpha: .85))),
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
          Text(tr('جهّز المبلغ كاش للكابتن. ما يتخصمش شي من محفظتك.', 'Have it ready in cash for the captain. Nothing comes off your wallet.'), style: Jb.t(12, c: Jb.sub)),
        ] else ...[
          JbKv(tr('تدفع تقريبًا', 'You pay, about'), Jb.money(pay, _cur), size: 13.5),
          JbKv(tr('يرجعلك من الحجز', 'Back from the hold'), Jb.money(back, _cur), valueColor: Jb.green, size: 13.5),
        ],
        const SizedBox(height: 8),
        _captainCard(o),
        for (final a in o.openAsks) ...[const SizedBox(height: 10), _askCard(o, a)],
      ],
    );
  }

  Widget _delivered(JibliOrder o) {
    final m = o.money;
    final paid = m.paid ?? (m.spentTotal + m.fare);
    final back = m.returned ?? math.max(0, m.held - paid);
    final photos = [for (final r in o.receipts) if (r.photo.isNotEmpty) r];
    return JbPage(
      title: tr('وصلت أغراضك ✓', 'Your things arrived ✓'),
      subtitle: tr('جيب لي · الكابتن ${o.captain?.name ?? ''}', 'Bring me · captain ${o.captain?.name ?? ''}'),
      onBack: _home,
      bottom: JbButton(key: const ValueKey('jb-home'), text: tr('رجوع للرئيسية', 'Back to home'), style: _rated ? JbButtonStyle.filled : JbButtonStyle.plain, onTap: _home),
      body: ListView(padding: const EdgeInsets.fromLTRB(14, 12, 14, 16), children: [
        JbCard(
          child: Column(children: [
            if (m.spentStore > 0) JbKv(tr('${o.placeName} (سعر تاكسيستا)', '${o.placeName} (Taxista price)'), Jb.two(m.spentStore)),
            for (final r in o.receipts) JbKv(tr('${r.storeName.isEmpty ? 'محل قريب' : r.storeName} · بالإيصال', '${r.storeName.isEmpty ? 'A shop near' : r.storeName} · receipt'), Jb.two(r.amount)),
            JbKv(m.km == null ? tr('توصيل', 'Delivery') : tr('توصيل · ${IcStyle.money(m.km!)} كم', 'Delivery · ${IcStyle.money(m.km!)} km'), Jb.two(m.delivery)),
            JbKv(tr('خدمة الكابتن', 'Captain\'s fee'), Jb.two(m.serviceFee)),
            JbKv(o.isCash ? tr('دفعت كاش', 'You paid in cash') : tr('دفعت', 'You paid'), Jb.money(o.isCash ? (m.paid ?? o.cashTotal) : paid, _cur),
                total: true, valueColor: Jb.ink, valueKey: const ValueKey('jb-paid')),
          ]),
        ),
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
                    onTap: _rated ? null : () => _rate(s),
                    customBorder: const CircleBorder(),
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Icon(s <= _stars ? Icons.star_rounded : Icons.star_outline_rounded, size: 38, color: const Color(0xffFAC500)),
                    ),
                  ),
              ]),
            ),
            Text(tr('كان المشوار باهي؟ قول للكابتن شكرًا 🙂', 'Was it good? Say thanks to the captain 🙂'), style: Jb.t(12, c: Jb.sub)),
          ]),
        ),
        const SizedBox(height: 10),
        _supportLink(o),
      ]),
    );
  }

  Widget _expired(JibliOrder o) => _MapFrame(
        title: tr('جيب لي · ${o.placeName}', 'Bring me · ${o.placeName}'),
        onBack: _back,
        grey: true,
        bottom: Column(mainAxisSize: MainAxisSize.min, children: [
          JbButton(key: const ValueKey('jb-retry'), text: tr('جرّب تاني', 'Try again'), icon: Icons.refresh_rounded, busy: _retrying, onTap: _retry),
          const SizedBox(height: 8),
          JbButton(key: const ValueKey('jb-keep'), text: tr('خلّي السلة محفوظة', 'Keep the basket saved'), style: JbButtonStyle.plain, onTap: _back),
        ]),
        children: [
          Center(
            child: Container(
              width: 60,
              height: 60,
              decoration: const BoxDecoration(color: Color(0xffEEF1F6), shape: BoxShape.circle),
              child: const Icon(Icons.directions_car_rounded, color: Jb.sub, size: 30),
            ),
          ),
          const SizedBox(height: 8),
          Text(tr('ما لقيناش كابتن متاح توّا', 'No captain is free right now'), key: const ValueKey('jb-status'), textAlign: TextAlign.center, style: Jb.t(18, w: FontWeight.w900)),
          Text(
              o.isCash
                  ? tr('الطلب تلغى بروحه. سلتك محفوظة: جرّب تاني بلمسة.', 'The order ended by itself. Your basket is saved: try again with one tap.')
                  : tr('الطلب تلغى بروحه، ورجعنالك ${Jb.money(o.money.held, _cur)} كاملة. سلتك محفوظة: جرّب تاني بلمسة.', 'The order ended by itself and ${Jb.money(o.money.held, _cur)} came back in full. Your basket is saved: try again with one tap.'),
              textAlign: TextAlign.center, style: Jb.t(13, c: Jb.sub)),
          const SizedBox(height: 10),
          JbNote(tr('ما عليك حتى رسوم. نفس السلة ونفس المكان، وما نحجزوا من جديد إلا لما تضغط «جرّب تاني».', 'No fee at all. Same basket, same place; nothing is held again until you tap «Try again».'),
              kind: JbNoteKind.ok, icon: Icons.account_balance_wallet_rounded),
          const SizedBox(height: 12),
          _basketSummary(o),
        ],
      );

  Widget _cancelled(JibliOrder o) {
    final before = !o.accepted;
    return JbPage(
      title: o.status == 'refused' ? tr('رفضت استلام الطلب', 'You refused the order') : tr('الطلب تلغى', 'The order was cancelled'),
      subtitle: tr('جيب لي · ${o.placeName}', 'Bring me · ${o.placeName}'),
      onBack: _back,
      bottom: o.canRetry
          ? JbButton(key: const ValueKey('jb-retry'), text: tr('جرّب تاني', 'Try again'), icon: Icons.refresh_rounded, busy: _retrying, onTap: _retry)
          : JbButton(key: const ValueKey('jb-home'), text: tr('رجوع للرئيسية', 'Back to home'), style: JbButtonStyle.plain, onTap: _home),
      body: ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 16), children: [
        JbCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(o.statusLabel.isEmpty ? tr('الطلب تلغى', 'The order was cancelled') : o.statusLabel, key: const ValueKey('jb-status'), style: Jb.t(17, w: FontWeight.w900)),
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
        else if (before && o.isCash)
          JbNote(tr('ما انحجز شي من محفظتك.', 'Nothing was held from your wallet.'), kind: JbNoteKind.ok)
        else if (before)
          JbNote(tr('رجعنالك ${Jb.money(o.money.held, _cur)} كاملة للمحفظة.', '${Jb.money(o.money.held, _cur)} came back to your wallet in full.'), kind: JbNoteKind.ok)
        else
          JbNote(tr('الحساب يتسكّر عن طريق الدعم. لو عندك سؤال كلّمنا.', 'Support settles the account. Talk to us if you have a question.')),
        const SizedBox(height: 10),
        if (!before) _supportLink(o),
        if (before) _basketSummary(o),
      ]),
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

  Widget _talkRow(JibliOrder o) => Row(children: [
        Expanded(child: JbButton(key: const ValueKey('jb-chat-wide'), text: tr('محادثة', 'Chat'), icon: Icons.chat_bubble_rounded, style: JbButtonStyle.outline, height: 48, onTap: () => JibliOrderPage.openChat(context, o))),
        const SizedBox(width: 10),
        Expanded(child: JbButton(key: const ValueKey('jb-call-wide'), text: tr('اتصل', 'Call'), icon: Icons.call_rounded, style: JbButtonStyle.call, height: 48, busy: _calling, onTap: _call)),
      ]);

  /// the bottom of every screen after a captain accepted: why there is no cancel, and support
  Widget _supportButton(JibliOrder o) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(o.cancelHint.isNotEmpty ? o.cancelHint : tr('الكابتن قبل طلبك. لو فيه مشكلة كلّم الدعم.', 'The captain accepted. If there is a problem, talk to support.'),
            textAlign: TextAlign.center, style: Jb.t(11.5, c: Jb.sub)),
        const SizedBox(height: 6),
        JbButton(key: const ValueKey('jb-support'), text: tr('تواصل مع الدعم', 'Contact support'), icon: Icons.support_agent_rounded, style: JbButtonStyle.plain, height: 46, busy: _supporting, onTap: _support),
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
                SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: main ? Jb.navy2 : Colors.white))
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
    final (box, chip, tone) = switch (i) {
      _ when swappedAway => (_Box.none, tr('تبدّل', 'Swapped'), JbTone.grey),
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
            style: Jb.t(13, w: FontWeight.w900, c: swappedAway ? Jb.grey : Jb.ink).copyWith(decoration: swappedAway ? TextDecoration.lineThrough : null),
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
        if (m.spentReceipts > 0 || o.items.any((i) => i.source == 'near')) JbKv(tr('بالإيصال (محل قريب)', 'By receipt (shop near)'), m.spentReceipts > 0 ? Jb.two(m.spentReceipts) : tr('بعد الإيصال', 'after the receipt'), size: 13),
        if (o.isCash) _cashLine(o, total: true) else JbKv(tr('محجوز', 'Held'), Jb.money(m.held, _cur), total: true, valueColor: Jb.ink),
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
              o.isCash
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
          Expanded(child: Text(tr('سلتك · ${items.length} أصناف', 'Your basket · ${items.length} items'), style: Jb.t(14, w: FontWeight.w900))),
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

/// the drawn map on top and the white sheet (searching, on the way, no captain): light, no live map
class _MapFrame extends StatelessWidget {
  const _MapFrame({required this.title, required this.children, required this.onBack, this.bottom, this.searching = false, this.grey = false});

  final String title;
  final List<Widget> children;
  final VoidCallback onBack;
  final Widget? bottom;
  final bool searching;
  final bool grey;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    final mapH = 200.0 + top * .5;
    return Directionality(
      textDirection: appRtl ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: const Color(0xffEDEAE3),
        body: Stack(children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: mapH + 40,
            child: ColorFiltered(
              colorFilter: grey ? const ColorFilter.matrix([.6, .3, .1, 0, 20, .3, .6, .1, 0, 20, .3, .3, .4, 0, 20, 0, 0, 0, 1, 0]) : const ColorFilter.mode(Colors.transparent, BlendMode.dst),
              child: Stack(fit: StackFit.expand, children: [
                CustomPaint(painter: IcRoutePainter()),
                if (searching) const _Rings(),
              ]),
            ),
          ),
          Positioned(
            top: top + 8,
            left: 14,
            right: 14,
            child: Row(children: [
              Material(
                color: Colors.white,
                shape: const CircleBorder(),
                elevation: 3,
                child: IconButton(key: const ValueKey('jb-back'), tooltip: tr('رجوع', 'Back'), onPressed: onBack, icon: const Icon(Icons.arrow_back_rounded, color: Jb.ink)),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), boxShadow: const [BoxShadow(color: Color(0x1F102A56), blurRadius: 12)]),
                  child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Jb.t(14, w: FontWeight.w800)),
                ),
              ),
            ]),
          ),
          Positioned.fill(
            top: mapH,
            child: Container(
              decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(26)), boxShadow: [BoxShadow(color: Color(0x240D1A3D), blurRadius: 24, offset: Offset(0, -6))]),
              child: Column(children: [
                const SizedBox(height: 10),
                Container(width: 42, height: 5, decoration: BoxDecoration(color: const Color(0xffD8DEE8), borderRadius: BorderRadius.circular(3))),
                Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 12), children: children)),
                if (bottom != null) SafeArea(top: false, minimum: const EdgeInsets.fromLTRB(16, 4, 16, 12), child: bottom!),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// the search rings around the store (the green point of the drawing)
class _Rings extends StatefulWidget {
  const _Rings();

  @override
  State<_Rings> createState() => _RingsState();
}

class _RingsState extends State<_Rings> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        // IcRoutePainter puts the start (green) at 18% / 78% of its box
        final at = Offset(box.maxWidth * .18, box.maxHeight * .78);
        return AnimatedBuilder(
          animation: _c,
          builder: (_, __) => Stack(clipBehavior: Clip.none, children: [
            for (final phase in [0.0, .5])
              Builder(builder: (_) {
                final t = (_c.value + phase) % 1.0;
                final d = 20 + 220 * t;
                return Positioned(
                  left: at.dx - d / 2,
                  top: at.dy - d / 2,
                  width: d,
                  height: d,
                  child: IgnorePointer(
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Jb.blue.withValues(alpha: .08 * (1 - t)),
                        border: Border.all(color: Jb.blue.withValues(alpha: .55 * (1 - t)), width: 2),
                      ),
                    ),
                  ),
                );
              }),
            Positioned(
              left: at.dx - 20,
              top: at.dy - 44,
              child: Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: Jb.blue,
                  borderRadius: BorderRadius.only(topLeft: Radius.circular(12), topRight: Radius.circular(12), bottomRight: Radius.circular(12), bottomLeft: Radius.circular(3)),
                  boxShadow: [BoxShadow(color: Color(0x40000000), blurRadius: 10, offset: Offset(0, 4))],
                ),
                child: const Text('🛍', style: TextStyle(fontSize: 20)),
              ),
            ),
          ]),
        );
      });
}
