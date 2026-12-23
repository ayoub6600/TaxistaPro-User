/// «المحل والكابتن مع بعض» as the server says it (docs/jibli_api.md §13): who collects, the store's answer, and a
/// missing item's case with its card and its call. Every key is extra: a server without `store_flow` sends none,
/// and every reader gives «nothing» then.
library;

import 'jibli_models.dart';

/// the phone's clock (tests give the test's own)
class JbClock {
  JbClock._();

  static DateTime Function() now = DateTime.now;

  /// the seconds from now to [until], never under 0
  static int left(DateTime until) {
    final ms = until.difference(now()).inMilliseconds;
    return ms <= 0 ? 0 : (ms / 1000).ceil();
  }
}

/// «لو صنف مش موجود؟»: one of the server's choices (§13.2 `missing_prefs`)
class JibliMissingPref {
  const JibliMissingPref({required this.key, required this.label, this.note = '', this.isDefault = false});

  /// the home's list; empty on a server (or a country) without the store flow
  static List<JibliMissingPref> list(Object? v) => [
        for (final m in jbMaps(v))
          if (jbStr(m['key']).isNotEmpty && jbStr(m['label']).isNotEmpty)
            JibliMissingPref(key: jbStr(m['key']), label: jbStr(m['label']), note: jbStr(m['note']), isDefault: m['default'] == true),
      ];

  /// the choice a new basket starts with: the server's default, else its first; null when it sent none
  static String? first(List<JibliMissingPref> prefs) {
    if (prefs.isEmpty) return null;
    for (final p in prefs) {
      if (p.isDefault) return p.key;
    }
    return prefs.first.key;
  }

  /// ask · swap · drop
  final String key;
  final String label;
  final String note;
  final bool isDefault;
}

/// the store's clock on a store-mode order (§13.3 `store_times`)
class JibliStoreTimes {
  const JibliStoreTimes({this.ringUntil, this.secondsLeft, this.acceptedAt, this.readyAt, this.timeoutAt, this.until});

  static JibliStoreTimes? of(Object? v) {
    if (v is! Map) return null;
    final left = jbInt(v['seconds_left']);
    final ring = DateTime.tryParse(jbStr(v['ring_until']));
    return JibliStoreTimes(
      ringUntil: ring,
      secondsLeft: left,
      acceptedAt: DateTime.tryParse(jbStr(v['accepted_at'])),
      readyAt: DateTime.tryParse(jbStr(v['ready_at'])),
      timeoutAt: DateTime.tryParse(jbStr(v['timeout_at'])),
      until: left != null ? JbClock.now().add(Duration(seconds: left)) : ring,
    );
  }

  final DateTime? ringUntil;
  final int? secondsLeft;
  final DateTime? acceptedAt;
  final DateTime? readyAt;
  final DateTime? timeoutAt;

  /// when the store's ring ends on this phone's clock (the server's seconds first: the phone's clock may be off)
  final DateTime? until;
}

/// the line that went missing
class JibliCaseItem {
  const JibliCaseItem({this.name = '', this.qty = 1, this.unitPrice = 0, this.total = 0, this.photo = ''});

  factory JibliCaseItem.of(Map i) =>
      JibliCaseItem(name: jbStr(i['name']), qty: jbInt(i['qty']) ?? 1, unitPrice: jbNum0(i['unit_price']), total: jbNum0(i['total']), photo: jbStr(i['photo']));

  final String name;
  final int qty;
  final num unitPrice;
  final num total;
  final String photo;

  /// «تونة 160 غرام ×3»
  String get words => qty > 1 ? '$name ×$qty' : name;
}

/// one answer he may give, in the server's order: the proposed substitute, the alternatives, remove, cancel
class JibliCaseOption {
  const JibliCaseOption({required this.action, this.productId, this.label = '', this.name = '', this.note = '', this.price, this.delta, this.raise = 0, this.photo = '', this.proposed = false});

  factory JibliCaseOption.of(Map o) => JibliCaseOption(
        action: jbStr(o['action']),
        productId: jbInt(o['product_id']),
        label: jbStr(o['label']),
        name: jbStr(o['name']),
        note: jbStr(o['note']),
        price: jbNum(o['price']),
        delta: jbNum(o['delta']),
        raise: jbNum0(o['raise']),
        photo: jbStr(o['photo']),
        proposed: o['proposed'] == true,
      );

