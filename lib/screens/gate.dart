import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/config.dart';
import '../data/store.dart';
import '../firebase_options.dart';
import 'auth_screen.dart';
import 'shell.dart';

/// البوابة: (1) مفتاح الإيقاف (2) التحديث الإجباري (3) تسجيل الدخول (4) الجلسة.
class Gate extends StatefulWidget {
  const Gate({super.key});
  @override
  State<Gate> createState() => _GateState();
}

class _GateState extends State<Gate> {
  int? _version;

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((p) {
      if (mounted) setState(() => _version = int.tryParse(p.buildNumber) ?? 0);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (DefaultFirebaseOptions.isPlaceholder) {
      return const _Notice(
        icon: Icons.settings_suggest,
        title: 'إعدادات Firebase غير مكتملة',
        body: 'استبدل القيم المؤقتة في ملف lib/firebase_options.dart بإعدادات تطبيق أندرويد الحقيقية ثم أعد البناء.',
      );
    }
    if (_version == null) return const Center(child: CircularProgressIndicator());

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.doc('app_config/main').snapshots(),
      builder: (context, snap) {
        final cfg = (snap.hasData && snap.data!.exists) ? AppConfig.fromMap(snap.data!.data()) : AppConfig.defaults;
        if (!cfg.enabled) {
          return _Notice(
            icon: Icons.pause_circle_outline,
            title: 'التطبيق متوقف مؤقتًا',
            body: cfg.disabledMessage.isEmpty ? 'سيعود للعمل قريبًا.' : cfg.disabledMessage,
          );
        }
        if (_version! < cfg.minVersion) {
          return _Notice(
            icon: Icons.system_update,
            title: 'يلزم تحديث التطبيق',
            body: cfg.updateNotes.isEmpty ? 'صدرت نسخة جديدة. حدّث التطبيق للمتابعة.' : cfg.updateNotes,
            actionLabel: cfg.apkUrl.isEmpty ? null : 'تنزيل التحديث',
            onAction: () => launchUrl(Uri.parse(cfg.apkUrl), mode: LaunchMode.externalApplication),
          );
        }
        final soft = _version! < cfg.latestVersion;
        return StreamBuilder<User?>(
          stream: FirebaseAuth.instance.authStateChanges(),
          builder: (context, a) {
            if (a.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            final u = a.data;
            if (u == null) return const AuthScreen();
            return Session(key: ValueKey(u.uid), user: u, cfg: cfg, softUpdate: soft);
          },
        );
      },
    );
  }
}

class _Notice extends StatelessWidget {
  final IconData icon;
  final String title, body;
  final String? actionLabel;
  final VoidCallback? onAction;
  const _Notice({required this.icon, required this.title, required this.body, this.actionLabel, this.onAction});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, size: 56, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(height: 12),
                  Text(title, style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
                  const SizedBox(height: 10),
                  Text(body, textAlign: TextAlign.center),
                  if (actionLabel != null) ...[
                    const SizedBox(height: 16),
                    FilledButton(onPressed: onAction, child: Text(actionLabel!)),
                  ],
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// جلسة المستخدم: تحدد هل هو مسؤول ثم تنشئ مخزن البيانات.
class Session extends StatefulWidget {
  final User user;
  final AppConfig cfg;
  final bool softUpdate;
  const Session({super.key, required this.user, required this.cfg, required this.softUpdate});
  @override
  State<Session> createState() => _SessionState();
}

class _SessionState extends State<Session> with WidgetsBindingObserver {
  DataStore? _store;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  Future<void> _init() async {
    var admin = false;
    try {
      final d = await FirebaseFirestore.instance.doc('admins/${widget.user.uid}').get();
      admin = d.exists;
    } catch (_) {}
    final s = DataStore(widget.user.uid, admin, widget.cfg);
    await s.start();
    if (!mounted) {
      s.dispose();
      return;
    }
    setState(() => _store = s);
  }

  @override
  void didUpdateWidget(Session old) {
    super.didUpdateWidget(old);
    _store?.updateCfg(widget.cfg);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _store?.onResume();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _store?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = _store;
    if (s == null) return const Center(child: CircularProgressIndicator());
    return Shell(store: s, softUpdate: widget.softUpdate, apkUrl: widget.cfg.apkUrl, notes: widget.cfg.updateNotes);
  }
}
