import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../functions/money_label.dart';

/// «عدد الركاب» (owner 2026-12-14): how many ride, said before booking. The server decides everything: a service
/// that takes a count sends `passengers: {max, included, fee, chosen, fee_now}` in its quote, and only then the
/// row shows. Up to `included` the price is the same; each one after it costs `fee` (the 4th: +2 د.ل). The numbers
/// and the words come from the server's figures, never from the app.
class PassengerOffer {
  const PassengerOffer({required this.max, required this.included, required this.fee, required this.chosen, required this.feeNow});

  /// the most the service takes
  final int max;

  /// how many ride at the plain price
  final int included;

  /// for each passenger after [included], in the city's money
  final double fee;

  /// the count the price on the screen was made for
  final int chosen;

  /// the fee inside the price on the screen
  final double feeNow;

  static int? _int(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}'.trim());

  static double _num(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}'.trim()) ?? 0;

  /// what a service's quote says; null for a service without «عدد الركاب» (an older server, a city where it is
  /// off, a delivery, the motorcycle…)
  static PassengerOffer? of(dynamic service) {
    final raw = service is Map ? service['passengers'] : null;
    if (raw is! Map) return null;
    final max = _int(raw['max']);
    final included = _int(raw['included']);
    if (max == null || max < 2 || included == null || included < 1) return null;
    final fee = _num(raw['fee']);
    return PassengerOffer(
      max: max,
      included: included > max ? max : included,
      fee: fee < 0 ? 0 : fee,
      chosen: (_int(raw['chosen']) ?? 1).clamp(1, max),
      feeNow: _num(raw['fee_now']),
    );
  }

  /// the fee [n] passengers pay, by the server's figures
  double feeFor(int n) {
    final extra = n.clamp(1, max) - included;
    return extra > 0 ? (extra * fee * 100).round() / 100 : 0;
  }

  /// the price on the screen is the one for [n]
  bool pricedFor(int n) => (feeFor(n) - feeNow).abs() < 0.005;

  /// «حتى 3 ركاب بنفس السعر · الراكب الرابع +2 د.ل»
  String note(dynamic currency, {bool arabic = true}) {
    if (included >= max || fee <= 0) {
      return arabic ? 'حتى ${PassengerWords.count(max)} بنفس السعر' : 'Up to $max passengers, same price';
    }
    final money = PassengerWords.plus(fee, currency, arabic: arabic);
    if (!arabic) {
      return max == included + 1
          ? 'Up to $included at the same price · passenger $max $money'
          : 'Up to $included at the same price · each extra passenger $money';
    }
    final who = max == included + 1 ? 'الراكب ${PassengerWords.nth(max)}' : 'كل راكب زيادة';
    return 'حتى ${PassengerWords.count(included)} بنفس السعر · $who $money';
  }

  /// said once the count pays: «الراكب الرابع +2 د.ل، محسوبة في السعر»
  String paidNote(int n, dynamic currency, {bool arabic = true}) {
    final money = PassengerWords.plus(feeFor(n), currency, arabic: arabic);
    if (!arabic) return 'Extra passenger $money, already in the price';
    final who = n == included + 1 ? 'الراكب ${PassengerWords.nth(n)}' : 'الركاب الزيادة';
    return '$who $money، محسوبة في السعر';
  }
}

/// The words of «عدد الركاب», shared by the booking row, the ride and the invoice.
class PassengerWords {
  PassengerWords._();

  static const _nth = {2: 'الثاني', 3: 'الثالث', 4: 'الرابع', 5: 'الخامس', 6: 'السادس', 7: 'السابع', 8: 'الثامن'};

  /// «الرابع»
  static String nth(int n) => _nth[n] ?? 'رقم $n';

  /// «راكب واحد», «راكبين», «4 ركاب», «11 راكب»
  static String count(int n, {bool arabic = true}) {
    if (!arabic) return n == 1 ? '1 passenger' : '$n passengers';
    if (n <= 1) return 'راكب واحد';
    if (n == 2) return 'راكبين';
    return n <= 10 ? '$n ركاب' : '$n راكب';
  }

  /// «+2 د.ل»: the sign and the number kept together inside Arabic
  static String plus(double amount, dynamic currency, {bool arabic = true}) =>
      '\u2066+${moneyAmount(amount)}\u2069 ${moneyShort(currency, arabic: arabic)}';

