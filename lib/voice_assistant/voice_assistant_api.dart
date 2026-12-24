import 'dart:async';
import 'dart:convert';

import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;

import '../functions/functions.dart' show bearerToken, url;
import 'voice_blind.dart';
import 'voice_jibli.dart';
import 'voice_strong_ears.dart';

/// One end of the order the assistant has understood so far.
class VoicePlace {
  const VoicePlace({required this.name, required this.address, required this.lat, required this.lng, this.here = false});

  final String name, address;
  final double lat, lng;

  /// the rider's own position («من هنا», or no pickup said)
  final bool here;

  /// what a booking page shows for it
  String get text => address.trim().isNotEmpty ? address.trim() : name.trim();

  static VoicePlace? parse(Object? v) {
    if (v is! Map) return null;
    final lat = double.tryParse('${v['lat']}'), lng = double.tryParse('${v['lng']}');
    if (lat == null || lng == null) return null;
    return VoicePlace(name: '${v['name'] ?? ''}', address: '${v['address'] ?? ''}', lat: lat, lng: lng, here: v['here'] == true);
  }
}

/// The order so far: the service (taxi, moto, tow, parcel, freight), where from, where to, the stops.
class VoiceOrder {
  const VoiceOrder({this.service = 'taxi', this.from, this.to, this.stops = const [], this.receiverName, this.receiverPhone, this.code});

  final String service;
  final VoicePlace? from, to;
  final List<VoicePlace> stops;

  /// a parcel said by voice (owner 2026-12-15): who receives it, and the delivery code (null: not asked)
  final String? receiverName, receiverPhone;
  final bool? code;

  bool get empty => from == null && to == null && stops.isEmpty;

  static VoiceOrder parse(Object? v) {
    if (v is! Map) return const VoiceOrder();
    return VoiceOrder(
      service: '${v['service'] ?? 'taxi'}',
      from: VoicePlace.parse(v['from']),
      to: VoicePlace.parse(v['to']),
      stops: [
        for (final s in (v['stops'] is List ? v['stops'] as List : const []))
          if (VoicePlace.parse(s) case final p?) p
      ],
      receiverName: _said(v['receiver'], 'name'),
      receiverPhone: _said(v['receiver'], 'phone'),
      code: v['code'] is bool ? v['code'] as bool : null,
    );
  }

  static String? _said(Object? m, String key) {
    final t = m is Map ? '${m[key] ?? ''}'.trim() : '';
    return t.isEmpty ? null : t;
  }
}

/// One answer of the assistant.
class VoiceReply {
  const VoiceReply(
      {required this.session,
      required this.stage,
      required this.say,
      this.audio,
      this.parts = const [],
      this.bye,
      this.oneAudio,
      this.bookedAudio,
      this.favAudio,
      this.order = const VoiceOrder(),
      this.findSlot,
      this.findQuery,
      this.app,
      this.jibli});

  final String session;

  /// ask_to | ask_from | confirm | done | unclear | find | limit
  final String stage;

  /// the line, as text (always there)
  final String say;

  /// the same line in the assistant's voice, or null (the app shows the words and tells the screen reader)
  final String? audio;

  /// the read-back in recorded pieces, played one after the other (owner 2026-12-15: the same voice, free);
  /// empty: [audio]
  final List<String> parts;

  /// «شكلك مش معايا توا…» in the assistant's voice (null until the server recorded it): said after he stays
  /// silent twice
  final String? bye;

  /// stage choose (owner 2026-12-15): «نطلبوه؟» when one service fits, and «تمام، طلبتلك…» once booked
  final String? oneAudio, bookedAudio, favAudio;
  final VoiceOrder order;

  /// stage find: the place the phone looks up with its own search (see VoiceFinder)
  final String? findSlot, findQuery;

  /// stage app: the page he asked for (wallet, history, support, settings, profile, notifications)
  final String? app;

  /// «جيب لي» by voice (owner 2026-12-19): what the screen shows while a basket is filled; null: no basket
  final VoiceJibliView? jibli;