  /// accept · remove · cancel
  final String action;

  /// null on remove / cancel, and on a substitute the captain typed
  final int? productId;
  final String label;
  final String name;
  final String note;
  final num? price;
  final num? delta;

  /// what his wallet would add to the hold if he takes it (0 when it fits)
  final num raise;
  final String photo;
  final bool proposed;

  bool get isAccept => action == 'accept';
  bool get isRemove => action == 'remove';
  bool get isCancel => action == 'cancel';

  /// the substitute's own name (the label of an alternative is its name already)
  String get product => name.isNotEmpty ? name : label;
}

/// one clip of the assistant's call and the sentence it belongs to
class JibliCallLine {
  const JibliCallLine({required this.text, this.audio = '', this.group = 1});

  final String text;

  /// empty until the clip exists
  final String audio;
  final int group;
}

/// what the assistant says back after his answer
class JibliCallReply {
  const JibliCallReply({this.text = '', this.audio = ''});

  static JibliCallReply of(Object? v) => v is Map ? JibliCallReply(text: jbStr(v['text']), audio: jbStr(v['audio'])) : const JibliCallReply();

  final String text;
  final String audio;
}

/// the assistant's call about one case (§13.5 `call`)
class JibliCaseCall {
  const JibliCaseCall({this.title = '', this.sub = '', this.hint = '', this.lines = const [], this.text = const [], this.replies = const {}, this.keywords = const {}});

  static JibliCaseCall? of(Object? v) {
    if (v is! Map) return null;
    final replies = jbMap(v['replies']);
    final keywords = jbMap(v['keywords']);
    return JibliCaseCall(
      title: jbStr(v['title']),
      sub: jbStr(v['sub']),
      hint: jbStr(v['hint']),
      lines: [
        for (final l in jbMaps(v['lines']))
          if (jbStr(l['text']).isNotEmpty || jbStr(l['audio']).isNotEmpty) JibliCallLine(text: jbStr(l['text']), audio: jbStr(l['audio']), group: jbInt(l['group']) ?? 1),
      ],
      text: [for (final s in (v['text'] is List ? v['text'] as List : const [])) jbStr(s)],
      replies: {for (final e in replies.entries) '${e.key}': JibliCallReply.of(e.value)},
      keywords: {
        for (final e in keywords.entries) '${e.key}': [for (final w in (e.value is List ? e.value as List : const [])) if (jbStr(w).isNotEmpty) jbStr(w)],
      },
    );
  }

  final String title;
  final String sub;
  final String hint;
  final List<JibliCallLine> lines;

  /// the whole sentences, for the subtitles: `text[group - 1]`
  final List<String> text;

  /// accept · remove · cancel · unclear
  final Map<String, JibliCallReply> replies;

  /// accept · second · remove · cancel: what he may say on the phone
  final Map<String, List<String>> keywords;

  /// the case gave words to match his voice against (none: the call is answered with its buttons)
  bool get hasKeywords => keywords.values.any((k) => k.isNotEmpty);

  /// the whole sentence a clip belongs to (its own words when the server sent no sentences)
  String sentence(JibliCallLine l) => l.group >= 1 && l.group <= text.length && text[l.group - 1].isNotEmpty ? text[l.group - 1] : l.text;

  JibliCallReply reply(String action) => replies[action] ?? const JibliCallReply();
}

/// One missing item waiting for the rider, or already settled (§13.5 `<Case>`).
class JibliCase {
  const JibliCase({
    required this.id,
    this.itemId,
    this.status = 'done',
    this.result = '',
    this.resolvedBy = '',
    this.via = '',
    this.reportedBy = '',
    this.item = const JibliCaseItem(),
    this.title = '',
    this.line = '',
    this.hint = '',
    this.substitute = '',
    this.chosen = '',
    this.secondsLeft,
    this.until,
    this.options = const [],
    this.call,
  });

