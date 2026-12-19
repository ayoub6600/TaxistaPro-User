import 'package:flutter/material.dart';

import '../functions/intercity_api.dart' show IcPlace;
import '../functions/tr.dart';
import '../widgets/glass.dart';
import 'jibli_actions.dart';
import 'jibli_api.dart';
import 'jibli_cart.dart';
import 'jibli_checkout_page.dart';
import 'jibli_models.dart';
import 'jibli_ui.dart';

/// One line of «اطلبه مرة ثانية»: what he had, and what it is today.
class JibliAgainLine {
  const JibliAgainLine({required this.name, required this.qty, this.product, this.was, this.estimate, this.photo = '', this.dropped = false});

  final String name;
  final int qty;

  /// the store's item today (its price is today's)
  final JibliProduct? product;

  /// the unit price on the old order, when it changed («السعر تبدّل: كان 12»)
  final num? was;

  /// a line he wrote himself: his estimate again
  final num? estimate;
  final String photo;

  /// no longer in the store's list («ما عادش في المحل · شلناه»)
  final bool dropped;

  bool get changed => was != null;
}

/// «اطلبه مرة ثانية» of a finished «جيب لي» order (board F, answer 20): the same basket at today's prices. An order
/// that found no captain is booked again by the server («جرّب تاني», the hold and the basket it kept); a delivered
/// one is rebuilt here from the store's list today, shown in a sheet, then goes to «أكّد طلبك» like a new basket.
class JibliAgain {
  JibliAgain._();

  /// what he ordered (what the captain added and he approved too; not what he declined or what was swapped away)
  static List<JibliItem> wanted(JibliOrder o) => [for (final i in o.items) if (i.approval != 'declined' && i.state != 'replaced' && i.approval != 'pending') i];

  static String _key(String s) => s.trim().replaceAll(RegExp(r'\s+'), ' ');

  /// the old order's lines against the store's list today
  static List<JibliAgainLine> lines(JibliOrder o, JibliCatalog? catalog) {
    final byName = {for (final p in catalog?.items ?? const <JibliProduct>[]) _key(p.name): p};
    final byId = {for (final p in catalog?.items ?? const <JibliProduct>[]) p.id: p};
    final out = <JibliAgainLine>[];
    for (final i in wanted(o)) {
      final near = i.source == 'near' || o.mode == 'near';
      if (near) {
        out.add(JibliAgainLine(name: i.name, qty: i.qty, estimate: i.unitEstimate > 0 ? i.unitEstimate : null, photo: i.photo));
        continue;
      }
      final p = (i.itemId != null ? byId[i.itemId] : null) ?? byName[_key(i.name)];
      if (p != null) {
        out.add(JibliAgainLine(name: p.name, qty: i.qty, product: p, photo: p.photo, was: i.unitEstimate > 0 && i.unitEstimate != p.price ? i.unitEstimate : null));
      } else if (i.itemId != null) {
        // it was on the store's list and is not any more
        out.add(JibliAgainLine(name: i.name, qty: i.qty, dropped: true));
      } else {
        // a line he wrote himself: the store is asked again
        out.add(JibliAgainLine(name: i.name, qty: i.qty, estimate: i.unitEstimate > 0 ? i.unitEstimate : null, photo: i.photo));
      }
    }
    return out;
  }

  /// the lines into the store's basket (emptied first)
  static JibliCart fill(JibliCart cart, List<JibliAgainLine> lines) {
    cart.clear();
    for (final l in lines) {
      if (l.dropped) continue;
      if (l.product != null) {
        cart.addLine(JibliLine.product(l.product!, qty: l.qty));
      } else {
        cart.addLine(JibliLine.free(name: l.name, qty: l.qty, estimate: l.estimate, photoUrl: l.photo.isEmpty ? null : l.photo, source: cart.mode == 'near' ? 'near' : 'store'));
      }
    }
    return cart;
  }

  static IcPlace? _place(JbPoint? p, String address) => p == null ? null : IcPlace(p.lat, p.lng, address);

  /// tests watch where it goes
  static Future<void> Function(BuildContext context, JibliHome home, JibliCart cart, IcPlace here, IcPlace? point) checkout =
      (c, home, cart, here, point) => JibliCheckoutPage.open(c, home: home, cart: cart, here: here, point: point);

