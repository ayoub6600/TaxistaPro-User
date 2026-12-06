import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../community/community_kit.dart';
import '../functions/functions.dart';
import '../styles/styles.dart';
import '../widgets/chat/chat_kit.dart';

/// «ربط شات فلكس» (owner 2026-12-05): ChatFlex asks to link this rider's Taxista account. The page
/// opens inside the app (the rider is already signed in: no phone, no password) from
///   taxistarider://open/chatflex/authorize?state=…&redirect_uri=…
/// (the app's existing scheme; Flutter gets the route /chatflex/authorize?…). «اسمح» asks the server for
/// ChatFlex's callback with a one-time code and opens it; «لا» opens it with error=denied.
class ChatFlexLinks {
  static const path = '/chatflex/authorize';

  /// a link that came before sign-in: kept until the home screen is up
  static ({String state, String redirect})? pending;

  static ({String state, String redirect})? parse(String? route) {
    final uri = Uri.tryParse(route ?? '');
    if (uri == null || uri.path != path) return null;
    final state = uri.queryParameters['state'] ?? '';
    final redirect = uri.queryParameters['redirect_uri'] ?? '';
    if (state.isEmpty || state.length > 512 || !redirect.startsWith('https://')) return null;
    return (state: state, redirect: redirect);
  }

  static bool isLink(String? route) => Uri.tryParse(route ?? '')?.path == path;

  /// the home screen is up and signed in: open the kept link
  static void flush(NavigatorState? nav) {
    final p = pending;
    if (p == null || nav == null || bearerToken.isEmpty) return;
    pending = null;
    nav.push(MaterialPageRoute(builder: (_) => ChatFlexLinkPage(state: p.state, redirect: p.redirect)));
  }
}

/// api/v1/user/chatflex/* and api/v1/user/linked-apps. Every call answers a map; '_error' holds the
/// server's words when it said no, null means no connection.
class ChatFlexLinkApi {
  static Map<String, String> get _headers => {
        'Authorization': 'Bearer ${bearerToken.isEmpty ? '' : bearerToken[0].token}',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };

  static Map<String, dynamic>? _read(http.Response r) {
    final body = jsonDecode(utf8.decode(r.bodyBytes));
    if (body is! Map) return null;
    if (r.statusCode >= 300 || body['success'] == false) {
      return {'_error': (body['message'] ?? '').toString(), '_status': r.statusCode};
    }
    final data = body['data'];
    return {'data': data, 'message': body['message']};
  }

  /// {data: {redirect_url}} or {_error}
  static Future<Map<String, dynamic>?> decide(String state, String redirect, bool allow) async {
    if (bearerToken.isEmpty) return null;
    try {
      return _read(await http
          .post(Uri.parse('${url}api/v1/user/chatflex/authorize'),
              headers: _headers, body: jsonEncode({'state': state, 'redirect_uri': redirect, 'decision': allow ? 'allow' : 'deny'}))
          .timeout(const Duration(seconds: 15)));
    } catch (_) {
      return null;
    }
  }

  static Future<List<Map>?> linkedApps() async {
    if (bearerToken.isEmpty) return null;
    try {
      final r = _read(await http.get(Uri.parse('${url}api/v1/user/linked-apps'), headers: _headers).timeout(const Duration(seconds: 12)));
      final data = r?['data'];
      return data is List ? [for (final a in data) if (a is Map) a] : null;
    } catch (_) {
      return null;
    }
  }

  static Future<bool> unlink(int id) async {
    try {
      final r = _read(await http.delete(Uri.parse('${url}api/v1/user/linked-apps/$id'), headers: _headers).timeout(const Duration(seconds: 12)));
      return r != null && !r.containsKey('_error');
    } catch (_) {
      return false;
    }
  }
}

typedef ChatFlexDecide = Future<Map<String, dynamic>?> Function(String state, String redirect, bool allow);
typedef ChatFlexOpen = Future<bool> Function(Uri uri);

Future<bool> _openOutside(Uri uri) => launchUrl(uri, mode: LaunchMode.externalApplication);

/// The two apps side by side, drawn (no new image files in a patch).
class ChatFlexPair extends StatelessWidget {
  final double size;
  const ChatFlexPair({super.key, this.size = 68});

  static const chatflexA = Color(0xFF6D4AFF);
  static const chatflexB = Color(0xFFB14CFF);

  Widget _badge(List<Color> colors, IconData icon) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(size * .28),
          boxShadow: [BoxShadow(color: colors.first.withValues(alpha: .25), blurRadius: 14, offset: const Offset(0, 6))],
        ),
        child: Icon(icon, color: Colors.white, size: size * .5),
      );

  @override
  Widget build(BuildContext context) {
    final p = CommunityLook.palette;
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      _badge([theme, themeCyan], Icons.local_taxi_rounded),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Icon(Icons.link_rounded, color: p.sub, size: 26),
      ),
      _badge(const [chatflexA, chatflexB], Icons.chat_bubble_rounded),
    ]);
  }
}

