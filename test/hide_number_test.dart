import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:taxista/functions/functions.dart';
import 'package:taxista/functions/rider_privacy.dart';
import 'package:taxista/pages/NavigatorPages/hide_number_tile.dart';

/// «إخفاء رقمي عن الكابتن» in the rider's settings: off by default, kept by the server.
void main() {
  late bool serverOn;
  late List<http.Request> sent;
  late int postStatus;

  setUp(() {
    serverOn = false;
    sent = [];
    postStatus = 200;
    userDetails = {'id': 7, 'hide_mobile': false};
    RiderPrivacy.headers = () => {'Content-Type': 'application/json'};
    RiderPrivacy.client = MockClient((request) async {
      sent.add(request);
      if (request.method == 'POST') {
        if (postStatus != 200) {
          return http.Response(jsonEncode({'success': false, 'message': 'ما قدرناش نحفظو، جرّب بعد شوية'}), postStatus,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }
        serverOn = jsonDecode(request.body)['hide_mobile'] == true;
        return http.Response(
            jsonEncode({
              'success': true,
              'message': serverOn ? 'رقمك توا مخفي عن الكابتن، يكلمك من التطبيق ببلاش' : 'رقمك يبان للكابتن في رحلتك',
              'data': {'hide_mobile': serverOn, 'available': true},
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }
      return http.Response(jsonEncode({'success': true, 'data': {'hide_mobile': serverOn, 'available': true}}), 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    });
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: HideNumberTile())));
    await tester.pumpAndSettle();
  }

  bool switchValue(WidgetTester tester) => tester.widget<Switch>(find.byKey(const ValueKey('hide-number-switch'))).value;

  testWidgets('off by default, turning it on tells the server and says so', (tester) async {
    await pump(tester);
    expect(find.text('إخفاء رقمي عن الكابتن'), findsOneWidget);
    expect(switchValue(tester), isFalse);

    await tester.tap(find.byKey(const ValueKey('hide-number-switch')));
    await tester.pumpAndSettle();

    expect(switchValue(tester), isTrue);
    expect(serverOn, isTrue);
    expect(userDetails['hide_mobile'], isTrue);
    expect(sent.last.url.path, endsWith('api/v1/user/privacy'));
    expect(find.text('رقمك توا مخفي عن الكابتن، يكلمك من التطبيق ببلاش'), findsOneWidget);
  });

  testWidgets('the server\'s state wins over an old profile', (tester) async {
    serverOn = true;
    await pump(tester);
    expect(switchValue(tester), isTrue);
  });

  testWidgets('a refused save puts the switch back and gives the reason', (tester) async {
    postStatus = 400;
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('hide-number-switch')));
    await tester.pumpAndSettle();

    expect(switchValue(tester), isFalse);
    expect(userDetails['hide_mobile'], isFalse);
    expect(find.text('ما قدرناش نحفظو، جرّب بعد شوية'), findsOneWidget);
  });

  testWidgets('a server without the setting shows nothing', (tester) async {
    userDetails = {'id': 7};
    RiderPrivacy.client = MockClient((request) async => http.Response('{"message":"Not Found"}', 404));
    await pump(tester);
    expect(find.byKey(const ValueKey('hide-number-tile')), findsNothing);
  });
}
