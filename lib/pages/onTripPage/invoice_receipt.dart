import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../functions/money_label.dart';
import '../../functions/prior_balance.dart';
import '../../passengers/passenger_count.dart';
import '../../trips/mid_stops.dart' show MidStops;

/// The end-of-ride screen «تفاصيل الرحلة» (owner 2026-12-05): the captain, the amount big with how it is
/// paid, the route, distance and time, the fare lines that open in place, the ride number to copy, and
/// one button to go on. The words and numbers come from [RideReceiptModel.fromRide]; the actions from
/// the invoice page.

const _navy = Color(0xff102A56);
const _blue = Color(0xff0873FF);
const _muted = Color(0xff55678A);
const _soft = Color(0xff8796B0);
const _line = Color(0xffE3E9F2);
const _pale = Color(0xffEEF4FF);
const _amber = Color(0xffB45309);
const _red = Color(0xffD92D20);
const _green = Color(0xff16A34A);
const _bg = Color(0xffF4F6FA);

final RegExp _plusCode = RegExp(r'^[23456789CFGHJMPQRVWX]{4,8}\+[23456789CFGHJMPQRVWX]{2,3}');

/// An address as the rider reads it: Google's plus-code in front goes («93FR+H87، مصراتة، ليبيا» →
/// «مصراتة، ليبيا»); only a code (or nothing) → «النقطة على الخريطة».
String receiptAddress(dynamic raw, {bool arabic = true}) {
  final onMap = arabic ? 'النقطة على الخريطة' : 'Point on the map';
  final text = '${raw ?? ''}'.trim();
  if (text.isEmpty || text == 'null') return onMap;
  final code = _plusCode.firstMatch(text);
  if (code == null) return text;
  final rest = text.substring(code.end).replaceFirst(RegExp(r'^[\s،,;\-–]+'), '').trim();
  return rest.isEmpty ? onMap : rest;
}

/// The ride's minutes: «أقل من دقيقة» under one (never «0 دقيقة»), then «دقيقة», «دقيقتين», «5 دقائق», «12 دقيقة».
String receiptMinutes(dynamic raw, {bool arabic = true}) {
  final minutes = double.tryParse('${raw ?? ''}'.trim()) ?? 0;
  if (minutes < 1) return arabic ? 'أقل من دقيقة' : 'Under a minute';
  final n = minutes.round();
  if (!arabic) return '$n min';
  if (n == 1) return 'دقيقة';
  if (n == 2) return 'دقيقتين';
  return n <= 10 ? '$n دقائق' : '$n دقيقة';
}

/// «0.71 كم» («12.4 كم» from ten up); null when the server has none.
String? receiptDistance(dynamic raw, dynamic unit, {bool arabic = true}) {
  final value = double.tryParse('${raw ?? ''}'.replaceAll(',', '').trim());
  if (value == null || value <= 0) return null;
  final miles = '${unit ?? ''}'.trim().toUpperCase().startsWith('MI');
  final word = miles ? (arabic ? 'ميل' : 'mi') : (arabic ? 'كم' : 'km');
  return '${value.toStringAsFixed(value < 10 ? 2 : 1)} $word';
}

/// How the ride is paid (the ride's payment_opt: 0 card, 1 cash, 2 wallet, 3 wallet + cash).
enum ReceiptPay { cash, wallet, split, card }

ReceiptPay receiptPay(dynamic paymentOpt) => switch ('${paymentOpt ?? ''}'.trim()) {
      '1' => ReceiptPay.cash,
      '2' => ReceiptPay.wallet,
      '3' => ReceiptPay.split,
      _ => ReceiptPay.card,
    };

/// One line of «تفاصيل الأجرة».
class ReceiptLine {
  const ReceiptLine(this.label, this.value, {this.discount = false, this.extra = false});

  final String label;
  final String value;

  /// money off (red)
  final bool discount;

  /// the gift line goes under it
  final bool extra;
}

