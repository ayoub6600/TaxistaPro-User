import 'package:flutter_test/flutter_test.dart';
import 'package:taxista/voice_assistant/voice_wake.dart';

/// «يا تاكسيستا» as the phone's recogniser really writes it (owner 2026-12-19: it never woke). The name is made up,
/// so Apple's Arabic recogniser cuts it and spells it its own way; the server saw «تاكسي ستر» on 12-15, and Apple
/// writes «ستة» as a digit. The call is heard by its sound, never by one spelling.
void main() {
  String? rest(String said) => VoiceWake.match(said, own: '')?.rest;

  group('the name by its sound', () {
    test('every way the phone writes «يا تاكسيستا» wakes it', () {
      for (final said in [
        'يا تاكسيستا',
        'يا تاكسي ستا',
        'يا تاكسي ستر', // what the server saw on 12-15
        'يا تاكسي ستة',
        'يا تاكسي سته',
        'يا تاكسي ستّة',
        'يا تاكسي 6', // Apple writes the «six» as a digit
        'يا تاكسي ٦',
        'يا تاكسي ۶',
        'يا تاكسي سيتي',
        'يا تاكسي ستي',
        'يا تاكسي ست',
        'يا تاكسي استا',
        'يا تاكسي ستار',
        'يا تاكسي ستاء',
        'يا تاكسيس تا',
        'يا تا كسيستا',
        'يا تاك سيستا',
        'يا تاكس ستا',
        'يا تكسيستا',
        'يا طاكسيستا',
        'يا تاكسيسته',
        'يا تاكسستا',
        'يا تاكستا',
        'يا تكسته',
        'يا تكسي ستا',
        'يا طكسي ستا',
        'يا تاكسى ستا',
        'يا تاكسيشتا',
        'يا تاكسيسطا',
        'يَا تَاكْسِيسْتَا',
        '‏يا تاكسي ستا', // iOS starts its Arabic with a right-to-left mark
        'يا، تاكسيستا!',
        'ياتاكسيستا',
        'ياتاكسي ستا',
        'ياتاكسي 6',
        'ياا تاكسيستا',
        'Ya Taxista',
        'ya taxi sta',
        'Ya Taxi Star',
        'ya taxi city',
        'yataxista',
        'يا Taxista',
        'يا taxi sta',
        'يا Texista',
        'يا Taksista',
      ]) {
        expect(rest(said), '', reason: said);
      }
    });

    test('«يا تاكسي» alone is a call: the phone often loses the end of the name', () {
      expect(rest('يا تاكسي'), '');
      expect(rest('ياتاكسي'), '');
      expect(rest('يا تكسي'), '');
      expect(rest('يا طاكسي'), '');
      expect(rest('يا taxi'), '');
      expect(rest('يا تاكسي وصلني للسوق'), 'وصلني للسوق');
      expect(rest('والله زحمة يا تاكسي خوذني للمستشفى'), 'خوذني للمستشفى');
    });

    test('what follows the call is his first sentence, whatever the spelling of the name', () {
      expect(rest('يا تاكسي ستة نبي نمشي للجامعة'), 'نبي نمشي للجامعة');
      expect(rest('يا تاكسي 6 وصلني للسوق'), 'وصلني للسوق');
      expect(rest('والله زحمة يا تاكسي ستر خوذني للمستشفى'), 'خوذني للمستشفى');
      expect(rest('ياتاكسي ستا نبي نروح للحوش'), 'نبي نروح للحوش');
      expect(rest('يا تا كسيستا وصلني للمطار'), 'وصلني للمطار');
      expect(rest('يا تاكسي ستا نبي تاكسي'), 'نبي تاكسي');
      expect(rest('Ya Taxi Star نبي نمشي للسوق'), 'نبي نمشي للسوق');
      expect(rest('يا تاكسي نمشي للسوق'), 'نمشي للسوق', reason: 'a request word right after is never taken for the end of the name');
    });

    test('the name as his first word, or in the middle of talk with his request right after it', () {
      expect(rest('تاكسي ستر'), '');
      expect(rest('تاكسي ٦'), '');
      expect(rest('تاكسي ستر نبي نمشي للسوق'), 'نبي نمشي للسوق');
      expect(rest('مرحبا تاكسي ستا'), '');
      expect(rest('Taxi Sta'), '');
      expect(rest('الجو حار تاكسي 6 خوذني للمطار'), 'خوذني للمطار');
      expect(rest('والله زحمة تاكسي ستة وصلني للجامعة'), 'وصلني للجامعة');
    });

    test('the sound of a word', () {
      expect(VoiceWake.sound(VoiceWake.norm('تاكسيستا')), 'تكسست');
      expect(VoiceWake.sound(VoiceWake.norm('Taxista')), 'تكسست');
      expect(VoiceWake.sound(VoiceWake.norm('طاكسيسطه')), 'تكسست');
      expect(VoiceWake.sound(VoiceWake.norm('٦')), 'ست');
      expect(VoiceWake.sound(VoiceWake.norm('city')), 'ست');
      expect(VoiceWake.sound(VoiceWake.norm('تاكسيات')), 'تكست', reason: 'one «س»: never the name');
      for (final name in ['تاكسيستا', 'تاكستا', 'تكسته', 'taxista', 'Taxesta']) {
        expect(VoiceWake.isTaxista(VoiceWake.norm(name)), isTrue, reason: name);
      }
      for (final other in ['تاكسي', 'تاكسيات', 'تاكسيس', 'تكست', 'taxis', 'texts', 'tactics', 'تكلم', 'تاكسيين']) {
        expect(VoiceWake.isTaxista(VoiceWake.norm(other)), isFalse, reason: other);
      }
    });
  });

  group('talk that must NOT wake it', () {
    test('«تاكسي» in ordinary talk, the name talked about, and words that only look alike', () {
      for (final said in [
        '',
        'تاكسي',
        'ركبت تاكسي اليوم',
        'التاكسي تأخر علي',
        'نبي نمشي بالتاكسي',
        'نبي تاكسيات',
        'التاكسيات غاليين',
        'يا سالم وين التاكسي',
        'مع تاكسيستا',
        'احكي مع تاكسيستا',
        'تطبيق تاكسيستا',
        'نزلت تطبيق تاكسيستا أمس',
        'نزلت تطبيق تاكسي ستا نبي نجربه',
        'مكتب تاكسيستا وين',
        'كباتن تاكسيستا نبي نشكرهم',
        'مشيت مع تاكسيستا نبي نرجع',
        'مشيت مع تاكسي 6 نبي نرجع',
        'ركبت تاكسي استاذ نمشي',
        'الجو حار تاكسيستا',
        'شفت تاكسي 6 راكب',
        'نبي نبعت تكست',
        'يا ترى شنو صار',
        'يا ستي',
        'ياسمين جات',
        'يا تونس',
        'يا تاكسيات',
        'تكلم مع صاحبك',
        'نبي قهوة',
      ]) {
        expect(VoiceWake.match(said, own: ''), isNull, reason: said);
      }
    });
  });

  group('the call itself and nothing more', () {
    test('a bare call, or «نبي تاكسي», is answered at once', () {
      expect(VoiceWake.bare(''), isTrue);
      expect(VoiceWake.bare('نبي تاكسي'), isTrue);
      expect(VoiceWake.bare('نبي تكسي'), isTrue);
      expect(VoiceWake.bare('نبي تاكسي للجامعة'), isFalse);
      expect(VoiceWake.bare('وصلني للسوق'), isFalse);
    });

    test('something that sounded like the name is kept on the phone, a few words of it only', () {
      expect(VoiceWake.nearMiss('قلت توا يا تكسيه سيدي نبي نمشي للسوق'), 'يا تكسيه سيدي نبي');
      expect(VoiceWake.nearMiss('Taxi'), 'Taxi');
      expect(VoiceWake.nearMiss('والله زحمة اليوم'), isNull);
    });
  });
}
