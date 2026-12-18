import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../styles/styles.dart';
import 'transfer_api.dart';
import 'transfer_confirm_gate.dart';
import 'transfer_models.dart';

const Color _blue = Color(0xff0873FF);
const Color _blueDark = Color(0xff1965BF);
const Color _green = Color(0xff1E9E4A);
const Color _red = Color(0xffD92D20);

enum _Step { form, pick, confirm, receipt }

/// «تحويل»: the rider sends money from his wallet to a captain (or, when the admin opened it, a
/// rider). Phone + amount with the fee in view → the receiver's real name and car to check → one
/// confirmed send → the receipt. Pops `true` once money moved, so the wallet refreshes.
class TransferPage extends StatefulWidget {
  const TransferPage({super.key, this.initial});

  /// what the wallet already fetched; the page asks again in the background
  final TransferState? initial;

  @override
  State<TransferPage> createState() => _TransferPageState();
}

class _TransferPageState extends State<TransferPage> {
  final _phone = TextEditingController();
  final _amount = TextEditingController();

  TransferState? _state;
  String? _loadError;
  _Step _step = _Step.form;
  bool _busy = false;
  String? _error;

  List<TransferAccount> _accounts = const [];
  TransferAccount? _to;
  String _toPhone = '';
  double _toAmount = 0;
  TransferReceipt? _receipt;

  // one key per transfer: made at the first confirm, reused by every retry of the same transfer
  String? _clientKey;
  String? _keyFor;

  @override
  void initState() {
    super.initState();
    _state = widget.initial;
    _load();
  }

  @override
  void dispose() {
    _phone.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final r = await TransferApi.state();
    if (!mounted) return;
    setState(() {
      if (r.ok) {
        _state = r.data;
        _loadError = null;
      } else if (_state == null) {
        _loadError = r.error;
      }
    });
  }

  double? get _typedAmount => TransferMoney.parseAmount(_amount.text);

  bool get _formReady =>
      TransferMoney.normalizePhone(_phone.text).replaceAll('+', '').length >= 9 && (_typedAmount ?? 0) > 0;

