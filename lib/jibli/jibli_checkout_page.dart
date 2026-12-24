import 'package:flutter/material.dart';

import '../functions/intercity_api.dart' show IcPlace;
import '../functions/tr.dart';
import '../pages/intercity/intercity_style.dart';
import '../pages/onTripPage/trip_place.dart' show TripPointRole;
import 'jibli_actions.dart';
import 'jibli_api.dart';
import 'jibli_cart.dart';
import 'jibli_goods_by.dart';
import 'jibli_models.dart';
import 'jibli_order_page.dart';
import 'jibli_places.dart';
import 'jibli_store_flow.dart';
import 'jibli_ui.dart';
import 'package:taxista/widgets/loading.dart';

/// «أكّد طلبك»: where from and where to, the basket, and the hold read from the server (goods + 20% + delivery + the
/// captain's fee) against his wallet: «رصيدك يكفي ✓» and «اطلب · نحجزوا 93 د.ل», or «اشحن محفظتك». Nothing is
/// held before that tap; the same tap never makes two orders (client_key).
/// «كيف تدفع؟» (§10): «المحفظة» or «كاش عند الاستلام» while the server says `cash.allowed` for this basket (the
/// reason under «كاش» when not); cash holds nothing and shows what he pays the captain at the door.
class JibliCheckoutPage extends StatefulWidget {
  const JibliCheckoutPage({super.key, required this.home, required this.cart, required this.here, this.point});

  final JibliHome home;
  final JibliCart cart;

  /// where it goes unless he changes it
  final IcPlace here;

  /// «أي محل قريب»: where the captain buys
  final IcPlace? point;

  static Future<void> open(BuildContext context, {required JibliHome home, required JibliCart cart, required IcPlace here, IcPlace? point}) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => JibliCheckoutPage(home: home, cart: cart, here: here, point: point)));

  @override
  State<JibliCheckoutPage> createState() => _JibliCheckoutPageState();
}

class _JibliCheckoutPageState extends State<JibliCheckoutPage> {
  late IcPlace _drop = widget.here;
  late IcPlace? _point = widget.point;
  late final _note = TextEditingController(text: widget.cart.note);
  JibliQuote? _quote;
  bool _quoting = false;
  bool _sending = false;
  String? _error;
  String _key = JibliActions.newKey();
  int _asked = 0;

  /// wallet · cash
  String _pay = 'wallet';

  /// may this basket go cash: the last quote's answer, else the home's (null: a server without cash)
  late JibliCash? _cash = widget.home.cash;

  /// «لو صنف مش موجود؟» (§13.2): the server's choices and his (its default until he changes it). No choices from
  /// the server (the store flow is off, an older server): nothing is shown and nothing is sent.
  List<JibliMissingPref> get _prefs => widget.home.missingPrefs;
  late String _missing = JibliMissingPref.first(_prefs) ?? '';

  JibliCart get _cart => widget.cart;
  bool get _near => _cart.mode == 'near';
  String get _cur => widget.home.currency;

  /// he settles the goods with the shop: only the fare is held or paid here
  bool get _own => _cart.mayPayStore && _cart.goodsBy != null;

