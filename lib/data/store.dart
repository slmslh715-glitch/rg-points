import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../core/config.dart';
import 'activity.dart';
import 'models.dart';

/// مخزن بيانات الجلسة. يطبّق أوضاع المزامنة:
/// فورية (مستمعات لحظية) | دورية | عند فتح التطبيق | يدوية (من الكاش حتى يضغط العضو تحديث).
/// المسؤول يعمل دائمًا بمستمعات لحظية ليرى تعديلاته فورًا.
class DataStore extends ChangeNotifier {
  DataStore(this.uid, this.admin, this.cfg);

  final String uid;
  AdminInfo? admin;
  bool get isAdmin => admin != null;
  bool get isOwner => admin?.isOwner ?? false;
  bool can(String p) => admin?.can(p) ?? false;
  AppConfig cfg;
  final db = FirebaseFirestore.instance;

  UserDoc? me;
  List<Agency> agencies = [];
  List<Range> ranges = [];
  final Map<String, List<Pt>> points = {};
  List<SubFolder> folders = [];
  List<OwnFolder> own = [];
  DateTime? lastSync;
  bool ready = false;

  final List<StreamSubscription> _liveSubs = [];
  final Map<String, StreamSubscription> _pointSubs = {};
  StreamSubscription? _folderSub, _ownSub;
  Timer? _timer;
  bool _disposed = false;

  bool get approved => isAdmin || (me?.approved ?? false);
  bool get live => isAdmin || cfg.syncMode == 'instant';
  Set<String> get hidden => isAdmin ? {} : (me?.hidden.toSet() ?? {});

  // ---------- دورة الحياة ----------
  Future<void> start() async {
    await _applyMode(initial: true);
    ready = true;
    _safeNotify();
  }

  void updateCfg(AppConfig c) {
    final changed = c.syncMode != cfg.syncMode || c.syncIntervalMin != cfg.syncIntervalMin;
    cfg = c;
    if (changed) _applyMode();
    _safeNotify();
  }

  Future<void> _applyMode({bool initial = false}) async {
    for (final s in _liveSubs) {
      await s.cancel();
    }
    _liveSubs.clear();
    for (final s in _pointSubs.values) {
      await s.cancel();
    }
    _pointSubs.clear();
    _timer?.cancel();

    if (isAdmin) {
      // صلاحيات المسؤول لحظية: إن غيّرها الأدمن الرئيسي تنعكس فورًا
      _liveSubs.add(db.doc('admins/$uid').snapshots().listen((d) {
        if (d.exists) admin = AdminInfo.from(d);
        _safeNotify();
      }, onError: (_) {}));
      _liveSubs.add(db.collection('agencies').snapshots().listen((s) {
        agencies = s.docs.map(Agency.from).toList()..sort((a, b) => a.name.compareTo(b.name));
        _safeNotify();
      }, onError: (_) {}));
      _liveSubs.add(db.collection('ranges').snapshots().listen((s) {
        ranges = s.docs.map(Range.from).toList()..sort((a, b) => a.name.compareTo(b.name));
        _safeNotify();
      }, onError: (_) {}));
      _startPrivate();
      for (final rid in points.keys.toList()) {
        ensureRange(rid);
      }
      return;
    }

    if (cfg.syncMode == 'instant') {
      _liveSubs.add(db.doc('users/$uid').snapshots().listen((d) async {
        me = d.exists ? UserDoc.from(d) : null;
        await _loadStructure(server: true);
        _startPrivate();
        for (final rid in points.keys.toList()) {
          ensureRange(rid);
        }
        lastSync = DateTime.now();
        _safeNotify();
      }, onError: (_) {}));
    } else {
      await refreshAll(server: initial && cfg.syncMode == 'open');
      if (cfg.syncMode == 'periodic') {
        _timer = Timer.periodic(Duration(minutes: cfg.syncIntervalMin), (_) => refreshAll(server: true));
      }
    }
  }

  void _startPrivate() {
    if (!approved) {
      _folderSub?.cancel();
      _ownSub?.cancel();
      _folderSub = _ownSub = null;
      return;
    }
    _folderSub ??= db.collection('users/$uid/folders').snapshots().listen((s) {
      folders = s.docs.map(SubFolder.from).toList();
      _safeNotify();
    }, onError: (_) {});
    _ownSub ??= db.collection('users/$uid/own').snapshots().listen((s) {
      own = s.docs.map(OwnFolder.from).toList();
      _safeNotify();
    }, onError: (_) {});
  }

  /// يُستدعى عند فتح التطبيق/عودته للواجهة (وضع «عند فتح التطبيق»).
  Future<void> onResume() async {
    if (!isAdmin && cfg.syncMode == 'open') await refreshAll(server: true);
  }

  // ---------- التحميل ----------
  Future<DocumentSnapshot<Json>> _doc(String path, bool server) async {
    final ref = db.doc(path);
    if (server) return ref.get(const GetOptions(source: Source.server));
    try {
      final s = await ref.get(const GetOptions(source: Source.cache));
      if (s.exists) return s;
    } catch (_) {}
    return ref.get();
  }

