import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../functions/functions.dart' show userDetails;
import '../styles/styles.dart';
import '../widgets/loading.dart';
import 'transfer_api.dart';
import 'transfer_book.dart';
import 'transfer_confirm_gate.dart';
import 'transfer_models.dart';

const Color _blue = Color(0xff0873FF);
const Color _blueDark = Color(0xff1965BF);
const Color _green = Color(0xff1E9E4A);
const Color _red = Color(0xffD92D20);
const Color _gold = Color(0xffF5B400);

enum _Step { form, receipt }

/// «تحويل» (design board E): the rider sends money from his wallet to a captain (or, when the admin opened it,
/// a rider). Once the number is complete (09xxxxxxxx) the receiver's real name, photo and car show by themselves,
/// with no second screen; «المفضلين» (a star, kept on this phone) and «آخر من حوّلتلهم» («حوّل تاني» fills the
/// number and the amount) sit on top. One confirmed send → the receipt. Pops `true` once money moved.
class TransferPage extends StatefulWidget {
  const TransferPage({super.key, this.initial});

  /// what the wallet already fetched; the page asks again in the background
  final TransferState? initial;

  /// the wait after the last digit before the name is asked
  static Duration debounce = const Duration(milliseconds: 450);

  /// the quick amounts under the field
  static const quick = [10, 20, 50, 100];

  @override
  State<TransferPage> createState() => _TransferPageState();
}

class _TransferPageState extends State<TransferPage> {
  final _phone = TextEditingController();
  final _amount = TextEditingController();
  final _phoneFocus = FocusNode();

  TransferState? _state;
  String? _loadError;
  _Step _step = _Step.form;
  bool _busy = false;
  String? _error;

  // the receiver: looked up by itself once the number is complete
  Timer? _debounce;
  bool _looking = false;
  String _lookedUp = '';
  String? _lookupError;
  final Map<String, List<TransferAccount>> _seen = {};
  List<TransferAccount> _accounts = const [];
  TransferAccount? _to;

  /// the server said «enough numbers today» (or the number is not a Libyan mobile): back to «كمّل»
  bool _manual = false;
  String? _limitNote;

  TransferBook? _book;
  TransferReceipt? _receipt;

  // one key per transfer: made at the first confirm, reused by every retry of the same transfer
  String? _clientKey;
  String? _keyFor;

