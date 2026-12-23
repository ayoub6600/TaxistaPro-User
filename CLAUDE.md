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

### 2026-12-23 — إعادة محاولة iOS دون تجاوز التحقق
- Source d5f774a: preserve two existing release-94 glyphs (payment/watch_later) explicitly in Dart; no UI, pubspec, native source or asset-file changes.
- Flutter 3.47.2 e16cf749cc + Xcode 26.6/17F109; original release checkout path, exact Podfile.lock, process-local SOURCE_DATE_EPOCH=1797294387 (original release start, 15 Dec 2026 00:26:27 UTC).
- Verify the build against the original 6.9.8+94 xcarchive: MaterialIcons-Regular.otf SHA256 ee7a0e2cd18c8bf8a3079052692cb0524f8e9119f91332a30400cd1e6f666dc9 matches byte-for-byte (299 glyphs); FirebaseDatabase SHA256 362383eb0803aecb7bd81ffaa3ba2643e86043b65c4525a502f93e0d2df52e1e matches byte-for-byte. No asset or FirebaseDatabase warning remains.
- Full Flutter suite: 1067 passed, 87 skipped, zero failures. Stage attempt built an unsigned xcarchive but Shorebird blocked upload (exit 70): CryptoSwift alone, 432 breaking differences; historical same-day builds logged similar differences despite matching sources, suggesting nondeterministic native compilation. No native/assets overrides; no artifact substitution or store release. Current iOS patch 15 stable 100%, Android patch 16 stable 100% unchanged. A new iOS store release is the safe next route if explicit approval is given.

### 2026-12-23 — iOS staging مع Shorebird 1.6.161
- Official CLI 1.6.161 installed separately; unchanged pinned Flutter 3.47.2 / e16cf749cc, original checkout and timestamp, matching Podfile.lock. Historical iOS #1–15 all used native-diff override; #13–15 also used asset-diff override. Source from #15 (c0c0afd) to 3395781 changes Dart/tests/docs only, not plugin/native dependencies.
- Successful dry-run exit 0 (63 CryptoSwift differences, no FirebaseDatabase/asset/lock warning), reported No issues detected. AOT link 63.1% vs previous stable #15 63.2% (performance warning comparable); user explicitly approved staging despite known warning.
- iOS 6.9.8+94 source 3395781: staging Patch **#17** (ID 954773), arm64 ~2.85 MB, 2026-12-23; confirmed **staging 100%**, not rolled back. Actual rebuild showed 71 CryptoSwift differences only; native remains unchanged on device. No override flags; no store build, no stable promotion. Android #16 stable and iOS #15 stable remain 100%.
- Device QA prerequisite: local development-signed copy of original release configured for staging only, signature/profile verified, no installation and no existing device app/data altered. Real-device test required before stable promotion.

### 2026-12-23 — iOS #17 physical staging boot
- User approved in-place developer QA install without deletion. Matching v6.9.8+94 app on paired iPhone 15 Pro Max was upgraded directly with devicectl; no uninstall, app-data wipe or reset. Existing patch #15 cache remained present.
- Normal launch downloaded the staging patch #17. Read-only updater pointer metadata before relaunch: next_boot_patch 17, last_booted_patch 15. After normal relaunch: next_boot_patch 17, last_booted_patch 17, currently_booting_patch null, boot_started_at null. No fatal crash observed in the app console. This proves real-device installation and successful updater boot; visual economy service selection confirmation remains pending (no trip placed).
- Stable promotion requires approved visual QA. The QA app is development-signed and points at staging. To restore ordinary stable channel after promotion, prepare/verify an equivalent separate local signed copy with stable/default channel and, only with user approval, install directly over the same app without uninstall or resetting data, then verify pointer state. Existing in-place staging install retained the cache, but login/data preservation cannot be guaranteed before the restoration is checked. No device restoration or stable promotion yet.

### 2026-12-23 — iOS #17 stable للجميع
- After physical boot verification and the owner confirmed visual testing/authorized rollout, exact existing Patch **#17** (ID 954773) for iOS release **6.9.8+94** was promoted from staging to **stable 100%**. Hosted list independently verified iOS #17 arm64 stable 100%, not rolled back; existing Android #16 (ID 954527) stable 100% unchanged. No recompile, override, main merge or store build for promotion.
- The owner device already runs #17; a separate same-bundle development-signed stable-channel QA copy has been prepared/verified. Device was temporarily locked; restoration awaits unlock and will be an in-place install only, with no deletion and no reset. Public release is complete regardless of device-specific restoration.

- Restoration completed after phone unlock: a separate verified development-signed original release copy with channel stable was directly installed over the same existing build (no uninstall/reset). Normal launch kept pointers next_boot_patch 17 and last_booted_patch 17, currently_booting_patch null, boot_started_at null. No fatal app console error observed. The owners iPhone is back on stable update channel and runs public #17; original store release and Android remained untouched.

