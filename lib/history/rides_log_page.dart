import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;

import '../functions/functions.dart' show bearerToken, myHistory, selectedHistory, url;
import '../jibli/jibli_order_page.dart';
import '../pages/NavigatorPages/history_again.dart';
import '../pages/NavigatorPages/historydetails.dart';
import '../pages/login/login.dart';
import '../styles/styles.dart';
import '../widgets/loading.dart';
import 'history_entry.dart';

/// One page of `GET request/history` (20 orders, every service, newest first).
class HistoryPage {
  const HistoryPage(this.items, {this.more = false, this.error, this.logout = false});

  final List<Map> items;
  final bool more;
  final String? error;
  final bool logout;

  static const _offline = 'ما قدرناش نجيبوا السجل. تأكد من الإنترنت وجرّب مرة ثانية.';

  /// tests replace the network
  static Future<HistoryPage> Function(int page) fetch = _fetch;

  static Future<HistoryPage> _fetch(int page) async {
    try {
      final r = await http.get(Uri.parse('${url}api/v1/request/history?limit=20&page=$page'),
          headers: {'Authorization': 'Bearer ${bearerToken[0].token}', 'Accept': 'application/json'}).timeout(const Duration(seconds: 20));
      if (r.statusCode == 401) return const HistoryPage([], logout: true);
      if (r.statusCode != 200) return const HistoryPage([], error: _offline);
      final j = jsonDecode(r.body);
      final data = [
        for (final m in (j is Map && j['data'] is List ? j['data'] as List : const []))
          if (m is Map && m.isNotEmpty) m
      ];
      final p = j is Map && j['meta'] is Map ? (j['meta'] as Map)['pagination'] : null;
      final more = p is Map && p['current_page'] is num && p['total_pages'] is num ? p['current_page'] < p['total_pages'] : data.length >= 20;
      return HistoryPage(data, more: more);
    } catch (_) {
      return const HistoryPage([], error: _offline);
    }
  }
}

TextStyle _t(double size, {FontWeight weight = FontWeight.w700, Color? color, double height = 1.35}) =>
    GoogleFonts.cairo(fontSize: size, fontWeight: weight, color: color ?? textColor, height: height);

/// «سجل المشاوير» (design board F): every order in one list (rides, trips, parcels, «جيب لي», tow, moving), the
/// cancelled ones and those nobody took too. Two rows of filters, a header per day, and on each card what it
/// was, what he paid and «اطلبه مرة ثانية».
class RidesLogPage extends StatefulWidget {
  const RidesLogPage({super.key, this.now});

  /// Optional clock for deterministic history date grouping in tests.
  final DateTime Function()? now;

  /// tests replace the details page
  static void Function(BuildContext context, HistoryEntry e, List<Map> all)? details;

  @override
  State<RidesLogPage> createState() => _RidesLogPageState();
}

