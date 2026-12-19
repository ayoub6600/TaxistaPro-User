import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:taxista/functions/intercity_api.dart' show IcPlace;
import 'package:taxista/functions/parcel_api.dart';
import 'package:taxista/jibli/jibli_models.dart';
import 'package:taxista/pages/onTripPage/home_sheet/home_services.dart';
import 'package:taxista/pages/parcels/delivery_chooser.dart';

import 'jibli_fakes.dart';

const _here = IcPlace(32.35, 15.1, 'شارع طرابلس');

ParcelHome _parcels({bool errand = true}) => ParcelHome({
      'enabled': true,
      'city': 'مصراتة',
      'currency': 'LYD',
      'sizes': [
        {'size': 'small', 'base': 5, 'per_km': 0.5},
        {'size': 'large', 'base': 10, 'per_km': 0.8},
      ],
      if (errand) 'errand': {'enabled': true, 'name': 'جيب لي حاجة'},
    });

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('«توصيل» on the home (board C)', () {
    test('the button\'s name: the server\'s tile_name, else «توصيل»; «نقل» is sky blue, no orange', () {
      HomeService tile(List<HomeService> l) => l.firstWhere((s) => s.id == 'parcels');
      expect(tile(HomeServices.build(rtl: true, onRideWithoutDestination: () {}, onSoon: (_) {})).label, 'توصيل');
      expect(tile(HomeServices.build(rtl: false, onRideWithoutDestination: () {}, onSoon: (_) {})).label, 'Delivery');
      expect(tile(HomeServices.build(rtl: true, onRideWithoutDestination: () {}, onSoon: (_) {}, parcels: ParcelHome({'home_name': 'طرود'}))).label, 'توصيل');
      expect(tile(HomeServices.build(rtl: true, onRideWithoutDestination: () {}, onSoon: (_) {}, parcels: ParcelHome({'tile_name': 'وصّلها'}))).label, 'وصّلها');
      expect(tile(HomeServices.build(rtl: true, onRideWithoutDestination: () {}, onSoon: (_) {}, deliveryName: JibliHome.of({...homeJson(), 'tile_name': 'توصيل'}).tileName)).label, 'توصيل');
      final freight = HomeServices.build(rtl: true, onRideWithoutDestination: () {}, onSoon: (_) {}).firstWhere((s) => s.id == 'freight');
      expect(freight.color, HomeServices.sky);
    });

    late List<String> opened;
    setUp(() {
      opened = [];
      DeliveryChooser.openParcels = (c, home, pick, {errand = false, jibli}) async => opened.add('parcels errand:$errand jibli:${jibli != null}');
      DeliveryChooser.openJibli = (c, home, pick) async => opened.add('jibli');
    });

    Future<void> tapDelivery(WidgetTester t, {ParcelHome? parcels, JibliHome? jibli}) async {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(builder: (c) => TextButton(onPressed: () => DeliveryChooser.open(c, parcels: parcels, jibli: jibli, pick: _here), child: const Text('توصيل'))),
        ),
      ));
      await t.tap(find.text('توصيل'));
      await t.pumpAndSettle();
    }

    testWidgets('both open: two clean choices and «زيد وقفات» under them, no «جيب لي» twice', (t) async {
      t.view.physicalSize = const Size(1170, 2532);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      final jibli = JibliHome.of({...homeJson(), 'cash': cashJson()});
      await tapDelivery(t, parcels: _parcels(), jibli: jibli);
      expect(find.text('شن تبي اليوم؟'), findsOneWidget);
      expect(find.text('طرد من مكان لمكان'), findsOneWidget);
      expect(find.text('جيب لي'), findsOneWidget);
      expect(find.text('من 5 د.ل'), findsOneWidget);
      expect(find.text('كاش لين 100 د.ل'), findsOneWidget);
      expect(find.textContaining('جيب لي حاجة'), findsNothing, reason: 'the errand is «زيد وقفات» now');
      expect(find.textContaining('زيد وقفات', findRichText: true), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('delivery-jibli')));
      await t.pumpAndSettle();
      expect(opened, ['parcels errand:false jibli:true']);
      await t.tap(find.text('توصيل'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('mode-errand')));
      await t.pumpAndSettle();
      await t.tap(find.text('توصيل'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('delivery-parcel')));
      await t.pumpAndSettle();
      expect(opened, ['parcels errand:false jibli:true', 'parcels errand:true jibli:false', 'parcels errand:false jibli:false']);
    });

    testWidgets('only one open: it opens straight, no sheet', (t) async {
      await tapDelivery(t, parcels: _parcels());
      expect(find.text('شن تبي اليوم؟'), findsNothing);
      await tapDelivery(t, parcels: ParcelHome({'enabled': false}), jibli: JibliHome.of(homeJson()));
      expect(opened, ['parcels errand:false jibli:false', 'jibli']);
    });
  });
}
