/// «جيب لي» as the server says it (docs/jibli_api.md on the server's feature/jibli). Every reader is
/// forgiving: a missing field is empty, never a crash.
library;

import '../functions/tr.dart';

num? jbNum(Object? v) => v is num ? v : num.tryParse('${v ?? ''}');
num jbNum0(Object? v) => jbNum(v) ?? 0;
int? jbInt(Object? v) => jbNum(v)?.toInt();
String jbStr(Object? v) => v == null ? '' : '$v'.trim();
List<Map> jbMaps(Object? v) => [for (final e in (v is List ? v : const [])) if (e is Map) e];
Map jbMap(Object? v) => v is Map ? v : const {};

/// a place of the order on the map (the store, the point he set, his door)
class JbPoint {
  const JbPoint(this.lat, this.lng);

  final double lat;
  final double lng;

  /// null when the server sent no place (or 0,0)
  static JbPoint? of(Object? v) {
    final m = jbMap(v);
    final lat = jbNum(m['lat'])?.toDouble(), lng = jbNum(m['lng'])?.toDouble();
    if (lat == null || lng == null || (lat == 0 && lng == 0)) return null;
    return JbPoint(lat, lng);
  }

  @override
  bool operator ==(Object other) => other is JbPoint && other.lat == lat && other.lng == lng;

  @override
  int get hashCode => Object.hash(lat, lng);
}

class JibliRules {
  const JibliRules({
    this.goodsCap = 100,
    this.reservePct = 20,
    this.serviceFee = 3,
    this.offListPrice = 10,
    this.nearRadiusM = 500,
    this.searchMinutes = 5,
    this.maxItems = 30,
  });

  factory JibliRules.of(Map r) => JibliRules(
        goodsCap: jbNum(r['goods_cap']) ?? 100,
        reservePct: jbNum(r['reserve_pct']) ?? 20,
        serviceFee: jbNum(r['service_fee']) ?? 3,
        offListPrice: jbNum(r['off_list_price']) ?? 10,
        nearRadiusM: jbInt(r['near_radius_m']) ?? 500,
        searchMinutes: jbInt(r['search_minutes']) ?? 5,
        maxItems: jbInt(r['max_items']) ?? 30,
      );

  final num goodsCap;
  final num reservePct;
  final num serviceFee;
  final num offListPrice;
  final int nearRadiusM;
  final int searchMinutes;
  final int maxItems;
}

/// a partner store («محلاتنا»)
class JibliStore {
  const JibliStore({
    required this.id,
    required this.name,
    this.kindId,
    this.kind = '',
    this.photo = '',
    this.address = '',
    this.lat,
    this.lng,
    this.km,
    this.openNow = true,
    this.hours = '',
    this.badge = '',
    this.goodsCap,
  });

  factory JibliStore.of(Map s) {
    final h = jbMap(s['hours']);
    // the server sends `today` (and the contract a `label`); an unset week = always open
    final hours = jbStr(h['label']).isNotEmpty ? jbStr(h['label']) : jbStr(h['today']);
    return JibliStore(
      id: jbInt(s['id']) ?? 0,
      name: jbStr(s['name']),
      kindId: jbInt(s['kind_id']),
      kind: jbStr(s['kind']),
      photo: jbStr(s['photo']),
      address: jbStr(s['address']),
      lat: jbNum(s['lat'])?.toDouble(),
      lng: jbNum(s['lng'])?.toDouble(),
      km: jbNum(s['km']),
      openNow: h['open_now'] != false,
      hours: hours,
      badge: jbStr(s['badge']),
      goodsCap: (jbNum(s['goods_cap']) ?? 0) > 0 ? jbNum(s['goods_cap']) : null,
    );
  }

  final int id;
  final String name;
  final int? kindId;
  final String kind;
  final String photo;
  final String address;
  final double? lat;
  final double? lng;
  final num? km;
  final bool openNow;
  final String hours;
  final String badge;

  /// this store's own goods limit (the parts store 400); null = the country's
  final num? goodsCap;
}

/// the last basket that found no captain (24 h): one tap books it again
class JibliSaved {
  const JibliSaved({required this.orderId, this.mode = 'store', this.storeId, this.itemsCount = 0, this.goodsEstimate = 0});

