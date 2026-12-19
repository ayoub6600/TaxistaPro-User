import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import 'favorites_first.dart';

/// The home map's stars (board A1): over a favourite's car a gold ring and «⭐ محمد»; a favourite on a
/// trip in gray, «⭐ علي · في رحلة» and «باقي له حوالي 6 دقائق» (the server's words). The star alone
/// when the captain hid his name from his riders' maps. The same painter draws the Google marker
/// bitmap and the OpenStreetMap widget.
class FavoriteStarPin {
  static const _navy = Color(0xff102A56);
  static const _gray = Color(0xff8A94A6);
  static const _gold = Color(0xffF5A524);
  static const _padX = 10.0, _lineH = 17.0, _padY = 5.0, _pointer = 6.0, _ring = 48.0, _maxText = 210.0;

  /// «⭐ محمد», or «⭐ علي · في رحلة» over «باقي له حوالي 6 دقائق».
  static List<String> lines(FavCaptain f) {
    final top = favoritesMapLabel(f);
    if (!f.busy) return [top];
    final rest = (f.busyText ?? '').replaceFirst(RegExp(r'^في (?:مشوار|رحلة)( · )?'), '').trim();
    return [top, if (rest.isNotEmpty) rest];
  }

  static TextPainter _text(String s, {bool small = false}) => TextPainter(
        text: TextSpan(
          text: s,
          style: GoogleFonts.cairo(color: Colors.white, fontSize: small ? 11 : 12.5, fontWeight: small ? FontWeight.w700 : FontWeight.w900, height: 1.2),
        ),
        textDirection: TextDirection.rtl,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: _maxText);

  static double _pillH(int lines) => _padY * 2 + _lineH * lines;

  static Size measure(List<String> lines) {
    var w = 0.0;
    for (var i = 0; i < lines.length; i++) {
      final tw = _text(lines[i], small: i > 0).width;
      if (tw > w) w = tw;
    }
    final width = (w + _padX * 2).clamp(_ring + 4, _maxText + _padX * 2).toDouble();
    return Size(width, _pillH(lines.length) + _pointer + _ring + 2);
  }

  /// Where the car is, as a fraction of the height: the middle of the ring.
  static double anchorY(List<String> lines) {
    final s = measure(lines);
    return (_pillH(lines.length) + _pointer + _ring / 2) / s.height;
  }

  static void paint(Canvas c, Size size, {required List<String> lines, required bool busy, required bool drawCar, ui.Image? car}) {
    final cx = size.width / 2;
    final color = busy ? _gray : _navy;
    final shadow = Paint()
      ..color = const Color(0x33102A56)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);

    // the label and its little pointer
    final pillH = _pillH(lines.length);
    final pill = RRect.fromRectAndRadius(Rect.fromLTWH(0.5, 0.5, size.width - 1, pillH), const Radius.circular(12));
    c.drawRRect(pill.shift(const Offset(0, 1.5)), shadow);
    c.drawRRect(pill, Paint()..color = color);
    final tip = Path()
      ..moveTo(cx - _pointer, pillH)
      ..lineTo(cx, pillH + _pointer)
      ..lineTo(cx + _pointer, pillH)
      ..close();
    c.drawPath(tip, Paint()..color = color);
    for (var i = 0; i < lines.length; i++) {
      final tp = _text(lines[i], small: i > 0);
      tp.paint(c, Offset(cx - tp.width / 2, _padY + i * _lineH + (_lineH - tp.height) / 2));
    }

    // the ring around his car (gold; gray on a trip)
    final ring = Offset(cx, pillH + _pointer + _ring / 2 + 1);
    final ringColor = busy ? _gray : _gold;
    c.drawCircle(ring, _ring / 2 - 2, Paint()..color = ringColor.withValues(alpha: 0.18));
    c.drawCircle(
        ring,
        _ring / 2 - 2,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = ringColor);
    if (drawCar && car != null) {
      // the map's own car picture, in gray on a trip (A1)
      final dst = Rect.fromCenter(center: ring, width: 20, height: 36);
      final paint = Paint()..filterQuality = FilterQuality.medium;
      if (busy) {
        paint.colorFilter = const ColorFilter.matrix(<double>[
          0.33, 0.59, 0.11, 0, 0, //
          0.33, 0.59, 0.11, 0, 0,
          0.33, 0.59, 0.11, 0, 0,
          0, 0, 0, 0.6, 0,
        ]);
      }
      c.drawImageRect(car, Rect.fromLTWH(0, 0, car.width.toDouble(), car.height.toDouble()), dst, paint);
    } else if (drawCar) {
      // no picture (yet): the car icon
      const icon = Icons.local_taxi_rounded;
      final ip = TextPainter(
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(fontSize: 24, fontFamily: icon.fontFamily, package: icon.fontPackage, color: busy ? _gray : _navy),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      ip.paint(c, ring - Offset(ip.width / 2, ip.height / 2));
    }
  }

  static ui.Image? _carPicture;

