import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taxista/transfers/transfer_api.dart';
import 'package:taxista/transfers/transfer_book.dart';

/// «المفضلين» of «تحويل» on the account (owner 2026-12-19): this phone's favourites go up once, then the server's
/// list (up to 12) is the one shown; an older server (404) keeps them on this phone as before (up to 8).
/// Made-up numbers and names only.
class FakeFavouritesServer {
  FakeFavouritesServer({this.names = const {}, this.max = 12});

  /// 09… → the first name the server shows (absent: no account)
  final Map<String, String> names;
  final int max;
  final rows = <Map<String, dynamic>>[];
  final calls = <String>[];

  /// path tail → a forced answer (e.g. offline) for the next calls
  http.Response? Function(http.Request r)? override;

  Map<String, dynamic> _list() => {
        'favourites': [
          for (final f in rows)
            {
              'phone': f['phone'],
              'role': f['role'],
              'label': f['label'],
              'first_name': names[f['phone']],
              'found': names.containsKey(f['phone']),
              'added_at': '2026-12-19 10:00',
            }
        ],
        'max': max,
      };

  http.Response _ok(Object data) =>
      http.Response.bytes(utf8.encode(jsonEncode({'success': true, 'message': 'success', 'data': data})), 200, headers: {'content-type': 'application/json'});

  http.Response _no(int status, String message, [Map<String, dynamic>? data]) => http.Response.bytes(
      utf8.encode(jsonEncode({'success': false, 'message': message, if (data != null) 'data': data})), status,
      headers: {'content-type': 'application/json'});

  MockClient client() => MockClient((r) async {
        final path = r.url.path;
        final forced = override?.call(r);
        if (forced != null) return forced;
        if (!path.contains('/transfers/favourites')) return http.Response('not found', 404);
        final body = r.body.isEmpty ? const {} : jsonDecode(r.body) as Map;
        calls.add('${r.method} ${path.split('/api/v1/user/').last}${body['phone'] != null ? ' ${body['phone']}' : ''}');
        if (r.method == 'GET') return _ok(_list());
        final phone = '${body['phone']}';
        if (path.endsWith('/remove')) {
          rows.removeWhere((f) => f['phone'] == phone);
          return _ok(_list());
        }
        if (!RegExp(r'^09\d{8}$').hasMatch(phone)) return _no(422, 'اكتب الرقم كامل: 09xxxxxxxx.');
        final i = rows.indexWhere((f) => f['phone'] == phone);
        if (i >= 0) {
          if (body['role'] != null) rows[i]['role'] = body['role'];
          return _ok(_list());
        }
        if (rows.length >= max) return _no(422, 'المفضلين كملوا ($max). شيل واحد الأول.', {'code': 'favourites_full'});
        rows.add({'phone': phone, 'role': body['role'], 'label': body['label']});
        return _ok(_list());
      });
}