  static JibliSaved? of(Object? v) {
    if (v is! Map || jbInt(v['order_id']) == null) return null;
    return JibliSaved(
        orderId: jbInt(v['order_id'])!, mode: jbStr(v['mode']), storeId: jbInt(v['store_id']), itemsCount: jbInt(v['items_count']) ?? 0, goodsEstimate: jbNum0(v['goods_estimate']));
  }

  final int orderId;
  final String mode;
  final int? storeId;
  final int itemsCount;
  final num goodsEstimate;
}

/// May this rider (home) or this basket (quote) pay cash at the door (§10). Null: a server without cash.
class JibliCash {
  const JibliCash({this.allowed = false, this.max = 0, this.why = '', this.code = ''});

  static JibliCash? of(Object? v) =>
      v is Map ? JibliCash(allowed: v['allowed'] == true, max: jbNum0(v['max']), why: jbStr(v['why']), code: jbStr(v['code'])) : null;

  final bool allowed;

  /// the goods a cash order may have (0 = cash off)
  final num max;

  /// the server's reason when not allowed
  final String why;

  /// off · banned · over_max (or the order's cash_off / cash_banned / cash_max)
  final String code;

  /// cash is closed in this country: nothing to say about it
  bool get off => code == 'off' || code == 'cash_off';
}

/// What the rider hands the captain at the door on a cash order (§10); «تقريبًا» until [exact].
class JibliToCollect {
  const JibliToCollect({required this.total, this.goods, this.delivery, this.serviceFee, this.exact = false});

  static JibliToCollect? of(Object? v) {
    if (v is Map) {
      final total = jbNum(v['total']);
      if (total == null) return null;
      return JibliToCollect(total: total, goods: jbNum(v['goods']), delivery: jbNum(v['delivery']), serviceFee: jbNum(v['service_fee']), exact: v['exact'] == true);
    }
    final n = jbNum(v);
    return n == null ? null : JibliToCollect(total: n);
  }

  final num total;
  final num? goods;
  final num? delivery;
  final num? serviceFee;
  final bool exact;
}

class JibliHome {
  const JibliHome({
    required this.enabled,
    this.name = 'جيب لي',
    this.city = '',
    this.currency = 'LYD',
    this.rules = const JibliRules(),
    this.kinds = const [],
    this.stores = const [],
    this.balance,
    this.saved,
    this.openOrderId,
    this.openOrderLabel = '',
    this.cash,
    this.tileName = '',
  });

  factory JibliHome.of(Map d) {
    final open = jbMap(d['open_order']);
    return JibliHome(
      enabled: d['enabled'] == true,
      name: jbStr(d['name']).isEmpty ? 'جيب لي' : jbStr(d['name']),
      city: jbStr(d['city']),
      currency: jbStr(d['currency']).isEmpty ? 'LYD' : jbStr(d['currency']),
      rules: JibliRules.of(jbMap(d['rules'])),
      kinds: [for (final k in jbMaps(d['kinds'])) if (jbInt(k['id']) != null) (jbInt(k['id'])!, jbStr(k['name']))],
      stores: [for (final s in jbMaps(d['stores'])) JibliStore.of(s)],
      balance: jbNum(jbMap(d['wallet'])['balance']),
      saved: JibliSaved.of(d['saved_basket']),
      openOrderId: jbInt(open['id']),
      openOrderLabel: jbStr(open['status_label']),
      cash: JibliCash.of(d['cash']),
      tileName: tr(jbStr(d['tile_name']), jbStr(d['tile_name_en']).isEmpty ? jbStr(d['tile_name']) : jbStr(d['tile_name_en'])),
    );
  }

  static const off = JibliHome(enabled: false);

  final bool enabled;
  final String name;
  final String city;
  final String currency;
  final JibliRules rules;
  final List<(int, String)> kinds;
  final List<JibliStore> stores;
  final num? balance;
  final JibliSaved? saved;
  final int? openOrderId;
  final String openOrderLabel;
  final JibliCash? cash;

  /// v1.2: the name of the home's «توصيل» button, the owner's from the admin (empty on an older server)
  final String tileName;
}

/// one product of a store's list (Taxista price, the crossed normal price)
class JibliProduct {
  const JibliProduct({required this.id, required this.name, this.category = '', this.photo = '', required this.price, this.normalPrice});

  factory JibliProduct.of(Map p) => JibliProduct(
      id: jbInt(p['id']) ?? 0,
      name: jbStr(p['name']),
      category: jbStr(p['category']),
      photo: jbStr(p['photo']),
      price: jbNum0(p['price']),
      normalPrice: jbNum(p['normal_price']));

