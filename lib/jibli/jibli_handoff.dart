import 'package:flutter/widgets.dart';

import 'jibli_models.dart';
import 'jibli_order_page.dart';

/// A «جيب لي» order is a ride too (the server's `jibli` block on the ride). Every way the app opens the ride screen
/// or the bill (cold start, a push, the home's ride card) lands here instead: the order's own screen, without the
/// ride screen's maps and listeners.
class JibliRide {
  JibliRide._();

  /// the order id when this ride is a «جيب لي» order
  static int? orderOf(Map? ride) {
    final j = ride?['jibli'];
    return j is Map ? jbInt(j['order_id']) : null;
  }
}

/// the state the ride screen and the bill give when the ride is a «جيب لي» order
class JibliHandoff<T extends StatefulWidget> extends State<T> {
  JibliHandoff(this.orderId);

  final int orderId;

  @override
  Widget build(BuildContext context) => JibliOrderPage(orderId: orderId);
}
