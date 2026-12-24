import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../functions/functions.dart' show bearerToken, url;
import '../functions/tr.dart';
import 'jibli_models.dart';

/// One answer of «جيب لي» (docs/jibli_api.md): `ok` with the server's `data`, or its Arabic line, its `code` and
/// the extras of the refusal (`short_by`, `hold`, `balance`…) in [data].
class JibliAnswer {
  const JibliAnswer(this.ok, this.message, {this.code = '', this.data = const {}, this.status = 0});

  final bool ok;
  final String message;
  final String code;
  final Map data;
  final int status;

  /// no answer at all (no internet, a timeout): the same tap may be sent again with the same key
  bool get offline => status == 0;
}

/// What the rider app asks the server. Tests give their own ([JibliApi.instance]).
abstract class JibliBackend {
  Future<JibliAnswer> home(double lat, double lng);
  Future<JibliAnswer> store(int id, {double? lat, double? lng});
  Future<JibliAnswer> photo(String path);
  Future<JibliAnswer> quote(Map<String, Object?> body);
  Future<JibliAnswer> order(Map<String, Object?> body);
  Future<JibliAnswer> show(int id);
  Future<JibliAnswer> cancel(int id, String reason);

  /// «حوّلت للمحل ✓» (§14)
  Future<JibliAnswer> goodsSent(int id);
  Future<JibliAnswer> answerAsk(int orderId, int askId, bool approve);
  /// [missingPref]: «لو صنف مش موجود؟» (§13.2) when he has a choice to send; without it the server keeps the old order's
  Future<JibliAnswer> retry(int id, String clientKey, {String? missingPref});

  /// §13.5 a missing item: his answer (accept · remove · cancel) from the card, the call's buttons or his voice;
  /// [productId] = the substitute he took (null: the proposed one, or none)
  Future<JibliAnswer> answerMissing(int orderId, int caseId, {required String action, int? productId, required String via});

  /// §13.5 the assistant's call: `answered` or `declined`
  Future<JibliAnswer> missingCall(int orderId, int caseId, String event);

  /// «زيد حاجة» (§11): «طلبك بعد الزيادة» before sending, then the addition itself (201 <Order>)
  Future<JibliAnswer> additionQuote(int id, List<Map<String, Object?>> items);
  Future<JibliAnswer> addition(int id, List<Map<String, Object?>> items, String clientKey);

  /// «تواصل مع الدعم»: the order goes with him into the support chat
  Future<JibliAnswer> support(String type, String id);

  /// the usual ride rating (request/rating) of the order's ride
  Future<JibliAnswer> rate(String requestId, int stars);
}

class JibliApi implements JibliBackend {
  static JibliBackend instance = JibliApi();

  static Map<String, String> get _headers => {
        'Authorization': 'Bearer ${bearerToken.isEmpty ? '' : bearerToken[0].token}',
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      };

  static Uri _u(String path, [Map<String, String>? q]) => Uri.parse('${url}api/v1/$path').replace(queryParameters: q);

  static JibliAnswer read(int status, String body) {
    Object? j;
    try {
      j = jsonDecode(body);
    } catch (_) {}
    final m = j is Map ? j : const {};
    final ok = status >= 200 && status < 300 && m['success'] == true;
    var msg = '${m['message'] ?? ''}'.trim();
    if (!ok && m['errors'] is Map && (m['errors'] as Map).isNotEmpty) {
      final first = (m['errors'] as Map).values.first;
      if (first is List && first.isNotEmpty) msg = '${first.first}';
    }
    if (msg.isEmpty || (ok && msg == 'success')) msg = ok ? '' : tr('ما قدرناش، جرّب مرة ثانية.', 'We could not do it, try again.');
    return JibliAnswer(ok, msg, code: '${m['code'] ?? ''}', data: ok ? (m['data'] is Map ? m['data'] as Map : const {}) : m, status: status);
  }

  static JibliAnswer get _offline => JibliAnswer(false, tr('تعذر الاتصال. تأكد من الإنترنت.', 'No connection. Check the internet.'));

  static Future<JibliAnswer> _send(Future<http.Response> Function() call, {Duration timeout = const Duration(seconds: 20)}) async {
    if (bearerToken.isEmpty) return _offline;
    try {
      final r = await call().timeout(timeout);
      return read(r.statusCode, r.body);
    } catch (_) {
      return _offline;
    }
  }

  static Future<JibliAnswer> _get(String path, [Map<String, String>? q]) => _send(() => http.get(_u(path, q), headers: _headers));

