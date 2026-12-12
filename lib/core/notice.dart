import 'package:flutter/foundation.dart';

/// رسالة تُعرض في شاشة الدخول بعد طرد المستخدم (مثل الحظر).
final ValueNotifier<String?> authNotice = ValueNotifier<String?>(null);
