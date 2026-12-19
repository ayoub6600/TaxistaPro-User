import 'package:flutter/material.dart';

import '../functions/money_label.dart';

/// The service filter of «سجل المشاوير» (board F): «مشاوير» holds rides and trips between cities, «توصيل» the parcels.
enum HistoryGroup { ride, parcel, jibli, tow, freight }

/// The status filter: «تمت», «ألغيت», «ما لقيناش كابتن»; [active] (still running or booked ahead) is not listed.
enum HistoryStatus { done, cancelled, none, active }

/// What «اطلبه مرة ثانية» opens.
enum HistoryAgainKind { ride, intercity, parcel, tow, freight, jibli }

/// One past order on «سجل المشاوير», read from `GET request/history` (every service is a ride row there; a
/// «جيب لي» order carries its `jibli` block). Pure: the card, the filters and «اطلبه مرة ثانية» read it.
class HistoryEntry {
  HistoryEntry._(this.raw, this.group, this.status);

  final Map raw;
  final HistoryGroup group;
  final HistoryStatus status;

  factory HistoryEntry.of(Map raw) => HistoryEntry._(raw, groupOf(raw), statusOf(raw));

  static bool _yes(Object? v) => v == true || v == 1 || v == '1' || v == 'true';
  static double? _n(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
  static String _s(Object? v) => v == null || '$v' == 'null' ? '' : '$v'.trim();

  Map? get jibli => raw['jibli'] is Map ? raw['jibli'] as Map : null;
  Map? _block(String k) => raw[k] is Map ? raw[k] as Map : null;
  String get kind => _s(raw['service_kind']);
  String get id => _s(raw['id']);
  int? get jibliId => jibli == null ? null : int.tryParse(_s(jibli!['order_id']));

  static HistoryGroup groupOf(Map r) {
    if (r['jibli'] is Map) return HistoryGroup.jibli;
    final k = '${r['service_kind'] ?? ''}';
    if (k == 'parcel' || r['parcel'] is Map) return HistoryGroup.parcel;
    if (k == 'tow' || r['tow'] is Map) return HistoryGroup.tow;
    if (k == 'freight' || r['freight'] is Map) return HistoryGroup.freight;
    return HistoryGroup.ride;
  }

  static HistoryStatus statusOf(Map r) {
    final j = r['jibli'];
    if (j is Map) {
      return switch ('${j['status']}') {
        'delivered' => HistoryStatus.done,
        'expired' => HistoryStatus.none,
        'cancelled' || 'refused' => HistoryStatus.cancelled,
        _ => HistoryStatus.active,
      };
    }
    if (_yes(r['is_completed'])) return HistoryStatus.done;
    if (_yes(r['is_cancelled'])) {
      // «0» = the system ended it: nobody accepted in time
      return '${r['cancel_method']}' == '0' && !_accepted(r) ? HistoryStatus.none : HistoryStatus.cancelled;
    }
    return HistoryStatus.active;
  }

  static bool _accepted(Map r) => _s(r['accepted_at']).isNotEmpty;
  bool get accepted => _accepted(raw);

  bool get intercity => kind == 'intercity' || _yes(raw['is_out_station']);
  bool get rental => _yes(raw['is_rental']);

  // ---------------------------------------------------------------- places

  ({double lat, double lng, String address})? _place(String side) {
    final lat = _n(raw['${side}_lat']), lng = _n(raw['${side}_lng']);
    if (lat == null || lng == null || (lat == 0 && lng == 0)) return null;
    return (lat: lat, lng: lng, address: _s(raw['${side}_address']));
  }

  ({double lat, double lng, String address})? get pick => _place('pick');
  ({double lat, double lng, String address})? get drop => _place('drop');

  /// «ميدان النصر، مصراتة، ليبيا» → «ميدان النصر»
  static String short(String address) {
    final first = address.split(RegExp(r'[،,]')).first.trim();
    return first.length > 26 ? '${first.substring(0, 25)}…' : first;
  }

  /// «ميدان النصر ← الجامعة»
  String get route {
    final a = short(pick?.address ?? ''), b = short(drop?.address ?? '');
    if (a.isEmpty) return b;
    return b.isEmpty ? a : '$a ← $b';
  }

  // ---------------------------------------------------------------- the card

  String get label => switch (group) {
        HistoryGroup.ride => intercity ? 'سفر' : 'مشوار',
        HistoryGroup.parcel => _block('errand') != null ? 'مشوار بوقفات' : 'طرد',
        HistoryGroup.jibli => 'جيب لي',
        HistoryGroup.tow => 'ونش',
        HistoryGroup.freight => 'نقل',
      };

  IconData get icon => switch (group) {
        HistoryGroup.ride => intercity ? Icons.directions_car_rounded : Icons.local_taxi_rounded,
        HistoryGroup.parcel => Icons.inventory_2_rounded,
        HistoryGroup.jibli => Icons.storefront_rounded,
        HistoryGroup.tow => Icons.car_crash_rounded,
        HistoryGroup.freight => Icons.local_shipping_rounded,
      };

  /// each service its own colour, none orange (board C answer 3: parcels teal)
  Color get color => switch (group) {
        HistoryGroup.ride => intercity ? const Color(0xff7C3AED) : const Color(0xff0873FF),
        HistoryGroup.parcel => const Color(0xff0D9488),
        HistoryGroup.jibli => const Color(0xff1965BF),
        HistoryGroup.tow => const Color(0xffCA8A04),
        HistoryGroup.freight => const Color(0xff0284C7),
      };

  /// the part after «·» in the title, when it is not the route
  String get _what {
    final p = _block('parcel'), t = _block('tow'), f = _block('freight');
    return switch (group) {
      HistoryGroup.jibli => _s((jibli!['store'] is Map ? jibli!['store'] as Map : const {})['name']),
      HistoryGroup.parcel => [
          if (_s(p?['receiver_name']).isNotEmpty) 'ل${_s(p?['receiver_name'])}',
          _s(p?['size_label']),
        ].where((e) => e.isNotEmpty).join(' · '),
      HistoryGroup.tow => _s(t?['condition_label']),
      HistoryGroup.freight => _s(f?['class_label']),
      HistoryGroup.ride => '',
    };
  }

  /// «مشوار · ميدان النصر ← الجامعة», «جيب لي · صيدلية العاصمة», «طرد لأحمد · متوسط»
  String get title {
    final what = _what;
    if (group == HistoryGroup.parcel && what.startsWith('ل')) return '$label $what';
    final tail = what.isNotEmpty ? what : route;
    return tail.isEmpty ? label : '$label · $tail';
  }

  bool get _routeInTitle => _what.isEmpty;

  String get statusLabel => switch (status) {
        HistoryStatus.done => group == HistoryGroup.jibli || group == HistoryGroup.parcel ? 'وصلت' : 'تمت',
        HistoryStatus.none => 'ما لقيناش كابتن',
        HistoryStatus.active => 'ماشي توّا',
        HistoryStatus.cancelled => switch ('${raw['cancel_method']}') {
            '2' => 'الكابتن لغاه',
            '3' => 'تلغى من الدعم',
            _ => jibli != null && '${jibli!['status']}' == 'refused' ? 'المحل رفض' : 'ألغيت',
          },
      };

  Color get statusColor => switch (status) {
        HistoryStatus.done => const Color(0xff1E9E4A),
        HistoryStatus.cancelled => const Color(0xffD92D20),
        HistoryStatus.none => const Color(0xff55678A),
        HistoryStatus.active => const Color(0xff0873FF),
      };

  /// a jibli basket in a few words: «حليب + رز + زيت · 4 أصناف»
  String get basket {
    final j = jibli;
    if (j == null) return '';
    final n = (_n(j['items_count']) ?? 0).toInt();
    final names = [for (final x in (j['names'] is List ? j['names'] as List : const [])) _s(x)].where((e) => e.isNotEmpty).toList();
    final count = n == 1 ? 'صنف واحد' : (n == 2 ? 'صنفين' : '$n أصناف');
    return [if (names.isNotEmpty) names.join(' + '), if (n > 0) count].join(' · ');
  }

  /// the line under the title (null: none)
  String? get line {
    if (group == HistoryGroup.jibli) {
      final b = basket;
      final keep = status == HistoryStatus.none || (status == HistoryStatus.cancelled && !accepted);
      final parts = [if (b.isNotEmpty) b, if (keep) 'السلة محفوظة'];
      return parts.isEmpty ? null : parts.join(' · ');
    }
    if (status == HistoryStatus.none) return 'ما قبلهش حتى كابتن · ما دفعت شي';
    if (status == HistoryStatus.cancelled && !accepted && '${raw['cancel_method']}' == '1') return 'ألغيته قبل ما يقبل كابتن · ما دفعت شي';
    return null;
  }

  /// «2:31 م» from «19th Dec 02:31 PM» (the market's own clock, as the server wrote it)
  String get time {
    final m = RegExp(r'(\d{1,2}):(\d{2})\s*([AaPp][Mm])').firstMatch(_s(raw['converted_created_at']));
    if (m == null) return '';
    final h = int.parse(m.group(1)!);
    return '$h:${m.group(2)} ${m.group(3)!.toUpperCase() == 'PM' ? 'م' : 'ص'}';
  }

  String get _payWord => switch ('${raw['payment_opt']}') {
        '1' => 'كاش',
        '2' => 'محفظة',
        '0' => 'بطاقة',
        _ => '',
      };

  /// what he paid, on a finished order only: «كاش 8 د.ل»
  String get paid {
    if (status != HistoryStatus.done) return '';
    final cur = raw['requested_currency_code'] ?? raw['requested_currency_symbol'];
    Object? amount;
    if (group == HistoryGroup.jibli) {
      amount = jibli!['to_collect'];
    } else {
      final bill = raw['requestBill'] is Map ? (raw['requestBill'] as Map)['data'] : null;
      amount = bill is Map ? bill['total_amount'] : (raw['final_fare'] ?? raw['accepted_ride_fare']);
    }
    final n = _n(amount);
    final money = n == null || n <= 0 ? '' : moneyText(n, cur, arabic: true);
    return [_payWord, money].where((e) => e.isNotEmpty).join(' ');
  }

  /// «الكابتن خالد ★ 4.8»
  String get captain {
    final d = raw['driverDetail'] is Map ? (raw['driverDetail'] as Map)['data'] : null;
    if (d is! Map || !accepted) return '';
    final name = _s(d['name']).split(RegExp(r'\s+')).first;
    if (name.isEmpty) return '';
    final r = _n(d['rating']) ?? 0;
    return r > 0 ? 'الكابتن $name ★ ${r.toStringAsFixed(1)}' : 'الكابتن $name';
  }

  /// «9:10 ص · كاش 8 د.ل · الكابتن خالد ★ 4.8»; the route too when the title does not carry it
  String get meta => [time, paid, captain, if (!_routeInTitle && group != HistoryGroup.jibli) route].where((e) => e.isNotEmpty).join(' · ');

  // ---------------------------------------------------------------- the day

  /// the market's date of the order, from «19/12/2026»
  DateTime? get date {
    final m = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(_s(raw['createded_at_with_date']));
    return m == null ? null : DateTime(int.parse(m.group(3)!), int.parse(m.group(2)!), int.parse(m.group(1)!));
  }

  /// now on the market's clock (Libya UTC+2 when the server does not say)
  DateTime marketNow(DateTime nowUtc) => nowUtc.toUtc().add(Duration(seconds: (_n(raw['market_utc_offset_seconds']) ?? 7200).toInt()));

  static const _months = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];