  /// tests read what a call posts (its path and its body) instead of sending it
  @visibleForTesting
  static Future<JibliAnswer> Function(String path, Map<String, Object?> body)? wire;

  static Future<JibliAnswer> _post(String path, [Map<String, Object?> body = const {}]) =>
      wire != null ? wire!(path, body) : _send(() => http.post(_u(path), headers: _headers, body: jsonEncode(body)));

  @override
  Future<JibliAnswer> home(double lat, double lng) => _get('jibli/home', {'lat': '$lat', 'lng': '$lng'});

  @override
  Future<JibliAnswer> store(int id, {double? lat, double? lng}) => _get('jibli/stores/$id', lat == null || lng == null ? null : {'lat': '$lat', 'lng': '$lng'});

  @override
  Future<JibliAnswer> photo(String path) async {
    if (bearerToken.isEmpty) return _offline;
    try {
      final req = http.MultipartRequest('POST', _u('jibli/photos'))
        ..headers.addAll({'Authorization': 'Bearer ${bearerToken[0].token}', 'Accept': 'application/json'})
        ..files.add(await http.MultipartFile.fromPath('photo', path));
      final r = await http.Response.fromStream(await req.send().timeout(const Duration(seconds: 60)));
      return read(r.statusCode, r.body);
    } catch (_) {
      return _offline;
    }
  }

  @override
  Future<JibliAnswer> quote(Map<String, Object?> body) => _post('jibli/quote', body);

  @override
  Future<JibliAnswer> order(Map<String, Object?> body) => _post('jibli/orders', body);

  @override
  Future<JibliAnswer> show(int id) => _get('jibli/orders/$id');

  @override
  Future<JibliAnswer> goodsSent(int id) => _post('jibli/orders/$id/goods-sent');

  @override
  Future<JibliAnswer> cancel(int id, String reason) => _post('jibli/orders/$id/cancel', {'reason': reason});

  @override
  Future<JibliAnswer> answerAsk(int orderId, int askId, bool approve) => _post('jibli/orders/$orderId/asks/$askId/${approve ? 'approve' : 'decline'}');

  @override
  Future<JibliAnswer> retry(int id, String clientKey, {String? missingPref}) =>
      _post('jibli/orders/$id/retry', {'client_key': clientKey, if (missingPref != null && missingPref.isNotEmpty) 'missing_pref': missingPref});

  @override
  Future<JibliAnswer> answerMissing(int orderId, int caseId, {required String action, int? productId, required String via}) =>
      _post('jibli/orders/$orderId/missing/$caseId/answer', {'action': action, 'product_id': productId, 'via': via});

  @override
  Future<JibliAnswer> missingCall(int orderId, int caseId, String event) => _post('jibli/orders/$orderId/missing/$caseId/call', {'event': event});

  @override
  Future<JibliAnswer> additionQuote(int id, List<Map<String, Object?>> items) => _post('jibli/orders/$id/additions/quote', {'items': items});

  @override
  Future<JibliAnswer> addition(int id, List<Map<String, Object?>> items, String clientKey) =>
      _post('jibli/orders/$id/additions', {'items': items, 'client_key': clientKey});

  @override
  Future<JibliAnswer> support(String type, String id) => _post('support/context', {'type': type, 'id': id});

  @override
  Future<JibliAnswer> rate(String requestId, int stars) async {
    // request/rating answers {success, message} without the «جيب لي» data shape
    final a = await _post('request/rating', {'request_id': requestId, 'rating': stars, 'comment': ''});
    return a.ok || a.status == 200 ? JibliAnswer(true, '', status: a.status) : a;
  }
}

/// The home's «توصيل» button where parcels are closed in his city: is «جيب لي» open there? Asked like the other
/// services (again after 3 minutes or about 2 km), and only while parcels are closed.
class JibliHomeCache {
  JibliHomeCache._();

  static final notifier = ValueNotifier<JibliHome?>(null);
  static DateTime? _askedAt;
  static double? _lat, _lng;

  static Future<void> refresh(double lat, double lng) async {
    if (bearerToken.isEmpty) return;
    final moved = _lat == null || (lat - _lat!).abs() > 0.02 || (lng - _lng!).abs() > 0.02;
    if (_askedAt != null && !moved && DateTime.now().difference(_askedAt!) < const Duration(minutes: 3)) return;
    _askedAt = DateTime.now();
    _lat = lat;
    _lng = lng;
    final a = await JibliApi.instance.home(lat, lng);
    if (a.ok) {
      notifier.value = JibliHome.of(a.data);
    } else {
      _askedAt = null;
    }
  }
}