/// Everything the screen says, from the ride map the server sends (userRequestData).
class RideReceiptModel {
  const RideReceiptModel({
    required this.captainName,
    required this.captainPhoto,
    required this.carLine,
    required this.plate,
    required this.service,
    required this.requestNumber,
    required this.distance,
    required this.minutes,
    required this.pickup,
    required this.drop,
    required this.stops,
    required this.pay,
    required this.paid,
    required this.amountTitle,
    required this.amount,
    required this.chip,
    required this.notes,
    required this.priorNote,
    required this.lines,
    required this.total,
  });

  final String captainName;
  final String? captainPhoto;

  /// «تويوتا كورولا · أبيض»
  final String? carLine;
  final String? plate;

  /// «تاكسيستا اقتصادي», or the rental package
  final String? service;
  final String requestNumber;
  final String? distance;
  final String minutes;
  final String pickup;
  final String drop;
  final List<String> stops;
  final ReceiptPay pay;
  final bool paid;

  /// «ادفع للكابتن نقدًا», «دُفعت من محفظتك»…
  final String amountTitle;

  /// the big number
  final String amount;

  /// «نقدًا», «المحفظة», «المحفظة + نقدًا», «البطاقة»
  final String chip;

  /// small lines under the amount («دُفع من محفظتك: 4 د.ل», «أجرة الرحلة 11 د.ل»)
  final List<String> notes;

  /// «رصيد سابق عليك 4 د.ل» (amber), when the captain collected an old balance with this ride
  final String? priorNote;

  /// «تفاصيل الأجرة»; empty: no such card (a ride with an agreed price, no bill yet)
  final List<ReceiptLine> lines;
  final String? total;

  static bool _real(dynamic v) => v != null && '$v'.trim().isNotEmpty && '$v' != 'null' && '$v' != '-';

  static double? _num(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}'.replaceAll(',', '').trim());

