/// «الكابتن المفضل أول» (owner 2026-12-04, board approved): right after booking the rider has a few
/// seconds (the server's `seconds_left`, 8) to send his ride to one favourite captain, or to two
/// ringing together (`ring_seconds`, 20); the first to accept takes it. Nothing chosen, or nobody
/// accepted: the nearest captain, as today, and never a third favourite.
///
/// The server (api/v1/request/{id}/favorites) decides everything: who is listed (nearest first, up
/// to 15 km, «بعيد · حوالي N دقيقة» past 8 km, a captain on a trip in gray with «باقي له N
/// دقائق»), how long the line waits, and it only waits for an app that says `favorites_first` with
/// its device token. This file reads its answers and keeps the rider's choice; the widgets are in
/// favorites_first_card.dart and the map's stars in favorite_map_pins.dart.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../pages/onTripPage/booking_confirmation/waiting/waiting_search.dart' show waitingKm, waitingMinutes;

/// What this app tells the server with its device token: it shows the choice while searching.
class FavoritesFirst {
  static const feature = 'favorites_first';

  /// Said instead of the name when the captain hid it.
  static const hiddenName = 'كابتنك المفضل';

  /// The 4-step bar once the rider's favourites are part of the search.
  static const stepLabels = ['كابتنك المفضل', 'الأقرب', 'كل الكباتن', 'قبول'];
  static const stepLabelsEn = ['Your favourite', 'Nearest', 'Everyone', 'Accepted'];

  /// said to «احكي مع تاكسيستا» before booking (owner 2026-12-15): his favourite first (its id) or no (0);
  /// the search's choice then happens by itself, once
  static int? _voice;
  static DateTime? _voiceAt;

  static void voice(int? driverId) {
    _voice = driverId;
    _voiceAt = driverId == null ? null : DateTime.now();
  }

  static bool get hasVoice => _voice != null;

  static int? takeVoice() {
    final id = _voice, at = _voiceAt;
    voice(null);
    if (id == null || at == null || DateTime.now().difference(at) > const Duration(minutes: 3)) return null;
    return id;
  }
}

