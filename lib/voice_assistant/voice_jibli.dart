import 'package:flutter/material.dart';

import '../jibli/jibli_models.dart';
import '../jibli/jibli_ui.dart';
import 'voice_assistant_api.dart';
import 'voice_route_map.dart';

/// «جيب لي» by voice (owner 2026-12-19): what the server says the screen shows while the assistant fills a basket —
/// the kinds of stores, the stores of a kind, the store's items, the basket and its total, then the drop and the money.
/// Every card can be tapped as well as said; a tap goes back to the talk as a «pick». Since 2026-12-19: «تقصد هذا؟» with
/// the cards of what he may have meant, the place it comes to on a small map («تقصد هنا صح؟»), and before the yes the
/// store → his place on the map with the totals.
class VoiceJibliView {
  const VoiceJibliView({
    this.step = '',
    this.kinds = const [],
    this.stores = const [],
    this.store,
    this.items = const [],
    this.basket = const [],
    this.goods = 0,
    this.cap,
    this.mode = 'store',
    this.point = '',
    this.drop = '',
    this.dropKind = '',
    this.pay,
    this.fare,
    this.toPay,
    this.orderId,
    this.currency = 'LYD',
    this.sure,
    this.sureKind = '',
    this.pin,
    this.which,
    this.from,
    this.dropAt,
  });

  /// the talk's step without «jibli_»: kind | store | items | more | free | place | drop | pay | confirm | placed …
  final String step;
  final List<VoiceJibliKind> kinds;
  final List<JibliStore> stores;
  final JibliStore? store;
  final List<JibliProduct> items;
  final List<VoiceJibliLine> basket;
  final num goods;
  final num? cap;

  /// store | near («مكان ثاني»: any store near [point])
  final String mode;
  final String point;

  /// where it comes (his place, his home, a place he named) and how he pays (wallet | cash), once known
  final String drop, dropKind;
  final String? pay;
  final num? fare, toPay;
  final int? orderId;
  final String currency;

  /// «تقصد هنا صح؟»: the place on the small map (here | home | work | place)
  final VoicePlace? sure;
  final String sureKind;

  /// home | work: not saved yet, «حدّد مكان الحوش» opens the map to set it
  final String? pin;

  /// «تقصد هذا؟»: the cards of what he may have meant
  final VoiceJibliWhich? which;

  /// where the captain buys (the store's door, or the place he named) and where it comes: the from → to card
  final VoicePlace? from, dropAt;

  /// what he pays, about: the server's own sum, else the goods and the delivery
  num? get total => toPay ?? (fare == null ? null : goods + fare!);

  static VoiceJibliView? parse(Object? v) {
    if (v is! Map) return null;
    final quote = jbMap(v['quote']);
    final drop = jbMap(v['drop']);
    final sure = jbMap(v['sure']);
    return VoiceJibliView(
      step: jbStr(v['step']),
      kinds: [for (final k in jbMaps(v['kinds'])) VoiceJibliKind.of(k)],
      stores: [for (final s in jbMaps(v['stores'])) JibliStore.of(s)],
      store: v['store'] is Map ? JibliStore.of(v['store'] as Map) : null,
      items: [for (final i in jbMaps(v['items'])) JibliProduct.of(i)],
      basket: [for (final l in jbMaps(v['basket'])) VoiceJibliLine.of(l)],
      goods: jbNum0(v['goods']),
      cap: jbNum(v['cap']),
      mode: jbStr(v['mode']).isEmpty ? 'store' : jbStr(v['mode']),
      point: jbStr(jbMap(v['point'])['name']),
      drop: jbStr(drop['name']),
      dropKind: jbStr(drop['kind']),
      pay: jbStr(v['pay']).isEmpty ? null : jbStr(v['pay']),
      fare: jbNum(quote['fare']),
      toPay: jbNum(quote['to_pay']),
      orderId: jbInt(v['order_id']),
      currency: jbStr(v['currency']).isEmpty ? 'LYD' : jbStr(v['currency']),
      sure: VoicePlace.parse(v['sure']),
      sureKind: jbStr(sure['kind']),
      pin: jbStr(v['pin']).isEmpty ? null : jbStr(v['pin']),
      which: VoiceJibliWhich.parse(v['which']),
      from: VoicePlace.parse(v['from']),
      dropAt: VoicePlace.parse(v['drop']),
    );
  }
}

/// «تقصد هذا؟» (owner 2026-12-19): up to three items (or stores) the words sound like, in the order of «الأول», «الثاني»
class VoiceJibliWhich {
  const VoiceJibliWhich({required this.type, this.items = const [], this.stores = const []});

  /// item | store
  final String type;
  final List<JibliProduct> items;
  final List<JibliStore> stores;

  int get length => type == 'store' ? stores.length : items.length;

