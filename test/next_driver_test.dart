import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:taxista/trips/next_driver.dart';

/// the captain who comes after his trip (owner 2026-12-12)
void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  const me = LatLng(32.38, 15.09);
  final next = {'name': 'علي', 'eta_minutes': 9, 'trip_minutes': 5, 'at': {'lat': 32.37, 'lng': 15.10}, 'trip_end': {'lat': 32.376, 'lng': 15.094}};

  test('the words, the camera and the two lines', () {
    final n = NextDriver.from(next)!;
    expect(n.words, 'معاه مشوار وباقيله 5 دقايق، وبعدها يجيك طول');
    expect(n.points(me), [const LatLng(32.37, 15.10), const LatLng(32.376, 15.094), me]);
    expect(n.lines(me).map((l) => l.polylineId.value), ['next-trip', 'next-to-me']);
    expect(n.markers(carIcon: BitmapDescriptor.defaultMarker, endIcon: BitmapDescriptor.defaultMarker), hasLength(2));
  });

  test('once he finished, straight to the rider; an older server or a silent phone draws nothing', () {
    final done = NextDriver.from({...next, 'trip_minutes': 0})!;
    expect(done.words, 'كمّل مشواره وجاي لك توا');
    expect(done.points(me), [const LatLng(32.37, 15.10), me]);
    expect(done.lines(me).single.points.last, me);
    final old = NextDriver.from({'name': 'علي', 'eta_minutes': 9})!;
    expect(old.words, 'يكمّل مشواره وبعدها يجيك طول');
    expect([old.points(me), old.lines(me), old.markers()], [null, isEmpty, isEmpty]);
    expect(NextDriver.from(null), isNull);
  });

  testWidgets('the two steps in the card', (t) async {
    await t.pumpWidget(MaterialApp(home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: NextDriverSteps(NextDriver.from(next)!)))));
    expect(find.text('5 دقايق'), findsOneWidget);
    expect(find.text('حوالي 9 دقايق'), findsOneWidget);
  });
}
