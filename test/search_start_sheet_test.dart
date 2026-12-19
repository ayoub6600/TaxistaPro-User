import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation/searching/search_start_sheet.dart';

/// Owner 2026-12-19: the screens after booking felt slow. The search is on screen the moment he books.
void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('«نبحث لك عن كابتن…» at once over the map, taps held; a weak network is said, the booking never lost', (tester) async {
    var tapped = 0;
    Widget screen(int attempt) => MaterialApp(
          home: Scaffold(
            body: Stack(children: [
              Center(child: TextButton(onPressed: () => tapped++, child: const Text('اطلب'))),
              Positioned(top: 0, child: SearchStartSheet(attempt: attempt)),
            ]),
          ),
        );
    await tester.pumpWidget(screen(1));
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.text('نبحث لك عن كابتن…'), findsOneWidget);
    expect(find.text('نوصّل طلبك للكباتن القريبين منك'), findsOneWidget);
    await tester.tap(find.text('اطلب'), warnIfMissed: false);
    expect(tapped, 0, reason: 'no second press while the request goes');

    await tester.pumpWidget(screen(2));
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.text('الإنترنت ضعيف…'), findsOneWidget);
    expect(find.textContaining('المحاولة 2 من 3'), findsOneWidget);
    expect(find.textContaining('لن يتكرر ولن يضيع'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('still for a rider who asked his phone for less motion', (tester) async {
    await tester.pumpWidget(const MediaQuery(
      data: MediaQueryData(disableAnimations: true),
      child: MaterialApp(home: Scaffold(body: SearchStartSheet())),
    ));
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.hasRunningAnimations, isTrue, reason: 'only the progress line moves');
    expect(find.byType(SearchStartSheet), findsOneWidget);
  });
}
