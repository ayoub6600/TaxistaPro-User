import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' show CameraPosition, LatLng, Marker, MarkerId;
import 'package:taxista/community/community_api.dart' show chosenFavoriteDriverIds;
import 'package:taxista/favorites/favorite_map_pins.dart';
import 'package:taxista/favorites/favorites_first.dart';
import 'package:taxista/favorites/favorites_first_card.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation/waiting/waiting_screen.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation/waiting/waiting_search.dart';
import 'package:taxista/pages/onTripPage/booking_confirmation/waiting/waiting_sheet.dart';
import 'package:taxista/supply/home_captains.dart';

/// «الكابتن المفضل أول» (board «أ» approved 2026-12-04): what request/{id}/favorites turns into on the
/// waiting screen: the choice for 8 s, one or two favourites, far and busy ones, hidden names, the
/// server's refusal, and the end of the seconds.
const _pickup = LatLng(32.3754, 15.0925);

Map<String, dynamic> _fav(int id, String? name, double km, int eta,
        {bool far = false, bool busy = false, bool hidden = false, double? lat, double lng = 15.0925}) =>
    {
      'driver_id': id,
      'first_name': hidden ? null : name,
      'name_hidden': hidden,
      'photo': null,
      'rating': 4.9,
      'car': 'كيا ريو · فضي',
      'distance_km': km,
      'eta_minutes': eta,
      'far': far,
      'far_minutes': far ? eta : null,
      'far_text': far ? 'بعيد · حوالي $eta دقيقة' : null,
      'busy': busy,
      'free_in_minutes': busy ? 6 : null,
      'busy_text': busy ? 'في رحلة · باقي له حوالي 6 دقائق' : null,
      'lat': lat ?? _pickup.latitude + km / 111.0,
      'lng': lng,
      'picked': false,
      'status': null,
    };

final _mohamed = _fav(11, 'محمد', 3.2, 6);
final _ali = _fav(12, 'علي', 4.0, 8, lng: 15.10);
final _salem = _fav(13, 'سالم', 10.0, 20, far: true);
final _khaled = _fav(14, 'خالد', 5.5, 17, busy: true);
final _hidden = _fav(15, null, 2.0, 4, hidden: true);

Map<String, dynamic> _choice(List<Map<String, dynamic>> favorites, {int seconds = 8, int maxPick = 2, List<Map<String, dynamic>> picked = const []}) => {
      'show': true,
      'title': 'سواقينك المفضلين',
      'subtitle': 'تبي نبعتو الطلب لسائقك المفضل الأول؟',
      'can_pick': maxPick > 0,
      'max_pick': maxPick,
      'seconds_left': seconds,
      'ring_seconds': 20,
      'favorites': favorites,
      'picked': picked,
      'ask_again_in': 3,
    };

Map<String, dynamic> _pick(int id, String? name, String status, {int seconds = 0, bool busy = false, bool hidden = false}) => {
      'driver_id': id,
      'first_name': hidden ? null : name,
      'name_hidden': hidden,
      'status': status,
      'busy': busy,
      'seconds_left': seconds,
    };

/// the server, answer after answer (the last one stays)
class _Server {
  _Server(this.answers);

  final List<Map<String, dynamic>?> answers;
  int gets = 0;
  final posts = <List<int>>[];
  Map<String, dynamic>? Function(List<int> ids)? onPost;

  Future<Map<String, dynamic>?> load(String _) async {
    gets++;
    return answers.length > 1 ? answers.removeAt(0) : answers.first;
  }

  Future<Map<String, dynamic>?> pick(String _, List<int> ids) async {
    posts.add(ids);
    return onPost?.call(ids) ?? {'sent': true, 'driver_ids': ids, 'seconds': 20, 'names': []};
  }
}

Future<void> _phone(WidgetTester t) async {
  t.view.physicalSize = const Size(1170, 2532);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
}

