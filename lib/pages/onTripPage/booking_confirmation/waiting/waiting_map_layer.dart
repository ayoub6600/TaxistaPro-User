import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' show CameraPosition, LatLng;

import 'waiting_camera.dart';
import 'waiting_search.dart';

const _navy = Color(0xff102A56);
const _blue = Color(0xff0873FF);
const _green = Color(0xff16A34A);
const _carAsset = 'assets/images/top-taxi.png';

/// The waiting screen's drawing over the real map: the car whose phone rings
/// (pulsing circles, the draining ring and «يرن عنده · 14 ث»), every near car
/// ringing at the all-captains stage, the other cars dimmed, and on accept the
/// winning car in green with a ✓ and the line to the rider.
///
/// Light on purpose: one painter for the circles (repainted by one animation),
/// a few positioned car images that move only when the camera does, a
/// one-second tick for the bubble. It never touches the native map.
class WaitingMapLayer extends StatefulWidget {
  const WaitingMapLayer({
    super.key,
    required this.search,
    required this.camera,
    required this.padding,
    this.pickup,
    this.rtl = true,
    this.clock = DateTime.now,
    this.animate = true,
    this.phase = 0.35,
    this.bubble,
  });

  final WaitingSearch search;

  /// The map camera now (the map reports every move).
  final ValueListenable<CameraPosition?> camera;

  /// The map's own padding: the camera target sits in the middle of it.
  final EdgeInsets padding;

  /// The rider: the line on accept goes there.
  final LatLng? pickup;
  final bool rtl;
  final DateTime Function() clock;

  /// false: a still frame at [phase] (tests and screenshots).
  final bool animate;
  final double phase;

  /// The words over the ringing car in place of «يرن عنده · 14 ث» (his favourite: «⭐ محمد · يرن عنده 14 ث»).
  final String Function(int secondsLeft)? bubble;

  @override
  State<WaitingMapLayer> createState() => _WaitingMapLayerState();
}

class _WaitingMapLayerState extends State<WaitingMapLayer> with TickerProviderStateMixin {
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1800), value: widget.phase);
  late final AnimationController _route =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400), value: widget.animate ? 0 : 1);
  Timer? _second;

  @override
  void initState() {
    super.initState();
    if (widget.animate) _pulse.repeat();
    _sync(null);
  }

  @override
  void didUpdateWidget(covariant WaitingMapLayer old) {
    super.didUpdateWidget(old);
    _sync(old.search);
  }

  void _sync(WaitingSearch? before) {
    final turn = widget.search.stage == WaitingStage.turn;
    if (turn && widget.animate) {
      _second ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else {
      _second?.cancel();
      _second = null;
    }
    final accepted = widget.search.stage == WaitingStage.accepted;
    if (accepted && widget.animate && before?.stage != WaitingStage.accepted) {
      _pulse.stop();
      _route.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _second?.cancel();
    _pulse.dispose();
    _route.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, box) => ValueListenableBuilder<CameraPosition?>(
          valueListenable: widget.camera,
          builder: (context, camera, _) {
            if (camera == null) return const SizedBox.expand();
            return _scene(MapView(camera: camera, size: box.biggest, padding: widget.padding));
          },
        ),
      ),
    );
  }

  Widget _scene(MapView view) {
    final s = widget.search;
    final turnCar = s.stage == WaitingStage.turn ? s.car : null;
    final winner = s.stage == WaitingStage.accepted ? s.car : null;
    Offset at(WaitingCar c) => view.project(LatLng(c.lat, c.lng));
    bool near(Offset p) => p.dx > -80 && p.dy > -80 && p.dx < view.size.width + 80 && p.dy < view.size.height + 80;
    final turn = view.camera.bearing;
    return Stack(clipBehavior: Clip.none, children: [
      for (final c in s.dimmed)
        if (near(at(c))) _car(at(c), c.bearing - turn, 0.35),
      Positioned.fill(
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _RingsPainter(
              repaint: Listenable.merge([_pulse, _route]),
              pulse: _pulse,
              route: _route,
              ringing: [for (final c in s.ringing) at(c)],
              big: s.stage == WaitingStage.turn,
              countdown: turnCar == null ? null : at(turnCar),
              left: () => s.fractionLeft(widget.clock()),
              winner: winner == null ? null : at(winner),
              rider: widget.pickup == null ? null : view.project(widget.pickup!),
            ),
          ),
        ),
      ),
      for (final c in s.ringing)
        if (near(at(c))) _car(at(c), c.bearing - turn, 1),
      if (winner != null) _car(at(winner), winner.bearing - turn, 1),
      if (turnCar != null) _bubble(at(turnCar), s.secondsLeft(widget.clock())),
      if (winner != null) _check(at(winner)),
    ]);
  }

  Widget _car(Offset p, double bearing, double opacity) => Positioned(
        left: p.dx - 11,
        top: p.dy - 20,
        child: Opacity(
          opacity: opacity,
          child: Transform.rotate(
            angle: bearing * math.pi / 180,
            child: Image.asset(_carAsset, width: 22, height: 40, fit: BoxFit.contain, gaplessPlayback: true),
          ),
        ),
      );

  Widget _bubble(Offset p, int left) => Positioned(
        left: p.dx - (widget.bubble == null ? 62 : 110),
        top: p.dy - 74,
        width: widget.bubble == null ? 124 : 220,
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: _navy,
              borderRadius: BorderRadius.circular(12),
              boxShadow: [BoxShadow(color: _navy.withValues(alpha: 0.25), blurRadius: 10, offset: const Offset(0, 4))],
            ),
            child: Text(
              widget.bubble?.call(left) ?? WaitingSearch.bubble(left, rtl: widget.rtl),
              textDirection: widget.rtl ? TextDirection.rtl : TextDirection.ltr,
              maxLines: 1,
              style: GoogleFonts.cairo(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800, height: 1.4),
            ),
          ),
        ),
      );

  Widget _check(Offset p) => Positioned(
        left: p.dx + 10,
        top: p.dy - 34,
        child: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: _green,
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: _green.withValues(alpha: 0.4), blurRadius: 8, offset: const Offset(0, 3))],
          ),
          child: const Icon(Icons.check_rounded, color: Colors.white, size: 17),
        ),
      );
}

