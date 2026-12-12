# Réf Guide (النقاط المرجعية) — دليل الإعداد

تطبيق Flutter (أندرويد) + Firebase (Spark المجانية) + لوحة أدمن ويب على GitHub Pages + بناء APK تلقائي عبر GitHub Actions.

> **حالة الشيفرة:** كُتبت دون تشغيل Flutter في بيئة الكتابة، لذا لم تُجرَّب على جهاز. توقّع أن يظهر في أول بناء خطأ أو خطآن بسيطان في الصياغة؛ أرسل لي نص الخطأ وأصلحه فورًا.

## 1) Firebase (مرة واحدة)
1. أنشئ مشروعًا في Firebase Console (خطة Spark).
2. **Authentication** ← تفعيل «البريد الإلكتروني/كلمة المرور» فقط.
3. **Firestore Database** ← إنشاء قاعدة (وضع الإنتاج) ثم الصق محتوى `firestore.rules` في تبويب Rules ← نشر.
4. أضف **تطبيق Android** باسم الحزمة `com.khiro.rgpoints` وانسخ القيم إلى `lib/firebase_options.dart`:
   `api_key` ← apiKey، `mobilesdk_app_id` ← appId، `project_number` ← messagingSenderId، `project_id` ← projectId.
   (لا حاجة لملف google-services.json.)
5. أضف **تطبيق Web** وانسخ `firebaseConfig` إلى `admin_web/index.html`.
6. **Authentication ← Settings ← Authorized domains** ← أضف `USERNAME.github.io`.
7. **حساب المسؤول:** أنشئ مستخدمك (بريد/كلمة مرور) من Authentication ← Users، انسخ **UID**، ثم في Firestore أنشئ مجموعة `admins` ووثيقة معرّفها = ذلك UID (يكفي حقل `createdAt` أي قيمة).

## 2) مفتاح التوقيع (مهم جدًا)
```bash
keytool -genkey -v -keystore upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias rgpoints
base64 -w0 upload.jks   # انسخ الناتج
```
**احتفظ بنسخة احتياطية من `upload.jks` وكلمات المرور.** بدونه لن يقبل الجهاز أي تحديث فوق النسخة المثبتة، وستضطر لحذفها.

## 3) GitHub
1. ارفع المشروع إلى مستودع **عام** (ليعمل رابط التنزيل لدى الأعضاء). Settings ← Pages ← Source: **GitHub Actions**.
2. Settings ← Secrets and variables ← Actions، أضف:
   `KEYSTORE_BASE64` (ناتج base64 أعلاه) و`KEYSTORE_PASSWORD` و`KEY_ALIAS` (= rgpoints) و`KEY_PASSWORD`.
3. أي دفع إلى `main` يبني APK ويرفعه في **Releases** باسم `rgpoints.apk`، ورقم النسخة (`versionCode`) = رقم تشغيل العملية.
4. لوحة الأدمن تُنشر تلقائيًا عند تعديل `admin_web/` على: `https://USERNAME.github.io/REPO/`.

## 4) الإيقاف والتحديث من لوحتك
- **إيقاف/تشغيل:** أزرار في لوحة الويب، فوري.
- **تحديث اختياري:** ضع رقم النسخة الجديدة في «أحدث نسخة» ورابط `https://github.com/USER/REPO/releases/latest/download/rgpoints.apk`.
- **تحديث إجباري/إصلاح خلل:** ارفع «أدنى نسخة» إلى رقم النسخة المصلَّحة.
- التثبيت يتم **فوق** النسخة القديمة دون حذفها (نفس الحزمة ونفس المفتاح، ورقم أعلى).

## 5) أول تشغيل للتطبيق
سجّل الدخول بحساب المسؤول ← قائمة ☰ ← «لوحة التحكم» ← المكتبة: أضف إقليمًا ثم منطقة ثم استورد KML. الأعضاء الجدد يسجلون من التطبيق وتقبلهم من تبويب «الأعضاء».

## ملاحظات
- إخفاء علامات عضو معيّن يُطبَّق داخل التطبيق (انظر `FIRESTORE_DESIGN.md` §4).
- حدود Spark: 50 ألف قراءة و20 ألف كتابة يوميًا؛ الكاش المحلي يقلل القراءات.
- ميزات محذوفة بحسب الطلب: إضافة العلامات من الأعضاء، الفوترة، تصدير PDF.

## المشرفون والحظر والنشاط
- الأدمن الرئيسي = وثيقة `admins/{uid}` بلا حقل `role` (أو `role: owner`). لوحة الويب له وحده.
- لإضافة مشرف: يسجّل حسابه من التطبيق ← تقبله من «الأعضاء» ← تبويب «المشرفون» ← «ترقية عضو إلى مشرف» ثم تضبط صلاحياته.
- «حذف وحظر» يسجّل العضو في `banned_users` ويحذف بياناته؛ ولا يدخل حتى لو بقي حسابه في Authentication. «رفع الحظر» من قائمة المحظورين.
- لا يُتتبَّع IP؛ بدلًا منه تُسجَّل الأجهزة النشطة وآخر الإجراءات داخل بطاقة العضو.
- بعد كل تعديل على `firestore.rules` انسخه إلى Firebase Console ← Firestore ← Rules ← Publish.
