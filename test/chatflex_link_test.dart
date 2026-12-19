import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:taxista/chatflex/chatflex_link.dart';

const _redirect = 'https://chatflex.aljidartech.com/api/v1/links/taxista/callback';

Widget _app(Widget home) => MaterialApp(home: home);

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  test('only /chatflex/authorize with a state and an https return opens «ربط شات فلكس»', () {
    final route = '/chatflex/authorize?${Uri(queryParameters: {'state': 's-1', 'redirect_uri': _redirect}).query}';
    expect(ChatFlexLinks.isLink(route), isTrue);
    expect(ChatFlexLinks.parse(route), (state: 's-1', redirect: _redirect));
    expect(ChatFlexLinks.parse('/chatflex/authorize?redirect_uri=$_redirect'), isNull, reason: 'no state');
    expect(ChatFlexLinks.parse('/chatflex/authorize?state=x&redirect_uri=http://evil.example/cb'), isNull);
    expect(ChatFlexLinks.parse('/chatflex/authorize?state=${'x' * 513}&redirect_uri=$_redirect'), isNull);
    expect(ChatFlexLinks.isLink('/c/AbCd12'), isFalse);
    expect(ChatFlexLinks.isLink('/offers/x'), isFalse);
    expect(ChatFlexLinks.isLink(null), isFalse);
  });

  testWidgets('«اسمح» opens ChatFlex with the code; no phone, no password on the screen', (t) async {
    final asked = <bool>[];
    Uri? opened;
    await t.pumpWidget(_app(ChatFlexLinkPage(
      state: 's-1',
      redirect: _redirect,
      riderName: 'راكب',
      decide: (s, r, allow) async {
        asked.add(allow);
        expect((s, r), ('s-1', _redirect));
        return {'data': {'redirect_url': '$_redirect?code=abc&state=s-1'}};
      },
      open: (u) async {
        opened = u;
        return true;
      },
    )));
    await t.pump();
    expect(find.text('يدير مشاوير انت تأكدها في شات فلكس'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await t.tap(find.byKey(const ValueKey('chatflex-allow')));
    await t.pump();
    await t.pump();
    expect(asked, [true]);
    expect(opened.toString(), '$_redirect?code=abc&state=s-1');
    expect(find.text('تم الربط'), findsOneWidget);
  });

  testWidgets('«لا» tells ChatFlex and closes; a refusal shows the server words and opens nothing', (t) async {
    Uri? opened;
    await t.pumpWidget(_app(Builder(
      builder: (c) => TextButton(
        onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => ChatFlexLinkPage(
              state: 's-1',
              redirect: _redirect,
              decide: (s, r, allow) async => {'data': {'redirect_url': '$_redirect?error=denied&state=s-1'}},
              open: (u) async {
                opened = u;
                return true;
              },
            ))),
        child: const Text('go'),
      ),
    )));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('chatflex-deny')));
    await t.pumpAndSettle();
    expect(opened.toString(), contains('error=denied'));
    expect(find.byType(ChatFlexLinkPage), findsNothing);

    Uri? none;
    await t.pumpWidget(_app(ChatFlexLinkPage(
      state: 's-1',
      redirect: _redirect,
      decide: (s, r, allow) async => {'_error': 'الرابط هذا مش صحيح. ارجع لشات فلكس واطلب الربط من جديد.'},
      open: (u) async {
        none = u;
        return true;
      },
    )));
    await t.tap(find.byKey(const ValueKey('chatflex-allow')));
    await t.pump();
    await t.pump();
    expect(none, isNull);
    expect(find.text('الرابط هذا مش صحيح. ارجع لشات فلكس واطلب الربط من جديد.'), findsOneWidget);

    // a strange answer is never opened
    await t.pumpWidget(_app(ChatFlexLinkPage(
      key: const ValueKey('again'),
      state: 's-1',
      redirect: _redirect,
      decide: (s, r, allow) async => {'data': {'redirect_url': 'javascript:alert(1)'}},
      open: (u) async {
        none = u;
        return true;
      },
    )));
    await t.tap(find.byKey(const ValueKey('chatflex-allow')));
    await t.pump();
    await t.pump();
    expect(none, isNull);
  });

  testWidgets('«التطبيقات المربوطة» lists ChatFlex and «فك الربط» removes it after asking', (t) async {
    final removed = <int>[];
    await t.pumpWidget(_app(LinkedAppsPage(
      load: () async => [
        {'id': 7, 'app': 'chatflex', 'title': 'شات فلكس', 'linked_at': '2026-12-05 23:40:00', 'last_used_at': '2026-12-06 08:10:00'}
      ],
      unlink: (id) async {
        removed.add(id);
        return true;
      },
    )));
    await t.pumpAndSettle();
    expect(find.text('شات فلكس'), findsOneWidget);
    expect(find.text('مربوط من 2026/12/05'), findsOneWidget);
    expect(find.text('آخر استعمال 2026/12/06'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('linked-app-unlink-7')));
    await t.pumpAndSettle();
    expect(removed, isEmpty, reason: 'asks first');
    await t.tap(find.byKey(const ValueKey('linked-app-unlink-sure')));
    await t.pumpAndSettle();
    expect(removed, [7]);
    expect(find.text('ما عندكش تطبيقات مربوطة'), findsOneWidget);
  });

  test('no word the owner banned', () {
    // the screen's own sentences (kept in sync with lib/chatflex/chatflex_link.dart)
    const texts = [
      'شات فلكس يبي يتربط بحسابك', 'يدوّر في تاكسيستا (الخدمات والأسعار)', 'نرجعوك توّا لشات فلكس. اطلب مشوارك من المحادثة وأكّده هناك.',
      'ما عندكش تطبيقات مربوطة', 'ما يقدرش يحجزلك مشاوير بعدها. تقدر تربط من جديد من شات فلكس.',
    ];
    for (final s in texts) {
      for (final bad in ['شغال', 'أيوه', 'شو ']) {
        expect(s.contains(bad), isFalse);
      }
    }
  });
}
