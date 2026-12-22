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

### 2026-12-23 (توقيت ليبيا) — توصيل Shorebird
- Android: الإصدار المنشور `6.9.8+94`، Patch **#16** (المرجع 954527)، بتاريخ 2026-12-23؛ تم التحقق من `stable` بنسبة 100% لكل معماريات Android الثلاث. لم تظهر اختلافات native/assets في Shorebird، ولم تُستخدم أي أعلام لتجاوزها.
- الاختبارات: نجح `flutter pub get`، ونجحت مجموعة `flutter test` كاملة: 1067 ناجحًا، 87 متخطاة، صفر فشل. تم تصحيح اختبار تاريخ سجل المشاوير في `5c3329b` بتثبيت الساعة في الاختبار فقط؛ الاختبار المستهدف 11/11 ناجح. هذا هو الـ commit الذي بُني منه Patch #16.
- iOS: الإصدار `6.9.8+94` ما زال على Patch **#15** السابق. توقف النشر الجديد عند Shorebird (exit 70) بسبب اختلافات native في `CryptoSwift.framework/CryptoSwift` و`FirebaseDatabase.framework/FirebaseDatabase`، واختلاف asset في `App.framework/flutter_assets/fonts/MaterialIcons-Regular.otf`. لم يُنشر Patch جديد ولم يُستخدم `--allow-native-diffs` أو `--allow-asset-diffs`.
- لم يتغير رقم الإصدار في pubspec ولم يتم الدمج في main.
