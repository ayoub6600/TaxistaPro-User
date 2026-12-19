import 'map_privacy.dart';

/// One captain's car as the home map should draw it.
class HomeCar {
  const HomeCar({required this.markerId, required this.driverId, required this.icon, required this.lat, required this.lng});

  /// `car#<driver id>#<vehicle_type_icon>`: the map marker's id, as before.
  final String markerId;
  final String driverId;

  /// The node's `vehicle_type_icon` (taxi, truck, bike…): picks the marker picture.
  final String icon;

  /// The spot to draw, already moved by the city's privacy distance.
  final double lat;
  final double lng;
}

/// What one `drivers` event asks of the home map.
class HomeCarsRead {
  const HomeCarsRead({required this.show, required this.hide, required this.present});

  /// Fresh, free cars of the chosen kind: drawn (or moved) at their spot.
  final List<HomeCar> show;

  /// Marker ids of captains who are off or busy: taken off the map.
  final Set<String> hide;

  /// Every captain id in the event (a car whose captain left the list goes too).
  final Set<String> present;
}

/// Reads a `drivers` query into the home map's cars.
///
/// It never changes the event: the snapshot's maps are shared by every rebuild, and blurring a
/// spot in place moved each car again on every rebuild of the home page, so the cars crept away
/// and slid across the map (with a marker update on every frame) without anyone moving.
class HomeCarSync {
  const HomeCarSync._();

  static const _taxiKinds = {'taxi', 'both'};
  static const _deliveryKinds = {'delivery', 'both'};

  /// [transportType]: 0 rides (taxi/both), 1 delivery (delivery/both). A car counts as fresh for
  /// two minutes after its last update, as before.
  static HomeCarsRead read(
    Iterable<Object?> drivers, {
    required int transportType,
    required int privacyMeters,
    required DateTime now,
  }) {
    final show = <HomeCar>[];
    final hide = <String>{};
    final present = <String>{};
    for (final node in drivers) {
      if (node is! Map) continue;
      final id = node['id'];
      if (id == null) continue;
      present.add(id.toString());
      final markerId = 'car#$id#${node['vehicle_type_icon']}';
      if (node['is_active'] != 1 || node['is_available'] != true) {
        hide.add(markerId);
        continue;
      }
      final kinds = transportType == 0 ? _taxiKinds : (transportType == 1 ? _deliveryKinds : const <String>{});
      if (!kinds.contains(node['transport_type'])) continue;
      final updated = node['updated_at'];
      if (updated is! num || now.difference(DateTime.fromMillisecondsSinceEpoch(updated.toInt())).inMinutes > 2) {
        continue;
      }
      final spot = node['l'];
      if (spot is! List || spot.length < 2 || spot[0] is! num || spot[1] is! num) continue;
      final at = MapPrivacy.blur(id, spot, privacyMeters);
      show.add(HomeCar(markerId: markerId, driverId: id.toString(), icon: '${node['vehicle_type_icon']}', lat: at[0], lng: at[1]));
    }
    return HomeCarsRead(show: show, hide: hide, present: present);
  }
}
