import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Plays the assistant's clips. Tests give a fake.
abstract class VoiceMouth {
  /// plays the clip to its end (or until [stop]): false when it could not be played
  Future<bool> play(String url);

  Future<void> stop();

  void dispose();

  /// true only while sound really comes out: the mascot's mouth follows it, never ahead of it (owner 2026-12-18)
  ValueListenable<bool> get sounding;

  /// starts fetching clips that are about to be played (all the pieces of a read-back at once): the first one
  /// plays as soon as it is here, the next ones without a gap
  void prefetch(Iterable<String> urls);
}

/// [VoiceMouth] over the app's audio player (the one the voice messages use). Clips are fetched once per run
/// of the app into the phone's temporary folder and played from there: a line said again (the greeting,
/// «نأكدوا؟», the place names) starts at once, and a clip the server records again is fetched again next run.
class ClipMouth implements VoiceMouth {
  ClipMouth({http.Client? client, Directory? folder})
      : _client = client ?? _shared,
        _folder = folder ?? _defaultFolder;

  static final http.Client _shared = http.Client();

  final AudioPlayer _player = AudioPlayer();
  final http.Client _client;
  final Directory _folder;
  final _sounding = ValueNotifier<bool>(false);
  StreamSubscription<void>? _ended;
  StreamSubscription<PlayerState>? _state;
  Completer<bool>? _playing;

  /// the clips of this run being fetched or already on the phone (url → the file, null: play from the network)
  static final Map<String, Future<File?>> _files = {};

  /// the file name of a clip (FNV-1a of its address: the same name on every run)
  static String fileKey(String url) {
    var h = 0x811c9dc5;
    for (final c in url.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    return '${h.toRadixString(16)}_${url.length}';
  }

  /// the longest a clip may take to arrive on the phone
  static const fetchFor = Duration(seconds: 6);

  /// the longest the player waits for the file before it streams the clip instead
  static const waitFor = Duration(milliseconds: 1500);

  @override
  ValueListenable<bool> get sounding => _sounding;

  @override
  void prefetch(Iterable<String> urls) {
    for (final u in urls) {
      _file(u);
    }
  }

  /// Fetches clips before any page plays them (the home screen warms the greeting, so «يا تاكسيستا» is answered
  /// from the phone itself, owner 2026-12-19). No player is made for it.
  static void warm(Iterable<String> urls) {
    for (final u in urls) {
      fileFor(u, _shared, _defaultFolder);
    }
  }

  static Directory get _defaultFolder => Directory('${Directory.systemTemp.path}/voice_clips');

  Future<File?> _file(String url) => fileFor(url, _client, _folder);

  /// the clip's file on the phone, fetched once per run of the app (null: play it from the network)
  static Future<File?> fileFor(String url, http.Client client, Directory folder) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme || !uri.scheme.startsWith('http')) return Future.value(null);
    return _files[url] ??= () async {
      try {
        final file = File('${folder.path}/${fileKey(url)}${_ext(uri.path)}');
        final r = await client.get(uri).timeout(fetchFor);
        if (r.statusCode != 200 || r.bodyBytes.isEmpty) throw StateError('clip ${r.statusCode}');
        await folder.create(recursive: true);
        await file.writeAsBytes(r.bodyBytes, flush: true);
        return file;
      } catch (_) {
        _files.remove(url); // next time it is asked again
        return null;
      }
    }();
  }

  static String _ext(String path) {
    final dot = path.lastIndexOf('.');
    final ext = dot < 0 ? '' : path.substring(dot).toLowerCase();
    return const {'.mp3', '.m4a', '.aac', '.wav', '.ogg', '.opus'}.contains(ext) ? ext : '.mp3';
  }

  @override
  Future<bool> play(String url) async {
    await stop();
    final clip = _playing = Completer<bool>();
    _ended ??= _player.onPlayerComplete.listen((_) => _end(_playing, true));
    // the mouth moves while the player really plays, and stops with it
    _state ??= _player.onPlayerStateChanged.listen((s) => _sounding.value = s == PlayerState.playing && _playing != null);
    try {
      // a clip that is slow to arrive is streamed; it is still kept for the next time
      final file = await _file(url).timeout(waitFor, onTimeout: () => null);
      if (_playing != clip) return await clip.future; // stopped while it was arriving
      await _player.play(file != null ? DeviceFileSource(file.path) : UrlSource(url)).timeout(const Duration(seconds: 8));
      if (_playing == clip) _sounding.value = true;
    } catch (_) {
      _end(clip, false);
    }
    // a clip is a few seconds long; a player that never says it ended does not hold the talk
    return clip.future.timeout(const Duration(seconds: 25), onTimeout: () {
      if (_playing == clip) _playing = null;
      _sounding.value = false;
      return true;
    });
  }

  void _end(Completer<bool>? clip, bool ok) {
    if (clip == null || clip.isCompleted) return;
    if (_playing == clip) {
      _playing = null;
      _sounding.value = false;
    }
    clip.complete(ok);
  }

  @override
  Future<void> stop() async {
    _end(_playing, true);
    _sounding.value = false;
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
    unawaited(_state?.cancel());
    unawaited(_player.dispose());
  }
}