  final int id;
  final String name;
  final String category;
  final String photo;
  final num price;
  final num? normalPrice;
}

class JibliCatalog {
  const JibliCatalog({required this.store, this.categories = const [], this.items = const []});

  factory JibliCatalog.of(Map d) => JibliCatalog(
        store: JibliStore.of(jbMap(d['store'])),
        categories: [for (final c in (d['categories'] is List ? d['categories'] as List : const [])) if (jbStr(c).isNotEmpty) jbStr(c)],
        items: [for (final i in jbMaps(d['items'])) JibliProduct.of(i)],
      );

  final JibliStore store;
  final List<String> categories;
  final List<JibliProduct> items;
}

/// what the hold will be (POST jibli/quote)
class JibliQuote {
  const JibliQuote({
    this.goodsEstimate = 0,
    this.reserve = 0,
    this.goodsHold = 0,
    this.delivery = 0,
    this.km,
    this.serviceFee = 0,
    this.fare = 0,
    this.hold = 0,
    this.balance = 0,
    this.availableAfter = 0,
    this.shortBy = 0,
    this.goodsCap = 100,
    this.currency = 'LYD',
    this.pay = 'wallet',
    this.cash,
    this.toPay,
  });

  factory JibliQuote.of(Map d) => JibliQuote(
        goodsEstimate: jbNum0(d['goods_estimate']),
        reserve: jbNum0(d['reserve']),
        goodsHold: jbNum0(d['goods_hold']),
        delivery: jbNum0(d['delivery']),
        km: jbNum(d['km']),
        serviceFee: jbNum0(d['service_fee']),
        fare: jbNum0(d['fare']),
        hold: jbNum0(d['hold']),
        balance: jbNum0(d['balance']),
        availableAfter: jbNum0(d['available_after']),
        shortBy: jbNum0(d['short_by']),
        goodsCap: jbNum(d['goods_cap']) ?? 100,
        currency: jbStr(d['currency']).isEmpty ? 'LYD' : jbStr(d['currency']),
        pay: jbStr(d['pay']) == 'cash' ? 'cash' : 'wallet',
        cash: JibliCash.of(d['cash']),
        toPay: jbNum(d['to_pay']),
      );

  final num goodsEstimate;
  final num reserve;
  final num goodsHold;
  final num delivery;
  final num? km;
  final num serviceFee;
  final num fare;
  final num hold;
  final num balance;
  final num availableAfter;
  final num shortBy;
  final num goodsCap;
  final String currency;

  /// wallet · cash
  final String pay;

  /// may this basket go cash (null: a server without cash)
  final JibliCash? cash;

  /// cash: «تقريبًا تدفع كاش للكابتن» (goods estimate + fare)
  final num? toPay;

  bool get isCash => pay == 'cash';

  /// what he pays the captain at the door, about
  num get cashTotal => toPay ?? goodsEstimate + fare;

  /// a cash order holds nothing: the wallet never stops it
  bool get enough => isCash || (shortBy <= 0 && balance >= hold);
}

class JibliItem {
  const JibliItem({
    required this.id,
    required this.name,
    this.qty = 1,
    this.unitEstimate = 0,
    this.estimate = 0,
    this.photo = '',
    this.source = 'store',
    this.state = 'waiting',
    this.approval = 'ok',
    this.addedBy = 'rider',
    this.replacesItemId,
    this.replacedByItemId,
    this.itemId,
    this.additionId,
    this.check = false,
  });

  factory JibliItem.of(Map i) => JibliItem(
        id: jbInt(i['id']) ?? 0,
        name: jbStr(i['name']),
        qty: jbInt(i['qty']) ?? 1,
        unitEstimate: jbNum0(i['unit_estimate']),
        estimate: jbNum0(i['estimate']),
        photo: jbStr(i['photo']),
        source: jbStr(i['source']).isEmpty ? 'store' : jbStr(i['source']),
        state: jbStr(i['state']).isEmpty ? 'waiting' : jbStr(i['state']),
        approval: jbStr(i['approval']).isEmpty ? 'ok' : jbStr(i['approval']),
        addedBy: jbStr(i['added_by']).isEmpty ? 'rider' : jbStr(i['added_by']),
        replacesItemId: jbInt(i['replaces_item_id']),
        replacedByItemId: jbInt(i['replaced_by_item_id']),
        itemId: jbInt(i['item_id']),
        additionId: jbInt(i['addition_id']),
        check: i['check'] == true,
      );