  @override
  void initState() {
    super.initState();
    _state = widget.initial;
    _load();
    TransferBook.load('${userDetails['id'] ?? ''}').then((b) async {
      if (!mounted) return;
      setState(() => _book = b);
      // the favourites on the account (this phone's go up once); an older server keeps them here
      if (await b.sync() && mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _phone.dispose();
    _amount.dispose();
    _phoneFocus.dispose();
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

  String get _number => TransferPhone.complete(_phone.text) ?? TransferMoney.normalizePhone(_phone.text);

  /// a number the «كمّل» button can look up (not a Libyan mobile, or after the day's limit)
  bool get _canContinue => _to == null && _number.replaceAll('+', '').length >= 9 && (_manual || TransferPhone.complete(_phone.text) == null);

  // ---------------------------------------------------------------- the receiver

  void _phoneChanged(String _) {
    _debounce?.cancel();
    final full = TransferPhone.complete(_phone.text);
    setState(() {
      _error = null;
      if (full != _lookedUp) {
        _to = null;
        _accounts = const [];
        _lookupError = null;
        _lookedUp = '';
      }
    });
    if (full == null || _manual) return;
    if (_seen.containsKey(full)) return _took(full, _seen[full]!);
    _debounce = Timer(TransferPage.debounce, () => _lookup(full, auto: true));
  }

  Future<void> _lookup(String phone, {required bool auto}) async {
    if (!mounted) return;
    setState(() {
      _looking = true;
      _lookupError = null;
    });
    final r = await TransferApi.lookup(phone, auto: auto);
    if (!mounted) return;
    // he typed on: this answer is for another number
    if (_number != phone) return setState(() => _looking = false);
    setState(() {
      _looking = false;
      if (r.ok) return _took(phone, r.data ?? const []);
      if (r.status == 429) {
        _manual = true;
        _limitNote = r.error;
        return;
      }
      _lookedUp = phone;
      _lookupError = r.error;
    });
  }

  void _took(String phone, List<TransferAccount> accounts) {
    _seen[phone] = accounts;
    void apply() {
      _lookedUp = phone;
      _accounts = accounts;
      _to = accounts.length == 1 ? accounts.first : null;
      _lookupError = accounts.isEmpty ? (_state?.toRiders ?? false ? 'الرقم هذا مش في تاكسيستا.' : 'الرقم هذا مش رقم كابتن في تاكسيستا.') : null;
    }

    if (mounted) setState(apply);
  }

  /// «كمّل»: the old way, after the day's limit or for a number that is not a Libyan mobile
  Future<void> _continue() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final phone = _number;
    if (phone.replaceAll('+', '').length < 9) {
      setState(() => _error = (_state?.toRiders ?? false) ? 'اكتب الرقم كامل.' : 'اكتب رقم الكابتن كامل.');
      return;
    }
    await _lookup(phone, auto: false);
  }

  /// a favourite, «اختاره» or «حوّل تاني»: the number (and the last amount) in the fields
  void _fill(TransferContact c, {bool amount = false}) {
    _phone.text = c.phone;
    if (amount && c.amount != null) _amount.text = TransferMoney.number(c.amount!);
    FocusManager.instance.primaryFocus?.unfocus();
    _phoneChanged(c.phone);
  }

  Future<void> _star(TransferAccount a) async {
    final b = _book;
    if (b == null) return;
    final was = b.isFavourite(a.phone, a.role);
    final error = await b.toggle(TransferContact.of(a));
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      content: Text(
        error ?? (was ? 'شلنا ${a.firstName} من المفضلين' : '${a.firstName} في المفضلين · يبان فوق في المرة الجاية'),
        style: GoogleFonts.cairo(fontWeight: FontWeight.w700),
        textDirection: TextDirection.rtl,
      ),
    ));
  }

  // ---------------------------------------------------------------- the send

  /// «لسالم», «للهادي»
  static String toWord(String firstName) => firstName.startsWith('ال') ? 'لل${firstName.substring(2)}' : 'ل$firstName';

  /// «حوّل 50 د.ل لسالم»
  static String sendLabel(double amount, String firstName) => 'حوّل ${TransferMoney.format(amount)} ${toWord(firstName)}';

  Future<void> _send() async {
    final s = _state;
    final to = _to;
    final amount = _typedAmount;
    if (s == null || to == null || amount == null || amount <= 0 || _busy) return;
    final refused = s.refusal(amount);
    if (refused != null) return setState(() => _error = refused);
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    final fee = TransferMoney.fee(amount, s.feePercent);
    final go = await TransferConfirmGate.instance.confirm(
      context,
      amount: amount,
      total: TransferMoney.total(amount, s.feePercent),
      receiverName: to.name,
    );
    if (!mounted) return;
    if (!go) return setState(() => _busy = false);
    final phone = to.phone.isNotEmpty ? to.phone : _lookedUp;
    final signature = '$phone|${to.role}|${TransferMoney.minor(amount)}';
    if (_keyFor != signature || _clientKey == null) {
      _clientKey = TransferApi.newClientKey();
      _keyFor = signature;
    }
    final r = await TransferApi.send(phone: phone, role: to.role, amount: amount, fee: fee, clientKey: _clientKey!);
    if (!mounted) return;
    if (r.ok) unawaited(_book?.remember(TransferContact.of(to, amount: amount, at: DateTime.now().millisecondsSinceEpoch)));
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
    Navigator.of(context).pop(_step == _Step.receipt ? true : null);
  }

  String get _title => _step == _Step.receipt ? 'تم التحويل' : ((_state?.toRiders ?? false) ? 'تحويل فلوس' : 'تحويل لكابتن');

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
          child: BusyLine(
            busy: _busy,
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _t(16.5, weight: FontWeight.w800, color: onTap == null && !_busy ? textColor.withValues(alpha: .45) : Colors.white)),
          ),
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

