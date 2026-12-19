import 'package:flutter/material.dart';

import '../pages/intercity/intercity_style.dart' show IcStyle;
import '../widgets/glass.dart';
import '../widgets/loading.dart';
import 'jibli_actions.dart';
import 'jibli_api.dart';
import 'jibli_cart.dart';
import 'jibli_item_sheet.dart';
import 'jibli_models.dart';
import 'jibli_ui.dart';

/// The words of «زيد حاجة» (design board D, contract §11), pure so tests read them.
class JibliAddWords {
  const JibliAddWords._();

  static String count(int n) => n == 1 ? 'صنف واحد' : (n == 2 ? 'صنفين' : '$n أصناف');

  /// «زيد صنفين · تقريبًا 19 د.ل»
  static String button(int n, num estimate, String currency) => 'زيد ${count(n)} · تقريبًا ${Jb.money(estimate, currency)}';

  /// «الكاش لين 100 د.ل بضاعة» / «حد الطلب 100 د.ل بضاعة»
  static String limit(JibliOrder o) {
    final cap = o.add?.goodsCap ?? o.money.goodsCap;
    final cur = o.money.currency;
    return o.pay == 'cash' ? 'الكاش لين ${Jb.money(cap, cur)} بضاعة' : 'حد الطلب ${Jb.money(cap, cur)} بضاعة';
  }

  /// «لين ما يوصل الكابتن سالم للمحل» or, before anyone accepted, «قبل ما يقبل كابتن: تدخل للطلب على طول»
  static String until(JibliOrder o) {
    final name = o.captain?.name.trim().split(RegExp(r'\s+')).first ?? '';
    if (o.status == 'searching' || name.isEmpty) return 'قبل ما يقبل كابتن: تدخل للطلب على طول';
    return 'لين ما يوصل الكابتن $name للمحل';
  }

  static String _pct(JibliAddQuote q) => q.goodsAdded <= 0 ? '20' : (q.reserve / q.goodsAdded * 100).round().toString();

  /// «نحجزوا 22.80 د.ل زيادة (19 + 20%)»
  static String hold(JibliAddQuote q) => 'نحجزوا ${Jb.money(q.hold, q.currency)} زيادة (${IcStyle.money(q.goodsAdded)} + ${_pct(q)}%)';

  /// «الزيادة تحتاج 22.80 د.ل (19 + 20%) وعندك 16 د.ل. ناقصك 6.80 د.ل.»
  static String short(JibliAddQuote q) =>
      'الزيادة تحتاج ${Jb.money(q.hold, q.currency)} (${IcStyle.money(q.goodsAdded)} + ${_pct(q)}%) وعندك ${Jb.money(q.balance, q.currency)}. ناقصك ${Jb.money(q.shortBy, q.currency)}.';

  /// above the room: cash says what the goods become, the wallet just asks for less
  static String over(JibliOrder o, num adding) {
    final cur = o.money.currency;
    final room = o.add?.room ?? 0;
    return o.pay == 'cash'
        ? 'بعد الزيادة تولي ${Jb.money(o.money.goodsEstimate + adding, cur)}. نقّص ${Jb.money(adding - room, cur)} باش تكمّل كاش.'
        : 'فوق حد الطلب بـ${Jb.money(adding - room, cur)}. نقّص شوية باش تكمّل.';
  }

  /// a refusal of the server in his words; «الكابتن في المحل» has its own
  static String problem(JibliAnswer a) =>
      a.code == 'at_store' ? 'ما عادش تقدر تزيد: الكابتن في المحل توّا. لو تبي حاجة كلّمه في المحادثة، وهو يزيدها وأنت توافق بلمسة.' : a.message;

  /// «لصيدلية العاصمة», «للرائدة»
  static String to(String place) => place.startsWith('ال') ? 'لل${place.substring(2)}' : 'ل$place';

  static String names(Iterable<JibliAdditionItem> items) => items.map((i) => i.qty > 1 ? '${i.name} ×${i.qty}' : i.name).join('، ');

