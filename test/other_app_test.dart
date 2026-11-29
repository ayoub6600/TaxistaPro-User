import 'package:flutter_test/flutter_test.dart';
import 'package:taxista/functions/other_app.dart';
import 'package:url_launcher/url_launcher.dart';

void main() {
  test('iPhone: the Captain app link, then its Universal Link, then the App Store', () {
    final steps = OtherApp.captainSteps(ios: true);
    expect(steps.map((s) => s.$1.toString()).toList(), [
      'taxistacaptain://open',
      'https://taxista.aljidartech.com/captain/open',
      'https://apps.apple.com/app/id6739504111',
    ]);
    expect(steps[0].$2, LaunchMode.externalApplication, reason: 'universal-links-only refuses a custom scheme');
    expect(steps[1].$2, LaunchMode.externalNonBrowserApplication, reason: 'never falls into Safari');
  });

  test('Android: the Captain app link, the older kpg link, then the Play Store app, then Play on the web', () {
    expect(OtherApp.captainSteps(ios: false).map((s) => s.$1.toString()).toList(), [
      'taxistacaptain://open',
      'kpg://com.ayoub.driver',
      'market://details?id=com.Ayoub.driver',
      'https://play.google.com/store/apps/details?id=com.Ayoub.driver',
    ]);
  });

  test('stops at the first step that opens; a missing app throws and the next step runs', () async {
    final tried = <String>[];
    final ok = await OtherApp.openCaptain(launcher: (uri, mode) async {
      tried.add(uri.scheme);
      if (uri.scheme == 'taxistacaptain') throw Exception('not installed');
      return true;
    });
    expect(ok, isTrue);
    expect(tried.length, 2);
  });
}
