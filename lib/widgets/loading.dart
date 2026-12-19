import 'dart:math' as math;

import 'package:flutter/material.dart';

/// ONE loading language for the whole app (design board jibli_v2, section G), no packages:
///  * lists and pages: [Shimmer] over blocks in the shape of what is coming ([SkeletonList], [SkeletonPage]);
///  * buttons and refreshes: a slim running line ([SlimProgress]), the button keeps its words;
///  * a search for a captain: rings out of the pin ([MapPulse]) and a round countdown ([CountdownRing]).
/// «حركة أقل» on the phone: everything stands still.
class LoadingLook {
  LoadingLook._();

  static const blue = Color(0xff0873FF);
  static const block = Color(0xffE6EBF3);

  static bool still(BuildContext context) => MediaQuery.maybeOf(context)?.disableAnimations ?? false;
}

/// One light sliding over its child's grey blocks.
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.child, this.highlight = const Color(0xffF7F9FC)});

  final Widget child;
  final Color highlight;

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (LoadingLook.still(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (LoadingLook.still(context)) return widget.child;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _c,
        child: widget.child,
        builder: (_, child) => ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (rect) => LinearGradient(
            begin: const Alignment(-1, -.3),
            end: const Alignment(1, .3),
            colors: [Colors.transparent, widget.highlight.withValues(alpha: .85), Colors.transparent],
            stops: const [.35, .5, .65],
            transform: _Slide(_c.value * 2 - 1),
          ).createShader(rect),
          child: child,
        ),
      ),
    );
  }
}

class _Slide extends GradientTransform {
  const _Slide(this.t);

  final double t;

  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) => Matrix4.translationValues(bounds.width * t * 1.4, 0, 0);
}

/// A grey block of the skeleton.
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, this.width, this.height = 12, this.radius = 8, this.circle = false, this.color});

  final double? width;
  final double height;
  final double radius;
  final bool circle;
  final Color? color;

  @override
  Widget build(BuildContext context) => Container(
        width: circle ? height : width,
        height: height,
        decoration: BoxDecoration(
          color: color ?? LoadingLook.block,
          shape: circle ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: circle ? null : BorderRadius.circular(radius),
        ),
      );
}

/// One card of a list while it loads: a tile, two lines, and (when [action]) a button line.
class SkeletonCard extends StatelessWidget {
  const SkeletonCard({super.key, this.height = 84, this.leading = true, this.action = false, this.index = 0, this.color = Colors.white, this.dark = false});

  final double height;
  final bool leading;
  final bool action;
  final int index;
  final Color color;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final block = dark ? const Color(0xff262C36) : LoadingLook.block;
    return Container(
      height: height,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(20), border: Border.all(color: const Color(0x0F0F1B33))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (leading) ...[SkeletonBox(width: 44, height: 44, radius: 14, color: block), const SizedBox(width: 12)],
        Expanded(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            FractionallySizedBox(widthFactor: .62 - (index % 3) * .1, child: SkeletonBox(height: 13, color: block)),
            const SizedBox(height: 10),
            FractionallySizedBox(widthFactor: .9 - (index % 2) * .2, child: SkeletonBox(height: 10, color: block)),
            if (action) ...[
              const Spacer(),
              Row(children: [SkeletonBox(width: 110, height: 28, radius: 14, color: block), const SizedBox(width: 8), SkeletonBox(width: 70, height: 28, radius: 14, color: block)]),
            ],
          ]),
        ),
      ]),
    );
  }
}

/// A list loading: [count] cards in the real cards' size, so nothing jumps when the data comes.
class SkeletonList extends StatelessWidget {
  const SkeletonList({
    super.key,
    this.count = 5,
    this.itemHeight = 84,
    this.leading = true,
    this.action = false,
    this.padding = const EdgeInsets.all(16),
    this.gap = 10,
    this.color = Colors.white,
    this.dark = false,
    this.shrinkWrap = false,
  });

  final int count;
  final double itemHeight;
  final bool leading;
  final bool action;
  final EdgeInsetsGeometry padding;
  final double gap;
  final Color color;
  final bool dark;
  final bool shrinkWrap;