  static VoiceJibliWhich? parse(Object? v) {
    if (v is! Map) return null;
    final w = VoiceJibliWhich(
      type: jbStr(v['type']) == 'store' ? 'store' : 'item',
      items: [for (final i in jbMaps(v['items'])) JibliProduct.of(i)],
      stores: [for (final s in jbMaps(v['stores'])) JibliStore.of(s)],
    );
    return w.length == 0 ? null : w;
  }
}

class VoiceJibliKind {
  const VoiceJibliKind({required this.key, required this.id, required this.name, this.stores = 0});

  factory VoiceJibliKind.of(Map k) => VoiceJibliKind(key: jbStr(k['key']), id: jbInt(k['id']) ?? 0, name: jbStr(k['name']), stores: jbInt(k['stores']) ?? 0);

  /// food | pharmacy | parts | tyres | other
  final String key;
  final int id;
  final String name;
  final int stores;
}

class VoiceJibliLine {
  const VoiceJibliLine({this.id, required this.name, this.qty = 1, this.price = 0, this.total = 0, this.free = false});

  factory VoiceJibliLine.of(Map l) => VoiceJibliLine(
      id: jbInt(l['id']), name: jbStr(l['name']), qty: jbInt(l['qty']) ?? 1, price: jbNum0(l['price']), total: jbNum0(l['total']), free: l['free'] == true);

  /// null: his own words, for the captain to look for
  final int? id;
  final String name;
  final int qty;
  final num price, total;
  final bool free;
}

/// The cards under the assistant's line: glass on the page's sky, Taxista blue, light (no blur, no shadows piled up).
class VoiceJibliPanel extends StatelessWidget {
  const VoiceJibliPanel({super.key, required this.view, required this.onPick, this.enabled = true});

  final VoiceJibliView view;

  /// kind | store | item | other, and its id
  final void Function(String type, int id) onPick;
  final bool enabled;

