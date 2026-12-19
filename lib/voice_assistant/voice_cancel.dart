import 'voice_assistant_api.dart' show VoiceChoice;
import 'voice_wake.dart';

/// His reason for cancelling: a reason's id from the server's list, or [VoiceCancel.other] with his own words.
class VoiceCancelReason {
  const VoiceCancelReason(this.id, {this.text = '', this.asks = false});

  final String id;
  final String text;

  /// «سبب آخر» and nothing more: his own words are asked for
  final bool asks;

  /// what /request/cancel takes as `reason` (the sheet's own rule): the id, his own words, or '' for none
  String get value => id == VoiceCancel.other ? text.trim() : id;
}

/// «نبي نلغي» on the search screen (owner 2026-12-19): the words of a cancel, its refusal, the yes to a fee, and his
/// reason matched to the app's own list of reasons. Pure functions: the screen decides what to do with them.
class VoiceCancel {
  VoiceCancel._();

  /// the sheet's «سبب آخر»
  static const other = 'others';

  static List<String> _words(String said) => [for (final w in VoiceWake.words(said)) VoiceWake.norm(w)];
  static String _line(List<String> w) => ' ${w.join(' ')} ';

  // «نلغي», «الغي», «لغيه», «تلغيه», «نلغوه», «الالغاء», «كنسل», «cancel»; never «لغه» (a language)
  static final _cancelStem = RegExp(r'^(و|ف)?(ال)?(ن|ا|ت|ي)?لغ(ي|و|ا)');
  static final _cancelOther = RegExp(r'^(ن|ا)?(كنسل|كانسل|كنسلي|cancel)');

  /// the negation before a cancel word: «ما تلغيش», «لا تلغيه», «مش حنلغي», «بلاش نلغي», «ما نبيش نلغي»
  static const _no = {'ما', 'لا', 'مش', 'ماش', 'موش', 'بلاش', 'مانبيش', 'مابيش', 'مانبغيش', 'ماعادش'};
  static const _noVerb = {'نبيش', 'ابيش', 'نبغيش', 'نحبش', 'عاد', 'عادش', 'نبي', 'ابي', 'ح', 'حن', 'بن', 'باش', 'حا'};

  /// 1: a cancel word, -1: one with its negation in it («ماتلغيش», «منلغيش»), 0: neither
  static int _cancelWord(String t) {
    if (t == 'لغه' || t == 'اللغه' || t.startsWith('لغات') || t.startsWith('اللغات')) return 0;
    if ((t.startsWith('ما') || t.startsWith('م')) && t.endsWith('ش')) {
      final core = t.startsWith('ما') ? t.substring(2) : t.substring(1);
      if (_cancelStem.hasMatch(core) || _cancelOther.hasMatch(core)) return -1;
    }
    return _cancelStem.hasMatch(t) || _cancelOther.hasMatch(t) ? 1 : 0;
  }

  static bool _refused(List<String> w) {
    for (var i = 0; i < w.length; i++) {
      final c = _cancelWord(w[i]);
      if (c < 0) return true;
      if (c == 0) continue;
      if (i > 0 && _no.contains(w[i - 1])) return true;
      if (i > 1 && const {'ما', 'مش', 'ماش', 'موش'}.contains(w[i - 2]) && _noVerb.contains(w[i - 1])) return true;
    }
    return false;
  }

  /// «خلاص ما نبيش», «ما عاد نبيه», «ما نبيش نستنى», «بطلت»: he does not want the ride any more
  static final _notWanted = RegExp(r' (ما (عاد |عادش )?(نبيش|ابيش|نبغيش|نبيهش|نبيهاش|نبيهوش|نحتاجش|نحتاجهش|نبيهمش)|مانبيش|مابيش|بطلت|بطلنا|ما عاد(ش)? (نبي|نبيه|نبيها|نحتاج)|غيرت (راي|رايي))( |$)');