  factory RideReceiptModel.fromRide(Map<dynamic, dynamic> ride,
      {required bool arabic, List<dynamic> stops = const []}) {
    String tr(String ar, String en) => arabic ? ar : en;
    final bill =
        ride['requestBill'] is Map && ride['requestBill']['data'] is Map ? ride['requestBill']['data'] as Map : null;
    final currency = bill?['requested_currency_symbol'] ?? ride['requested_currency_symbol'];
    String money(dynamic v) => moneyText(v ?? 0, currency, arabic: arabic);
    // money off: «-2 د.ل»; the sign and the number kept together (isolated), else an Arabic line shows «2-»
    String minus(double v) => '\u2066-${moneyAmount(v.abs())}\u2069 ${moneyShort(currency, arabic: arabic)}';
    String plus(double v) => '\u2066+${moneyAmount(v.abs())}\u2069 ${moneyShort(currency, arabic: arabic)}';

    final driver = ride['driverDetail'] is Map && ride['driverDetail']['data'] is Map
        ? ride['driverDetail']['data'] as Map
        : const {};
    final car = [driver['car_make_name'], driver['car_model_name'], driver['car_color']].where(_real).join(' · ');
    final photo = '${driver['profile_picture'] ?? ''}'.trim();

    // the amounts: the bill once it is final; on a ride with an agreed price the split may still be an estimate
    final estimated = ride['wallet_split_is_estimate'] == true;
    final gross = _num(estimated ? null : bill?['total_amount']) ??
        _num(ride['accepted_ride_fare']) ??
        _num(bill?['total_amount']) ??
        0;
    final wallet = _num(estimated ? null : bill?['wallet_paid_amount']) ??
        _num(ride['wallet_paid_amount']) ??
        _num(bill?['wallet_paid_amount']) ??
        0;
    final cash = _num(estimated ? null : bill?['cash_due_amount']) ??
        _num(ride['cash_due_amount']) ??
        _num(bill?['cash_due_amount']) ??
        0;
    final pay = receiptPay(ride['payment_opt']);
    final paid = '${ride['is_paid']}' == '1' || ride['is_paid'] == true;

    // an old negative balance the captain collected in cash with this ride: the big number is all he hands over
    final cashFare = pay == ReceiptPay.split
        ? (_num(bill?['cash_due_amount']) ?? _num(ride['cash_due_amount']) ?? 0)
        : (_num(bill?['total_amount']) ?? _num(ride['accepted_ride_fare']) ?? 0);
    final split = invoicePriorBalance(ride, fare: cashFare);
    final prior = split == null ? null : PriorBalanceWords(split, currency, arabic: arabic);

    final walletNote = estimated
        ? tr('سيُخصم من محفظتك: ${money(wallet)}', 'From your wallet at the end: ${money(wallet)}')
        : tr('دُفع من محفظتك: ${money(wallet)}', 'Paid from your wallet: ${money(wallet)}');
    final grossNote = tr('إجمالي الأجرة: ${money(gross)}', 'Total fare: ${money(gross)}');
    final cashTitle = paid
        ? tr('دفعت للكابتن نقدًا', 'Paid to the captain in cash')
        : tr('ادفع للكابتن نقدًا', 'Pay the captain in cash');

    final String amountTitle;
    final String amount;
    final notes = <String>[];
    if (prior != null) {
      amountTitle = tr('تدفع للكابتن نقدًا', 'Pay the captain in cash');
      amount = prior.total;
      notes.add(prior.fareLine);
      if (pay == ReceiptPay.split) notes.addAll([walletNote, grossNote]);
    } else {
      switch (pay) {
        case ReceiptPay.cash:
          amountTitle = cashTitle;
          amount = money(gross);
        case ReceiptPay.wallet:
          amountTitle = tr('دُفعت من محفظتك', 'Paid from your wallet');
          amount = money(gross);
        case ReceiptPay.split:
          amountTitle = cashTitle;
          amount = money(cash);
          notes.addAll([walletNote, grossNote]);
        case ReceiptPay.card:
          amountTitle = paid ? tr('دُفعت بالبطاقة', 'Paid by card') : tr('تدفعها بالبطاقة', 'Pay by card');
          amount = money(gross);
      }
    }
    final chip = switch (pay) {
      ReceiptPay.cash => tr('نقدًا', 'Cash'),
      ReceiptPay.wallet => tr('المحفظة', 'Wallet'),
      ReceiptPay.split => tr('المحفظة + نقدًا', 'Wallet + cash'),
      ReceiptPay.card => tr('البطاقة', 'Card'),
    };

    // «تفاصيل الأجرة»: the bill of a ride with the usual price (a ride with an agreed price shows the amount only)
    final lines = <ReceiptLine>[];
    String? total;
    if (bill != null && '${ride['is_bid_ride']}' != '1') {
      double v(String field) => _num(bill[field]) ?? 0;
      void add(String label, String field, {bool always = false, bool discount = false, bool extra = false}) {
        final value = v(field);
        if (value == 0 && !always) return;
        lines.add(ReceiptLine(label, (discount && value > 0) || value < 0 ? minus(value) : money(value),
            discount: discount || value < 0, extra: extra));
      }

      if (ride['is_rental'] == true && _real(ride['rental_package_name'])) {
        lines.add(ReceiptLine(tr('الباقة', 'Package'), '${ride['rental_package_name']}'));
      }
      add(tr('الأجرة الأساسية', 'Base fare'), 'base_price', always: true);
      add(tr('سعر المسافة', 'Distance'), 'distance_price', always: true);
      add(tr('سعر الوقت', 'Time'), 'time_price', always: true);
      // «وقفة في النص»: each stop added on the way, and its wait (already inside the bill's waiting_charge)
      final mids = MidStops.of(ride);
      final meter = MidStops.info(ride)?['meter'] == true;
      for (final s in mids) {
        final extra = MidStops.num0(s['extra']);
        lines.add(ReceiptLine(
            '${tr('وقفة في النص', 'Stop on the way')} · ${receiptAddress(MidStops.short(s['address']), arabic: arabic)}',
            meter
                ? tr('بالعداد', 'On the meter')
                : extra > 0
                    ? plus(extra)
                    : tr('نفس السعر', 'Same price')));
        final waitCharge = MidStops.num0(s['wait_charge']);
        if (waitCharge > 0) {
          final n = MidStops.num0(s['wait_minutes']).toInt();
          lines.add(ReceiptLine(tr('انتظار في الوقفة · $n د', 'Wait at the stop · $n min'), money(waitCharge)));
        }
      }
      final waitMinutes = _num(bill['calculated_waiting_time'])?.round() ?? 0;
      final waiting =
          mids.isEmpty ? v('waiting_charge') : math.max(0.0, v('waiting_charge') - MidStops.waitTotal(ride));
      // owner 2026-12-10: the waiting inside the trip has its own line (the bill says how much of it)
      final inside = _num(bill['wait_inside_charge']);
      final insideMinutes = _num(bill['wait_inside_minutes'])?.round() ?? 0;
      if (waiting != 0 && inside != null && inside > 0 && inside <= waiting + 0.001) {
        final before = waiting - inside;
        final beforeMinutes = math.max(0, waitMinutes - insideMinutes);
        if (before > 0.001) {
          lines.add(ReceiptLine(
              beforeMinutes > 0 && mids.isEmpty
                  ? tr('الانتظار قبل المشوار ($beforeMinutes د)', 'Waiting before the trip ($beforeMinutes min)')
                  : tr('الانتظار قبل المشوار', 'Waiting before the trip'),
              money(before)));
        }
        lines.add(ReceiptLine(
            insideMinutes > 0
                ? tr('انتظار داخل المشوار ($insideMinutes د)', 'Waiting inside the trip ($insideMinutes min)')
                : tr('انتظار داخل المشوار', 'Waiting inside the trip'),
            money(inside)));
      } else if (waiting != 0) {
        lines.add(ReceiptLine(
            waitMinutes > 0 && mids.isEmpty
                ? tr('الانتظار ($waitMinutes د)', 'Waiting ($waitMinutes min)')
                : tr('الانتظار', 'Waiting'),
            money(waiting)));
      }
      final agreed = v('negotiated_fare_adjustment');
      add(
          agreed < 0
              ? tr('خصم السعر المتفق عليه', 'Agreed fare discount')
              : tr('تعديل السعر المتفق عليه', 'Agreed fare adjustment'),
          'negotiated_fare_adjustment');
      add(tr('حماية التسعيرة الأصلية', 'Upfront fare protection'), 'fare_floor_adjustment');
      add(tr('رسوم إلغاء سابق', 'Earlier cancellation fee'), 'cancellation_fee');
      add(tr('رسوم المطار', 'Airport fee'), 'airport_surge_fee');
      // «عدد الركاب»: the 4th passenger's fee, already inside the total
      final paxFee = PassengerWords.rideFee(ride);
      if (paxFee > 0) lines.add(ReceiptLine(PassengerWords.feeLabel(ride, arabic: arabic), plus(paxFee)));
      add(tr('رسوم الخدمة', 'Service fee'), 'admin_commision');
      if (bill['promo_discount'] != null) add(tr('الخصم', 'Discount'), 'promo_discount', discount: true, extra: true);
      add(tr('الضريبة', 'Tax'), 'service_tax');
      total = money(bill['total_amount']);
    }

    final rental =
        ride['is_rental'] == true && _real(ride['rental_package_name']) ? '${ride['rental_package_name']}' : null;
    return RideReceiptModel(
      captainName: _real(driver['name']) ? '${driver['name']}'.trim() : tr('الكابتن', 'Captain'),
      captainPhoto: photo.startsWith('http') ? photo : null,
      carLine: car.isEmpty ? null : car,
      plate: _real(driver['car_number']) ? '${driver['car_number']}'.trim() : null,
      // «تاكسيستا اقتصادي · 4 ركاب» (two passengers or more)
      service: rental ??
          (_real(ride['vehicle_type_name'])
              ? '${ride['vehicle_type_name']}'.trim() + PassengerWords.afterService(ride, arabic: arabic)
              : null),
      requestNumber: _real(ride['request_number']) ? '${ride['request_number']}'.trim() : '',
      distance: receiptDistance(ride['total_distance'], ride['unit'], arabic: arabic),
      minutes: receiptMinutes(ride['total_time'], arabic: arabic),
      pickup: receiptAddress(ride['pick_address'], arabic: arabic),
      drop: receiptAddress(ride['drop_address'], arabic: arabic),
      // the ride's stops come with the drop as the last one: only the ones before it
      stops: [
        for (var i = 0; i < stops.length - 1; i++)
          if (stops[i] is Map) receiptAddress(stops[i]['address'], arabic: arabic),
      ],
      pay: pay,
      paid: paid,
      amountTitle: amountTitle,
      amount: amount,
      chip: chip,
      notes: notes,
      priorNote: prior?.priorLine,
      lines: lines,
      total: total,
    );
  }
}

