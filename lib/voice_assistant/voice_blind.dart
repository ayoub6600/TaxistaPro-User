import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// «وضع الكفيف» (owner 2026-12-17): for a rider who cannot see the screen. The assistant opens by itself when
/// the app comes up, its hello says what he can ask («قداش في محفظتي؟», «افتح مشاويري»), it waits longer for
/// the end of his sentence, and any page he names is opened for him.
class VoiceBlind {
  VoiceBlind._();

  static const _pref = 'voice_blind_on';
  static final on = ValueNotifier<bool>(false);
  static Future<void>? _loading;

  /// the assistant already opened by itself in this run of the app
  static bool greeted = false;

  static Future<void> load() => _loading ??= _load();

  static Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      on.value = prefs.getBool(_pref) ?? false;
    } catch (_) {
      // no store: off
    }
  }

  static Future<void> set(bool value) async {
    on.value = value;
    greeted = true; // turned on from the settings: the assistant is not opened over them
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_pref, value);
    } catch (_) {
      // kept for this run of the app only
    }
  }

  @visibleForTesting
  static void reset() {
    _loading = null;
    greeted = false;
    on.value = false;
  }
}