  /// «اليوم», «أمس», «12 ديسمبر» («12 ديسمبر 2025» in another year)
  String dayLabel(DateTime nowUtc) {
    final d = date;
    if (d == null) return '';
    final now = marketNow(nowUtc);
    final days = DateTime(now.year, now.month, now.day).difference(d).inDays;
    if (days == 0) return 'اليوم';
    if (days == 1) return 'أمس';
    return d.year == now.year ? '${d.day} ${_months[d.month - 1]}' : '${d.day} ${_months[d.month - 1]} ${d.year}';
  }

  // ---------------------------------------------------------------- again

  /// what «اطلبه مرة ثانية» opens; null: no button (a rental, a ride with no destination…)
  HistoryAgainKind? get again {
    switch (group) {
      case HistoryGroup.jibli:
        return jibliId == null ? null : HistoryAgainKind.jibli;
      case HistoryGroup.ride:
        if (rental || pick == null || drop == null) return null;
        return intercity ? HistoryAgainKind.intercity : HistoryAgainKind.ride;
      case HistoryGroup.parcel:
        return pick == null || drop == null ? null : HistoryAgainKind.parcel;
      case HistoryGroup.tow:
        return pick == null ? null : HistoryAgainKind.tow;
      case HistoryGroup.freight:
        return pick == null ? null : HistoryAgainKind.freight;
    }
  }

