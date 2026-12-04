import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' show LatLng;

import '../pages/onTripPage/booking_confirmation/waiting/waiting_camera.dart' show MapView;
import 'favorites_first.dart';

const _navy = Color(0xff102A56);
const _blue = Color(0xff0873FF);
const _green = Color(0xff16A34A);
const _muted = Color(0xff55678A);
const _line = Color(0xffE3E9F2);
const _gold = Color(0xffF5A524);
const _amber = Color(0xffB45309);
const _gray = Color(0xff8A94A6);
const _red = Color(0xffB91C1C);
const _carAsset = 'assets/images/top-taxi.png';

/// What the waiting sheet shows on top while the rider's favourites are part of the search (board
/// «أ»: A2–A5ب), in place of its usual title: the choice, «يرن عند محمد وعلي…», «ما قبلوش،
/// بعتناه للأقرب» or «علي قبل، يجيك بعد رحلته». Null: the sheet's own title.
Widget? favoritesSheetHeader(FavoritesFirstController? c, {double? nearestKm, bool nearestRings = false}) {
  if (c == null) return null;
  switch (c.phase) {
    case FavPhase.choosing:
      return FavoritesChoice(controller: c);
    case FavPhase.ringing:
      return FavoritesRinging(controller: c);
    case FavPhase.accepted:
      final pick = c.picked.firstWhere((p) => p.accepted);
      return _Title(title: favoritesAcceptedTitle(pick), subtitle: pick.busy ? 'يكمّل رحلته وبعدها يجيك' : null, icon: Icons.check_rounded, iconColor: _green);
    case FavPhase.missed:
      // only while the nearest's first turn rings (board A5ب); then the sheet's own words
      return nearestRings ? _Title(title: favoritesMissedTitle(c.picked), subtitle: favoritesMissedSubtitle(nearestKm)) : null;
    case FavPhase.none:
      return null;
  }
}

class _Title extends StatelessWidget {
  const _Title({required this.title, this.subtitle, this.icon, this.iconColor = _blue});

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color iconColor;

  @override
  Widget build(BuildContext context) => Row(children: [
        if (icon != null) ...[
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: iconColor.withValues(alpha: 0.14), shape: BoxShape.circle),
            child: Icon(icon, color: iconColor, size: 26),
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(title, style: GoogleFonts.cairo(color: _navy, fontSize: 22, fontWeight: FontWeight.w900, height: 1.35)),
            if (subtitle != null)
              Text(subtitle!, maxLines: 2, overflow: TextOverflow.ellipsis, style: GoogleFonts.cairo(color: _muted, fontSize: 14, fontWeight: FontWeight.w600)),
          ]),
        ),
      ]);
}

/// A2–A4: «لمين نبعتو طلبك؟», each favourite with his own tick, «ابعث للمحدد N» and «لا، للأقرب»
/// with the seconds left.
class FavoritesChoice extends StatelessWidget {
  const FavoritesChoice({super.key, required this.controller});