  /// the card on the order screen for an addition: title, line, tone; null = nothing to show
  static (String, String, JbTone)? card(JibliOrder o, JibliAddition a) {
    final cur = o.money.currency;
    switch (a.status) {
      case 'waiting':
        return ('زدت ${count(a.items.length)} · نستنوا رد المحل', names(a.items), JbTone.blue);
      case 'accepted':
        final missing = a.missing;
        if (missing.isEmpty) {
          return ('المحل وافق', 'المحل أكّد: ${names(a.items)}. الكابتن شاف القائمة الجديدة.', JbTone.green);
        }
        final found = a.found;
        return (
          missing.length == 1 ? 'المحل رفض صنف' : 'المحل رفض ${count(missing.length)}',
          '${names(missing)} مش موجود. شلناه، وما انحسب عليك.${found.isEmpty ? '' : ' ${names(found)} تزاد عادي.'}',
          JbTone.amber,
        );
      case 'refused':
        return (
          'المحل رفض الزيادة',
          'ما عندهمش: ${names(a.items)}.${a.released > 0 ? ' رجعنالك ${Jb.money(a.released, cur)}.' : ''}',
          JbTone.red,
        );
      case 'unanswered':
        return ('المحل ما ردّش', 'زدناها للقائمة، والكابتن يشوف بروحه في المحل. اللي ما يلقاهش ما تدفعهش.', JbTone.amber);
      case 'direct':
        return ('زدناها للطلب', names(a.items), JbTone.green);
    }
    return null;
  }
}

/// «زيد من ماركت النصر»: the same store's list (or lines he writes), the room left on top, then «طلبك بعد الزيادة».
/// Pops the order as the server sent it back once the addition went.
class JibliAddPage extends StatefulWidget {
  const JibliAddPage({super.key, required this.order});

  final JibliOrder order;

  static Future<JibliOrder?> open(BuildContext context, JibliOrder o) =>
      Navigator.of(context).push<JibliOrder>(MaterialPageRoute(builder: (_) => JibliAddPage(order: o)));

  @override
  State<JibliAddPage> createState() => _JibliAddPageState();
}

class _JibliAddPageState extends State<JibliAddPage> {
  JibliOrder get o => widget.order;
  late final JibliRules _rules = JibliHomeCache.notifier.value?.rules ?? const JibliRules();
  late final JibliCart _cart = JibliCart(mode: o.mode, rules: _rules);
  JibliCatalog? _catalog;
  String? _error;
  String _query = '';
  bool _busy = false;
  String? _problem;

  String get _cur => o.money.currency;
  bool get _storeMode => o.mode != 'near' && o.storeId != null;
  num? get _room => o.add?.room;
  int get _linesLeft => o.add?.linesLeft ?? 10;
  bool get _over => _room != null && _cart.estimate > _room!;
  bool get _tooMany => _cart.count > _linesLeft;

  @override
  void initState() {
    super.initState();
    _cart.addListener(_changed);
    if (_storeMode) _load();
  }