/// The screen itself (no ride data, no navigation: both come from the invoice page).
class RideReceipt extends StatefulWidget {
  const RideReceipt({
    super.key,
    required this.model,
    required this.primaryLabel,
    required this.onPrimary,
    this.arabic = true,
    this.onClose,
    this.linkLabel,
    this.onLink,
    this.discountExtra,
    this.openRide,
  });

  final RideReceiptModel model;
  final bool arabic;

  /// «قيّم الكابتن» (or «ادفع بالبطاقة» on an unpaid card ride)
  final String primaryLabel;
  final VoidCallback onPrimary;
  final VoidCallback? onClose;

  /// a small text link under the button, only when a real case needs one
  final String? linkLabel;
  final VoidCallback? onLink;

  /// under the discount line (the Taxista gift it came from)
  final Widget? discountExtra;

  /// «رحلة مفتوحة»: its own card (the places one after the other, km, minutes, the meter lines) in place of
  /// the route and the fare details
  final Widget? openRide;

  @override
  State<RideReceipt> createState() => _RideReceiptState();
}

class _RideReceiptState extends State<RideReceipt> {
  bool _fareOpen = false;
  bool _copied = false;
  Timer? _copiedTimer;

  String tr(String ar, String en) => widget.arabic ? ar : en;

  TextStyle _t(double size, {Color color = _navy, FontWeight weight = FontWeight.w600, double? height}) =>
      GoogleFonts.cairo(fontSize: size, color: color, fontWeight: weight, height: height);

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.model.requestNumber));
    if (!mounted) return;
    setState(() => _copied = true);
    _copiedTimer?.cancel();
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.model;
    final safe = MediaQuery.paddingOf(context);
    return Directionality(
      textDirection: widget.arabic ? TextDirection.rtl : TextDirection.ltr,
      child: Material(
        color: _bg,
        child: Column(children: [
          Padding(
            padding: EdgeInsets.fromLTRB(12, safe.top + 8, 12, 4),
            child: Row(children: [
              _RoundButton(
                icon: Icons.close_rounded,
                label: tr('رجوع للخريطة', 'Back to the map'),
                onTap: widget.onClose,
              ),
              Expanded(
                child: Text(tr('تفاصيل المشوار', 'Trip details'),
                    textAlign: TextAlign.center, style: _t(17, weight: FontWeight.w800)),
              ),
              const SizedBox(width: 44),
            ]),
          ),
          Expanded(
            child: ListView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
              children: [
                _card(_captainAndAmount(m)),
                const SizedBox(height: 12),
                if (widget.openRide != null)
                  widget.openRide!
                else ...[
                  _card(_route(m)),
                  if (m.lines.isNotEmpty) ...[const SizedBox(height: 12), _fare(m)],
                ],
                if (m.requestNumber.isNotEmpty) ...[const SizedBox(height: 14), _reference(m)],
              ],
            ),
          ),
          Container(
            padding: EdgeInsets.fromLTRB(16, 12, 16, safe.bottom > 0 ? safe.bottom : 16),
            decoration: BoxDecoration(
              color: Colors.white,
              boxShadow: [BoxShadow(color: _navy.withValues(alpha: 0.08), blurRadius: 18, offset: const Offset(0, -6))],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              _primary(),
              if (widget.linkLabel != null && widget.onLink != null)
                TextButton(
                  key: const ValueKey('receipt-link'),
                  onPressed: widget.onLink,
                  child: Text(widget.linkLabel!, style: _t(14, color: _blue, weight: FontWeight.w700)),
                ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _card(Widget child) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          boxShadow: [BoxShadow(color: _navy.withValues(alpha: 0.05), blurRadius: 14, offset: const Offset(0, 4))],
        ),
        child: child,
      );

  Widget _captainAndAmount(RideReceiptModel m) {
    final icon = switch (m.pay) {
      ReceiptPay.cash => Icons.payments_rounded,
      ReceiptPay.wallet || ReceiptPay.split => Icons.account_balance_wallet_rounded,
      ReceiptPay.card => Icons.credit_card_rounded,
    };
    return Column(children: [
      Row(children: [
        _Avatar(name: m.captainName, photo: m.captainPhoto),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(m.captainName, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(16, weight: FontWeight.w800)),
            if (m.carLine != null)
              Text(m.carLine!, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(13, color: _muted)),
          ]),
        ),
        if (m.plate != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: _bg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _line),
            ),
            child: Text(m.plate!, textDirection: TextDirection.ltr, style: _t(13, weight: FontWeight.w800)),
          ),
      ]),
      const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Divider(height: 1, color: _line)),
      Text(m.amountTitle,
          key: const ValueKey('receipt-amount-title'), style: _t(14, color: _muted, weight: FontWeight.w700)),
      Text(m.amount, key: const ValueKey('receipt-amount'), style: _t(36, weight: FontWeight.w900, height: 1.25)),
      const SizedBox(height: 6),
      Container(
        key: const ValueKey('receipt-pay-chip'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(color: _pale, borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 16, color: _blue),
          const SizedBox(width: 6),
          Text(m.chip, style: _t(13, color: _blue, weight: FontWeight.w800)),
          if (m.paid && m.pay != ReceiptPay.card) ...[
            const SizedBox(width: 6),
            const Icon(Icons.check_circle_rounded, size: 15, color: _green),
          ],
        ]),
      ),
      for (final note in m.notes) ...[
        const SizedBox(height: 6),
        Text(note, textAlign: TextAlign.center, style: _t(13, color: _muted, weight: FontWeight.w700)),
      ],
      if (m.priorNote != null) ...[
        const SizedBox(height: 2),
        Text(m.priorNote!, textAlign: TextAlign.center, style: _t(13, color: _amber, weight: FontWeight.w800)),
      ],
    ]);
  }

  Widget _route(RideReceiptModel m) {
    Widget place(Widget mark, String label, String text) =>
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 22, height: 22, child: Center(child: mark)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: _t(12, color: _soft)),
              Text(text, style: _t(14, weight: FontWeight.w700, height: 1.35)),
            ]),
          ),
        ]);
    Widget link() => Padding(
          padding: const EdgeInsetsDirectional.only(start: 10),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Container(width: 2, height: 14, color: _line),
          ),
        );
    final from = Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: _blue, width: 4)),
    );
    const to = Icon(Icons.location_on_rounded, color: _red, size: 22);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      place(from, tr('من', 'From'), m.pickup),
      for (var i = 0; i < m.stops.length; i++) ...[
        link(),
        place(
          Container(
            width: 18,
            height: 18,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: Color(0xffFFF1F0), shape: BoxShape.circle),
            child: Text('${i + 1}', style: _t(11, color: _red, weight: FontWeight.w800)),
          ),
          tr('وقفة', 'Stop'),
          m.stops[i],
        ),
      ],
      link(),
      place(to, tr('إلى', 'To'), m.drop),
      const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Divider(height: 1, color: _line)),
      Wrap(spacing: 8, runSpacing: 8, children: [
        _stat(Icons.route_rounded, m.distance ?? '—'),
        _stat(Icons.schedule_rounded, m.minutes),
        if (m.service != null) _stat(Icons.directions_car_rounded, m.service!),
      ]),
    ]);
  }

  Widget _stat(IconData icon, String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: _bg, borderRadius: BorderRadius.circular(12)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 16, color: _muted),
          const SizedBox(width: 6),
          Text(text, style: _t(13, color: _navy, weight: FontWeight.w700)),
        ]),
      );

  Widget _fare(RideReceiptModel m) => Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          boxShadow: [BoxShadow(color: _navy.withValues(alpha: 0.05), blurRadius: 14, offset: const Offset(0, 4))],
        ),
        // its own white Material: the tap's ink shows on it
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          child: Column(children: [
            InkWell(
              key: const ValueKey('receipt-fare-toggle'),
              borderRadius: BorderRadius.circular(22),
              onTap: () => setState(() => _fareOpen = !_fareOpen),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Row(children: [
                  const Icon(Icons.receipt_long_rounded, size: 20, color: _blue),
                  const SizedBox(width: 8),
                  Expanded(child: Text(tr('تفاصيل الأجرة', 'Fare details'), style: _t(15, weight: FontWeight.w800))),
                  if (m.total != null) Text(m.total!, style: _t(15, weight: FontWeight.w800)),
                  const SizedBox(width: 4),
                  Icon(_fareOpen ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: _muted),
                ]),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              alignment: Alignment.topCenter,
              child: !_fareOpen
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                      child: Column(children: [
                        const Divider(height: 1, color: _line),
                        const SizedBox(height: 6),
                        for (final line in m.lines) ...[
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: Row(children: [
                              Expanded(child: Text(line.label, style: _t(13.5, color: line.discount ? _red : _muted))),
                              // the amount reads as everywhere on this screen («5 د.ل», the number first)
                              Text(line.value,
                                  style: _t(13.5, color: line.discount ? _red : _navy, weight: FontWeight.w700)),
                            ]),
                          ),
                          if (line.extra && widget.discountExtra != null) widget.discountExtra!,
                        ],
                        if (m.total != null) ...[
                          const SizedBox(height: 4),
                          const Divider(height: 1, color: _line),
                          const SizedBox(height: 8),
                          Row(children: [
                            Expanded(child: Text(tr('الإجمالي', 'Total'), style: _t(15, weight: FontWeight.w800))),
                            Text(m.total!, style: _t(16, color: _blue, weight: FontWeight.w900)),
                          ]),
                        ],
                      ]),
                    ),
            ),
          ]),
        ),
      );

  Widget _reference(RideReceiptModel m) => Center(
        child: InkWell(
          key: const ValueKey('receipt-copy'),
          borderRadius: BorderRadius.circular(10),
          onTap: _copy,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(child: Text(tr('رقم المشوار', 'Ride no.'), maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(12, color: _soft))),
              const SizedBox(width: 6),
              Text(m.requestNumber,
                  textDirection: TextDirection.ltr, style: _t(12, color: _muted, weight: FontWeight.w700)),
              const SizedBox(width: 6),
              Icon(_copied ? Icons.check_rounded : Icons.copy_rounded, size: 14, color: _copied ? _green : _soft),
              if (_copied) ...[
                const SizedBox(width: 4),
                Text(tr('اتنسخ', 'Copied'), style: _t(12, color: _green, weight: FontWeight.w700)),
              ],
            ]),
          ),
        ),
      );

  Widget _primary() => Semantics(
        button: true,
        child: Material(
          color: _blue,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            key: const ValueKey('receipt-primary'),
            borderRadius: BorderRadius.circular(16),
            onTap: widget.onPrimary,
            child: SizedBox(
              height: 54,
              width: double.infinity,
              child:
                  Center(child: Text(widget.primaryLabel, style: _t(17, color: Colors.white, weight: FontWeight.w800))),
            ),
          ),
        ),
      );
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.label, this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        child: Material(
          color: Colors.white,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox.square(dimension: 44, child: Icon(icon, color: _navy, size: 22)),
          ),
        ),
      );
}

/// The captain's photo, or his first letter on blue when there is none (or it does not load).
class _Avatar extends StatelessWidget {
  const _Avatar({required this.name, this.photo});

  final String name;
  final String? photo;

  @override
  Widget build(BuildContext context) {
    final letter = Container(
      color: _pale,
      alignment: Alignment.center,
      child: Text(name.characters.isEmpty ? '' : name.characters.first,
          style: GoogleFonts.cairo(fontSize: 20, color: _blue, fontWeight: FontWeight.w800)),
    );
    return ClipOval(
      child: SizedBox.square(
        dimension: 52,
        child: photo == null ? letter : Image.network(photo!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => letter),
      ),
    );
  }
}
