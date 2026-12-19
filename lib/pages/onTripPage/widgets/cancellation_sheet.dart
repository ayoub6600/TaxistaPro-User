import 'dart:async';

import 'package:flutter/material.dart';

import '../../../functions/tr.dart';
import '../../../widgets/cancel_sheet.dart';
import '../../../widgets/glass.dart';

/// «تبي تلغي المشوار؟» over the ride screen (design board B): the same glass sheet as «جيب لي», with the reasons
/// and prices the server gives for this stage (smart cancel fees: a paid reason shows its price on its chip and
/// on the button). The screen under it keeps the choice and sends the cancel; this only shows it.
class CancellationSheet extends StatelessWidget {
  const CancellationSheet({
    super.key,
    required this.reasons,
    required this.selectedReasonId,
    required this.otherValue,
    required this.copy,
    required this.errorText,
    required this.onReasonSelected,
    required this.onCustomReasonChanged,
    required this.onKeepRide,
    required this.onConfirmCancellation,
    this.free = false,
    this.captainLine,
    this.rideId,
  });

  /// Each entry is one admin-configured cancellation reason as returned by
  /// the backend - must contain at least 'id' and 'reason' (display text).
  /// Never a hardcoded list - always whatever the caller fetched for the
  /// current ride stage (pre- or post-accept).
  final List reasons;
  final String selectedReasonId;
  final String otherValue;
  final Map<String, dynamic> copy;
  final String errorText;
  final ValueChanged<String> onReasonSelected;
  final ValueChanged<String> onCustomReasonChanged;
  final VoidCallback onKeepRide;
  final Future<void> Function() onConfirmCancellation;

  /// nobody accepted yet: «الإلغاء مجاني»
  final bool free;

  /// «الكابتن خالد جاي ليك»
  final String? captainLine;

  /// the ride, for the reason said by voice (it goes to support with the ride)
  final String? rideId;

  String _text(String key) => copy[key]?.toString() ?? '';

  List<CancelReason> get _reasons => [for (final r in reasons) if (r is Map && r['id'] != null) CancelReason.fromServer(r)];

  String get _selected => selectedReasonId == otherValue ? CancelReason.otherKey : selectedReasonId;

  @override
  Widget build(BuildContext context) {
    final list = _reasons;
    CancelReason? chosen;
    for (final r in list) {
      if (r.id == _selected) chosen = r;
    }
    return Positioned.fill(
      child: Material(
        color: const Color(0x660D1A3D),
        child: Column(children: [
          Expanded(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onKeepRide)),
          GlassSheetFrame(
            child: CancelSheetBody(
              key: const ValueKey('ride-cancel-sheet'),
              title: tr('تبي تلغي المشوار؟', 'Cancel the ride?'),
              free: free,
              freeLine: tr('ما قبلهش حتى كابتن توّا.', 'No captain took it yet.'),
              line: free ? null : captainLine,
              reasons: list,
              selected: _selected,
              onSelected: (id) => onReasonSelected(id == CancelReason.otherKey ? otherValue : id),
              onTyped: onCustomReasonChanged,
              otherLabel: copy['text_cancel_other_reason']?.toString(),
              error: errorText,
              notice: (r) => r.recoverable ? _text('text_recovery_cancel_notice') : null,
              actions: [
                CancelAction(tr('خلّي المشوار', 'Keep the ride'), (_) => onKeepRide(), key: const ValueKey('ride-cancel-keep')),
                CancelAction(
                  chosen != null && chosen.paid ? tr('ألغي · ${chosen.feeShort}', 'Cancel · ${chosen.feeShort}') : tr('ألغي المشوار', 'Cancel the ride'),
                  (c) async {
                    await onConfirmCancellation();
                    final id = rideId;
                    if (c.voice != null && id != null && id.isNotEmpty) unawaited(CancelVoice.send('ride', id, c.voice!));
                  },
                  kind: CancelActionKind.danger,
                  key: const ValueKey('ride-cancel-confirm'),
                ),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}
