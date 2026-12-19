import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../functions/functions.dart' show chatid, isnewchat, sendadminMessage;
import '../functions/tr.dart';
import '../pages/NavigatorPages/adminchatpage.dart';
import '../pages/NavigatorPages/walletpage.dart';
import 'jibli_api.dart';
import 'jibli_models.dart';
import 'jibli_order_page.dart';
import 'jibli_ui.dart';
import '../widgets/cancel_sheet.dart';
import '../widgets/voice/voice_recorder_sheet.dart';

/// What several «جيب لي» screens do the same way: the wallet, support, the one-tap retry, a short line.
class JibliActions {
  JibliActions._();

  static String newKey() => const Uuid().v4();

  /// tests open something else than the real pages
  static Future<void> Function(BuildContext context) openWallet = (c) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const WalletPage()));
  static void Function(BuildContext context) openSupportChat = (c) => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const AdminChatPage()));

  static void say(BuildContext context, String text) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(text, textDirection: appRtl ? TextDirection.rtl : TextDirection.ltr),
      ));

  /// «تواصل مع الدعم»: the order goes with him (admins alerted, the order shown over the chat), then the chat opens.
  /// The chat opens even when the server is slow or refuses: he is never left without help. [text] (the problem he
  /// picked and his words) and [voice] go into the chat first; [before] runs just before the chat opens.
  static Future<void> support(BuildContext context, int orderId, {String text = '', VoiceRecording? voice, VoidCallback? before}) async {
    var chat = '';
    try {
      final a = await JibliApi.instance.support('jibli', '$orderId').timeout(const Duration(seconds: 5));
      if (a.ok) chat = '${a.data['chat_id'] ?? ''}';
    } catch (_) {}
    if (text.trim().isNotEmpty) {
      try {
        await sendWords(chat, text.trim()).timeout(const Duration(seconds: 6));
      } catch (_) {}
    }
    if (voice != null) unawaited(CancelVoice.upload(chat, voice));
    before?.call();
    if (context.mounted) openSupportChat(context);
  }

  /// his words into the support chat (the chat the order was attached to)
  static Future<void> Function(String chatId, String text) sendWords = (chat, text) async {
    if (chat.isNotEmpty) {
      chatid = chat;
      isnewchat = 0;
    }
    await sendadminMessage(text);
  };

  /// «جرّب تاني»: the saved basket of an order that found no captain, booked again (a new order)
  static Future<bool> retry(BuildContext context, int orderId, {String currency = 'LYD', String? key}) async {
    final a = await JibliApi.instance.retry(orderId, key ?? newKey());
    if (!context.mounted) return false;
    if (!a.ok) {
      if (a.code == 'low_balance') {
        await JibliShortSheet.show(context, answer: a, currency: currency);
      } else {
        say(context, a.message);
      }
      return false;
    }
    final order = JibliOrder.of(a.data);
    if (order.droppedItems.isNotEmpty) {
      say(context, tr('شلنا من السلة: ${order.droppedItems.join('، ')} (ما عادوش في المحل).', 'Removed from the basket: ${order.droppedItems.join(', ')} (no longer in the store).'));
    }
    await JibliOrderPage.open(context, order.id, first: order, fresh: true);
    return true;
  }
}

/// «رصيدك ما يكفيش»: what the order needs, what the wallet has, then «اشحن محفظتك» or «نقّص السلة»
class JibliShortSheet extends StatelessWidget {
  const JibliShortSheet({super.key, required this.need, required this.balance, required this.currency, this.reduce = true, this.title, this.line, this.reduceText});

  final num need;
  final num balance;
  final String currency;
  final bool reduce;

  /// «زيد حاجة»: «رصيدك ما يكفيش للزيادة», its own sentence and «نقّص»
  final String? title;
  final String? line;
  final String? reduceText;

  /// true: he chose «نقّص السلة»
  static Future<bool> show(BuildContext context,
      {required JibliAnswer answer, String currency = 'LYD', bool reduce = true, String? title, String? line, String? reduceText}) async {
    final d = answer.data;
    final need = jbNum(d['hold']) ?? 0;
    final balance = jbNum(d['balance']) ?? 0;
    final cur = jbStr(d['currency']).isEmpty ? currency : jbStr(d['currency']);
    final r = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => JibliShortSheet(need: need, balance: balance, currency: cur, reduce: reduce, title: title, line: line, reduceText: reduceText),
    );
    if (r == 'topup' && context.mounted) await JibliActions.openWallet(context);
    return r == 'reduce';
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: appRtl ? TextDirection.rtl : TextDirection.ltr,
        child: Container(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 18 + MediaQuery.of(context).padding.bottom),
          decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(child: Container(width: 42, height: 5, decoration: BoxDecoration(color: const Color(0xffD8DEE8), borderRadius: BorderRadius.circular(3)))),
            const SizedBox(height: 12),
            Row(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: Jb.redBg, borderRadius: BorderRadius.circular(14)),
                child: const Icon(Icons.account_balance_wallet_rounded, color: Jb.red, size: 24),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title ?? tr('رصيدك ما يكفيش', 'Your balance is not enough'), style: Jb.t(16, w: FontWeight.w900)),
                  Text(
                      line ?? (need > 0
                          ? tr('الطلب يحتاج ${Jb.money(need, currency)} وفي محفظتك ${Jb.money(balance, currency)}',
                              'The order needs ${Jb.money(need, currency)} and your wallet has ${Jb.money(balance, currency)}')
                          : tr('اشحن محفظتك وبعدها اطلب.', 'Top up your wallet, then order.')),
                      style: Jb.t(13, c: Jb.sub)),
                ]),
              ),
              IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded, color: Jb.sub)),
            ]),
            const SizedBox(height: 14),
            JbButton(
              key: const ValueKey('jb-topup'),
              text: tr('اشحن محفظتك', 'Top up your wallet'),
              icon: Icons.add_rounded,
              onTap: () => Navigator.of(context).pop('topup'),
            ),
            if (reduce) ...[
              const SizedBox(height: 10),
              JbButton(key: const ValueKey('jb-reduce'), text: reduceText ?? tr('نقّص السلة', 'Make the basket smaller'), style: JbButtonStyle.plain, onTap: () => Navigator.of(context).pop('reduce')),
            ],
            const SizedBox(height: 10),
            Text(tr('تشحن بكرت شحن، بالبطاقة، أو من أقرب موزع كروت.', 'Top up with a recharge card, a bank card, or at the nearest card seller.'),
                textAlign: TextAlign.center, style: Jb.t(12, c: Jb.sub)),
          ]),
        ),
      );
}
