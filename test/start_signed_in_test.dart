import 'package:flutter_test/flutter_test.dart';
import 'package:taxista/functions/functions.dart';

/// Riders found themselves on the login page after opening the app on a weak connection (owner 2026-12-14):
/// the first request of the app failing for any reason was read as «signed out».
void main() {
  Future<String> start(List<dynamic> answers) {
    var i = 0;
    return startSignedIn(() async => answers[i++], wait: Duration.zero);
  }

  test('the server answers: he is in', () async {
    expect(await start([true]), '3');
  });

  test('only the server\'s own 401 sends him to the login page', () async {
    expect(await start(['logout']), '2');
    expect(await start([null, 'logout']), '2');
  });

  test('no answer, or a server error, is tried again and never signs him out', () async {
    expect(await start([null, true]), '3', reason: 'a timeout, then the server answers');
    expect(await start([false, true]), '3', reason: 'a 500 during a deploy, then the server answers');
    expect(await start([null, null]), 'retry', reason: 'the page with «حاول مرة أخرى»');
    expect(await start([false, null]), 'retry');
  });
}
