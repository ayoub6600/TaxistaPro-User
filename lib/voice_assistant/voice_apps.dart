import 'package:flutter/material.dart';

import '../pages/NavigatorPages/editprofile.dart';
import '../pages/NavigatorPages/history.dart';
import '../pages/NavigatorPages/notification.dart';
import '../pages/NavigatorPages/settings.dart';
import '../pages/NavigatorPages/support.dart';
import '../pages/NavigatorPages/walletpage.dart';

/// The pages the assistant opens when he names them (the server says which: wallet, history, support,
/// settings, profile, notifications).
class VoiceApps {
  VoiceApps._();

  static Widget? pageOf(String app) => switch (app) {
        'wallet' => const WalletPage(),
        'history' => const History(),
        'support' => const SupportPage(),
        'settings' => const SettingsPage(),
        'profile' => const EditProfile(),
        'notifications' => const NotificationPage(),
        _ => null,
      };

  /// the assistant's page closes and the page he asked for opens; tests replace it
  static void Function(BuildContext context, String app) open = (context, app) {
    final page = pageOf(app);
    if (page == null || !context.mounted) return;
    final nav = Navigator.of(context);
    nav.pop();
    nav.push(MaterialPageRoute(builder: (_) => page));
  };
}
