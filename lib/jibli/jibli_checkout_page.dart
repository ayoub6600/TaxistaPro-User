import 'package:flutter/material.dart';

import '../functions/intercity_api.dart' show IcPlace;
import '../functions/tr.dart';
import '../pages/intercity/intercity_style.dart';
import '../pages/onTripPage/trip_place.dart' show TripPointRole;
import 'jibli_actions.dart';
import 'jibli_api.dart';
import 'jibli_cart.dart';
import 'jibli_models.dart';
import 'jibli_order_page.dart';
import 'jibli_places.dart';
import 'jibli_ui.dart';

/// «أكّد طلبك»: where from and where to, the basket, and the hold read from the server (goods + 20% + delivery + the
/// captain's fee) against his wallet: «رصيدك يكفي ✓» and «اطلب · نحجزوا 93 د.ل», or «اشحن محفظتك». Nothing is
/// held before that tap; the same tap never makes two orders (client_key).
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

  JibliCart get _cart => widget.cart;
  bool get _near => _cart.mode == 'near';
  String get _cur => widget.home.currency;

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
      };

  Future<void> _ask() async {
    final n = ++_asked;
    setState(() {
      _quoting = true;
      _error = null;
    });
    final a = await JibliApi.instance.quote(_body());
    if (!mounted || n != _asked) return;
    setState(() {
      _quoting = false;
      if (a.ok) {
        _quote = JibliQuote.of(a.data);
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
    if (a.code == 'low_balance') {
      final q = _quote;
      if (q != null) {
        setState(() => _quote = JibliQuote(
            goodsEstimate: q.goodsEstimate, reserve: q.reserve, goodsHold: q.goodsHold, delivery: q.delivery, km: q.km, serviceFee: q.serviceFee, fare: q.fare,
            hold: jbNum(a.data['hold']) ?? q.hold, balance: jbNum(a.data['balance']) ?? q.balance, shortBy: jbNum(a.data['short_by']) ?? q.shortBy, goodsCap: q.goodsCap, currency: q.currency));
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
          if (q != null)
            JbHoldBox(
                goods: q.goodsEstimate, reserve: q.reserve, reservePct: widget.home.rules.reservePct, delivery: q.delivery, km: q.km, fee: q.serviceFee, hold: q.hold, currency: q.currency)
          else if (_quoting)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            JbNote(_error!, kind: JbNoteKind.error),
          if (q != null) ...[const SizedBox(height: 10), _wallet(q)],
          if (q != null && _error != null) ...[const SizedBox(height: 10), JbNote(_error!, kind: JbNoteKind.error)],
          const SizedBox(height: 10),
          JbNote(
            tr('بالمحفظة بس، ما فيش كاش. تدفع اللي جابه الكابتن بالضبط، والباقي يرجعلك أول ما تستلم. حد البضاعة ${Jb.money(widget.home.rules.goodsCap, _cur)} في البداية.',
                'Wallet only, no cash. You pay exactly what the captain brought; the rest comes back when you receive it. Goods limit ${Jb.money(widget.home.rules.goodsCap, _cur)} for now.'),
            kind: JbNoteKind.warn,
          ),
        ]),
      ),
      bottom: _button(q),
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
      text: q == null ? tr('اطلب', 'Order') : tr('اطلب · نحجزوا ${Jb.money(q.hold, q.currency)}', 'Order · hold ${Jb.money(q.hold, q.currency)}'),
      busy: _sending,
      onTap: q == null || _quoting || _cart.isEmpty ? null : _order,
    );
  }
}
