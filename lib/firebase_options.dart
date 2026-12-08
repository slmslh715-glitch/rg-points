import 'package:firebase_core/firebase_core.dart';

/// ⚠️ قيم مؤقتة (Placeholder). استبدلها بإعدادات تطبيق أندرويد الحقيقية من
/// Firebase Console ← إعدادات المشروع ← تطبيقاتك ← Android
/// (القيم موجودة في ملف google-services.json: api_key و mobilesdk_app_id
/// و project_id و project_number). هذه القيم ليست أسرارًا.
class DefaultFirebaseOptions {
  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'PLACEHOLDER_API_KEY',
    appId: '1:000000000000:android:0000000000000000000000',
    messagingSenderId: '000000000000',
    projectId: 'your-project-id',
    storageBucket: 'your-project-id.appspot.com',
  );

  static bool get isPlaceholder => android.apiKey.startsWith('PLACEHOLDER');
}
