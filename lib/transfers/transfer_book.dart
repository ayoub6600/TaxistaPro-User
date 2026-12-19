import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'transfer_api.dart';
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

/// «المفضلين» and «آخر من حوّلتلهم» for this account. The favourites live on the account (owner 2026-12-19: they follow
/// him to a new phone, up to 12): [sync] sends this phone's own favourites up once, then the server's list is the one
/// shown, kept here too so the page shows it at once and offline. With an older server (404) they stay on this phone
/// as before (up to 8). «آخر من حوّلتلهم» stays on this phone.
class TransferBook {
  TransferBook._(this._key, this.favourites, this.recent, {bool uploaded = false}) : _uploaded = uploaded;

  /// on this phone only (an older server; owner's answer 18)
  static const maxFavourites = 8;

  /// on the account, until the server says otherwise
  static const maxOnAccount = 12;
  static const maxRecent = 12;

  final String _key;
  final List<TransferContact> favourites;
  final List<TransferContact> recent;

  /// this phone's favourites went up to the account once
  bool _uploaded;

  /// the account's list is the one shown (the server has favourites)
  bool onAccount = false;
  int _serverMax = maxOnAccount;

  int get max => onAccount ? _serverMax : maxFavourites;

  String get fullText => 'المفضلين كملوا ($max). شيل واحد الأول.';

  static Future<TransferBook> load(String account) async {
    final key = 'transfer_book_v1:$account';
    List<TransferContact> read(Object? v) => (v is List ? v : const []).map(TransferContact.fromJson).whereType<TransferContact>().toList();
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(key);
      final j = raw == null ? const {} : jsonDecode(raw);
      return TransferBook._(key, read(j is Map ? j['favourites'] : null), read(j is Map ? j['recent'] : null),
          uploaded: j is Map && j['uploaded'] == true);
    } catch (_) {
      return TransferBook._(key, [], []);
    }
  }

  Future<void> _save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(
          _key,
          jsonEncode({
            'favourites': [for (final c in favourites) c.toJson()],
            'recent': [for (final c in recent) c.toJson()],
            if (_uploaded) 'uploaded': true,
          }));
    } catch (_) {}
  }

  /// The account's favourites become the ones shown; the first time, this phone's own go up first (each once).
  /// False when the server has none (an older one: 404) or can't be reached: what this phone keeps stays.
  Future<bool> sync() async {
    var r = await TransferApi.favourites();
    if (!r.ok) {
      if (r.status == 404) onAccount = false;
      return false;
    }
    if (!_uploaded) {
      for (final c in [...favourites]) {
        if (_phones(r.data!).contains(c.phone)) continue;
        final added = await TransferApi.addFavourite(c.phone, role: c.role);
        if (added.ok) {
          r = added;
        } else if (added.status == 0 || added.status == 429 || added.status >= 500) {
          return false; // offline, too many, a server error: the rest goes up next time
        } else if (added.status == 404) {
          onAccount = false;
          return false;
        }
        // 422 (a number the server refuses, the list full): that one stays out
      }
      _uploaded = true;
    }
    _take(r.data!);
    await _save();
    return true;
  }

  static List<Map<String, dynamic>> _rows(Map<String, dynamic> data) =>
      [for (final f in (data['favourites'] is List ? data['favourites'] as List : const [])) if (f is Map) Map<String, dynamic>.from(f)];

  static Set<String> _phones(Map<String, dynamic> data) => {for (final f in _rows(data)) TransferPhone.local('${f['phone'] ?? ''}')};

  /// the server's list (in its order) with what this phone knows of each (photo, car, the last amount)
  void _take(Map<String, dynamic> data) {
    final known = [...favourites, ...recent];
    final out = <TransferContact>[];
    for (final f in _rows(data)) {
      final phone = TransferPhone.local('${f['phone'] ?? ''}');
      if (phone.isEmpty) continue;
      final role = '${f['role'] ?? ''}'.isEmpty ? 'driver' : '${f['role']}';
      final first = '${f['first_name'] ?? ''}'.trim();
      final label = '${f['label'] ?? ''}'.trim();
      final same = known.where((c) => c.phone == phone);
      final k = same.where((c) => c.role == role).firstOrNull ?? same.firstOrNull;
      final name = first.isNotEmpty ? first : (k != null && k.name.isNotEmpty ? k.name : (label.isNotEmpty ? label : phone));
      out.add(TransferContact(
        phone: phone,
        // the name he knows (his whole name from the lookup) while it is still the same person
        name: k != null && first.isNotEmpty && k.firstName == first ? k.name : name,
        photo: k?.photo ?? '',
        role: role,
        roleLabel: k != null && k.role == role && k.roleLabel.isNotEmpty ? k.roleLabel : (role == 'rider' ? 'زبون' : 'كابتن'),
        car: k != null && k.role == role ? k.car : '',
        amount: k?.amount,
        at: k?.at ?? 0,
      ));
    }
    final m = data['max'];
    _serverMax = m is num && m > 0 ? m.toInt() : maxOnAccount;
    favourites
      ..clear()
      ..addAll(out);
    onAccount = true;
  }

  /// on the account one number is one favourite (whichever of its accounts); on this phone, the account itself
  bool isFavourite(String phone, String role) => favourites.any((c) => onAccount ? c.phone == phone : c.same(phone, role));

  /// The star: on or off. Null when done; else the words to show (the list is full, the server said no).
  Future<String?> toggle(TransferContact c) async {
    final on = isFavourite(c.phone, c.role);
    if (!on && favourites.length >= max) return fullText;
    if (onAccount) {
      final r = on ? await TransferApi.removeFavourite(c.phone) : await TransferApi.addFavourite(c.phone, role: c.role);
      if (r.ok) {
        if (!on) favourites.add(c); // its photo and car, for _take
        _take(r.data!);
        await _save();
        return null;
      }
      if (r.status != 404) return r.error;
      onAccount = false; // the server went back to an older one: this phone keeps them, as before
      if (!on && favourites.length >= max) return fullText;
    }
    if (on) {
      favourites.removeWhere((f) => f.same(c.phone, c.role));
    } else {
      favourites.add(c);
    }
    await _save();
    return null;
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
