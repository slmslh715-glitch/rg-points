import 'package:cloud_firestore/cloud_firestore.dart';

typedef Json = Map<String, dynamic>;

List<String> _strs(dynamic v) => (v as List?)?.map((e) => e.toString()).toList() ?? <String>[];

class Agency {
  final String id, name;
  const Agency(this.id, this.name);
  factory Agency.from(DocumentSnapshot<Json> d) => Agency(d.id, (d.data()?['name'] as String?) ?? '');
}

class Range {
  final String id, agencyId, name;
  final int pointCount;
  const Range(this.id, this.agencyId, this.name, this.pointCount);
  factory Range.from(DocumentSnapshot<Json> d) {
    final m = d.data() ?? {};
    return Range(d.id, (m['agencyId'] as String?) ?? '', (m['name'] as String?) ?? '',
        (m['pointCount'] as num?)?.toInt() ?? 0);
  }
}

class Pt {
  final String id, rangeId, agencyId, code;
  final double lat, lng;
  const Pt(this.id, this.rangeId, this.agencyId, this.code, this.lat, this.lng);
  factory Pt.from(DocumentSnapshot<Json> d) {
    final m = d.data() ?? {};
    return Pt(
      d.id,
      (m['rangeId'] as String?) ?? '',
      (m['agencyId'] as String?) ?? '',
      (m['code'] as String?) ?? '',
      (m['lat'] as num?)?.toDouble() ?? 0,
      (m['lng'] as num?)?.toDouble() ?? 0,
    );
  }
}

/// مجلد فرعي داخل منطقة (خاص بالعضو).
class SubFolder {
  final String id, rangeId, name;
  final List<String> ids;
  const SubFolder(this.id, this.rangeId, this.name, this.ids);
  factory SubFolder.from(DocumentSnapshot<Json> d) {
    final m = d.data() ?? {};
    return SubFolder(d.id, (m['rangeId'] as String?) ?? '', (m['name'] as String?) ?? '', _strs(m['ids']));
  }
}

/// «مجلداتي»: مجلد خاص بالعضو داخل إقليم.
class OwnFolder {
  final String id, agencyId, name;
  final List<String> ids;
  const OwnFolder(this.id, this.agencyId, this.name, this.ids);
  factory OwnFolder.from(DocumentSnapshot<Json> d) {
    final m = d.data() ?? {};
    return OwnFolder(d.id, (m['agencyId'] as String?) ?? '', (m['name'] as String?) ?? '', _strs(m['ids']));
  }
}

class UserDoc {
  final String uid, name, contact, status;
  final List<String> ags, access, hidden;
  const UserDoc(this.uid, this.name, this.contact, this.status, this.ags, this.access, this.hidden);
  bool get approved => status == 'approved';
  factory UserDoc.from(DocumentSnapshot<Json> d) {
    final m = d.data() ?? {};
    return UserDoc(d.id, (m['name'] as String?) ?? '', (m['contact'] as String?) ?? '',
        (m['status'] as String?) ?? 'pending', _strs(m['ags']), _strs(m['access']), _strs(m['hidden']));
  }
}

/// بيانات المسؤول من admins/{uid}. غياب role = أدمن رئيسي (توافق مع النسخ القديمة).
class AdminInfo {
  final String role;
  final Map<String, bool> perms;
  const AdminInfo(this.role, this.perms);
  bool get isOwner => role == 'owner';
  bool can(String p) => isOwner || (perms[p] ?? false);

  factory AdminInfo.from(DocumentSnapshot<Json> d) {
    final m = d.data() ?? {};
    final p = <String, bool>{};
    final raw = m['perms'];
    if (raw is Map) {
      raw.forEach((k, v) => p[k.toString()] = v == true);
    }
    return AdminInfo((m['role'] as String?) ?? 'owner', p);
  }

  static const permLabels = <String, String>{
    'manageMembers': 'إدارة الأعضاء (قبول/رفض/صلاحيات/إخفاء)',
    'manageLibrary': 'إدارة المكتبة (أقاليم/مناطق/علامات)',
    'viewActivity': 'عرض النشاط والأجهزة',
    'deleteMembers': 'حذف وحظر الأعضاء',
    'manageSync': 'إعدادات المزامنة',
  };

  static const defaultModeratorPerms = <String, bool>{
    'manageMembers': true,
    'manageLibrary': true,
    'viewActivity': true,
    'deleteMembers': false,
    'manageSync': false,
  };
}

/// جهاز/جلسة عضو. يُعدّ متصلًا إذا كان نشطًا وآخر ظهور خلال 7 دقائق.
class DeviceRec {
  final String id, name, platform, appVersion;
  final bool active;
  final DateTime? lastSeen, startedAt;
  const DeviceRec(this.id, this.name, this.platform, this.appVersion, this.active, this.lastSeen, this.startedAt);
  bool get online =>
      active && lastSeen != null && DateTime.now().difference(lastSeen!).inMinutes < 7;
  factory DeviceRec.from(DocumentSnapshot<Json> d) {
    final m = d.data() ?? {};
    DateTime? t(dynamic v) => v is Timestamp ? v.toDate() : null;
    return DeviceRec(d.id, (m['name'] as String?) ?? 'جهاز', (m['platform'] as String?) ?? '',
        (m['appVersion'] as String?) ?? '', m['active'] == true, t(m['lastSeen']), t(m['startedAt']));
  }
}

class ActivityRec {
  final String type, detail, deviceId;
  final DateTime? at;
  const ActivityRec(this.type, this.detail, this.deviceId, this.at);
  factory ActivityRec.from(DocumentSnapshot<Json> d) {
    final m = d.data() ?? {};
    final a = m['at'];
    return ActivityRec((m['type'] as String?) ?? '', (m['detail'] as String?) ?? '',
        (m['deviceId'] as String?) ?? '', a is Timestamp ? a.toDate() : null);
  }

  static const typeLabels = <String, String>{
    'open': 'فتح التطبيق',
    'logout': 'تسجيل خروج',
    'go': 'انتقال إلى الخريطة',
    'copy': 'نسخ علامات',
    'folder_create': 'إنشاء مجلد فرعي',
    'folder_delete': 'حذف مجلد فرعي',
    'own_create': 'إنشاء مجلد في «مجلداتي»',
    'own_delete': 'حذف مجلد من «مجلداتي»',
    'refresh': 'تحديث يدوي',
  };
  String get label => typeLabels[type] ?? type;
}

/// عضو محظور (banned_users/{uid}).
class BannedRec {
  final String uid, name, contact, reason;
  final DateTime? at;
  const BannedRec(this.uid, this.name, this.contact, this.reason, this.at);
  factory BannedRec.from(DocumentSnapshot<Json> d) {
    final m = d.data() ?? {};
    final a = m['bannedAt'];
    return BannedRec(d.id, (m['name'] as String?) ?? '', (m['contact'] as String?) ?? '',
        (m['reason'] as String?) ?? '', a is Timestamp ? a.toDate() : null);
  }
}