## 2026-12-23 — «جيب لي»: المحل والكابتن مع بعض (store flow)
- الـ branches: `feature/rider-store-flow` (خط المتجر 6.9.7+93، فوق `feature/rider-jibli`) و`feature/rider-store-flow-b` (خط 6.9.8+94 اللي فيه «احكي مع تاكسيستا»، فوق `release/rider-6.9.7`؛ نفس الشغل + الرد بالصوت). أي تعديل يتعمل على الأول وبعدها `git merge feature/rider-store-flow` في الثاني. العقد: §13 (و§13.11) من `docs/jibli_api.md` في مستودع السيرفر `taxista-jibli-store`؛ التصميم: `design/jibli/store_flow/sim`.
- يحتاج مفتاح السيرفر `store_flow` (لكل بلد، من `/admin-app/jibli`). المفتاح مسكّر أو المفاتيح مش موجودة = كل الشاشات كيف ما كانت بالضبط، والتطبيق ما يبعتش `missing_pref`.
- شن زاد (كله في `lib/jibli/`):
  - تأكيد الطلب: سطر واحد مسكّر «لو صنف مش موجود؟ · ابعت لي» يفتح اختيارات السيرفر الثلاثة لما يضغطه بس؛ `missing_pref` في quote / order / retry؛ الخدمة في سطرين (`fee_base` + `shop_extra`) و`shop_line` تحت الزر.
  - المحل: «المحل يجهّز» / «الكابتن يشري» على بطاقة المحل وصفحته (`fulfil_mode`).
  - التتبع: مربع المحل (يرنّ بعدّاد، أكّد، جاهز، ما ردّش) ومربع الكابتن، و`shop_line`، وسطور الأصناف اللي تسكّرت (`jibli_store_flow.dart`).
  - بطاقة الصنف الناقص (`jibli_missing_card.dart`): على صفحة الطلب، وتطلع مرة وحدة كـ sheet؛ الرد بـ `via:"card"`؛ `low_balance` يفتح الشحن والحالة تبقى مفتوحة.
  - مكالمة «مساعد تاكسيستا» داخل التطبيق (`jibli_call_page.dart` الوجه، `jibli_call_session.dart` المنطق، `jibli_call_voice.dart` الرنة والمقاطع والسمع، `jibli_call_watch.dart` تطلع فوق أي شاشة ومن الإشعارات `jibli_missing` / `jibli_missing_call`).
  - النتائج: «تشال» / «يستنى ردّك» على الأصناف، السطور في الفاتورة، والإلغاء بسبب صنف ناقص («رجعتلك … كاملة للمحفظة») من غير ما يطلع الكود `missing_item`.
- الصوت: المقاطع تتشغّل على الخطين بـ `audioplayers` (موجود من قبل)؛ اللي ما عندهاش مقطع تتعرض نصًا (~3 ثواني للجملة). الرنة: `notification_sound.mp3` الموجود + اهتزاز (التليفون الصامت يهتز بس).
- الرد بالصوت: خط 6.9.7 ما فيهش تعرّف على الكلام (`MissingCallEars` = `NoEars`، الأزرار بس). خط 6.9.8: `lib/jibli/jibli_call_ears.dart` (`PhoneCallEars` فوق `PhoneEars.shared` و`VoiceListen.sentence`) يتركّب مرة في `main()` بـ `PhoneCallEars.install()`: يسمع بعد ما تخلص المقاطع بس، يطابق `call.keywords` بقاعدة `VoiceWake.words/norm`، يرد بـ `via:"voice"`، ما فهمش → `replies.unclear` مرة وحدة ومحاولة ثانية وبعدها الأزرار. يستعمل الميكروفون المسموح به من قبل بس (`warm()`): سؤال الإذن ما يطلعش فوق مكالمة.
- ما تجرّبش على تليفون حقيقي (الجلسة ممنوعة من المحاكي والبناء): تسليم الصوت بين الرنة ← المقاطع ← الميكروفون على iPhone و Android لازم يتجرّب قبل ما يتفتح `store_flow` للناس.
- Shorebird: Dart بس. ما فيش package جديد ولا native ولا assets ولا خطوط. **الأيقونات: ما فيش ولا أيقونة جديدة** (كلها مستعملة من قبل في `lib/`).
- خارج `lib/jibli/` تغيّر سطور قليلة بس: `lib/functions/notifications.dart` (3 مواضع للإشعارين) و`lib/pages/onTripPage/map_page.dart` (`JibliCallWatch.flush()`).
- عينات السيرفر الحقيقية: `test/fixtures/jibli_v13/*.json` نسخة طبق الأصل من `docs/fixtures/jibli_v13` في مستودع السيرفر (`rider_*.json` + `push_samples.json`؛ ما تتعدّلش هنا أبدًا، تتنسخ من جديد لما السيرفر يغيّرها). `test/jibli_real_samples_test.dart` يعدّيها من `JibliApi.read` (نفس طريق الشاشات) للموديلات والشاشات. لو اختلف شي: الإصلاح في التطبيق، مش في العينة.
- من العينات الحقيقية (2026-12-23): الطلب الملغي `money.held` فيه 0 وما فيش مبلغ راجع ← السطر «رجعتلك فلوسك كاملة للمحفظة.» من غير رقم؛ عنوان «في المحل» على طلب store flow هو `status_label` متاع السيرفر وتحته `shop_line` مرة وحدة؛ `JibliTrackFrame` التفاصيل فيه `Flexible` (كانت تطلع برا الشاشة على 360×640 و375×667 مع سطور السيرفر الطويلة).
- الاختبارات: `test/jibli_store_flow_test.dart` (كل بند + «المفاتيح مش موجودة = كيف قبل») و`test/jibli_fakes.dart` (سيرفر وهمي، رنة صامتة، فم وأذن وهميين)؛ وعلى خط 6.9.8 زيادة `test/jibli_call_ears_test.dart` (الرد بالصوت فوق أذن المساعد الوهمية).