  final int id;
  final String name;
  final int qty;
  final num unitEstimate;
  final num estimate;
  final String photo;
  final String source;
  final String state;
  final String approval;
  final String addedBy;
  final int? replacesItemId;
  final int? replacedByItemId;

  /// the store's catalog item, when the server sends it
  final int? itemId;

  /// «زيد حاجة»: the addition this line came with (null = the first basket or the captain's own)
  final int? additionId;

  /// from an addition the store did not answer: the captain looks for it in the store
  final bool check;
}

/// a one-tap question from the captain: an item over the hold, or more money for the goods
class JibliAsk {
  const JibliAsk({required this.id, this.kind = 'item', this.itemId, this.amount = 0, this.note = '', this.status = 'asked'});

  factory JibliAsk.of(Map a) => JibliAsk(
      id: jbInt(a['id']) ?? 0, kind: jbStr(a['kind']), itemId: jbInt(a['item_id']), amount: jbNum0(a['amount']), note: jbStr(a['note']), status: jbStr(a['status']));

  final int id;
  final String kind;
  final int? itemId;
  final num amount;
  final String note;
  final String status;

  bool get open => status == 'asked';
}

class JibliReceipt {
  const JibliReceipt({required this.id, this.amount = 0, this.storeName = '', this.photo = ''});

  factory JibliReceipt.of(Map r) => JibliReceipt(id: jbInt(r['id']) ?? 0, amount: jbNum0(r['amount']), storeName: jbStr(r['store_name']), photo: jbStr(r['photo']));

  final int id;
  final num amount;
  final String storeName;
  final String photo;
}

class JibliMoney {
  const JibliMoney({
    this.currency = 'LYD',
    this.goodsEstimate = 0,
    this.goodsHold = 0,
    this.goodsCap = 100,
    this.delivery = 0,
    this.km,
    this.serviceFee = 0,
    this.fare = 0,
    this.held = 0,
    this.spentStore = 0,
    this.spentReceipts = 0,
    this.spentTotal = 0,
    this.leftForGoods = 0,
    this.paid,
    this.returned,
    this.finalGoods,
  });

  factory JibliMoney.of(Map m) {
    final spent = jbMap(m['spent']);
    final fin = m['final'] is Map ? m['final'] as Map : null;
    return JibliMoney(
      currency: jbStr(m['currency']).isEmpty ? 'LYD' : jbStr(m['currency']),
      goodsEstimate: jbNum0(m['goods_estimate']),
      goodsHold: jbNum0(m['goods_hold']),
      goodsCap: jbNum(m['goods_cap']) ?? 100,
      delivery: jbNum0(m['delivery']),
      km: jbNum(m['km']),
      serviceFee: jbNum0(m['service_fee']),
      fare: jbNum0(m['fare']),
      held: jbNum0(m['held']),
      spentStore: jbNum0(spent['store']),
      spentReceipts: jbNum0(spent['receipts']),
      spentTotal: jbNum0(spent['total']),
      leftForGoods: jbNum0(m['left_for_goods']),
      paid: fin == null ? null : jbNum(fin['paid']),
      returned: fin == null ? null : jbNum(fin['returned']),
      finalGoods: fin == null ? null : jbNum(fin['goods']),
    );
  }

  final String currency;
  final num goodsEstimate;
  final num goodsHold;
  final num goodsCap;
  final num delivery;
  final num? km;
  final num serviceFee;
  final num fare;
  final num held;
  final num spentStore;
  final num spentReceipts;
  final num spentTotal;
  final num leftForGoods;

  /// null until delivered
  final num? paid;
  final num? returned;
  final num? finalGoods;
}

class JibliCaptain {
  const JibliCaptain({this.driverId, this.userId, this.name = '', this.photo = '', this.rating, this.car = '', this.plate = ''});

  static JibliCaptain? of(Object? v) {
    if (v is! Map) return null;
    return JibliCaptain(
        driverId: jbInt(v['driver_id']),
        userId: jbInt(v['user_id']),
        name: jbStr(v['name']),
        photo: jbStr(v['photo']),
        rating: jbNum(v['rating']),
        car: jbStr(v['car']),
        plate: jbStr(v['plate']));
  }