  @override
  void dispose() {
    _cart.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() => _problem = null);
  }

  Future<void> _load() async {
    setState(() => _error = null);
    final a = await JibliApi.instance.store(o.storeId!);
    if (!mounted) return;
    setState(() => a.ok ? _catalog = JibliCatalog.of(a.data) : _error = a.message);
  }

  List<JibliProduct> get _items {
    final q = _query.trim();
    return [
      for (final p in _catalog?.items ?? const <JibliProduct>[])
        if (q.isEmpty || p.name.contains(q)) p
    ];
  }

  Future<void> _free([JibliLine? line]) async {
    if (line == null && _cart.count >= _linesLeft) return JibliActions.say(context, 'وصلت لحد الزيادة ($_linesLeft أصناف).');
    final l = await JibliItemSheet.show(context, mode: o.mode, rules: _rules, currency: _cur, line: line);
    if (l == null || !mounted) return;
    line == null ? _cart.addLine(l) : _cart.replaceLine(line, l);
  }

  Future<void> _quote() async {
    if (_busy || _cart.isEmpty) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    final r = await JibliApi.instance.additionQuote(o.id, _cart.items());
    if (!mounted) return;
    setState(() => _busy = false);
    if (!r.ok) return setState(() => _problem = JibliAddWords.problem(r));
    final q = JibliAddQuote.of(r.data);
    if (q.shortBy > 0) {
      await JibliShortSheet.show(context, answer: r, currency: _cur, title: 'رصيدك ما يكفيش للزيادة', line: JibliAddWords.short(q), reduceText: 'نقّص');
      return;
    }
    final sent = await JibliAddSummary.show(context, order: o, lines: List.of(_cart.lines), items: _cart.items(), quote: q, offList: _rules.offListPrice);
    if (!mounted) return;
    if (sent is JibliOrder) return Navigator.of(context).pop(sent);
    // the wallet moved between the summary and the tap: the server said low_balance
    if (sent is JibliAnswer) {
      final d = sent.data;
      final s = JibliAddQuote(
          goodsAdded: q.goodsAdded,
          reserve: q.reserve,
          hold: jbNum(d['hold']) ?? q.hold,
          balance: jbNum0(d['balance']),
          shortBy: jbNum0(d['short_by']),
          currency: _cur);
      await JibliShortSheet.show(context, answer: sent, currency: _cur, title: 'رصيدك ما يكفيش للزيادة', line: JibliAddWords.short(s), reduceText: 'نقّص');
    }
  }

  Widget _limit() => Container(
        key: const ValueKey('jb-add-limit'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: Jb.blueBg, borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          Expanded(child: Text(JibliAddWords.limit(o), style: Jb.t(13, w: FontWeight.w800, c: Jb.navy2))),
          if (_room != null)
            Text(
              'باقيلك ${Jb.money((_room! - _cart.estimate).clamp(0, _room!), _cur)}',
              key: const ValueKey('jb-add-room'),
              style: Jb.t(13, w: FontWeight.w900, c: _over ? Jb.red : Jb.blue),
            ),
        ]),
      );

  Widget _product(JibliProduct p) {
    final q = _cart.qtyOf(p);
    return Container(
      key: ValueKey('jb-add-product-${p.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
          color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: q > 0 ? Jb.blue : Jb.line, width: q > 0 ? 1.5 : 1)),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: Jb.t(14, w: FontWeight.w800)),
            Text(Jb.money(p.price, _cur), style: Jb.t(13, w: FontWeight.w900, c: Jb.blue)),
          ]),
        ),
        if (q == 0)
          TextButton.icon(
            key: ValueKey('jb-add-plus-${p.id}'),
            onPressed: () => _cart.count >= _linesLeft ? JibliActions.say(context, 'وصلت لحد الزيادة ($_linesLeft أصناف).') : _cart.add(p),
            style: TextButton.styleFrom(foregroundColor: Jb.blue, backgroundColor: Jb.blueBg, shape: const StadiumBorder()),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text('زيد', style: Jb.t(13.5, w: FontWeight.w900, c: Jb.blue)),
          )
        else
          Container(
            decoration: BoxDecoration(color: Jb.blueBg, borderRadius: BorderRadius.circular(999)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                  key: ValueKey('jb-add-more-${p.id}'),
                  onPressed: () => _cart.add(p),
                  icon: const Icon(Icons.add_rounded, color: Jb.blue, size: 18),
                  tooltip: 'زيد واحد'),
              Text('$q', key: ValueKey('jb-add-qty-${p.id}'), style: Jb.t(15, w: FontWeight.w900, c: Jb.blue)),
              IconButton(
                  key: ValueKey('jb-add-less-${p.id}'),
                  onPressed: () => _cart.remove(p),
                  icon: const Icon(Icons.remove_rounded, color: Jb.blue, size: 18),
                  tooltip: 'نقّص واحد'),
            ]),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = o.placeName;
    final children = <Widget>[
      _limit(),
      const SizedBox(height: 12),
      if (_storeMode) ...[
        TextField(
          key: const ValueKey('jb-add-search'),
          onChanged: (v) => setState(() => _query = v),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'دوّر في $store',
            prefixIcon: const Icon(Icons.search_rounded, color: Jb.sub),
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.symmetric(vertical: 10),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Jb.line)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Jb.line)),
          ),
        ),
        const SizedBox(height: 10),
        if (_catalog == null && _error == null)
          const SkeletonList(count: 4, itemHeight: 64, leading: false, padding: EdgeInsets.zero, shrinkWrap: true)
        else if (_error != null)
          JbNote(_error!, kind: JbNoteKind.error)
        else
          for (final p in _items) _product(p),
      ],
      for (final l in _cart.lines.where((l) => l.free))
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: JibliFreeLineTile(
              line: l, offList: _rules.offListPrice, currency: _cur, storeMode: false, onEdit: () => _free(l), onRemove: () => _cart.removeLine(l)),
        ),
      InkWell(
        key: const ValueKey('jb-add-free'),
        onTap: _free,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: Jb.line, width: 1.5)),
          child: Row(children: [
            const Icon(Icons.add_photo_alternate_rounded, color: Jb.blue),
            const SizedBox(width: 10),
            Expanded(
                child: Text(_storeMode ? 'حاجة مش في القائمة؟ اكتبها وصوّرها' : 'اكتب شن تبي تزيد وصوّره', style: Jb.t(13.5, w: FontWeight.w800, c: Jb.blue))),
          ]),
        ),
      ),
      if (_over) ...[
        const SizedBox(height: 10),
        JbNote(JibliAddWords.over(o, _cart.estimate), key: const ValueKey('jb-add-over'), kind: JbNoteKind.warn),
      ],
      if (_tooMany) ...[const SizedBox(height: 10), JbNote('تقدر تزيد لين $_linesLeft أصناف بس.', kind: JbNoteKind.warn)],
      if (_problem != null) ...[const SizedBox(height: 10), JbNote(_problem!, kind: JbNoteKind.error, icon: Icons.error_outline_rounded)],
    ];
    return JbPage(
      title: 'زيد من $store',
      subtitle: JibliAddWords.until(o),
      body: ListView(padding: const EdgeInsets.fromLTRB(14, 12, 14, 20), children: children),
      bottom: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
        child: JbButton(
          key: const ValueKey('jb-add-next'),
          text: _cart.isEmpty ? 'اختار شن تزيد' : JibliAddWords.button(_cart.count, _cart.estimate, _cur),
          busy: _busy,
          onTap: _cart.isEmpty || _over || _tooMany ? null : _quote,
        ),
      ),
    );
  }
}