  final FavoritesFirstController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final list = c.favorites;
    final hint = favoritesChoiceHint(list.length, c.maxPick);
    final count = c.selected.length;
    final subtitle = favoritesChoiceSubtitle(list);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(favoritesChoiceTitle, style: GoogleFonts.cairo(color: _navy, fontSize: 22, fontWeight: FontWeight.w900, height: 1.35)),
      if (subtitle.isNotEmpty)
        Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.cairo(color: _muted, fontSize: 14, fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      Row(children: [
        const Icon(Icons.map_outlined, size: 16, color: _blue),
        const SizedBox(width: 6),
        Flexible(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: '${hint[0]} · ', style: GoogleFonts.cairo(color: _muted, fontSize: 12.5, fontWeight: FontWeight.w700)),
              TextSpan(text: hint[1], style: GoogleFonts.cairo(color: _blue, fontSize: 12.5, fontWeight: FontWeight.w800)),
            ]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ]),
      const SizedBox(height: 8),
      // a long list stays short: the nearest are on top
      ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.34),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final f in list)
              FavoriteRow(captain: f, selected: c.isSelected(f.id), onTap: c.sending ? null : () => c.toggle(f.id)),
          ]),
        ),
      ),
      if (count >= 2)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xffEAF8EF),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xffC7EBD3)),
          ),
          child: Row(children: [
            const Icon(Icons.call_rounded, size: 16, color: _green),
            const SizedBox(width: 6),
            Expanded(
              child: Text('يرن عند الاثنين مع بعض، واللي يقبل الأول ياخذ الطلب',
                  style: GoogleFonts.cairo(color: const Color(0xff15803D), fontSize: 12.5, fontWeight: FontWeight.w800)),
            ),
          ]),
        ),
      if (c.error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(c.error!, textAlign: TextAlign.center, style: GoogleFonts.cairo(color: _red, fontSize: 12.5, fontWeight: FontWeight.w700)),
        ),
      Row(children: [
        Expanded(
          flex: 11,
          child: _SendButton(count: count, busy: c.sending, onTap: count == 0 || c.sending ? null : () => c.send()),
        ),
        const SizedBox(width: 10),
        Expanded(flex: 9, child: _NearestButton(left: c.secondsLeft, total: c.holdSeconds, onTap: c.sending ? null : c.dismiss)),
      ]),
    ]);
  }
}

/// One favourite: his photo with a star, «محمد ⭐ 4.9», the car, the distance (far in amber, on a
/// trip in gray with when he could come) and the tick.
class FavoriteRow extends StatelessWidget {
  const FavoriteRow({super.key, required this.captain, required this.selected, this.onTap});

  final FavCaptain captain;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final f = captain;
    final photo = f.photo;
    final hasPhoto = photo != null && photo.startsWith('http');
    final lineColor = f.far ? _amber : (f.busy ? _muted : _navy);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: f.far ? const Color(0xffFFF8EC) : (selected ? const Color(0xffF5F9FF) : Colors.white),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: selected ? _blue : _line, width: selected ? 1.6 : 1),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              child: Row(children: [
                SizedBox(
                  width: 46,
                  height: 46,
                  child: Stack(clipBehavior: Clip.none, children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: f.busy ? const Color(0xffEEF0F4) : const Color(0xffEEF4FF),
                      backgroundImage: hasPhoto ? NetworkImage(photo) : null,
                      child: hasPhoto ? null : Icon(Icons.person_rounded, color: f.busy ? _gray : _blue),
                    ),
                    PositionedDirectional(
                      bottom: -2,
                      start: -2,
                      child: Container(
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: [BoxShadow(color: _navy.withValues(alpha: 0.18), blurRadius: 4)],
                        ),
                        child: Icon(Icons.star_rounded, size: 15, color: f.busy ? _gray : _gold),
                      ),
                    ),
                  ]),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text.rich(
                      TextSpan(children: [
                        TextSpan(text: f.name),
                        if (f.rating != null) ...[
                          const TextSpan(text: ' '),
                          const WidgetSpan(alignment: PlaceholderAlignment.middle, child: Icon(Icons.star_rounded, size: 15, color: _gold)),
                          TextSpan(text: ' ${f.rating}'),
                        ],
                      ]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.cairo(color: _navy, fontSize: 14.5, fontWeight: FontWeight.w900),
                    ),
                    if (f.car != null)
                      Text(f.car!, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.cairo(color: _muted, fontSize: 12, fontWeight: FontWeight.w600)),
                    Row(children: [
                      if (f.busy) ...[const Icon(Icons.schedule_rounded, size: 14, color: _muted), const SizedBox(width: 3)],
                      Expanded(
                        child: Text(f.line,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.cairo(color: lineColor, fontSize: 12.5, fontWeight: FontWeight.w800)),
                      ),
                    ]),
                    if (f.note != null)
                      Text(f.note!, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.cairo(color: _muted, fontSize: 11.5, fontWeight: FontWeight.w600)),
                  ]),
                ),
                const SizedBox(width: 8),
                _Tick(on: selected),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _Tick extends StatelessWidget {
  const _Tick({required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: on ? _blue : Colors.white,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: on ? _blue : const Color(0xffC9D3E3), width: 2),
        ),
        child: on ? const Icon(Icons.check_rounded, color: Colors.white, size: 18) : null,
      );
}