  final int? driverId;
  final int? userId;
  final String name;
  final String photo;
  final num? rating;
  final String car;
  final String plate;
}

class JibliStep {
  const JibliStep(this.key, this.label, this.state);

  final String key;
  final String label;

  /// done · now · next
  final String state;
}

/// «زيد حاجة» on the rider's order (contract §11): may he add now, and how much room is left.
class JibliAdd {
  const JibliAdd({this.can = false, this.code = '', this.why = '', this.room, this.goodsCap, this.linesLeft = 10, this.timesLeft = 2, this.waitStore = false, this.answerMinutes = 3});

  static JibliAdd? of(Object? v) {
    if (v is! Map) return null;
    return JibliAdd(
      can: v['can'] == true,
      code: jbStr(v['code']),
      why: jbStr(v['why']),
      room: jbNum(v['room']),
      goodsCap: jbNum(v['goods_cap']),
      linesLeft: jbInt(v['lines_left']) ?? 10,
      timesLeft: jbInt(v['times_left']) ?? 2,
      waitStore: v['wait_store'] == true,
      answerMinutes: jbInt(v['answer_minutes']) ?? 3,
    );
  }

  final bool can;

  /// at_store · addition_waiting · additions_max · full · closed
  final String code;
  final String why;

  /// the goods he may still add («باقيلك 75 د.ل»)
  final num? room;
  final num? goodsCap;
  final int linesLeft;
  final int timesLeft;

  /// the store will be asked (a partner store, a captain on his way)
  final bool waitStore;
  final int answerMinutes;
}

/// One line of an addition and the store's answer: null (waiting or direct) · found · missing · check.
class JibliAdditionItem {
  const JibliAdditionItem({required this.id, required this.name, this.qty = 1, this.estimate = 0, this.answer = ''});

  factory JibliAdditionItem.of(Map i) =>
      JibliAdditionItem(id: jbInt(i['id']) ?? 0, name: jbStr(i['name']), qty: jbInt(i['qty']) ?? 1, estimate: jbNum0(i['estimate']), answer: jbStr(i['answer']));

  final int id;
  final String name;
  final int qty;
  final num estimate;
  final String answer;
}

/// What he added while the order was on its way: waiting · accepted · refused · unanswered · direct · void.
class JibliAddition {
  const JibliAddition({
    required this.id,
    required this.status,
    this.statusLabel = '',
    this.goods = 0,
    this.held = 0,
    this.released = 0,
    this.secondsLeft,
    this.items = const [],
  });

  factory JibliAddition.of(Map a) => JibliAddition(
        id: jbInt(a['id']) ?? 0,
        status: jbStr(a['status']),
        statusLabel: jbStr(a['status_label']),
        goods: jbNum0(a['goods']),
        held: jbNum0(a['held']),
        released: jbNum0(a['released']),
        secondsLeft: jbInt(a['seconds_left']),
        items: [for (final i in jbMaps(a['items'])) JibliAdditionItem.of(i)],
      );

  final int id;
  final String status;
  final String statusLabel;
  final num goods;
  final num held;
  final num released;
  final int? secondsLeft;
  final List<JibliAdditionItem> items;

  bool get waiting => status == 'waiting';
  List<JibliAdditionItem> get found => [for (final i in items) if (i.answer != 'missing') i];
  List<JibliAdditionItem> get missing => [for (final i in items) if (i.answer == 'missing') i];
}

/// «طلبك بعد الزيادة» before sending (POST jibli/orders/{id}/additions/quote).
class JibliAddQuote {
  const JibliAddQuote({
    this.goodsBefore = 0,
    this.goodsAdded = 0,
    this.goodsAfter = 0,
    this.reserve = 0,
    this.hold = 0,
    this.fare = 0,
    this.pay = 'wallet',
    this.toPay,
    this.balance = 0,
    this.shortBy = 0,
    this.goodsCap,
    this.room,
    this.waitStore = false,
    this.answerMinutes = 3,
    this.currency = 'LYD',
  });

