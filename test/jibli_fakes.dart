import 'dart:async';

import 'package:flutter/material.dart';
import 'package:taxista/jibli/jibli_actions.dart';
import 'package:taxista/jibli/jibli_again.dart';
import 'package:taxista/jibli/jibli_api.dart';
import 'package:taxista/jibli/jibli_call_voice.dart';
import 'package:taxista/jibli/jibli_call_watch.dart';
import 'package:taxista/jibli/jibli_cart.dart';
import 'package:taxista/jibli/jibli_item_sheet.dart';
import 'package:taxista/jibli/jibli_live.dart';
import 'package:taxista/jibli/jibli_models.dart' show JbClock;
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
  Future<JibliAnswer> goodsSent(int id) async => _say('goods-sent $id', showA);
  @override
  Future<JibliAnswer> answerAsk(int orderId, int askId, bool approve) async => _say('${approve ? 'approve' : 'decline'} $orderId/$askId', askA);
  @override
  Future<JibliAnswer> retry(int id, String clientKey, {String? missingPref}) async {
    lastRetryPref = missingPref;
    return _say('retry $id', retryA);
  }

  String? lastRetryPref;

  // §13.5: a missing item's answer (`missing 56/5 accept 302 card`) and the assistant's call (`call 56/5 answered`)
  JibliAnswer missingA = ok(orderJson(status: 'shopping', version: 9));
  JibliAnswer? Function(String action, int? productId, String via)? missingBy;
  JibliAnswer callA = ok(orderJson(status: 'shopping', version: 9));
  JibliAnswer? Function(String event)? callBy;

  @override
  Future<JibliAnswer> answerMissing(int orderId, int caseId, {required String action, int? productId, required String via}) async =>
      _say('missing $orderId/$caseId $action ${productId ?? '-'} $via', missingBy?.call(action, productId, via) ?? missingA);

  /// a slow network for the call's posts
  Duration callTakes = Duration.zero;

  @override
  Future<JibliAnswer> missingCall(int orderId, int caseId, String event) async {
    final a = _say('call $orderId/$caseId $event', callBy?.call(event) ?? callA);
    if (callTakes > Duration.zero) await Future<void>.delayed(callTakes);
    return a;
  }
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
    // §13.5: the assistant's call never touches the phone's sound in a test, and comes over the test's navigator
    JibliCallWatch.reset();
    JibliCallWatch.ready = () => true;
    JibliCallWatch.navigator = () => nav.currentState;
    MissingCallRing.make = () => ring;
    MissingCallMouth.make = () => mouth;
    MissingCallEars.make = () => ears;
    JbClock.now = DateTime.now;
  }

  /// give it to the test's MaterialApp: the call is raised over it
  final nav = GlobalKey<NavigatorState>();
  final ring = FakeRing();
  final mouth = FakeMouth();
  final ears = FakeEars();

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
    JibliCallWatch.reset();
    JbClock.now = DateTime.now;
  }
}

/// the ring of the assistant's call, written down
class FakeRing implements MissingCallRing {
  final log = <String>[];
  bool ringing = false;

  @override
  void start() {
    ringing = true;
    log.add('start');
  }

  @override
  void stop() {
    if (ringing) log.add('stop');
    ringing = false;
  }
}

/// the assistant's clips: each one «plays» for [clip]
class FakeMouth implements MissingCallMouth {
  final played = <String>[];
  final fetched = <String>[];
  Duration clip = const Duration(milliseconds: 300);
  bool playing = false;
  bool disposed = false;
  Timer? _timer;
  Completer<bool>? _clip;

  @override
  void prefetch(Iterable<String> urls) => fetched.addAll(urls);

  @override
  Future<bool> play(String url) {
    _end(false);
    played.add(url);
    playing = true;
    final c = _clip = Completer<bool>();
    _timer = Timer(clip, () => _end(true));
    return c.future;
  }

  void _end(bool whole) {
    _timer?.cancel();
    _timer = null;
    final c = _clip;
    _clip = null;
    playing = false;
    if (c != null && !c.isCompleted) c.complete(whole);
  }

  @override
  Future<void> stop() async => _end(false);

  @override
  void dispose() {
    _end(false);
    disposed = true;
  }
}

/// the rider's voice: the sentences he «says», one per listen (none left: silence). [mouth] given, it proves
/// nobody listens while a clip plays.
class FakeEars implements MissingCallEars {
  bool can = false;
  final say = <String>[];
  int listens = 0;
  bool overClip = false;
  FakeMouth? mouth;
  Duration takes = const Duration(milliseconds: 400);
  Timer? _timer;
  Completer<String>? _hearing;

  @override
  Future<bool> ready() async => can;

  @override
  Future<String> hear({bool Function(String words)? enough}) {
    _end('');
    listens++;
    if (mouth?.playing ?? false) overClip = true;
    final c = _hearing = Completer<String>();
    _timer = Timer(takes, () => _end(say.isEmpty ? '' : say.removeAt(0)));
    return c.future;
  }

  void _end(String words) {
    _timer?.cancel();
    _timer = null;
    final c = _hearing;
    _hearing = null;
    if (c != null && !c.isCompleted) c.complete(words);
  }

