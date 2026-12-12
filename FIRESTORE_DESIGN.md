# تصميم Firestore لتطبيق «النقاط المرجعية» (خطة Spark)

## 1. المجموعات

| المسار | الحقول | ملاحظات |
|---|---|---|
| `app_config/main` | `enabled` (bool), `disabledMessage`, `minVersionCode` (int), `latestVersionCode` (int), `apkUrl`, `updateNotes`, `syncMode` (instant/periodic/open/manual), `syncIntervalMin`, `allowMemberRefresh` (bool), `updatedAt` | مفتاح الإيقاف والتحديث الإجباري. قراءة عامة، كتابة للمسؤول |
| `admins/{uid}` | `role` (`owner`/`moderator`؛ الغياب = owner), `perms{}`, `name`, `createdAt` | الأدمن الرئيسي يُنشأ يدويًا؛ المشرفون يرقّيهم الرئيسي من التطبيق |
| `banned_users/{uid}` | `isBanned`, `bannedAt`, `reason`, `name`, `contact`, `bannedBy` | يُسجَّل عند «حذف وحظر»؛ يُفحص عند كل دخول |
| `users/{uid}/devices/{deviceId}` | `name`, `platform`, `appVersion`, `active`, `lastSeen`, `startedAt` | الجلسات/الأجهزة النشطة (نبضة كل 3 دقائق) |
| `users/{uid}/activity/{id}` | `type`, `detail`, `at`, `deviceId` | سجل قصير لأهم الإجراءات |

صلاحيات المشرف (`perms`): `manageMembers`, `manageLibrary`, `viewActivity`, `deleteMembers`, `manageSync`. لا يستطيع المشرف حذف الأدمن الرئيسي أو تعديل `admins`، وإيقاف التطبيق/التحديث (`app_config`) للرئيسي وحده.
| `users/{uid}` | `name`, `contact`, `status` (pending/approved/rejected), `ags[]`, `access[]` (معرّفات المناطق), `hidden[]` (معرّفات علامات مخفية), `createdAt` | الوثيقة تُنشأ عند التسجيل بحالة pending |
| `users/{uid}/folders/{fid}` | `rangeId`, `name`, `ids[]` | المجلدات الفرعية للعضو |
| `users/{uid}/own/{oid}` | `agencyId`, `name`, `ids[]` | «مجلداتي» |
| `agencies/{aid}` | `name` | |
| `ranges/{rid}` | `agencyId`, `name`, `pointCount` | |
| `points/{pid}` | `rangeId`, `agencyId`, `code`, `lat`, `lng` | مسطّحة (ليست فرعية) لتسهيل الاستعلام والاستيراد من KML |

سبب تسطيح العلامات: استعلام واحد `where rangeId == X` لكل منطقة، وكتابة دفعية (500 في الدفعة) عند استيراد KML.

## 2. المصادقة (بلا SMS)
بريد وكلمة مرور (Email/Password). حقل «الهاتف أو البريد» في النموذج الأولي يصبح بريدًا فعليًا للدخول، ويُحفظ الاسم في `users`.

## 3. حدود Spark وكيف نبقى داخلها
- 50 ألف قراءة/يوم، 20 ألف كتابة/يوم، 1 جيجابايت تخزين.
- قراءة العلامات تُخزَّن محليًا (Firestore offline cache)، فلا تتكرر القراءة عند كل فتح.
- كل استدعاء `get()` في القواعد يُحتسب قراءة إضافية؛ لذا يُقرأ ملف العضو مرة واحدة لكل طلب.
- وضع المزامنة: «فورية» = مستمع لحظي (`onSnapshot`)، «دورية/عند الفتح/يدوية» = `get()` مع الكاش، وتُقرأ الإعدادات من `app_config/main`.
- لا Cloud Functions (تحتاج Blaze)، لذا كل المنطق في التطبيق والقواعد.

## 4. قيد مهم: إخفاء علامات محددة لكل عضو
قواعد Firestore لا تستطيع تصفية نتائج استعلام حسب قائمة `hidden`. الخياران:
- **(أ) الافتراضي المقترح:** تُجلب علامات المنطقة ويُطبَّق الإخفاء داخل التطبيق. بسيط ورخيص، لكنه ليس حاجزًا أمنيًا صلبًا ضد عضو تقني يستعلم مباشرة.
- **(ب) صلب أمنيًا:** حقل `visibleTo[]` في كل علامة واستعلام `array-contains uid`. أغلى في الكتابة على Spark (كل تغيير يمس وثائق كثيرة).

## 5. التحديث والإيقاف دون حذف النسخة القديمة
- تثبيت APK جديد فوق القديم يعمل بشرط: **نفس اسم الحزمة (applicationId) ونفس مفتاح التوقيع (keystore)**، و`versionCode` أعلى. احتفظ بنسخة احتياطية من الـ keystore.
- عند كل فتح يقرأ التطبيق `app_config/main`:
  - `enabled == false` → شاشة إيقاف برسالتك، ولا بيانات.
  - `versionCode` الحالي < `minVersionCode` → شاشة تحديث إجباري برابط `apkUrl`.
  - أقل من `latestVersionCode` فقط → تنبيه تحديث اختياري.
- ملفات APK تُرفع في GitHub Releases ويوضع رابطها في `apkUrl`.

## 6. لوحة الأدمن الخاصة بك (GitHub Pages)
صفحة ثابتة (HTML + Firebase Web SDK) تدخل إليها ببريدك، وتتيح: تشغيل/إيقاف التطبيق، رسالة الإيقاف، رفع رقم النسخة والرابط وملاحظات التحديث، التحكم في وضع المزامنة. الأمان من القواعد (`isAdmin()`) لا من إخفاء الصفحة.

## 7. المراحل
1. **المرحلة 1 (تبدأ الآن):** مشروع Firebase، المصادقة، `app_config`، `admins`، القواعد، ولوحة الأدمن الأولى (الإيقاف/التحديث).
2. المرحلة 2: هيكل تطبيق Flutter (واجهة RTL، المظهر، الخلفية 80%، الأيقونة)، شاشة الدخول والتسجيل، التحقق من `app_config`.
3. المرحلة 3: واجهة العضو (الأقاليم/المناطق، تصفح/تنظيم/مجلد فرعي، مجلداتي، خرائط قوقل، منع النسخ).
4. المرحلة 4: لوحة تحكم المسؤول داخل التطبيق (المكتبة، KML، الأعضاء والصلاحيات، الطلبات).
5. المرحلة 5: المزامنة بأوضاعها، الاختبار، التوقيع، بناء APK.
