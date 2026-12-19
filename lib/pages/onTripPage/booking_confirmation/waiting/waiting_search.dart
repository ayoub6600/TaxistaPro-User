/// The rider's waiting screen while a «واحد واحد» ride looks for a captain
/// (design approved by the owner 2026-12-03).
///
/// The server writes one small child, `requests/<id>/search`, only when
/// something changes (SearchSignal.php):
///
///   turn      {v: 1, stage: turn, turn: 1|2, seconds, until (unix s),
///              car: {lat, lng, bearing}, km, min, others: [cars],
///              busy: minutes left of the trip he is on (he finishes it, then comes)}
///   everyone  {v: 1, stage: everyone, count, cars: [cars that have it],
///              others: [near cars that do not]}
///   accepted  {v: 1, stage: accepted, car, km, min}
///
/// Places only: never a captain's id, name, photo, phone or plate. No child
/// (a ride with offers, another dispatch mode, an older server) or one this app
/// cannot read: [WaitingSearch.fromRtdb] is null and today's screen stays.
library;

import 'dart:math' as math;

/// [choose] never comes from the server: the app shows it while the line waits for the rider to
/// send his ride to his favourites («الكابتن المفضل أول», [WaitingSearch.choosing]).
enum WaitingStage { turn, everyone, accepted, choose }

/// Where a car is on the map, and where it heads (degrees).
class WaitingCar {
  const WaitingCar(this.lat, this.lng, [this.bearing = 0]);

  final double lat;
  final double lng;
  final double bearing;

  static WaitingCar? from(Object? value) {
    if (value is! Map) return null;
    final lat = _num(value['lat']);
    final lng = _num(value['lng']);
    if (lat == null || lng == null || lat.abs() > 90 || lng.abs() > 180 || (lat == 0 && lng == 0)) {
      return null;
    }
    return WaitingCar(lat, lng, _num(value['bearing']) ?? 0);
  }

  @override
  bool operator ==(Object other) =>
      other is WaitingCar && other.lat == lat && other.lng == lng && other.bearing == bearing;

  @override
  int get hashCode => Object.hash(lat, lng, bearing);
}

class WaitingSearch {
  const WaitingSearch({
    required this.stage,
    this.turn = 0,
    this.seconds = 0,
    this.until = 0,
    this.car,
    this.km,
    this.minutes,
    this.busy,
    this.others = const [],
    this.count = 0,
    this.cars = const [],
  });

  /// The contract this app reads; a newer one keeps today's screen.
  static const version = 1;

  /// «لمين نبعتو طلبك؟»: nothing rings yet; [cars] are the favourites the map shows (their marks
  /// are drawn by the favourites' own layer, the camera frames them with the rider).
  const WaitingSearch.choosing({List<WaitingCar> cars = const []}) : this(stage: WaitingStage.choose, cars: cars);

  final WaitingStage stage;

  /// 1 = the nearest captain, 2 = the next one.
  final int turn;

  /// The whole turn, and when it ends (server unix seconds).
  final int seconds;
  final int until;

  /// The car whose phone rings (a turn), or the captain who accepted.
  final WaitingCar? car;
  final double? km;
  final int? minutes;

  /// The captain is finishing a trip near the rider (owner 2026-12-12): its minutes left. Null = he is free.
  final int? busy;

  /// Near cars the request has not reached (or that do not have it): dimmed.
  final List<WaitingCar> others;

  /// The all-captains stage: how many captains have it, and their cars.
  final int count;
  final List<WaitingCar> cars;

  static WaitingSearch? fromRtdb(Object? value) {
    if (value is! Map) return null;
    if (_num(value['v'])?.toInt() != version) return null;
    final others = _cars(value['others']);
    switch (value['stage']) {
      case 'turn':
        final turn = _num(value['turn'])?.toInt() ?? 0;
        final seconds = _num(value['seconds'])?.toInt() ?? 0;
        final until = _num(value['until'])?.toInt() ?? 0;
        if (turn < 1 || seconds < 1 || until <= 0) return null;
        return WaitingSearch(
          stage: WaitingStage.turn,
          turn: turn,
          seconds: seconds,
          until: until,
          car: WaitingCar.from(value['car']),
          km: _num(value['km']),
          minutes: _num(value['min'])?.toInt(),
          busy: _num(value['busy'])?.toInt(),
          others: others,
        );
      case 'everyone':
        return WaitingSearch(
          stage: WaitingStage.everyone,
          count: math.max(0, _num(value['count'])?.toInt() ?? 0),
          cars: _cars(value['cars']),
          others: others,
        );
      case 'accepted':
        return WaitingSearch(
          stage: WaitingStage.accepted,
          car: WaitingCar.from(value['car']),
          km: _num(value['km']),
          minutes: _num(value['min'])?.toInt(),
        );
    }
    return null;
  }

  /// The same search after a captain accepted it: his car if the server named
  /// it, else the car whose turn it was (only he could take it then), else
  /// [where] (his place once the app follows him), else no car.
  WaitingSearch accepted({WaitingCar? where}) {
    if (stage == WaitingStage.accepted) {
      return car != null || where == null ? this : WaitingSearch(stage: WaitingStage.accepted, car: where, km: km, minutes: minutes);
    }
    final winner = stage == WaitingStage.turn && car != null ? car : where;
    return WaitingSearch(
      stage: WaitingStage.accepted,
      car: winner,
      km: stage == WaitingStage.turn ? km : null,
      minutes: stage == WaitingStage.turn ? minutes : null,
    );
  }

  /// The seconds left of the turn at [now] (the bubble «يرن عنده · 14 ث»).
  int secondsLeft(DateTime now) => (until - now.millisecondsSinceEpoch / 1000).ceil().clamp(0, seconds);