  @override
  Future<void> quiet() async => _end('');
}

// ---------------------------------------------------------------------------------------------------------------
// §13 «المحل والكابتن مع بعض»: the answers a server with `store_flow` gives (the contract's own examples)

/// the home with the store flow on: who collects on each store, and «لو صنف مش موجود؟»
Map<String, Object?> storeHomeJson() {
  final h = homeJson();
  return {
    ...h,
    'rules': {...h['rules'] as Map, 'store_flow': true, 'captain_shop_extra': 2.0},
    'stores': [for (final (i, s) in (h['stores'] as List).indexed) {...s as Map, 'fulfil_mode': i == 0 ? 'store' : 'captain'}],
    'missing_prefs': [
      {'key': 'ask', 'label': 'ابعت لي', 'note': 'توصلك بطاقة فيها البديل وتختار أنت. ما رديتش؟ يتصل بيك مساعد تاكسيستا.', 'default': true},
      {'key': 'swap', 'label': 'بدّلها بالشبيه', 'note': 'نفس النوع وقريب في السعر، من غير ما نسألك.', 'default': false},
      {'key': 'drop', 'label': 'شيلها', 'note': 'يتشال الصنف ويرجعلك ثمنه.', 'default': false},
    ],
  };
}

/// a quote where the captain collects (the fee split 3 + 2), or the store prepares (no extra)
Map<String, Object?> storeQuoteJson({String mode = 'captain', Map? cash, bool payCash = false}) => {
      ...quoteJson(hold: mode == 'captain' ? 95 : 93, cash: cash, payCash: payCash),
      'fulfil_mode': mode,
      'fee_base': 3.0,
      'shop_extra': mode == 'captain' ? 2.0 : 0.0,
      if (mode == 'captain') ...{'service_fee': 5, 'fare': 11},
      'shop_line': mode == 'captain' ? 'الكابتن يشري بروحه من الرفوف: +2.00 د.ل على الخدمة' : 'ماركت النصر يجهّز طلبك، والكابتن يستلمه جاهز.',
    };

const tunaClip = 'https://cdn.test/voice';

/// one missing item's case (§13.5 `<Case>`): «تونة 160 غرام» ×3 with a proposed substitute and one alternative
Map<String, Object?> caseJson({
  int id = 5,
  String status = 'card',
  String? result,
  int? secondsLeft = 60,
  bool substitute = true,
  bool cancel = true,
  bool audio = true,
  bool cash = false,
  String? line,
  String? via,
  String resolvedBy = 'rider',
}) {
  final open = status != 'done';
  String? clip(String name) => audio ? '$tunaClip/$name.mp3' : null;
  return {
    'id': id,
    'item_id': 33,
    'status': status,
    'result': result,
    'resolved_by': open ? null : resolvedBy,
    'via': via,
    'reported_by': 'store',
    'item': {'name': 'تونة 160 غرام', 'qty': 3, 'unit_price': 5.0, 'total': 15.0, 'photo': ''},
    'title': 'تونة 160 غرام مش موجودة',
    'line': line ?? (open ? (substitute ? 'المحل يقترح بديل. اختار توّا.' : 'ما فيش بديل ليها. نكمّلوا من غيرها ولا تلغي الطلب؟') : 'شلناها من الطلب.'),
    'hint': 'ما رديتش؟ يتصل بيك مساعد تاكسيستا.',
    'substitute': substitute ? {'product_id': 302, 'name': 'تونة الوفاء 160 غ', 'price': 5.5, 'photo': ''} : null,
    'chosen': null,
    'card_until': '2026-12-20T12:03:00+02:00',
    'ring_until': null,
    'talk_until': null,
    'seconds_left': open ? secondsLeft : null,
    if (open)
      'options': [
        if (substitute) ...[
          {'action': 'accept', 'product_id': 302, 'label': 'قبول البديل', 'name': 'تونة الوفاء 160 غ', 'note': 'بزيادة 0.50 د.ل للقطعة', 'price': 5.5, 'delta': 0.5, 'raise': 0, 'photo': '', 'proposed': true},
          {'action': 'accept', 'product_id': 303, 'label': 'تونة ريو 160 غ', 'name': 'تونة ريو 160 غ', 'note': 'بنفس السعر', 'price': 5.0, 'delta': 0, 'raise': 0, 'photo': '', 'proposed': false},
        ],
        // §13.11: a cash order's notes are the server's own («ما تدفعش ثمنه», «يتلغى الطلب كله»)
        {'action': 'remove', 'product_id': null, 'label': substitute ? 'شيل الصنف' : 'كمّل من غيرها', 'note': cash ? 'ما تدفعش ثمنه' : 'يرجعلك 15.00'},
        if (cancel) {'action': 'cancel', 'product_id': null, 'label': 'ألغي الطلب كامل', 'note': cash ? 'يتلغى الطلب كله' : 'ترجعلك فلوسك كاملة'},
      ],
    if (open)
      'call': {
        'title': 'مساعد تاكسيستا',
        'sub': 'يتصل بيك بخصوص صنف ناقص في طلبك',
        'hint': 'ما رديتش؟ نشيلوا الصنف ونرجعولك ثمنه، وطلبك يكمل.',
        'lines': [
          {'text': 'السلام عليكم، معاك مساعد تاكسيستا.', 'audio': clip('hello'), 'group': 1},
          {'text': 'تونة 160 غرام', 'audio': clip('item'), 'group': 2},
          {'text': 'مش موجودة في ماركت النصر.', 'audio': clip('missing'), 'group': 2},
          {'text': 'تحب نبدلوها بـتونة الوفاء 160 غ، بزيادة نص دينار للقطعة؟', 'audio': clip('swap'), 'group': 3},
          {'text': 'ولا نشيلوها ونرجعولك ثمنها؟ ولا تلغي الطلب كامل؟', 'audio': clip('or'), 'group': 4},
        ],
        'text': [
          'السلام عليكم، معاك مساعد تاكسيستا.',
          'تونة 160 غرام مش موجودة في ماركت النصر.',
          'تحب نبدلوها بـتونة الوفاء 160 غ، بزيادة نص دينار للقطعة؟',
          'ولا نشيلوها ونرجعولك ثمنها؟ ولا تلغي الطلب كامل؟',
        ],
        // §13.11: the replies and the words follow what the case offers
        'replies': {
          if (substitute) 'accept': {'text': 'تمام، بدّلناها. في أمان الله.', 'audio': clip('r-accept')},
          'remove': {'text': 'تمام، شلناها من الطلب. في أمان الله.', 'audio': clip('r-remove')},
          if (cancel) 'cancel': {'text': cash ? 'تمام، لغينا الطلب. في أمان الله.' : 'تمام، لغينا الطلب ورجعت فلوسك كاملة. في أمان الله.', 'audio': clip('r-cancel')},
          'unclear': {'text': 'ما فهمتش عليك. قولي: بدّلها، شيلها، ولا ألغي؟', 'audio': clip('r-unclear')},
        },
        'keywords': {
          'accept': substitute ? ['بدّلها', 'بدلها', 'تمام', 'باهي', 'موافق', 'الأول'] : <String>[],
          'second': substitute ? ['الثاني', 'الثانية', 'التاني', 'الثانيه', 'البديل الثاني'] : <String>[],
          'remove': ['شيلها', 'شيل', 'نحّيها', 'نحيها', 'من غيرها', 'كمّل من غيرها', if (!substitute) ...['تمام', 'باهي', 'كمّل']],
          'cancel': cancel ? ['ألغي', 'الغي', 'إلغاء', 'لغي', 'كنسل', 'ألغي الطلب'] : <String>[],
        },
      },
    'created_at': '2026-12-20T12:01:00+02:00',
    'resolved_at': open ? null : '2026-12-20T12:02:00+02:00',
  };
}

