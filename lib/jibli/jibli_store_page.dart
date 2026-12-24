import 'package:flutter/material.dart';

import '../functions/intercity_api.dart' show IcPlace;
import '../functions/tr.dart';
import '../pages/intercity/intercity_style.dart';
import 'jibli_actions.dart';
import 'jibli_add.dart';
import 'jibli_api.dart';
import 'jibli_cart.dart';
import 'jibli_checkout_page.dart';
import 'jibli_item_sheet.dart';
import 'jibli_models.dart';
import 'jibli_store_flow.dart';
import 'jibli_ui.dart';
import 'package:taxista/widgets/loading.dart';

/// «محلاتنا»: one partner store's list with photos and Taxista prices («تقريبًا»), his own lines on top, and the
/// basket at the bottom.
class JibliStorePage extends StatefulWidget {
  const JibliStorePage({super.key, required this.home, required this.store, required this.here});

  final JibliHome home;
  final JibliStore store;
  final IcPlace here;

  static Future<void> open(BuildContext context, {required JibliHome home, required JibliStore store, required IcPlace here}) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => JibliStorePage(home: home, store: store, here: here)));

  @override
  State<JibliStorePage> createState() => _JibliStorePageState();
}

class _JibliStorePageState extends State<JibliStorePage> {
  late final JibliCart _cart = JibliCart.of(mode: 'store', store: widget.store, rules: widget.home.rules);
  JibliCatalog? _catalog;
  String? _error;
  String? _category;

  String get _cur => widget.home.currency;

  @override
  void initState() {
    super.initState();
    _cart.addListener(_changed);
    _load();
  }

  @override
  void dispose() {
    _cart.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    setState(() => _error = null);
    final a = await JibliApi.instance.store(widget.store.id, lat: widget.here.lat, lng: widget.here.lng);
    if (!mounted) return;
    setState(() {
      if (a.ok) {
        _catalog = JibliCatalog.of(a.data);
      } else {
        _error = a.message;
      }
    });
  }

  JibliStore get _store => _catalog?.store.id == widget.store.id ? _catalog!.store : widget.store;

  List<JibliProduct> get _items => [for (final p in _catalog?.items ?? const <JibliProduct>[]) if (_category == null || p.category == _category) p];

  Future<void> _free([JibliLine? line]) async {
    if (line == null && _cart.full) {
      JibliActions.say(context, tr('وصلت لحد الأصناف (${widget.home.rules.maxItems}).', 'You reached the item limit (${widget.home.rules.maxItems}).'));
      return;
    }
    final l = await JibliItemSheet.show(context, mode: 'store', rules: widget.home.rules, currency: _cur, line: line);
    if (l == null || !mounted) return;
    line == null ? _cart.addLine(l) : _cart.replaceLine(line, l);
  }

  void _checkout() => JibliCheckoutPage.open(context, home: widget.home, cart: _cart, here: widget.here);

