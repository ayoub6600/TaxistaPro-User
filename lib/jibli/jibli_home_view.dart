import 'package:flutter/material.dart';

import '../functions/intercity_api.dart' show IcPlace;
import '../functions/tr.dart';
import '../pages/intercity/intercity_style.dart';
import '../pages/parcels/parcel_title.dart';
import 'jibli_actions.dart';
import 'jibli_api.dart';
import 'jibli_models.dart';
import 'jibli_near_page.dart';
import 'jibli_order_page.dart';
import 'jibli_store_flow.dart';
import 'jibli_store_page.dart';
import 'jibli_ui.dart';

/// «وصّل 📦 | جيب لي 🛍»: the two tabs on top of «توصيل» (only where «جيب لي» is open)
class JibliTabs extends StatelessWidget {
  const JibliTabs({super.key, required this.jibli, required this.onChanged, this.name = 'جيب لي'});

  final bool jibli;
  final ValueChanged<bool> onChanged;
  final String name;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: const Color(0xffEEF2F8), borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          Expanded(child: _tab(false, tr('طرد من مكان لمكان', 'A parcel, A to B'), const ValueKey('tab-send'))),
          const SizedBox(width: 4),
          Expanded(child: _tab(true, tr(name, 'Bring me'), const ValueKey('tab-jibli'))),
        ]),
      );

  Widget _tab(bool value, String text, Key key) {
    final on = jibli == value;
    return Semantics(
      button: true,
      selected: on,
      child: InkWell(
        key: key,
        onTap: on ? null : () => onChanged(value),
        borderRadius: BorderRadius.circular(11),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
            boxShadow: on ? const [BoxShadow(color: Color(0x1A0D1A3D), blurRadius: 8, offset: Offset(0, 2))] : null,
          ),
          child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: Jb.t(14, w: FontWeight.w900, c: on ? Jb.blue : Jb.sub)),
        ),
      ),
    );
  }
}

/// «جيب لي» inside «توصيل» (or alone where «توصيل» is closed): «محلاتنا» with the partner stores, or «أي محل
/// قريب»; his order under way and his saved basket one tap away.
class JibliHomeView extends StatefulWidget {
  const JibliHomeView({super.key, required this.home, required this.here, this.tabs, this.title, this.onBack});

  final JibliHome home;

  /// where he is: the order comes here unless he changes it
  final IcPlace here;

  /// the «وصّل / جيب لي» tabs when this sits inside «توصيل»
  final Widget? tabs;
  final String? title;
  final VoidCallback? onBack;

  /// «جيب لي» alone (the home's «توصيل» button where parcels are closed): asks the server, then opens it
  static Future<void> open(BuildContext context, {required JibliHome home, required IcPlace here}) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => JibliHomeView(home: home, here: here)));

  @override
  State<JibliHomeView> createState() => _JibliHomeViewState();
}

class _JibliHomeViewState extends State<JibliHomeView> {
  late JibliHome _home = widget.home;
  int? _kind;
  bool _retrying = false;

  @override
  void didUpdateWidget(covariant JibliHomeView old) {
    super.didUpdateWidget(old);
    if (!identical(old.home, widget.home)) _home = widget.home;
  }

  /// back from a store or an order: the open order and the saved basket may have changed
  Future<void> _reload() async {
    final a = await JibliApi.instance.home(widget.here.lat, widget.here.lng);
    if (!mounted || !a.ok) return;
    setState(() => _home = JibliHome.of(a.data));
  }

  Future<void> _go(Future<void> Function() page) async {
    await page();
    if (mounted) await _reload();
  }

  Future<void> _retry(JibliSaved s) async {
    if (_retrying) return;
    setState(() => _retrying = true);
    await JibliActions.retry(context, s.orderId, currency: _home.currency);
    if (mounted) setState(() => _retrying = false);
  }

