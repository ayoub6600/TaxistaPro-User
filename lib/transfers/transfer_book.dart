import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'transfer_models.dart';

/// A Libyan mobile number as he types it (board E): «09» and 8 more digits. Arabic digits, spaces and the
/// country code (+218 / 00218 / 218) are fine.
class TransferPhone {
  const TransferPhone._();

  static const length = 10;

  /// the typed number as «09xxxxxxxx» when it can be one (also while incomplete); else the Latin digits
  static String local(String typed) {
    var d = latinDigits(typed).replaceAll(RegExp(r'[^0-9]'), '');
    for (final cc in const ['00218', '218']) {
      if (d.startsWith(cc) && d.length > cc.length) {
        d = '0${d.substring(cc.length)}';
        break;
      }
    }
    return d;
  }

  /// still on the way to a Libyan mobile number («0», «09», «0912…»)
  static bool libyan(String typed) {
    final d = local(typed);
    return d.isEmpty || '09'.startsWith(d) || (d.startsWith('09') && d.length <= length);
  }

  /// the full number, or null while it is not one yet
  static String? complete(String typed) {
    final d = local(typed);
    return RegExp(r'^09\d{8}$').hasMatch(d) ? d : null;
  }

  /// «باقي 3 أرقام»: digits still missing; null when not a Libyan number or already complete
  static int? left(String typed) {
    final d = local(typed);
    if (d.isEmpty || !libyan(typed) || complete(typed) != null) return null;
    return length - d.length;
  }

  static String leftText(int n) => switch (n) {
        1 => 'باقي رقم واحد',
        2 => 'باقي رقمين',
        _ => n <= 10 ? 'باقي $n أرقام' : 'باقي $n رقم',
      };
}

/// One person he sent money to (or starred), kept on this phone.
class TransferContact {
  const TransferContact({required this.phone, required this.name, this.photo = '', this.role = 'driver', this.roleLabel = '', this.car = '', this.amount, this.at = 0});

  final String phone;
  final String name;
  final String photo;
  final String role;
  final String roleLabel;

  /// «السيارة: …» as the lookup gave it
  final String car;

  /// the last amount sent, for «حوّل تاني»
  final double? amount;

  /// when (ms since epoch); 0 = never sent
  final int at;

  String get firstName => name.trim().split(RegExp(r'\s+')).first;
  String get initial => name.trim().isEmpty ? '؟' : String.fromCharCode(name.trim().runes.first);

  factory TransferContact.of(TransferAccount a, {double? amount, int at = 0}) =>
      TransferContact(phone: a.phone, name: a.name, photo: a.photo, role: a.role, roleLabel: a.roleLabel, car: a.car?.line ?? '', amount: amount, at: at);

  TransferContact sent(double amount, int at) => TransferContact(phone: phone, name: name, photo: photo, role: role, roleLabel: roleLabel, car: car, amount: amount, at: at);

  Map<String, Object?> toJson() => {'phone': phone, 'name': name, 'photo': photo, 'role': role, 'role_label': roleLabel, 'car': car, 'amount': amount, 'at': at};

  static TransferContact? fromJson(Object? v) {
    if (v is! Map) return null;
    final phone = '${v['phone'] ?? ''}';
    if (phone.isEmpty) return null;
    return TransferContact(
      phone: phone,
      name: '${v['name'] ?? ''}',
      photo: '${v['photo'] ?? ''}',
      role: '${v['role'] ?? 'driver'}',
      roleLabel: '${v['role_label'] ?? ''}',
      car: '${v['car'] ?? ''}',
      amount: v['amount'] is num ? (v['amount'] as num).toDouble() : null,
      at: v['at'] is num ? (v['at'] as num).toInt() : 0,
    );
  }

  /// the same person (a number can be a captain and a rider)
  bool same(String p, String r) => phone == p && role == r;
}

/// «المفضلين» (up to 8, owner's answer 18) and «آخر من حوّلتلهم», kept on this phone for this account only.
class TransferBook {
  TransferBook._(this._key, this.favourites, this.recent);

  static const maxFavourites = 8;
  static const maxRecent = 12;

  final String _key;
  final List<TransferContact> favourites;
  final List<TransferContact> recent;

  static Future<TransferBook> load(String account) async {
    final key = 'transfer_book_v1:$account';
    List<TransferContact> read(Object? v) => (v is List ? v : const []).map(TransferContact.fromJson).whereType<TransferContact>().toList();
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(key);
      final j = raw == null ? const {} : jsonDecode(raw);
      return TransferBook._(key, read(j is Map ? j['favourites'] : null), read(j is Map ? j['recent'] : null));
    } catch (_) {
      return TransferBook._(key, [], []);
    }
  }

  Future<void> _save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, jsonEncode({'favourites': [for (final c in favourites) c.toJson()], 'recent': [for (final c in recent) c.toJson()]}));
    } catch (_) {}
  }

  bool isFavourite(String phone, String role) => favourites.any((c) => c.same(phone, role));

  /// the star: on or off; false when the list is full (8)
  Future<bool> toggle(TransferContact c) async {
    final i = favourites.indexWhere((f) => f.same(c.phone, c.role));
    if (i >= 0) {
      favourites.removeAt(i);
    } else {
      if (favourites.length >= maxFavourites) return false;
      favourites.add(c);
    }
    await _save();
    return true;
  }

  /// after money went: first in «آخر من حوّلتلهم», and a starred one keeps its newest name and photo
  Future<void> remember(TransferContact c) async {
    recent.removeWhere((r) => r.same(c.phone, c.role));
    recent.insert(0, c);
    if (recent.length > maxRecent) recent.removeRange(maxRecent, recent.length);
    final f = favourites.indexWhere((x) => x.same(c.phone, c.role));
    if (f >= 0) favourites[f] = c;
    await _save();
  }

  /// «آخر من حوّلتلهم»: what this phone remembers, and the server's own lines that carry a number (newest
  /// first, one per person)
  List<TransferContact> recents(List<TransferLine> lines, {int max = 5}) {
    final out = <TransferContact>[...recent];
    for (final l in lines) {
      if (!l.outgoing || l.reversed || l.phone.isEmpty) continue;
      if (out.any((c) => c.same(l.phone, l.role))) continue;
      out.add(TransferContact(phone: l.phone, name: l.name, photo: l.photo, role: l.role, amount: l.amount, at: l.atMs));
    }
    out.sort((a, b) => b.at.compareTo(a.at));
    return out.take(max).toList();
  }

  /// the people whose number starts with what he typed (favourites first)
  List<TransferContact> matching(String typed, List<TransferContact> recents) {
    final d = TransferPhone.local(typed);
    if (d.length < 3) return const [];
    final seen = <String>{};
    return [
      for (final c in [...favourites, ...recents])
        if (c.phone.startsWith(d) && c.phone != d && seen.add('${c.phone}|${c.role}')) c,
    ].take(3).toList();
  }
}