  factory JibliAddQuote.of(Map d) => JibliAddQuote(
        goodsBefore: jbNum0(d['goods_before']),
        goodsAdded: jbNum0(d['goods_added']),
        goodsAfter: jbNum0(d['goods_after']),
        reserve: jbNum0(d['reserve']),
        hold: jbNum0(d['hold']),
        fare: jbNum0(d['fare']),
        pay: jbStr(d['pay']) == 'cash' ? 'cash' : 'wallet',
        toPay: jbNum(d['to_pay']),
        balance: jbNum0(d['balance']),
        shortBy: jbNum0(d['short_by']),
        goodsCap: jbNum(d['goods_cap']),
        room: jbNum(d['room']),
        waitStore: d['wait_store'] == true,
        answerMinutes: jbInt(d['answer_minutes']) ?? 3,
        currency: jbStr(d['currency']).isEmpty ? 'LYD' : jbStr(d['currency']),
      );

  final num goodsBefore;
  final num goodsAdded;
  final num goodsAfter;
  final num reserve;
  final num hold;
  final num fare;
  final String pay;
  final num? toPay;
  final num balance;
  final num shortBy;
  final num? goodsCap;
  final num? room;
  final bool waitStore;
  final int answerMinutes;
  final String currency;

  bool get isCash => pay == 'cash';
}

class JibliOrder {
  const JibliOrder({
    required this.id,
    this.requestId = '',
    this.requestNumber = '',
    this.status = 'searching',
    this.statusLabel = '',
    this.steps = const [],
    this.mode = 'store',
    this.storeName = '',
    this.storeKind = '',
    this.storeAddress = '',
    this.pointAddress = '',
    this.dropAddress = '',
    this.note = '',
    this.items = const [],
    this.foundDone = 0,
    this.foundOf = 0,
    this.asks = const [],
    this.storeConfirmed,
    this.receipts = const [],
    this.money = const JibliMoney(),
    this.captain,
    this.deliveryCode = '',
    this.secondsLeft,
    this.searchUntil,
    this.canCancel = false,
    this.cancelHint = '',
    this.cancelledBy = '',
    this.cancelReason = '',
    this.version = 0,
    this.createdAt,
    this.acceptedAt,
    this.droppedItems = const [],
    this.pay = 'wallet',
    this.toCollect,
    this.storeId,
    this.store,
    this.point,
    this.drop,
    this.searchRings = const [],
    this.searchRing,
    this.add,
    this.additions = const [],
  });

  factory JibliOrder.of(Map o) {
    final store = jbMap(o['store']);
    final search = jbMap(o['search']);
    final times = jbMap(o['times']);
    return JibliOrder(
      id: jbInt(o['id']) ?? 0,
      requestId: jbStr(o['request_id']),
      requestNumber: jbStr(o['request_number']),
      status: jbStr(o['status']).isEmpty ? 'searching' : jbStr(o['status']),
      statusLabel: jbStr(o['status_label']),
      steps: [for (final s in jbMaps(o['steps'])) JibliStep(jbStr(s['key']), jbStr(s['label']), jbStr(s['state']))],
      mode: jbStr(o['mode']).isEmpty ? 'store' : jbStr(o['mode']),
      storeName: jbStr(store['name']),
      storeKind: jbStr(store['kind']),
      storeAddress: jbStr(store['address']),
      pointAddress: jbStr(jbMap(o['point'])['address']),
      dropAddress: jbStr(jbMap(o['drop'])['address']),
      note: jbStr(o['note']),
      items: [for (final i in jbMaps(o['items'])) JibliItem.of(i)],
      foundDone: jbInt(jbMap(o['found'])['done']) ?? 0,
      foundOf: jbInt(jbMap(o['found'])['of']) ?? 0,
      asks: [for (final a in jbMaps(o['asks'])) JibliAsk.of(a)],
      storeConfirmed: o['store_confirmed'] is Map ? jbNum((o['store_confirmed'] as Map)['amount']) : null,
      receipts: [for (final r in jbMaps(o['receipts'])) JibliReceipt.of(r)],
      money: JibliMoney.of(jbMap(o['money'])),
      captain: JibliCaptain.of(o['captain']),
      deliveryCode: jbStr(o['delivery_code']),
      secondsLeft: jbInt(search['seconds_left']),
      searchUntil: DateTime.tryParse(jbStr(search['until'])),
      canCancel: o['can_cancel'] == true,
      cancelHint: jbStr(o['cancel_hint']),
      cancelledBy: jbStr(o['cancelled_by']),
      cancelReason: jbStr(o['cancel_reason']),
      version: jbInt(o['version']) ?? 0,
      createdAt: DateTime.tryParse(jbStr(times['created_at'])),
      acceptedAt: DateTime.tryParse(jbStr(times['accepted_at'])),
      droppedItems: [for (final d in (o['dropped_items'] is List ? o['dropped_items'] as List : const [])) if (jbStr(d).isNotEmpty) jbStr(d)],
      pay: jbStr(o['pay']) == 'cash' ? 'cash' : 'wallet',
      toCollect: JibliToCollect.of(o['to_collect']),
      storeId: jbInt(store['id']),
      store: JbPoint.of(store),
      point: JbPoint.of(o['point']),
      drop: JbPoint.of(o['drop']),
      searchRings: [for (final r in (search['rings'] is List ? search['rings'] as List : const [])) if (jbNum(r) != null) jbNum(r)!],
      searchRing: jbInt(search['ring']),
      add: JibliAdd.of(o['add']),
      additions: [for (final a in jbMaps(o['additions'])) JibliAddition.of(a)],
    );
  }

