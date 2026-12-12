import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' show CameraPosition, LatLng;

import '../widgets/booking_back_button.dart' show AnotherRideButton;
import 'waiting_camera.dart';
import 'waiting_map_layer.dart';
import 'waiting_search.dart';
import 'waiting_sheet.dart';

/// The whole waiting screen over the real map (board approved 2026-12-03):
/// the rings and cars, the menu and support buttons, the sheet. It frames the
/// camera itself: the rider and the car whose phone rings, the next car when
/// the turn moves, every near car at the all-captains stage, the winner on
/// accept. The host moves the native map ([onCamera]) and keeps its padding
/// equal to the sheet ([onSheetHeight]); [camera] is where the map is now.
class WaitingTurnsScreen extends StatefulWidget {
  const WaitingTurnsScreen({
    super.key,
    required this.search,
    required this.camera,
    required this.mapPadding,
    this.pickup,
    this.rtl = true,
    this.price,
    this.onMenu,
    this.onSupport,
    this.onAnother,
    this.onMore,
    this.games,
    this.onSheetHeight,
    this.onCamera,
    this.clock = DateTime.now,
    this.animate = true,
    this.phase = 0.35,
    this.header,
    this.stepLabels,
    this.step,
    this.firstStepMissed = false,
    this.bubble,
    this.mapMarks,
  });

  final WaitingSearch search;
  final ValueListenable<CameraPosition?> camera;

  /// The native map's padding now (top bar, sheet).
  final EdgeInsets mapPadding;
  final LatLng? pickup;
  final bool rtl;
  final String? price;
  final VoidCallback? onMenu;
  final VoidCallback? onSupport;

  /// «رحلة ثانية»: this search goes on, the home page opens for another ride (null: one ride at a time)
  final VoidCallback? onAnother;

  /// «⋮» on the sheet: the request's menu, where «إلغاء الطلب» is
  final VoidCallback? onMore;
  final Widget? games;
  final ValueChanged<double>? onSheetHeight;
  final ValueChanged<CameraPosition>? onCamera;
  final DateTime Function() clock;
  final bool animate;
  final double phase;

  /// «الكابتن المفضل أول»: the sheet's top in place of its title, the bar's words and step, the first
  /// step in pink when the favourites did not take it, the words over the ringing car, and the
  /// favourites' cars to tick on the map (drawn above the map, so they take taps).
  final Widget? header;
  final List<String>? stepLabels;
  final int? step;
  final bool firstStepMissed;
  final String Function(int secondsLeft)? bubble;
  final Widget Function(MapView view)? mapMarks;

  /// The places the camera shows for [search]: the rider and the ringing car,
  /// every car that has it, or the winner (else the dimmed ones, else the rider).
  static List<LatLng> framedPoints(WaitingSearch search, LatLng? pickup) {
    final cars = search.framed.isNotEmpty ? search.framed : search.dimmed;
    return [
      if (pickup != null) pickup,
      for (final c in cars) LatLng(c.lat, c.lng),
    ];
  }

  @override
  State<WaitingTurnsScreen> createState() => _WaitingTurnsScreenState();
}

class _WaitingTurnsScreenState extends State<WaitingTurnsScreen> {
  final GlobalKey _sheetKey = GlobalKey();
  double? _sheet;
  String? _framed;

  void _sheetSized(Size size) {
    if (!mounted) return;
    if (_sheet != null && (size.height - _sheet!).abs() < 1) return;
    setState(() => _sheet = size.height);
    widget.onSheetHeight?.call(size.height);
  }