  /// «جرّب تاني» for a «جيب لي» basket nobody took (the same order searches again); else «اطلبه مرة ثانية»
  String get againLabel =>
      group == HistoryGroup.jibli && (status == HistoryStatus.none || (status == HistoryStatus.cancelled && !accepted)) ? 'جرّب تاني' : 'اطلبه مرة ثانية';
}

/// The two rows of chips.
class HistoryFilter {
  const HistoryFilter({this.group, this.status});

  final HistoryGroup? group;
  final HistoryStatus? status;

  static const groups = <(HistoryGroup?, String)>[
    (null, 'الكل'),
    (HistoryGroup.ride, 'مشاوير'),
    (HistoryGroup.parcel, 'توصيل'),
    (HistoryGroup.jibli, 'جيب لي'),
    (HistoryGroup.tow, 'ونش'),
    (HistoryGroup.freight, 'نقل'),
  ];

  static const statuses = <(HistoryStatus?, String)>[
    (null, 'كلها'),
    (HistoryStatus.done, 'تمت'),
    (HistoryStatus.cancelled, 'ألغيت'),
    (HistoryStatus.none, 'ما لقيناش كابتن'),
  ];

  bool keeps(HistoryEntry e) => e.status != HistoryStatus.active && (group == null || e.group == group) && (status == null || e.status == status);

  HistoryFilter withGroup(HistoryGroup? g) => HistoryFilter(group: g, status: status);
  HistoryFilter withStatus(HistoryStatus? s) => HistoryFilter(group: group, status: s);

  /// the service chips worth showing: the five of the board, «نقل» only once he has one
  static List<(HistoryGroup?, String)> groupsFor(Iterable<HistoryEntry> loaded) =>
      [for (final g in groups) if (g.$1 != HistoryGroup.freight || loaded.any((e) => e.group == HistoryGroup.freight)) g];

  /// the kept entries with a day header before each new day: String = header, HistoryEntry = card
  List<Object> rows(Iterable<HistoryEntry> all, DateTime nowUtc) {
    final out = <Object>[];
    String? day;
    for (final e in all) {
      if (!keeps(e)) continue;
      final d = e.dayLabel(nowUtc);
      if (d.isNotEmpty && d != day) out.add(d);
      day = d;
      out.add(e);
    }
    return out;
  }
}