class _SendButton extends StatelessWidget {
  const _SendButton({required this.count, required this.busy, this.onTap});

  final int count;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: onTap == null && !busy ? const Color(0xffB9CCEB) : _blue,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: SizedBox(
            height: 54,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Flexible(
                child: Text('ابعث للمحدد',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.cairo(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w900)),
              ),
              const SizedBox(width: 8),
              busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                  : Container(
                      width: 22,
                      height: 22,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                      child: Text('$count', style: GoogleFonts.cairo(color: _blue, fontSize: 12.5, fontWeight: FontWeight.w900, height: 1.2)),
                    ),
            ]),
          ),
        ),
      );
}

/// «لا، للأقرب · لو ما اخترتش» with the seconds left to choose (none when the line is not waiting).
class _NearestButton extends StatelessWidget {
  const _NearestButton({required this.left, required this.total, this.onTap});

  final int? left;
  final int total;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: const Color(0xffF3F7FE),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Color(0xffDCE7FB))),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: SizedBox(
            height: 54,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Flexible(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('لا، للأقرب', maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.cairo(color: _navy, fontSize: 14, fontWeight: FontWeight.w900, height: 1.25)),
                  Text('لو ما اخترتش', maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.cairo(color: _muted, fontSize: 11, fontWeight: FontWeight.w700, height: 1.25)),
                ]),
              ),
              if (left != null) ...[
                const SizedBox(width: 8),
                FavCountdown(left: left!, total: total, size: 30),
              ],
            ]),
          ),
        ),
      );
}

/// The seconds left in a ring that drains.
class FavCountdown extends StatelessWidget {
  const FavCountdown({super.key, required this.left, required this.total, this.size = 30});

  final int left;
  final int total;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: Stack(alignment: Alignment.center, children: [
          SizedBox.expand(
            child: CircularProgressIndicator(
              value: (left / math.max(total, left).clamp(1, 600)).clamp(0.0, 1.0),
              strokeWidth: size > 36 ? 4 : 3,
              color: _navy,
              backgroundColor: const Color(0xffE1E7F0),
            ),
          ),
          Text('$left', style: GoogleFonts.cairo(color: _navy, fontSize: size > 36 ? 15 : 12.5, fontWeight: FontWeight.w900, height: 1.2)),
        ]),
      );
}

/// A5: «يرن عند محمد وعلي…» with the ring's seconds; while one rings he may add the other.
class FavoritesRinging extends StatelessWidget {
  const FavoritesRinging({super.key, required this.controller});

  final FavoritesFirstController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final ringing = c.picked.where((p) => p.ringing).toList();
    final add = c.addable;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(favoritesRingingTitle(ringing), style: GoogleFonts.cairo(color: _navy, fontSize: 22, fontWeight: FontWeight.w900, height: 1.35)),
            Text(favoritesRingingSubtitle(ringing),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.cairo(color: _muted, fontSize: 14, fontWeight: FontWeight.w600)),
          ]),
        ),
        const SizedBox(width: 10),
        FavCountdown(left: c.ringSecondsLeft, total: c.ringSeconds, size: 44),
      ]),
      if (add.isNotEmpty) ...[
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final f in add.take(3))
            ActionChip(
              avatar: Icon(Icons.add_rounded, size: 18, color: f.busy ? _gray : _blue),
              label: Text('زيد ${f.name} معاه', style: GoogleFonts.cairo(color: _navy, fontSize: 12.5, fontWeight: FontWeight.w800)),
              backgroundColor: const Color(0xffF3F7FE),
              side: const BorderSide(color: Color(0xffDCE7FB)),
              shape: const StadiumBorder(),
              onPressed: c.sending ? null : () => c.add(f.id),
            ),
        ]),
      ],
      if (c.error != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(c.error!, textAlign: TextAlign.center, style: GoogleFonts.cairo(color: _red, fontSize: 12.5, fontWeight: FontWeight.w700)),
        ),
    ]);
  }
}