  /// «خليها», «نكملوا», «نستنوا الكابتن»: he keeps the ride
  static final _keep = RegExp(r' (خليها|خليه|خليهم|خلينا|خلي|خليني|نكمل|نكملو|نكملوا|كملوا البحث|نستني|نستنو|نستنوا|استني|بنستني|نستناه|نستنوه|رجعت|غلطت|لا لا|بلاش) ');

  /// He wants the search cancelled: «نبي نلغي», «ألغي», «لغيه», «خلاص ما نبيش», «كنسل». Never «ما تلغيش»,
  /// «ما نبيش نلغي», «خليها».
  static bool wants(String said) {
    final w = _words(said);
    if (w.isEmpty || _refused(w)) return false;
    if (w.any((t) => _cancelWord(t) > 0)) return true;
    return _notWanted.hasMatch(_line(w));
  }

  /// He keeps the ride: «خليها», «نكملوا», «ما تلغيش», «ما نبيش نلغي».
  static bool keeps(String said) {
    final w = _words(said);
    if (w.isEmpty) return false;
    if (_refused(w)) return true;
    if (w.any((t) => _cancelWord(t) > 0) || _notWanted.hasMatch(_line(w))) return false;
    return _keep.hasMatch(_line(w));
  }

  /// His answer to «نأكدوا الإلغاء؟»: true (cancel), false (keep the ride), null (not an answer)
  static bool? confirms(String said) {
    if (keeps(said) || VoiceChoice.refused(said)) return false;
    final s = _line(_words(said));
    if (VoiceChoice.yes(said) || wants(said)) return true;
    return RegExp(r' (اكد|اكدوا|ناكد|ناكدوا|اكدها|كمل|كملوا|كملها|موافق|ماشي|عادي|ادفع|ندفع|نعم) ').hasMatch(s) ? true : null;
  }

  static const _none = r' (بلا سبب|من غير سبب|ما فيش سبب|مافيش سبب|ما عنديش سبب|ماعنديش سبب|مش مهم|بلاش سبب|بس الغي|الغي وخلاص|الغيه وخلاص|الغيها وخلاص|نلغي وخلاص|لا سبب) ';
  static final _otherReason = RegExp(r'^(سبب|حاجه|شي|حاجات) (اخر|اخري|ثاني|تاني|ثانيه|تانيه|غير)$');

  static const _ordinals = [
    {'الاول', 'الاولي', 'اول', 'واحد', '1', 'اللول'},
    {'الثاني', 'التاني', 'الثانيه', 'التانيه', 'ثاني', 'تاني', 'زوز', 'اثنين', '2'},
    {'الثالث', 'التالت', 'الثالثه', 'التالته', 'ثالث', 'تلاته', 'ثلاثه', '3'},
    {'الرابع', 'الرابعه', 'رابع', 'اربعه', '4'},
    {'الخامس', 'الخامسه', 'خامس', 'خمسه', '5'},
  ];

  static const _filler = {'رقم', 'السبب', 'سبب', 'هو', 'هذا', 'هذاك', 'اللي', 'يا', 'خوي', 'اختار', 'نختار'};

  static const _stop = {'في', 'من', 'علي', 'عن', 'ما', 'مش', 'او', 'ولا', 'و', 'الي', 'اللي', 'هو', 'هي', 'انا', 'نبي', 'بس', 'يا', 'خلاص'};