  /// 1 → 0 as the turn drains (the ring around the car), smooth.
  double fractionLeft(DateTime now) {
    if (stage != WaitingStage.turn || seconds <= 0) return 0;
    return ((until - now.millisecondsSinceEpoch / 1000) / seconds).clamp(0.0, 1.0);
  }

  /// The 4-step bar: 0 أقرب كابتن · 1 اللي بعده · 2 كل الكباتن · 3 قبول.
  /// Accepted lights every bar (4).
  int get step => switch (stage) {
        WaitingStage.turn => turn <= 1 ? 0 : 1,
        WaitingStage.everyone => 2,
        WaitingStage.accepted => 4,
        WaitingStage.choose => 0,
      };

  /// The cars that ring now (pulsing circles).
  List<WaitingCar> get ringing => switch (stage) {
        WaitingStage.turn => [if (car != null) car!],
        WaitingStage.everyone => cars,
        WaitingStage.accepted || WaitingStage.choose => const [],
      };

  /// The cars shown dimmed.
  List<WaitingCar> get dimmed => stage == WaitingStage.accepted ? const [] : others;

  /// What the camera frames with the rider: the ringing car, every car that has
  /// it, or the winner.
  List<WaitingCar> get framed => switch (stage) {
        WaitingStage.turn => [if (car != null) car!],
        WaitingStage.everyone => cars.isNotEmpty ? cars : others,
        WaitingStage.accepted => [if (car != null) car!],
        WaitingStage.choose => cars,
      };

  /// Changes when the camera should move (a new turn, everyone, more cars).
  String get scene => '${stage.name}:$turn:$until:${framed.length}:${car?.lat}:${car?.lng}';

  String title({bool rtl = true}) => switch (stage) {
        WaitingStage.turn when busy != null => rtl ? 'طلبك يرن عند كابتن يكمّل في مشوار قريب منك' : 'Ringing a captain finishing a trip near you',
        WaitingStage.turn => turn <= 1
            ? (rtl ? 'طلبك يرن عند أقرب كابتن' : 'Ringing the nearest captain')
            : (rtl ? 'طلبك يرن عند الكابتن اللي بعده' : 'Ringing the next captain'),
        WaitingStage.everyone => rtl ? 'طلبك عند كل الكباتن القريبين' : 'All nearby captains see your request',
        WaitingStage.accepted => rtl ? 'قبل طلبك وجاي لك' : 'Accepted, on the way to you',
        WaitingStage.choose => rtl ? 'لمين نبعتو طلبك؟' : 'Who gets your request?',
      };

  /// «على بعد 1.2 كم · يوصلك في 4 دقايق», «أول واحد يقبل ياخذ الرحلة»,
  /// «يوصلك في 4 دقايق · 1.2 كم»; empty when the distance is unknown.
  String subtitle({bool rtl = true}) {
    if (stage == WaitingStage.everyone) {
      return rtl ? 'أول واحد يقبل ياخذ المشوار' : 'The first to accept takes the ride';
    }
    if (stage == WaitingStage.choose) return '';
    final k = km;
    final m = minutes;
    final b = busy;
    if (stage == WaitingStage.turn && b != null) {
      final left = rtl ? 'باقيله ${waitingMinutes(b)}' : '$b min left';
      return m == null ? left : '$left · ${rtl ? 'يوصلك في ${waitingMinutes(m)}' : '$m min to you'}';
    }
    if (k == null || m == null) return '';
    if (stage == WaitingStage.turn) {
      return rtl ? 'على بعد ${waitingKm(k)} كم · يوصلك في ${waitingMinutes(m)}' : '${waitingKm(k)} km away · $m min to you';
    }
    return rtl ? 'يوصلك في ${waitingMinutes(m)} · ${waitingKm(k)} كم' : '$m min to you · ${waitingKm(k)} km';
  }

  /// «5 كباتن يشوفوه تو» at the all-captains stage; null otherwise or for nobody.
  String? chip({bool rtl = true}) {
    if (stage != WaitingStage.everyone || count <= 0) return null;
    if (!rtl) return count == 1 ? '1 captain sees it now' : '$count captains see it now';
    return switch (count) {
      1 => 'كابتن واحد يشوفه تو',
      2 => 'كابتنين يشوفوه تو',
      <= 10 => '$count كباتن يشوفوه تو',
      _ => '$count كابتن يشوفوه تو',
    };
  }

  /// «يرن عنده · 14 ث»
  static String bubble(int secondsLeft, {bool rtl = true}) => rtl ? 'يرن عنده · $secondsLeft ث' : 'Ringing · ${secondsLeft}s';
}

/// «1.2» under 10 km («5», not «5.0»), «12» from 10 km.
String waitingKm(double km) {
  final tenths = (km * 10).round();
  return km >= 10 || tenths % 10 == 0 ? (tenths / 10).round().toString() : (tenths / 10).toStringAsFixed(1);
}

/// «دقيقة», «دقيقتين», «4 دقايق», «12 دقيقة».
String waitingMinutes(int minutes) => switch (minutes) {
      <= 1 => 'دقيقة',
      2 => 'دقيقتين',
      <= 10 => '$minutes دقايق',
      _ => '$minutes دقيقة',
    };

double? _num(Object? value) => value is num ? value.toDouble() : double.tryParse('${value ?? ''}');

/// Firebase hands a list back as a List, or as a Map when it has gaps.
List<WaitingCar> _cars(Object? value) {
  final items = value is List
      ? value
      : value is Map
          ? (value.entries.toList()..sort((a, b) => (int.tryParse('${a.key}') ?? 0).compareTo(int.tryParse('${b.key}') ?? 0)))
              .map((e) => e.value)
              .toList()
          : const [];
  return items.map(WaitingCar.from).whereType<WaitingCar>().toList(growable: false);
}