/// The favourites' cars on the waiting map while he chooses (A2–A4): a ring and «⭐ محمد» over each
/// one the map can show (far ones are off the screen), gray when on a trip; a tap ticks him.
class FavoritesMapMarks extends StatelessWidget {
  const FavoritesMapMarks({super.key, required this.controller, required this.view});

  final FavoritesFirstController controller;
  final MapView view;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final choosing = c.phase == FavPhase.choosing;
    // after «ابعث»: the ones he sent it to stay (a favourite on a trip has no ringing car from the server)
    if (!choosing && c.phase != FavPhase.ringing && c.phase != FavPhase.accepted) return const SizedBox.shrink();
    final size = view.size;
    final marks = <Widget>[];
    for (final f in c.favorites.reversed) {
      // the nearest drawn last: on top
      if (!f.placed || f.far) continue;
      if (!choosing && !c.picked.any((p) => p.id == f.id)) continue;
      final p = view.project(LatLng(f.lat!, f.lng!));
      if (p.dx < -60 || p.dy < -60 || p.dx > size.width + 60 || p.dy > size.height + 60) continue;
      marks.add(Positioned(
        left: p.dx - 80,
        top: p.dy - 62,
        width: 160,
        height: 92,
        child: FavoriteCarMark(captain: f, selected: !choosing || c.isSelected(f.id), onTap: choosing ? () => c.toggle(f.id) : null),
      ));
    }
    return Stack(clipBehavior: Clip.none, children: marks);
  }
}

class FavoriteCarMark extends StatelessWidget {
  const FavoriteCarMark({super.key, required this.captain, required this.selected, this.onTap});

  final FavCaptain captain;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final f = captain;
    final pill = selected ? _blue : (f.busy ? _gray : _navy);
    final label = favoritesMapLabel(f).replaceFirst('⭐', '').trim();
    final car = Image.asset(_carAsset, width: 22, height: 40, fit: BoxFit.contain, gaplessPlayback: true);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Semantics(
        button: true,
        selected: selected,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: pill,
              borderRadius: BorderRadius.circular(14),
              boxShadow: [BoxShadow(color: _navy.withValues(alpha: 0.25), blurRadius: 8, offset: const Offset(0, 3))],
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              // «⭐ محمد ✓» (the star alone when he hid his name)
              const Icon(Icons.star_rounded, size: 15, color: _gold),
              if (label.isNotEmpty) ...[
                const SizedBox(width: 4),
                Flexible(
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.cairo(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w900, height: 1.3)),
                ),
              ],
              if (selected) ...[
                const SizedBox(width: 4),
                const Icon(Icons.check_circle_rounded, size: 16, color: Colors.white),
              ],
            ]),
          ),
        ),
      ),
      const SizedBox(height: 4),
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 60,
          height: 60,
          child: CustomPaint(
            painter: _RingPainter(color: selected ? _blue : (f.busy ? _gray : _gold), dashed: !selected),
            child: Center(
              // on a trip: the same car in gray (A1)
              child: f.busy
                  ? Opacity(
                      opacity: 0.55,
                      child: ColorFiltered(
                        colorFilter: const ColorFilter.matrix(<double>[
                          0.33, 0.59, 0.11, 0, 0, //
                          0.33, 0.59, 0.11, 0, 0,
                          0.33, 0.59, 0.11, 0, 0,
                          0, 0, 0, 1, 0,
                        ]),
                        child: car,
                      ),
                    )
                  : car,
            ),
          ),
        ),
      ),
    ]);
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({required this.color, required this.dashed});

  final Color color;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 3;
    canvas.drawCircle(c, r, Paint()..color = color.withValues(alpha: 0.14));
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..color = color;
    if (!dashed) {
      canvas.drawCircle(c, r, stroke);
      return;
    }
    const n = 14;
    for (var i = 0; i < n; i++) {
      canvas.drawArc(Rect.fromCircle(center: c, radius: r), i * 2 * math.pi / n, math.pi / n, false, stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) => old.color != color || old.dashed != dashed;
}