void main() {
  late FakeFavouritesServer server;

  const salem = TransferContact(phone: '0911111111', name: 'سالم علي الفيتوري', photo: 'https://img/s.jpg', roleLabel: 'كابتن', car: 'Hyundai', amount: 50, at: 5);
  const hadi = TransferContact(phone: '0922222222', name: 'الهادي محمد', role: 'driver');

  Future<TransferBook> withLocal(List<TransferContact> favs, {String account = '7'}) async {
    SharedPreferences.setMockInitialValues({
      'transfer_book_v1:$account': jsonEncode({
        'favourites': [for (final c in favs) c.toJson()],
        'recent': [],
      }),
    });
    return TransferBook.load(account);
  }

  setUp(() {
    server = FakeFavouritesServer(names: {'0911111111': 'سالم', '0922222222': 'الهادي'});
    TransferApi.client = server.client();
  });
  tearDown(() => TransferApi.client = null);

  test('first run with the new server: this phone\'s favourites go up once, then the account\'s list is shown', () async {
    final b = await withLocal([salem, hadi]);
    expect(await b.sync(), isTrue);
    expect(server.calls, ['GET transfers/favourites', 'POST transfers/favourites 0911111111', 'POST transfers/favourites 0922222222']);
    expect(server.rows.map((r) => r['role']), ['driver', 'driver']);
    expect(b.onAccount, isTrue);
    expect(b.max, 12);
    expect([for (final f in b.favourites) f.phone], ['0911111111', '0922222222']);
    final s = b.favourites.first;
    expect(s.name, 'سالم علي الفيتوري', reason: 'the whole name he knew, while it is the same person');
    expect(s.photo, 'https://img/s.jpg', reason: 'what this phone knows stays with it');
    expect(s.amount, 50);

    // next opening (same phone): nothing goes up again
    server.calls.clear();
    final again = await TransferBook.load('7');
    expect(again.favourites.length, 2, reason: 'kept here too, shown at once');
    expect(await again.sync(), isTrue);
    expect(server.calls, ['GET transfers/favourites']);
  });

  test('a new phone: the account\'s favourites come with him', () async {
    server.rows.addAll([
      {'phone': '0922222222', 'role': 'driver', 'label': null},
      {'phone': '0933333333', 'role': null, 'label': 'خوي'},
    ]);
    SharedPreferences.setMockInitialValues({});
    final b = await TransferBook.load('7');
    expect(b.favourites, isEmpty);
    expect(await b.sync(), isTrue);
    expect(server.calls, ['GET transfers/favourites'], reason: 'nothing of this phone to send up');
    expect([for (final f in b.favourites) f.firstName], ['الهادي', 'خوي'], reason: 'a number with no account shows his own word for it');
    expect(b.favourites.last.role, 'driver');
    expect(b.isFavourite('0922222222', 'rider'), isTrue, reason: 'on the account one number is one favourite');
  });

  test('the star on the account: on, off, the server\'s refusal, full at 12 without asking', () async {
    SharedPreferences.setMockInitialValues({});
    final b = await TransferBook.load('7');
    await b.sync();
    expect(await b.toggle(salem), isNull);
    expect(server.rows.single['phone'], '0911111111');
    expect(b.favourites.single.photo, 'https://img/s.jpg');
    expect(await b.toggle(salem), isNull, reason: 'the star again takes it off');
    expect(server.rows, isEmpty);
    expect(b.favourites, isEmpty);
    expect(server.calls.last, 'POST transfers/favourites/remove 0911111111');

    expect(await b.toggle(const TransferContact(phone: '0912', name: 'x')), 'اكتب الرقم كامل: 09xxxxxxxx.');
    expect(b.favourites, isEmpty);

    for (var i = 0; i < 12; i++) {
      expect(await b.toggle(TransferContact(phone: '09400000${i.toString().padLeft(2, '0')}', name: 'كابتن $i')), isNull);
    }
    server.calls.clear();
    expect(await b.toggle(const TransferContact(phone: '0940000099', name: 'ثالث عشر')), 'المفضلين كملوا (12). شيل واحد الأول.');
    expect(server.calls, isEmpty, reason: 'full: nothing asked');

    server.override = (_) => http.Response('offline', 503);
    expect(await b.toggle(b.favourites.first), 'صار خلل. جرّب مرة ثانية.');
    expect(b.favourites.length, 12, reason: 'nothing changes when the server could not do it');
  });

  test('an older server (404): the favourites stay on this phone, up to 8, as before', () async {
    TransferApi.client = MockClient((_) async => http.Response('<html>Not Found</html>', 404));
    final b = await withLocal([salem]);
    expect(await b.sync(), isFalse);
    expect(b.onAccount, isFalse);
    expect(b.max, 8);
    expect(await b.toggle(hadi), isNull);
    expect((await TransferBook.load('7')).favourites.length, 2);
    final prefs = await SharedPreferences.getInstance();
    expect(jsonDecode(prefs.getString('transfer_book_v1:7')!)['uploaded'], isNull, reason: 'they go up once the new server is there');
  });

  test('offline in the middle of sending them up: the rest goes up next time, none twice', () async {
    final b = await withLocal([salem, hadi]);
    server.override = (r) => r.method == 'POST' && r.body.contains('0922222222') ? http.Response('down', 502) : null;
    expect(await b.sync(), isFalse);
    expect(server.rows.map((r) => r['phone']), ['0911111111']);
    expect(b.onAccount, isFalse, reason: 'still this phone\'s list');
    expect(b.favourites.length, 2);

    server.override = null;
    server.calls.clear();
    final again = await TransferBook.load('7');
    expect(await again.sync(), isTrue);
    expect(server.calls, ['GET transfers/favourites', 'POST transfers/favourites 0922222222']);
    expect(server.rows.map((r) => r['phone']), ['0911111111', '0922222222']);
  });

  test('a number the server refuses stays out; the others go up', () async {
    final b = await withLocal([const TransferContact(phone: '12345', name: 'خطأ'), salem]);
    expect(await b.sync(), isTrue);
    expect([for (final f in b.favourites) f.phone], ['0911111111']);
  });

  test('offline: what this phone keeps is shown', () async {
    TransferApi.client = MockClient((_) async => throw http.ClientException('no route'));
    final b = await withLocal([salem]);
    expect(await b.sync(), isFalse);
    expect(b.favourites.single.phone, '0911111111');
  });
}
