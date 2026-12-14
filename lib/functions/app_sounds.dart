import 'package:audioplayers/audioplayers.dart';

/// The chat's short sounds (owner 2026-12-14): a message going out and one coming in. Quiet by nature: they mix
/// with whatever plays, and a phone on silent plays none.
class AppSounds {
  AppSounds._();

  static const sent = 'audio/chat_sent.mp3', received = 'audio/chat_in.mp3';

  /// tests listen here instead of a speaker
  static void Function(String asset)? onPlay;

  static AudioPlayer? _player;

  static Future<void> play(String asset, {double volume = .7}) async {
    final heard = onPlay;
    if (heard != null) return heard(asset);
    try {
      final p = _player ??= AudioPlayer();
      await p.setAudioContext(AudioContext(
        iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient, options: const {AVAudioSessionOptions.mixWithOthers}),
        android: const AudioContextAndroid(contentType: AndroidContentType.sonification, usageType: AndroidUsageType.assistanceSonification, audioFocus: AndroidAudioFocus.none),
      ));
      await p.stop();
      await p.play(AssetSource(asset), volume: volume);
    } catch (_) {
      // a sound that cannot play never gets in his way
    }
  }
}
