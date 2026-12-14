import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// «ستيكرات الرحلة» (owner 2026-12-14): what a captain and his rider say to each other most, as one tap. A sticker
/// travels as its own plain words («🚕 أنا جايك في الطريق»), so an app that does not know stickers shows the line as
/// text and the notification reads well; an app that knows them draws it. The same file is in the rider's app.
class TripSticker {
  const TripSticker(this.key, this.emoji, this.words, this.color, this.side);

  final String key, emoji, words;
  final int color;

  /// who offers it: 'driver', 'rider' or 'both' (both apps draw all of them)
  final String side;
}

class TripStickers {
  TripStickers._();

  static const eta = 'eta';

  static const all = <TripSticker>[
    TripSticker('hello', '👋', 'السلام عليكم', 0xFF2563EB, 'both'),
    TripSticker(eta, '⏱', 'ونكون عندك', 0xFF0B2A5B, 'driver'),
    TripSticker('on_way', '🚕', 'أنا جايك في الطريق', 0xFFF59E0B, 'driver'),
    TripSticker('arrived', '📍', 'وصلتك، نستنى فيك', 0xFF16A34A, 'driver'),
    TripSticker('where', '🙋', 'وين نلقاك بالضبط؟', 0xFF7C3AED, 'driver'),
    TripSticker('traffic', '🚦', 'زحمة شوية، اصبر عليّ', 0xFFDC2626, 'driver'),
    TripSticker('cash', '💵', 'جهّز الصرف لو تقدر', 0xFF059669, 'driver'),
    TripSticker('coming', '🏃', 'نازل توا', 0xFFEA580C, 'rider'),
    TripSticker('wait', '⏳', 'استناني دقيقتين', 0xFF7C3AED, 'rider'),
    TripSticker('here', '📍', 'أنا في النقطة بالضبط', 0xFF16A34A, 'rider'),
    TripSticker('wave', '🙋', 'نلوّحلك، شوفني', 0xFFDB2777, 'rider'),
    TripSticker('how_long', '🕐', 'كم باقيلك وتوصل؟', 0xFF0B2A5B, 'rider'),
    TripSticker('no_rush', '😌', 'خوذ راحتك، مش مستعجل', 0xFF0F766E, 'rider'),
    TripSticker('answer', '📞', 'رد على التليفون بالله', 0xFF0EA5E9, 'both'),
    TripSticker('ok', '👍', 'تمام', 0xFF16A34A, 'both'),
    TripSticker('thanks', '🙏', 'مشكور، يعطيك الصحة', 0xFF0EA5E9, 'both'),
  ];

  static List<TripSticker> forSide(String side) => [for (final s in all) if (s.side == side || s.side == 'both') s];

  /// «دقيقة», «دقيقتين», «7 دقايق», «15 دقيقة»
  static String minutesWords(int n) {
    final m = n.clamp(1, 90);
    if (m == 1) return 'دقيقة';
    if (m == 2) return 'دقيقتين';
    return m <= 10 ? '$m دقايق' : '$m دقيقة';
  }

  /// the line that travels
  static String text(TripSticker s, {int? minutes}) => s.key == eta ? '${s.emoji} ${minutesWords(minutes ?? 5)} ${s.words}' : '${s.emoji} ${s.words}';

  // an emoji may come back with or without its «picture» mark
  static String _plain(String v) => v.replaceAll('️', '').replaceAll(RegExp(r'\s+'), ' ').trim();

  static final _etaLine = RegExp(r'^⏱ (?:(\d{1,2}) (?:دقايق|دقيقة)|(دقيقة)|(دقيقتين)) ونكون عندك$');

  /// the sticker a message's words are, or null for ordinary words
  static ({TripSticker sticker, int? minutes})? read(Object? message) {
    final line = _plain('${message ?? ''}');
    if (line.isEmpty || line.length > 60) return null;
    final m = _etaLine.firstMatch(line);
    if (m != null) {
      final n = m.group(1) != null ? int.parse(m.group(1)!) : (m.group(3) != null ? 2 : 1);
      return (sticker: all.firstWhere((s) => s.key == eta), minutes: n);
    }
    for (final s in all) {
      if (s.key != eta && _plain(text(s)) == line) return (sticker: s, minutes: null);
    }
    return null;
  }

  /// minutes to the rider from what is known: the guidance's own time, else the distance in a straight line
  /// (a road is about a third longer, at a town's pace)
  static int minutesFor({double? seconds, double? meters}) {
    if (seconds != null && seconds > 0) return (seconds / 60).ceil().clamp(1, 90);
    if (meters == null || meters <= 0) return 5;
    return (meters * 1.35 / 1000 * 2).ceil().clamp(1, 90);
  }
}

/// One sticker, drawn: a coloured speech bubble with a white edge, a little tilted, a big emoji and its words in
/// heavy white letters. «X دقايق ونكون عندك» is a clock with its number in the middle.
class TripStickerArt extends StatelessWidget {
  const TripStickerArt({super.key, required this.sticker, this.minutes, this.size = 132, this.pop = false});

  final TripSticker sticker;
  final int? minutes;
  final double size;

  /// arrives with a small bounce (a new one in the conversation)
  final bool pop;