  static const _glass = BoxDecoration(
    gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xF2FFFFFF), Color(0xD9F4F8FF)]),
    borderRadius: BorderRadius.all(Radius.circular(22)),
    border: Border.fromBorderSide(BorderSide(color: Color(0x331677FF))),
    boxShadow: [BoxShadow(color: Color(0x0F0B2A5B), blurRadius: 18, offset: Offset(0, 6))],
  );

  @override
  Widget build(BuildContext context) {
    final v = view;
    final asking = v.which != null;
    final route = v.step == 'confirm' && v.from != null && v.dropAt != null;
    final parts = <Widget>[
      if (asking) _which(v),
      if (v.sure != null) _sure(v),
      if (route) _route(v),
      if (v.kinds.isNotEmpty && !asking) _kinds(v),
      if (v.stores.isNotEmpty && !asking) _stores(v),
      if ((v.store != null || v.mode == 'near') && !route) _storeHead(v),
      if (v.items.isNotEmpty && v.orderId == null && !asking && v.sure == null && !route) _items(v),
      if (v.basket.isNotEmpty) _basket(v),
    ];
    if (parts.isEmpty) return const SizedBox.shrink();
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      child: Container(
        key: ValueKey('voice-jibli-${v.step}-${v.store?.id}-${v.basket.length}'),
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: _glass,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, w) in parts.indexed) ...[if (i > 0) const SizedBox(height: 12), w],
        ]),
      ),
    );
  }

  Widget _title(String text) => Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(text, style: Jb.t(14, w: FontWeight.w800, c: Jb.sub)));

  Widget _tap({required Key key, required String label, required VoidCallback onTap, required Widget child}) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(key: key, borderRadius: BorderRadius.circular(16), onTap: enabled ? onTap : null, child: child),
        ),
      );

  Widget _kinds(VoiceJibliView v) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _title('اختار نوع المحل، ولا قوله'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final k in v.kinds)
            _tap(
              key: ValueKey('voice-jibli-kind-${k.key}'),
              label: k.name,
              onTap: () => onPick('kind', k.id),
              child: _chip(Jb.kindEmoji(k.name), k.name, Jb.kindColor(k.name)),
            ),
          _tap(
            key: const ValueKey('voice-jibli-kind-other'),
            label: 'مكان ثاني',
            onTap: () => onPick('other', 0),
            child: _chip('📍', 'مكان ثاني', Jb.blueBg),
          ),
        ]),
      ]);

  Widget _chip(String emoji, String text, Color bg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0x221677FF))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(emoji, style: const TextStyle(fontSize: 18, fontFamilyFallback: Jb.emojiFonts)),
          const SizedBox(width: 6),
          Text(text, style: Jb.t(15, w: FontWeight.w800, c: Jb.navy)),
        ]),
      );

  Widget _stores(VoiceJibliView v) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _title('قول اسم المحل، ولا «الأول»، ولا اضغط عليه'),
        for (final (i, s) in v.stores.indexed) ...[
          if (i > 0) const SizedBox(height: 8),
          _tap(
            key: ValueKey('voice-jibli-store-${s.id}'),
            label: '${i + 1}. ${s.name}${s.openNow ? '' : '، مسكّر'}',
            onTap: () => onPick('store', s.id),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: .85), borderRadius: BorderRadius.circular(16), border: Border.all(color: Jb.line)),
              child: Row(children: [
                CircleAvatar(radius: 13, backgroundColor: Jb.blue, child: Text('${i + 1}', style: Jb.t(13, w: FontWeight.w900, c: Colors.white, h: 1))),
                const SizedBox(width: 10),
                JbPhoto(url: s.photo, size: 44, emoji: Jb.kindEmoji(s.kind), background: Jb.kindColor(s.kind)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Jb.t(15.5, w: FontWeight.w800, c: Jb.navy)),
                    Text([if (s.km != null) '${s.km} كم', if (!s.openNow) 'مسكّر توا' else if (s.hours.isNotEmpty) s.hours].join(' · '),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: Jb.t(12.5, w: FontWeight.w600, c: s.openNow ? Jb.sub : Jb.red)),
                  ]),
                ),
              ]),
            ),
          ),
        ],
      ]);

  /// «تقصد هذا؟»: each card with its photo, name and price (a store: its kind and distance); a tap picks it
  Widget _which(VoiceJibliView v) {
    final w = v.which!;
    final many = w.length > 1;
    Widget row(int i, String label, String key, Widget photo, String name, String sub, VoidCallback onTap) => _tap(
          key: ValueKey(key),
          label: label,
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: i == 0 ? Jb.blue : Jb.line, width: i == 0 ? 1.5 : 1)),
            child: Row(children: [
              if (many) ...[
                CircleAvatar(radius: 13, backgroundColor: Jb.blue, child: Text('${i + 1}', style: Jb.t(13, w: FontWeight.w900, c: Colors.white, h: 1))),
                const SizedBox(width: 10),
              ],
              photo,
              const SizedBox(width: 10),
              Expanded(child: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: Jb.t(15, w: FontWeight.w800, c: Jb.navy, h: 1.25))),
              if (sub.isNotEmpty) ...[const SizedBox(width: 8), Text(sub, maxLines: 1, style: Jb.t(14, w: FontWeight.w900, c: Jb.blue))],
            ]),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _title(many ? 'تقصد أنهي واحد؟ قول «الأول» ولا «الثاني»، ولا اضغط عليه' : 'تقصد هذا؟'),
      for (var i = 0; i < w.length; i++) ...[
        if (i > 0) const SizedBox(height: 8),
        if (w.type == 'store')
          row(i, '${many ? '${i + 1}. ' : ''}${w.stores[i].name}', 'voice-jibli-which-store-${w.stores[i].id}',
              JbPhoto(url: w.stores[i].photo, size: 48, emoji: Jb.kindEmoji(w.stores[i].kind), background: Jb.kindColor(w.stores[i].kind)),
              w.stores[i].name, w.stores[i].km == null ? '' : '${w.stores[i].km} كم', () => onPick('store', w.stores[i].id))
        else
          row(i, '${many ? '${i + 1}. ' : ''}${w.items[i].name}، ${Jb.money(w.items[i].price, v.currency)}', 'voice-jibli-which-item-${w.items[i].id}',
              JbPhoto(url: w.items[i].photo, size: 48, radius: 12, emoji: '🛍'), w.items[i].name, Jb.money(w.items[i].price, v.currency),
              () => onPick('item', w.items[i].id)),
      ],
    ]);
  }

  /// «تقصد هنا صح؟»: the place on a small still map, its name and address under it
  Widget _sure(VoiceJibliView v) {
    final p = v.sure!;
    final (emoji, what) = switch (v.sureKind) { 'here' => ('📍', 'مكانك'), 'home' => ('🏠', 'حوشك'), 'work' => ('💼', 'خدمتك'), _ => ('📍', p.name) };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _title('توصلك هنا'),
      VoiceRouteMap(key: const ValueKey('voice-jibli-sure-map'), order: VoiceOrder(to: p), height: 150),
      const SizedBox(height: 8),
      _placeLine(emoji, what, p.address == what ? '' : p.address),
    ]);
  }

  /// before the yes: from the store to his place, on the map
  Widget _route(VoiceJibliView v) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        VoiceRouteMap(key: const ValueKey('voice-jibli-route-map'), order: VoiceOrder(from: v.from, to: v.dropAt), height: 150),
        const SizedBox(height: 8),
        _placeLine('🛍', 'من', v.from!.name),
        const SizedBox(height: 4),
        _placeLine('📍', 'لين', v.drop.isEmpty ? v.dropAt!.text : v.drop),
      ]);

  Widget _placeLine(String emoji, String what, String detail) => Row(children: [
        Text(emoji, style: const TextStyle(fontSize: 16, fontFamilyFallback: Jb.emojiFonts)),
        const SizedBox(width: 6),
        Text(what, style: Jb.t(14, w: FontWeight.w900, c: Jb.navy)),
        if (detail.isNotEmpty) ...[
          const SizedBox(width: 6),
          Expanded(child: Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: Jb.t(13, w: FontWeight.w600, c: Jb.sub))),
        ],
      ]);

  Widget _storeHead(VoiceJibliView v) {
    final s = v.store;
    final name = s?.name ?? (v.point.isEmpty ? 'محل قريب' : 'محل قريب من ${v.point}');
    return Row(children: [
      JbPhoto(url: s?.photo ?? '', size: 38, emoji: s == null ? '📍' : Jb.kindEmoji(s.kind), background: s == null ? Jb.blueBg : Jb.kindColor(s.kind), radius: 11),
      const SizedBox(width: 10),
      Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Jb.t(16, w: FontWeight.w900, c: Jb.navy))),
      if (v.cap != null) Text('الحد ${Jb.money(v.cap!, v.currency)}', style: Jb.t(12, w: FontWeight.w700, c: Jb.sub)),
    ]);
  }

  Widget _items(VoiceJibliView v) => SizedBox(
        height: 132,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: v.items.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) {
            final it = v.items[i];
            return _tap(
              key: ValueKey('voice-jibli-item-${it.id}'),
              label: '${it.name}، ${Jb.money(it.price, v.currency)}',
              onTap: () => onPick('item', it.id),
              child: Container(
                width: 104,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: .9), borderRadius: BorderRadius.circular(16), border: Border.all(color: Jb.line)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  JbPhoto(url: it.photo, width: 88, height: 40, radius: 10, emoji: '🛍'),
                  const SizedBox(height: 4),
                  Expanded(child: Text(it.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: Jb.t(12, w: FontWeight.w700, c: Jb.navy, h: 1.25))),
                  Text(Jb.money(it.price, v.currency), maxLines: 1, style: Jb.t(12.5, w: FontWeight.w900, c: Jb.blue, h: 1.1)),
                ]),
              ),
            );
          },
        ),
      );

  Widget _basket(VoiceJibliView v) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .92), borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0x331677FF))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Text('🧺', style: TextStyle(fontSize: 18, fontFamilyFallback: Jb.emojiFonts)),
            const SizedBox(width: 6),
            Expanded(child: Text('السلة', style: Jb.t(15, w: FontWeight.w900, c: Jb.navy))),
            Text('تقريبًا ${Jb.money(v.goods, v.currency)}', key: const ValueKey('voice-jibli-goods'), style: Jb.t(15, w: FontWeight.w900, c: Jb.blue)),
          ]),
          const SizedBox(height: 6),
          for (final l in v.basket)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [
                Text('${l.qty}×', style: Jb.t(13.5, w: FontWeight.w900, c: Jb.blue)),
                const SizedBox(width: 6),
                Expanded(child: Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Jb.t(13.5, w: FontWeight.w700, c: Jb.ink))),
                if (l.free) Padding(padding: const EdgeInsetsDirectional.only(end: 6), child: Text('الكابتن يدوّر عليها', style: Jb.t(11, w: FontWeight.w700, c: Jb.amber))),
                Text(Jb.money(l.total, v.currency), style: Jb.t(13, w: FontWeight.w700, c: Jb.sub)),
              ]),
            ),
          if (v.drop.isNotEmpty || v.pay != null) ...[
            const Divider(height: 14, color: Jb.line),
            if (v.fare != null) _kv('التوصيل', Jb.money(v.fare!, v.currency)),
            if (v.drop.isNotEmpty) _kv('توصلك', v.drop),
            if (v.pay != null) _kv('الدفع', v.pay == 'cash' ? 'كاش للكابتن' : 'من المحفظة'),
            if (v.step == 'confirm' && v.total != null) ...[
              const SizedBox(height: 4),
              Row(key: const ValueKey('voice-jibli-total'), children: [
                Text('المجموع تقريبًا', style: Jb.t(14.5, w: FontWeight.w900, c: Jb.navy)),
                const Spacer(),
                Text(Jb.money(v.total!, v.currency), style: Jb.t(15.5, w: FontWeight.w900, c: Jb.blue)),
              ]),
            ],
          ],
        ]),
      );

  Widget _kv(String k, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Text(k, style: Jb.t(13, w: FontWeight.w700, c: Jb.sub)),
          const Spacer(),
          Flexible(child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: Jb.t(13, w: FontWeight.w800, c: Jb.navy))),
        ]),
      );
}
