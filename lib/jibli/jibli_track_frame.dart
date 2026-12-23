import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../functions/tr.dart';
import '../widgets/glass.dart';
import 'jibli_ui.dart';

/// The «جيب لي» tracking screen's frame (design board A): the real map under everything, a glass top bar, and a
/// glass sheet at the bottom: the state line always shown, the details under it (tap or drag the handle to fold
/// them and see more map), and the fixed action. The map is told the sheet's height so its camera keeps the pins
/// in the part above it; only the map rebuilds when that height changes.
class JibliTrackFrame extends StatefulWidget {
  const JibliTrackFrame({
    super.key,
    required this.title,
    required this.onBack,
    required this.map,
    required this.header,
    required this.children,
    this.bottom,
    this.maxFraction = .6,
    this.onRefresh,
  });

  final String title;
  final VoidCallback onBack;

  /// the map, given the sheet's height and the top bar's
  final Widget Function(double bottomInset, double topInset) map;
  final Widget header;
  final List<Widget> children;
  final Widget? bottom;

  /// how much of the screen the details may take
  final double maxFraction;
  final Future<void> Function()? onRefresh;

  @override
  State<JibliTrackFrame> createState() => _JibliTrackFrameState();
}

class _JibliTrackFrameState extends State<JibliTrackFrame> {
  final _sheet = ValueNotifier<double>(0);
  bool _open = true;

  @override
  void dispose() {
    _sheet.dispose();
    super.dispose();
  }

  void _fold(bool open) {
    if (open != _open) setState(() => _open = open);
  }

  @override
  Widget build(BuildContext context) {
    final m = MediaQuery.of(context);
    final top = m.padding.top;
    Widget list = ListView(
      shrinkWrap: true,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      children: widget.children,
    );
    if (widget.onRefresh != null) list = RefreshIndicator(onRefresh: widget.onRefresh!, child: list);
    return Directionality(
      textDirection: appRtl ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: Jb.page,
        resizeToAvoidBottomInset: false,
        body: Stack(children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: ValueListenableBuilder<double>(
                valueListenable: _sheet,
                builder: (_, h, __) => widget.map(h <= 0 ? m.size.height * .45 : h - 18, top + 60),
              ),
            ),
          ),
          Positioned(
            top: top + 8,
            left: 14,
            right: 14,
            child: Row(children: [
              GlassCircle(key: const ValueKey('jb-back'), icon: Icons.arrow_back_rounded, tooltip: tr('رجوع', 'Back'), onTap: widget.onBack),
              const SizedBox(width: 10),
              Flexible(
                child: Glass(
                  radius: BorderRadius.circular(18),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Jb.t(14, w: FontWeight.w800)),
                ),
              ),
            ]),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: _Measure(
              onHeight: (h) => _sheet.value = h,
              child: Glass(
                radius: const BorderRadius.vertical(top: Radius.circular(28)),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Semantics(
                    button: true,
                    label: _open ? tr('صغّر', 'Fold') : tr('كبّر', 'Unfold'),
                    child: GestureDetector(
                      key: const ValueKey('jb-sheet-handle'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _fold(!_open),
                      onVerticalDragEnd: (d) {
                        final v = d.primaryVelocity ?? 0;
                        if (v > 150) _fold(false);
                        if (v < -150) _fold(true);
                      },
                      child: SizedBox(
                        height: 24,
                        child: Center(
                          child: Container(width: 42, height: 5, decoration: BoxDecoration(color: const Color(0xffCBD3E1), borderRadius: BorderRadius.circular(3))),
                        ),
                      ),
                    ),
                  ),
                  Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: widget.header),
                  // the details take their share of the screen, and never more than what the state line and the
                  // action leave them: on a short phone they scroll instead of pushing the action off the screen
                  Flexible(
                    child: AnimatedSize(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: _open && widget.children.isNotEmpty
                          ? ConstrainedBox(constraints: BoxConstraints(maxHeight: m.size.height * widget.maxFraction), child: list)
                          : const SizedBox(width: double.infinity),
                    ),
                  ),
                  if (widget.bottom != null)
                    SafeArea(top: false, minimum: const EdgeInsets.fromLTRB(16, 6, 16, 12), child: widget.bottom!)
                  else
                    SizedBox(height: m.padding.bottom + 10),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// tells its child's height after each layout that changed it
class _Measure extends SingleChildRenderObjectWidget {
  const _Measure({required this.onHeight, required super.child});

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) => _MeasureBox(onHeight);

  @override
  void updateRenderObject(BuildContext context, _MeasureBox box) => box.onHeight = onHeight;
}

class _MeasureBox extends RenderProxyBox {
  _MeasureBox(this.onHeight);

  ValueChanged<double> onHeight;
  double? _last;

  @override
  void performLayout() {
    super.performLayout();
    final h = size.height;
    if (h == _last) return;
    _last = h;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached) onHeight(h);
    });
  }
}
