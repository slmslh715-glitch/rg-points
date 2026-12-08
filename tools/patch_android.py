#!/usr/bin/env python3
"""يعدّل مشروع أندرويد المولَّد بـ `flutter create` ليناسب التطبيق:
- minSdk = 23 (مطلوب لـ Firebase)
- صلاحية الإنترنت + استعلام الروابط (url_launcher) + اسم التطبيق بالعربية
- توقيع الإصدار من android/key.properties (لتحديث التطبيق فوق النسخة القديمة)
"""
import re
import sys
from pathlib import Path

root = Path(sys.argv[1] if len(sys.argv) > 1 else ".") / "android" / "app"
gradle = root / "build.gradle.kts"
manifest = root / "src" / "main" / "AndroidManifest.xml"

if not gradle.exists():
    sys.exit("لم أجد android/app/build.gradle.kts. هذا السكربت يدعم قوالب Flutter الحديثة (Kotlin DSL).")

g = gradle.read_text(encoding="utf-8")

if "keystoreProperties" not in g:
    g = "import java.io.FileInputStream\nimport java.util.Properties\n\n" + g
    g = re.sub(
        r"\nandroid \{",
        '\nval keystoreProperties = Properties()\n'
        'val keystorePropertiesFile = rootProject.file("key.properties")\n'
        'if (keystorePropertiesFile.exists()) {\n'
        '    keystoreProperties.load(FileInputStream(keystorePropertiesFile))\n'
        '}\n\nandroid {',
        g, count=1)
    g = re.sub(
        r"(\n\s*)buildTypes \{",
        r'''\1signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }
\1buildTypes {''',
        g, count=1)
    g = g.replace(
        'signingConfig = signingConfigs.getByName("debug")',
        'signingConfig = if (keystorePropertiesFile.exists()) signingConfigs.getByName("release") else signingConfigs.getByName("debug")')

g = re.sub(r"minSdk\s*=\s*flutter\.minSdkVersion", "minSdk = 23", g)
gradle.write_text(g, encoding="utf-8")

m = manifest.read_text(encoding="utf-8")
if "android.permission.INTERNET" not in m:
    m = m.replace("<application", '<uses-permission android:name="android.permission.INTERNET"/>\n    <application', 1)
if "<queries>" not in m:
    m = m.replace(
        "</manifest>",
        '    <queries>\n        <intent>\n            <action android:name="android.intent.action.VIEW"/>\n'
        '            <data android:scheme="https"/>\n        </intent>\n    </queries>\n</manifest>')
m = re.sub(r'android:label="[^"]*"', 'android:label="النقاط المرجعية"', m, count=1)
manifest.write_text(m, encoding="utf-8")
print("تم تعديل ملفات أندرويد بنجاح")
