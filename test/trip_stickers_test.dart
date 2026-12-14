import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taxista/widgets/chat/trip_stickers.dart';

/// Owner 2026-12-14: «استيكر فيه 10 دقائق ونصل فيك، ولكن رقم 10 دقائق متغير على حسب فعلا هو كم يبي دقيقة».
void main() {
  test('a sticker travels as plain words and is read back from them, with or without the emoji\'s picture mark', () {
    for (final s in TripStickers.all) {
      final line = TripStickers.text(s, minutes: 7);
      final back = TripStickers.read(line);
      expect(back?.sticker.key, s.key, reason: line);
      expect(TripStickers.read('$line ')?.sticker.key, s.key);
    }
    expect(TripStickers.read('🚕️ أنا جايك في الطريق')?.sticker.key, 'on_way');
    expect(TripStickers.read('أنا جايك في الطريق'), isNull, reason: 'ordinary words stay words');
    expect(TripStickers.read('وصلتك'), isNull);
    expect(TripStickers.read(null), isNull);
  });

  test('the minutes are said as a Libyan says them, and come back as the same number', () {
    final eta = TripStickers.all.firstWhere((s) => s.key == TripStickers.eta);
    expect(TripStickers.text(eta, minutes: 1), '⏱ دقيقة ونكون عندك');
    expect(TripStickers.text(eta, minutes: 2), '⏱ دقيقتين ونكون عندك');
    expect(TripStickers.text(eta, minutes: 7), '⏱ 7 دقايق ونكون عندك');
    expect(TripStickers.text(eta, minutes: 15), '⏱ 15 دقيقة ونكون عندك');
    for (final n in [1, 2, 3, 10, 11, 25]) {
      expect(TripStickers.read(TripStickers.text(eta, minutes: n))?.minutes, n);
    }
  });

  test('the minutes come from the guidance when it runs, else from the distance', () {
    expect(TripStickers.minutesFor(seconds: 400), 7);
    expect(TripStickers.minutesFor(seconds: 20), 1);
    expect(TripStickers.minutesFor(meters: 3000), 9, reason: '3 km in a straight line is about 4 km of road, 2 minutes each');
    expect(TripStickers.minutesFor(meters: 100), 1);
    expect(TripStickers.minutesFor(), 5);
  });

  testWidgets('the captain\'s strip offers his stickers with the real minutes, and one tap gives the line to send', (tester) async {
    final sent = <String>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: TripStickerPicker(side: 'driver', minutes: 9, strip: true, onPick: sent.add))));
    expect(find.byKey(const ValueKey('trip-sticker-eta')), findsOneWidget);
    expect(find.byKey(const ValueKey('trip-sticker-coming')), findsNothing, reason: '«نازل توا» is the rider\'s');
    expect(find.text('9'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('trip-sticker-eta')));
    await tester.tap(find.byKey(const ValueKey('trip-sticker-hello')));
    expect(sent, ['⏱ 9 دقايق ونكون عندك', '👋 السلام عليكم']);
    await tester.pumpAndSettle();
  });

  testWidgets('the rider\'s side has its own', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: TripStickerPicker(side: 'rider', onPick: (_) {}))));
    expect(find.byKey(const ValueKey('trip-sticker-coming')), findsOneWidget);
    expect(find.byKey(const ValueKey('trip-sticker-eta')), findsNothing);
    await tester.pumpAndSettle();
  });
}