class _RingsPainter extends CustomPainter {
  _RingsPainter({
    required Listenable repaint,
    required this.pulse,
    required this.route,
    required this.ringing,
    required this.big,
    required this.countdown,
    required this.left,
    required this.winner,
    required this.rider,
  }) : super(repaint: repaint);

  final Animation<double> pulse;
  final Animation<double> route;
  final List<Offset> ringing;
  final bool big;
  final Offset? countdown;
  final double Function() left;
  final Offset? winner;
  final Offset? rider;

  @override
  void paint(Canvas canvas, Size size) {
    // three circles leave each ringing car, a third of a beat apart (board: 1.8 s, scale .45 → 2.4)
    final base = big ? 64.0 : 46.0;
    for (final c in ringing) {
      for (var i = 0; i < 3; i++) {
        final t = (pulse.value + i / 3) % 1;
        final r = base / 2 * (0.45 + t * 1.95);
        final fade = 0.9 * (1 - t);
        canvas.drawCircle(c, r, Paint()..color = _blue.withValues(alpha: [0.22, 0.18, 0.14][i] * fade));
        canvas.drawCircle(
            c,
            r,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2
              ..color = _blue.withValues(alpha: [0.5, 0.4, 0.3][i] * fade));
      }
    }
    final ring = countdown;
    if (ring != null) {
      const r = 27.0;
      canvas.drawCircle(ring, r, Paint()..color = Colors.white.withValues(alpha: 0.9));
      canvas.drawCircle(
          ring,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5
            ..color = const Color(0xffD6E4FB));
      final f = left();
      if (f > 0) {
        canvas.drawArc(
            Rect.fromCircle(center: ring, radius: r),
            -math.pi / 2,
            2 * math.pi * f,
            false,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 5
              ..strokeCap = StrokeCap.round
              ..color = _blue);
      }
    }
    final w = winner;
    if (w != null) {
      final to = rider;
      if (to != null) {
        final t = Curves.easeOut.transform(route.value);
        final end = Offset.lerp(w, to, t)!;
        canvas.drawLine(w, end, Paint()..color = Colors.white..strokeWidth = 8..strokeCap = StrokeCap.round);
        canvas.drawLine(w, end, Paint()..color = _blue..strokeWidth = 4.5..strokeCap = StrokeCap.round);
      }
      canvas.drawCircle(w, 30, Paint()..color = _green.withValues(alpha: 0.16));
      canvas.drawCircle(
          w,
          28.75,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5
            ..color = _green);
    }
  }

  @override
  bool shouldRepaint(covariant _RingsPainter old) =>
      old.ringing != ringing || old.countdown != countdown || old.winner != winner || old.rider != rider || old.big != big;
}
