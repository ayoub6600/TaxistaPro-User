import 'package:flutter_test/flutter_test.dart';
import 'package:taxista/voice_assistant/voice_cancel.dart';

/// «نبي نلغي» on the search screen (owner 2026-12-19), with the reasons the app shows before a captain accepts.
void main() {
  const before = [
    {'id': 11, 'reason': 'غيرت رأيي'},
    {'id': 12, 'reason': 'أجرب التطبيق'},
    {'id': 13, 'reason': 'طوّل البحث وما لقيتش كابتن'},
    {'id': 14, 'reason': 'حطيت المكان غلط'},
  ];
  const after = [
    {'id': 21, 'reason': 'لقيت وسيلة ثانية'},
    {'id': 22, 'reason': 'الكابتن بعيد عليّ'},
    {'id': 23, 'reason': 'الكابتن طلب سعر أكثر'},
    {'id': 24, 'reason': 'ما عاد نحتاجها'},
  ];

  test('the words of a cancel', () {
    for (final said in [
      'نبي نلغي',
      'ألغي',
      'الغي',
      'لغيه',
      'الغيه',
      'نلغوه',
      'تلغيه',
      'ابي الغي المشوار',
      'خلاص ما نبيش',
      'ما نبيش',
      'ما عاد نبيه',
      'خلاص بطلت',
      'ما نبيش نستنى',
      'كنسل',
      'كنسله',
      'cancel',
      'لا نبي نلغي',
      'يا تاكسيستا الغي الطلب',
      'غيرت رأيي',
      'إلغاء',
      'الإلغاء',
      'نبي نلغي حطيت المكان غلط',
    ]) {
      expect(VoiceCancel.wants(said), isTrue, reason: said);
    }
  });

  test('never its refusal, nor talk that only looks like it', () {
    for (final said in [
      '',
      'ما تلغيش',
      'ماتلغيش',
      'لا تلغيه',
      'ما نبيش نلغي',
      'ما نبيش الغي',
      'مش حنلغي',
      'بلاش نلغي',
      'خليها',
      'نستنوا الكابتن',
      'اللغة العربية',
      'نبي نمشي للسوق',
      'وين الكابتن',
      'الأول',
      'بلغ الكابتن',
      'المبلغ قداش',
    ]) {
      expect(VoiceCancel.wants(said), isFalse, reason: said);
    }
  });

  test('he keeps the ride', () {
    for (final said in ['خليها', 'لا لا خليها', 'نكملوا', 'نستنى', 'ما تلغيش', 'ما نبيش نلغي', 'خلاص نستنوا الكابتن', 'بلاش']) {
      expect(VoiceCancel.keeps(said), isTrue, reason: said);
    }
    for (final said in ['نبي نلغي', 'ما نبيش نستنى', 'غيرت رأيي', 'الأول', '']) {
      expect(VoiceCancel.keeps(said), isFalse, reason: said);
    }
  });

  test('his answer to «نأكدوا؟»', () {
    for (final yes in ['ايوا', 'اكد', 'نعم', 'كمل الإلغاء', 'الغي', 'تمام', 'باهي', 'موافق']) {
      expect(VoiceCancel.confirms(yes), isTrue, reason: yes);
    }
    for (final no in ['لا', 'لا خليها', 'نستنى الكابتن', 'ما تلغيش']) {
      expect(VoiceCancel.confirms(no), isFalse, reason: no);
    }
    expect(VoiceCancel.confirms('قداش الرسوم'), isNull);
  });

  test('his reason, matched to the app\'s own list', () {
    String? id(String said, [List<Map> list = before]) => VoiceCancel.reason(said, list, loose: false)?.value;
    expect(id('غيرت رأيي'), '11');
    expect(id('غيرت رايي'), '11');
    expect(id('ما عاد نبيه، غيرت فكرتي'), '11');
    expect(id('كنت بس نجرب'), '12');
    expect(id('نجرب التطبيق'), '12');
    expect(id('طوّل واجد'), '13');
    expect(id('ما لقيتش كابتن'), '13');
    expect(id('حطيت العنوان غلط'), '14');
    expect(id('المكان غلط'), '14');
    expect(id('الثاني'), '12', reason: 'the reasons are on the screen in this order');
    expect(id('الرابع'), '14');
    expect(id('رقم واحد'), '11');
    expect(id('لقيت تاكسي ثاني', after), '21');
    expect(id('خوي جاي ياخذني', after), '21');
    expect(id('بعيد برشا', after), '22');
    expect(id('غالي', after), '23');
    expect(id('ما عاد نحتاجها', after), '24');
    expect(id('والله ما نعرف'), isNull, reason: 'strict: nothing like a reason');
  });

  test('«سبب آخر» with his words, his words as they are, or none at all', () {
    final other = VoiceCancel.reason('سبب آخر عندي ظرف', before)!;
    expect([other.id, other.value, other.asks], [VoiceCancel.other, 'عندي ظرف', false]);
    final asks = VoiceCancel.reason('سبب ثاني', before)!;
    expect([asks.id, asks.asks], [VoiceCancel.other, true]);
    final free = VoiceCancel.reason('عندي ظرف طارئ في البيت', before)!;
    expect([free.id, free.value], [VoiceCancel.other, 'عندي ظرف طارئ في البيت']);
    final none = VoiceCancel.reason('بلا سبب', before)!;
    expect([none.id, none.value, none.asks], [VoiceCancel.other, '', false]);
    expect(VoiceCancel.reason('مش مهم', before)!.value, '');
    expect(VoiceCancel.reason('', before), isNull);
  });
}
