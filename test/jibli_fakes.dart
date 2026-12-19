import 'dart:async';

import 'package:flutter/material.dart';
import 'package:taxista/jibli/jibli_actions.dart';
import 'package:taxista/jibli/jibli_again.dart';
import 'package:taxista/jibli/jibli_api.dart';
import 'package:taxista/jibli/jibli_cart.dart';
import 'package:taxista/jibli/jibli_item_sheet.dart';
import 'package:taxista/jibli/jibli_live.dart';
import 'package:taxista/jibli/jibli_near_page.dart';
import 'package:taxista/jibli/jibli_order_page.dart';
import 'package:taxista/jibli/jibli_places.dart';
import 'package:taxista/jibli/jibli_ui.dart';
import 'package:taxista/functions/intercity_api.dart' show IcPlace;
import 'package:taxista/widgets/cancel_sheet.dart';

/// «جيب لي» answers as docs/jibli_api.md gives them (the simulator's story: hold 93, +3 → 96, store 62, receipt
/// 23.50, fare 9 → paid 94.50, 1.50 back)
JibliAnswer ok(Map d) => JibliAnswer(true, '', data: d, status: 200);
JibliAnswer no(String code, String message, [Map extra = const {}]) =>
    JibliAnswer(false, message, code: code, data: {'success': false, 'code': code, 'message': message, ...extra}, status: 422);

Map<String, Object?> homeJson({bool enabled = true, Map? saved, Map? open}) => {
      'enabled': enabled,
      'name': 'جيب لي',
      'city': 'مصراتة',
      'currency': 'LYD',
      'rules': {'goods_cap': 100, 'reserve_pct': 20, 'service_fee': 3, 'off_list_price': 10, 'near_radius_m': 500, 'search_minutes': 5, 'max_items': 30},
      'kinds': [
        {'id': 1, 'name': 'ماركت'},
        {'id': 2, 'name': 'صيدلية'},
      ],
      'stores': [
        {
          'id': 3, 'name': 'ماركت النصر', 'kind_id': 1, 'kind': 'ماركت', 'address': 'شارع طرابلس', 'lat': 32.37, 'lng': 15.09, 'km': 1.2,
          'photo': '', 'badge': 'سعر تاكسيستا', 'hours': {'open_now': true, 'today': '8:00 - 23:00'},
        },
        {
          'id': 4, 'name': 'صيدلية النور', 'kind_id': 2, 'kind': 'صيدلية', 'address': 'الزروق', 'lat': 32.38, 'lng': 15.1, 'km': 2.4,
          'photo': '', 'badge': 'سعر تاكسيستا', 'hours': {'open_now': false, 'today': '9:00 - 22:00'},
        },
      ],
      'wallet': {'balance': 120.5},
      'saved_basket': saved,
      'open_order': open,
    };

Map<String, Object?> catalogJson() => {
      'store': {'id': 3, 'name': 'ماركت النصر', 'kind': 'ماركت', 'address': 'شارع طرابلس', 'lat': 32.37, 'lng': 15.09, 'photo': '', 'hours': {'open_now': true, 'today': '8:00 - 23:00'}},
      'categories': ['مواد غذائية', 'ألبان'],
      'items': [
        {'id': 11, 'name': 'أرز 5 كيلو', 'category': 'مواد غذائية', 'photo': '', 'price': 25, 'normal_price': 27},
        {'id': 12, 'name': 'زيت ذرة 1.8 لتر', 'category': 'مواد غذائية', 'photo': '', 'price': 16},
        {'id': 13, 'name': 'حليب 1 لتر', 'category': 'ألبان', 'photo': '', 'price': 4, 'normal_price': 4.5},
        {'id': 14, 'name': 'بيض طبق 30', 'category': 'ألبان', 'photo': '', 'price': 18},
      ],
    };

Map<String, Object?> quoteJson({num balance = 120.5, num hold = 93, Map? cash, bool payCash = false}) => {
      'goods_estimate': 70, 'reserve': 14, 'goods_hold': 84, 'delivery': 6, 'km': 2.6, 'service_fee': 3, 'fare': 9, 'hold': payCash ? 0 : hold,
      'balance': balance, 'available_after': payCash ? balance : balance - hold, 'short_by': payCash || balance >= hold ? 0 : hold - balance, 'goods_cap': 100, 'currency': 'LYD',
      if (cash != null) ...{'pay': payCash ? 'cash' : 'wallet', 'cash': cash, 'to_pay': payCash ? 79 : null},
    };