class ChatFlexLinkPage extends StatefulWidget {
  final String state;
  final String redirect;
  final ChatFlexDecide? decide;
  final ChatFlexOpen? open;
  final String? riderName;

  const ChatFlexLinkPage({super.key, required this.state, required this.redirect, this.decide, this.open, this.riderName});

  @override
  State<ChatFlexLinkPage> createState() => _ChatFlexLinkPageState();
}

class _ChatFlexLinkPageState extends State<ChatFlexLinkPage> {
  bool _busy = false;
  bool _done = false;
  String? _error;

  Future<void> _answer(bool allow) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = await (widget.decide ?? ChatFlexLinkApi.decide)(widget.state, widget.redirect, allow);
    if (!mounted) return;
    final link = (r?['data'] is Map ? (r!['data'] as Map)['redirect_url'] : null)?.toString() ?? '';
    final uri = Uri.tryParse(link);
    if (r == null || r.containsKey('_error') || uri == null || uri.scheme != 'https') {
      setState(() {
        _busy = false;
        _error = r == null
            ? 'ما وصلناش للسيرفر. تأكد من النت وجرّب مرة ثانية.'
            : ((r['_error'] ?? '').toString().isNotEmpty ? r['_error'].toString() : 'صار خلل. ارجع لشات فلكس واطلب الربط من جديد.');
      });
      return;
    }
    setState(() {
      _busy = false;
      _done = allow;
    });
    await (widget.open ?? _openOutside)(uri);
    if (mounted && !allow) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final p = CommunityLook.palette;
    final name = (widget.riderName ?? userDetails['name'] ?? '').toString().trim();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: p.background,
        appBar: communityAppBar(context, 'ربط شات فلكس'),
        body: SafeArea(
          top: false,
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
            Container(
              padding: const EdgeInsets.fromLTRB(18, 24, 18, 18),
              decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(22), border: Border.all(color: p.line)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const ChatFlexPair(),
                const SizedBox(height: 18),
                Text(_done ? 'تم الربط' : 'شات فلكس يبي يتربط بحسابك',
                    textAlign: TextAlign.center, style: p.text(20, weight: FontWeight.w800)),
                if (name.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text('الحساب: $name', textAlign: TextAlign.center, style: p.text(13, color: p.sub)),
                ],
                const SizedBox(height: 16),
                if (_done)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: CommunityLook.good.withValues(alpha: .1), borderRadius: BorderRadius.circular(16)),
                    child: Row(children: [
                      const Icon(Icons.check_circle_rounded, color: CommunityLook.good),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text('نرجعوك توّا لشات فلكس. اطلب رحلتك من المحادثة وأكّدها هناك.',
                            style: p.text(14, color: CommunityLook.good, weight: FontWeight.w600, height: 1.6)),
                      ),
                    ]),
                  )
                else ...[
                  Text('شات فلكس يبي:', style: p.text(14, color: p.sub)),
                  const SizedBox(height: 8),
                  Container(
                    decoration: BoxDecoration(color: themePaleBlue.withValues(alpha: p.dark ? .08 : 1), borderRadius: BorderRadius.circular(16)),
                    child: Column(children: [
                      _want(p, Icons.person_rounded, 'يشوف اسمك'),
                      _want(p, Icons.search_rounded, 'يدوّر في تاكسيستا (الخدمات والأسعار)'),
                      _want(p, Icons.local_taxi_rounded, 'يدير رحلات انت تأكدها في شات فلكس', last: true),
                    ]),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, key: const ValueKey('chatflex-link-error'), style: p.text(13, color: verifyDeclined, height: 1.6)),
                ],
                const SizedBox(height: 18),
                if (!_done) ...[
                  SizedBox(
                    height: 52,
                    child: FilledButton(
                      key: const ValueKey('chatflex-allow'),
                      onPressed: _busy ? null : () => _answer(true),
                      style: FilledButton.styleFrom(backgroundColor: theme, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                      child: _busy
                          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                          : Text('اسمح', style: p.text(17, weight: FontWeight.w800, color: Colors.white)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 50,
                    child: OutlinedButton(
                      key: const ValueKey('chatflex-deny'),
                      onPressed: _busy ? null : () => _answer(false),
                      style: OutlinedButton.styleFrom(
                          side: BorderSide(color: p.line, width: 1.5), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                      child: Text('لا', style: p.text(16, weight: FontWeight.w700)),
                    ),
                  ),
                ] else
                  SizedBox(
                    height: 50,
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      style: OutlinedButton.styleFrom(
                          side: BorderSide(color: theme, width: 1.5), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                      child: Text('رجوع لتاكسيستا', style: p.text(16, weight: FontWeight.w700, color: theme)),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 14),
            Text('ما فيش رحلة تنحجز من غير ما تضغط «تأكيد» في شات فلكس. الدفع كاش للكابتن زي العادة. '
                'تقدر تفك الربط في أي وقت من «التطبيقات المربوطة».',
                textAlign: TextAlign.center, style: p.text(12.5, color: p.sub, height: 1.8)),
          ]),
        ),
      ),
    );
  }

  Widget _want(ChatPalette p, IconData icon, String text, {bool last = false}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: theme.withValues(alpha: .12)))),
        child: Row(children: [
          Icon(icon, color: theme, size: 22),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: p.text(14.5, weight: FontWeight.w600, height: 1.5))),
        ]),
      );
}