  static VoiceReply? parse(Object? v) {
    if (v is! Map || '${v['session'] ?? ''}'.isEmpty || '${v['stage'] ?? ''}'.isEmpty) return null;
    final find = v['find'];
    final audio = '${v['audio'] ?? ''}', bye = '${v['bye'] ?? ''}';
    final more = v['more'] is Map ? v['more'] as Map : const {};
    String? link(Object? x) => '${x ?? ''}'.startsWith('http') ? '$x' : null;
    return VoiceReply(
      session: '${v['session']}',
      stage: '${v['stage']}',
      say: '${v['say'] ?? ''}',
      audio: audio.startsWith('http') ? audio : null,
      parts: [
        for (final p in (v['parts'] is List ? v['parts'] as List : const []))
          if ('$p'.startsWith('http')) '$p'
      ],
      bye: bye.startsWith('http') ? bye : null,
      oneAudio: link(more['one']),
      bookedAudio: link(more['booked']),
      favAudio: link(more['fav']),
      order: VoiceOrder.parse(v['order']),
      findSlot: find is Map ? '${find['slot'] ?? ''}' : null,
      findQuery: find is Map && '${find['query'] ?? ''}'.trim().isNotEmpty ? '${find['query']}'.trim() : null,
      app: '${v['app'] ?? ''}'.isEmpty ? null : '${v['app']}',
      jibli: VoiceJibliView.parse(v['jibli']),
    );
  }
}

/// A service the assistant offers after the yes, with its price from the app's own quote (owner 2026-12-15).
class VoiceChoice {
  const VoiceChoice({required this.key, required this.index, required this.name, required this.price, this.amount = 0, this.currency});

  /// fixed | offer | moto
  final String key;

  /// its place in the quote (etaDetails)
  final int index;
  final String name, price;

  /// the price as a number and its currency, for the sentence said in the assistant's voice
  final double amount;
  final String? currency;

  /// his answer: «اقتصادي», «مفاوضة», «الأول», «الثاني», or a yes when only one fits; null: not understood
  static VoiceChoice? heard(String said, List<VoiceChoice> choices) {
    if (choices.isEmpty) return null;
    final s = ' ${said.replaceAll(RegExp('[أإآ]'), 'ا').replaceAll('ى', 'ي').replaceAll(RegExp(r'[^\p{L}\p{N} ]', unicode: true), ' ')} ';
    VoiceChoice? byKey(String k) => choices.where((c) => c.key == k).firstOrNull;
    if (s.contains('اقتصاد') || s.contains('ثابت')) return byKey('fixed');
    if (s.contains('فاوض') || s.contains('عرض')) return byKey('offer');
    if (s.contains('موتو') || s.contains('موطو')) return byKey('moto');
    if (RegExp(r' (الاول|الاولي|اول واحد|اللول) ').hasMatch(s)) return choices.first;
    if (RegExp(r' (الثاني|التاني|الثانيه|التانيه|ثاني واحد) ').hasMatch(s) && choices.length > 1) return choices[1];
    if (choices.length == 1 && RegExp(r' (اي|ايوا|ايوه|ايه|نعم|اطلب|اطلبه|اطلبوه|تمام|باهي|اوكي|يلا|هيا|اكيد) ').hasMatch(s)) return choices.first;
    return null;
  }

  /// a yes («ايوا», «اطلبه», «هو»)
  static bool yes(String said) {
    final s = ' ${said.replaceAll(RegExp('[أإآ]'), 'ا').replaceAll(RegExp(r'[^\p{L}\p{N} ]', unicode: true), ' ')} ';
    return RegExp(r' (اي|ايوا|ايوه|ايه|نعم|اطلب|اطلبه|اطلبوه|تمام|باهي|اوكي|يلا|هيا|اكيد|هو|هوا|هوه) ').hasMatch(s);
  }

  /// «لا» alone, or a sentence that starts with it
  static bool refused(String said) => RegExp(r'^\s*(لا|لاء|لأ)(\s|$|[،,.!])').hasMatch(said);
}

/// His favourite captain near the pickup, free now (owner 2026-12-15): asked first before booking.
class VoiceFav {
  const VoiceFav({required this.id, required this.lat, required this.lng, this.name, this.minutes, this.near});

