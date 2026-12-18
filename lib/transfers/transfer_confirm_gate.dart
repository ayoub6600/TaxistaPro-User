import 'package:flutter/widgets.dart';

/// The last check before money moves, after the rider taps «حوّل … لـ…» on the confirm card.
///
/// Today it lets the transfer through at once: a Shorebird patch cannot add a plugin. A later
/// store build sets [instance] to a fingerprint / Face ID gate (local_auth) without touching the page.
abstract class TransferConfirmGate {
  const TransferConfirmGate();

  static TransferConfirmGate instance = const PassThroughConfirmGate();

  /// true: send the transfer; false: the rider backed out (nothing is sent, the page stays).
  Future<bool> confirm(
    BuildContext context, {
    required double amount,
    required double total,
    required String receiverName,
  });
}

class PassThroughConfirmGate extends TransferConfirmGate {
  const PassThroughConfirmGate();

  @override
  Future<bool> confirm(BuildContext context, {required double amount, required double total, required String receiverName}) async =>
      true;
}