  @override
  Widget build(BuildContext context) => Shimmer(
        highlight: dark ? const Color(0xff3A4250) : const Color(0xffF7F9FC),
        child: ListView.separated(
          physics: const NeverScrollableScrollPhysics(),
          shrinkWrap: shrinkWrap,
          padding: padding,
          itemCount: count,
          separatorBuilder: (_, __) => SizedBox(height: gap),
          itemBuilder: (_, i) => SkeletonCard(height: itemHeight, leading: leading, action: action, index: i, color: color, dark: dark),
        ),
      );
}

/// A page loading when its shape is not a list: a big block, then a few cards.
class SkeletonPage extends StatelessWidget {
  const SkeletonPage({super.key, this.padding = const EdgeInsets.all(16), this.dark = false});

  final EdgeInsetsGeometry padding;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final block = dark ? const Color(0xff262C36) : LoadingLook.block;
    final card = dark ? const Color(0xff171B22) : Colors.white;
    return Shimmer(
      highlight: dark ? const Color(0xff3A4250) : const Color(0xffF7F9FC),
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: padding,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SkeletonBox(height: 120, radius: 22, color: block),
          const SizedBox(height: 14),
          FractionallySizedBox(alignment: AlignmentDirectional.centerStart, widthFactor: .5, child: SkeletonBox(height: 14, color: block)),
          const SizedBox(height: 12),
          for (var i = 0; i < 3; i++) ...[SkeletonCard(index: i, color: card, dark: dark), const SizedBox(height: 10)],
        ]),
      ),
    );
  }
}

/// The slim line: running while [value] is null, filling when it is given. Under a button's words, under a
/// page's title while it refreshes.
class SlimProgress extends StatefulWidget {
  const SlimProgress({super.key, this.value, this.color = LoadingLook.blue, this.track, this.height = 3});

  final double? value;
  final Color color;
  final Color? track;
  final double height;

  @override
  State<SlimProgress> createState() => _SlimProgressState();
}

class _SlimProgressState extends State<SlimProgress> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(SlimProgress old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final run = widget.value == null && !LoadingLook.still(context);
    if (run && !_c.isAnimating) _c.repeat();
    if (!run && _c.isAnimating) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.track ?? widget.color.withValues(alpha: .18);
    return Semantics(
      label: 'loading',
      value: widget.value == null ? null : '${(widget.value! * 100).round()}%',
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, __) => CustomPaint(
              painter: _SlimPainter(
                value: widget.value ?? (LoadingLook.still(context) ? .35 : null),
                t: _c.value,
                color: widget.color,
                track: track,
                rtl: Directionality.maybeOf(context) == TextDirection.rtl,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SlimPainter extends CustomPainter {
  _SlimPainter({required this.value, required this.t, required this.color, required this.track, required this.rtl});

  final double? value;
  final double t;
  final Color color;
  final Color track;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, r), Paint()..color = track);
    double from, to;
    if (value != null) {
      from = 0;
      to = size.width * value!.clamp(0.0, 1.0);
    } else {
      // a segment a third of the width running across, a little faster in its middle
      final p = Curves.easeInOut.transform(t);
      final w = size.width * .34;
      from = -w + (size.width + w) * p;
      to = from + w;
    }
    from = from.clamp(0, size.width);
    to = to.clamp(0, size.width);
    if (to <= from) return;
    final rect = rtl ? Rect.fromLTRB(size.width - to, 0, size.width - from, size.height) : Rect.fromLTRB(from, 0, to, size.height);
    canvas.drawRRect(RRect.fromRectAndRadius(rect, r), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_SlimPainter old) => old.t != t || old.value != value || old.color != color || old.rtl != rtl;
}

/// A button's words with the slim line running under them while it waits (the words stay; the button should
/// not take taps then). The line reaches [reach] past the words on each side, so a short word still gets a line.
class BusyLine extends StatelessWidget {
  const BusyLine({super.key, required this.child, required this.busy, this.color = Colors.white, this.reach = 18});

  final Widget child;
  final bool busy;
  final Color color;
  final double reach;

  @override
  Widget build(BuildContext context) => Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
        child,
        if (busy)
          PositionedDirectional(
            start: -reach,
            end: -reach,
            bottom: -7,
            child: SlimProgress(key: const ValueKey('busy-line'), color: color, track: color.withValues(alpha: .22), height: 2.5),
          ),
      ]);
}

