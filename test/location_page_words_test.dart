import 'package:flutter_test/flutter_test.dart';
import 'package:taxista/translations/translation.dart';

/// Apple refused the captain app (5.1.1(iv), 2026-12-09) for a page that pushed «allow» before the
/// phone's own location question. The rider page stays neutral: it explains and continues.
void main() {
  test('the page before the location question never tells the rider what to pick', () {
    for (final lang in ['ar', 'en']) {
      final words = ['text_allowpermission1', 'text_allowpermission2', 'text_loc_permission_user', 'text_continue']
          .map((k) => languages[lang][k] as String)
          .join(' ')
          .toLowerCase();
      for (final bad in ['allow', 'enable', 'agree', 'السماح', 'اسمح', 'تمكين', 'يرجى', 'موافق']) {
        expect(words.contains(bad), isFalse, reason: '$lang: $bad');
      }
    }
  });
}
