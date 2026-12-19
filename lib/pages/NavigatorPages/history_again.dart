import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../functions/freight_api.dart';
import '../../functions/functions.dart' show AddressList, ismulitipleride, polyList, userDetails, userRequestData;
import '../../functions/intercity_api.dart';
import '../../functions/parcel_api.dart';
import '../../functions/tow_api.dart';
import '../../history/history_entry.dart';
import '../../jibli/jibli_again.dart';
import '../../jibli/jibli_api.dart';
import '../../jibli/jibli_models.dart';
import '../freight/freight_page.dart';
import '../intercity/intercity_flow.dart';
import '../onTripPage/booking_confirmation.dart';
import '../onTripPage/map_page.dart' show addressList, choosenTransportType;
import '../parcels/parcel_page.dart';
import '../tow/tow_page.dart';

/// What «اطلبه مرة ثانية» opens, filled from the old order (board F answer 23): the same places and the same
/// kind; the price is worked out again there.
class HistoryAgainPlan {
  const HistoryAgainPlan(this.kind, {this.pick, this.drop, this.fill = const {}, this.jibliId});

  final HistoryAgainKind kind;
  final IcPlace? pick;
  final IcPlace? drop;

  /// what the page keeps: the receiver and size of a parcel, a tow's condition and car, a move's vehicle and load
  final Map<String, String> fill;
  final int? jibliId;
}

/// «اطلبه مرة ثانية» from «سجل المشاوير» (and the order's details page): a ride books the same pickup and
/// destination; a parcel, a tow, a move or a trip between cities opens its page filled; «جيب لي» refills the
/// same basket at today's prices, or searches again for a basket nobody took.
class HistoryAgain {
  static const busyText = 'عندك طلب ماشي توّا. كمّله أو ألغيه الأول.';

  static IcPlace? _ic(({double lat, double lng, String address})? p) => p == null ? null : IcPlace(p.lat, p.lng, p.address);

  static IcPlace? pick(Map ride) => _ic(HistoryEntry.of(ride).pick);
  static IcPlace? drop(Map ride) => _ic(HistoryEntry.of(ride).drop);

  static bool can(Map ride) => HistoryEntry.of(ride).again != null;

  static HistoryAgainPlan? plan(HistoryEntry e) {
    final k = e.again;
    if (k == null) return null;
    String s(Map? m, String key) => '${m?[key] ?? ''}'.trim() == 'null' ? '' : '${m?[key] ?? ''}'.trim();
    Map? block(String key) => e.raw[key] is Map ? e.raw[key] as Map : null;
    final fill = switch (k) {
      HistoryAgainKind.parcel => {
          'receiver_name': s(block('parcel'), 'receiver_name'),
          'receiver_phone': s(block('parcel'), 'receiver_phone'),
          'size': s(block('parcel'), 'size'),
        },
      HistoryAgainKind.tow => {'condition': s(block('tow'), 'condition'), 'car': s(block('tow'), 'car_type')},
      HistoryAgainKind.freight => {'vehicle': s(block('freight'), 'class'), 'category': s(block('freight'), 'category')},
      _ => <String, String>{},
    }
      ..removeWhere((_, v) => v.isEmpty);
    return HistoryAgainPlan(k, pick: _ic(e.pick), drop: _ic(e.drop), fill: fill, jibliId: e.jibliId);
  }

  /// a ride, parcel or order still running (the old order is the one on screen)
  static bool Function() busy = () => userRequestData.isNotEmpty && userRequestData['is_completed'] != 1 && userRequestData['is_cancelled'] != 1;

  /// tests replace what opens
  static Future<void> Function(BuildContext context, HistoryAgainPlan plan)? run;

  static Future<void> open(BuildContext context, Map ride) async {
    final p = plan(HistoryEntry.of(ride));
    if (p == null) return;
    if (busy()) return _say(context, busyText);
    if (run != null) return run!(context, p);
    switch (p.kind) {
      case HistoryAgainKind.ride:
        return _ride(context, p);
      case HistoryAgainKind.parcel:
        return _parcel(context, p);
      case HistoryAgainKind.intercity:
        await IntercityApi.refresh(p.pick!.lat, p.pick!.lng);
        if (!context.mounted) return;
        final home = IntercityApi.notifier.value;
        if (home == null || !home.enabled) return _say(context, _later);
        return IntercityFlow.start(context, home: home, pick: p.pick!, drop: p.drop);
      case HistoryAgainKind.tow:
        if (TowApi.notifier.value == null) await TowApi.refresh(p.pick!.lat, p.pick!.lng);
        if (!context.mounted) return;
        final home = TowApi.notifier.value;
        if (home == null) return _say(context, _later);
        return TowPage.open(context, home: home, pick: p.pick!, drop: p.drop, condition: p.fill['condition'], car: p.fill['car']);
      case HistoryAgainKind.freight:
        if (FreightApi.notifier.value == null) await FreightApi.refresh(p.pick!.lat, p.pick!.lng);
        if (!context.mounted) return;
        final home = FreightApi.notifier.value;
        if (home == null) return _say(context, _later);
        return FreightPage.open(context, home: home, pick: p.pick!, drop: p.drop, vehicle: p.fill['vehicle'], category: p.fill['category']);
      case HistoryAgainKind.jibli:
        final a = await JibliApi.instance.show(p.jibliId!);
        if (!context.mounted) return;
        if (!a.ok) return _say(context, a.message);
        return JibliAgain.open(context, JibliOrder.of(a.data));
    }
  }

  static const _later = 'ما قدرناش نفتحوها توّا، جرّب بعد شوية.';

  static void _say(BuildContext context, String text) =>
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text, textDirection: TextDirection.rtl)));

  static Future<void> _parcel(BuildContext context, HistoryAgainPlan p) async {
    if (ParcelApi.notifier.value == null) await ParcelApi.refresh(p.pick!.lat, p.pick!.lng);
    if (!context.mounted) return;
    final home = ParcelApi.notifier.value;
    if (home == null) return _say(context, _later);
    await ParcelPage.open(context,
        home: home,
        pick: p.pick!,
        pickIsHere: false,
        drop: p.drop,
        receiverName: p.fill['receiver_name'],
        receiverPhone: p.fill['receiver_phone'],
        size: p.fill['size']);
  }

  /// the same globals the home screen fills before it opens the booking (map_destination_state.dart);
  /// [stops] go between the pickup and the destination, the way «أضف وقفة» puts them. Also what
  /// «احكي مع تاكسيستا» fills after the rider says yes (voice_assistant/voice_booking.dart).
  static void fill(IcPlace p, IcPlace d, {List<IcPlace> stops = const []}) {
    addressList
      ..clear()
      ..add(AddressList(
          id: '1', type: 'pickup', address: p.address, pickup: true, latlng: LatLng(p.lat, p.lng), name: userDetails['name'], number: userDetails['mobile']));
    for (final s in stops) {
      addressList.add(AddressList(id: '${addressList.length + 1}', type: 'drop', address: s.address, pickup: false, latlng: LatLng(s.lat, s.lng), name: '', number: ''));
    }
    addressList.add(AddressList(id: '${addressList.length + 1}', type: 'drop', address: d.address, pickup: false, latlng: LatLng(d.lat, d.lng)));
    polyList.clear();
    choosenTransportType = 0;
    ismulitipleride = false;
  }

  static void _ride(BuildContext context, HistoryAgainPlan plan) {
    fill(plan.pick!, plan.drop!);
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => BookingConfirmation()), (_) => false);
  }
}