  final int id;
  final String requestId;
  final String requestNumber;
  final String status;
  final String statusLabel;
  final List<JibliStep> steps;
  final String mode;
  final String storeName;
  final String storeKind;
  final String storeAddress;
  final String pointAddress;
  final String dropAddress;
  final String note;
  final List<JibliItem> items;
  final int foundDone;
  final int foundOf;
  final List<JibliAsk> asks;
  final num? storeConfirmed;
  final List<JibliReceipt> receipts;
  final JibliMoney money;
  final JibliCaptain? captain;
  final String deliveryCode;
  final int? secondsLeft;
  final DateTime? searchUntil;
  final bool canCancel;
  final String cancelHint;
  final String cancelledBy;
  final String cancelReason;
  final int version;
  final DateTime? createdAt;
  final DateTime? acceptedAt;
  final List<String> droppedItems;

  /// wallet · cash (§10)
  final String pay;

  /// cash: what he hands the captain at the door (null on a wallet order)
  final JibliToCollect? toCollect;

  /// the partner store (mode store)
  final int? storeId;

  /// the store's door, the point he set («أي محل قريب»), and his door
  final JbPoint? store;
  final JbPoint? point;
  final JbPoint? drop;

  /// the search rings in km when the server tells them (else 3 / 4 / 5), and the ring now
  final List<num> searchRings;
  final int? searchRing;

  /// «من»: where the captain buys
  JbPoint? get from => mode == 'near' ? (point ?? store) : (store ?? point);

  /// «زيد حاجة» (§11): null on an older server
  final JibliAdd? add;
  final List<JibliAddition> additions;

  /// the addition the store still has to answer
  JibliAddition? get waitingAddition {
    for (final a in additions) {
      if (a.waiting) return a;
    }
    return null;
  }

  /// the button shows only while he may add: searching, or the captain on his way to the store
  bool get canAdd => (add?.can ?? false) && const {'searching', 'to_store'}.contains(status);

  bool get isCash => pay == 'cash';

  /// cash at the door: the server's figure, else the goods so far (or the estimate) + the fare
  num get cashTotal => toCollect?.total ?? ((money.spentTotal > 0 ? money.spentTotal : money.goodsEstimate) + money.fare);

  /// «بالضبط» once the captain left the store with the store's amount and the receipts
  bool get cashExact => toCollect?.exact ?? false;

  static const finals = {'delivered', 'expired', 'cancelled', 'refused'};
  bool get isFinal => finals.contains(status);

  /// a captain took it: from now on only support can cancel (owner 2026-12-18)
  bool get accepted => acceptedAt != null || const {'to_store', 'shopping', 'to_rider', 'delivered'}.contains(status);

  /// the basket can be booked again with one tap (no captain, or cancelled before anyone accepted)
  bool get canRetry => status == 'expired' || (status == 'cancelled' && !accepted);

  String get placeName => storeName.isNotEmpty ? storeName : (mode == 'near' ? 'محل قريب' : '');

  /// the items that count (not declined, not swapped away)
  List<JibliItem> get counted => [for (final i in items) if (i.approval != 'declined' && i.approval != 'pending' && i.state != 'replaced') i];

  List<JibliAsk> get openAsks => [for (final a in asks) if (a.open) a];

  JibliItem? itemOf(int? id) {
    for (final i in items) {
      if (i.id == id) return i;
    }
    return null;
  }
}