/// §10: the cash answer of a home or a quote
Map<String, Object?> cashJson({bool allowed = true, String? code, String? why}) => {'allowed': allowed, 'max': 100, 'why': why, 'code': code};

List<Map<String, Object?>> steps(int now) => [
      for (final (i, k, l) in [(0, 'to_store', 'للمحل'), (1, 'shopping', 'في المحل'), (2, 'to_rider', 'لعندك')])
        {'key': k, 'label': l, 'state': i < now ? 'done' : (i == now ? 'now' : 'next')},
    ];

Map<String, Object?> orderJson({
  int id = 56,
  String status = 'searching',
  int version = 1,
  List<Map<String, Object?>>? items,
  List<Map<String, Object?>> asks = const [],
  Map? confirmed,
  List<Map<String, Object?>> receipts = const [],
  num held = 93,
  Map? fin,
  String code = '',
  String mode = 'store',
  String pay = 'wallet',
  Map? toCollect,
  Map? add,
  List<Map<String, Object?>> additions = const [],
}) {
  final accepted = const {'to_store', 'shopping', 'to_rider', 'delivered'}.contains(status);
  return {
    'id': id,
    'request_id': 'req-$id',
    'request_number': 'REQ_000$id',
    'status': status,
    'status_label': switch (status) {
      'searching' => 'ندوّروا على كابتن قريب من ماركت النصر…',
      'expired' => 'ما لقيناش كابتن',
      'cancelled' => 'الطلب تلغى',
      _ => '',
    },
    'steps': steps(switch (status) { 'to_store' => 0, 'shopping' => 1, 'to_rider' => 2, 'delivered' => 3, _ => -1 }),
    'mode': mode,
    'store': mode == 'store' ? {'id': 3, 'name': 'ماركت النصر', 'kind': 'ماركت', 'address': 'شارع طرابلس', 'lat': 32.37, 'lng': 15.09, 'photo': ''} : null,
    'point': mode == 'near' ? {'lat': 32.36, 'lng': 15.11, 'address': 'سوق الجمعة'} : null,
    'drop': {'lat': 32.35, 'lng': 15.1, 'address': 'شارع طرابلس'},
    'note': '',
    'items': items ??
        [
          {'id': 31, 'name': 'أرز 5 كيلو', 'qty': 1, 'unit_estimate': 25, 'estimate': 25, 'photo': '', 'source': 'store', 'state': 'found', 'approval': 'ok', 'added_by': 'rider'},
          {'id': 32, 'name': 'زيت ذرة 1.8 لتر', 'qty': 1, 'unit_estimate': 16, 'estimate': 16, 'photo': '', 'source': 'store', 'state': 'found', 'approval': 'ok', 'added_by': 'rider'},
          {'id': 33, 'name': 'حليب 1 لتر', 'qty': 2, 'unit_estimate': 4, 'estimate': 8, 'photo': '', 'source': 'store', 'state': 'waiting', 'approval': 'ok', 'added_by': 'rider'},
          {'id': 34, 'name': 'حفاضات مقاس 4', 'qty': 1, 'unit_estimate': 21, 'estimate': 21, 'photo': '', 'source': 'near', 'state': 'waiting', 'approval': 'ok', 'added_by': 'rider'},
        ],
    'found': {'done': 2, 'of': 4},
    'asks': asks,
    'store_confirmed': confirmed,
    'receipts': receipts,
    'money': {
      'currency': 'LYD', 'goods_estimate': 70, 'goods_hold': 84, 'goods_cap': 100, 'delivery': 6, 'km': 2.6, 'service_fee': 3, 'fare': 9, 'held': held,
      'spent': {'store': confirmed == null ? 0 : confirmed['amount'], 'receipts': receipts.fold<num>(0, (a, r) => a + (r['amount'] as num)), 'total': (confirmed == null ? 0 : confirmed['amount'] as num) + receipts.fold<num>(0, (a, r) => a + (r['amount'] as num))},
      'left_for_goods': 1.5,
      'final': fin,
    },
    'captain': accepted ? {'driver_id': 7, 'user_id': 70, 'name': 'سالم', 'photo': '', 'rating': 4.9, 'car': 'هيونداي أكسنت', 'plate': '5-12345'} : null,
    'delivery_code': code,
    'search': status == 'searching' ? {'until': '2026-12-18T10:05:00Z', 'seconds_left': 240} : null,
    'can_cancel': status == 'searching',
    'cancel_hint': accepted ? 'الكابتن قبل طلبك. لو فيه مشكلة كلّم الدعم.' : '',
    'cancelled_by': status == 'cancelled' ? 'rider' : null,
    'cancel_reason': '',
    'version': version,
    'times': {'created_at': '2026-12-18T10:00:00Z', 'accepted_at': accepted || status == 'refused' ? '2026-12-18T10:01:00Z' : null},
    'pay': pay,
    'to_collect': toCollect,
    if (add != null) 'add': add,
    'additions': additions,
  };
}