  /// The home map's car (assets/images/top-taxi.png), decoded once.
  static Future<ui.Image?> carPicture() async {
    if (_carPicture != null) return _carPicture;
    try {
      final data = await rootBundle.load('assets/images/top-taxi.png');
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List(), targetWidth: 66);
      _carPicture = (await codec.getNextFrame()).image;
    } catch (_) {}
    return _carPicture;
  }

  static Future<BitmapDescriptor> bitmap({required List<String> lines, required bool busy, required bool drawCar, required double dpr}) async {
    final size = measure(lines);
    final car = drawCar ? await carPicture() : null;
    final rec = ui.PictureRecorder();
    final c = Canvas(rec)..scale(dpr);
    paint(c, size, lines: lines, busy: busy, drawCar: drawCar, car: car);
    final img = await rec.endRecording().toImage((size.width * dpr).ceil(), (size.height * dpr).ceil());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    return BitmapDescriptor.bytes(bytes!.buffer.asUint8List(), imagePixelRatio: dpr);
  }
}

/// The same star as a widget (the OpenStreetMap map).
class FavoriteStarPinWidget extends StatelessWidget {
  const FavoriteStarPinWidget({super.key, required this.captain, this.drawCar = true});

  final FavCaptain captain;
  final bool drawCar;

  @override
  Widget build(BuildContext context) {
    final lines = FavoriteStarPin.lines(captain);
    final size = FavoriteStarPin.measure(lines);
    return Semantics(
      label: lines.join(' '),
      child: CustomPaint(size: size, painter: _PinPainter(lines, captain.busy, drawCar)),
    );
  }
}

class _PinPainter extends CustomPainter {
  _PinPainter(this.lines, this.busy, this.drawCar);

  final List<String> lines;
  final bool busy;
  final bool drawCar;

  @override
  void paint(Canvas canvas, Size size) => FavoriteStarPin.paint(canvas, size, lines: lines, busy: busy, drawCar: drawCar);

  @override
  bool shouldRepaint(covariant _PinPainter old) => old.lines.join() != lines.join() || old.busy != busy || old.drawCar != drawCar;
}

/// The Google markers for the home map's favourites. Each pin carries its own car in the ring (the
/// native car marker is anchored at its foot and turns with the road, so a ring around it would never
/// sit right): a free favourite's native car steps aside for it ([merge]), at the same place; one on a
/// trip has no native car (the map hides busy ones) and sits at the server's shifted place. The
/// bitmaps are made once each; [ready] ticks when a new one is there.
class FavoriteMapPins {
  static final ValueNotifier<int> ready = ValueNotifier(0);
  static final Map<String, BitmapDescriptor> _icons = {};
  static final Set<String> _making = {};

  /// The car the home map draws for this free favourite (none for one on a trip: the map hides it).
  static Marker? carOf(FavCaptain f, Iterable<Marker> cars) {
    if (f.busy) return null;
    for (final m in cars) {
      if (m.markerId.value.startsWith('car#${f.id}#')) return m;
    }
    return null;
  }

  /// The map's markers ([base]: the cars and the pickup) with the favourites' stars in place of their cars.
  static Set<Marker> merge(Set<Marker> base, List<FavCaptain>? favorites, double dpr) {
    final stars = markers(favorites, base, dpr);
    if (stars.isEmpty) return base;
    final ids = {for (final m in stars) m.markerId.value.substring(4)}; // fav#<id>
    return {
      for (final m in base)
        if (!(m.markerId.value.startsWith('car#') && ids.contains(m.markerId.value.split('#')[1]))) m,
      ...stars,
    };
  }

  static Set<Marker> markers(List<FavCaptain>? favorites, Iterable<Marker> cars, double dpr) {
    if (favorites == null || favorites.isEmpty) return const {};
    final out = <Marker>{};
    for (final f in favorites) {
      if (!f.placed) continue;
      final car = carOf(f, cars);
      final lines = FavoriteStarPin.lines(f);
      final key = '${f.busy}|${lines.join('|')}|$dpr';
      final icon = _icons[key];
      if (icon == null) {
        _make(key, lines, f.busy, true, dpr);
        continue;
      }
      out.add(Marker(
        markerId: MarkerId('fav#${f.id}'),
        position: car?.position ?? LatLng(f.lat!, f.lng!),
        icon: icon,
        anchor: Offset(0.5, FavoriteStarPin.anchorY(lines)),
        zIndex: 5,
      ));
    }
    return out;
  }

  static void _make(String key, List<String> lines, bool busy, bool drawCar, double dpr) {
    if (!_making.add(key)) return;
    FavoriteStarPin.bitmap(lines: lines, busy: busy, drawCar: drawCar, dpr: dpr).then((icon) {
      if (_icons.length > 40) _icons.clear(); // a few favourites, a few states: never grows for long
      _icons[key] = icon;
      ready.value++;
    }).catchError((Object _) {}).whenComplete(() => _making.remove(key));
  }
}
