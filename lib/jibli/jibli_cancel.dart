import 'dart:async';

import 'package:flutter/material.dart';

import '../functions/tr.dart';
import '../widgets/cancel_sheet.dart';
import 'jibli_models.dart';
import 'jibli_ui.dart';

/// «جيب لي»'s two glass sheets (design board B): the free cancel before a captain accepts, and after he accepts
/// the same sheet without a cancel: what the problem is, then support with the order attached.
class JibliCancel {
  JibliCancel._();

  /// what goes to the server when he gives no reason
  static String get noReason => tr('الزبون لغى قبل ما يقبل كابتن', 'Rider cancelled before acceptance');

  /// the reasons of a cancel before acceptance (optional: the cancel is free); «نبي نزيد حاجات» only where the
  /// order can still take items
  static List<CancelReason> reasons({bool canAdd = false}) => [
        CancelReason(id: 'slow', text: tr('طوّل البحث', 'The search took long')),
        CancelReason(id: 'mind', text: tr('غيّرت رأيي', 'I changed my mind')),
        CancelReason(id: 'place', text: tr('حطيت المكان غلط', 'I set the wrong place')),
        if (canAdd) CancelReason(id: addKey, text: tr('نبي نزيد حاجات', 'I want to add things')),
        CancelReason(id: 'elsewhere', text: tr('لقيتها في مكان ثاني', 'I found it elsewhere')),
      ];

  static const addKey = 'add';

  /// the problems after a captain accepted
  static List<CancelReason> get problems => [
        CancelReason(id: 'late', text: tr('الكابتن طوّل', 'The captain is late')),
        CancelReason(id: 'address', text: tr('نبي نبدّل العنوان', 'I want to change the address')),
        CancelReason(id: 'basket', text: tr('غلطت في السلة', 'I made a mistake in the basket')),
      ];

  /// the words of the cancel for the server: his reason, else [noReason]
  static String reasonFor(CancelChoice c) => c.text.trim().isEmpty ? noReason : c.text.trim();

  /// what support reads first: «الكابتن طوّل · زيد كلمتين…»
  static String supportText(CancelChoice c, {required String typed}) =>
      [if (c.reasonId != CancelReason.otherKey) c.text, typed.trim()].where((s) => s.trim().isNotEmpty).toSet().join(' · ');

  /// the free cancel before acceptance. [onCancel] sends it (the sheet closes when it went through);
  /// [onAdd] opens «زيد حاجة» when he picked «نبي نزيد حاجات».
  static Future<void> ask(BuildContext context, JibliOrder o, {required Future<bool> Function(CancelChoice c) onCancel, VoidCallback? onAdd}) {
    final money = o.isCash
        ? tr('كاش: ما انحجز شي من محفظتك.', 'Cash: nothing was held from your wallet.')
        : tr('وترجعلك ${Jb.money(o.money.held, o.money.currency)} كاملة للمحفظة على طول.', 'and ${Jb.money(o.money.held, o.money.currency)} comes back to your wallet at once.');
    return CancelSheet.show<void>(
      context,
      (sheet) => CancelSheetBody(
        key: const ValueKey('jb-cancel-sheet'),
        title: tr('تبي تلغي الطلب؟', 'Cancel the order?'),
        free: true,
        freeLine: tr('ما قبلهش حتى كابتن توّا. $money', 'No captain took it yet. $money'),
        reasons: reasons(canAdd: onAdd != null),
        extraFor: onAdd == null
            ? null
            : (id) => id != addKey
                ? null
                : _AddInstead(
                    onAdd: () {
                      Navigator.of(sheet).pop();
                      onAdd();
                    },
                  ),
        actions: [
          CancelAction(tr('خلّي الطلب', 'Keep the order'), (_) => Navigator.of(sheet).pop(), key: const ValueKey('jb-cancel-keep')),
          CancelAction(tr('ألغيه', 'Cancel it'), (c) async {
            if (await onCancel(c) && sheet.mounted) Navigator.of(sheet).pop();
          }, kind: CancelActionKind.danger, key: const ValueKey('jb-cancel-yes')),
        ],
      ),
    );
  }

  /// after acceptance: no cancel; the problem goes to support with the order, or he calls the captain
  static Future<void> support(BuildContext context, JibliOrder o,
      {required Future<void> Function(String text, CancelChoice c) onSupport, required VoidCallback onCall}) {
    final name = o.captain?.name ?? '';
    final where = switch (o.status) {
      'shopping' => tr('هو في المحل يجمع القائمة', 'He is in the store collecting the list'),
      'to_rider' => tr('هو جاي لعندك بأغراضك', 'He is bringing your things'),
      _ => tr('هو في الطريق للمحل', 'He is on the way to the store'),
    };
    final typed = TextEditingController();
    return CancelSheet.show<void>(
      context,
      (sheet) => StatefulBuilder(
        builder: (c, set) => CancelSheetBody(
          key: const ValueKey('jb-support-sheet'),
          title: tr('الكابتن $name قبل طلبك', 'Captain $name accepted your order'),
          line: tr('$where، فالإلغاء توّا عن طريق الدعم بس.', '$where, so cancelling now goes through support only.'),
          question: tr('شن المشكلة؟', 'What is the problem?'),
          otherHint: tr('زيد كلمتين للدعم…', 'A few words for support…'),
          reasons: problems,
          onTyped: (v) => typed.text = v,
          footer: Text(
            tr('الدعم يشوف طلبك على طول: «طلب ${o.id} · ${o.statusLabel.isEmpty ? where : o.statusLabel}».',
                'Support sees your order at once: «Order ${o.id} · ${o.statusLabel.isEmpty ? where : o.statusLabel}».'),
            textAlign: TextAlign.center,
            style: Jb.t(12, c: Jb.sub),
          ),
          actions: [
            CancelAction(tr('تواصل مع الدعم', 'Contact support'), (ch) async {
              await onSupport(supportText(ch, typed: typed.text), ch);
            }, icon: Icons.support_agent_rounded, key: const ValueKey('jb-support-send')),
            if (name.isNotEmpty)
              CancelAction(tr('كلّم الكابتن $name', 'Call captain $name'), (_) {
                Navigator.of(sheet).pop();
                onCall();
              }, kind: CancelActionKind.outline, icon: Icons.call_rounded, key: const ValueKey('jb-support-call')),
          ],
        ),
      ),
    ).whenComplete(typed.dispose);
  }
}

/// «نبي نزيد حاجات»: no need to cancel, the order can take more from the same store
class _AddInstead extends StatelessWidget {
  const _AddInstead({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Container(
        key: const ValueKey('jb-add-instead'),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Jb.blueBg, borderRadius: BorderRadius.circular(18)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr('ما تحتاجش تلغي', 'No need to cancel'), style: Jb.t(15.5, w: FontWeight.w900)),
          Text(tr('تقدر تزيد حاجات للطلب وهو ماشي، من نفس المحل.', 'You can add things to the order on its way, from the same store.'), style: Jb.t(13, c: Jb.sub)),
          const SizedBox(height: 10),
          JbButton(key: const ValueKey('jb-add-from-cancel'), text: tr('زيد حاجة', 'Add something'), icon: Icons.add_rounded, onTap: onAdd),
        ]),
      );
}
