import 'dart:io' show Platform;

import 'package:url_launcher/url_launcher.dart';

/// «اشتغل كابتن مع تاكسيستا» (owner 2026-11-29): the side menu opens the Captain app straight away when it is on
/// the phone, else its store page. Tried in order, the first that opens wins:
///  1. the Captain app's own link `taxistacaptain://open` (Captain apps from 6.9.6, both phones);
///  2. iOS: the Universal Link https://taxista.aljidartech.com/captain/open, which every Captain app on iPhone
///     already opens (only as an app link: it never falls into Safari); Android: the older `kpg://` link (Dart
///     writes its host in small letters and Android compares hosts letter for letter, so it may not match);
///  3. the store page (App Store / Google Play, the Play Store app first).
class OtherApp {
  OtherApp._();

  static const _captainUniversal = 'https://taxista.aljidartech.com/captain/open';
  static const _captainAppStore = 'https://apps.apple.com/app/id6739504111';
  static const _captainPlayApp = 'market://details?id=com.Ayoub.driver';
  static const _captainPlayWeb = 'https://play.google.com/store/apps/details?id=com.Ayoub.driver';

  /// what to try, in order (pure: tested)
  static List<(Uri, LaunchMode)> captainSteps({required bool ios}) => [
        // custom schemes: externalApplication (the «universal links only» mode refuses anything that is not https)
        (Uri.parse('taxistacaptain://open'), LaunchMode.externalApplication),
        if (ios) (Uri.parse(_captainUniversal), LaunchMode.externalNonBrowserApplication),
        if (!ios) (Uri.parse('kpg://com.Ayoub.driver'), LaunchMode.externalApplication),
        if (ios)
          (Uri.parse(_captainAppStore), LaunchMode.externalApplication)
        else ...[
          (Uri.parse(_captainPlayApp), LaunchMode.externalApplication),
          (Uri.parse(_captainPlayWeb), LaunchMode.externalApplication),
        ],
      ];

  /// opens the Captain app, or its store page; false when nothing could open (no store either)
  static Future<bool> openCaptain({Future<bool> Function(Uri, LaunchMode)? launcher}) async {
    final launch = launcher ?? (Uri u, LaunchMode m) => launchUrl(u, mode: m);
    for (final (uri, mode) in captainSteps(ios: Platform.isIOS)) {
      try {
        if (await launch(uri, mode)) return true;
      } catch (_) {
        // not on the phone: the next step
      }
    }
    return false;
  }
}
