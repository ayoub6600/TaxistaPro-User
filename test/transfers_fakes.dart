// Made-up answers of api/v1/user/transfers for the transfers tests and shots (no real people).
import 'dart:convert';

import 'package:http/http.dart' as http;

/// a rider with 120.50 in his wallet, 20 of it gift money
Map<String, dynamic> fakeState({
  bool offered = true,
  String? whyNot,
  num balance = 120.5,
  num gift = 20,
  num? transferable,
  num sendable = 99.5,
  num dailyLeft = 100,
  int countLeft = 10,
  List<String> toRoles = const ['driver'],
}) =>
    {
      'offered': offered,
      'why_not': whyNot,
      'fee_percent': 1,
      'min': 0.25,
      'daily_max': 100,
      'daily_left': dailyLeft,
      'count_max': 10,
      'count_left': countLeft,
      'balance': balance,
      'transferable': transferable ?? balance - gift,
      'gift': gift,
      'sendable': sendable,
      'to_roles': toRoles,
      'hold': {'amount': 0, 'lines': []},
      'withdrawable': null,
      'lines': [],
    };

const Map<String, dynamic> fakeCaptain = {
  'role': 'driver',
  'role_label': 'كابتن',
  'name': 'سالم علي الفيتوري',
  'phone': '0912345678',
  'photo': '',
  'car': {'make': 'Hyundai', 'model': 'Elantra', 'color': 'أبيض', 'plate': '5-123456'},
};

const Map<String, dynamic> fakeRiderAccount = {
  'role': 'rider',
  'role_label': 'زبون',
  'name': 'سالم علي الفيتوري',
  'phone': '0912345678',
  'photo': '',
  'car': null,
};

Map<String, dynamic> fakeReceipt({num amount = 50, num fee = 0.5, num balance = 70, String role = 'driver'}) => {
      'receipt': 'TR-000012',
      'amount': amount,
      'fee': fee,
      'total': amount + fee,
      'balance': balance,
      'name': 'سالم علي الفيتوري',
      'first_name': 'سالم',
      'role': role,
      'at': '2026-12-17 14:05',
      'duplicate': false,
    };

http.Response jsonResponse(int status, Object body) => http.Response.bytes(utf8.encode(jsonEncode(body)), status,
    headers: {'content-type': 'application/json; charset=utf-8'});

http.Response okData(Object data) => jsonResponse(200, {'success': true, 'message': '', 'data': data});

http.Response refused(int status, String message) => jsonResponse(status, {'success': false, 'message': message});
