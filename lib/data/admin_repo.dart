import 'package:cloud_firestore/cloud_firestore.dart';

import 'kml.dart';
import 'models.dart';

/// عمليات المسؤول على المكتبة والأعضاء والإعدادات. الأمان الفعلي في firestore.rules.
class AdminRepo {
  static final db = FirebaseFirestore.instance;

  // ---- أقاليم ----
  static Future<void> addAgency(String name) => db.collection('agencies').add({'name': name});
  static Future<void> renameAgency(String id, String name) => db.doc('agencies/$id').update({'name': name});

  static Future<void> deleteAgency(String id) async {
    final rs = await db.collection('ranges').where('agencyId', isEqualTo: id).get();
    for (final r in rs.docs) {
      await deleteRange(r.id);
    }
    await db.doc('agencies/$id').delete();
    final us = await db.collection('users').where('ags', arrayContains: id).get();
    for (final u in us.docs) {
      await u.reference.update({'ags': FieldValue.arrayRemove([id])});
    }
  }

  // ---- مناطق ----
  static Future<String> addRange(String agencyId, String name) async =>
      (await db.collection('ranges').add({'agencyId': agencyId, 'name': name, 'pointCount': 0})).id;
  static Future<void> renameRange(String id, String name) => db.doc('ranges/$id').update({'name': name});

  static Future<void> deleteRange(String id) async {
    await _deleteByQuery(db.collection('points').where('rangeId', isEqualTo: id));
    final us = await db.collection('users').where('access', arrayContains: id).get();
    for (final u in us.docs) {
      await u.reference.update({'access': FieldValue.arrayRemove([id])});
    }
    await db.doc('ranges/$id').delete();
  }

  static Future<void> _deleteByQuery(Query<Map<String, dynamic>> q) async {
    while (true) {
      final s = await q.limit(400).get();
      if (s.docs.isEmpty) return;
      final b = db.batch();
      for (final d in s.docs) {
        b.delete(d.reference);
      }
      await b.commit();
    }
  }

  // ---- علامات ----
  /// يضيف علامات إلى منطقة متجاهلًا المكرر (بالتعيين). يعيد (المضاف, المتجاهل).
  static Future<(int, int)> addPoints(Range r, List<KmlPoint> list) async {
    final ex = await db.collection('points').where('rangeId', isEqualTo: r.id).get(const GetOptions(source: Source.server));
    final have = ex.docs.map((d) => (d.data()['code'] as String?) ?? '').toSet();
    final fresh = <KmlPoint>[];
    for (final p in list) {
      if (have.add(p.code)) fresh.add(p);
    }
    for (var i = 0; i < fresh.length; i += 400) {
      final b = db.batch();
      for (final p in fresh.skip(i).take(400)) {
        b.set(db.collection('points').doc(), {
          'rangeId': r.id,
          'agencyId': r.agencyId,
          'code': p.code,
          'lat': p.lat,
          'lng': p.lng,
        });
      }
      await b.commit();
    }
    if (fresh.isNotEmpty) {
      await db.doc('ranges/${r.id}').update({'pointCount': FieldValue.increment(fresh.length)});
    }
    return (fresh.length, list.length - fresh.length);
  }

  static Future<void> deletePoints(Range r, List<String> ids) async {
    for (var i = 0; i < ids.length; i += 400) {
      final b = db.batch();
      for (final id in ids.skip(i).take(400)) {
        b.delete(db.doc('points/$id'));
      }
      await b.commit();
    }
    if (ids.isNotEmpty) {
      await db.doc('ranges/${r.id}').update({'pointCount': FieldValue.increment(-ids.length)});
    }
  }

  /// استيراد مجموعات KML كمناطق جديدة داخل إقليم. يعيد (عدد المناطق, عدد العلامات).
  static Future<(int, int)> importGroups(Agency a, List<KmlGroup> groups, Set<String> existingNames) async {
    var nr = 0, np = 0;
    final names = {...existingNames};
    for (final g in groups) {
      var name = g.name.isEmpty ? 'منطقة' : g.name;
      var i = 2;
      final base = name;
      while (names.contains(name)) {
        name = '$base (${i++})';
      }
      names.add(name);
      final rid = await addRange(a.id, name);
      final (added, _) = await addPoints(Range(rid, a.id, name, 0), g.points);
      nr++;
      np += added;
    }
    return (nr, np);
  }

