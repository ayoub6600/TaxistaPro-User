/// «تحويل»: wallet-to-wallet transfers (api/v1/user/transfers). The server decides everything;
/// these classes read its answers defensively (numbers may come as strings) and repeat its fee
/// rule and its refusal order, so the rider sees the same words before any call is made.
library;

/// Arabic-Indic (٠-٩) and Persian (۰-۹) digits as Latin ones.
String latinDigits(String s) {
  final b = StringBuffer();
  for (final c in s.runes) {
    if (c >= 0x0660 && c <= 0x0669) {
      b.writeCharCode(0x30 + c - 0x0660);
    } else if (c >= 0x06F0 && c <= 0x06F9) {
      b.writeCharCode(0x30 + c - 0x06F0);
    } else {
      b.writeCharCode(c);
    }
  }
  return b.toString();
}

/// Keeps a Latin / number piece («1%», «5-123456», «Hyundai Elantra») left-to-right inside Arabic
/// text: without it the plate shows as «123456-5». The marks are invisible.
String ltr(String s) => '\u2066$s\u2069';

/// [s] without the direction marks [ltr] adds.
String withoutMarks(String s) => s.replaceAll(RegExp('[\u2066-\u2069]'), '');

double _num(dynamic v) {
  if (v is num) return v.toDouble();
  if (v == null) return 0;
  return double.tryParse(latinDigits('$v').trim().replaceAll(',', '')) ?? 0;
}

double? _numOrNull(dynamic v) => v == null || '$v'.trim().isEmpty ? null : _num(v);

int _int(dynamic v) => _num(v).round();

String _str(dynamic v) => v == null ? '' : '$v'.trim();

bool _bool(dynamic v) => v == true || v == 1 || v == '1' || '$v'.toLowerCase() == 'true';

