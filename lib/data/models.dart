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