/// §11: «زيد حاجة» on the order
Map<String, Object?> addJson({bool can = true, String? code, num room = 75, int linesLeft = 10, bool waitStore = true}) =>
    {'can': can, 'code': code, 'why': null, 'room': room, 'goods_cap': 100, 'lines_left': linesLeft, 'times_left': 2, 'wait_store': waitStore, 'answer_minutes': 3};

Map<String, Object?> additionJson({int id = 9, String status = 'waiting', int? secondsLeft = 161, List<Map<String, Object?>>? items, num held = 22.8, num released = 0}) => {
      'id': id,
      'status': status,
      'status_label': '',
      'goods': 19,
      'held': held,
      'released': released,
      'seconds_left': status == 'waiting' ? secondsLeft : null,
      'items': items ??
          [
            {'id': 77, 'name': 'بيض طبق 30', 'qty': 1, 'estimate': 12, 'answer': null},
            {'id': 78, 'name': 'معقّم يدين 250 مل', 'qty': 1, 'estimate': 7, 'answer': null},
          ],
    };

Map<String, Object?> addQuoteJson({String pay = 'wallet', num shortBy = 0, bool waitStore = true}) => {
      'goods_before': 70, 'goods_added': 19, 'goods_after': 89, 'reserve': 3.8, 'hold': pay == 'cash' ? 0 : 22.8, 'fare': 9, 'pay': pay,
      'to_pay': pay == 'cash' ? 98 : null, 'balance': 120.5, 'short_by': shortBy, 'goods_cap': 100, 'room': 75, 'wait_store': waitStore, 'answer_minutes': 3, 'currency': 'LYD',
    };

/// the server, in memory: each call is written down, each answer can be changed by the test
class FakeJibli implements JibliBackend {
  final log = <String>[];
  Map<String, Object?>? lastQuote;
  Map<String, Object?>? lastOrder;
  final keys = <String>[];

  JibliAnswer homeA = ok(homeJson());
  JibliAnswer storeA = ok(catalogJson());
  JibliAnswer photoA = ok({'photo_id': 'jb/2026/12/p9.jpg', 'url': 'https://cdn.test/p9.jpg'});
  JibliAnswer quoteA = ok(quoteJson());

  /// an answer that depends on the body (cash or wallet); null → [quoteA]
  JibliAnswer? Function(Map<String, Object?> body)? quoteBy;
  JibliAnswer orderA = ok(orderJson());
  JibliAnswer showA = ok(orderJson());
  JibliAnswer cancelA = ok(orderJson(status: 'cancelled', version: 2));
  JibliAnswer askA = ok(orderJson(status: 'shopping', held: 96, version: 5));
  JibliAnswer retryA = ok({...orderJson(id: 57), 'dropped_items': <String>[]});
  JibliAnswer supportA = ok({'chat_id': 1, 'context': {}});
  JibliAnswer rateA = ok({});
  JibliAnswer addQuoteA = ok(addQuoteJson());
  JibliAnswer addA = ok(orderJson(status: 'to_store', add: addJson(can: false, code: 'addition_waiting'), additions: [additionJson()], version: 6));
  List<Map<String, Object?>>? lastAddItems;