  @override
  Widget build(BuildContext context) {
    final s = _store;
    // §13.2: who collects here (the store's own page says it, else its card on the home)
    final fulfil = s.fulfilMode.isNotEmpty ? s.fulfilMode : widget.store.fulfilMode;
    final sub = [if (s.kind.isNotEmpty) s.kind, tr('سعر تاكسيستا', 'Taxista price'), tr('الأسعار تقريبية', 'prices are rough')].join(' · ');
    return JbPage(
      title: s.name,
      subtitle: sub,
      body: _catalog == null
          ? _error == null
              ? const SkeletonList(count: 6, itemHeight: 76)
              : Center(
                  child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(_error!, textAlign: TextAlign.center, style: Jb.t(14, c: Jb.sub)),
                        const SizedBox(height: 12),
                        JbButton(text: tr('عاود', 'Retry'), icon: Icons.refresh_rounded, style: JbButtonStyle.outline, height: 44, onTap: _load),
                      ]),
                    ),
            )
          : CustomScrollView(slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                sliver: SliverList.list(children: [
                  if (JibliFulfilHint.words(fulfil) != null) ...[Align(alignment: AlignmentDirectional.centerStart, child: JibliFulfilHint(fulfil)), const SizedBox(height: 10)],
                  if (!s.openNow) ...[
                    JbNote(tr('المحل مسكّر توّا${s.hours.isEmpty ? '' : ' · ${s.hours}'}. تقدر تجهّز سلتك وتطلب لما يفتح.', 'The store is closed now${s.hours.isEmpty ? '' : ' · ${s.hours}'}. Fill your basket and order when it opens.'),
                        kind: JbNoteKind.warn),
                    const SizedBox(height: 10),
                  ],
                  if (_catalog!.categories.length > 1) ...[_categories(), const SizedBox(height: 10)],
                  _offList(),
                  const SizedBox(height: 10),
                  if (_items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(tr('القائمة فاضية توّا. اكتب شن تبي فوق.', 'The list is empty for now. Write what you want above.'), textAlign: TextAlign.center, style: Jb.t(13, c: Jb.sub)),
                    ),
                ]),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 20),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 10, crossAxisSpacing: 10, mainAxisExtent: 212),
                  delegate: SliverChildBuilderDelegate((_, i) => _product(_items[i]), childCount: _items.length),
                ),
              ),
            ]),
      bottom: _catalog == null ? null : _basketBar(),
    );
  }

  Widget _categories() => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          IcChip(text: tr('الكل', 'All'), selected: _category == null, onTap: () => setState(() => _category = null)),
          for (final c in _catalog!.categories) ...[
            const SizedBox(width: 6),
            IcChip(text: c, selected: _category == c, onTap: () => setState(() => _category = c)),
          ],
        ]),
      );

  /// «حاجة مش في القائمة؟ اكتبها وصوّرها ✍️» and the lines he already wrote
  Widget _offList() {
    final free = [for (final l in _cart.lines) if (l.free) l];
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 9),
      decoration: BoxDecoration(color: const Color(0xffF7FAFF), borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xffB9CCEB), width: 1.5)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          key: const ValueKey('jb-off-list'),
          onTap: () => _free(),
          borderRadius: BorderRadius.circular(12),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('حاجة مش في القائمة؟ اكتبها وصوّرها ✍️', 'Not on the list? Write it, add a photo ✍️'), style: Jb.t(14.5, w: FontWeight.w900)),
                Text(tr('الكابتن يدوّر عليها في المحل ولا في محل قريب.', 'The captain looks for it in the store or a shop near.'), style: Jb.t(12, c: Jb.sub)),
              ]),
            ),
            const SizedBox(width: 8),
            Container(
              width: 36,
              height: 36,
              decoration: const BoxDecoration(color: Jb.blue, shape: BoxShape.circle),
              child: const Icon(Icons.add_rounded, color: Colors.white),
            ),
          ]),
        ),
        for (final l in free) ...[
          const Divider(height: 14, color: Jb.line),
          JibliFreeLineTile(
            line: l,
            offList: widget.home.rules.offListPrice,
            currency: _cur,
            onEdit: () => _free(l),
            onRemove: () => _cart.removeLine(l),
          ),
        ],
      ]),
    );
  }

  Widget _product(JibliProduct p) {
    final q = _cart.qtyOf(p);
    return Container(
      key: ValueKey('product-${p.id}'),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), boxShadow: Jb.cardShadow),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        JbPhoto(url: p.photo, height: 84, emoji: Jb.kindEmoji(_store.kind), background: Jb.kindColor(_store.kind)),
        const SizedBox(height: 6),
        SizedBox(height: 38, child: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: Jb.t(13, w: FontWeight.w900, h: 1.4))),
        Row(children: [
          Flexible(child: Text(tr('تقريبًا ${Jb.money(p.price, _cur)}', 'about ${Jb.money(p.price, _cur)}'), maxLines: 1, overflow: TextOverflow.ellipsis, style: Jb.t(13, w: FontWeight.w900, c: Jb.blue))),
          if (p.normalPrice != null && p.normalPrice! > p.price) ...[
            const SizedBox(width: 6),
            Text(IcStyle.money(p.normalPrice!), style: Jb.t(11.5, c: Jb.grey).copyWith(decoration: TextDecoration.lineThrough, decorationColor: Jb.grey)),
          ],
        ]),
        const Spacer(),
        q == 0
            ? InkWell(
                key: ValueKey('add-${p.id}'),
                onTap: () => _cart.full ? JibliActions.say(context, tr('وصلت لحد الأصناف.', 'Item limit reached.')) : _cart.add(p),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  height: 34,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: Jb.line, width: 1.5)),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    const Icon(Icons.add_rounded, size: 17, color: Jb.ink),
                    const SizedBox(width: 3),
                    Text(tr('زيد', 'Add'), style: Jb.t(13.5, w: FontWeight.w900)),
                  ]),
                ),
              )
            : Container(
                height: 34,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: Jb.blue, width: 1.5)),
                child: Row(children: [
                  _qtyButton(Icons.add_rounded, () => _cart.add(p), ValueKey('plus-${p.id}'), tr('زيد واحد', 'One more')),
                  Expanded(child: Text('$q', key: ValueKey('qty-${p.id}'), textAlign: TextAlign.center, style: Jb.t(14, w: FontWeight.w900, c: Jb.blue))),
                  _qtyButton(Icons.remove_rounded, () => _cart.remove(p), ValueKey('minus-${p.id}'), tr('نقّص واحد', 'One less')),
                ]),
              ),
      ]),
    );
  }

  Widget _qtyButton(IconData icon, VoidCallback onTap, Key key, String label) => Semantics(
        button: true,
        label: label,
        child: InkWell(key: key, onTap: onTap, borderRadius: BorderRadius.circular(10), child: SizedBox(width: 40, height: 32, child: Icon(icon, size: 18, color: Jb.blue))),
      );

  Widget _basketBar() => JibliBasketBar(cart: _cart, currency: _cur, onTap: _checkout);
}