int? _int(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');
double? _double(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
bool _bool(Object? v) => v == true || v == 1 || '$v' == '1' || '$v' == 'true';
String? _text(Object? v) {
  final s = v?.toString().trim();
  return s == null || s.isEmpty || s == 'null' ? null : s;
}

/// The name to show: the first name, or «كابتنك المفضل» when the captain hid it.
String favoriteName(Object? firstName, {bool hidden = false}) {
  final name = hidden ? null : _text(firstName);
  return name ?? FavoritesFirst.hiddenName;
}

/// One favourite in the list (`favorites[]`), nearest first as the server sends them.
class FavCaptain {
  const FavCaptain({
    required this.id,
    this.firstName,
    this.nameHidden = false,
    this.photo,
    this.rating,
    this.car,
    this.km,
    this.eta,
    this.far = false,
    this.farMinutes,
    this.farText,
    this.busy = false,
    this.freeIn,
    this.busyText,
    this.lat,
    this.lng,
    this.picked = false,
    this.status,
  });

  final int id;
  final String? firstName;
  final bool nameHidden;
  final String? photo;
  final double? rating;
  final String? car;
  final double? km;
  final int? eta;
  final bool far;
  final int? farMinutes;
  final String? farText;
  final bool busy;
  final int? freeIn;
  final String? busyText;
  final double? lat;
  final double? lng;
  final bool picked;
  final String? status;

  static FavCaptain? from(Object? value) {
    if (value is! Map) return null;
    final id = _int(value['driver_id']);
    if (id == null || id <= 0) return null;
    final lat = _double(value['lat']);
    final lng = _double(value['lng']);
    final placed = lat != null && lng != null && lat.abs() <= 90 && lng.abs() <= 180 && !(lat == 0 && lng == 0);
    return FavCaptain(
      id: id,
      firstName: _text(value['first_name']),
      nameHidden: _bool(value['name_hidden']),
      photo: _text(value['photo']),
      rating: _double(value['rating']),
      car: _text(value['car']),
      km: _double(value['distance_km']),
      eta: _int(value['eta_minutes']),
      far: _bool(value['far']),
      farMinutes: _int(value['far_minutes']),
      farText: _text(value['far_text']),
      busy: _bool(value['busy']),
      freeIn: _int(value['free_in_minutes']),
      busyText: _text(value['busy_text'])?.replaceAll('في رحلة', 'في مشوار'), // the server still says «رحلة»
      lat: placed ? lat : null,
      lng: placed ? lng : null,
      picked: _bool(value['picked']),
      status: _text(value['status']),
    );
  }

  /// «محمد», or «كابتنك المفضل» when he hid his name.
  String get name => favoriteName(firstName, hidden: nameHidden);

  bool get placed => lat != null && lng != null;

  /// The row's line: «3.2 كم · يوصلك في حوالي 6 دقايق», «محمد بعيد · 11 كم · حوالي 20 دقيقة» or
  /// «علي في رحلة · باقي له حوالي 6 دقائق» (the server's own words for far and busy).
  String get line {
    if (busy) return '$name ${busyText ?? 'في مشوار'}';
    final distance = km == null ? null : '${waitingKm(km!)} كم';
    if (far) {
      final server = farText;
      if (server != null) {
        // «بعيد · حوالي 20 دقيقة» → «محمد بعيد · 11 كم · حوالي 20 دقيقة»
        final cut = server.indexOf(' · ');
        if (cut > 0 && distance != null) return '$name ${server.substring(0, cut)} · $distance${server.substring(cut)}';
        return '$name $server';
      }
      final m = farMinutes ?? eta;
      return [
        '$name بعيد',
        if (distance != null) distance,
        if (m != null) 'حوالي ${waitingMinutes(m)}',
      ].join(' · ');
    }
    return [
      if (distance != null) distance,
      if (eta != null) 'يوصلك في حوالي ${waitingMinutes(eta!)}',
    ].join(' · ');
  }

  /// Under a busy favourite: when he could reach the rider, and that the choice is his.
  String? get note {
    if (!busy) return null;
    return eta != null ? 'يوصلك بعد حوالي ${waitingMinutes(eta!)} · تقدر تطلبه، وهو يقرر' : 'تقدر تطلبه، وهو يقرر';
  }
}

/// A favourite the rider sent it to (`picked[]`): ringing | accepted | declined | missed | unavailable | lost.
class FavPick {
  const FavPick({required this.id, this.firstName, this.nameHidden = false, this.status = 'ringing', this.busy = false, this.secondsLeft = 0});

  final int id;
  final String? firstName;
  final bool nameHidden;
  final String status;
  final bool busy;
  final int secondsLeft;

  static FavPick? from(Object? value) {
    if (value is! Map) return null;
    final id = _int(value['driver_id']);
    if (id == null || id <= 0) return null;
    return FavPick(
      id: id,
      firstName: _text(value['first_name']),
      nameHidden: _bool(value['name_hidden']),
      status: _text(value['status']) ?? 'ringing',
      busy: _bool(value['busy']),
      secondsLeft: (_int(value['seconds_left']) ?? 0).clamp(0, 600),
    );
  }

  String get name => favoriteName(firstName, hidden: nameHidden);
  bool get ringing => status == 'ringing';
  bool get accepted => status == 'accepted';
}

/// «محمد وعلي», «محمد», «الاثنين» when both hid their names.
String favoriteNames(List<FavPick> picks) {
  if (picks.length >= 2 && picks.every((p) => p.nameHidden || p.firstName == null)) return 'الاثنين';
  return picks.map((p) => p.name).join(' و');
}

/// Where the rider is with his favourites.
enum FavPhase {
  /// nothing to show (switched off, nobody to choose, or he let it go)
  none,

  /// the list with the seconds to choose
  choosing,

  /// one or two favourites have it now
  ringing,

  /// a favourite took it (a busy one: as his next ride)
  accepted,

  /// they did not take it: the nearest has it now
  missed,
}

typedef FavLoader = Future<Map<String, dynamic>?> Function(String rideId);
typedef FavPicker = Future<Map<String, dynamic>?> Function(String rideId, List<int> driverIds);
typedef FavSkipper = Future<void> Function(String rideId);

/// The rider's favourites for one searching ride: asks the server when it says to (`ask_again_in`),
/// counts the seconds down on the phone, keeps what he ticked (two at most) and sends it.
class FavoritesFirstController extends ChangeNotifier {
  FavoritesFirstController(this.rideId, {required this.loader, required this.picker, this.skipper, bool start = true}) {
    if (start) unawaited(refresh());
  }

  final String rideId;
  final FavLoader loader;
  final FavPicker picker;

  /// «لا، للأقرب» on the server (null: the card only goes, the line waits out its seconds)
  final FavSkipper? skipper;

  /// How long to keep asking a server that has shown nothing yet (the search may not have started).
  static const maxQuietPolls = 10;

  Map<String, dynamic>? _data;
  List<FavCaptain> _favorites = const [];
  List<FavPick> _picked = const [];
  final List<int> _selected = [];
  int? _left; // the seconds to choose, null when the line is not waiting
  int _holdSeconds = 8;
  int _ringLeft = 0;
  bool _holdOver = false;
  bool _over = false;
  bool _dismissed = false;
  bool _sending = false;
  bool _closed = false;
  bool _disposed = false;
  bool _everShown = false;
  int _quietPolls = 0;
  String? _error;
  Timer? _poll;
  Timer? _tick;

  bool get shown => _data?['show'] == true;
  bool get canPick => _bool(_data?['can_pick']);
  int get maxPick => (_int(_data?['max_pick']) ?? 0).clamp(0, 2);
  int get ringSeconds => (_int(_data?['ring_seconds']) ?? 20).clamp(1, 120);
  List<FavCaptain> get favorites => _favorites;
  List<FavPick> get picked => _picked;
  List<int> get selected => List.unmodifiable(_selected);
  bool isSelected(int id) => _selected.contains(id);
  bool get sending => _sending;
  String? get error => _error;

  /// The seconds left to choose; null when the server is not holding the line (no countdown).
  int? get secondsLeft => _left;
  int get ringSecondsLeft => _ringLeft;

  /// The whole time to choose (the ring around the seconds).
  int get holdSeconds => _holdSeconds;

  /// The favourites still to add while the first one rings (two at most).
  List<FavCaptain> get addable => phase == FavPhase.ringing && canPick && maxPick > 0
      ? _favorites.where((f) => !_picked.any((p) => p.id == f.id)).toList()
      : const [];

  FavPhase get phase {
    if (_over) return FavPhase.none;
    if (_picked.any((p) => p.ringing)) return FavPhase.ringing;
    if (_picked.any((p) => p.accepted)) return FavPhase.accepted;
    if (_picked.isNotEmpty) return FavPhase.missed;
    if (_dismissed || _holdOver || !shown || !canPick || _favorites.isEmpty) return FavPhase.none;
    return FavPhase.choosing;
  }

  /// The favourites part of this search: the bar starts with «كابتنك المفضل».
  bool get involved => phase != FavPhase.none;

  /// He ticks or unticks a favourite (on the card or his car on the map). Returns false when he
  /// already has the most he may send to; the card then says so.
  bool toggle(int driverId) {
    if (phase != FavPhase.choosing || _sending) return false;
    _error = null;
    if (_selected.remove(driverId)) {
      notifyListeners();
      return true;
    }
    final most = maxPick <= 0 ? 2 : maxPick;
    if (_selected.length >= most) {
      _error = most == 1 ? 'تقدر تختار واحد بس.' : 'تقدر تختار اثنين بالأكثر.';
      notifyListeners();
      return false;
    }
    if (!_favorites.any((f) => f.id == driverId)) return false;
    _selected.add(driverId);
    notifyListeners();
    return true;
  }

  /// «لا، للأقرب»: the card goes and the server sends it to the nearest now (a server without the
  /// skip sends it when its seconds are over).
  void dismiss() {
    final waiting = _left != null && _picked.isEmpty;
    _dismissed = true;
    _selected.clear();
    _close();
    notifyListeners();
    if (waiting && skipper != null) unawaited(skipper!(rideId));
  }

  /// «ابعث للمحدد»: the ticked ones, nearest first.
  Future<bool> send() => _sendTo([
        for (final f in _favorites)
          if (_selected.contains(f.id)) f.id,
      ]);

  /// While the first rings: one more favourite.
  Future<bool> add(int driverId) => _sendTo([driverId]);

  Future<bool> _sendTo(List<int> ids) async {
    if (ids.isEmpty || _sending || _disposed) return false;
    _sending = true;
    _error = null;
    notifyListeners();
    Map<String, dynamic>? r;
    try {
      r = await picker(rideId, ids);
    } catch (_) {
      r = null;
    }
    if (_disposed) return false;
    _sending = false;
    if (r == null || r.containsKey('_error')) {
      final message = _text(r?['_error']);
      // the server's Arabic words (422); anything else (too many tries, a server error) in ours
      final arabic = message != null && RegExp(r'[\u0600-\u06FF]').hasMatch(message);
      _error = arabic ? message : 'ما قدرناش نبعتوله. جرّب مرة ثانية.';
      notifyListeners();
      unawaited(refresh());
      return false;
    }
    // ringing now, before the server's next answer
    final sent = (r['driver_ids'] as List?)?.map(_int).whereType<int>().toList() ?? ids;
    final seconds = _int(r['seconds']) ?? ringSeconds;
    _picked = [
      ..._picked,
      for (final id in sent)
        if (!_picked.any((p) => p.id == id))
          FavPick(
            id: id,
            firstName: _favorites.where((f) => f.id == id).firstOrNull?.firstName,
            nameHidden: _favorites.where((f) => f.id == id).firstOrNull?.nameHidden ?? false,
            busy: _favorites.where((f) => f.id == id).firstOrNull?.busy ?? false,
            secondsLeft: seconds,
          ),
    ];
    _ringLeft = seconds;
    _selected.clear();
    _left = null;
    _closed = false;
    _ticking();
    _schedule(2);
    notifyListeners();
    return true;
  }

  /// Asks the server now (also when the seconds on the phone are over).
  Future<void> refresh() async {
    if (_disposed || _closed) return;
    _poll?.cancel();
    Map<String, dynamic>? d;
    try {
      d = await loader(rideId);
    } catch (_) {
      d = null;
    }
    if (_disposed || _closed) return;
    if (d == null) {
      // no answer (weak internet): try again a little later, not for ever
      if (++_quietPolls > maxQuietPolls) return _close();
      return _schedule(4);
    }
    if (d.containsKey('_error')) return _close(); // not this rider's, or the server has it off
    _apply(d);
  }

  void _apply(Map<String, dynamic> d) {
    final before = phase;
    _data = d;
    final again = _int(d['ask_again_in']);
    if (d['show'] != true) {
      // nothing to choose (yet): the search may not have started; keep asking only for a while. Once
      // shown, it means the moment is over (the line went on, a captain took it, or it was cancelled).
      if (_everShown) _over = true;
      _favorites = const [];
      _selected.clear();
      _left = null;
      if (again == null || _everShown || ++_quietPolls > maxQuietPolls) {
        _close();
      } else {
        _schedule(again);
      }
      if (before != phase) notifyListeners();
      return;
    }
    _everShown = true;
    _favorites = ((d['favorites'] as List?) ?? const []).map(FavCaptain.from).whereType<FavCaptain>().toList(growable: false);
    final serverPicked = ((d['picked'] as List?) ?? const []).map(FavPick.from).whereType<FavPick>().toList(growable: false);
    // the server's list wins; one just sent that it does not list yet keeps ringing on the phone
    _picked = [
      ...serverPicked,
      for (final p in _picked)
        if (p.ringing && !serverPicked.any((s) => s.id == p.id)) p,
    ];
    _selected.removeWhere((id) => !_favorites.any((f) => f.id == id && !f.picked));
    final seconds = _int(d['seconds_left']) ?? 0;
    if (_picked.isEmpty && seconds > 0) {
      // the whole time: what the server said first (later answers only count down)
      if (_left == null || seconds > _holdSeconds) _holdSeconds = seconds;
      _left = seconds;
    } else if (_left != null && seconds <= 0 && _picked.isEmpty) {
      _holdOver = true; // the line went on: too late to choose
      _left = null;
    }
    final ringing = _picked.where((p) => p.ringing).map((p) => p.secondsLeft).fold<int>(0, (a, b) => a > b ? a : b);
    if (ringing > 0) _ringLeft = ringing;
    if (phase == FavPhase.choosing && FavoritesFirst.hasVoice) {
      final id = FavoritesFirst.takeVoice();
      if (id == 0) return dismiss(); // «لا»: the nearest at once
      if (id != null && _favorites.any((f) => f.id == id && !f.picked)) {
        _selected
          ..clear()
          ..add(id);
        unawaited(send());
      }
    }
    final now = phase;
    if (now == FavPhase.missed || now == FavPhase.accepted) {
      _close(); // the end of the favourites' part: nothing more to ask
    } else if (now == FavPhase.none && _everShown && _picked.isEmpty && !canPick) {
      _close();
    } else {
      _schedule(again ?? 3);
    }
    _ticking();
    notifyListeners();
  }

  void _ticking() {
    final counting = (phase == FavPhase.choosing && _left != null) || phase == FavPhase.ringing;
    if (!counting) {
      _tick?.cancel();
      _tick = null;
      return;
    }
    _tick ??= Timer.periodic(const Duration(seconds: 1), (_) => _second());
  }

  void _second() {
    if (_disposed) return;
    final p = phase;
    if (p == FavPhase.choosing && _left != null) {
      _left = _left! - 1;
      if (_left! <= 0) {
        // the seconds are over: the card goes, the server sends it to the nearest
        _left = null;
        _holdOver = true;
        _selected.clear();
        _tick?.cancel();
        _tick = null;
        _closed = false;
        _schedule(1);
      }
      notifyListeners();
      return;
    }
    if (p == FavPhase.ringing) {
      if (_ringLeft > 0) {
        _ringLeft--;
        if (_ringLeft == 0) _schedule(1); // the server says who took it, or that they did not
        notifyListeners();
      }
      return;
    }
    _tick?.cancel();
    _tick = null;
  }

  void _schedule(int seconds) {
    if (_disposed || _closed) return;
    _poll?.cancel();
    _poll = Timer(Duration(seconds: seconds.clamp(1, 10)), () => unawaited(refresh()));
  }

  void _close() {
    _closed = true;
    _poll?.cancel();
    _poll = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _poll?.cancel();
    _tick?.cancel();
    super.dispose();
  }
}

// ---------------------------------------------------------------- the words (board «أ»)

/// The choice's title.
const favoritesChoiceTitle = 'لمين نبعتو طلبك؟';

/// Under the title: who is there, as the board says it («عندك زوز مفضلين متصلين قريب منك»,
/// «محمد بعيد عليك، وعلي قريب», «محمد فاضي، وعلي في رحلة»).
String favoritesChoiceSubtitle(List<FavCaptain> list) {
  if (list.isEmpty) return '';
  String kind(FavCaptain f) => f.busy ? 'busy' : (f.far ? 'far' : 'near');
  if (list.length == 1) {
    final f = list.first;
    if (f.busy) return '${f.name} في مشوار توا';
    if (f.far) return '${f.name} بعيد عليك شوية';
    return f.nameHidden ? 'كابتنك المفضل متصل قريب منك' : 'عندك سائق مفضل متصل قريب منك';
  }
  if (list.length == 2 && !list.any((f) => f.nameHidden)) {
    final by = {for (final f in list) kind(f): f};
    if (by.length == 2) {
      final near = by['near'], far = by['far'], busy = by['busy'];
      if (far != null && near != null) return '${far.name} بعيد عليك، و${near.name} قريب';
      if (near != null && busy != null) return '${near.name} فاضي، و${busy.name} في مشوار';
      return '${far!.name} بعيد عليك، و${busy!.name} في مشوار';
    }
    if (by.keys.single == 'busy') return 'الاثنين في مشوار توا';
    if (by.keys.single == 'far') return 'الاثنين بعاد عليك شوية';
  }
  final free = list.where((f) => !f.busy).length;
  if (free == list.length) return list.length == 2 ? 'عندك زوز مفضلين متصلين قريب منك' : 'عندك ${list.length} مفضلين متصلين';
  return 'عندك ${list.length} مفضلين، ${free == 0 ? 'كلهم في مشوار' : '$free منهم فاضيين'}';
}

/// «اختار واحد أو الاثنين · تقدر تختار من الخريطة كمان» (the second part in blue).
List<String> favoritesChoiceHint(int count, int maxPick) => count <= 1 || maxPick <= 1
    ? ['اختار سائقك المفضل', 'تقدر تختاره من الخريطة كمان']
    : ['اختار واحد أو الاثنين', 'تقدر تختار من الخريطة كمان'];

/// While they ring: «يرن عند محمد وعلي…».
String favoritesRingingTitle(List<FavPick> ringing) => 'يرن عند ${favoriteNames(ringing)}…';

String favoritesRingingSubtitle(List<FavPick> ringing) {
  if (ringing.length >= 2) return 'مع بعض · اللي يقبل الأول ياخذ الطلب';
  if (ringing.isNotEmpty && ringing.first.busy) return 'في مشوار · لو قبل، يجيك بعد ما يكمّل مشواره';
  return 'لو ما قبلش، نبعتوه للأقرب على طول';
}

/// They did not take it: «ما قبلوش، بعتناه للأقرب».
String favoritesMissedTitle(List<FavPick> picked) => picked.length >= 2 ? 'ما قبلوش، بعتناه للأقرب' : 'ما قبلش، بعتناه للأقرب';

/// «طلبك يرن عند أقرب كابتن · على بعد 1.2 كم».
String favoritesMissedSubtitle(double? km) =>
    km == null ? 'طلبك يرن عند أقرب كابتن' : 'طلبك يرن عند أقرب كابتن · على بعد ${waitingKm(km)} كم';

/// A favourite on a trip took it as his next ride: «علي قبل، يجيك بعد رحلته».
String favoritesAcceptedTitle(FavPick pick) => pick.busy ? '${pick.name} قبل، يجيك بعد مشواره' : '${pick.name} قبل طلبك';

/// The bubble over the ringing car: «⭐ محمد · يرن عنده 14 ث», «⭐ يرن عند الاثنين · 14 ث».
String favoritesBubble(List<FavPick> ringing, int secondsLeft) => ringing.length >= 2
    ? '⭐ يرن عند الاثنين · $secondsLeft ث'
    : '⭐ ${ringing.isEmpty ? FavoritesFirst.hiddenName : ringing.first.name} · يرن عنده $secondsLeft ث';

/// The map's label over a favourite's car: «⭐ محمد», «⭐ علي · في رحلة»; the star alone when the
/// captain hid his name from the map.
String favoritesMapLabel(FavCaptain f) {
  final who = f.nameHidden || f.firstName == null ? '⭐' : '⭐ ${f.firstName}';
  return f.busy ? '$who · في مشوار' : who;
}

/// The rider's card once his favourite on a trip took the ride as his next one (the ride's
/// `next_driver` with `favorite`): «⭐ علي قبل، يجيك بعد رحلته»; null for any other next driver.
List<String>? favoriteNextDriverLines(Map? next) {
  if (next == null || !_bool(next['favorite'])) return null;
  final first = _text(next['name'])?.split(RegExp(r'\s+')).first;
  final eta = _int(next['eta_minutes']);
  return [
    '⭐ ${first ?? FavoritesFirst.hiddenName} قبل، يجيك بعد مشواره',
    eta != null && eta > 0 ? 'يكمّل مشواره ويوصلك في حوالي ${waitingMinutes(eta)}' : 'يكمّل مشواره وبعدها يجيك',
  ];
}
