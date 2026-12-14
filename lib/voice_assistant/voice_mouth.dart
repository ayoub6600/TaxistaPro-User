import 'dart:async';

import 'package:audioplayers/audioplayers.dart';

/// Plays the assistant's clips. Tests give a fake.
abstract class VoiceMouth {
  /// plays the clip to its end (or until [stop]): false when it could not be played
  Future<bool> play(String url);

  Future<void> stop();

  void dispose();
}

/// [VoiceMouth] over the app's audio player (the one the voice messages use).
class ClipMouth implements VoiceMouth {
  final AudioPlayer _player = AudioPlayer();
  StreamSubscription<void>? _ended;
  Completer<bool>? _playing;

  @override
  Future<bool> play(String url) async {
    await stop();
    final clip = _playing = Completer<bool>();
    _ended ??= _player.onPlayerComplete.listen((_) => _end(_playing, true));
    try {
      await _player.play(UrlSource(url)).timeout(const Duration(seconds: 8));
    } catch (_) {
      _end(clip, false);
    }
    // a clip is a few seconds long; a player that never says it ended does not hold the talk
    return clip.future.timeout(const Duration(seconds: 25), onTimeout: () {
      if (_playing == clip) _playing = null;
      return true;
    });
  }

  void _end(Completer<bool>? clip, bool ok) {
    if (clip == null || clip.isCompleted) return;
    if (_playing == clip) _playing = null;
    clip.complete(ok);
  }

  @override
  Future<void> stop() async {
    _end(_playing, true);
    try {
      await _player.stop();
    } catch (_) {
      // nothing was playing
    }
  }

  @override
  void dispose() {
    _end(_playing, true);
    unawaited(_ended?.cancel());
    unawaited(_player.dispose());
  }
}
