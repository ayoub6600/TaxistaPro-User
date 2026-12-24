import 'package:flutter/material.dart';

import '../functions/tr.dart';
import 'jibli_cart.dart';
import 'jibli_models.dart';
import 'jibli_ui.dart';

/// «ثمن الأغراض» of «أي محل قريب» (owner 2026-12-24): the captain pays from his pocket up to the limit; dearer goods
/// are the rider's with the store, «مدفوعة» already or «نحوّل للمحل» when the captain is there. Nothing is shown
/// while the server has the choice off.
class JibliGoodsChoice extends StatelessWidget {
  const JibliGoodsChoice({super.key, required this.cart, required this.currency, this.onChanged});

  final JibliCart cart;
  final String currency;

  /// after the cart took the choice
  final VoidCallback? onChanged;

  void _pick(String? by) {
    if (cart.goodsBy == by) return;
    cart.setGoodsBy(by);
    onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    if (!cart.mayPayStore) return const SizedBox.shrink();
    final limit = Jb.money(cart.rules.goodsCap, currency);
    final dear = cart.dear;
    return JbCard(
      key: const ValueKey('jb-goods-by'),
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 7),
      border: dear && cart.goodsBy == null ? Border.all(color: Jb.blue, width: 1.6) : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('ثمن الأغراض، من يدفعه للمحل؟', 'Who pays the shop for the goods?'), style: Jb.t(14.5, w: FontWeight.w900)),
        if (dear)
          Text(tr('الأغراض فوق $limit، اختار وحدة من الاثنين.', 'The goods are above $limit: choose one of the two.'), key: const ValueKey('jb-goods-dear'), style: Jb.t(12, w: FontWeight.w700, c: Jb.blue)),
        const SizedBox(height: 4),
        JbRadioRow(
          key: const ValueKey('jb-goods-captain'),
          icon: Icons.payments_rounded,
          title: tr('الكابتن يدفع', 'The captain pays'),
          sub: tr('لين $limit، وتحاسبه أنت', 'Up to $limit, and you pay him back'),
          on: cart.goodsBy == null && !dear,
          onTap: dear ? null : () => _pick(null),
        ),
        JbRadioRow(
          key: const ValueKey('jb-goods-paid'),
          icon: Icons.check_circle_rounded,
          title: tr('مدفوعة', 'Already paid'),
          sub: tr('دفعت للمحل خلاص، الكابتن ياخذها بس', 'You paid the shop, the captain only picks it up'),
          on: cart.goodsBy == 'paid',
          onTap: () => _pick('paid'),
        ),
        JbRadioRow(
          key: const ValueKey('jb-goods-transfer'),
          icon: Icons.account_balance_wallet_rounded,
          title: tr('نحوّل للمحل لما الكابتن يوصله', 'I transfer when the captain gets there'),
          sub: tr('نقولولك أول ما يوصل، وتحوّل للمحل', 'We tell you once he arrives, then you transfer'),
          on: cart.goodsBy == 'transfer',
          onTap: () => _pick('transfer'),
        ),
      ]),
    );
  }
}

/// one choice of a card: the icon, two lines, a drawn radio (a patch cannot add icons)
class JbRadioRow extends StatelessWidget {
  const JbRadioRow({super.key, required this.icon, required this.title, required this.sub, required this.on, required this.onTap});

  final IconData icon;
  final String title;
  final String sub;
  final bool on;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final off = onTap == null;
    return Semantics(
      selected: on,
      button: true,
      enabled: !off,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(children: [
            Icon(icon, size: 22, color: off ? Jb.grey : (on ? Jb.blue : Jb.sub)),
            const SizedBox(width: 9),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: Jb.t(13.5, w: FontWeight.w900, c: off ? Jb.grey : Jb.ink)),
                Text(sub, style: Jb.t(11.5, w: FontWeight.w700, c: off ? Jb.grey : Jb.sub)),
              ]),
            ),
            const SizedBox(width: 8),
            Container(
              width: 20,
              height: 20,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: on ? Jb.blue : (off ? Jb.line : Jb.grey), width: 2)),
              child: on ? const DecoratedBox(decoration: BoxDecoration(color: Jb.blue, shape: BoxShape.circle)) : null,
            ),
          ]),
        ),
      ),
    );
  }
}

/// On the order: what became of the goods' price, and «حوّلت للمحل ✓» while the captain waits for it
class JibliGoodsByCard extends StatelessWidget {
  const JibliGoodsByCard({super.key, required this.goods, required this.currency, required this.waiting, this.busy = false, this.onSent});

  final JibliGoodsBy goods;
  final String currency;

  /// the captain is in the store: now is the time
  final bool waiting;
  final bool busy;
  final VoidCallback? onSent;

  @override
  Widget build(BuildContext context) {
    final now = waiting && goods.canSend;
    final done = goods.kind == 'paid' || goods.got;
    final fg = now ? Colors.white : (done ? Jb.green : Jb.blue);
    return Container(
      key: const ValueKey('jb-goods-card'),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: now ? Jb.blue : (done ? Jb.greenBg : Jb.blueBg),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(done ? Icons.check_circle_rounded : Icons.account_balance_wallet_rounded, color: fg, size: 25),
          const SizedBox(width: 9),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(now ? tr('الكابتن في المحل، حوّل توّا', 'The captain is at the shop: transfer now') : goods.label, style: Jb.t(15, w: FontWeight.w900, c: fg)),
              Text(now ? tr('حوّل للمحل، وبعدها اضغط الزر باش الكابتن ياخذ أغراضك', 'Transfer to the shop, then tap the button so the captain takes your things') : goods.line,
                  style: Jb.t(12.5, w: FontWeight.w700, c: now ? Colors.white.withValues(alpha: .9) : Jb.ink)),
            ]),
          ),
          if (goods.amount > 0) ...[const SizedBox(width: 8), Text('~${Jb.money(goods.amount, currency)}', style: Jb.t(13.5, w: FontWeight.w900, c: fg))],
        ]),
        if (goods.canSend && onSent != null) ...[
          const SizedBox(height: 10),
          JbButton(key: const ValueKey('jb-goods-sent'), text: tr('حوّلت للمحل ✓', 'I transferred ✓'), style: JbButtonStyle.outline, height: 46, busy: busy, onTap: onSent),
        ],
      ]),
    );
  }
}
