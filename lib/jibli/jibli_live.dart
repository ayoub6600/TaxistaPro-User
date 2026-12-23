import 'dart:async';

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';

/// The order's realtime nudge (docs/jibli_api.md §6): every change on the server writes
/// `jibli-orders/{order_id}` = {v, status, updated_at}; the open screen re-reads the order on each new `v`.
/// A «جيب لي» push in the foreground pokes the same screen, so a slow socket never leaves it behind.
class JibliLive {
  JibliLive._();

  /// the server's node (tests give their own)
  static Stream<Object?> Function(int orderId) source =
      (id) => FirebaseDatabase.instance.ref('jibli-orders/$id').onValue.map((e) => e.snapshot.value);

  /// the order id of the last «جيب لي» push seen in the foreground
  static final pokes = ValueNotifier<int>(0);
  static int lastPoked = 0;

  /// a push came (notifications.dart): its order is read again by the screen showing it
  static void push(Map data) {
    if ('${data['type'] ?? ''}' != 'jibli' && !'${data['push_type'] ?? ''}'.startsWith('jibli_')) return;
    final id = int.tryParse('${data['order_id'] ?? ''}');
    if (id == null) return;
    lastPoked = id;
    pokes.value++;
  }

  /// the screen showing this order reads it again now
  static void poke(int orderId) {
    lastPoked = orderId;
    pokes.value++;
  }

  /// the version on the node, or null when it is empty or not a map
  static int? versionOf(Object? v) {
    if (v is! Map) return null;
    final n = v['v'];
    return n is num ? n.toInt() : int.tryParse('${n ?? ''}');
  }

  /// calls [onChange] once per new version (never for the one already shown); safe to cancel at any time
  static StreamSubscription<Object?>? watch(int orderId, {required int Function() shown, required VoidCallback onChange}) {
    try {
      return source(orderId).listen((v) {
        final ver = versionOf(v);
        if (ver != null && ver > shown()) onChange();
      }, onError: (_) {});
    } catch (_) {
      return null;
    }
  }
}