/// the sheet's top as the waiting screen shows it
Widget _sheet(FavoritesFirstController c, {double? nearestKm, bool nearestRings = false}) => MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: ListenableBuilder(
              listenable: c,
              builder: (context, _) => WaitingSheet(
                search: const WaitingSearch.choosing(),
                header: favoritesSheetHeader(c, nearestKm: nearestKm, nearestRings: nearestRings),
                stepLabels: c.involved ? FavoritesFirst.stepLabels : null,
                step: 0,
                firstStepMissed: c.phase == FavPhase.missed,
              ),
            ),
          ),
        ),
      ),
    );

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('the words', () {
    test('a row: near, far (the server\'s words with the km), busy, and a hidden name', () {
      expect(FavCaptain.from(_mohamed)!.line, '3.2 كم · يوصلك في حوالي 6 دقايق');
      final far = FavCaptain.from(_salem)!;
      expect(far.line, 'سالم بعيد · 10 كم · حوالي 20 دقيقة');
      expect(far.note, isNull);
      final busy = FavCaptain.from(_khaled)!;
      expect(busy.line, 'خالد في مشوار · باقي له حوالي 6 دقائق');
      expect(busy.note, 'يوصلك بعد حوالي 17 دقيقة · تقدر تطلبه، وهو يقرر');
      final hidden = FavCaptain.from({..._hidden, 'first_name': 'سرّي'})!;
      expect(hidden.name, 'كابتنك المفضل', reason: 'name_hidden wins even if a name came along');
      expect(favoritesMapLabel(hidden), '⭐', reason: 'the map: the star alone');
      expect(favoritesMapLabel(busy), '⭐ خالد · في مشوار');
      expect(FavCaptain.from({'driver_id': 0}), isNull);
    });

    test('the choice\'s subtitle says who is there, as the board does', () {
      List<FavCaptain> l(List<Map<String, dynamic>> m) => m.map(FavCaptain.from).whereType<FavCaptain>().toList();
      expect(favoritesChoiceSubtitle(l([_mohamed, _ali])), 'عندك زوز مفضلين متصلين قريب منك');
      expect(favoritesChoiceSubtitle(l([_salem, _ali])), 'سالم بعيد عليك، وعلي قريب');
      expect(favoritesChoiceSubtitle(l([_mohamed, _khaled])), 'محمد فاضي، وخالد في مشوار');
      expect(favoritesChoiceSubtitle(l([_salem, _khaled])), 'سالم بعيد عليك، وخالد في مشوار');
      expect(favoritesChoiceSubtitle(l([_mohamed])), 'عندك سائق مفضل متصل قريب منك');
      expect(favoritesChoiceSubtitle(l([_khaled])), 'خالد في مشوار توا');
      expect(favoritesChoiceSubtitle(l([_mohamed, _ali, _khaled])), 'عندك 3 مفضلين، 2 منهم فاضيين');
    });

    test('ringing, missed, accepted, the bubble and the next-ride card', () {
      final two = [FavPick.from(_pick(11, 'محمد', 'ringing'))!, FavPick.from(_pick(12, 'علي', 'ringing'))!];
      expect(favoritesRingingTitle(two), 'يرن عند محمد وعلي…');
      expect(favoritesRingingSubtitle(two), 'مع بعض · اللي يقبل الأول ياخذ الطلب');
      expect(favoritesBubble(two, 14), '⭐ يرن عند الاثنين · 14 ث');
      expect(favoritesMissedTitle(two), 'ما قبلوش، بعتناه للأقرب');
      final hidden = [FavPick.from(_pick(15, null, 'ringing', hidden: true))!];
      expect(favoritesRingingTitle(hidden), 'يرن عند كابتنك المفضل…');
      expect(favoritesBubble(hidden, 9), '⭐ كابتنك المفضل · يرن عنده 9 ث');
      expect(favoritesMissedTitle(hidden), 'ما قبلش، بعتناه للأقرب');
      expect(favoritesMissedSubtitle(1.2), 'طلبك يرن عند أقرب كابتن · على بعد 1.2 كم');
      final busy = FavPick.from(_pick(14, 'خالد', 'accepted', busy: true))!;
      expect(favoritesAcceptedTitle(busy), 'خالد قبل، يجيك بعد مشواره');
      expect(favoritesRingingSubtitle([FavPick.from(_pick(14, 'خالد', 'ringing', busy: true))!]), 'في مشوار · لو قبل، يجيك بعد ما يكمّل مشواره');
      expect(favoriteNextDriverLines({'name': 'علي المصراتي', 'eta_minutes': 12, 'favorite': true}),
          ['⭐ علي قبل، يجيك بعد مشواره', 'يكمّل مشواره ويوصلك في حوالي 12 دقيقة']);
      expect(favoriteNextDriverLines({'name': 'علي', 'eta_minutes': 12, 'favorite': false}), isNull);
    });

    test('the plain Libyan words: none of the words the owner does not want', () {
      final all = [
        favoritesChoiceTitle,
        ...favoritesChoiceHint(2, 2),
        ...favoritesChoiceHint(1, 1),
        ...FavoritesFirst.stepLabels,
        favoritesRingingSubtitle(const []),
        favoritesMissedSubtitle(null),
      ].join(' ');
      for (final word in ['شغال', 'أيوه', 'شو ', 'ماتش']) {
        expect(all.contains(word), isFalse, reason: word);
      }
    });
  });

  group('the choice on the waiting sheet', () {
    testWidgets('shows the favourites, one tick then two, never a third; «ابعث للمحدد 2» rings both together', (t) async {
      await _phone(t);
      final server = _Server([
        _choice([_mohamed, _ali, _hidden]),
      ]);
      final c = FavoritesFirstController('r1', loader: server.load, picker: server.pick);
      await t.pumpWidget(_sheet(c));
      await t.pump();
      expect(find.text('لمين نبعتو طلبك؟'), findsOneWidget);
      expect(find.text('عندك 3 مفضلين متصلين'), findsOneWidget);
      expect(find.text('3.2 كم · يوصلك في حوالي 6 دقايق'), findsOneWidget);
      expect(find.textContaining('كابتنك المفضل'), findsWidgets, reason: 'the captain who hid his name');
      for (final label in FavoritesFirst.stepLabels) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('8'), findsOneWidget, reason: 'the seconds to choose on «لا، للأقرب»');

      await t.tap(find.text('3.2 كم · يوصلك في حوالي 6 دقايق'));
      await t.pump();
      expect(c.selected, [11]);
      expect(find.text('يرن عند الاثنين مع بعض، واللي يقبل الأول ياخذ الطلب'), findsNothing);
      await t.tap(find.text('4 كم · يوصلك في حوالي 8 دقايق'));
      await t.pump();
      expect(c.selected, [11, 12]);
      expect(find.text('يرن عند الاثنين مع بعض، واللي يقبل الأول ياخذ الطلب'), findsOneWidget);
      await t.tap(find.text('2 كم · يوصلك في حوالي 4 دقايق'));
      await t.pump();
      expect(c.selected, [11, 12], reason: 'two at most');
      expect(find.text('تقدر تختار اثنين بالأكثر.'), findsOneWidget);

      server.answers
        ..clear()
        ..add(_choice(const [], seconds: 0, maxPick: 0, picked: [
          _pick(11, 'محمد', 'ringing', seconds: 18),
          _pick(12, 'علي', 'ringing', seconds: 18),
        ]));
      await t.tap(find.text('ابعث للمحدد'));
      await t.pump();
      expect(server.posts, [
        [11, 12]
      ], reason: 'nearest first, in one request: they ring together');
      expect(c.phase, FavPhase.ringing);
      expect(find.text('يرن عند محمد وعلي…'), findsOneWidget);
      expect(find.text('مع بعض · اللي يقبل الأول ياخذ الطلب'), findsOneWidget);
      expect(find.text('20'), findsOneWidget);
      await t.pump(const Duration(seconds: 1));
      expect(find.text('19'), findsOneWidget);
      await t.pump(const Duration(seconds: 2)); // the server's answer
      await t.pump();
      expect(c.ringSecondsLeft, inInclusiveRange(16, 18));
      expect(find.text('يرن عند محمد وعلي…'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('a far favourite in amber words, a busy one in gray with his minutes; one is enough', (t) async {
      await _phone(t);
      final server = _Server([
        _choice([_salem, _khaled]),
      ]);
      final c = FavoritesFirstController('r2', loader: server.load, picker: server.pick);
      await t.pumpWidget(_sheet(c));
      await t.pump();
      expect(find.text('سالم بعيد عليك، وخالد في مشوار'), findsOneWidget);
      expect(find.text('سالم بعيد · 10 كم · حوالي 20 دقيقة'), findsOneWidget);
      expect(find.text('خالد في مشوار · باقي له حوالي 6 دقائق'), findsOneWidget);
      expect(find.text('يوصلك بعد حوالي 17 دقيقة · تقدر تطلبه، وهو يقرر'), findsOneWidget);
      final far = t.widget<Text>(find.text('سالم بعيد · 10 كم · حوالي 20 دقيقة'));
      expect(far.style!.color, const Color(0xffB45309));
      expect(find.byIcon(Icons.schedule_rounded), findsOneWidget);

      server.onPost = (ids) => {'sent': true, 'driver_ids': ids, 'seconds': 20, 'names': ['خالد']};
      await t.tap(find.text('خالد في مشوار · باقي له حوالي 6 دقائق'));
      await t.pump();
      await t.tap(find.text('ابعث للمحدد'));
      await t.pump();
      expect(server.posts, [
        [14]
      ]);
      expect(find.text('يرن عند خالد…'), findsOneWidget);
      expect(find.text('في مشوار · لو قبل، يجيك بعد ما يكمّل مشواره'), findsOneWidget);
      // he took it as his next ride
      server.answers
        ..clear()
        ..add(_choice(const [], seconds: 0, maxPick: 0, picked: [_pick(14, 'خالد', 'accepted', busy: true)]));
      await t.pump(const Duration(seconds: 2));
      await t.pump();
      expect(c.phase, FavPhase.accepted);
      expect(find.text('خالد قبل، يجيك بعد مشواره'), findsOneWidget);
      final asked = server.gets;
      await t.pump(const Duration(seconds: 10));
      expect(server.gets, asked, reason: 'the favourites\' part is over: no more asking');
      await t.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('the server refuses (422): its own words on the card, the choice stays', (t) async {
      await _phone(t);
      final server = _Server([
        _choice([_mohamed]),
      ])
        ..onPost = (_) => {'_error': 'سائقك هذا ما عادش متاح. اختار غيره أو خليها للأقرب.'};
      final c = FavoritesFirstController('r3', loader: server.load, picker: server.pick);
      await t.pumpWidget(_sheet(c));
      await t.pump();
      expect(find.text('اختار سائقك المفضل · '), findsNothing);
      await t.tap(find.text('3.2 كم · يوصلك في حوالي 6 دقايق'));
      await t.pump();
      await t.tap(find.text('ابعث للمحدد'));
      await t.pump();
      await t.pump();
      expect(find.text('سائقك هذا ما عادش متاح. اختار غيره أو خليها للأقرب.'), findsOneWidget);
      expect(c.phase, FavPhase.choosing);

      // an answer that is not the server's words (too many tries): ours
      server.onPost = (_) => {'_error': 'Too Many Attempts.'};
      await t.tap(find.text('ابعث للمحدد'));
      await t.pump();
      await t.pump();
      expect(find.text('ما قدرناش نبعتوله. جرّب مرة ثانية.'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('the seconds end with nothing chosen: the choice goes, the nearest gets it', (t) async {
      await _phone(t);
      final server = _Server([
        _choice([_mohamed, _ali], seconds: 3),
        {'show': false, 'ask_again_in': 5},
      ]);
      final c = FavoritesFirstController('r4', loader: server.load, picker: server.pick);
      await t.pumpWidget(_sheet(c));
      await t.pump();
      expect(find.text('لمين نبعتو طلبك؟'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      await t.tap(find.text('3.2 كم · يوصلك في حوالي 6 دقايق'));
      await t.pump(const Duration(seconds: 1));
      expect(find.text('2'), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
      await t.pump();
      expect(c.phase, FavPhase.none);
      expect(find.text('ابعث للمحدد'), findsNothing);
      expect(c.selected, isEmpty, reason: 'nothing is sent once the time is over');
      await t.pump(const Duration(seconds: 1));
      await t.pump();
      final asked = server.gets;
      await t.pump(const Duration(seconds: 12));
      expect(server.gets, asked, reason: 'the moment is over: no more asking');
      expect(server.posts, isEmpty);
      await t.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('«لا، للأقرب»: the choice goes at once and nothing more is asked', (t) async {
      await _phone(t);
      final server = _Server([
        _choice([_mohamed]),
      ]);
      final skipped = <String>[];
      final c = FavoritesFirstController('r5', loader: server.load, picker: server.pick, skipper: (id) async => skipped.add(id));
      await t.pumpWidget(_sheet(c));
      await t.pump();
      await t.tap(find.text('لا، للأقرب'));
      await t.pump();
      expect(find.text('ابعث للمحدد'), findsNothing);
      expect(skipped, ['r5'], reason: 'the server sends it to the nearest now, not after the rest of the 8 s');
      final asked = server.gets;
      await t.pump(const Duration(seconds: 10));
      expect(server.gets, asked);
      await t.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('they did not take it: «ما قبلوش، بعتناه للأقرب» while the nearest rings, the first bar pink', (t) async {
      await _phone(t);
      final server = _Server([
        _choice(const [], seconds: 0, maxPick: 0, picked: [_pick(11, 'محمد', 'missed'), _pick(12, 'علي', 'declined')]),
      ]);
      final c = FavoritesFirstController('r6', loader: server.load, picker: server.pick);
      await t.pumpWidget(_sheet(c, nearestKm: 1.2, nearestRings: true));
      await t.pump();
      expect(c.phase, FavPhase.missed);
      expect(find.text('ما قبلوش، بعتناه للأقرب'), findsOneWidget);
      expect(find.text('طلبك يرن عند أقرب كابتن · على بعد 1.2 كم'), findsOneWidget);
      final steps = t.widget<WaitingSteps>(find.byType(WaitingSteps));
      expect(steps.firstMissed, isTrue);
      final asked = server.gets;
      await t.pump(const Duration(seconds: 10));
      expect(server.gets, asked, reason: 'never a third favourite: nothing more to ask');
      await t.pumpWidget(const SizedBox());
      c.dispose();
    });

    testWidgets('switched off or nothing to choose: no panel, and the asking stops', (t) async {
      await _phone(t);
      final off = _Server([
        {'show': false},
      ]);
      final c = FavoritesFirstController('r7', loader: off.load, picker: off.pick);
      await t.pumpWidget(_sheet(c));
      await t.pump();
      expect(c.phase, FavPhase.none);
      expect(favoritesSheetHeader(c), isNull);
      await t.pump(const Duration(seconds: 20));
      expect(off.gets, 1, reason: 'the switch is off: asked once');

      // the search has not started yet: asked again as the server says, then shown
      final later = _Server([
        {'show': false, 'ask_again_in': 2},
        _choice([_mohamed]),
      ]);
      final d = FavoritesFirstController('r8', loader: later.load, picker: later.pick);
      await t.pump();
      expect(d.phase, FavPhase.none);
      await t.pump(const Duration(seconds: 2));
      await t.pump();
      expect(d.phase, FavPhase.choosing);

      // not this rider's ride, or the server has it off (404): stop
      final gone = _Server([
        {'_error': 'Not Found'},
      ]);
      final e = FavoritesFirstController('r9', loader: gone.load, picker: gone.pick);
      await t.pump(const Duration(seconds: 20));
      expect(gone.gets, 1);
      expect(e.phase, FavPhase.none);
      await t.pumpWidget(const SizedBox());
      c.dispose();
      d.dispose();
      e.dispose();
    });

    testWidgets('while the first rings he may add the second one', (t) async {
      await _phone(t);
      final server = _Server([
        _choice([_mohamed, _ali], seconds: 0, maxPick: 1, picked: [_pick(11, 'محمد', 'ringing', seconds: 15)]),
      ]);
      final c = FavoritesFirstController('r10', loader: server.load, picker: server.pick);
      await t.pumpWidget(_sheet(c));
      await t.pump();
      expect(find.text('يرن عند محمد…'), findsOneWidget);
      expect(find.text('لو ما قبلش، نبعتوه للأقرب على طول'), findsOneWidget);
      await t.tap(find.text('زيد علي معاه'));
      await t.pump();
      expect(server.posts, [
        [12]
      ]);
      expect(find.text('يرن عند محمد وعلي…'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      c.dispose();
    });
  });

  group('the map', () {
    testWidgets('while he chooses: his favourites\' cars with «⭐ محمد», a tap ticks; far ones are not drawn', (t) async {
      await _phone(t);
      final server = _Server([
        _choice([_mohamed, _salem, _khaled, _hidden]),
      ]);
      final c = FavoritesFirstController('r11', loader: server.load, picker: server.pick);
      final camera = ValueNotifier<CameraPosition?>(const CameraPosition(target: _pickup, zoom: 12.5));
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: c,
            builder: (context, _) => WaitingTurnsScreen(
              search: WaitingSearch.choosing(cars: [
                for (final f in c.favorites)
                  if (f.placed && !f.far) WaitingCar(f.lat!, f.lng!),
              ]),
              camera: camera,
              mapPadding: const EdgeInsets.only(top: 131, bottom: 420),
              pickup: _pickup,
              animate: false,
              header: favoritesSheetHeader(c),
              stepLabels: FavoritesFirst.stepLabels,
              step: 0,
              mapMarks: (view) => FavoritesMapMarks(controller: c, view: view),
            ),
          ),
        ),
      ));
      await t.pump();
      expect(find.byType(FavoriteCarMark), findsNWidgets(3), reason: 'the far one (10 km) is off the map');
      expect(find.text('محمد'), findsOneWidget, reason: 'his name over his car');
      expect(find.text('خالد · في مشوار'), findsOneWidget);
      expect(find.text('سالم'), findsNothing);
      await t.tap(find.text('محمد'));
      await t.pump();
      expect(c.selected, [11], reason: 'a tap on his car ticks him on the card too');
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
      await t.tap(find.text('محمد'));
      await t.pump();
      expect(c.selected, isEmpty);
      expect(find.text('لمين نبعتو طلبك؟'), findsOneWidget, reason: 'the choice is the sheet\'s title');
      await t.pumpWidget(const SizedBox());
      c.dispose();
    });

    test('the choosing search frames the cars and rings nobody', () {
      const s = WaitingSearch.choosing(cars: [WaitingCar(32.38, 15.09)]);
      expect(s.stage, WaitingStage.choose);
      expect(s.ringing, isEmpty);
      expect(s.dimmed, isEmpty);
      expect(s.framed, hasLength(1));
      expect(s.step, 0);
      expect(WaitingSearch.fromRtdb({'v': 1, 'stage': 'choose'}), isNull, reason: 'never from the server');
    });
  });

  group('the home map', () {
    test('map-around: the favourites come even with the car map off; the heart picker\'s choice is dropped', () async {
      chosenFavoriteDriverIds.add(11);
      await HomeCaptainsLoader.around(32.37, 15.09, api: (_, __) async => {
            'enabled': false,
            'favorites': [
              {'driver_id': 11, 'star': true, 'first_name': 'محمد', 'name_hidden': false, 'busy': false, 'free_in_minutes': null, 'busy_text': null, 'lat': 32.38, 'lng': 15.09},
              {'driver_id': 14, 'star': true, 'first_name': null, 'name_hidden': true, 'busy': true, 'free_in_minutes': 6, 'busy_text': 'في رحلة · باقي له حوالي 6 دقائق', 'lat': 32.36, 'lng': 15.08},
            ],
          });
      expect(homeCaptainsInfo.value, isNull);
      expect(homeFavorites.value, hasLength(2));
      expect(chosenFavoriteDriverIds, isEmpty, reason: 'the choice is made after booking where this is on');
      final busy = homeFavorites.value![1];
      expect(FavoriteStarPin.lines(homeFavorites.value![0]), ['⭐ محمد']);
      expect(FavoriteStarPin.lines(busy), ['⭐ · في مشوار', 'باقي له حوالي 6 دقائق'], reason: 'the star alone: he hid his name');
      final anchor = FavoriteStarPin.anchorY(FavoriteStarPin.lines(busy));
      expect(anchor, inExclusiveRange(0.5, 1.0), reason: 'the car is in the ring under the label');

      // switched off in this city: no stars, and the heart picker is back
      await HomeCaptainsLoader.around(32.50, 15.09, api: (_, __) async => {'enabled': false});
      expect(homeFavorites.value, isNull);
    });

    testWidgets('the star takes the place of his car, at the same spot; a busy one at the server\'s place', (t) async {
      final favorites = [
        FavCaptain.from({'driver_id': 11, 'first_name': 'محمد', 'busy': false, 'lat': 32.38, 'lng': 15.09})!,
        FavCaptain.from({'driver_id': 14, 'first_name': 'خالد', 'busy': true, 'busy_text': 'في رحلة', 'lat': 32.36, 'lng': 15.08})!,
      ];
      final base = {
        const Marker(markerId: MarkerId('car#11#taxi'), position: LatLng(32.3811, 15.0911)),
        const Marker(markerId: MarkerId('car#20#taxi'), position: LatLng(32.39, 15.10)),
        const Marker(markerId: MarkerId('pickup'), position: _pickup),
      };
      await t.runAsync(() async {
        // (the pictures are made for real: outside the test's fake clock)
        expect(FavoriteMapPins.merge(base, favorites, 3), base, reason: 'nothing changes until the pictures are made');
        for (var i = 0; i < 50 && FavoriteMapPins.markers(favorites, base, 3).length < 2; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
      final merged = FavoriteMapPins.merge(base, favorites, 3);
      final ids = merged.map((m) => m.markerId.value).toSet();
      expect(ids, {'car#20#taxi', 'pickup', 'fav#11', 'fav#14'});
      expect(merged.firstWhere((m) => m.markerId.value == 'fav#11').position, const LatLng(32.3811, 15.0911));
      expect(merged.firstWhere((m) => m.markerId.value == 'fav#14').position, const LatLng(32.36, 15.08));
      expect(FavoriteMapPins.merge(base, null, 3), base);
    });
  });
}