/// «طلبك بعد الزيادة»: what he ordered, what he adds now, the goods, the fare that does not change, and what he pays
/// or what is held; then «ابعت الزيادة للمحل» (or «زيدها للطلب» when no store is asked).
class JibliAddSummary extends StatefulWidget {
  const JibliAddSummary({super.key, required this.order, required this.lines, required this.items, required this.quote, required this.offList});

  final JibliOrder order;
  final List<JibliLine> lines;
  final List<Map<String, Object?>> items;
  final JibliAddQuote quote;
  final num offList;

  /// the order as the server sent it back, the low_balance answer, or null («رجوع»)
  static Future<Object?> show(BuildContext context,
          {required JibliOrder order,
          required List<JibliLine> lines,
          required List<Map<String, Object?>> items,
          required JibliAddQuote quote,
          required num offList}) =>
      showModalBottomSheet<Object>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => JibliAddSummary(order: order, lines: lines, items: items, quote: quote, offList: offList),
      );

  @override
  State<JibliAddSummary> createState() => _JibliAddSummaryState();
}

class _JibliAddSummaryState extends State<JibliAddSummary> {
  // one key for this addition: a retry after no answer is the same addition
  final String _key = JibliActions.newKey();
  bool _busy = false;
  String? _error;

  JibliAddQuote get q => widget.quote;
  String get _cur => q.currency;

  Future<void> _send() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = await JibliApi.instance.addition(widget.order.id, widget.items, _key);
    if (!mounted) return;
    setState(() => _busy = false);
    if (r.ok) return Navigator.of(context).pop(JibliOrder.of(r.data));
    if (r.code == 'low_balance') return Navigator.of(context).pop(r);
    setState(() => _error = JibliAddWords.problem(r));
  }

  Widget _row(String name, num amount, {bool added = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          if (added) const Padding(padding: EdgeInsetsDirectional.only(end: 4), child: Icon(Icons.add_rounded, size: 15, color: Jb.blue)),
          Expanded(
              child: Text(name,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: Jb.t(13.5, w: added ? FontWeight.w800 : FontWeight.w600, c: added ? Jb.ink : Jb.sub))),
          Text(IcStyle.money(amount), style: Jb.t(13.5, w: FontWeight.w800, c: added ? Jb.ink : Jb.sub)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    final store = o.placeName;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: GlassSheetFrame(
        child: Column(key: const ValueKey('jb-add-summary'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('طلبك بعد الزيادة', style: Jb.t(19, w: FontWeight.w900)),
          const SizedBox(height: 10),
          Flexible(
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('اللي طلبته', style: Jb.t(12.5, w: FontWeight.w800, c: Jb.sub)),
                for (final i in o.counted) _row(i.qty > 1 ? '${i.name} ×${i.qty}' : i.name, i.estimate),
                const SizedBox(height: 8),
                Text('زدت توّا', style: Jb.t(12.5, w: FontWeight.w800, c: Jb.blue)),
                for (final l in widget.lines) _row(l.qty > 1 ? '${l.name} ×${l.qty}' : l.name, l.unit(widget.offList) * l.qty, added: true),
                const Divider(height: 18),
                JbKv('البضاعة تقريبًا', Jb.money(q.goodsAfter, _cur)),
                JbKv('توصيل وخدمة (ما تتبدّلش)', Jb.money(q.fare, _cur)),
                if (q.isCash && q.toPay != null)
                  JbKv('تدفع كاش عند الباب (تقريبًا)', Jb.money(q.toPay!, _cur), total: true, valueKey: const ValueKey('jb-add-to-pay'))
                else if (q.hold > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(JibliAddWords.hold(q), key: const ValueKey('jb-add-hold'), style: Jb.t(13.5, w: FontWeight.w900, c: Jb.navy2)),
                  ),
                const SizedBox(height: 10),
                JbNote(
                  q.waitStore
                      ? 'نبعتوها ${JibliAddWords.to(store)} تأكّد إنها موجودة. الرد في ${q.answerMinutes} دقايق، والكابتن يشوفها على طول.'
                      : (o.status == 'searching' ? 'تدخل للطلب على طول، والطلب يكمّل البحث بالمجموع الجديد.' : 'تدخل للطلب على طول، والكابتن يشوفها.'),
                  icon: Icons.info_outline_rounded,
                ),
                if (_error != null) ...[const SizedBox(height: 10), JbNote(_error!, kind: JbNoteKind.error, icon: Icons.error_outline_rounded)],
              ]),
            ),
          ),
          const SizedBox(height: 12),
          JbButton(key: const ValueKey('jb-add-send'), text: q.waitStore ? 'ابعت الزيادة للمحل' : 'زيدها للطلب', busy: _busy, onTap: _send),
          const SizedBox(height: 6),
          JbButton(key: const ValueKey('jb-add-back'), text: 'رجوع', style: JbButtonStyle.plain, onTap: _busy ? null : () => Navigator.of(context).pop()),
        ]),
      ),
    );
  }
}