  List<JibliStore> get _stores => [for (final s in _home.stores) if (_kind == null || s.kindId == _kind) s];

  @override
  Widget build(BuildContext context) {
    final h = _home;
    final city = h.city.isEmpty ? '' : ' · ${h.city}';
    return JbPage(
      title: widget.title ?? tr('توصيل$city', 'Delivery$city'),
      onBack: widget.onBack,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
        children: [
          if (widget.tabs != null) ...[widget.tabs!, const SizedBox(height: 12)],
          ParcelTitle(
            words: appRtl ? const ['مقاضي البيت', 'دواء', 'زيت وقطع غيار'] : const ['groceries', 'medicine', 'oil and parts'],
            lead: tr('نجيبولك ', 'We bring you '),
            tail: ' 🛍',
          ),
          Text(tr('كابتن تاكسيستا يمشي بروحه، يشري اللي تبيه، ويكلمك من المحل.', 'A Taxista captain goes himself, buys what you want and talks to you from the shop.'),
              style: Jb.t(13, c: Jb.sub)),
          const SizedBox(height: 12),
          if (h.openOrderId != null) ...[_openOrder(h), const SizedBox(height: 10)],
          if (h.saved != null && h.openOrderId == null) ...[_saved(h.saved!, h.currency), const SizedBox(height: 10)],
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: _mode(
                key: const ValueKey('mode-stores'),
                selected: true,
                emoji: '🏪',
                color: Jb.blue,
                title: tr('محلاتنا', 'Our stores'),
                line: tr('قائمة وأسعار تقريبية · الكابتن ما يدفعش', 'A list and rough prices · the captain pays nothing'),
                chip: JbChip(tr('سعر تاكسيستا', 'Taxista price'), tone: JbTone.green),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _mode(
                key: const ValueKey('mode-near'),
                selected: false,
                emoji: '📍',
                color: const Color(0xff475569),
                title: tr('أي محل قريب', 'Any shop near'),
                line: tr('اكتب شن تبي · الكابتن يدفع ويصوّر الإيصال', 'Write what you want · the captain pays and photographs the receipt'),
                chip: JbChip(tr('بالإيصال', 'By receipt'), tone: JbTone.grey),
                onTap: () => _go(() => JibliNearPage.open(context, home: h, here: widget.here)),
              ),
            ),
          ]),
          const SizedBox(height: 16),
          JbTitle(h.city.isEmpty ? tr('محلاتنا', 'Our stores') : tr('محلاتنا في ${h.city}', 'Our stores in ${h.city}')),
          if (h.kinds.length > 1) ...[const SizedBox(height: 8), _kinds(h)],
          const SizedBox(height: 10),
          if (_stores.isEmpty)
            JbNote(tr('ما فيش محلات شريكة هنا توّا. اختار «أي محل قريب» واكتب شن تبي.', 'No partner stores here yet. Choose «Any shop near» and write what you want.'))
          else
            for (final s in _stores) ...[
              _store(s),
              const SizedBox(height: 10),
            ],
          const SizedBox(height: 4),
          Text(tr('ما لقيتش محلك؟ اختار «أي محل قريب» واكتب اسمه.', 'Your shop is not here? Choose «Any shop near» and write its name.'),
              textAlign: TextAlign.center, style: Jb.t(12, c: Jb.sub)),
        ],
      ),
    );
  }

  Widget _mode({required Key key, required bool selected, required String emoji, required Color color, required String title, required String line, required Widget chip, VoidCallback? onTap}) =>
      JbCard(
        key: key,
        onTap: onTap,
        border: selected ? Border.all(color: Jb.blue, width: 2) : null,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(12)),
              child: Text(emoji, style: const TextStyle(fontSize: 19)),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Jb.t(15, w: FontWeight.w900))),
          ]),
          const SizedBox(height: 8),
          Text(line, style: Jb.t(12, c: Jb.sub, h: 1.5)),
          const SizedBox(height: 8),
          chip,
        ]),
      );

  Widget _kinds(JibliHome h) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          IcChip(text: tr('الكل', 'All'), selected: _kind == null, onTap: () => setState(() => _kind = null)),
          for (final k in h.kinds) ...[
            const SizedBox(width: 6),
            IcChip(text: k.$2, selected: _kind == k.$1, onTap: () => setState(() => _kind = k.$1)),
          ],
        ]),
      );

  Widget _store(JibliStore s) {
    final km = s.km == null ? '' : tr(' · ${IcStyle.money(s.km!)} كم', ' · ${IcStyle.money(s.km!)} km');
    return JbCard(
      key: ValueKey('store-${s.id}'),
      onTap: () => _go(() => JibliStorePage.open(context, home: _home, store: s, here: widget.here)),
      child: Row(children: [
        JbPhoto(url: s.photo, size: 52, emoji: Jb.kindEmoji(s.kind), background: Jb.kindColor(s.kind), radius: 14),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Jb.t(15, w: FontWeight.w900)),
            Text('${s.kind.isEmpty ? '' : s.kind}${s.address.isEmpty ? '' : '${s.kind.isEmpty ? '' : ' · '}${s.address}'}$km',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: Jb.t(12, c: Jb.sub)),
            const SizedBox(height: 6),
            Wrap(spacing: 4, runSpacing: 4, children: [
              if (s.badge.isNotEmpty) JbChip(s.badge, tone: JbTone.green),
              // §13.2 «المحل يجهّز» / «الكابتن يشري», where the server says who collects
              if (JibliFulfilHint.words(s.fulfilMode) != null) JibliFulfilHint(s.fulfilMode),
              if (!s.openNow)
                JbChip(tr('مسكّر توّا', 'Closed now'), tone: JbTone.red)
              else if (s.hours.isNotEmpty)
                JbChip(s.hours, tone: JbTone.grey, icon: Icons.access_time_rounded),
            ]),
          ]),
        ),
        const Icon(Icons.chevron_left_rounded, color: Jb.sub),
      ]),
    );
  }

  Widget _openOrder(JibliHome h) => JbCard(
        key: const ValueKey('jb-open-order'),
        border: Border.all(color: Jb.blue, width: 2),
        onTap: () => _go(() => JibliOrderPage.open(context, h.openOrderId!)),
        child: Row(children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: Jb.blue, borderRadius: BorderRadius.circular(14)),
            child: const Text('🛍', style: TextStyle(fontSize: 22)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('طلبك ماشي توّا', 'Your order is on'), style: Jb.t(15, w: FontWeight.w900)),
              if (h.openOrderLabel.isNotEmpty) Text(h.openOrderLabel, maxLines: 2, style: Jb.t(12.5, c: Jb.sub)),
            ]),
          ),
          JbChip(tr('افتحه', 'Open'), tone: JbTone.blue, big: true),
        ]),
      );

  Widget _saved(JibliSaved s, String currency) => JbCard(
        key: const ValueKey('jb-saved'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Text('🧺', style: TextStyle(fontSize: 24)),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('سلتك محفوظة', 'Your basket is saved'), style: Jb.t(15, w: FontWeight.w900)),
                Text(
                    tr('${s.itemsCount} أصناف · تقريبًا ${Jb.money(s.goodsEstimate, currency)} · ما لقيناش كابتن المرة اللي فاتت',
                        '${s.itemsCount} items · about ${Jb.money(s.goodsEstimate, currency)} · no captain last time'),
                    style: Jb.t(12.5, c: Jb.sub)),
              ]),
            ),
          ]),
          const SizedBox(height: 10),
          JbButton(key: const ValueKey('jb-saved-retry'), text: tr('جرّب تاني', 'Try again'), icon: Icons.refresh_rounded, height: 44, busy: _retrying, onTap: () => _retry(s)),
        ]),
      );
}