class _RidesLogPageState extends State<RidesLogPage> {
  final _scroll = ScrollController();
  final List<HistoryEntry> _all = [];
  HistoryFilter _filter = const HistoryFilter();
  int _page = 0;
  bool _more = true;
  bool _loading = false;
  bool _refreshing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 700) _next();
    });
    _next();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// the next 20; while a filter shows few cards, the pages after it come by themselves (a few at most)
  Future<void> _next({int auto = 0}) async {
    if (_loading || !_more) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final r = await HistoryPage.fetch(_page + 1);
    if (!mounted) return;
    if (r.logout) {
      Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const Login()), (_) => false);
      return;
    }
    setState(() {
      _loading = false;
      if (r.error != null) {
        _error = r.error;
        return;
      }
      _page++;
      _more = r.more;
      _all.addAll(r.items.map(HistoryEntry.of));
    });
    if (r.error == null && _more && auto < 4 && _cards < 8) unawaited(_next(auto: auto + 1));
  }

  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    final r = await HistoryPage.fetch(1);
    if (!mounted) return;
    setState(() {
      _refreshing = false;
      if (r.error != null) return;
      _all
        ..clear()
        ..addAll(r.items.map(HistoryEntry.of));
      _page = 1;
      _more = r.more;
      _error = null;
    });
  }

  int get _cards => _all.where(_filter.keeps).length;

  void _setFilter(HistoryFilter f) {
    setState(() => _filter = f);
    if (_cards < 8 && _more) _next();
  }

  void _details(HistoryEntry e) {
    if (RidesLogPage.details != null) return RidesLogPage.details!(context, e, [for (final x in _all) x.raw]);
    final jibli = e.jibliId;
    if (jibli != null) {
      JibliOrderPage.open(context, jibli);
      return;
    }
    // the details page reads the list and the index (as the old history did)
    myHistory = [for (final x in _all) x.raw];
    selectedHistory = _all.indexOf(e);
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HistoryDetails()));
  }

  // ---------------------------------------------------------------- looks

  Color get _card => isDarkTheme ? const Color(0xff171B22) : Colors.white;

  Widget _chips<T>(List<(T?, String)> items, T? selected, ValueChanged<T?> pick, {required bool strong, required String keyPrefix}) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          for (final (value, label) in items)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: _Pill(
                key: ValueKey('$keyPrefix-${value is Enum ? value.name : 'all'}'),
                label: label,
                on: value == selected,
                strong: strong,
                onTap: () => pick(value),
              ),
            ),
        ]),
      );

  Widget _empty() => Padding(
        padding: const EdgeInsets.fromLTRB(32, 70, 32, 0),
        child: Column(children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(color: LoadingLook.blue.withValues(alpha: .08), shape: BoxShape.circle),
            child: const Icon(Icons.history_rounded, color: LoadingLook.blue, size: 34),
          ),
          const SizedBox(height: 14),
          Text(_all.isEmpty ? 'ما عندكش طلبات لين توّا' : 'ما فيش طلبات هنا', textAlign: TextAlign.center, style: _t(17, weight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(_all.isEmpty ? 'أول مشوار تطلبه يبان هنا.' : 'بدّل الفلتر وتلقى باقي طلباتك.',
              textAlign: TextAlign.center, style: _t(13.5, weight: FontWeight.w600, color: textColor.withValues(alpha: .55))),
        ]),
      );

  Widget _errorBox(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Container(
          key: const ValueKey('history-error'),
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          decoration: BoxDecoration(color: const Color(0xffD92D20).withValues(alpha: .07), borderRadius: BorderRadius.circular(16)),
          child: Row(children: [
            const Icon(Icons.error_outline_rounded, color: Color(0xffD92D20), size: 20),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: _t(13.5, color: const Color(0xffB42318)))),
            TextButton(onPressed: _next, child: Text('جرّب', style: _t(14, weight: FontWeight.w800, color: LoadingLook.blue))),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final rows = _filter.rows(_all, widget.now?.call() ?? DateTime.now());
    final first = _all.isEmpty && _loading;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: page,
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 16, 4),
              child: Row(children: [
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.arrow_back_rounded, color: textColor),
                  style: IconButton.styleFrom(backgroundColor: textColor.withValues(alpha: .05), fixedSize: const Size(44, 44)),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text('سجل المشاوير', style: _t(21, weight: FontWeight.w800))),
              ]),
            ),
            SizedBox(height: 3, child: _refreshing ? const SlimProgress() : null),
            const SizedBox(height: 6),
            _chips(HistoryFilter.groupsFor(_all), _filter.group, (g) => _setFilter(_filter.withGroup(g)), strong: true, keyPrefix: 'history-group'),
            const SizedBox(height: 8),
            _chips(HistoryFilter.statuses, _filter.status, (s) => _setFilter(_filter.withStatus(s)), strong: false, keyPrefix: 'history-status'),
            const SizedBox(height: 4),
            Expanded(
              child: first
                  ? SkeletonList(key: const ValueKey('history-loading'), count: 5, itemHeight: 128, action: true, color: _card, dark: isDarkTheme)
                  : RefreshIndicator(
                      color: LoadingLook.blue,
                      onRefresh: _refresh,
                      child: ListView.builder(
                        key: const ValueKey('history-list'),
                        controller: _scroll,
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
                        itemCount: rows.length + 1,
                        itemBuilder: (context, i) {
                          if (i == rows.length) {
                            if (_error != null) return _errorBox(_error!);
                            if (_loading) {
                              return Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: SkeletonList(
                                    count: 1, itemHeight: 128, action: true, padding: EdgeInsets.zero, shrinkWrap: true, color: _card, dark: isDarkTheme),
                              );
                            }
                            return rows.isEmpty ? _empty() : const SizedBox(height: 8);
                          }
                          final row = rows[i];
                          if (row is String) {
                            return Padding(
                              padding: EdgeInsets.only(top: i == 0 ? 4 : 14, bottom: 8),
                              child: Text(row, style: _t(14, weight: FontWeight.w800, color: textColor.withValues(alpha: .55))),
                            );
                          }
                          final e = row as HistoryEntry;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: HistoryCard(entry: e, color: _card, onAgain: () => HistoryAgain.open(context, e.raw), onDetails: () => _details(e)),
                          );
                        },
                      ),
                    ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({super.key, required this.label, required this.on, required this.strong, required this.onTap});

  final String label;
  final bool on;
  final bool strong;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = on ? (strong ? LoadingLook.blue : LoadingLook.blue.withValues(alpha: .1)) : textColor.withValues(alpha: .05);
    final fg = on ? (strong ? Colors.white : LoadingLook.blue) : textColor.withValues(alpha: .75);
    return Material(
      color: bg,
      shape: StadiumBorder(side: !strong && on ? BorderSide(color: LoadingLook.blue.withValues(alpha: .35)) : BorderSide.none),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          child: Text(label, style: _t(13.5, weight: on ? FontWeight.w800 : FontWeight.w700, color: fg)),
        ),
      ),
    );
  }
}