  Future<QuerySnapshot<Json>> _query(Query<Json> q, bool server) async {
    if (server) return q.get(const GetOptions(source: Source.server));
    try {
      final s = await q.get(const GetOptions(source: Source.cache));
      if (s.docs.isNotEmpty) return s;
    } catch (_) {}
    return q.get();
  }

  Future<void> _loadStructure({required bool server}) async {
    if (me == null || !me!.approved) {
      agencies = [];
      ranges = [];
      return;
    }
    final u = me!;
    final ag = await Future.wait(u.ags.map((id) async {
      try {
        final d = await _doc('agencies/$id', server);
        return d.exists ? Agency.from(d) : null;
      } catch (_) {
        return null;
      }
    }));
    final rg = await Future.wait(u.access.map((id) async {
      try {
        final d = await _doc('ranges/$id', server);
        return d.exists ? Range.from(d) : null;
      } catch (_) {
        return null;
      }
    }));
    agencies = ag.whereType<Agency>().toList()..sort((a, b) => a.name.compareTo(b.name));
    ranges = rg.whereType<Range>().where((r) => u.ags.contains(r.agencyId)).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
  }

  /// تحديث كامل (زر «تحديث الآن» أو الوضع الدوري/عند الفتح).
  Future<void> refreshAll({bool server = true}) async {
    try {
      final u = await _doc('users/$uid', server);
      me = u.exists ? UserDoc.from(u) : null;
      await _loadStructure(server: server);
      _startPrivate();
      for (final rid in points.keys.toList()) {
        await loadPoints(rid, server: server, notify: false);
      }
      lastSync = DateTime.now();
    } catch (_) {}
    _safeNotify();
  }

  int _cmp(Pt a, Pt b) {
    final na = int.tryParse(a.code), nb = int.tryParse(b.code);
    if (na != null && nb != null) return na.compareTo(nb);
    return a.code.compareTo(b.code);
  }

  Future<void> loadPoints(String rid, {bool server = false, bool notify = true}) async {
    try {
      final s = await _query(db.collection('points').where('rangeId', isEqualTo: rid), server);
      points[rid] = s.docs.map(Pt.from).toList()..sort(_cmp);
    } catch (_) {
      points.putIfAbsent(rid, () => []);
    }
    if (notify) _safeNotify();
  }

  /// يضمن تحميل علامات المنطقة؛ وفي الوضع الفوري يفتح مستمعًا لحظيًا لها.
  Future<void> ensureRange(String rid) async {
    if (live) {
      if (_pointSubs.containsKey(rid)) return;
      _pointSubs[rid] = db.collection('points').where('rangeId', isEqualTo: rid).snapshots().listen((s) {
        points[rid] = s.docs.map(Pt.from).toList()..sort(_cmp);
        _safeNotify();
      }, onError: (_) {});
    } else if (!points.containsKey(rid)) {
      await loadPoints(rid);
    }
  }

  List<Pt> visible(String rid) {
    final h = hidden;
    final l = points[rid] ?? const <Pt>[];
    return h.isEmpty ? l : l.where((p) => !h.contains(p.id)).toList();
  }

  // ---------- مجلدات العضو ----------
  CollectionReference<Json> get _fc => db.collection('users/$uid/folders');
  CollectionReference<Json> get _oc => db.collection('users/$uid/own');

  Future<String> createFolder(String rangeId, String name) async {
    final id = (await _fc.add({'rangeId': rangeId, 'name': name, 'ids': <String>[]})).id;
    ActivityService.I.log('folder_create', name);
    return id;
  }
  Future<void> renameFolder(String id, String name) => _fc.doc(id).update({'name': name});
  Future<void> deleteFolder(String id) async {
    await _fc.doc(id).delete();
    ActivityService.I.log('folder_delete');
  }
  Future<void> addToFolder(String id, Iterable<String> ids) =>
      _fc.doc(id).update({'ids': FieldValue.arrayUnion(ids.toList())});
  Future<void> removeFromFolder(String id, String pid) =>
      _fc.doc(id).update({'ids': FieldValue.arrayRemove([pid])});

  Future<String> createOwn(String agencyId, String name) async {
    final id = (await _oc.add({'agencyId': agencyId, 'name': name, 'ids': <String>[]})).id;
    ActivityService.I.log('own_create', name);
    return id;
  }

  Future<void> deleteOwn(String id) async {
    await _oc.doc(id).delete();
    ActivityService.I.log('own_delete');
  }
  Future<void> addToOwn(String id, Iterable<String> ids) =>
      _oc.doc(id).update({'ids': FieldValue.arrayUnion(ids.toList())});
  Future<void> removeFromOwn(String id, String pid) =>
      _oc.doc(id).update({'ids': FieldValue.arrayRemove([pid])});

  // ---------- مساعدات ----------
  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    for (final s in _liveSubs) {
      s.cancel();
    }
    for (final s in _pointSubs.values) {
      s.cancel();
    }
    _folderSub?.cancel();
    _ownSub?.cancel();
    super.dispose();
  }
}
