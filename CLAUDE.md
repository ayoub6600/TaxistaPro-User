# ملاحظات للجلسات (Claude Code / Duet)

## 2026-12-22 — «تاكسيستا اقتصادي» هو الاختيار الافتراضي (طلب ايوب)
- الـ branch: `claude/economy-default` (مبني على `release/rider-6.9.7` عند الـ commit c0c0afd).
- ليش: ايوب طلب إن الزبون لما يطلب يلقى «تاكسيستا اقتصادي» مختار من البداية بدل «تاكسيستا مفاوضة».
- الملفات اللي تغيّرت:
  - `lib/functions/parts/routing_eta.dart`: دالة جديدة `economyServiceIndex()` تلقى أول خدمة سعرها ثابت واسمها فيه «اقتصادي»/economy
    (مش «قريبًا» ومش مفاوضة). `takeEtaDetails()` تختارها أولاً، وبعدها `is_default` من السيرفر، وبعدها أول خدمة. اختيار الصوت
    (VoiceBooking.pick) وخدمة نسائي «قريبًا» ما تغيّروش.
  - `lib/functions/functions.dart`: import لـ `ride_pricing_mode.dart`.
  - `test/economy_default_test.dart`: اختبار جديد (يعدّي مع test/voice_assistant_test.dart، 126 اختبار).
- ملاحظة: `flutter test` على لينكس يحتاج `lib/pages/noInternet/noInternet.dart` (الملف اسمه `nointernet.dart`، مشكلة حروف كبيرة/صغيرة قديمة، ما لمستهاش).
- لو صار تعارض مع شغل في `takeEtaDetails`، خلي الترتيب: اقتصادي ← is_default ← 0.

### 2026-12-22 — الدمج والتوصيل
- ايوب وافق على الدمج: انضم PR #1 لـ release/rider-6.9.7 (مش main: main قديم من أكتوبر 2025 وكل الشغل على release/rider-6.9.7).
- يوصل للزبائن بـ Shorebird patch (Dart بس، ما فيش native ولا pubspec ولا assets ولا أيقونات جديدة)، مش نسخة متاجر.
- ما طلعش patch من هنا (ما فيش حساب Shorebird في الجلسة السحابية). الأوامر في PR #1.
