# قبعة القش POS — مشروع أندرويد

تطبيق أندرويد (WebView محلي يعمل بالكامل بدون إنترنت) لنظام الكاشير وإدارة الفرن البلدي والمحل، مع حفظ البيانات محلياً في `LocalStorage` ودعم النسخ الاحتياطي والاستعادة والطباعة.

## هيكل المشروع

```text
Qob3etAlQashAndroid/
├── build.gradle.kts
├── settings.gradle.kts
├── gradle.properties
├── gradlew / gradlew.bat
├── gradle/wrapper/
├── .github/workflows/android-build.yml
└── app/
    ├── build.gradle.kts
    ├── proguard-rules.pro
    └── src/main/
        ├── AndroidManifest.xml
        ├── assets/
        │   ├── index.html
        │   └── manifest.json
        ├── java/com/qob3etalqash/pos/
        │   └── MainActivity.kt
        └── res/
            ├── drawable/
            ├── mipmap-*/
            └── values/
```

## المميزات والتكامل مع أندرويد

- تشغيل كامل بدون إنترنت (`file:///android_asset/index.html`).
- حفظ واستعادة النسخ الاحتياطية `JSON` وتصدير `CSV` عبر منتقي الملفات/الحفظ الرسمي في أندرويد (`SAF`).
- طباعة الفواتير وتقرير `Z-Report` مباشرة عبر `PrintManager` (دعم حفظ PDF والطابعات المتصلة).
- توافق مع **Android 15 (API 35)** وتوزيع الحواف (`WindowInsets`) ودعم لوحة المفاتيح (`IME`).
- مزامنة لون شريط التنقل السفلي مع الوضع الليلي والنهاري.
- أيقونة متكيفة (Adaptive Icon) للأنظمة الحديثة + أيقونات PNG احتياطية لإصدارات Android 6 و7 (`minSdk 23`).
- إدارة حسابات العملاء المتعددة (500+ حساب) محلياً أو **سحابياً عبر Supabase** — راجع [CLOUD_SETUP_AR.md](CLOUD_SETUP_AR.md) وملف [`supabase/schema.sql`](supabase/schema.sql).

## بناء APK

### عبر Android Studio
1. افتح مجلد `Qob3etAlQashAndroid` في Android Studio.
2. انتظر مزامنة Gradle وتثبيت Android SDK 35 عند الطلب.
3. من القائمة اختر **Build → Build Bundle(s) / APK(s) → Build APK(s)**.
4. ستجد الملف في: `app/build/outputs/apk/debug/app-debug.apk`.

### عبر سطر الأوامر
```bash
./gradlew assembleDebug
```

### عبر GitHub Actions
يوجد workflow جاهز في `.github/workflows/android-build.yml` يبني ملف `app-debug.apk` تلقائياً ويرفعه كـ Artifact مع كل push أو PR إلى `main`.
