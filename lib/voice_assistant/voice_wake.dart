import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The rest of the sentence after the call («يا تاكسيستا نبي نمشي للجامعة» → «نبي نمشي للجامعة»).
class VoiceWakeHit {
  const VoiceWakeHit(this.rest);
  final String rest;
}

/// A sentence that starts on the home screen and ends on the assistant's page: the words so far, live,
/// and the whole of it when he pauses.
class VoiceHandOver {
  VoiceHandOver(String rest) : words = ValueNotifier<String>(rest);

  final ValueNotifier<String> words;
  final _done = Completer<String>();

  Future<String> get done => _done.future;
  bool get finished => _done.isCompleted;

  void finish(String rest) {
    if (!_done.isCompleted) _done.complete(rest);
  }
}

/// «اسمعني لما نقول يا تاكسيستا» (owner 2026-12-14): the rider's own switch, kept on the phone and off until
/// he turns it on, and the words that call the assistant.
class VoiceWake {
  static const _prefOn = 'voice_wake_on', _prefAsked = 'voice_wake_asked', _prefWord = 'voice_wake_word';

  /// his own words for the call (owner 2026-12-15: «يكتب هو كلمة»), empty: the usual ones only. The usual
  /// ones always work too: «يا تاكسيستا», «تاكسيستا», «يا كابتن», «يا كابتن تاكسيستا», «نبي تاكسي».
  static final word = ValueNotifier<String>('');

  /// what the assistant tells him to say next time
  static String get callWord => word.value.trim().isNotEmpty ? word.value.trim() : 'يا تاكسيستا';

  /// the longest word he may choose
  static const maxWord = 24;

  /// he turned the hands-free call on
  static final on = ValueNotifier<bool>(false);

  /// he has seen the switch and decided once (the page stops pointing at it)
  static bool asked = false;

