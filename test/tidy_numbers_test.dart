import 'package:flutter_test/flutter_test.dart';
import 'package:taxista/utils/tidy_numbers.dart';

/// Owner 2026-12-14: «لما تكون الدقائق 1.876 تبدأ أرقام طويلة جدًا».
void main() {
  test('minutes are whole, and a started minute is one', () {
    expect(TidyNumbers.minutes('1.876'), '2');
    expect(TidyNumbers.minutes(1.876), '2');
    expect(TidyNumbers.minutes('12.3333333'), '12');
    expect(TidyNumbers.minutes(0.2), '1');
    expect(TidyNumbers.minutes(0), '0');
    expect(TidyNumbers.minutes('7'), '7');
    expect(TidyNumbers.minutes(null), '');
    expect(TidyNumbers.minutes('—'), '—');
  });

  test('kilometres keep one decimal at most', () {
    expect(TidyNumbers.km('1.8763'), '1.9');
    expect(TidyNumbers.km(3.0), '3');
    expect(TidyNumbers.km('12.04'), '12');
    expect(TidyNumbers.km('0.449'), '0.4');
    expect(TidyNumbers.km('x'), 'x');
  });
}