/// «السلة · 5 أصناف ........ تقريبًا 70 د.ل», and the goods cap when it is passed
class JibliBasketBar extends StatelessWidget {
  const JibliBasketBar({super.key, required this.cart, required this.currency, required this.onTap, this.blocked});

  final JibliCart cart;
  final String currency;
  final VoidCallback onTap;

  /// a reason the basket cannot go on yet (the near point not chosen…)
  final String? blocked;

  @override
  Widget build(BuildContext context) {
    final cap = cart.cap;
    final why = cart.overCap ? tr('حد البضاعة ${Jb.money(cap, currency)} في البداية. نقّص شوية.', 'The goods limit is ${Jb.money(cap, currency)} for now. Remove a little.') : blocked;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (why != null && !cart.isEmpty) ...[
        Text(why, key: const ValueKey('jb-basket-why'), textAlign: TextAlign.center, style: Jb.t(12.5, w: FontWeight.w800, c: cart.overCap ? Jb.red : Jb.sub)),
        const SizedBox(height: 6),
      ],
      JbButton(
        key: const ValueKey('jb-basket'),
        icon: Icons.inventory_2_rounded,
        text: cart.isEmpty ? tr('السلة فاضية', 'The basket is empty') : tr('السلة · ${JibliAddWords.count(cart.count)}', 'Basket · ${cart.count} items'),
        trailing: cart.isEmpty ? null : tr('تقريبًا ${Jb.money(cart.estimate, currency)}', 'about ${Jb.money(cart.estimate, currency)}'),
        onTap: cart.isEmpty || why != null ? null : onTap,
      ),
    ]);
  }
}