  /// Where the hands-free call is offered. iPhone only for now: Android's recogniser makes its own sound
  /// every time it starts, and a home screen that listens would beep every few seconds. Tests replace it.
  static bool Function() supported = () => Platform.isIOS;

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      asked = prefs.getBool(_prefAsked) ?? false;
      on.value = prefs.getBool(_prefOn) ?? false;
      word.value = prefs.getString(_prefWord) ?? '';
    } catch (_) {
      // no store: off
    }
  }

  static Future<void> set(bool value) async {
    asked = true;
    on.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefAsked, true);
      await prefs.setBool(_prefOn, value);
    } catch (_) {
      // kept for this run of the app only
    }
  }

  /// his own words for the call ('' puts the usual ones back)
  static Future<void> setWord(String value) async {
    var w = words(value).join(' ');
    if (w.runes.length > maxWord) w = String.fromCharCodes(w.runes.take(maxWord)).trim();
    word.value = w;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (w.isEmpty) {
        await prefs.remove(_prefWord);
      } else {
        await prefs.setString(_prefWord, w);
      }
    } catch (_) {
      // kept for this run of the app only
    }
  }

  // ------------------------------------------------------------------ the words

  static final _marks = RegExp('[\u064B-\u065F\u0670\u0640\u200B-\u200F\u202A-\u202E\u2066-\u2069\uFEFF]');
  static final _notLetters = RegExp(r'[^\p{L}\p{N}\s]+', unicode: true);
  static final _arabicName = RegExp(r'^[تط]ا?ك+س+ي?ا?س+[تط][اهي]?$');
  static final _latinName = RegExp(r'^ta(x|ks|kc|cs|qs)i?s+t[ae]?$');
  static const _fold = {'أ': 'ا', 'إ': 'ا', 'آ': 'ا', 'ٱ': 'ا', 'ى': 'ي', 'ة': 'ه', 'ؤ': 'و', 'ئ': 'ي', 'ء': ''};
  static const _greetings = {'مرحبا', 'اهلا', 'اهلين', 'الو', 'هاي', 'سلام', 'السلام', 'عليكم', 'صباح', 'مساء', 'الخير'};
  static const _want = {'نبي', 'نبغي', 'نبغا', 'نبا', 'ابي', 'ابغي', 'ابغا', 'نبو', 'نريد', 'اريد', 'بدي', 'عايز', 'عاوز', 'نطلب', 'اطلب', 'اطلبلي', 'احجزلي', 'جيبلي', 'ابعثلي'};
  static const _taxiHead = {'تاكسي', 'تكسي', 'طاكسي', 'تاكس', 'تكس', 'تاك', 'taxi', 'taksi', 'tax'};
  static final _tail = RegExp(r'^(ا?س?ي?س[تط][اهير]?|ا?ستاذ|ا?سطا|ا?سطي|ستان|sta|ista|sista|ste)$');
  static const _taxi = {'تاكسي', 'تكسي', 'طاكسي', 'تاكس', 'التاكسي', 'taxi'};
  static const _captain = {'كابتن', 'كابيتن', 'كبتن', 'كابتين', 'الكابتن', 'captain', 'kaptan', 'kapten'};

  /// «تاكسي» as a phone may write it (one letter off, 4 to 6 letters); never «تاكسيستا»
  static bool isTaxi(String normed) {
    if (_taxi.contains(normed)) return true;
    final n = normed.runes.length;
    if (n < 4 || n > 6 || !(normed.startsWith('ت') || normed.startsWith('ط')) || isTaxista(normed)) return false;
    return distance(normed, 'تاكسي') <= 1 || distance(normed, 'تكسي') <= 1 || distance(normed, 'طاكسي') <= 1;
  }

  /// «نبيتاكسي», «ابيتكسي»: the want and the taxi written as one word
  static bool _gluedTaxi(String normed) {
    for (final want in const ['نبي', 'ابي', 'نبغي', 'نب']) {
      if (normed.startsWith(want) && isTaxi(normed.substring(want.length))) return true;
    }
    return false;
  }

  /// «كابتن» as a phone may write it
  static bool isCaptain(String normed) =>
      _captain.contains(normed) || (normed.startsWith('ك') && normed.runes.length >= 4 && normed.runes.length <= 6 && distance(normed, 'كابتن') <= 1);

  /// two words that are the same word said by the phone a little differently
  static bool _same(String a, String b) => a == b || (a.runes.length >= 4 && b.runes.length >= 4 && distance(a, b) <= 1);

  /// the words of a sentence as the phone wrote them, without marks and punctuation
  static List<String> words(String text) =>
      [for (final w in text.replaceAll(_marks, '').replaceAll(_notLetters, ' ').split(RegExp(r'\s+'))) if (w.isNotEmpty) w];

  /// a word made comparable (the server's VoiceText::norm)
  static String norm(String word) {
    final b = StringBuffer();
    for (final rune in word.replaceAll(_marks, '').runes) {
      final c = String.fromCharCode(rune);
      b.write(_fold[c] ?? c);
    }
    return b.toString().toLowerCase();
  }

  /// «تاكسيستا» as a phone may write it: تكسيستا, تاكسستا, تاكسيسته, طاكسيستا, taxista, or one letter off.
  /// Never «تاكسي».
  static bool isTaxista(String normed) {
    if (normed.isEmpty) return false;
    if (_latinName.hasMatch(normed) || _arabicName.hasMatch(normed)) return true;
    final n = normed.runes.length;
    return n >= 7 && n <= 9 && (normed.startsWith('ت') || normed.startsWith('ط')) && distance(normed, 'تاكسيستا') <= 1;
  }

  /// how many letters apart two short words are
  static int distance(String a, String b) {
    final x = a.runes.toList(), y = b.runes.toList();
    var row = [for (var j = 0; j <= y.length; j++) j];
    for (var i = 0; i < x.length; i++) {
      final next = [i + 1];
      for (var j = 0; j < y.length; j++) {
        final change = row[j] + (x[i] == y[j] ? 0 : 1);
        final least = [row[j + 1] + 1, next[j] + 1, change].reduce((p, q) => p < q ? p : q);
        next.add(least);
      }
      row = next;
    }
    return row[y.length];
  }

  /// The call in what was just said, and what follows it: «يا تاكسيستا» or «يا كابتن (تاكسيستا)» anywhere,
  /// «تاكسيستا» or «كابتن تاكسيستا» as the first word (after a greeting or not), his own words, or «نبي
  /// تاكسي» (kept in the rest: it is the request itself). Null when nobody called. «مع تاكسيستا» in the
  /// middle of talk is not a call.
  static VoiceWakeHit? match(String said, {String? own}) {
    final w = words(said), n = [for (final x in w) norm(x)];
    final mine = [for (final x in words(own ?? word.value)) norm(x)];

    // how many words from i on are the name: 1 («تاكسيستا»), 2 («تاكسي ستا»), 0 when they are not
    int name(int i) {
      if (i >= n.length) return 0;
      if (isTaxista(n[i])) return 1;
      if (i + 1 >= n.length || isTaxista(n[i + 1])) return 0;
      if (n[i + 1].runes.length <= 4 && _arabicName.hasMatch(n[i] + n[i + 1])) return 2;
      // owner 2026-12-17 «ما سمعنيش كويس»: the phone often cuts it in two and mishears the end
      // («تاكسي استاذ», «تكسي سته», «تاكس سيستا», «taxi sta»)
      return _taxiHead.contains(n[i]) && _tail.hasMatch(n[i + 1]) ? 2 : 0;
    }

    String rest(int from) => w.skip(from).join(' ');

    var first = 0;
    while (first < n.length && _greetings.contains(n[first])) {
      first++;
    }
    // his own words: anywhere when they start with «يا» or are two words or more, else as the first word or after «يا»
    if (mine.isNotEmpty && mine.length <= n.length) {
      final anywhere = mine.length > 1 || mine.first == 'يا';
      for (var i = 0; i + mine.length <= n.length; i++) {
        if (!anywhere && i != first && !(i > 0 && (n[i - 1] == 'يا' || n[i - 1] == 'ya'))) continue;
        var all = true;
        for (var j = 0; j < mine.length && all; j++) {
          all = _same(n[i + j], mine[j]);
        }
        if (all) return VoiceWakeHit(rest(i + mine.length));
      }
    }
    for (var i = 0; i < n.length; i++) {
      if (n[i] == 'يا' || n[i] == 'ya') {
        final k = name(i + 1);
        if (k > 0) return VoiceWakeHit(rest(i + 1 + k));
        if (i + 1 < n.length && isCaptain(n[i + 1])) {
          final t = name(i + 2);
          return VoiceWakeHit(rest(i + 2 + t));
        }
      } else if (n[i].startsWith('يا') && (isTaxista(n[i].substring(2)) || isCaptain(n[i].substring(2)))) {
        final t = isCaptain(n[i].substring(2)) ? name(i + 1) : 0;
        return VoiceWakeHit(rest(i + 1 + t));
      } else if (i == first) {
        final k = name(i);
        if (k > 0) return VoiceWakeHit(rest(i + k));
        if (isCaptain(n[i])) {
          final t = name(i + 1);
          if (t > 0) return VoiceWakeHit(rest(i + 1 + t));
        }
      }
      if (_want.contains(n[i]) && i + 1 < n.length && _taxi.contains(n[i + 1])) return VoiceWakeHit(rest(i));
      // owner 2026-12-17 «ما سمعنيش كويس»: «نبي تكسى», «نبي طكسي», «نبيتاكسي» as the phone may write them; the
      // rest goes on as «نبي تاكسي …», the words the server knows
      if (_want.contains(n[i]) && i + 1 < n.length && isTaxi(n[i + 1])) return VoiceWakeHit(['نبي تاكسي', ...w.skip(i + 2)].join(' '));
      if (_gluedTaxi(n[i])) return VoiceWakeHit(['نبي تاكسي', ...w.skip(i + 1)].join(' '));
    }
    return null;
  }
}
