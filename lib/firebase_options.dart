import 'package:firebase_core/firebase_core.dart';

/// ⚠️ قيم مؤقتة (Placeholder). استبدلها بإعدادات تطبيق أندرويد الحقيقية من
/// Firebase Console ← إعدادات المشروع ← تطبيقاتك ← Android
/// (القيم موجودة في ملف google-services.json: api_key و mobilesdk_app_id
/// و project_id و project_number). هذه القيم ليست أسرارًا.
class DefaultFirebaseOptions {
  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyBeYOFf3SQ6tyPm42y2dmdekt_H4s_OaTE',
    appId: '1:692386616385:android:39d0a57317f02ff055a2c0',
    messagingSenderId: '692386616385',
    projectId: 'rg-points',
    storageBucket: 'rg-points.firebasestorage.app',
  );

  static bool get isPlaceholder => android.apiKey.startsWith('PLACEHOLDER');
}