  final int id;
  final double lat, lng;

  /// his first name (null: hidden)
  final String? name;
  final int? minutes;

  /// «سوق منير»: the closest place the city knows
  final String? near;

  String get line {
    final who = name == null ? 'كابتنك المفضّل' : 'كابتنك المفضّل $name';
    final where = near == null ? '' : '، قريب من $near';
    final time = minutes == null || minutes! <= 0 ? '' : (minutes == 1 ? '، دقيقة' : (minutes! <= 10 ? '، $minutes دقايق' : '، $minutes دقيقة'));
    return '$who قريب منك$where$time. نطلبوه هو الأول؟';
  }
}

/// What the server said: [reply] is null when it could not answer ([status] 0: no connection; 403: the
/// assistant is not open for this rider).
class VoiceAnswer {
  const VoiceAnswer(this.status, this.reply);

  final int status;
  final VoiceReply? reply;

  bool get closed => status == 403;
}

/// The place the phone found for a «find»: what the rider said, and where it is.
class VoiceFound {
  const VoiceFound({required this.name, required this.address, required this.lat, required this.lng});

  final String name, address;
  final double lat, lng;
}

/// «احكي مع تاكسيستا»: the three calls. The server understands the sentence with its own rules, keeps the
/// order of the conversation and books nothing.
class VoiceAssistantApi {
  VoiceAssistantApi({http.Client? client, Map<String, String> Function()? headers})
      : _client = client ?? http.Client(),
        _headers = headers ??
            (() => {
                  'Authorization': 'Bearer ${bearerToken.isEmpty ? '' : bearerToken[0].token}',
                  'Content-Type': 'application/json',
                  'Accept': 'application/json',
                });

  final http.Client _client;
  final Map<String, String> Function() _headers;

  static const _timeout = Duration(seconds: 15);

  Uri _uri(String path, [Map<String, String>? query]) =>
      Uri.parse('${url}api/v1/user/voice/$path').replace(queryParameters: query == null || query.isEmpty ? null : query);

  static Map<String, Object> _at(LatLng? at) => at == null ? const {} : {'lat': at.latitude, 'lng': at.longitude};

  /// the greeting and a new conversation
  Future<VoiceAnswer> hello(LatLng? at) {
    _earAt = at;
    _earSession = null;
    return _answer(() => _client.get(
          _uri('hello', {
            'apps': '1',
            if (VoiceBlind.on.value) 'blind': '1',
            if (at != null) ...{'lat': '${at.latitude}', 'lng': '${at.longitude}'},
          }),
          headers: _headers()), greeting: true);
  }

  /// the talk now and where he stands, for [ear]
  static String? _earSession;
  static LatLng? _earAt;

  /// his sentence as a short recording → his words; '' for silence, null when the server could not listen
  Future<String?> ear(List<int> sound) async {
    try {
      final ask = http.MultipartRequest('POST', _uri('ear'))
        ..headers.addAll({..._headers()}..remove('Content-Type'))
        ..files.add(http.MultipartFile.fromBytes('audio', sound, filename: 'say.m4a'))
        ..fields.addAll({
          if (_earSession != null) 'session': _earSession!,
          if (_earAt != null) ...{'lat': '${_earAt!.latitude}', 'lng': '${_earAt!.longitude}'},
        });
      final r = await http.Response.fromStream(await _client.send(ask)).timeout(const Duration(seconds: 13));
      if (r.statusCode != 200) return null;
      final d = (jsonDecode(utf8.decode(r.bodyBytes)) as Map)['data'];
      final text = d is Map ? d['text'] : null;
      return text is String ? text.trim() : null;
    } catch (_) {
      return null;
    }
  }

  /// what the phone heard, or what the rider typed
  Future<VoiceAnswer> turn(String? session, String text, LatLng? at) =>
      _post('turn', {if (session != null) 'session': session, 'text': text, 'auto': true, 'apps': true, 'jibli': true, ..._at(at)});

  /// a tap on a «جيب لي» card: a kind, a store, an item, or «مكان ثاني» (never counted as a sentence)
  Future<VoiceAnswer> pick(String session, String type, int id, LatLng? at) =>
      _post('turn', {'session': session, 'pick': {'type': type, 'id': id}, 'auto': true, 'apps': true, 'jibli': true, ..._at(at)});

