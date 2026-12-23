import 'dart:async';

import '../voice_assistant/voice_ears.dart';
import '../voice_assistant/voice_wake.dart';
import 'jibli_call_voice.dart';

/// The rider's voice on the assistant's call about a missing item (contract §13.5), heard by the phone's own
/// recogniser: the one «احكي مع تاكسيستا» uses (the phone has one for the whole app).
class PhoneCallEars implements MissingCallEars {
  PhoneCallEars({VoiceEars? ears}) : _ears = ears ?? PhoneEars.shared;

  /// This line of the app hears him on the call: said once, when the app starts. His words are compared the way
  /// the voice assistant compares them on its other screens.
  static void install() {
    MissingCallEars.make = PhoneCallEars.new;
    MissingCallWords.words = plain;
  }

  /// a sentence as comparable words (the assistant's own rule: no marks, «أ إ آ» one letter, «ة» as «ه»…)
  static List<String> plain(String text) {
    final out = <String>[];
    for (final w in VoiceWake.words(text)) {
      final n = VoiceWake.norm(w);
      if (n.isNotEmpty) out.add(n);
    }
    return out;
  }

  /// an answer that stays still this long is taken («تمام… لا، شيلها» in one breath is still «شيلها»)
  static const still = Duration(milliseconds: 700);

  final VoiceEars _ears;

  /// the recogniser is on this call's sentence
  bool _mine = false;

  /// Only a rider who already allowed the microphone is heard: the phone's own question never comes up over a
  /// call (its buttons answer it).
  @override
  Future<bool> ready() async {
    try {
      return await _ears.warm();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String> hear({bool Function(String words)? enough}) async {
    Timer? settle;
    _mine = true;
    try {
      return await _ears.listen(
        mode: VoiceListen.sentence,
        onWords: (words) {
          settle?.cancel();
          // an answer is a word or two: it does not wait for the long pause of a place name
          if (enough != null && enough(words)) settle = Timer(still, () => unawaited(_ears.stop()));
        },
      );
    } catch (_) {
      return '';
    } finally {
      settle?.cancel();
      _mine = false;
    }
  }

  @override
  Future<void> quiet() async {
    if (!_mine) return; // another screen's sentence (the assistant's page) is not this call's to end
    _mine = false;
    try {
      await _ears.cancel();
    } catch (_) {
      // it was not listening
    }
  }
}