  @override
  Widget build(BuildContext context) {
    final i = TripStickers.all.indexOf(sticker);
    final tilt = (i.isEven ? -1 : 1) * (1.5 + i % 3) * math.pi / 180;
    final isEta = sticker.key == TripStickers.eta;
    final words = sticker.words;
    final long = words.length > 13;
    final art = Semantics(
      label: 'ستيكر: ${isEta ? '${TripStickers.minutesWords(minutes ?? 5)} ${sticker.words}' : sticker.words}',
      child: Transform.rotate(
        angle: tilt,
        child: SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _BubblePainter(Color(sticker.color)),
            child: Padding(
              padding: EdgeInsets.fromLTRB(size * .09, size * .07, size * .09, size * .2),
              // two lines of words on a small phone's fonts: the whole content shrinks rather than spill
              child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: ConstrainedBox(constraints: BoxConstraints(maxWidth: size * .82), child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (isEta) _dial(minutes ?? 5) else Text(sticker.emoji, style: TextStyle(fontSize: size * (long ? .27 : .32), height: 1.1)),
                SizedBox(height: size * .025),
                Text(
                  words,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  textDirection: TextDirection.rtl,
                  style: GoogleFonts.cairo(
                    fontSize: size * (long ? .105 : (words.length > 8 ? .125 : .16)),
                    height: 1.2,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                    shadows: const [Shadow(color: Color(0x55000000), blurRadius: 3, offset: Offset(0, 1))],
                  ),
                ),
              ])))),
            ),
          ),
        ),
      ),
    );
    if (!pop) return art;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: .55, end: 1),
      duration: const Duration(milliseconds: 520),
      curve: Curves.elasticOut,
      builder: (_, v, child) => Transform.scale(scale: v, child: child),
      child: art,
    );
  }

  /// the clock: a gold ring that fills, the number, and «دقايق» under it
  Widget _dial(int n) {
    final d = size * .44;
    final unit = n == 1 ? 'دقيقة' : (n == 2 ? 'دقيقتين' : (n <= 10 ? 'دقايق' : 'دقيقة'));
    return SizedBox(
      width: d,
      height: d,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: (n / 30).clamp(.08, 1)),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutCubic,
        builder: (_, v, child) => CustomPaint(painter: _DialPainter(v), child: child),
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (n > 2) Text('$n', key: const ValueKey('trip-sticker-minutes'), style: GoogleFonts.cairo(fontSize: d * .44, height: 1, fontWeight: FontWeight.w900, color: Colors.white)),
            Text(unit, style: GoogleFonts.cairo(fontSize: d * (n > 2 ? .19 : .24), height: 1.1, fontWeight: FontWeight.w800, color: const Color(0xFFFFD166))),
          ]),
        ),
      ),
    );
  }
}

class _DialPainter extends CustomPainter {
  _DialPainter(this.part);

  final double part;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.width / 2 - 2.5;
    canvas.drawCircle(c, r, Paint()..color = const Color(0x33FFFFFF)..style = PaintingStyle.stroke..strokeWidth = 4);
    canvas.drawArc(Rect.fromCircle(center: c, radius: r), -math.pi / 2, math.pi * 2 * part, false,
        Paint()..color = const Color(0xFFFFD166)..style = PaintingStyle.stroke..strokeWidth = 4..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(_DialPainter old) => old.part != part;
}

class _BubblePainter extends CustomPainter {
  _BubblePainter(this.color);

  final Color color;

  Path _shape(Size s, double inset) {
    final w = s.width, h = s.height;
    final body = RRect.fromRectAndRadius(Rect.fromLTRB(inset, inset, w - inset, h * .84 - inset), Radius.circular(w * .2));
    final tail = Path()
      ..moveTo(w * .26, h * .84 - inset - 2)
      ..lineTo(w * .2 + inset * .4, h - inset * 1.4)
      ..lineTo(w * .46, h * .84 - inset - 2)
      ..close();
    return Path.combine(PathOperation.union, Path()..addRRect(body), tail);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final edge = _shape(size, 2);
    canvas.drawShadow(edge, const Color(0xFF0F172A), 3, false);
    canvas.drawPath(edge, Paint()..color = Colors.white);
    final inner = _shape(size, 7);
    final rect = inner.getBounds();
    canvas.drawPath(
      inner,
      Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.lerp(color, Colors.white, .2)!, color]).createShader(rect),
    );
    canvas.save();
    canvas.clipPath(inner);
    canvas.drawOval(Rect.fromLTWH(rect.left - rect.width * .1, rect.top - rect.height * .55, rect.width * 1.2, rect.height * .8), Paint()..color = Colors.white.withValues(alpha: .13));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BubblePainter old) => old.color != color;
}

/// The stickers to choose from: a strip over the message box ([strip]) or the grid of the smiley's panel.
class TripStickerPicker extends StatelessWidget {
  const TripStickerPicker({super.key, required this.side, required this.onPick, this.minutes, this.strip = false});

  /// 'driver' or 'rider'
  final String side;
  final int? minutes;
  final bool strip;

  /// the line to send
  final void Function(String text) onPick;

  Widget _cell(TripSticker s, double size) => InkWell(
        key: ValueKey('trip-sticker-${s.key}'),
        borderRadius: BorderRadius.circular(16),
        onTap: () => onPick(TripStickers.text(s, minutes: minutes)),
        child: Padding(padding: const EdgeInsets.all(3), child: FittedBox(child: TripStickerArt(sticker: s, minutes: minutes, size: size))),
      );

  @override
  Widget build(BuildContext context) {
    final list = TripStickers.forSide(side);
    if (strip) {
      return SizedBox(
        key: const ValueKey('trip-sticker-strip'),
        height: 78,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(8, 2, 8, 4),
          children: [for (final s in list) SizedBox(width: 74, child: _cell(s, 110))],
        ),
      );
    }
    return GridView.count(
      crossAxisCount: 4,
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
      mainAxisSpacing: 6,
      crossAxisSpacing: 6,
      children: [for (final s in list) _cell(s, 110)],
    );
  }
}