  /// the count a ride was booked with (the ride map the server sends); null when none was said
  static int? rideCount(dynamic ride) {
    final n = ride is Map ? PassengerOffer._int(ride['passengers']) : null;
    return n == null || n < 1 ? null : n;
  }

  /// the fee inside a ride's price; 0 when none
  static double rideFee(dynamic ride) {
    final fee = ride is Map ? PassengerOffer._num(ride['passengers_fee']) : 0.0;
    return fee > 0 ? fee : 0;
  }

  /// «الراكب الرابع» for the invoice line of a ride that paid the fee
  static String feeLabel(dynamic ride, {bool arabic = true}) {
    final n = rideCount(ride);
    if (!arabic) return n == null ? 'Extra passenger' : 'Passenger $n';
    return n == null || !_nth.containsKey(n) ? 'راكب زيادة' : 'الراكب ${nth(n)}';
  }

  /// « · 4 ركاب» after the service's name; empty under two
  static String afterService(dynamic ride, {bool arabic = true}) {
    final n = rideCount(ride);
    return n == null || n < 2 ? '' : ' · ${count(n, arabic: arabic)}';
  }
}

/// The rider's choice for the booking on the screen.
class PassengerCount {
  PassengerCount._();

  /// how many ride (1 until he says otherwise)
  static final ValueNotifier<int> chosen = ValueNotifier<int>(1);

  /// the price is being asked again for the new count: no booking meanwhile
  static final ValueNotifier<bool> busy = ValueNotifier<bool>(false);

  /// the last change could not be priced (no network): said under the row until the next tap
  static final ValueNotifier<bool> failed = ValueNotifier<bool>(false);

  /// asks the services' prices again, in place (the booking screen wires the quote refresh here)
  static Future<void> Function() reprice = () async {};

  /// a new booking screen starts from one passenger
  static void reset() {
    chosen.value = 1;
    busy.value = false;
    failed.value = false;
  }

  /// what the quote request carries: nothing for one passenger (as an app without the feature)
  static Map<String, dynamic> etaInput() => chosen.value > 1 ? {'passengers': chosen.value} : const {};

  /// the count shown on a service: his choice, never above what this service takes
  static int shownFor(PassengerOffer offer) => chosen.value.clamp(1, offer.max);

  /// One tap on − or +. The price is asked again only when the new count changes it (by the server's figures);
  /// if the new price does not arrive, the count goes back: the price on the screen is always the one booked.
  static Future<void> change(int to, dynamic Function() service) async {
    final offer = PassengerOffer.of(service());
    if (offer == null || busy.value) return;
    final before = shownFor(offer);
    final next = to.clamp(1, offer.max);
    if (next == before) return;
    failed.value = false;
    chosen.value = next;
    if (offer.pricedFor(next)) return;
    busy.value = true;
    try {
      await reprice();
    } catch (_) {}
    final fresh = PassengerOffer.of(service());
    if (fresh == null || !fresh.pricedFor(shownFor(fresh))) {
      chosen.value = before;
      failed.value = true;
    }
    busy.value = false;
  }

  /// The count a booking of [service] sends; null when the service has no «عدد الركاب» (nothing is sent). Never a
  /// count that costs more than the price on the screen.
  static int? forBooking(dynamic service) {
    final offer = PassengerOffer.of(service);
    if (offer == null) return null;
    final n = shownFor(offer);
    for (var k = n; k > 1; k--) {
      if (offer.feeFor(k) <= offer.feeNow + 0.005) return k;
    }
    return 1;
  }

  /// adds the count to a ride booking (a ride with a destination; never a rental, a trip between cities or a
  /// delivery, and never over a count the booking already carries)
  static void addTo(Map<String, dynamic> booking, dynamic service) {
    if (!booking.containsKey('drop_lat') ||
        booking.containsKey('passengers') ||
        booking.containsKey('rental_pack_id') ||
        booking.containsKey('is_out_station') ||
        booking.containsKey('goods_type_id')) {
      return;
    }
    final n = forBooking(service);
    if (n != null) booking['passengers'] = n;
  }

  /// the same for a booking already encoded as JSON
  static String withCount(dynamic body, dynamic service) {
    if (body is! String || PassengerOffer.of(service) == null) return body.toString();
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map) return body;
      final booking = Map<String, dynamic>.from(decoded);
      addTo(booking, service);
      return jsonEncode(booking);
    } catch (_) {
      return body;
    }
  }
}

/// The row on the booking sheet: «عدد الركاب» with − N + and the server's rule under it. [service] returns the
/// chosen service as it is now (its quote changes in place when the price is asked again).
class PassengerCountRow extends StatelessWidget {
  const PassengerCountRow({super.key, required this.service, this.arabic = true});

