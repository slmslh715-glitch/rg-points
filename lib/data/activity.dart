import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// يسجّل الأجهزة/الجلسات النشطة وأهم إجراءات العضو (بديلًا عن IP الهاتف).
/// كله «أفضل جهد»: أي فشل يُتجاهل ولا يعطّل التطبيق.
class ActivityService {
  ActivityService._();
  static final ActivityService I = ActivityService._();

  String? _uid, _deviceId, _name, _version;
  Timer? _beat;
  bool get running => _uid != null;

  FirebaseFirestore get _db => FirebaseFirestore.instance;
  DocumentReference<Map<String, dynamic>> get _dev => _db.doc('users/$_uid/devices/$_deviceId');

  Future<void> start(String uid) async {
    if (_uid == uid) return;
    _uid = uid;
    try {
      final sp = await SharedPreferences.getInstance();
      var id = sp.getString('deviceId');
      if (id == null) {
        final r = Random.secure();
        id = List.generate(16, (_) => r.nextInt(16).toRadixString(16)).join();
        await sp.setString('deviceId', id);
      }
      _deviceId = id;
      try {
        final a = await DeviceInfoPlugin().androidInfo;
        _name = '${a.manufacturer} ${a.model}'.trim();
      } catch (_) {
        _name = Platform.operatingSystem;
      }
      try {
        final p = await PackageInfo.fromPlatform();
        _version = '${p.version}+${p.buildNumber}';
      } catch (_) {
        _version = '';
      }
      await _write(first: true);
      log('open');
      _beat?.cancel();
      _beat = Timer.periodic(const Duration(minutes: 3), (_) => _write());
    } catch (_) {}
  }

  Future<void> _write({bool first = false}) async {
    if (_uid == null || _deviceId == null) return;
    try {
      await _dev.set({
        'name': _name ?? 'جهاز',
        'platform': 'android',
        'appVersion': _version ?? '',
        'active': true,
        'lastSeen': FieldValue.serverTimestamp(),
        if (first) 'startedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  Future<void> pause() async {
    _beat?.cancel();
    if (_uid == null || _deviceId == null) return;
    try {
      await _dev.set({'active': false, 'lastSeen': FieldValue.serverTimestamp()}, SetOptions(merge: true));
    } catch (_) {}
  }

  Future<void> resume() async {
    if (_uid == null) return;
    await _write();
    _beat?.cancel();
    _beat = Timer.periodic(const Duration(minutes: 3), (_) => _write());
  }

  /// عند تسجيل الخروج.
  Future<void> stop() async {
    if (_uid == null) return;
    await log('logout');
    await pause();
    _uid = null;
  }

  /// يتوقف دون كتابة (مثلًا عند الطرد بعد الحظر).
  void reset() {
    _beat?.cancel();
    _uid = null;
  }

  Future<void> log(String type, [String detail = '']) async {
    if (_uid == null || _deviceId == null) return;
    try {
      await _db.collection('users/$_uid/activity').add({
        'type': type,
        'detail': detail.length > 200 ? detail.substring(0, 200) : detail,
        'at': FieldValue.serverTimestamp(),
        'deviceId': _deviceId,
      });
    } catch (_) {}
  }
}
