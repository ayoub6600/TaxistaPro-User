import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Taxista's glass (design board jibli_v2): a light frosted panel over the map, in the app's blue and white.
/// The blur is real only where it is cheap (iOS). Android draws an almost solid panel: a blur over the map's
/// platform view costs frames on low-end phones and does not even show there.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = const BorderRadius.all(Radius.circular(24)),
    this.padding,
    this.tint = Colors.white,
    this.shadow = true,
  });

  final Widget child;
  final BorderRadius radius;
  final EdgeInsetsGeometry? padding;
  final Color tint;
  final bool shadow;

  /// tests and low-power phones can turn the blur off
  static bool Function() blurs = () => defaultTargetPlatform == TargetPlatform.iOS;

  static const shadowOf = [BoxShadow(color: Color(0x240D1A3D), blurRadius: 24, offset: Offset(0, 6))];

  @override
  Widget build(BuildContext context) {
    final blur = blurs() && !(MediaQuery.maybeOf(context)?.highContrast ?? false);
    Widget panel = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        color: tint.withValues(alpha: blur ? .80 : .97),
        border: Border.all(color: Colors.white.withValues(alpha: blur ? .65 : .9)),
      ),
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );
    if (blur) {
      panel = ClipRRect(borderRadius: radius, child: BackdropFilter(filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18), child: panel));
    }
    if (!shadow) return panel;
    return DecoratedBox(decoration: BoxDecoration(borderRadius: radius, boxShadow: shadowOf), child: panel);
  }
}

/// A round glass button over the map (back, close).
class GlassCircle extends StatelessWidget {
  const GlassCircle({super.key, required this.icon, required this.onTap, this.tooltip, this.size = 44});

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: tooltip,
        child: Glass(
          radius: BorderRadius.circular(size / 2),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: SizedBox.square(dimension: size, child: Icon(icon, color: const Color(0xff0F1B33), size: size * .5)),
            ),
          ),
        ),
      );
}

/// The frame of a glass bottom sheet: the handle, then the content. Pass it to showModalBottomSheet with a
/// transparent background.
class GlassSheetFrame extends StatelessWidget {
  const GlassSheetFrame({super.key, required this.child, this.padding = const EdgeInsets.fromLTRB(18, 10, 18, 14)});

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final m = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: m.viewInsets.bottom),
      child: Glass(
        radius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: m.size.height * .9),
          child: Padding(
            padding: padding.copyWith(bottom: padding.bottom + m.viewPadding.bottom),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Center(
                child: Container(width: 42, height: 5, decoration: BoxDecoration(color: const Color(0x260F1B33), borderRadius: BorderRadius.circular(99))),
              ),
              const SizedBox(height: 12),
              Flexible(child: child),
            ]),
          ),
        ),
      ),
    );
  }
}