  Future<void> _continue() async {
    final s = _state;
    if (s == null || _busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final phone = TransferMoney.normalizePhone(_phone.text);
    final amount = _typedAmount;
    if (phone.replaceAll('+', '').length < 9) {
      setState(() => _error = s.toRiders ? 'اكتب الرقم كامل.' : 'اكتب رقم الكابتن كامل.');
      return;
    }
    if (amount == null || amount <= 0) {
      setState(() => _error = 'اكتب المبلغ اللي تبي تحوّله.');
      return;
    }
    final refused = s.refusal(amount);
    if (refused != null) {
      setState(() => _error = refused);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = await TransferApi.lookup(phone);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!r.ok) {
        _error = r.error;
        return;
      }
      final accounts = r.data ?? const <TransferAccount>[];
      if (accounts.isEmpty) {
        _error = 'الرقم هذا مش رقم كابتن في تاكسيستا.';
        return;
      }
      _accounts = accounts;
      _toPhone = phone;
      _toAmount = amount;
      if (accounts.length == 1) {
        _to = accounts.first;
        _step = _Step.confirm;
      } else {
        _to = null;
        _step = _Step.pick;
      }
    });
  }

  Future<void> _send() async {
    final s = _state;
    final to = _to;
    if (s == null || to == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final fee = TransferMoney.fee(_toAmount, s.feePercent);
    final go = await TransferConfirmGate.instance.confirm(
      context,
      amount: _toAmount,
      total: TransferMoney.total(_toAmount, s.feePercent),
      receiverName: to.name,
    );
    if (!mounted) return;
    if (!go) {
      setState(() => _busy = false);
      return;
    }
    final signature = '$_toPhone|${to.role}|${TransferMoney.minor(_toAmount)}';
    if (_keyFor != signature || _clientKey == null) {
      _clientKey = TransferApi.newClientKey();
      _keyFor = signature;
    }
    final r = await TransferApi.send(phone: _toPhone, role: to.role, amount: _toAmount, fee: fee, clientKey: _clientKey!);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (r.ok) {
        _receipt = r.data;
        _step = _Step.receipt;
      } else {
        _error = r.error;
      }
    });
  }

  void _back() {
    if (_busy) return;
    switch (_step) {
      case _Step.form:
        Navigator.of(context).pop();
      case _Step.pick:
        setState(() {
          _step = _Step.form;
          _error = null;
        });
      case _Step.confirm:
        setState(() {
          _step = _accounts.length > 1 ? _Step.pick : _Step.form;
          _error = null;
        });
      case _Step.receipt:
        Navigator.of(context).pop(true);
    }
  }

  String get _title {
    switch (_step) {
      case _Step.form:
        return (_state?.toRiders ?? false) ? 'تحويل فلوس' : 'تحويل لكابتن';
      case _Step.pick:
        return 'اختار الحساب';
      case _Step.confirm:
        return 'تأكيد التحويل';
      case _Step.receipt:
        return 'تم التحويل';
    }
  }

  // ---------------------------------------------------------------- looks

  Color get _card => isDarkTheme ? const Color(0xff171B22) : Colors.white;

  TextStyle _t(double size, {FontWeight weight = FontWeight.w700, Color? color, double? height}) =>
      GoogleFonts.cairo(fontSize: size, fontWeight: weight, color: color ?? textColor, height: height);

  BoxDecoration get _cardBox => BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: textColor.withValues(alpha: .07)),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: isDarkTheme ? 0 : .04), blurRadius: 14, offset: const Offset(0, 6))],
      );

  Widget _header() => Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 16, 4),
        child: Row(children: [
          IconButton(
            onPressed: _busy ? null : _back,
            icon: Icon(_step == _Step.receipt ? Icons.close_rounded : Icons.arrow_back_rounded, color: textColor),
            style: IconButton.styleFrom(backgroundColor: textColor.withValues(alpha: .05), fixedSize: const Size(44, 44)),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(_title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(21, weight: FontWeight.w800))),
        ]),
      );

  Widget _primary(String label, VoidCallback? onTap, {Color color = _blue}) => SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: _busy ? null : onTap,
          style: FilledButton.styleFrom(
            backgroundColor: color,
            disabledBackgroundColor: _busy ? color.withValues(alpha: .75) : textColor.withValues(alpha: .12),
            minimumSize: const Size.fromHeight(56),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          ),
          child: _busy
              ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.6, color: Colors.white))
              : Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _t(16.5, weight: FontWeight.w800, color: onTap == null ? textColor.withValues(alpha: .45) : Colors.white)),
        ),
      );

  Widget _errorBox(String text) => Container(
        key: const ValueKey('transfer-error'),
        margin: const EdgeInsets.only(top: 14),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: _red.withValues(alpha: .07),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: _red.withValues(alpha: .25)),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(padding: EdgeInsets.only(top: 2), child: Icon(Icons.error_outline_rounded, color: _red, size: 20)),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: _t(14, weight: FontWeight.w700, color: _red, height: 1.5))),
        ]),
      );

  /// a label and its value; on a narrow phone with big text both wrap instead of overflowing
  Widget _row(String label, String value, {bool bold = false, Color? valueColor, TextStyle? valueStyle, TextDirection? valueDirection}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: LayoutBuilder(
          builder: (context, c) => Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(
              child: Text(label,
                  style: _t(bold ? 15 : 14, weight: bold ? FontWeight.w800 : FontWeight.w600,
                      color: bold ? textColor : textColor.withValues(alpha: .65))),
            ),
            const SizedBox(width: 10),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: c.maxWidth * .55),
              child: Text(value,
                  textAlign: TextAlign.end,
                  textDirection: valueDirection,
                  style: valueStyle ?? _t(bold ? 17 : 14.5, weight: bold ? FontWeight.w900 : FontWeight.w800, color: valueColor)),
            ),
          ]),
        ),
      );

  /// المبلغ / رسوم التحويل / ينخصم من محفظتك
  Widget _feeBox(double? amount, TransferState s) {
    final has = amount != null && amount > 0;
    String money(double Function(double) f) => has ? TransferMoney.format(f(amount)) : '—';
    return Container(
      key: const ValueKey('transfer-fee-box'),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: _blue.withValues(alpha: isDarkTheme ? .12 : .05),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _blue.withValues(alpha: .14)),
      ),
      child: Column(children: [
        _row('المبلغ', money((a) => a)),
        _row('رسوم التحويل ${ltr(TransferMoney.percent(s.feePercent))}', money((a) => TransferMoney.fee(a, s.feePercent))),
        Divider(height: 14, color: _blue.withValues(alpha: .15)),
        _row('ينخصم من محفظتك', money((a) => TransferMoney.total(a, s.feePercent)), bold: true, valueColor: _blueDark),
      ]),
    );
  }

  Widget _hint(IconData icon, String text) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(top: 2), child: Icon(icon, size: 16, color: textColor.withValues(alpha: .45))),
          const SizedBox(width: 6),
          Expanded(child: Text(text, style: _t(12.5, weight: FontWeight.w600, color: textColor.withValues(alpha: .6), height: 1.5))),
        ]),
      );

  InputDecoration _field({required String hint, Widget? prefix, Widget? suffix}) => InputDecoration(
        hintText: hint,
        hintStyle: GoogleFonts.notoSans(fontSize: 18, fontWeight: FontWeight.w600, color: textColor.withValues(alpha: .28)),
        filled: true,
        fillColor: textColor.withValues(alpha: .04),
        prefixIcon: prefix,
        suffixIcon: suffix,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: const BorderSide(color: _blue, width: 1.6)),
      );

  Widget _label(String text) => Padding(
        padding: const EdgeInsetsDirectional.only(start: 4, bottom: 8),
        child: Text(text, style: _t(15, weight: FontWeight.w800)),
      );

  static final RegExp _amountShape = RegExp(r'^[0-9٠-٩۰-۹]*([.,٫][0-9٠-٩۰-۹]{0,2})?$');

  // ---------------------------------------------------------------- steps

  List<Widget> _formStep(TransferState s) {
    final amount = _typedAmount;
    return [
      _label(s.toRiders ? 'رقم الكابتن أو الزبون' : 'رقم الكابتن'),
      Directionality(
        textDirection: TextDirection.ltr,
        child: TextField(
          key: const ValueKey('transfer-phone'),
          controller: _phone,
          keyboardType: TextInputType.phone,
          textDirection: TextDirection.ltr,
          textInputAction: TextInputAction.next,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩۰-۹+ ]')),
            LengthLimitingTextInputFormatter(16),
          ],
          onChanged: (_) => setState(() => _error = null),
          style: GoogleFonts.notoSans(fontSize: 19, fontWeight: FontWeight.w700, letterSpacing: 1, color: textColor),
          decoration: _field(
            hint: '09XXXXXXXX',
            prefix: Icon(Icons.phone_rounded, color: textColor.withValues(alpha: .45)),
            suffix: IconButton(
              tooltip: 'لصق',
              icon: const Icon(Icons.content_paste_rounded, color: _blue),
              onPressed: () async {
                final data = await Clipboard.getData('text/plain');
                final phone = TransferMoney.normalizePhone(data?.text ?? '');
                if (phone.isEmpty || !mounted) return;
                setState(() {
                  _phone.text = phone;
                  _error = null;
                });
              },
            ),
          ),
        ),
      ),
      const SizedBox(height: 18),
      _label('كم تبي تحوّل؟'),
      Directionality(
        textDirection: TextDirection.ltr,
        child: TextField(
          key: const ValueKey('transfer-amount'),
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textDirection: TextDirection.ltr,
          inputFormatters: [
            TextInputFormatter.withFunction((old, value) => _amountShape.hasMatch(value.text) ? value : old),
            LengthLimitingTextInputFormatter(9),
          ],
          onChanged: (_) => setState(() => _error = null),
          style: GoogleFonts.notoSans(fontSize: 24, fontWeight: FontWeight.w800, color: textColor),
          decoration: _field(
            hint: '0',
            suffix: Padding(
              padding: const EdgeInsetsDirectional.only(end: 16),
              child: Text('د.ل', style: _t(16, weight: FontWeight.w800, color: textColor.withValues(alpha: .5))),
            ),
          ).copyWith(suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0)),
        ),
      ),
      const SizedBox(height: 14),
      _feeBox(amount, s),
      _hint(Icons.info_outline_rounded,
          'تقدر تحوّل لين ${TransferMoney.format(s.sendable)} اليوم · ${TransferMoney.countLeft(s.countLeft)}'),
      if (s.gift > 0) _hint(Icons.card_giftcard_rounded, 'فلوس الهدايا والعروض (${TransferMoney.format(s.gift)}) ما تتحولش'),
      if (_error != null) _errorBox(_error!),
    ];
  }

  Widget _avatar(TransferAccount a, double radius) {
    final initial = Text(a.initial, style: _t(radius * .8, weight: FontWeight.w800, color: _blue, height: 1.2));
    if (a.photo.isEmpty) {
      return CircleAvatar(radius: radius, backgroundColor: _blue.withValues(alpha: .12), child: initial);
    }
    return CircleAvatar(
      radius: radius,
      backgroundColor: _blue.withValues(alpha: .12),
      backgroundImage: NetworkImage(a.photo),
      onBackgroundImageError: (_, __) {},
    );
  }

  Widget _rolePill(TransferAccount a) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
        decoration: BoxDecoration(
          color: (a.isCaptain ? _blue : _green).withValues(alpha: .12),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(a.roleLabel, style: _t(12.5, weight: FontWeight.w800, color: a.isCaptain ? _blue : _green)),
      );

  /// photo, FULL name, role, phone, car: everything the rider needs to say «هو هذا»
  Widget _receiver(TransferAccount a, {bool big = true}) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _avatar(a, big ? 32 : 26),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(a.name,
                key: big ? const ValueKey('transfer-receiver-name') : null,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: _t(big ? 20 : 17, weight: FontWeight.w900, height: 1.35)),
            const SizedBox(height: 4),
            Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              _rolePill(a),
              if (a.phone.isNotEmpty)
                Text(a.phone,
                    textDirection: TextDirection.ltr,
                    style: GoogleFonts.notoSans(fontSize: 14, fontWeight: FontWeight.w700, color: textColor.withValues(alpha: .6))),
            ]),
            if (a.isCaptain && a.car?.display != null) ...[
              const SizedBox(height: 6),
              Text(a.car!.display!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: _t(13, weight: FontWeight.w700, color: textColor.withValues(alpha: .7), height: 1.45)),
            ],
          ]),
        ),
      ]);

  List<Widget> _pickStep() => [
        Padding(
          padding: const EdgeInsets.only(bottom: 12, top: 4),
          child: Text('الرقم هذا عليه حسابين. اختار منو تبي تحوّله:', style: _t(15.5, weight: FontWeight.w800, height: 1.5)),
        ),
        for (final a in _accounts)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: _cardBox,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _receiver(a, big: false),
              const SizedBox(height: 14),
              OutlinedButton(
                onPressed: () => setState(() {
                  _to = a;
                  _error = null;
                  _step = _Step.confirm;
                }),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _blue,
                  side: BorderSide(color: _blue.withValues(alpha: .5), width: 1.4),
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                child: Text(a.isCaptain ? 'حوّل لحساب الكابتن' : 'حوّل لحساب الزبون',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(15, weight: FontWeight.w800, color: _blue)),
              ),
            ]),
          ),
      ];

  List<Widget> _confirmStep(TransferState s) => [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: _cardBox,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('بتحوّل لـ', style: _t(13, weight: FontWeight.w700, color: textColor.withValues(alpha: .55))),
            const SizedBox(height: 10),
            _receiver(_to!),
          ]),
        ),
        const SizedBox(height: 14),
        _feeBox(_toAmount, s),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: _busy ? null : _back,
            child: Text('مش هو؟ رجوع', style: _t(14.5, weight: FontWeight.w800, color: _blue)),
          ),
        ),
        _hint(Icons.lock_outline_rounded, 'اتأكد من الاسم قبل ما تحوّل: الفلوس توصل لمحفظته على طول.'),
        if (_error != null) _errorBox(_error!),
      ];

  List<Widget> _receiptStep() {
    final r = _receipt!;
    return [
      const SizedBox(height: 12),
      Center(
        child: Container(
          width: 92,
          height: 92,
          decoration: BoxDecoration(color: _green.withValues(alpha: .12), shape: BoxShape.circle),
          child: const Icon(Icons.check_circle_rounded, color: _green, size: 64),
        ),
      ),
      const SizedBox(height: 14),
      Text('وصلت ${TransferMoney.format(r.amount)} لـ${r.firstName}',
          textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: _t(22, weight: FontWeight.w900, height: 1.4)),
      const SizedBox(height: 6),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Flexible(
          child: Text('رقم العملية ${r.receipt}',
              key: const ValueKey('transfer-receipt-number'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _t(14.5, weight: FontWeight.w700, color: textColor.withValues(alpha: .65))),
        ),
        IconButton(
          tooltip: 'انسخ رقم العملية',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.copy_rounded, size: 18, color: _blue),
          onPressed: () async {
            try {
              await Clipboard.setData(ClipboardData(text: r.receipt));
            } catch (_) {}
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('تنسخ رقم العملية', style: GoogleFonts.cairo(fontWeight: FontWeight.w700))));
          },
        ),
      ]),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        decoration: _cardBox,
        child: Column(children: [
          _row('المبلغ', TransferMoney.format(r.amount)),
          _row('الرسوم', TransferMoney.format(r.fee)),
          _row('المجموع', TransferMoney.format(r.total)),
          if (r.at.isNotEmpty)
            _row('الوقت', r.at,
                valueDirection: TextDirection.ltr,
                valueStyle: GoogleFonts.notoSans(fontSize: 14, fontWeight: FontWeight.w700, color: textColor)),
          Divider(height: 14, color: textColor.withValues(alpha: .08)),
          _row('رصيدك توا', TransferMoney.format(r.balance), bold: true, valueColor: _blueDark),
        ]),
      ),
    ];
  }

  // ---------------------------------------------------------------- page

  @override
  Widget build(BuildContext context) {
    final s = _state;
    List<Widget> body;
    Widget? bottom;
    if (s == null) {
      body = [
        const SizedBox(height: 120),
        Center(
          child: _loadError == null
              ? const CircularProgressIndicator(color: _blue)
              : Column(children: [
                  Icon(Icons.error_outline_rounded, size: 40, color: textColor.withValues(alpha: .4)),
                  const SizedBox(height: 8),
                  Text(_loadError!, textAlign: TextAlign.center, style: _t(15)),
                  TextButton(
                    onPressed: () {
                      setState(() => _loadError = null);
                      _load();
                    },
                    child: Text('جرّب مرة ثانية', style: _t(15, weight: FontWeight.w800, color: _blue)),
                  ),
                ]),
        ),
      ];
    } else if (!s.offered && _step == _Step.form) {
      body = [const SizedBox(height: 40), _errorBox(s.whyNot ?? 'تحويل الفلوس مش متاح توا.')];
    } else {
      switch (_step) {
        case _Step.form:
          body = _formStep(s);
          bottom = _primary('كمّل', _formReady ? _continue : null);
        case _Step.pick:
          body = _pickStep();
        case _Step.confirm:
          body = _confirmStep(s);
          bottom = _primary('حوّل ${TransferMoney.format(_toAmount)} لـ${_to!.firstName}', _send);
        case _Step.receipt:
          body = _receiptStep();
          bottom = _primary('تمام', () => Navigator.of(context).pop(true), color: _green);
      }
    }

    return PopScope(
      canPop: _step == _Step.form && !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: page,
          body: SafeArea(
            child: Column(children: [
              _header(),
              Expanded(
                child: ListView(
                  key: ValueKey('transfer-step-${_step.name}'),
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: body,
                ),
              ),
              if (bottom != null) Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 14), child: bottom),
            ]),
          ),
        ),
      ),
    );
  }
}
