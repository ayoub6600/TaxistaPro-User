import 'package:flutter/material.dart';

import '../functions/intercity_api.dart' show IcPlace;
import '../functions/tr.dart';
import '../pages/onTripPage/trip_place.dart' show TripPointRole;
import 'jibli_actions.dart';
import 'jibli_cart.dart';
import 'jibli_checkout_page.dart';
import 'jibli_goods_by.dart';
import 'jibli_item_sheet.dart';
import 'jibli_models.dart';
import 'jibli_places.dart';
import 'jibli_store_page.dart' show JibliBasketBar;
import 'jibli_ui.dart';

/// «أي محل قريب»: he sets where the captain buys (any shop within the server's radius of that point), writes what
/// he wants with photos and rough prices; the captain pays from his pocket and photographs the receipt.
class JibliNearPage extends StatefulWidget {
  const JibliNearPage({super.key, required this.home, required this.here});

  final JibliHome home;
  final IcPlace here;

  static Future<void> open(BuildContext context, {required JibliHome home, required IcPlace here}) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => JibliNearPage(home: home, here: here)));

  /// the last places he set, kept with the basket while the app lives
  static IcPlace? lastPoint;
  static IcPlace? lastDrop;

  @override
  State<JibliNearPage> createState() => _JibliNearPageState();
}

class _JibliNearPageState extends State<JibliNearPage> {
  late final JibliCart _cart = JibliCart.of(mode: 'near', rules: widget.home.rules);
  IcPlace? get _point => JibliNearPage.lastPoint;
  IcPlace get _drop => JibliNearPage.lastDrop ?? widget.here;

  String get _cur => widget.home.currency;

  @override
  void initState() {
    super.initState();
    _cart.addListener(_changed);
  }

  @override
  void dispose() {
    _cart.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _choose(TripPointRole role) async {
    final r = await JibliPlaces.choose(context, pick: _point ?? widget.here, drop: _drop, role: role, near: true);
    if (r == null || !mounted) return;
    setState(() {
      JibliNearPage.lastPoint = r.$1;
      if (r.$2 != null) JibliNearPage.lastDrop = r.$2;
    });
  }

  Future<void> _add([JibliLine? line]) async {
    if (line == null && _cart.full) {
      JibliActions.say(context, tr('وصلت لحد الأصناف (${widget.home.rules.maxItems}).', 'You reached the item limit (${widget.home.rules.maxItems}).'));
      return;
    }
    final l = await JibliItemSheet.show(context, mode: 'near', rules: widget.home.rules, currency: _cur, line: line);
    if (l == null || !mounted) return;
    line == null ? _cart.addLine(l) : _cart.replaceLine(line, l);
  }

  static String _name(IcPlace p) => p.address.isEmpty ? tr('المكان على الخريطة', 'The place on the map') : p.address;

  @override
  Widget build(BuildContext context) {
    final radius = widget.home.rules.nearRadiusM;
    return JbPage(
      title: tr('أي محل قريب', 'Any shop near'),
      subtitle: _cart.goodsBy == null && !_cart.dear ? tr('الكابتن يدفع من جيبه ويصوّر الإيصال', 'The captain pays and photographs the receipt') : tr('أنت تحاسب المحل، والكابتن يجيبها لعندك', 'You settle with the shop, the captain brings it to you'),
      body: ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 20), children: [
        JibliPlaceRows(
          from: _point == null ? null : _name(_point!),
          fromLabel: tr('وين يشري الكابتن', 'Where the captain buys'),
          fromHint: tr('أي محل في حدود $radius م من النقطة هذي', 'Any shop within $radius m of this point'),
          to: _drop == widget.here
              ? tr('مكانك توّا${widget.here.address.isEmpty ? '' : ' · ${widget.here.address}'}', 'Where you are${widget.here.address.isEmpty ? '' : ' · ${widget.here.address}'}')
              : _name(_drop),
          onFrom: () => _choose(TripPointRole.pickup),
          onTo: () => _choose(TripPointRole.destination),
        ),
        const SizedBox(height: 12),
        JbTitle(tr('شن تبي؟', 'What do you want?')),
        const SizedBox(height: 8),
        JbCard(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_cart.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(tr('اكتب كل حاجة في سطر، وصوّرها لو تقدر: الكابتن يلقاها أسرع.', 'One thing per line, with a photo if you can: the captain finds it faster.'),
                    style: Jb.t(12.5, c: Jb.sub)),
              ),
            for (final l in _cart.lines) ...[
              JibliFreeLineTile(line: l, offList: widget.home.rules.offListPrice, currency: _cur, storeMode: false, onEdit: () => _add(l), onRemove: () => _cart.removeLine(l)),
              const Divider(height: 8, color: Jb.line),
            ],
            const SizedBox(height: 6),
            JbButton(key: const ValueKey('jb-near-add'), text: tr('زيد حاجة', 'Add something'), icon: Icons.add_rounded, style: JbButtonStyle.outline, height: 44, onTap: () => _add()),
          ]),
        ),
        const SizedBox(height: 12),
        if (!_cart.isEmpty && _cart.mayPayStore) ...[JibliGoodsChoice(cart: _cart, currency: _cur), const SizedBox(height: 12)],
        if (_cart.goodsBy == null && !_cart.dear) JbNote(
          tr('الكابتن يشري من أي محل في حدود $radius م من النقطة اللي حددتها، يدفع من جيبه ويصوّر الإيصال. يرجعله المبلغ بالضبط من حجزك، وما فيش زيادة عليه.',
              'The captain buys from any shop within $radius m of your point, pays from his pocket and photographs the receipt. He gets exactly that back from your hold, nothing added.'),
          icon: Icons.info_outline_rounded,
        ),
      ]),
      bottom: JibliBasketBar(
        cart: _cart,
        currency: _cur,
        blocked: _point == null ? tr('حدد وين يشري الكابتن فوق.', 'Set where the captain buys, above.') : (_cart.needsGoodsBy ? tr('اختار من يدفع للمحل: مدفوعة ولا تحوّل.', 'Choose who pays the shop: paid, or you transfer.') : null),
        onTap: () => JibliCheckoutPage.open(context, home: widget.home, cart: _cart, here: _drop, point: _point),
      ),
    );
  }
}