  /// What a reason is about, and the words he may use for it (the admin may reword a reason: its gist still finds it)
  static final _gists = <(RegExp, RegExp)>[
    (RegExp('راي|ما عاد|نحتاج'), RegExp(r'(غيرت|بدلت) (راي|رايي|فكرتي|خطتي)|ما عاد(ش)? (نبي|نحتاج)|مش محتاج|ما نحتاجش|بطلت|مانبيش|ما نبيش')),
    (RegExp('اجرب|تجرب|نجرب|تجربه'), RegExp(r'نجرب|اجرب|تجربه|نتجرب|نجربو|نجربوا|تجريب|بس نشوف|test')),
    (RegExp('طول|تاخر|ما لقيت|مالقيت'), RegExp(r'طول|طولت|طولتو|تاخر|تاخرت|ما لقيت|مالقيت|ما فيش كابتن|مافيش كابتن|ما جاش|ما حد|ما في حد|بطي|قعدت نستني|ساعه')),
    (RegExp('غلط|المكان'), RegExp(r'غلط|المكان|العنوان|الموقع|حطيت|الوجهه|نغير المكان')),
    (RegExp('وسيله|لقيت'), RegExp(r'لقيت|وسيله|ركبت|خوي|صاحبي|حد جاي|حد يوصلني|سيارتي|كرهبتي|تاكسي ثاني|حد ياخذني')),
    (RegExp('بعيد'), RegExp('بعيد')),
    (RegExp('سعر|غالي'), RegExp(r'سعر|غالي|فلوس|زياده|اكثر')),
    (RegExp('السياره|مناسب'), RegExp(r'السياره|الكرهبه|مش مناسب')),
    (RegExp('تحرك|واقف'), RegExp(r'ما تحرك|ما يتحرك|واقف|وقف')),
    (RegExp('الصوره|نفس'), RegExp(r'الصوره|مش هو|شخص ثاني|غير اللي')),
  ];

  static String _bare(String t) => t.length > 4 && t.startsWith('ال') ? t.substring(2) : t;

  static bool _alike(String a, String b) {
    final x = _bare(a), y = _bare(b);
    if (x == y) return true;
    if (x.runes.length < 3 || y.runes.length < 3) return false;
    if (x.runes.length >= 4 && y.runes.length >= 4 && VoiceWake.distance(x, y) <= 1) return true;
    return x.length >= 4 && y.length >= 4 && (x.startsWith(y) || y.startsWith(x));
  }

  /// His reason among [reasons] (the server's list: `id`, `reason`): one of them, «سبب آخر» with his words (or
  /// asking for them), none («بلا سبب»), or ([loose]) what he said as his own reason. Null: nothing to take.
  /// [gists]: a reason found by what it is about, not only by its words («خوي جاي» → «لقيت وسيلة ثانية»).
  static VoiceCancelReason? reason(String said, List<Map> reasons, {bool loose = true, bool gists = true}) {
    final raw = VoiceWake.words(said);
    final w = [for (final x in raw) VoiceWake.norm(x)];
    if (w.isEmpty) return null;
    final s = _line(w);
    if (RegExp(_none).hasMatch(s)) return const VoiceCancelReason(other);

    // «سبب آخر»: his words after it, or asked for
    for (var i = 0; i + 1 < w.length; i++) {
      if (_otherReason.hasMatch('${w[i]} ${w[i + 1]}')) {
        final rest = raw.skip(i + 2).join(' ').trim();
        return VoiceCancelReason(other, text: rest, asks: rest.isEmpty);
      }
    }

    // «الثاني», «السبب الثالث»: the reasons are on the screen in this order (never «لقيت تاكسي ثاني»)
    for (var k = 0; k < _ordinals.length && k < reasons.length; k++) {
      if (w.any(_ordinals[k].contains) && w.every((t) => _ordinals[k].contains(t) || _filler.contains(t))) {
        return VoiceCancelReason('${reasons[k]['id']}');
      }
    }

    VoiceCancelReason? best;
    var top = 0.0;
    for (final r in reasons) {
      final text = VoiceWake.norm('${r['reason'] ?? ''}');
      final mine = [for (final t in _words(text)) if (!_stop.contains(t) && t.runes.length >= 2) t];
      if (mine.isEmpty) continue;
      final hit = mine.where((t) => w.any((x) => _alike(x, t))).length;
      var score = hit / mine.length;
      for (final (about, cue) in gists ? _gists : const <(RegExp, RegExp)>[]) {
        if (about.hasMatch(text) && cue.hasMatch(s)) {
          score += 1;
          break;
        }
      }
      if (score > top) {
        top = score;
        best = VoiceCancelReason('${r['id']}');
      }
    }
    if (best != null && top >= 0.5) return best;
    return loose ? VoiceCancelReason(other, text: raw.join(' ')) : null;
  }
}