  /// the point he set on the map for «جيب لي» (owner 2026-12-19): his home not saved yet (the server keeps it as his saved
  /// Home), or where it comes; never counted as a sentence
  Future<VoiceAnswer> place(String session, VoiceFound place, LatLng? at) => _post('turn', {
        'session': session,
        'place': {'lat': place.lat, 'lng': place.lng, 'address': place.address, if (place.name.isNotEmpty) 'name': place.name},
        'auto': true,
        'apps': true,
        'jibli': true,
        ..._at(at),
      });

  /// the place the phone found for the server's «find» ([place] null: nothing found)
  Future<VoiceAnswer> found(String session, String query, VoiceFound? place, LatLng? at) => _post('turn', {
        'session': session,
        'found':
            place == null ? {'query': query, 'none': true} : {'query': query, 'name': place.name, 'address': place.address, 'lat': place.lat, 'lng': place.lng},
        ..._at(at),
      });

  /// «نأكدوا»
  /// the closest place the city taught the assistant (null: none, or no answer)
  Future<String?> near(double lat, double lng) async {
    try {
      final r = await _client.get(_uri('near', {'lat': '$lat', 'lng': '$lng'}), headers: _headers()).timeout(const Duration(seconds: 4));
      if (r.statusCode != 200) return null;
      final d = (jsonDecode(r.body) as Map)['data'];
      final n = d is Map ? '${d['near'] ?? ''}'.trim() : '';
      return n.isEmpty ? null : n;
    } catch (_) {
      return null;
    }
  }

  Future<VoiceAnswer> confirm(String session) => _post('confirm', {'session': session, 'auto': true});

  /// a sentence with numbers in the assistant's voice (owner 2026-12-17): «prices», «offers» ({price, km}) or «coming»;
  /// the words, its recorded pieces in order (empty until the morning recording has them) and its fixed line.
  /// «line» with [key]: one of the server's fixed lines (owner 2026-12-19: the cancel by voice); null on an older server.
  Future<VoiceReply?> said(String kind, {List<Map<String, Object?>> items = const [], int? minutes, String? currency, String? key}) async {
    try {
      final r = await _client
          .post(_uri('say'),
              headers: _headers(),
              body: jsonEncode(
                  {'kind': kind, 'items': items, if (minutes != null) 'minutes': minutes, if (currency != null) 'currency': currency, if (key != null) 'key': key}))
          .timeout(const Duration(seconds: 5));
      if (r.statusCode != 200) return null;
      final d = (jsonDecode(utf8.decode(r.bodyBytes)) as Map)['data'];
      if (d is! Map || '${d['say'] ?? ''}'.isEmpty) return null;
      String? link(Object? v) => v is String && v.startsWith('http') ? v : null;
      return VoiceReply(
        session: '',
        stage: kind,
        say: '${d['say']}',
        audio: link(d['audio']),
        parts: [for (final p in (d['parts'] is List ? d['parts'] as List : const [])) if (link(p) != null) p as String],
      );
    } catch (_) {
      return null;
    }
  }

  Future<VoiceAnswer> _post(String path, Map<String, Object?> body) => _answer(() => _client.post(_uri(path), headers: _headers(), body: jsonEncode(body)));

  Future<VoiceAnswer> _answer(Future<http.Response> Function() ask, {bool greeting = false}) async {
    try {
      final r = await ask().timeout(_timeout);
      if (r.statusCode != 200) return VoiceAnswer(r.statusCode, null);
      final body = jsonDecode(utf8.decode(r.bodyBytes));
      final reply = body is Map ? VoiceReply.parse(body['data']) : null;
      if (reply != null && reply.session.isNotEmpty) _earSession = reply.session;
      if (greeting && reply != null) unawaited(StrongEars.set((body['data'] as Map)['ear'] == true));
      return VoiceAnswer(reply == null ? 0 : 200, reply);
    } catch (_) {
      return const VoiceAnswer(0, null);
    }
  }
}