  static Future<void> open(BuildContext context, JibliOrder o) async {
    if (o.canRetry) {
      await JibliActions.retry(context, o.id, currency: o.money.currency);
      return;
    }
    final here = _place(o.drop, o.dropAddress);
    if (here == null) return JibliActions.say(context, tr('ما قدرناش نجيبوا الطلب. جرّب من «جيب لي».', 'Could not load the order. Try from «Bring me».'));
    final homeA = await JibliApi.instance.home(here.lat, here.lng);
    if (!context.mounted) return;
    final home = homeA.ok ? JibliHome.of(homeA.data) : null;
    if (home == null || !home.enabled) return JibliActions.say(context, homeA.ok ? tr('«جيب لي» مش متاح في مكانك توّا.', '«Bring me» is not open where you are now.') : homeA.message);
    JibliCatalog? catalog;
    JibliStore? store;
    if (o.mode == 'store') {
      if (o.storeId == null) return;
      final s = await JibliApi.instance.store(o.storeId!, lat: here.lat, lng: here.lng);
      if (!context.mounted) return;
      if (!s.ok) return JibliActions.say(context, s.message.isEmpty ? tr('المحل هذا مش متاح توّا.', 'This store is not available now.') : s.message);
      catalog = JibliCatalog.of(s.data);
      store = catalog.store;
    }
    final list = lines(o, catalog);
    final go = await _confirm(context, o, list, home.currency);
    if (go != true || !context.mounted) return;
    final cart = fill(JibliCart.of(mode: o.mode, store: store, rules: home.rules), list);
    if (cart.isEmpty) return JibliActions.say(context, tr('ما بقى حتى صنف من السلة في المحل.', 'Nothing of the basket is in the store any more.'));
    await checkout(context, home, cart, here, o.mode == 'near' ? _place(o.point, o.pointAddress) : null);
  }

  static Future<bool?> _confirm(BuildContext context, JibliOrder o, List<JibliAgainLine> list, String cur) => showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (c) => GlassSheetFrame(
          child: Directionality(
            textDirection: appRtl ? TextDirection.rtl : TextDirection.ltr,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(tr('نفس السلة من ${o.placeName}؟', 'The same basket from ${o.placeName}?'), key: const ValueKey('jb-again-title'), style: Jb.t(19, w: FontWeight.w900)),
              Text(tr('بأسعار اليوم. تقدر تبدّل قبل ما تطلب.', 'At today\'s prices. You can change it before ordering.'), style: Jb.t(13, c: Jb.sub)),
              const SizedBox(height: 12),
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  for (final l in list)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(children: [
                        JbPhoto(url: l.photo, size: 40, radius: 12, emoji: '🛍', background: Jb.box),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${l.name}${l.qty > 1 ? ' ×${l.qty}' : ''}',
                                style: Jb.t(14, w: FontWeight.w800, c: l.dropped ? Jb.grey : Jb.ink).copyWith(decoration: l.dropped ? TextDecoration.lineThrough : null)),
                            if (l.dropped)
                              Text(tr('ما عادش في المحل · شلناه', 'No longer in the store · removed'), style: Jb.t(12, c: Jb.red))
                            else if (l.changed)
                              Text(tr('السعر تبدّل: كان ${Jb.two(l.was!)}', 'The price changed: was ${Jb.two(l.was!)}'), style: Jb.t(12, c: Jb.amber)),
                          ]),
                        ),
                        if (!l.dropped)
                          Text(l.product != null ? Jb.money(l.product!.price * l.qty, cur) : (l.estimate == null ? '' : tr('تقريبًا ${Jb.money(l.estimate! * l.qty, cur)}', 'about ${Jb.money(l.estimate! * l.qty, cur)}')),
                              style: Jb.t(13, w: FontWeight.w900)),
                      ]),
                    ),
                ]),
              ),
              const SizedBox(height: 14),
              JbButton(key: const ValueKey('jb-again-go'), text: tr('كمّل للطلب', 'Continue to order'), onTap: () => Navigator.of(c).pop(true)),
              const SizedBox(height: 8),
              JbButton(text: tr('مش توّا', 'Not now'), style: JbButtonStyle.plain, onTap: () => Navigator.of(c).pop(false)),
            ]),
          ),
        ),
      );
}