  factory JibliCase.of(Map c) {
    final status = jbStr(c['status']).isEmpty ? 'done' : jbStr(c['status']);
    final left = jbInt(c['seconds_left']);
    final at = DateTime.tryParse(jbStr(c[switch (status) { 'calling' => 'ring_until', 'talking' => 'talk_until', _ => 'card_until' }]));
    return JibliCase(
      id: jbInt(c['id']) ?? 0,
      itemId: jbInt(c['item_id']),
      status: status,
      result: jbStr(c['result']),
      resolvedBy: jbStr(c['resolved_by']),
      via: jbStr(c['via']),
      reportedBy: jbStr(c['reported_by']),
      item: JibliCaseItem.of(jbMap(c['item'])),
      title: jbStr(c['title']),
      line: jbStr(c['line']),
      hint: jbStr(c['hint']),
      substitute: _name(c['substitute']),
      chosen: _name(c['chosen']),
      secondsLeft: left,
      until: left != null ? JbClock.now().add(Duration(seconds: left)) : at,
      options: [for (final o in jbMaps(c['options'])) if (jbStr(o['action']).isNotEmpty) JibliCaseOption.of(o)],
      call: JibliCaseCall.of(c['call']),
    );
  }

  /// a product as an object (`name`) or already as its name
  static String _name(Object? v) => v is Map ? jbStr(v['name']) : jbStr(v);

  final int id;
  final int? itemId;

  /// queued · card · calling · talking · done
  final String status;

  /// once done: accepted · removed · cancelled · void
  final String result;

  /// rider · pref · auto
  final String resolvedBy;

  /// card · call · voice
  final String via;
  final String reportedBy;
  final JibliCaseItem item;
  final String title;
  final String line;
  final String hint;
  final String substitute;
  final String chosen;
  final int? secondsLeft;

  /// when this step (the card, the ring, the talk) ends, on this phone's clock
  final DateTime? until;
  final List<JibliCaseOption> options;
  final JibliCaseCall? call;

  bool get done => status == 'done';

  /// he may answer now (the card, or the call ringing or answered)
  bool get waiting => const {'card', 'calling', 'talking'}.contains(status);
  bool get onCall => status == 'calling' || status == 'talking';
  bool get removed => done && result == 'removed';
  bool get swapped => done && result == 'accepted';
  bool get cancelled => done && result == 'cancelled';

  JibliCaseOption? get proposed {
    for (final o in options) {
      if (o.isAccept && o.proposed) return o;
    }
    for (final o in options) {
      if (o.isAccept) return o;
    }
    return null;
  }

  /// the other substitutes (not the proposed one)
  List<JibliCaseOption> get alternatives {
    final p = proposed;
    return [for (final o in options) if (o.isAccept && !identical(o, p)) o];
  }

  JibliCaseOption? option(String action) {
    for (final o in options) {
      if (o.action == action) return o;
    }
    return null;
  }

  /// the seconds left of this step now (null: the server gave no clock)
  int? get left => until == null ? null : JbClock.left(until!);
}

/// the order's `missing` block: his choice and the cases (§13.4). Only on an order made with `missing_pref`.
class JibliMissing {
  const JibliMissing({this.pref = '', this.open, this.cases = const []});

  static JibliMissing? of(Object? v) {
    if (v is! Map) return null;
    return JibliMissing(
      pref: jbStr(v['pref']),
      open: v['open'] is Map ? JibliCase.of(v['open'] as Map) : null,
      cases: [for (final c in jbMaps(v['cases'])) JibliCase.of(c)],
    );
  }

  /// ask · swap · drop
  final String pref;

  /// the one case waiting for him now
  final JibliCase? open;

  /// all of them, oldest first
  final List<JibliCase> cases;

  /// the settled ones worth a line (not the ones the order's end made void)
  List<JibliCase> get finished => [for (final c in cases) if (c.done && c.result != 'void' && c.line.isNotEmpty) c];

  /// the case of a line (the open one first)
  JibliCase? ofItem(int? itemId) {
    if (itemId == null) return null;
    if (open?.itemId == itemId) return open;
    for (final c in cases.reversed) {
      if (c.itemId == itemId) return c;
    }
    return null;
  }

  /// the case that ended the order («ألغي الطلب كامل»)
  JibliCase? get cancelledCase {
    for (final c in cases.reversed) {
      if (c.cancelled) return c;
    }
    return null;
  }
}
