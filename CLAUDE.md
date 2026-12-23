# ملاحظات للجلسات (Claude Code / Duet)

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
