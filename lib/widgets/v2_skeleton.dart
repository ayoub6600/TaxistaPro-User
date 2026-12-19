import 'package:flutter/material.dart';

import '../styles/styles.dart';
import 'loading.dart';

/// While a page loads: card-shaped shimmer (board G). Kept for the pages that already use it; the look is
/// [SkeletonList]'s.
class V2Skeleton extends StatelessWidget {
  const V2Skeleton({super.key, this.count = 5, this.height = 84, this.padding = const EdgeInsets.all(16), this.leadingCircle = true});

  final int count;
  final double height;
  final EdgeInsets padding;
  final bool leadingCircle;

  @override
  Widget build(BuildContext context) => SkeletonList(
        count: count,
        itemHeight: height,
        leading: leadingCircle,
        padding: padding,
        color: isDarkTheme ? const Color(0xff171B22) : Colors.white,
        dark: isDarkTheme,
      );
}