  @override
  Future<JibliAnswer> home(double lat, double lng) async => _say('home', homeA);
  @override
  Future<JibliAnswer> store(int id, {double? lat, double? lng}) async => _say('store $id', storeA);
  @override
  Future<JibliAnswer> photo(String path) async => _say('photo $path', photoA);
  @override
  Future<JibliAnswer> quote(Map<String, Object?> body) async {
    lastQuote = body;
    return _say(body['pay'] == 'cash' ? 'quote cash' : 'quote', quoteBy?.call(body) ?? quoteA);
  }

  @override
  Future<JibliAnswer> order(Map<String, Object?> body) async {
    lastOrder = body;
    keys.add('${body['client_key']}');
    return _say('order', orderA);
  }

  @override
  Future<JibliAnswer> show(int id) async => _say('show $id', showA);
  @override
  Future<JibliAnswer> cancel(int id, String reason) async {
    lastCancelReason = reason;
    return _say('cancel $id', cancelA);
  }

  String? lastCancelReason;
  @override
  Future<JibliAnswer> answerAsk(int orderId, int askId, bool approve) async => _say('${approve ? 'approve' : 'decline'} $orderId/$askId', askA);
  @override
  Future<JibliAnswer> retry(int id, String clientKey) async => _say('retry $id', retryA);
  @override
  Future<JibliAnswer> support(String type, String id) async => _say('support $type $id', supportA);
  @override
  Future<JibliAnswer> rate(String requestId, int stars) async => _say('rate $requestId $stars', rateA);
  @override
  Future<JibliAnswer> additionQuote(int id, List<Map<String, Object?>> items) async {
    lastAddItems = items;
    return _say('add-quote $id', addQuoteA);
  }

  @override
  Future<JibliAnswer> addition(int id, List<Map<String, Object?>> items, String clientKey) async {
    lastAddItems = items;
    keys.add(clientKey);
    return _say('add $id', addA);
  }

  JibliAnswer _say(String what, JibliAnswer a) {
    log.add(what);
    return a;
  }

  int count(String prefix) => log.where((l) => l.startsWith(prefix)).length;
}

/// every hook of «جيب لي» on a fake: the server, Firebase, photos, places, the wallet, support, chat, calls
class JibliRig {
  JibliRig() {
    JibliApi.instance = api;
    JibliLive.source = (id) => live.stream;
    JbPhoto.provider = (_) => null;
    JibliItemSheet.pick = (_) async => '/tmp/jibli-test-photo.jpg';
    JibliPlaces.choose = (context, {required pick, drop, required role, required near}) async {
      chose.add(role.name);
      return (const IcPlace(32.36, 15.11, 'سوق الجمعة'), const IcPlace(32.35, 15.1, 'بيتي'));
    };
    JibliActions.openWallet = (c) async => opened.add('wallet');
    JibliActions.openSupportChat = (c) => opened.add('support-chat');
    JibliOrderPage.openChat = (c, o) => opened.add('chat ${o.requestId}');
    JibliOrderPage.callCaptain = (id) async {
      opened.add('call $id');
      return null;
    };
    JibliOrderPage.captainNode = (id) => car.stream;
    JibliOrderPage.mapView = (m) => ColoredBox(key: const ValueKey('jb-map'), color: const Color(0xffE8EEF5), child: Text('map ${m.phase.name}${m.car == null ? '' : ' car'}'));
    JibliActions.sendWords = (chat, text) async => opened.add('words $chat $text');
    CancelVoice.upload = (chat, rec) async => opened.add('voice $chat');
    JibliAgain.checkout = (c, home, cart, here, point) async => opened.add('checkout ${cart.lines.map((l) => '${l.name}×${l.qty}').join(', ')}');
    JibliOrderPage.goHome = (c) => Navigator.of(c).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const Scaffold(body: Text('HOME'))), (_) => false);
    JibliOrderPage.syncRide = () async => opened.add('sync');
    JibliOrderPage.afterRated = (id) async => opened.add('rated $id');
    JibliNearPage.lastPoint = null;
    JibliNearPage.lastDrop = null;
    JibliCart.forgetAll();
  }

  final api = FakeJibli();
  final live = StreamController<Object?>.broadcast();

  /// the captain's Firebase node
  final car = StreamController<Object?>.broadcast();
  final opened = <String>[];
  final chose = <String>[];

  void dispose() {
    live.close();
    car.close();
    JibliCart.forgetAll();
  }
}