/// «التطبيقات المربوطة»: what the rider linked to Taxista (ChatFlex), with «فك الربط».
class LinkedAppsPage extends StatefulWidget {
  final Future<List<Map>?> Function()? load;
  final Future<bool> Function(int id)? unlink;

  const LinkedAppsPage({super.key, this.load, this.unlink});

  @override
  State<LinkedAppsPage> createState() => _LinkedAppsPageState();
}

class _LinkedAppsPageState extends State<LinkedAppsPage> {
  List<Map>? _apps;
  bool _loaded = false;
  int? _removing;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final apps = await (widget.load ?? ChatFlexLinkApi.linkedApps)();
    if (!mounted) return;
    setState(() {
      _apps = apps ?? _apps;
      _loaded = true;
    });
  }

  static String day(Object? at) {
    final s = (at ?? '').toString();
    final d = DateTime.tryParse(s.replaceFirst(' ', 'T'));
    return d == null ? '' : '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';
  }

  Future<void> _unlink(Map app) async {
    final p = CommunityLook.palette;
    final id = (app['id'] as num?)?.toInt();
    if (id == null) return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: p.surface,
          title: Text('نفكّوا الربط مع ${app['title'] ?? 'شات فلكس'}؟', style: p.text(17, weight: FontWeight.w800)),
          content: Text('ما يقدرش يحجزلك رحلات بعدها. تقدر تربط من جديد من شات فلكس.', style: p.text(14, color: p.sub, height: 1.6)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text('خليه', style: p.text(15, color: p.sub))),
            TextButton(
                key: const ValueKey('linked-app-unlink-sure'),
                onPressed: () => Navigator.pop(c, true),
                child: Text('فك الربط', style: p.text(15, weight: FontWeight.w800, color: verifyDeclined))),
          ],
        ),
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _removing = id);
    final ok = await (widget.unlink ?? ChatFlexLinkApi.unlink)(id);
    if (!mounted) return;
    setState(() {
      _removing = null;
      if (ok) _apps = [for (final a in _apps ?? const <Map>[]) if ((a['id'] as num?)?.toInt() != id) a];
    });
    if (!ok) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('ما قدرناش نفكّوا الربط توّا. جرّب بعد شوية.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = CommunityLook.palette;
    final apps = _apps ?? const <Map>[];
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: p.background,
        appBar: communityAppBar(context, 'التطبيقات المربوطة', subtitle: 'تطبيقات تقدر تحجزلك رحلات تاكسيستا بعد تأكيدك'),
        body: !_loaded
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
                  if (apps.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: p.line)),
                      child: Column(children: [
                        const ChatFlexPair(size: 54),
                        const SizedBox(height: 14),
                        Text('ما عندكش تطبيقات مربوطة', style: p.text(17, weight: FontWeight.w800)),
                        const SizedBox(height: 6),
                        Text('تقدر تربط تاكسيستا من شات فلكس، وتطلب رحلتك من المحادثة.',
                            textAlign: TextAlign.center, style: p.text(13.5, color: p.sub, height: 1.7)),
                      ]),
                    ),
                  for (final a in apps)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: p.line)),
                      child: Row(children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(colors: [ChatFlexPair.chatflexA, ChatFlexPair.chatflexB]),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Icon(Icons.chat_bubble_rounded, color: Colors.white, size: 24),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text((a['title'] ?? 'شات فلكس').toString(), style: p.text(16, weight: FontWeight.w800)),
                            Text('مربوط من ${day(a['linked_at'])}', style: p.text(12.5, color: p.sub)),
                            if (day(a['last_used_at']).isNotEmpty) Text('آخر استعمال ${day(a['last_used_at'])}', style: p.text(12.5, color: p.sub)),
                          ]),
                        ),
                        _removing == (a['id'] as num?)?.toInt()
                            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.2))
                            : TextButton(
                                key: ValueKey('linked-app-unlink-${a['id']}'),
                                onPressed: () => _unlink(a),
                                style: TextButton.styleFrom(
                                    backgroundColor: verifyDeclined.withValues(alpha: .08),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                                child: Text('فك الربط', style: p.text(13.5, weight: FontWeight.w700, color: verifyDeclined)),
                              ),
                      ]),
                    ),
                ]),
              ),
      ),
    );
  }
}
