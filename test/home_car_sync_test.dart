import 'package:flutter_test/flutter_test.dart';
import 'package:taxista/supply/home_car_sync.dart';

void main() {
  final now = DateTime(2026, 12, 19, 10);
  int fresh() => now.subtract(const Duration(seconds: 30)).millisecondsSinceEpoch;

  Map<String, dynamic> driver(Object id,
          {String kind = 'taxi', String icon = 'taxi', int active = 1, bool free = true, int? at, List<dynamic>? l}) =>
      {
        'id': id,
        'transport_type': kind,
        'vehicle_type_icon': icon,
        'is_active': active,
        'is_available': free,
        'updated_at': at ?? fresh(),
        'l': l ?? [32.3754, 15.0925],
      };

  HomeCarsRead read(List<Object?> drivers, {int type = 0, int privacy = 0}) =>
      HomeCarSync.read(drivers, transportType: type, privacyMeters: privacy, now: now);

  test('the same event read twice puts every car on the same spot and leaves the event as it was', () {
    final nodes = [driver(7), driver(8, l: [32.38, 15.1])];
    final before = nodes.map((n) => List.of(n['l'] as List)).toList();
    final first = read(nodes, privacy: 150);
    final second = read(nodes, privacy: 150);
    expect([for (final c in second.show) [c.lat, c.lng]], [for (final c in first.show) [c.lat, c.lng]]);
    expect([for (final n in nodes) n['l']], before);
    // the privacy move still applies (once)
    expect(first.show.first.lat, isNot(32.3754));
  });

  test('a fresh free taxi is drawn with the old marker id', () {
    final r = read([driver(5)]);
    expect(r.show.single.markerId, 'car#5#taxi');
    expect(r.show.single.driverId, '5');
    expect(r.show.single.icon, 'taxi');
    expect([r.show.single.lat, r.show.single.lng], [32.3754, 15.0925]);
    expect(r.hide, isEmpty);
    expect(r.present, {'5'});
  });

  test('an off or busy captain is taken off the map', () {
    final r = read([driver(1, active: 0), driver(2, free: false)]);
    expect(r.show, isEmpty);
    expect(r.hide, {'car#1#taxi', 'car#2#taxi'});
    expect(r.present, {'1', '2'});
  });

  test('rides show taxi and both; delivery shows delivery and both', () {
    final nodes = [driver(1), driver(2, kind: 'both'), driver(3, kind: 'delivery', icon: 'truck')];
    expect(read(nodes).show.map((c) => c.driverId), ['1', '2']);
    expect(read(nodes, type: 1).show.map((c) => c.driverId), ['2', '3']);
  });

  test('a car not updated for over two minutes, or without a spot, is not drawn (and nothing breaks)', () {
    final stale = now.subtract(const Duration(minutes: 3)).millisecondsSinceEpoch;
    final r = read([
      driver(1, at: stale),
      {...driver(2), 'l': null},
      {...driver(3), 'updated_at': null},
      {...driver(4), 'l': [32.3]},
      'not a map',
      null,
      driver(5),
    ]);
    expect(r.show.map((c) => c.driverId), ['5']);
    expect(r.hide, isEmpty);
    expect(r.present, {'1', '2', '3', '4', '5'});
  });
}
