/// Numbers as a person reads them (owner 2026-12-14: «الدقائق 1.876… أرقام طويلة جدًا»): the server keeps minutes and
/// kilometres with their fractions; a screen shows whole minutes and at most one decimal of a kilometre.
class TidyNumbers {
  TidyNumbers._();

  static double? _num(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}'.trim());

  /// «1.876» → «2»; anything above zero is at least one minute; not a number → as it came
  static String minutes(Object? v) {
    final n = _num(v);
    if (n == null) return '${v ?? ''}';
    if (n <= 0) return '0';
    final r = n.round();
    return '${r < 1 ? 1 : r}';
  }

  /// «1.8763» → «1.9», «3.0» → «3»; not a number → as it came
  static String km(Object? v) {
    final n = _num(v);
    if (n == null) return '${v ?? ''}';
    final s = n.toStringAsFixed(1);
    return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
  }
}