  final dynamic Function() service;
  final bool arabic;

  static const _ink = Color(0xFF0B2A5B);
  static const _muted = Color(0xFF6B7A90);
  static const _blue = Color(0xFF1677FF);

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: Listenable.merge([PassengerCount.chosen, PassengerCount.busy, PassengerCount.failed]),
        builder: (context, _) {
          final current = service();
          final offer = PassengerOffer.of(current);
          if (offer == null) return const SizedBox.shrink();
          final n = PassengerCount.shownFor(offer);
          final busy = PassengerCount.busy.value;
          final currency = current is Map ? current['currency'] : null;
          final pays = offer.feeFor(n) > 0;
          final String note;
          final Color noteColor;
          if (PassengerCount.failed.value) {
            note = arabic ? 'السعر ما تحدّثش، عاود جرّب' : 'The price did not update, try again';
            noteColor = const Color(0xFFB45309);
          } else if (pays) {
            note = offer.paidNote(n, currency, arabic: arabic);
            noteColor = _blue;
          } else {
            note = offer.note(currency, arabic: arabic);
            noteColor = _muted;
          }
          return Directionality(
            textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
            child: Container(
              key: const ValueKey('passengers-row'),
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              decoration: BoxDecoration(
                color: pays ? const Color(0xFFEFF6FF) : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: pays ? _blue.withValues(alpha: .45) : const Color(0xFFE3E9F2)),
              ),
              child: Row(children: [
                const Text('👥', style: TextStyle(fontSize: 18)),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(arabic ? 'عدد الركاب' : 'Passengers',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.cairo(fontSize: 13.5, height: 1.3, fontWeight: FontWeight.w800, color: _ink)),
                    Text(note,
                        key: const ValueKey('passengers-note'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.cairo(fontSize: 11, height: 1.4, fontWeight: FontWeight.w700, color: noteColor)),
                  ]),
                ),
                const SizedBox(width: 6),
                _step(const ValueKey('passengers-minus'), Icons.remove_rounded, !busy && n > 1, () => PassengerCount.change(n - 1, service)),
                SizedBox(
                  width: 34,
                  child: busy
                      ? const Center(child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: _blue)))
                      : Text('$n',
                          key: const ValueKey('passengers-count'),
                          textAlign: TextAlign.center,
                          style: GoogleFonts.cairo(fontSize: 18, height: 1.15, fontWeight: FontWeight.w900, color: _ink)),
                ),
                _step(const ValueKey('passengers-plus'), Icons.add_rounded, !busy && n < offer.max, () => PassengerCount.change(n + 1, service)),
              ]),
            ),
          );
        },
      );

  Widget _step(Key key, IconData icon, bool enabled, VoidCallback onTap) => Material(
        color: enabled ? _blue.withValues(alpha: .1) : const Color(0xFFF1F4F9),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: key,
          onTap: enabled ? onTap : null,
          child: SizedBox(width: 36, height: 36, child: Icon(icon, size: 20, color: enabled ? _blue : const Color(0xFFB6C0CF))),
        ),
      );
}

/// On a booked ride (searching, on the way, in the trip): «👥 4 ركاب · +2 د.ل». Nothing under two passengers.
class PassengerChip extends StatelessWidget {
  const PassengerChip({super.key, required this.ride, this.arabic = true});

  final dynamic ride;
  final bool arabic;

  /// the chip's words; null when the ride has nothing to say
  static String? words(dynamic ride, {bool arabic = true}) {
    final n = PassengerWords.rideCount(ride);
    if (n == null || n < 2) return null;
    final fee = PassengerWords.rideFee(ride);
    final currency = ride is Map ? ride['requested_currency_symbol'] : null;
    return '👥 ${PassengerWords.count(n, arabic: arabic)}${fee > 0 ? ' · ${PassengerWords.plus(fee, currency, arabic: arabic)}' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    final text = words(ride, arabic: arabic);
    if (text == null) return const SizedBox.shrink();
    return Directionality(
      textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
      child: Container(
        key: const ValueKey('passengers-chip'),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(color: const Color(0xFFEFF6FF), borderRadius: BorderRadius.circular(99)),
        child: Text(text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.cairo(fontSize: 11.5, height: 1.4, fontWeight: FontWeight.w800, color: const Color(0xFF0B2A5B))),
      ),
    );
  }
}