  // ---------------------------------------------------------------- the form

  /// «أمس» / «12 ديسمبر»
  static String _when(int ms) {
    if (ms <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    final now = DateTime.now();
    final days = DateTime(now.year, now.month, now.day).difference(DateTime(d.year, d.month, d.day)).inDays;
    if (days <= 0) return 'اليوم';
    if (days == 1) return 'أمس';
    const months = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
    return '${d.day} ${months[d.month - 1]}';
  }

  Widget _contactAvatar(TransferContact c, double radius) => _avatar(
      TransferAccount(role: c.role, roleLabel: c.roleLabel, name: c.name, phone: c.phone, photo: c.photo), radius);

  Widget _favourites(TransferBook b) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _label('المفضلين'),
        SizedBox(
          height: 86,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final c in b.favourites)
              InkWell(
                key: ValueKey('transfer-fav-${c.phone}'),
                borderRadius: BorderRadius.circular(16),
                onTap: () => _fill(c),
                child: SizedBox(
                  width: 70,
                  child: Column(children: [
                    Stack(clipBehavior: Clip.none, children: [
                      _contactAvatar(c, 26),
                      PositionedDirectional(
                        end: -2,
                        bottom: -2,
                        child: Container(
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(color: _card, shape: BoxShape.circle),
                          child: const Icon(Icons.star_rounded, size: 15, color: _gold),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 6),
                    Text(c.firstName, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(12.5, weight: FontWeight.w800)),
                  ]),
                ),
              ),
            InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => _phoneFocus.requestFocus(),
              child: SizedBox(
                width: 70,
                child: Column(children: [
                  CircleAvatar(radius: 26, backgroundColor: textColor.withValues(alpha: .06), child: Icon(Icons.add_rounded, color: textColor.withValues(alpha: .55))),
                  const SizedBox(height: 6),
                  Text('زيد', style: _t(12.5, weight: FontWeight.w800, color: textColor.withValues(alpha: .6))),
                ]),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 12),
      ]);

  Widget _recents(List<TransferContact> list) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _label('آخر من حوّلتلهم'),
        Container(
          decoration: _cardBox,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Column(children: [
            for (var i = 0; i < list.length; i++) ...[
              if (i > 0) Divider(height: 1, color: textColor.withValues(alpha: .06)),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  _contactAvatar(list[i], 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(list[i].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(14.5, weight: FontWeight.w800)),
                      Text([if (list[i].amount != null) TransferMoney.format(list[i].amount!), _when(list[i].at)].where((e) => e.isNotEmpty).join(' · '),
                          style: _t(12.5, weight: FontWeight.w600, color: textColor.withValues(alpha: .55))),
                    ]),
                  ),
                  TextButton(
                    key: ValueKey('transfer-again-${list[i].phone}'),
                    onPressed: () => _fill(list[i], amount: true),
                    style: TextButton.styleFrom(foregroundColor: _blue, backgroundColor: _blue.withValues(alpha: .08), shape: const StadiumBorder()),
                    child: Text('حوّل تاني', style: _t(13, weight: FontWeight.w800, color: _blue)),
                  ),
                ]),
              ),
            ],
          ]),
        ),
        const SizedBox(height: 16),
      ]);

  /// «باقي 3 أرقام» with a dot per digit
  Widget _left(int left) {
    final typed = TransferPhone.length - left;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 4, top: 8),
      child: Row(children: [
        Directionality(
          textDirection: TextDirection.ltr,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < TransferPhone.length; i++)
              Container(
                width: 7,
                height: 7,
                margin: const EdgeInsets.only(right: 4),
                decoration: BoxDecoration(color: i < typed ? _blue : textColor.withValues(alpha: .15), shape: BoxShape.circle),
              ),
          ]),
        ),
        const SizedBox(width: 6),
        Text(TransferPhone.leftText(left), key: const ValueKey('transfer-left'), style: _t(12.5, weight: FontWeight.w700, color: textColor.withValues(alpha: .6))),
      ]),
    );
  }

  Widget _matches(List<TransferContact> list) => Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        decoration: BoxDecoration(color: _blue.withValues(alpha: .05), borderRadius: BorderRadius.circular(18), border: Border.all(color: _blue.withValues(alpha: .14))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('يطابق اللي حوّلتلهم', style: _t(12.5, weight: FontWeight.w800, color: _blueDark)),
          for (final c in list)
            Row(children: [
              _contactAvatar(c, 16),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(13.5, weight: FontWeight.w800)),
                  Text(c.phone, textDirection: TextDirection.ltr, style: GoogleFonts.notoSans(fontSize: 12, fontWeight: FontWeight.w600, color: textColor.withValues(alpha: .55))),
                ]),
              ),
              TextButton(
                key: ValueKey('transfer-pick-${c.phone}'),
                onPressed: () => _fill(c),
                child: Text('اختاره', style: _t(13, weight: FontWeight.w800, color: _blue)),
              ),
            ]),
        ]),
      );

  Widget _note(String text) => Container(
        key: const ValueKey('transfer-limit'),
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(color: _blue.withValues(alpha: .06), borderRadius: BorderRadius.circular(16)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.info_outline_rounded, size: 18, color: _blueDark),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: _t(13, weight: FontWeight.w700, color: _blueDark, height: 1.5))),
        ]),
      );

  /// the receiver once the number is complete: who, and the star
  Widget _receiverCard(TransferAccount a) {
    final fav = _book?.isFavourite(a.phone, a.role) ?? false;
    return Container(
      key: const ValueKey('transfer-receiver'),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 12),
      decoration: _cardBox,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: _receiver(a)),
          IconButton(
            key: const ValueKey('transfer-star'),
            tooltip: fav ? 'شيله من المفضلين' : 'حطه في المفضلين',
            onPressed: _book == null ? null : () => _star(a),
            icon: Icon(fav ? Icons.star_rounded : Icons.star_outline_rounded, color: fav ? _gold : textColor.withValues(alpha: .45), size: 28),
          ),
        ]),
        if (!fav) Padding(padding: const EdgeInsetsDirectional.only(start: 2, top: 4), child: Text('حطه في المفضلين بالنجمة', style: _t(12, weight: FontWeight.w600, color: textColor.withValues(alpha: .5)))),
        if (_accounts.length > 1)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(onPressed: () => setState(() => _to = null), child: Text('بدّل الحساب', style: _t(13, weight: FontWeight.w800, color: _blue))),
          ),
      ]),
    );
  }

  Widget _twoAccounts() => Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(14),
        decoration: _cardBox,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('الرقم هذا عليه حسابين. اختار منو تبي تحوّله:', style: _t(14.5, weight: FontWeight.w800, height: 1.5)),
          const SizedBox(height: 10),
          Row(children: [
            for (final a in _accounts) ...[
              if (a != _accounts.first) const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  key: ValueKey('transfer-account-${a.role}'),
                  onPressed: () => setState(() {
                    _to = a;
                    _error = null;
                  }),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _blue,
                    side: BorderSide(color: _blue.withValues(alpha: .5), width: 1.4),
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  child: Text(a.isCaptain ? 'حساب الكابتن' : 'حساب الزبون', maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(14.5, weight: FontWeight.w800, color: _blue)),
                ),
              ),
            ],
          ]),
        ]),
      );

  List<Widget> _formStep(TransferState s) {
    final amount = _typedAmount;
    final b = _book;
    final recents = b?.recents(s.lines) ?? const <TransferContact>[];
    final left = TransferPhone.left(_phone.text);
    final matches = left == null || b == null ? const <TransferContact>[] : b.matching(_phone.text, recents);
    return [
      if (b != null && b.favourites.isNotEmpty) _favourites(b),
      if (recents.isNotEmpty) _recents(recents),
      _label(s.toRiders ? 'رقم الكابتن أو الزبون' : 'رقم الكابتن'),
      Directionality(
        textDirection: TextDirection.ltr,
        child: TextField(
          key: const ValueKey('transfer-phone'),
          controller: _phone,
          focusNode: _phoneFocus,
          keyboardType: TextInputType.phone,
          textDirection: TextDirection.ltr,
          textInputAction: TextInputAction.next,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩۰-۹+ ]')),
            LengthLimitingTextInputFormatter(16),
          ],
          onChanged: _phoneChanged,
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
                _phone.text = phone;
                _phoneChanged(phone);
              },
            ),
          ),
        ),
      ),
      if (left != null) _left(left),
      if (matches.isNotEmpty) _matches(matches),
      if (_limitNote != null) _note(_limitNote!),
      if (_looking)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Shimmer(child: SkeletonCard(key: const ValueKey('transfer-looking'), height: 92, color: _card, dark: isDarkTheme)),
        ),
      if (!_looking && _lookupError != null) _errorBox(_lookupError!),
      if (!_looking && _to != null) _receiverCard(_to!),
      if (!_looking && _to == null && _accounts.length > 1) _twoAccounts(),
      const SizedBox(height: 18),
      _label('كم تبي تحوّل؟'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final q in TransferPage.quick)
          ChoiceChip(
            key: ValueKey('transfer-quick-$q'),
            label: Text('$q', style: _t(14, weight: FontWeight.w800, color: amount == q ? Colors.white : textColor)),
            selected: amount == q,
            showCheckmark: false,
            selectedColor: _blue,
            backgroundColor: textColor.withValues(alpha: .05),
            side: BorderSide.none,
            shape: const StadiumBorder(),
            onSelected: (_) => setState(() {
              _amount.text = '$q';
              _error = null;
            }),
          ),
      ]),
      const SizedBox(height: 10),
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
      _hint(Icons.info_outline_rounded, 'تقدر تحوّل لين ${TransferMoney.format(s.sendable)} اليوم · ${TransferMoney.countLeft(s.countLeft)}'),
      if (s.gift > 0) _hint(Icons.card_giftcard_rounded, 'فلوس الهدايا والعروض (${TransferMoney.format(s.gift)}) ما تتحولش'),
      if (_to != null) _hint(Icons.lock_outline_rounded, 'اتأكد من الاسم قبل ما تحوّل: الفلوس توصل لمحفظته على طول.'),
    ];
  }

  /// the button, and right above it what stops it (his last send's error, or a rule the amount breaks)
  Widget _formButton(TransferState s) {
    final to = _to;
    final amount = _typedAmount;
    final refusal = amount == null || amount <= 0 ? null : s.refusal(amount);
    final problem = _error ?? refusal;
    final Widget button;
    if (to != null) {
      final ready = amount != null && amount > 0 && refusal == null;
      button = _primary(ready ? sendLabel(amount, to.firstName) : 'حوّل ${toWord(to.firstName)}', ready ? _send : null);
    } else if (_canContinue && !_looking) {
      button = _primary('كمّل', _continue);
    } else {
      button = _primary('حوّل', null);
    }
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (problem != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: _errorBox(problem)),
      button,
    ]);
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
        const SizedBox(height: 12),
        if (_loadError == null)
          const SkeletonList(count: 4, itemHeight: 64, leading: true, shrinkWrap: true, padding: EdgeInsets.zero)
        else
          Center(
            child: Column(children: [
              const SizedBox(height: 100),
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
    } else if (_step == _Step.receipt) {
      body = _receiptStep();
      bottom = _primary('تمام', () => Navigator.of(context).pop(true), color: _green);
    } else {
      body = _formStep(s);
      bottom = _formButton(s);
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