/// One order on «سجل المشاوير»: its service tile, what it was, the status, what he paid, and the two buttons.
class HistoryCard extends StatelessWidget {
  const HistoryCard({super.key, required this.entry, required this.onAgain, required this.onDetails, this.color = Colors.white});

  final HistoryEntry entry;
  final VoidCallback onAgain;
  final VoidCallback onDetails;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final muted = textColor.withValues(alpha: .58);
    return Material(
      key: ValueKey('history-card-${e.id}'),
      color: color,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onDetails,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: textColor.withValues(alpha: .07)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: e.color.withValues(alpha: .1), borderRadius: BorderRadius.circular(14)),
                child: Icon(e.icon, color: e.color, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: _t(15, weight: FontWeight.w800))),
                    const SizedBox(width: 8),
                    Container(
                      key: ValueKey('history-status-${e.id}'),
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                      decoration: BoxDecoration(color: e.statusColor.withValues(alpha: .1), borderRadius: BorderRadius.circular(10)),
                      child: Text(e.statusLabel, style: _t(12, weight: FontWeight.w800, color: e.statusColor)),
                    ),
                  ]),
                  if (e.line != null) ...[
                    const SizedBox(height: 2),
                    Text(e.line!,
                        maxLines: 2, overflow: TextOverflow.ellipsis, style: _t(13, weight: FontWeight.w600, color: textColor.withValues(alpha: .78))),
                  ],
                  if (e.meta.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(e.meta, maxLines: 2, overflow: TextOverflow.ellipsis, style: _t(12.5, weight: FontWeight.w600, color: muted)),
                  ],
                ]),
              ),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              if (e.again != null)
                Flexible(
                  child: TextButton.icon(
                    key: ValueKey('history-again-${e.id}'),
                    onPressed: onAgain,
                    style: TextButton.styleFrom(
                      foregroundColor: LoadingLook.blue,
                      backgroundColor: LoadingLook.blue.withValues(alpha: .08),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      minimumSize: const Size(0, 38),
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.replay_outlined, size: 17),
                    label: Text(e.againLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(13.5, weight: FontWeight.w800, color: LoadingLook.blue)),
                  ),
                ),
              const Spacer(),
              TextButton(
                key: ValueKey('history-details-${e.id}'),
                onPressed: onDetails,
                style: TextButton.styleFrom(foregroundColor: muted, minimumSize: const Size(0, 38)),
                child: Text('التفاصيل', style: _t(13.5, weight: FontWeight.w700, color: muted)),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