/// A soft pulse in an icon's place (a small wait inside a row).
class PulseDot extends StatefulWidget {
  const PulseDot({super.key, this.size = 18, this.color = LoadingLook.blue});

  final double size;
  final Color color;

  @override
  State<PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<PulseDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (LoadingLook.still(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'loading',
        child: SizedBox.square(
          dimension: widget.size,
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, __) {
              final t = LoadingLook.still(context) ? .5 : _c.value;
              return Stack(alignment: Alignment.center, children: [
                Container(
                  width: widget.size * (.45 + .55 * t),
                  height: widget.size * (.45 + .55 * t),
                  decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color.withValues(alpha: .35 * (1 - t))),
                ),
                Container(width: widget.size * .42, height: widget.size * .42, decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color)),
              ]);
            },
          ),
        ),
      );
}

/// Rings coming out of a pin on the map while we look for a captain.
class MapPulse extends StatefulWidget {
  const MapPulse({super.key, this.size = 200, this.color = LoadingLook.blue, this.rings = 3});

  final double size;
  final Color color;
  final int rings;

  @override
  State<MapPulse> createState() => _MapPulseState();
}

class _MapPulseState extends State<MapPulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (LoadingLook.still(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: SizedBox.square(
            dimension: widget.size,
            child: AnimatedBuilder(
              animation: _c,
              builder: (_, __) => CustomPaint(painter: _RingsPainter(t: LoadingLook.still(context) ? .45 : _c.value, color: widget.color, rings: widget.rings)),
            ),
          ),
        ),
      );
}

class _RingsPainter extends CustomPainter {
  _RingsPainter({required this.t, required this.color, required this.rings});

  final double t;
  final Color color;
  final int rings;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final max = size.shortestSide / 2;
    for (var i = 0; i < rings; i++) {
      final p = (t + i / rings) % 1.0;
      final r = max * (.12 + .88 * p);
      final a = (1 - p);
      canvas.drawCircle(c, r, Paint()..color = color.withValues(alpha: .10 * a));
      canvas.drawCircle(
          c,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = color.withValues(alpha: .55 * a));
    }
  }

  @override
  bool shouldRepaint(_RingsPainter old) => old.t != t || old.color != color;
}

/// The round countdown of a search: the arc that is left and «4:51» in its middle.
class CountdownRing extends StatelessWidget {
  const CountdownRing({super.key, required this.left, required this.total, this.size = 64, this.color = LoadingLook.blue, this.label});

  /// seconds left; null = unknown (the ring is full and says nothing)
  final int? left;
  final int total;
  final double size;
  final Color color;

  /// replaces «m:ss» (for example «لحظة…» at zero)
  final String? label;

  static String clock(int seconds) => '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final share = left == null || total <= 0 ? 1.0 : (left! / total).clamp(0.0, 1.0);
    final text = label ?? (left == null ? '' : clock(left!));
    return Semantics(
      label: text,
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _ArcPainter(share: share, color: color),
          child: Center(
            child: Text(text,
                textDirection: TextDirection.ltr,
                style: TextStyle(fontSize: size * (text.length > 5 ? .18 : .26), fontWeight: FontWeight.w900, color: const Color(0xff0F1B33), height: 1.1)),
          ),
        ),
      ),
    );
  }
}

class _ArcPainter extends CustomPainter {
  _ArcPainter({required this.share, required this.color});

  final double share;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * .085;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    canvas.drawArc(rect, 0, math.pi * 2, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = color.withValues(alpha: .14));
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * share, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke
      ..color = color);
  }

  @override
  bool shouldRepaint(_ArcPainter old) => old.share != share || old.color != color;
}
