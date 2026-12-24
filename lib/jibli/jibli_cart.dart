import 'package:flutter/foundation.dart';

import 'jibli_models.dart';

/// One line of the basket: a product of the store's list, or what he wrote himself (with a photo and his own
/// estimate, «حاجة مش في القائمة»).
class JibliLine {
  JibliLine.product(JibliProduct p, {this.qty = 1})
      : product = p,
        name = p.name,
        estimate = p.price,
        source = 'store';

  JibliLine.free({required this.name, this.qty = 1, this.estimate, this.photoId, this.photoUrl, this.localPath, this.source = 'store'}) : product = null;

  final JibliProduct? product;
  String name;
  int qty;

  /// the unit price: the Taxista price, or his estimate (empty → the city's off-list price)
  num? estimate;
  String? photoId;
  String? photoUrl;

  /// the photo on this phone (the thumbnail before and after it went up)
  String? localPath;

  /// store = the store itself · near = any shop near (the captain pays, receipt)
  String source;

  bool get free => product == null;

  num unit(num offListPrice) => estimate ?? offListPrice;

  Map<String, Object?> body(String mode) => product != null
      ? {'item_id': product!.id, 'qty': qty}
      : {
          'name': name,
          'qty': qty,
          if (estimate != null) 'estimate': estimate,
          if (photoId != null) 'photo_id': photoId,
          'source': mode == 'near' ? 'near' : source,
        };
}

/// The basket of one store (or of «أي محل قريب»). It stays while the app lives, so going back to the list and in
/// again keeps it; after «ما لقيناش كابتن» the server keeps the order's own basket for the one-tap retry.
class JibliCart extends ChangeNotifier {
  JibliCart({required this.mode, this.store, this.rules = const JibliRules()});

  final String mode;
  final JibliStore? store;
  JibliRules rules;
  final List<JibliLine> lines = [];
  String note = '';

  /// «أي محل قريب»: who pays the shop. null = the captain, `paid` = he paid already, `transfer` = when the captain is there
  String? goodsBy;

  /// the choice exists here
  bool get mayPayStore => mode == 'near' && rules.selfPayMax > rules.goodsCap;

  /// dearer than what a captain pays from his pocket
  bool get dear => mayPayStore && estimate > rules.goodsCap;
  bool get needsGoodsBy => dear && goodsBy == null;

  void setGoodsBy(String? by) {
    goodsBy = by;
    notifyListeners();
  }

  static final Map<String, JibliCart> _kept = {};

  /// the basket kept for this store (or for «أي محل قريب»)
  static JibliCart of({required String mode, JibliStore? store, JibliRules rules = const JibliRules()}) {
    final key = mode == 'near' ? 'near' : 'store-${store?.id}';
    final c = _kept.putIfAbsent(key, () => JibliCart(mode: mode, store: store, rules: rules));
    c.rules = rules;
    return c;
  }

  /// after an order went out: the next one starts empty
  static void forget(JibliCart c) {
    _kept.removeWhere((_, v) => identical(v, c));
  }

  @visibleForTesting
  static void forgetAll() => _kept.clear();

  JibliLine? lineOf(JibliProduct p) {
    for (final l in lines) {
      if (l.product?.id == p.id) return l;
    }
    return null;
  }

  int qtyOf(JibliProduct p) => lineOf(p)?.qty ?? 0;

  bool get full => lines.length >= rules.maxItems;

  void add(JibliProduct p) {
    final l = lineOf(p);
    if (l != null) {
      if (l.qty < 99) l.qty++;
    } else {
      if (full) return;
      lines.add(JibliLine.product(p));
    }
    notifyListeners();
  }

  void remove(JibliProduct p) {
    final l = lineOf(p);
    if (l == null) return;
    if (l.qty > 1) {
      l.qty--;
    } else {
      lines.remove(l);
    }
    notifyListeners();
  }

  void addLine(JibliLine l) {
    if (full) return;
    lines.add(l);
    notifyListeners();
  }

  void replaceLine(JibliLine old, JibliLine l) {
    final i = lines.indexOf(old);
    if (i < 0) return addLine(l);
    lines[i] = l;
    notifyListeners();
  }

  void removeLine(JibliLine l) {
    lines.remove(l);
    notifyListeners();
  }

  void setQty(JibliLine l, int qty) {
    if (qty <= 0) return removeLine(l);
    l.qty = qty.clamp(1, 99);
    notifyListeners();
  }

  void clear() {
    lines.clear();
    note = '';
    goodsBy = null;
    notifyListeners();
  }

  int get count => lines.length;
  bool get isEmpty => lines.isEmpty;

  /// the goods, roughly (what the hold is built on)
  num get estimate => lines.fold<num>(0, (s, l) => s + l.unit(rules.offListPrice) * l.qty);

  /// the goods limit of this basket: the store's own, else the country's
  num get cap => mayPayStore ? rules.selfPayMax : (store?.goodsCap ?? rules.goodsCap);

  bool get overCap => estimate > cap;

  List<Map<String, Object?>> items() => [for (final l in lines) l.body(mode)];
}
