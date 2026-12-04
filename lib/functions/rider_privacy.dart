import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'functions.dart';

/// «إخفاء رقمي عن الكابتن»: off by default. When on, the captain never gets the rider's number:
/// he calls him free through the app, and when he does not answer the captain calls support.
class RiderPrivacy {
  /// replaced in tests
  static http.Client client = http.Client();
  static Map<String, String> Function() headers = () => {
        'Authorization': 'Bearer ${bearerToken[0].token}',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };

  static Uri get _uri => Uri.parse('${url}api/v1/user/privacy');

  /// what the profile says (the switch shows this until the server answers)
  static bool get hidden => userDetails['hide_mobile'] == true;

  /// the server's state: null when it cannot say (no internet, a server without the setting)
  static Future<bool?> load() async {
    try {
      final r = await client.get(_uri, headers: headers()).timeout(const Duration(seconds: 8));
      if (r.statusCode != 200) return null;
      final data = jsonDecode(r.body)['data'];
      if (data is! Map || data['available'] == false) return null;
      final on = data['hide_mobile'] == true;
      userDetails['hide_mobile'] = on;
      return on;
    } catch (_) {
      return null;
    }
  }

  /// turns it on or off: (ok, the server's sentence or why not)
  static Future<({bool ok, String message})> set(bool hide) async {
    try {
      final r = await client
          .post(_uri, headers: headers(), body: jsonEncode({'hide_mobile': hide}))
          .timeout(const Duration(seconds: 10));
      final body = jsonDecode(r.body);
      final message = (body is Map ? body['message'] : null)?.toString() ?? '';
      if (r.statusCode == 200 && body is Map && body['success'] != false) {
        userDetails['hide_mobile'] = hide;
        return (ok: true, message: message);
      }
      return (ok: false, message: message.isEmpty ? 'ما قدرناش نحفظوها توا، جرّب بعد شوية.' : message);
    } catch (_) {
      return (ok: false, message: 'تأكد من الإنترنت وجرّب مرة ثانية.');
    }
  }
}