/// The latest addition on the order screen: the store's 3 minutes, then its answer («تمام» puts it away).
class JibliAdditionCard extends StatelessWidget {
  const JibliAdditionCard({super.key, required this.order, required this.addition, required this.onDone, this.onChat, this.left});

  final JibliOrder order;
  final JibliAddition addition;

  /// the seconds left of the store's answer as the screen counts them (else the server's)
  final int? left;
  final VoidCallback onDone;

  /// «خلّي الكابتن يشوف بديل»: the chat with the captain
  final VoidCallback? onChat;

  /// the answers he already put away (this app session)
  static final Set<int> seen = {};

  /// the addition worth a card: the one waiting, else the last answered and not put away
  static JibliAddition? of(JibliOrder o) {
    if (o.additions.isEmpty) return null;
    final w = o.waitingAddition;
    if (w != null) return w;
    final last = o.additions.last;
    return seen.contains(last.id) || JibliAddWords.card(o, last) == null ? null : last;
  }

  @override
  Widget build(BuildContext context) {
    final a = addition;
    final words = JibliAddWords.card(order, a);
    if (words == null) return const SizedBox.shrink();
    final (title, line, tone) = words;
    final (bg, fg) = JbChip.colors(tone);
    final cur = order.money.currency;
    final total = order.toCollect?.total;
    return Container(
      key: ValueKey('jb-addition-${a.status}'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(18)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (a.waiting) ...[
            CountdownRing(
                key: const ValueKey('jb-addition-clock'), left: left ?? a.secondsLeft, total: (order.add?.answerMinutes ?? 3) * 60, size: 50, color: fg),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: Jb.t(14.5, w: FontWeight.w900, c: fg)),
              const SizedBox(height: 2),
              Text(line, style: Jb.t(13, w: FontWeight.w700, c: Jb.ink, h: 1.5)),
            ]),
          ),
        ]),
        if (a.waiting && order.pay == 'cash' && total != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: JbKv('تدفع كاش عند الباب (لو وافق المحل)', 'تقريبًا ${Jb.money(total + a.goods, cur)}', size: 13),
          ),
        if (!a.waiting) ...[
          const SizedBox(height: 8),
          JbButton(key: const ValueKey('jb-addition-ok'), text: 'تمام', height: 42, onTap: onDone),
          if (a.status == 'accepted' && a.missing.isNotEmpty && onChat != null) ...[
            const SizedBox(height: 6),
            JbButton(key: const ValueKey('jb-addition-chat'), text: 'خلّي الكابتن يشوف بديل', height: 42, style: JbButtonStyle.outline, onTap: onChat),
          ],
        ],
      ]),
    );
  }
}