  void _goodsChanged() {
    setState(() {});
    _key = JibliActions.newKey();
    _ask();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _ask());
  }

  @override
  void dispose() {
    _cart.note = _note.text.trim();
    _note.dispose();
    super.dispose();
  }

  static Map<String, Object?> _place(IcPlace p) => {'lat': p.lat, 'lng': p.lng, 'address': p.address};

  Map<String, Object?> _body() => {
        'mode': _cart.mode,
        if (!_near) 'store_id': _cart.store?.id,
        if (_near && _point != null) 'point': _place(_point!),
        'drop': _place(_drop),
        'items': _cart.items(),
        if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
        // old servers and wallet orders send no `pay` (the server's default is the wallet)
        if (_pay == 'cash') 'pay': 'cash',
        if (_prefs.isNotEmpty && _missing.isNotEmpty) 'missing_pref': _missing,
        if (_own) 'goods_by': _cart.goodsBy,
      };

  /// another answer to «لو صنف مش موجود؟»: a different order, so a new key; the price does not depend on it
  void _chooseMissing(String key) {
    if (key == _missing || _sending) return;
    setState(() => _missing = key);
    _key = JibliActions.newKey();
  }

  static const _cashRefusals = {'cash_off', 'cash_banned', 'cash_max'};

  /// the server said no to cash for this basket: back to the wallet, the reason under «كاش»
  void _cashRefused(JibliAnswer a) {
    _pay = 'wallet';
    _cash = JibliCash(code: a.code, why: a.message, max: jbNum(a.data['cash_max']) ?? _cash?.max ?? 0);
  }

  void _choosePay(String pay) {
    if (pay == _pay || _sending) return;
    setState(() => _pay = pay);
    _key = JibliActions.newKey();
    _ask();
  }

  Future<void> _ask() async {
    final n = ++_asked;
    setState(() {
      _quoting = true;
      _error = null;
    });
    final a = await JibliApi.instance.quote(_body());
    if (!mounted || n != _asked) return;
    if (!a.ok && _pay == 'cash' && _cashRefusals.contains(a.code)) {
      setState(() => _cashRefused(a));
      return _ask();
    }
    setState(() {
      _quoting = false;
      if (a.ok) {
        _quote = JibliQuote.of(a.data);
        _cash = _quote!.cash ?? _cash;
        // the basket may no longer go cash (the server's answer wins)
        if (_pay == 'cash' && _cash?.allowed == false) {
          _pay = 'wallet';
          WidgetsBinding.instance.addPostFrameCallback((_) => _ask());
        }
      } else {
        _quote = null;
        _error = a.message;
      }
    });
  }

  Future<void> _choose(TripPointRole role) async {
    final from = _point ?? IcPlace(widget.cart.store?.lat ?? _drop.lat, widget.cart.store?.lng ?? _drop.lng, widget.cart.store?.name ?? '');
    final r = await JibliPlaces.choose(context, pick: from, drop: _drop, role: role, near: _near);
    if (r == null || !mounted) return;
    setState(() {
      if (_near) _point = r.$1;
      if (r.$2 != null) _drop = r.$2!;
    });
    _ask();
  }

  Future<void> _order() async {
    if (_sending) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _sending = true;
      _error = null;
    });
    final a = await JibliApi.instance.order({..._body(), 'client_key': _key});
    if (!mounted) return;
    setState(() => _sending = false);
    if (a.ok) {
      final order = JibliOrder.of(a.data);
      _cart.clear();
      JibliCart.forget(_cart);
      await JibliOrderPage.open(context, order.id, first: order, fresh: true);
      return;
    }
    // a definite «no» from the server: the next tap is a new order; no answer at all: the same key again
    if (!a.offline) _key = JibliActions.newKey();
    if (_pay == 'cash' && _cashRefusals.contains(a.code)) {
      setState(() => _cashRefused(a));
      JibliActions.say(context, a.message);
      _ask();
      return;
    }
    if (a.code == 'low_balance') {
      final q = _quote;
      if (q != null) {
        setState(() => _quote = q.withWallet(hold: jbNum(a.data['hold']), balance: jbNum(a.data['balance']), shortBy: jbNum(a.data['short_by'])));
      }
      final reduce = await JibliShortSheet.show(context, answer: a, currency: _cur);
      if (!mounted) return;
      reduce ? Navigator.of(context).maybePop() : _ask();
      return;
    }
    setState(() => _error = a.message);
  }

  @override
  Widget build(BuildContext context) {
    final q = _quote;
    final store = _cart.store;
    final title = _near ? tr('أي محل قريب', 'Any shop near') : (store?.name ?? '');
    return JbPage(
      title: tr('أكّد طلبك', 'Confirm your order'),
      subtitle: tr('${widget.home.name} · $title', 'Bring me · $title'),
      body: RefreshIndicator(
        onRefresh: _ask,
        child: ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 20), children: [
          JibliPlaceRows(
            from: _near ? (_point == null ? null : (_point!.address.isEmpty ? tr('المكان على الخريطة', 'The place on the map') : _point!.address)) : '${store?.name ?? ''}${(store?.address ?? '').isEmpty ? '' : ' · ${store!.address}'}',
            fromLabel: _near ? tr('وين يشري الكابتن', 'Where the captain buys') : tr('المحل', 'The store'),
            to: _drop.address.isEmpty ? tr('مكانك على الخريطة', 'Your place on the map') : _drop.address,
            onFrom: _near ? () => _choose(TripPointRole.pickup) : null,
            onTo: () => _choose(TripPointRole.destination),
            km: q?.km == null ? null : tr('${IcStyle.money(q!.km!)} كم', '${IcStyle.money(q.km!)} km'),
          ),
          const SizedBox(height: 10),
          _basket(),
          const SizedBox(height: 10),
          if (_prefs.isNotEmpty) ...[JibliMissingPrefRow(prefs: _prefs, selected: _missing, onChanged: _chooseMissing), const SizedBox(height: 10)],
          TextField(
            key: const ValueKey('jb-note'),
            controller: _note,
            maxLength: 200,
            textInputAction: TextInputAction.done,
            onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
            style: Jb.t(13.5, w: FontWeight.w800),
            decoration: InputDecoration(
              isDense: true,
              counterText: '',
              filled: true,
              fillColor: Colors.white,
              hintText: tr('ملاحظة للكابتن: لو ما فيش النوع هذا جيب أي نوع ثاني…', 'Note for the captain: if this kind is missing, bring another…'),
              hintStyle: Jb.t(12.5, w: FontWeight.w500, c: Jb.sub),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Jb.line)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Jb.line, width: 1.5)),
            ),
          ),
          const SizedBox(height: 10),
          if (_near && _cart.mayPayStore) ...[AbsorbPointer(absorbing: _sending, child: JibliGoodsChoice(cart: _cart, currency: _cur, onChanged: _goodsChanged)), const SizedBox(height: 10)],
          if (_cash != null && !_cash!.off) ...[_payChoice(_cash!), const SizedBox(height: 10)],
          if (q != null && _own)
            _ownBox(q)
          else if (q != null && q.isCash)
            _cashBox(q)
          else if (q != null)
            JbHoldBox(
                goods: q.goodsEstimate,
                reserve: q.reserve,
                reservePct: widget.home.rules.reservePct,
                delivery: q.delivery,
                km: q.km,
                // §13.2: the fee in two lines where the captain collects the goods himself
                fee: q.feeSplit ? q.feeBase! : q.serviceFee,
                extra: q.feeSplit ? q.shopExtra : null,
                extraLabel: JibliStoreWords.extra,
                hold: q.hold,
                currency: q.currency)
          else if (_quoting)
            const Shimmer(child: SkeletonBox(key: ValueKey('jb-quoting'), height: 150, radius: 20))
          else if (_error != null)
            JbNote(_error!, kind: JbNoteKind.error),
          if (q != null && !q.isCash) ...[const SizedBox(height: 10), _wallet(q)],
          if (q != null && _error != null) ...[const SizedBox(height: 10), JbNote(_error!, kind: JbNoteKind.error)],
          const SizedBox(height: 10),
          if (_own)
            JbNote(
              key: const ValueKey('jb-own-note'),
              tr('ثمن الأغراض بينك وبين المحل. هنا تدفع أجرة الكابتن بس${_pay == 'cash' ? '، كاش عند الباب' : ''}.', 'The goods are between you and the shop. Here you pay only the captain\'s fare${_pay == 'cash' ? ', in cash at the door' : ''}.'),
            )
          else if (q != null && q.isCash)
            JbNote(
              key: const ValueKey('jb-cash-note'),
              tr('تدفع للكابتن كاش عند الباب: اللي جابه بالضبط (بسعر تاكسيستا أو بالإيصال) + التوصيل. ما نحجزوا شي من محفظتك. حد البضاعة ${Jb.money(q.goodsCap, _cur)}. لو رفضت الاستلام، أجرة الكابتن تتحسب عليك والكاش في ${widget.home.name} يتوقف عليك.',
                  'You pay the captain cash at the door: exactly what he brought (Taxista price or receipt) + delivery. Nothing is held from your wallet. Goods limit ${Jb.money(q.goodsCap, _cur)}. Refusing at the door puts the captain\'s fare on you and closes cash for you here.'),
              kind: JbNoteKind.warn,
            )
          else
            JbNote(
              tr('تدفع اللي جابه الكابتن بالضبط، والباقي يرجعلك أول ما تستلم. حد البضاعة ${Jb.money(_cart.cap, _cur)} في البداية.',
                  'You pay exactly what the captain brought; the rest comes back when you receive it. Goods limit ${Jb.money(_cart.cap, _cur)} for now.'),
              kind: JbNoteKind.warn,
            ),
        ]),
      ),
      // §13.2: who collects the goods, in the server's words, under the button
      bottom: q == null || q.shopLine.isEmpty
          ? _button(q)
          : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _button(q),
              const SizedBox(height: 6),
              Text(q.shopLine, key: const ValueKey('jb-shop-line'), textAlign: TextAlign.center, style: Jb.t(12, w: FontWeight.w700, c: Jb.sub, h: 1.5)),
            ]),
    );
  }

  Widget _basket() => JbCard(
        child: Column(children: [
          for (final l in _cart.lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [
                Expanded(
                  child: Text(
                    '${l.free ? '✍️ ' : ''}${l.name}${l.qty > 1 ? ' ×${l.qty}' : ''}${l.free && l.source == 'near' && !_near ? tr(' (من محل قريب)', ' (from a shop near)') : ''}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Jb.t(13, w: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 8),
                Text(Jb.money(l.unit(widget.home.rules.offListPrice) * l.qty, _cur), style: Jb.t(12.5, c: Jb.sub)),
              ]),
            ),
        ]),
      );

  /// «كيف تدفع؟»: the wallet, or cash at the door while the server allows it (else its reason, «فوق 100 د.ل بالمحفظة بس»)
  Widget _payChoice(JibliCash cash) {
    final why = Jb.said(
        cash.why,
        cash.code == 'over_max' || cash.code == 'cash_max'
            ? tr('فوق ${Jb.money(cash.max, _cur)} بالمحفظة بس', 'Above ${Jb.money(cash.max, _cur)}: wallet only')
            : tr('الكاش مش متاح للطلب هذا', 'Cash is not available for this order'));
    return JbCard(
      key: const ValueKey('jb-pay'),
      padding: const EdgeInsets.fromLTRB(13, 10, 13, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('كيف تدفع؟', 'How do you pay?'), style: Jb.t(14.5, w: FontWeight.w900)),
        const SizedBox(height: 4),
        _payRow(const ValueKey('jb-pay-wallet'), Icons.account_balance_wallet_rounded, tr('المحفظة', 'Wallet'),
            _own ? tr('أجرة الكابتن من رصيدك', 'The captain\'s fare from your balance') : tr('نحجزوا من رصيدك ويرجعلك الباقي', 'Held from your balance, the rest comes back'), _pay == 'wallet', () => _choosePay('wallet')),
        _payRow(const ValueKey('jb-pay-cash'), Icons.payments_rounded, tr('كاش عند الاستلام', 'Cash on delivery'),
            cash.allowed ? tr('تدفع للكابتن لما يوصلك', 'Pay the captain when he arrives') : why, _pay == 'cash', cash.allowed ? () => _choosePay('cash') : null,
            whyKey: cash.allowed ? null : const ValueKey('jb-cash-why')),
      ]),
    );
  }

  Widget _payRow(Key key, IconData icon, String title, String sub, bool on, VoidCallback? onTap, {Key? whyKey}) {
    final off = onTap == null;
    return Semantics(
      selected: on,
      button: true,
      enabled: !off,
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(children: [
            Icon(icon, size: 22, color: off ? Jb.grey : (on ? Jb.blue : Jb.sub)),
            const SizedBox(width: 9),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: Jb.t(13.5, w: FontWeight.w900, c: off ? Jb.grey : Jb.ink)),
                Text(sub, key: whyKey, style: Jb.t(11.5, w: FontWeight.w700, c: off ? Jb.amber : Jb.sub)),
              ]),
            ),
            const SizedBox(width: 8),
            // a drawn radio (a patch cannot add icons)
            Container(
              width: 20,
              height: 20,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: on ? Jb.blue : (off ? Jb.line : Jb.grey), width: 2)),
              child: on ? const DecoratedBox(decoration: BoxDecoration(color: Jb.blue, shape: BoxShape.circle)) : null,
            ),
          ]),
        ),
      ),
    );
  }

  /// the goods are his with the shop: the fare alone, held from the wallet or paid at the door
  Widget _ownBox(JibliQuote q) => Container(
        key: const ValueKey('jb-own-box'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(color: Jb.box, borderRadius: BorderRadius.circular(16)),
        child: Column(children: [
          JbKv(tr('الأغراض · بينك وبين المحل', 'Goods · you and the shop'), Jb.two(q.goodsEstimate)),
          JbKv(q.km == null ? tr('توصيل', 'Delivery') : tr('توصيل · ${IcStyle.money(q.km!)} كم', 'Delivery · ${IcStyle.money(q.km!)} km'), Jb.two(q.delivery)),
          JbKv(tr('خدمة الكابتن', 'Captain\'s fee'), Jb.two(q.serviceFee)),
          JbKv(q.isCash ? tr('تدفع كاش للكابتن', 'Cash to the captain') : tr('نحجزوا من محفظتك', 'Held from your wallet'), Jb.money(q.fare, q.currency), total: true, valueKey: const ValueKey('jb-own-total')),
        ]),
      );

  /// cash: nothing held; what he pays the captain at the door, about
  Widget _cashBox(JibliQuote q) => Container(
        key: const ValueKey('jb-cash-box'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(color: Jb.box, borderRadius: BorderRadius.circular(16)),
        child: Column(children: [
          JbKv(tr('البضاعة تقريبًا', 'Goods, roughly'), Jb.two(q.goodsEstimate)),
          JbKv(q.km == null ? tr('توصيل', 'Delivery') : tr('توصيل · ${IcStyle.money(q.km!)} كم', 'Delivery · ${IcStyle.money(q.km!)} km'), Jb.two(q.delivery)),
          JbKv(tr('خدمة الكابتن', 'Captain\'s fee'), Jb.two(q.feeSplit ? q.feeBase! : q.serviceFee)),
          if (q.feeSplit) JbKv(JibliStoreWords.extra, Jb.two(q.shopExtra!), valueKey: const ValueKey('jb-shop-extra')),
          JbKv(tr('تدفع كاش للكابتن تقريبًا', 'Cash to the captain, about'), Jb.money(q.cashTotal, q.currency), total: true, valueKey: const ValueKey('jb-to-pay')),
        ]),
      );

  Widget _wallet(JibliQuote q) {
    final ok = q.enough;
    return JbCard(
      key: const ValueKey('jb-wallet'),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      child: Row(children: [
        Icon(Icons.account_balance_wallet_rounded, color: ok ? Jb.blue : Jb.red, size: 22),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            ok
                ? tr('رصيدك ${Jb.two(q.balance)} ← يبقى متاح ${Jb.money(q.availableAfter, q.currency)}', 'Balance ${Jb.two(q.balance)} → ${Jb.money(q.availableAfter, q.currency)} left free')
                : tr('رصيدك ${Jb.two(q.balance)} · ناقصك ${Jb.money(q.shortBy, q.currency)}', 'Balance ${Jb.two(q.balance)} · short by ${Jb.money(q.shortBy, q.currency)}'),
            style: Jb.t(13, w: FontWeight.w800),
          ),
        ),
        ok ? JbChip(tr('رصيدك يكفي ✓', 'Enough ✓'), tone: JbTone.green) : JbChip(tr('ما يكفيش', 'Not enough'), tone: JbTone.red),
      ]),
    );
  }

  /// the wallet page, then the hold is read again with the new balance
  Future<void> _topUp() async {
    await JibliActions.openWallet(context);
    if (mounted) _ask();
  }

  Widget _button(JibliQuote? q) {
    if (q != null && !q.enough) {
      return JbButton(key: const ValueKey('jb-topup-main'), text: tr('اشحن محفظتك', 'Top up your wallet'), icon: Icons.add_rounded, onTap: _topUp);
    }
    return JbButton(
      key: const ValueKey('jb-order'),
      text: q == null
          ? tr('اطلب', 'Order')
          : q.isCash
              ? tr('اطلب · كاش عند الاستلام', 'Order · cash on delivery')
              : tr('اطلب · نحجزوا ${Jb.money(q.hold, q.currency)}', 'Order · hold ${Jb.money(q.hold, q.currency)}'),
      busy: _sending,
      onTap: q == null || _quoting || _cart.isEmpty ? null : _order,
    );
  }
}