  // ---- الأعضاء ----
  static Future<void> setStatus(String uid, String status) => db.doc('users/$uid').update({'status': status});
  static Future<void> deleteUser(String uid) => db.doc('users/$uid').delete();
  static Future<void> renameUser(String uid, String name) => db.doc('users/$uid').update({'name': name});

  static Future<void> grantAgency(String uid, Agency a, bool on, List<Range> agencyRanges) {
    if (on) return db.doc('users/$uid').update({'ags': FieldValue.arrayUnion([a.id])});
    return db.doc('users/$uid').update({
      'ags': FieldValue.arrayRemove([a.id]),
      'access': FieldValue.arrayRemove(agencyRanges.map((r) => r.id).toList()),
    });
  }

  static Future<void> grantRange(String uid, Range r, bool on) {
    final data = <String, dynamic>{
      'access': on ? FieldValue.arrayUnion([r.id]) : FieldValue.arrayRemove([r.id]),
    };
    if (on) data['ags'] = FieldValue.arrayUnion([r.agencyId]);
    return db.doc('users/$uid').update(data);
  }

  static Future<void> setHidden(String uid, Iterable<String> ids, bool hide) => db.doc('users/$uid').update({
        'hidden': hide ? FieldValue.arrayUnion(ids.toList()) : FieldValue.arrayRemove(ids.toList()),
      });

  // ---- حظر عضو / فك الحظر / الحذف النهائي ----
  /// الحظر: تُبقى بيانات العضو كاملة (وثيقته ومجلداته) وتُوسم حالته banned، ويُسجَّل في banned_users.
  /// فيراه المسؤول في «المحظورون» ويفك حظره بضغطة، ولا يدخل المحظور (يُفحص banned_users عند كل دخول).
  static Future<void> ban(UserDoc u, String reason, String byUid) async {
    await db.doc('banned_users/${u.uid}').set({
      'isBanned': true,
      'bannedAt': FieldValue.serverTimestamp(),
      'reason': reason,
      'name': u.name,
      'contact': u.contact,
      'bannedBy': byUid,
    });
    try {
      // لا تُنشأ وثيقة جديدة هنا: إن كانت مفقودة يكفي سجل الحظر، وتُنشأ عند فك الحظر
      await db.doc('users/${u.uid}').update({'status': 'banned'});
    } on FirebaseException catch (e) {
      if (e.code != 'not-found') rethrow;
    }
  }

  /// فك الحظر: تعود وثيقة العضو بحالة «قيد المراجعة» (فتظهر في طلبات التسجيل فورًا).
  /// إن كانت الوثيقة مفقودة (بعد حذف نهائي أو وثيقة وهمية) تُنشأ من جديد من بيانات سجل الحظر.
  static Future<void> unban(BannedRec b) async {
    final ref = db.doc('users/${b.uid}');
    final d = await ref.get(const GetOptions(source: Source.server));
    if (d.exists && (d.data()?['name'] != null)) {
      await ref.update({'status': 'pending'});
    } else {
      await ref.set({
        'name': b.name.isEmpty ? 'عضو' : b.name,
        'contact': b.contact,
        'status': 'pending',
        'ags': <String>[],
        'access': <String>[],
        'hidden': <String>[],
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
    await db.doc('banned_users/${b.uid}').delete();
  }

  /// الحذف النهائي لبيانات عضو محظور: المجلدات الفرعية ثم الوثيقة نفسها (فلا تبقى وثيقة وهمية).
  /// يبقى سجل الحظر قائمًا؛ وإن فُك الحظر لاحقًا تُنشأ له وثيقة جديدة.
  static Future<void> purge(String uid) async {
    for (final sub in ['folders', 'own', 'devices', 'activity']) {
      await _deleteByQuery(db.collection('users/$uid/$sub'));
    }
    await db.doc('users/$uid').delete();
  }

  static Future<void> clearActivity(String uid) => _deleteByQuery(db.collection('users/$uid/activity'));

  // ---- المشرفون (للأدمن الرئيسي فقط) ----
  static Future<void> promote(UserDoc u) => db.doc('admins/${u.uid}').set({
        'role': 'moderator',
        'name': u.name,
        'perms': AdminInfo.defaultModeratorPerms,
        'createdAt': FieldValue.serverTimestamp(),
      });

  static Future<void> setPerm(String uid, String key, bool v) =>
      db.doc('admins/$uid').update({'perms.$key': v});

  static Future<void> demote(String uid) => db.doc('admins/$uid').delete();

  // ---- الإعدادات ----
  static Future<void> saveConfig(Map<String, dynamic> m) =>
      db.doc('app_config/main').set({...m, 'updatedAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));
}