/// an order of the store flow: who collects, the store's answer, and (with [pref]) the missing items' block
Map<String, Object?> storeOrderJson({
  int id = 56,
  String status = 'searching',
  int version = 1,
  String fulfil = 'store',
  String? storeState = 'ringing',
  int? ringLeft = 95,
  String? shopLine,
  String? pref = 'ask',
  Map<String, Object?>? open,
  List<Map<String, Object?>>? cases,
  List<Map<String, Object?>>? items,
  Map? confirmed,
  String pay = 'wallet',
  Map? fin,
  String code = '',
  String cancelReason = '',
}) {
  final o = orderJson(id: id, status: status, version: version, items: items, confirmed: confirmed, pay: pay, fin: fin, code: code);
  o['fulfil_mode'] = fulfil;
  o['store_state'] = storeState;
  o['store_times'] = {'ring_until': storeState == 'ringing' ? '2026-12-20T12:02:00+02:00' : null, 'seconds_left': storeState == 'ringing' ? ringLeft : null, 'accepted_at': null, 'ready_at': null, 'timeout_at': null};
  o['shop_line'] = shopLine ??
      switch (storeState) {
        'ringing' => 'نستنوا ماركت النصر يأكّد طلبك…',
        'accepted' => 'ماركت النصر يجهّز طلبك، والكابتن يستلمه جاهز.',
        'ready' => 'أغراضك جاهزة عند ماركت النصر.',
        'timeout' => 'ماركت النصر ما أكّدش. الكابتن يجمع أغراضك من الرفوف بروحه، والسعر ما يتغيرش.',
        _ => 'الكابتن يشري بروحه من الرفوف.',
      };
  (o['money'] as Map)
    ..['fee_base'] = 3.0
    ..['shop_extra'] = fulfil == 'captain' && storeState == null ? 2.0 : 0.0;
  // §13.11 «Wording»: where the store prepares, the server's label for `shopping` says so
  if (status == 'shopping' && fulfil == 'store' && storeState != 'timeout') o['status_label'] = 'الكابتن في المحل يستلم أغراضك';
  if (cancelReason.isNotEmpty) o['cancel_reason'] = cancelReason;
  if (pref != null) o['missing'] = {'pref': pref, 'open': open, 'cases': cases ?? [if (open != null) open]};
  return o;
}
