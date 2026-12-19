import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../functions/functions.dart';
import 'transfer_models.dart';

/// One answer of the transfers API: the data, or the sentence to show the rider as is.
class TransferResult<T> {
  const TransferResult.ok(T this.data)
      : error = null,
        status = 200;
  const TransferResult.fail(String this.error, this.status) : data = null;

  final T? data;
  final String? error;
  final int status;

  bool get ok => error == null;
}

/// api/v1/user/transfers: state, lookup, send, favourites. The phone only ever travels in POST bodies.
class TransferApi {
  const TransferApi._();

  /// tests put a MockClient here
  @visibleForTesting
  static http.Client? client;

  static const String failed = 'صار خلل. جرّب مرة ثانية.';
  static const String offline = 'ما فيش اتصال. جرّب مرة ثانية.';

  static Map<String, String> get _headers => {
        'Authorization': 'Bearer ${bearerToken.isEmpty ? '' : bearerToken[0].token}',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };

  static Uri _u(String path) => Uri.parse('${url}api/v1/user/$path');

  static Future<http.Response> _get(String path) =>
      client != null ? client!.get(_u(path), headers: _headers) : http.get(_u(path), headers: _headers);

  static Future<http.Response> _post(String path, Map<String, dynamic> body) => client != null
      ? client!.post(_u(path), headers: _headers, body: jsonEncode(body))
      : http.post(_u(path), headers: _headers, body: jsonEncode(body));

  static Future<TransferResult<TransferState>> state() =>
      _call(() => _get('transfers'), TransferState.fromJson);

  /// [auto]: the name shows by itself once the number is complete (v1.2: 20 numbers a day, then 429
  /// `lookup_limit` and the «كمّل» button again)
  static Future<TransferResult<List<TransferAccount>>> lookup(String phone, {bool auto = false}) =>
      _call(() => _post('transfers/lookup', {'phone': phone, if (auto) 'auto': true}), TransferAccount.listFrom);

  /// [fee] is the fee the rider SAW; [clientKey] stays the same for every retry of one transfer.
  static Future<TransferResult<TransferReceipt>> send({
    required String phone,
    required String role,
    required double amount,
    required double fee,
    required String clientKey,
  }) =>
      _call(
          () => _post('transfers/send', {
                'phone': phone,
                'role': role,
                'amount': TransferMoney.minor(amount) / 100,
                'fee': TransferMoney.minor(fee) / 100,
                'client_key': clientKey,
              }),
          TransferReceipt.fromJson,
          timeout: const Duration(seconds: 25));

  /// «المفضلين» on the account: {favourites: [{phone, role, label, first_name, found, added_at}], max}. An older
  /// server answers 404 (the favourites then stay on this phone).
  static Future<TransferResult<Map<String, dynamic>>> favourites() => _call(() => _get('transfers/favourites'), (d) => d);

  /// a star on; the answer is the whole list again
  static Future<TransferResult<Map<String, dynamic>>> addFavourite(String phone, {String? role, String? label}) =>
      _call(() => _post('transfers/favourites', {'phone': phone, if (role != null) 'role': role, if (label != null) 'label': label}), (d) => d);

  /// a star off; the answer is the whole list again
  static Future<TransferResult<Map<String, dynamic>>> removeFavourite(String phone) =>
      _call(() => _post('transfers/favourites/remove', {'phone': phone}), (d) => d);

  /// «rid-<ms>-<10 base36>»: one per transfer, made when the rider taps the final confirm.
  static String newClientKey([Random? random]) {
    final r = random ?? Random.secure();
    const chars = '0123456789abcdefghijklmnopqrstuvwxyz';
    final tail = String.fromCharCodes([for (var i = 0; i < 10; i++) chars.codeUnitAt(r.nextInt(chars.length))]);
    return 'rid-${DateTime.now().millisecondsSinceEpoch}-$tail';
  }

  static Future<TransferResult<T>> _call<T>(
    Future<http.Response> Function() request,
    T Function(Map<String, dynamic>) parse, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final http.Response r;
    try {
      r = await request().timeout(timeout);
    } catch (_) {
      return const TransferResult.fail(offline, 0);
    }
    Object? body;
    try {
      body = jsonDecode(utf8.decode(r.bodyBytes));
    } catch (_) {
      body = null;
    }
    if (body is! Map) return TransferResult.fail(failed, r.statusCode);
    if (r.statusCode == 200 && body['success'] == true) {
      try {
        final data = body['data'];
        return TransferResult.ok(parse(data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{}));
      } catch (_) {
        return TransferResult.fail(failed, r.statusCode);
      }
    }
    // a refusal is the server's own Arabic sentence; anything else (5xx, a framework error) is ours
    final message = '${body['message'] ?? ''}'.trim();
    if (r.statusCode >= 400 && r.statusCode < 500 && body['success'] == false && message.isNotEmpty) {
      return TransferResult.fail(message, r.statusCode);
    }
    return TransferResult.fail(failed, r.statusCode);
  }
}