  /// once the sheet is measured and the map took its height as padding: move
  /// the camera when the scene changes (a new turn, everyone, the accept)
  void _frame(Size size) {
    // the sheet as laid out this frame (a new title may have just changed it)
    final box = _sheetKey.currentContext?.findRenderObject();
    final sheet = box is RenderBox && box.hasSize ? box.size.height : _sheet;
    if (!mounted || sheet == null) return;
    if (widget.onSheetHeight != null && (widget.mapPadding.bottom - sheet).abs() > 1.5) {
      // the host has not taken the sheet's height yet (or forgot it): tell it again, frame once it has
      widget.onSheetHeight!(sheet);
      return;
    }
    if (widget.onCamera == null) return;
    final key = '${widget.search.scene}|${widget.mapPadding.top.round()}:${widget.mapPadding.bottom.round()}|'
        '${size.width.round()}x${size.height.round()}';
    if (key == _framed) return;
    final points = WaitingTurnsScreen.framedPoints(widget.search, widget.pickup);
    if (points.isEmpty) return;
    _framed = key;
    // a turn or the accept: the two places with the streets and the dimmed cars around them (the board shows them
    // at about a third of the free map); everyone: the map zooms out to every car that has it
    final fill = switch (widget.search.stage) {
      WaitingStage.everyone => 0.85,
      WaitingStage.choose => 0.6, // the favourites' cars and their names, around the rider
      _ => 0.3,
    };
    widget.onCamera!(fitCamera(points, size, widget.mapPadding, fill: fill));
  }

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    return Directionality(
      textDirection: widget.rtl ? TextDirection.rtl : TextDirection.ltr,
      child: LayoutBuilder(builder: (context, box) {
        final size = box.biggest;
        WidgetsBinding.instance.addPostFrameCallback((_) => _frame(size));
        return Stack(children: [
          Positioned.fill(
            child: WaitingMapLayer(
              search: widget.search,
              camera: widget.camera,
              padding: widget.mapPadding,
              pickup: widget.pickup,
              rtl: widget.rtl,
              clock: widget.clock,
              animate: widget.animate,
              phase: widget.phase,
              bubble: widget.bubble,
            ),
          ),
          if (widget.mapMarks != null)
            Positioned.fill(
              child: ValueListenableBuilder<CameraPosition?>(
                valueListenable: widget.camera,
                builder: (context, camera, _) => camera == null
                    ? const SizedBox.shrink()
                    : widget.mapMarks!(MapView(camera: camera, size: size, padding: widget.mapPadding)),
              ),
            ),
          Positioned(
            top: safe.top + 10,
            left: 16,
            right: 16,
            child: Row(children: [
              _MapButton(
                icon: Icons.menu_rounded,
                label: widget.rtl ? 'خيارات الطلب' : 'Request options',
                onTap: widget.onMenu,
              ),
              Expanded(child: widget.onAnother == null ? const SizedBox.shrink() : Center(child: AnotherRideButton(onPressed: widget.onAnother!))),
              _MapButton(
                icon: Icons.headset_mic_rounded,
                label: widget.rtl ? 'الدعم' : 'Support',
                onTap: widget.onSupport,
              ),
            ]),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: _MeasureSize(
              key: _sheetKey,
              onChange: _sheetSized,
              child: WaitingSheet(
                search: widget.search,
                rtl: widget.rtl,
                price: widget.price,
                onMore: widget.onMore,
                games: widget.games,
                bottomInset: safe.bottom,
                header: widget.header,
                stepLabels: widget.stepLabels,
                step: widget.step,
                firstStepMissed: widget.firstStepMissed,
              ),
            ),
          ),
        ]);
      }),
    );
  }
}

class _MapButton extends StatelessWidget {
  const _MapButton({required this.icon, required this.label, this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        child: Material(
          color: Colors.white,
          elevation: 4,
          shadowColor: const Color(0xff102A56).withValues(alpha: 0.28),
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: SizedBox.square(dimension: 48, child: Icon(icon, color: const Color(0xff102A56), size: 24)),
          ),
        ),
      );
}

/// Tells [onChange] the child's size after each layout that changed it.
class _MeasureSize extends SingleChildRenderObjectWidget {
  const _MeasureSize({super.key, required this.onChange, required Widget super.child});

  final ValueChanged<Size> onChange;

  @override
  RenderObject createRenderObject(BuildContext context) => _MeasureSizeBox(onChange);

  @override
  void updateRenderObject(BuildContext context, _MeasureSizeBox renderObject) => renderObject.onChange = onChange;
}

class _MeasureSizeBox extends RenderProxyBox {
  _MeasureSizeBox(this.onChange);

  ValueChanged<Size> onChange;
  Size? _last;

  @override
  void performLayout() {
    super.performLayout();
    if (size == _last) return;
    _last = size;
    final now = size;
    WidgetsBinding.instance.addPostFrameCallback((_) => onChange(now));
  }
}