Map<String, dynamic> _map(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : const {};

List<Map<String, dynamic>> _maps(dynamic v) =>
    v is List ? [for (final e in v) if (e is Map) Map<String, dynamic>.from(e)] : const [];

/// Money rules shared by every screen: minor units (1/100 د.ل), the fee, the way it is written.
class TransferMoney {
  const TransferMoney._();

  static int minor(double amount) => (amount * 100).round();

  /// fee in minor units: the percent of the amount, rounded UP to 0.01 (the server's formula).
  static int feeMinor(double amount, double feePercent) {
    final amountMinor = minor(amount);
    final bp = (feePercent * 100).round();
    if (amountMinor <= 0 || bp <= 0) return 0;
    return (amountMinor * bp + 9999) ~/ 10000;
  }

  static double fee(double amount, double feePercent) => feeMinor(amount, feePercent) / 100;

  static double total(double amount, double feePercent) => (minor(amount) + feeMinor(amount, feePercent)) / 100;

  /// 50 / 0.50 / 12.34: whole numbers without decimals, otherwise two.
  static String number(double v) {
    final m = minor(v);
    return m % 100 == 0 ? '${m ~/ 100}' : (m / 100).toStringAsFixed(2);
  }

  /// «50 د.ل»
  static String format(double v) => '${number(v)} د.ل';

  /// «1%», «0.5%»
  static String percent(double p) {
    final s = p.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
    return '$s%';
  }

  /// What the rider typed as an amount: Arabic digits, «٫» or «,» as the point, at most two
  /// decimals. null when it is not a number like that.
  static double? parseAmount(String input) {
    final s = latinDigits(input).trim().replaceAll('٫', '.').replaceAll(',', '.');
    if (!RegExp(r'^\d+(\.\d{0,2})?$|^\.\d{1,2}$').hasMatch(s)) return null;
    return double.tryParse(s.endsWith('.') ? s.substring(0, s.length - 1) : s);
  }

  /// The phone as the server wants it: Latin digits, no spaces or dashes, a leading + kept.
  static String normalizePhone(String input) {
    final s = latinDigits(input).trim();
    final digits = s.replaceAll(RegExp(r'[^0-9]'), '');
    return s.startsWith('+') ? '+$digits' : digits;
  }

  /// «باقي 10 تحويلات»
  static String countLeft(int n) {
    if (n <= 0) return 'ما باقيش تحويلات اليوم';
    if (n == 1) return 'باقي تحويل واحد';
    if (n == 2) return 'باقي تحويلين';
    if (n <= 10) return 'باقي $n تحويلات';
    return 'باقي $n تحويل';
  }
}

class TransferLine {
  const TransferLine({
    required this.id,
    required this.receipt,
    required this.outgoing,
    required this.name,
    required this.amount,
    required this.fee,
    required this.total,
    required this.at,
    required this.reversed,
    this.phone = '',
    this.role = 'driver',
    this.photo = '',
  });

  final int id;
  final String receipt;
  final bool outgoing;
  final String name;
  final double amount, fee, total;
  final String at;
  final bool reversed;

  /// the other side's number, role and photo when the server sends them («حوّل تاني» needs the number)
  final String phone;
  final String role;
  final String photo;

  /// [at] in ms since epoch (0 when unreadable)
  int get atMs => DateTime.tryParse(at.contains('T') ? at : at.replaceFirst(' ', 'T'))?.millisecondsSinceEpoch ?? 0;

  factory TransferLine.fromJson(Map<String, dynamic> j) => TransferLine(
        id: _int(j['id']),
        receipt: _str(j['receipt']),
        outgoing: _str(j['direction']) != 'in',
        name: _str(j['name']),
        amount: _num(j['amount']),
        fee: _num(j['fee']),
        total: _num(j['total']),
        at: _str(j['at']),
        reversed: _bool(j['reversed']),
        phone: _str(j['phone']),
        role: _str(j['role']).isEmpty ? 'driver' : _str(j['role']),
        photo: _str(j['photo']),
      );
}

/// GET transfers: whether «تحويل» is open for this rider, its limits and his money.
class TransferState {
  const TransferState({
    required this.offered,
    this.whyNot,
    this.feePercent = 1,
    this.min = 0.25,
    this.dailyMax = 100,
    this.dailyLeft = 100,
    this.countMax = 10,
    this.countLeft = 10,
    this.balance = 0,
    this.transferable = 0,
    this.gift = 0,
    this.sendable = 0,
    this.toRoles = const ['driver'],
    this.holdAmount = 0,
    this.withdrawable,
    this.lines = const [],
  });

  final bool offered;
  final String? whyNot;
  final double feePercent, min, dailyMax, dailyLeft;
  final int countMax, countLeft;
  final double balance, transferable, gift, sendable;
  final List<String> toRoles;
  final double holdAmount;
  final double? withdrawable;
  final List<TransferLine> lines;

  bool get toRiders => toRoles.contains('rider');

  factory TransferState.fromJson(Map<String, dynamic> j) {
    final why = _str(j['why_not']);
    final roles = j['to_roles'] is List ? [for (final r in j['to_roles'] as List) _str(r)] : const ['driver'];
    return TransferState(
      offered: _bool(j['offered']),
      whyNot: why.isEmpty ? null : why,
      feePercent: _num(j['fee_percent']),
      min: _num(j['min']),
      dailyMax: _num(j['daily_max']),
      dailyLeft: _num(j['daily_left']),
      countMax: _int(j['count_max']),
      countLeft: _int(j['count_left']),
      balance: _num(j['balance']),
      transferable: _num(j['transferable']),
      gift: _num(j['gift']),
      sendable: _num(j['sendable']),
      toRoles: roles.where((r) => r.isNotEmpty).toList(),
      holdAmount: _num(_map(j['hold'])['amount']),
      withdrawable: _numOrNull(j['withdrawable']),
      lines: [for (final l in _maps(j['lines'])) TransferLine.fromJson(l)],
    );
  }

  /// The first rule this amount breaks, in the server's order and with its words; null when none.
  String? refusal(double amount) {
    final a = TransferMoney.minor(amount);
    final total = a + TransferMoney.feeMinor(amount, feePercent);
    if (a < TransferMoney.minor(min)) return 'أقل تحويل ${TransferMoney.format(min)}.';
    if (countLeft <= 0) return 'وصلت $countMax تحويلات اليوم. تقدر تحوّل من بكرة.';
    if (a > TransferMoney.minor(dailyLeft)) {
      return TransferMoney.minor(dailyLeft) <= 0
          ? 'وصلت حد اليوم (${TransferMoney.format(dailyMax)}). تقدر تحوّل من بكرة.'
          : 'وصلت حد اليوم: تقدر تحوّل ${TransferMoney.format(dailyLeft)} بس لين بكرة.';
    }
    if (total > TransferMoney.minor(balance)) return 'رصيدك ناقص، اشحن الأول.';
    if (total > TransferMoney.minor(transferable)) {
      return 'فلوس الهدايا والعروض ما تتحولش. تقدر تحوّل ${TransferMoney.format(sendable)}.';
    }
    return null;
  }
}

class TransferCar {
  const TransferCar({this.make = '', this.model = '', this.color = '', this.plate = ''});

  final String make, model, color, plate;

  static TransferCar? fromJson(dynamic v) {
    if (v is! Map) return null;
    final j = Map<String, dynamic>.from(v);
    final car = TransferCar(make: _str(j['make']), model: _str(j['model']), color: _str(j['color']), plate: _str(j['plate']));
    return car.line == null ? null : car;
  }

  /// «السيارة: Hyundai Elantra · أبيض · لوحة 5-123456», missing parts left out; null when none.
  String? get line => _line((s) => s);

  /// [line] for the screen: the Latin name and the plate kept left-to-right
  String? get display => _line(ltr);

  String? _line(String Function(String) piece) {
    final name = [make, model].where((s) => s.isNotEmpty).join(' ');
    final parts = [
      if (name.isNotEmpty) piece(name),
      if (color.isNotEmpty) color,
      if (plate.isNotEmpty) 'لوحة ${piece(plate)}',
    ];
    return parts.isEmpty ? null : 'السيارة: ${parts.join(' · ')}';
  }
}

/// One account behind a phone number (a number can be a captain AND a rider).
class TransferAccount {
  const TransferAccount({
    required this.role,
    required this.roleLabel,
    required this.name,
    required this.phone,
    this.photo = '',
    this.car,
  });

  final String role, roleLabel, name, phone, photo;
  final TransferCar? car;

  bool get isCaptain => role == 'driver';

  String get firstName {
    final parts = name.trim().split(RegExp(r'\s+'));
    return parts.isEmpty ? '' : parts.first;
  }

  /// the letter shown when there is no photo
  String get initial => name.trim().isEmpty ? '؟' : String.fromCharCode(name.trim().runes.first);

  factory TransferAccount.fromJson(Map<String, dynamic> j) {
    final role = _str(j['role']).isEmpty ? 'driver' : _str(j['role']);
    final label = _str(j['role_label']);
    return TransferAccount(
      role: role,
      roleLabel: label.isNotEmpty ? label : (role == 'driver' ? 'كابتن' : 'زبون'),
      name: _str(j['name']),
      phone: _str(j['phone']),
      photo: _str(j['photo']),
      car: TransferCar.fromJson(j['car']),
    );
  }

  static List<TransferAccount> listFrom(Map<String, dynamic> data) =>
      [for (final a in _maps(data['accounts'])) TransferAccount.fromJson(a)];
}

/// POST transfers/send: what was moved, for the receipt.
class TransferReceipt {
  const TransferReceipt({
    required this.receipt,
    required this.amount,
    required this.fee,
    required this.total,
    required this.balance,
    required this.name,
    required this.firstName,
    required this.role,
    required this.at,
    this.duplicate = false,
  });

  final String receipt;
  final double amount, fee, total, balance;
  final String name, firstName, role, at;
  final bool duplicate;

  factory TransferReceipt.fromJson(Map<String, dynamic> j) {
    final name = _str(j['name']);
    final first = _str(j['first_name']);
    return TransferReceipt(
      receipt: _str(j['receipt']),
      amount: _num(j['amount']),
      fee: _num(j['fee']),
      total: _num(j['total']),
      balance: _num(j['balance']),
      name: name,
      firstName: first.isNotEmpty ? first : name.split(RegExp(r'\s+')).first,
      role: _str(j['role']),
      at: _str(j['at']),
      duplicate: _bool(j['duplicate']),
    );
  }
}
