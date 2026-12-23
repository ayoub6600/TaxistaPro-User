# ملاحظات للجلسات (Claude Code / Duet)

## 2026-12-23 — «جيب لي»: المحل والكابتن مع بعض (store flow)
- الـ branch: `feature/rider-store-flow` (خط المتجر 6.9.7+93، فوق `feature/rider-jibli`). العقد: §13 (و§13.11) من `docs/jibli_api.md` في مستودع السيرفر `taxista-jibli-store`؛ التصميم: `design/jibli/store_flow/sim`.
- يحتاج مفتاح السيرفر `store_flow` (لكل بلد، من `/admin-app/jibli`). المفتاح مسكّر أو المفاتيح مش موجودة = كل الشاشات كيف ما كانت بالضبط، والتطبيق ما يبعتش `missing_pref`.
- شن زاد (كله في `lib/jibli/`):
  - تأكيد الطلب: سطر واحد مسكّر «لو صنف مش موجود؟ · ابعت لي» يفتح اختيارات السيرفر الثلاثة لما يضغطه بس؛ `missing_pref` في quote / order / retry؛ الخدمة في سطرين (`fee_base` + `shop_extra`) و`shop_line` تحت الزر.
  - المحل: «المحل يجهّز» / «الكابتن يشري» على بطاقة المحل وصفحته (`fulfil_mode`).
  - التتبع: مربع المحل (يرنّ بعدّاد، أكّد، جاهز، ما ردّش) ومربع الكابتن، و`shop_line`، وسطور الأصناف اللي تسكّرت (`jibli_store_flow.dart`).
  - بطاقة الصنف الناقص (`jibli_missing_card.dart`): على صفحة الطلب، وتطلع مرة وحدة كـ sheet؛ الرد بـ `via:"card"`؛ `low_balance` يفتح الشحن والحالة تبقى مفتوحة.
  - مكالمة «مساعد تاكسيستا» داخل التطبيق (`jibli_call_page.dart` الوجه، `jibli_call_session.dart` المنطق، `jibli_call_voice.dart` الرنة والمقاطع والسمع، `jibli_call_watch.dart` تطلع فوق أي شاشة ومن الإشعارات `jibli_missing` / `jibli_missing_call`).
  - النتائج: «تشال» / «يستنى ردّك» على الأصناف، السطور في الفاتورة، والإلغاء بسبب صنف ناقص («رجعتلك … كاملة للمحفظة») من غير ما يطلع الكود `missing_item`.
- الصوت على الخط هذا: المقاطع تتشغّل بـ `audioplayers` (موجود من قبل)؛ اللي ما عندهاش مقطع تتعرض نصًا (~3 ثواني للجملة). ما فيش تعرّف على الكلام هنا: `MissingCallEars` افتراضيها `NoEars` (الأزرار بس). الرنة: `notification_sound.mp3` الموجود + اهتزاز.
- Shorebird: Dart بس. ما فيش package جديد ولا native ولا assets ولا خطوط. **الأيقونات: ما فيش ولا أيقونة جديدة** (كلها مستعملة من قبل في `lib/`).
- خارج `lib/jibli/` تغيّر سطور قليلة بس: `lib/functions/notifications.dart` (3 مواضع للإشعارين) و`lib/pages/onTripPage/map_page.dart` (`JibliCallWatch.flush()`).
- الاختبارات: `test/jibli_store_flow_test.dart` (كل بند + «المفاتيح مش موجودة = كيف قبل») و`test/jibli_fakes.dart` (سيرفر وهمي، رنة صامتة، فم وأذن وهميين).
