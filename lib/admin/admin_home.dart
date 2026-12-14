import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/admin_repo.dart';
import '../data/kml.dart';
import '../data/models.dart';
import '../data/store.dart';

/// لوحة تحكم المسؤول داخل التطبيق. التبويبات تظهر بحسب صلاحيات المسؤول الحالية (لحظيًا).
class AdminHome extends StatelessWidget {
  final DataStore store;
  final VoidCallback onExit;
  const AdminHome({super.key, required this.store, required this.onExit});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final tabs = <(String, Widget)>[
          if (store.can('manageMembers') || store.can('viewActivity') || store.can('deleteMembers'))
            ('الأعضاء', MembersTab(store: store)),
          if (store.can('manageLibrary')) ('المكتبة', LibraryTab(store: store)),
          if (store.can('manageSync')) ('المزامنة', SyncTab(store: store)),
          if (store.isOwner) ('المشرفون', ModeratorsTab(store: store)),
        ];
        if (tabs.isEmpty) {
          return Scaffold(
            appBar: AppBar(
              title: const Text('لوحة التحكم'),
              leading: IconButton(icon: const Icon(Icons.arrow_forward), onPressed: onExit),
            ),
            body: const Center(child: Text('لا تملك أي صلاحية حاليًا. راجع المسؤول الرئيسي.')),
          );
        }
        return DefaultTabController(
          key: ValueKey(tabs.map((t) => t.$1).join('|')),
          length: tabs.length,
          child: Scaffold(
            appBar: AppBar(
              title: Text(store.isOwner ? 'لوحة التحكم' : 'لوحة التحكم (مشرف)'),
              leading: IconButton(icon: const Icon(Icons.arrow_forward), tooltip: 'واجهة العضو', onPressed: onExit),
              bottom: TabBar(tabs: [for (final t in tabs) Tab(text: t.$1)]),
            ),
            body: TabBarView(children: [for (final t in tabs) t.$2]),
          ),
        );
      },
    );
  }
}

Future<void> _run(BuildContext c, Future<void> Function() f) async {
  try {
    await f();
  } on FirebaseException catch (e) {
    if (c.mounted) toast(c, 'تعذّرت العملية (${e.code})');
  } catch (e) {
    if (c.mounted) toast(c, 'تعذّرت العملية');
  }
}

// ======================= الأعضاء =======================
class MembersTab extends StatelessWidget {
  final DataStore store;
  const MembersTab({super.key, required this.store});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Json>>(
      stream: FirebaseFirestore.instance.collection('admins').snapshots(),
      builder: (context, adSnap) => StreamBuilder<QuerySnapshot<Json>>(
        stream: FirebaseFirestore.instance.collection('banned_users').snapshots(),
        builder: (context, banSnap) => _body(context, adSnap, banSnap),
      ),
    );
  }

  Widget _body(BuildContext context, AsyncSnapshot<QuerySnapshot<Json>> adSnap, AsyncSnapshot<QuerySnapshot<Json>> banSnap) {
    final admins = <String, AdminInfo>{
      for (final d in adSnap.data?.docs ?? const <QueryDocumentSnapshot<Json>>[]) d.id: AdminInfo.from(d),
    };
    final banned = (banSnap.data?.docs ?? const <QueryDocumentSnapshot<Json>>[]).map(BannedRec.from).toList();
    return StreamBuilder<QuerySnapshot<Json>>(
      stream: FirebaseFirestore.instance.collection('users').snapshots(),
      builder: (context, snap) {
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final us = snap.data!.docs.map(UserDoc.from).toList();
        final pending = us.where((u) => u.status == 'pending').toList();
        // ترتيب الأعضاء المقبولين: المسؤول الرئيسي، ثم المشرفون، ثم العاديون؛ وأبجديًا داخل كل فئة
        int rank(UserDoc u) {
          final r = admins[u.uid];
          if (r == null) return 2;
          return r.isOwner ? 0 : 1;
        }
        final approved = us.where((u) => u.approved).toList()
          ..sort((a, b) {
            final c = rank(a).compareTo(rank(b));
            return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
          });
        final rejected = us.where((u) => u.status == 'rejected').toList();
        return ListenableBuilder(
          listenable: store,
          builder: (context, _) => ListView(padding: const EdgeInsets.all(12), children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('طلبات التسجيل (${pending.length})', style: Theme.of(context).textTheme.titleMedium),
                  if (pending.isEmpty) const Padding(padding: EdgeInsets.only(top: 6), child: Text('لا توجد طلبات جديدة.')),
                  for (final u in pending)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(u.name),
                      subtitle: Text(u.contact, textDirection: TextDirection.ltr, textAlign: TextAlign.right),
                      trailing: !store.can('manageMembers')
                          ? null
                          : Row(mainAxisSize: MainAxisSize.min, children: [
                              FilledButton(onPressed: () => _run(context, () => AdminRepo.setStatus(u.uid, 'approved')), child: const Text('قبول')),
                              const SizedBox(width: 6),
                              OutlinedButton(onPressed: () => _run(context, () => AdminRepo.setStatus(u.uid, 'rejected')), child: const Text('رفض')),
                            ]),
                    ),
                  const SizedBox(height: 4),
                  Text('المسجّل لا يرى حالة طلبه؛ يظهر له التطبيق بلا بيانات إلى أن تقبله وتمنحه الصلاحيات.',
                      style: Theme.of(context).textTheme.bodySmall),
                ]),
              ),
            ),
            const SizedBox(height: 10),
            Text('الأعضاء', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            if (approved.isEmpty) const Text('لا أعضاء مقبولون بعد.'),
            for (final u in approved) _memberCard(context, u, admins[u.uid]),
            if (rejected.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('المرفوضون', style: Theme.of(context).textTheme.titleMedium),
              for (final u in rejected)
                ListTile(
                  title: Text(u.name),
                  subtitle: Text(u.contact),
                  trailing: !store.can('manageMembers')
                      ? null
                      : Row(mainAxisSize: MainAxisSize.min, children: [
                    TextButton(onPressed: () => _run(context, () => AdminRepo.setStatus(u.uid, 'approved')), child: const Text('قبول')),
                    TextButton(
                      onPressed: () async {
                        if (await confirm(context, 'حذف طلب «${u.name}»؟', ok: 'حذف')) {
                          await _run(context, () => AdminRepo.deleteUser(u.uid));
                        }
                      },
                      child: const Text('حذف'),
                    ),
                  ]),
                ),
            ],
            if (banned.isNotEmpty && store.can('deleteMembers')) ...[
              const SizedBox(height: 10),
              Text('المحظورون (${banned.length})', style: Theme.of(context).textTheme.titleMedium),
              for (final b in banned)
                Card(
                  child: ListTile(
                    title: Text(b.name.isEmpty ? b.uid : b.name),
                    subtitle: Text([
                      if (b.contact.isNotEmpty) b.contact,
                      if (b.reason.isNotEmpty) 'السبب: ${b.reason}',
                      if (b.at != null) 'بتاريخ ${_fmt(b.at!)}',
                    ].join('\n')),
                    isThreeLine: b.reason.isNotEmpty,
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      TextButton(
                        onPressed: () async {
                          if (await confirm(context, 'رفع الحظر عن «${b.name}»؟ سيظهر في طلبات التسجيل بحالة «قيد المراجعة» وتقبله من جديد.', ok: 'رفع الحظر')) {
                            await _run(context, () => AdminRepo.unban(b));
                          }
                        },
                        child: const Text('رفع الحظر'),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                        onPressed: () async {
                          if (await confirm(context, 'حذف بيانات «${b.name}» نهائيًا (مجلداته وسجلاته)؟ يبقى محظورًا ولا يمكن التراجع عن الحذف.', ok: 'حذف نهائي')) {
                            await _run(context, () => AdminRepo.purge(b.uid));
                          }
                        },
                        child: const Text('حذف نهائي'),
                      ),
                    ]),
                  ),
                ),
            ],
          ]),
        );
      },
    );
  }

  Widget _memberCard(BuildContext context, UserDoc u, AdminInfo? role) {
    final isAdminUser = role != null;
    final me = FirebaseAuth.instance.currentUser?.uid;
    final canManage = store.can('manageMembers');
    return Card(
      child: ExpansionTile(
        shape: const Border(),
        title: Row(children: [
          Flexible(child: Text(u.name)),
          if (isAdminUid(role)) ...[
            const SizedBox(width: 8),
            Chip(
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              label: Text(role!.isOwner ? 'مسؤول رئيسي' : 'مشرف', style: const TextStyle(fontSize: 11)),
            ),
          ],
        ]),
        subtitle: Text(u.contact, textDirection: TextDirection.ltr, textAlign: TextAlign.right),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        children: [
          Row(children: [
            if (canManage)
              TextButton.icon(
                icon: const Icon(Icons.edit_outlined),
                label: const Text('الاسم'),
                onPressed: () async {
                  final n = await askText(context, 'اسم العضو', initial: u.name);
                  if (n != null) await _run(context, () => AdminRepo.renameUser(u.uid, n));
                },
              ),
            // لا زر حظر بجانب أي مسؤول (رئيسي أو مشرف) ولا بجانب حسابك
            if (store.can('deleteMembers') && !isAdminUser && u.uid != me)
              TextButton.icon(
                icon: const Icon(Icons.block),
                label: const Text('حظر العضو'),
                style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                onPressed: () => _banDialog(context, u),
              ),
          ]),
          if (store.can('viewActivity') && !isAdminUser) _ActivityPanel(uid: u.uid, canClear: store.can('viewActivity')),
          if (canManage && !isAdminUser) ...[
            if (store.agencies.isEmpty) const Text('أضف أقاليم من تبويب المكتبة أولًا.'),
            for (final a in store.agencies) _agencyGrant(context, u, a),
          ],
        ],
      ),
    );
  }

  bool isAdminUid(AdminInfo? r) => r != null;

  Future<void> _banDialog(BuildContext context, UserDoc u) async {
    final ctl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('حظر «${u.name}»'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('يُمنع العضو من دخول التطبيق وتُحفظ بياناته كما هي، فتراه في قائمة «المحظورون» وتفك حظره بضغطة زر عند الحاجة. وللحذف النهائي لبياناته استخدم «حذف نهائي» من قائمة المحظورين.'),
          const SizedBox(height: 12),
          TextField(controller: ctl, maxLength: 120, decoration: const InputDecoration(labelText: 'سبب الحظر (اختياري)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(c).colorScheme.error),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('حظر'),
          ),
        ],
      ),
    );
    final reason = ctl.text.trim();
    ctl.dispose();
    if (ok != true || !context.mounted) return;
    await _run(context, () => AdminRepo.ban(u, reason, FirebaseAuth.instance.currentUser?.uid ?? ''));
    if (context.mounted) toast(context, 'تم حظر العضو');
  }

  Widget _agencyGrant(BuildContext context, UserDoc u, Agency a) {
    final granted = u.ags.contains(a.id);
    final rs = store.ranges.where((r) => r.agencyId == a.id).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      CheckboxListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(a.name, style: const TextStyle(fontWeight: FontWeight.bold)),
        value: granted,
        onChanged: (v) => _run(context, () => AdminRepo.grantAgency(u.uid, a, v ?? false, rs)),
      ),
      if (granted)
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 24),
          child: Column(children: [
            if (rs.isEmpty) const Align(alignment: Alignment.centerRight, child: Text('لا مناطق')),
            for (final r in rs)
              Row(children: [
                Expanded(
                  child: CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(r.name),
                    value: u.access.contains(r.id),
                    onChanged: (v) => _run(context, () => AdminRepo.grantRange(u.uid, r, v ?? false)),
                  ),
                ),
                if (u.access.contains(r.id))
                  TextButton(
                    onPressed: () {
                      store.ensureRange(r.id);
                      showDialog(context: context, builder: (_) => _HiddenDialog(store: store, uid: u.uid, range: r));
                    },
                    child: const Text('العلامات'),
                  ),
              ]),
          ]),
        ),
    ]);
  }
}

/// إظهار/إخفاء علامات منطقة لعضو معيّن.
class _HiddenDialog extends StatelessWidget {
  final DataStore store;
  final String uid;
  final Range range;
  const _HiddenDialog({required this.store, required this.uid, required this.range});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Json>>(
      stream: FirebaseFirestore.instance.doc('users/$uid').snapshots(),
      builder: (context, snap) {
        final hidden = snap.hasData && snap.data!.exists ? UserDoc.from(snap.data!).hidden.toSet() : <String>{};
        return ListenableBuilder(
          listenable: store,
          builder: (context, _) {
            final pts = store.points[range.id] ?? const <Pt>[];
            final ids = pts.map((p) => p.id).toList();
            final shown = pts.where((p) => !hidden.contains(p.id)).length;
            return AlertDialog(
              title: Text('علامات «${range.name}» ($shown من ${pts.length})'),
              content: SizedBox(
                width: double.maxFinite,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(children: [
                    TextButton(onPressed: () => _run(context, () => AdminRepo.setHidden(uid, ids, false)), child: const Text('تحديد الكل')),
                    TextButton(onPressed: () => _run(context, () => AdminRepo.setHidden(uid, ids, true)), child: const Text('إلغاء الكل')),
                  ]),
                  Flexible(
                    child: ListView(shrinkWrap: true, children: [
                      for (final p in pts)
                        CheckboxListTile(
                          dense: true,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text(p.code, textDirection: TextDirection.ltr, textAlign: TextAlign.left),
                          value: !hidden.contains(p.id),
                          onChanged: (v) => _run(context, () => AdminRepo.setHidden(uid, [p.id], !(v ?? true))),
                        ),
                    ]),
                  ),
                ]),
              ),
              actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('تم'))],
            );
          },
        );
      },
    );
  }
}

String _fmt(DateTime d) {
  final l = d.toLocal();
  String t(int n) => n.toString().padLeft(2, '0');
  return '${l.year}/${t(l.month)}/${t(l.day)} ${t(l.hour)}:${t(l.minute)}';
}

String _ago(DateTime d) {
  final m = DateTime.now().difference(d).inMinutes;
  if (m < 1) return 'الآن';
  if (m < 60) return 'قبل $m د';
  if (m < 1440) return 'قبل ${m ~/ 60} س';
  return _fmt(d);
}

// ======================= نشاط العضو وأجهزته =======================
class _ActivityPanel extends StatelessWidget {
  final String uid;
  final bool canClear;
  const _ActivityPanel({required this.uid, required this.canClear});

  @override
  Widget build(BuildContext context) {
    final db = FirebaseFirestore.instance;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ExpansionTile(
        shape: const Border(),
        title: const Text('النشاط والأجهزة'),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StreamBuilder<QuerySnapshot<Json>>(
            stream: db.collection('users/$uid/devices').snapshots(),
            builder: (context, snap) {
              if (snap.hasError) return const Text('لا صلاحية لعرض الأجهزة.');
              if (!snap.hasData) return const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator());
              final ds = snap.data!.docs.map(DeviceRec.from).toList()
                ..sort((a, b) => (b.lastSeen ?? DateTime(2000)).compareTo(a.lastSeen ?? DateTime(2000)));
              final online = ds.where((d) => d.online).length;
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('الأجهزة المتصلة الآن: $online من ${ds.length}', style: const TextStyle(fontWeight: FontWeight.bold)),
                if (ds.isEmpty) const Text('لم يُسجَّل أي جهاز بعد.'),
                for (final d in ds)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.smartphone, color: d.online ? Colors.green : Colors.grey),
                    title: Text(d.name),
                    subtitle: Text([
                      d.online ? 'متصل' : 'غير متصل',
                      if (d.lastSeen != null) 'آخر ظهور ${_ago(d.lastSeen!)}',
                      if (d.appVersion.isNotEmpty) 'نسخة ${d.appVersion}',
                    ].join(' · ')),
                  ),
              ]);
            },
          ),
          const Divider(),
          Row(children: [
            Expanded(child: Text('آخر الإجراءات', style: Theme.of(context).textTheme.titleSmall)),
            if (canClear)
              TextButton(
                onPressed: () async {
                  if (await confirm(context, 'مسح سجل نشاط هذا العضو؟', ok: 'مسح')) {
                    await _run(context, () => AdminRepo.clearActivity(uid));
                  }
                },
                child: const Text('مسح السجل'),
              ),
          ]),
          StreamBuilder<QuerySnapshot<Json>>(
            stream: db.collection('users/$uid/activity').orderBy('at', descending: true).limit(25).snapshots(),
            builder: (context, snap) {
              if (snap.hasError) return const Text('لا صلاحية لعرض السجل.');
              if (!snap.hasData) return const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator());
              final xs = snap.data!.docs.map(ActivityRec.from).toList();
              if (xs.isEmpty) return const Text('لا نشاط مسجّل بعد.');
              return Column(children: [
                for (final x in xs)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(x.detail.isEmpty ? x.label : '${x.label}: ${x.detail}'),
                    trailing: Text(x.at == null ? '' : _ago(x.at!), style: Theme.of(context).textTheme.bodySmall),
                  ),
              ]);
            },
          ),
        ],
      ),
    );
  }
}

// ======================= المشرفون (للأدمن الرئيسي فقط) =======================
class ModeratorsTab extends StatelessWidget {
  final DataStore store;
  const ModeratorsTab({super.key, required this.store});

  @override
  Widget build(BuildContext context) {
    final db = FirebaseFirestore.instance;
    return StreamBuilder<QuerySnapshot<Json>>(
      stream: db.collection('admins').snapshots(),
      builder: (context, snap) {
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final mods = snap.data!.docs.where((d) => (d.data()['role'] as String?) == 'moderator').toList();
        return ListView(padding: const EdgeInsets.all(12), children: [
          Text('أنت المسؤول الرئيسي: لديك كل الصلاحيات ولا يستطيع أي مشرف حذفك أو تعديل صلاحياتك.',
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          FilledButton.icon(
            icon: const Icon(Icons.person_add_alt_1),
            label: const Text('ترقية عضو إلى مشرف'),
            onPressed: () => _promote(context, {for (final d in snap.data!.docs) d.id}),
          ),
          const SizedBox(height: 8),
          if (mods.isEmpty) const Text('لا يوجد مشرفون بعد. سجّل الحساب من التطبيق، اقبله عضوًا، ثم رقّه من هنا.'),
          for (final d in mods) _modCard(context, d),
        ]);
      },
    );
  }

  Widget _modCard(BuildContext context, QueryDocumentSnapshot<Json> d) {
    final info = AdminInfo.from(d);
    final name = (d.data()['name'] as String?) ?? d.id;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(name, style: Theme.of(context).textTheme.titleMedium)),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
              onPressed: () async {
                if (await confirm(context, 'إزالة «$name» من الإشراف؟ يبقى عضوًا عاديًا.', ok: 'إزالة')) {
                  await _run(context, () => AdminRepo.demote(d.id));
                }
              },
              child: const Text('إزالة الإشراف'),
            ),
          ]),
          for (final e in AdminInfo.permLabels.entries)
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(e.value),
              value: info.perms[e.key] ?? false,
              onChanged: (v) => _run(context, () => AdminRepo.setPerm(d.id, e.key, v)),
            ),
          Text('إيقاف التطبيق وإصدار التحديثات من لوحة الويب، وهي للمسؤول الرئيسي وحده.',
              style: Theme.of(context).textTheme.bodySmall),
        ]),
      ),
    );
  }

  Future<void> _promote(BuildContext context, Set<String> adminIds) async {
    final snap = await FirebaseFirestore.instance.collection('users').where('status', isEqualTo: 'approved').get();
    final cands = snap.docs.map(UserDoc.from).where((u) => !adminIds.contains(u.uid)).toList();
    if (!context.mounted) return;
    if (cands.isEmpty) {
      toast(context, 'لا يوجد أعضاء مقبولون للترقية.');
      return;
    }
    final pick = await showDialog<UserDoc>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('اختر العضو'),
        children: [
          for (final u in cands)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, u),
              child: Text('${u.name}  (${u.contact})'),
            ),
        ],
      ),
    );
    if (pick == null || !context.mounted) return;
    await _run(context, () => AdminRepo.promote(pick));
    if (context.mounted) toast(context, 'تمت الترقية بصلاحيات افتراضية. عدّلها من هنا.');
  }
}

// ======================= المكتبة =======================
class LibraryTab extends StatefulWidget {
  final DataStore store;
  const LibraryTab({super.key, required this.store});
  @override
  State<LibraryTab> createState() => _LibraryTabState();
}

class _LibraryTabState extends State<LibraryTab> {
  DataStore get s => widget.store;
  String? _selRange; // منطقة في وضع التحديد المتعدد
  final Set<String> _sel = {};

  Future<List<(String, String)>> _pickFiles() async {
    final r = await FilePicker.platform.pickFiles(allowMultiple: true, withData: true);
    if (r == null) return [];
    return r.files
        .where((f) => f.bytes != null)
        .map((f) => (f.name.replaceAll(RegExp(r'\.[^.]+$'), ''), utf8.decode(f.bytes!, allowMalformed: true)))
        .toList();
  }

  Future<void> _importToRange(Range r) async {
    final files = await _pickFiles();
    if (files.isEmpty || !mounted) return;
    var added = 0, dup = 0, bad = 0;
    for (final f in files) {
      try {
        final pts = parseKml(f.$2, f.$1).expand((g) => g.points).toList();
        final (a, d) = await AdminRepo.addPoints(r, pts);
        added += a;
        dup += d;
      } catch (_) {
        bad++;
      }
    }
    if (mounted) {
      toast(context, added > 0 || dup > 0
          ? 'تم استيراد $added علامة إلى «${r.name}»${dup > 0 ? '. تجاهلت $dup مكررة' : ''}${bad > 0 ? '. تعذّر $bad ملف' : ''}'
          : (bad > 0 ? 'تعذّرت قراءة الملف. تأكد أنه KML صالح' : 'لم أجد علامات في الملف'));
    }
  }

  Future<void> _importToAgency(Agency a) async {
    final files = await _pickFiles();
    if (files.isEmpty || !mounted) return;
    var nr = 0, np = 0, bad = 0;
    final names = s.ranges.where((r) => r.agencyId == a.id).map((r) => r.name).toSet();
    for (final f in files) {
      try {
        final groups = parseKml(f.$2, f.$1);
        final (r, p) = await AdminRepo.importGroups(a, groups, names);
        nr += r;
        np += p;
        names.addAll(groups.map((g) => g.name));
      } catch (_) {
        bad++;
      }
    }
    if (mounted) {
      toast(context, nr > 0
          ? 'تم استيراد $nr منطقة ($np علامة) إلى «${a.name}»${bad > 0 ? '. تعذّر $bad ملف' : ''}'
          : (bad > 0 ? 'تعذّرت قراءة الملف. تأكد أنه KML صالح' : 'لم أجد علامات في الملف'));
    }
  }

  Future<void> _addPoint(Range r) async {
    final code = TextEditingController(), ll = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('إضافة علامة'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: code, decoration: const InputDecoration(labelText: 'تعيين العلامة (اسم أو رقم)')),
          const SizedBox(height: 10),
          TextField(
            controller: ll,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(labelText: 'الإحداثيات', hintText: '33.3683, 6.8674'),
          ),
          const SizedBox(height: 6),
          const Text('الصق الإحداثيات من خرائط قوقل: خط العرض ثم خط الطول.', style: TextStyle(fontSize: 12)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true) return;
    final m = RegExp(r'(-?\d+(?:\.\d+)?)\s*[,،\s]\s*(-?\d+(?:\.\d+)?)').firstMatch(ll.text);
    final lat = m == null ? null : double.tryParse(m.group(1)!);
    final lng = m == null ? null : double.tryParse(m.group(2)!);
    if (code.text.trim().isEmpty) return toast(context, 'اكتب تعيين العلامة');
    if (lat == null || lng == null || lat.abs() > 90 || lng.abs() > 180) return toast(context, 'اكتب الإحداثيات مثل: 33.3683, 6.8674');
    await _run(context, () async {
      final (a, _) = await AdminRepo.addPoints(r, [KmlPoint(code.text.trim(), lat, lng)]);
      if (mounted) toast(context, a > 0 ? 'تمت إضافة العلامة' : 'هذه العلامة موجودة في المنطقة');
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => ListView(padding: const EdgeInsets.all(12), children: [
        FilledButton.icon(
          icon: const Icon(Icons.add),
          label: const Text('إضافة إقليم'),
          onPressed: () async {
            final n = await askText(context, 'إقليم جديد', hint: 'اسم الإقليم');
            if (n != null) await _run(context, () => AdminRepo.addAgency(n));
          },
        ),
        const SizedBox(height: 10),
        if (s.agencies.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('لا أقاليم بعد.')),
        for (final a in s.agencies) _agency(a),
      ]),
    );
  }

  Widget _agency(Agency a) {
    final rs = s.ranges.where((r) => r.agencyId == a.id).toList();
    return Card(
      child: ExpansionTile(
        shape: const Border(),
        title: Text(a.name, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text('${rs.length} منطقة'),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        children: [
          Wrap(spacing: 6, children: [
            ActionChip(
              avatar: const Icon(Icons.add, size: 18),
              label: const Text('منطقة'),
              onPressed: () async {
                final n = await askText(context, 'منطقة جديدة', hint: 'اسم المنطقة');
                if (n != null) await _run(context, () => AdminRepo.addRange(a.id, n));
              },
            ),
            ActionChip(
              avatar: const Icon(Icons.upload_file, size: 18),
              label: const Text('استيراد مناطق KML'),
              onPressed: () => _importToAgency(a),
            ),
            ActionChip(
              avatar: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('تسمية'),
              onPressed: () async {
                final n = await askText(context, 'اسم الإقليم', initial: a.name);
                if (n != null) await _run(context, () => AdminRepo.renameAgency(a.id, n));
              },
            ),
            ActionChip(
              avatar: const Icon(Icons.delete_outline, size: 18),
              label: const Text('حذف الإقليم'),
              onPressed: () async {
                if (await confirm(context, 'حذف «${a.name}» وكل مناطقه وعلاماته؟ لا يمكن التراجع.', ok: 'حذف')) {
                  await _run(context, () => AdminRepo.deleteAgency(a.id));
                }
              },
            ),
          ]),
          if (rs.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('لا مناطق بعد')),
          for (final r in rs) _range(r),
        ],
      ),
    );
  }

  Widget _range(Range r) {
    final selMode = _selRange == r.id;
    final pts = (s.points[r.id] ?? const <Pt>[]);
    final shown = pts.take(300).toList();
    return ExpansionTile(
      key: PageStorageKey('rg${r.id}'),
      shape: const Border(),
      title: Text(r.name),
      subtitle: Text('${pts.isEmpty ? r.pointCount : pts.length} علامة'),
      onExpansionChanged: (o) {
        if (o) s.ensureRange(r.id);
        if (!o && _selRange == r.id) setState(() {
          _selRange = null;
          _sel.clear();
        });
      },
      children: [
        if (selMode)
          Row(children: [
            Text('محدد: ${_sel.length}'),
            const Spacer(),
            TextButton(
              onPressed: () => setState(() {
                if (_sel.length == pts.length) {
                  _sel.clear();
                } else {
                  _sel
                    ..clear()
                    ..addAll(pts.map((p) => p.id));
                }
              }),
              child: Text(_sel.length == pts.length ? 'إلغاء التحديد' : 'تحديد الكل'),
            ),
            TextButton(
              onPressed: _sel.isEmpty
                  ? null
                  : () async {
                      if (await confirm(context, 'حذف ${_sel.length} علامة؟', ok: 'حذف')) {
                        final ids = _sel.toList();
                        await _run(context, () => AdminRepo.deletePoints(r, ids));
                        setState(() {
                          _selRange = null;
                          _sel.clear();
                        });
                      }
                    },
              child: const Text('حذف المحدد'),
            ),
            TextButton(onPressed: () => setState(() {
              _selRange = null;
              _sel.clear();
            }), child: const Text('إنهاء')),
          ])
        else
          Wrap(spacing: 6, children: [
            ActionChip(avatar: const Icon(Icons.add_location_alt_outlined, size: 18), label: const Text('إضافة علامة'), onPressed: () => _addPoint(r)),
            ActionChip(avatar: const Icon(Icons.upload_file, size: 18), label: const Text('استيراد KML'), onPressed: () => _importToRange(r)),
            ActionChip(
              avatar: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('تسمية'),
              onPressed: () async {
                final n = await askText(context, 'اسم المنطقة', initial: r.name);
                if (n != null) await _run(context, () => AdminRepo.renameRange(r.id, n));
              },
            ),
            ActionChip(
              avatar: const Icon(Icons.delete_outline, size: 18),
              label: const Text('حذف المنطقة'),
              onPressed: () async {
                if (await confirm(context, 'حذف «${r.name}» وكل علاماتها؟', ok: 'حذف')) {
                  await _run(context, () => AdminRepo.deleteRange(r.id));
                }
              },
            ),
          ]),
        if (!selMode && pts.isNotEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 4),
            child: Text('اضغط مطولًا على علامة لتحديد عدة علامات وحذفها معًا.', style: TextStyle(fontSize: 12)),
          ),
        for (final p in shown)
          selMode
              ? CheckboxListTile(
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(p.code, textDirection: TextDirection.ltr, textAlign: TextAlign.left),
                  value: _sel.contains(p.id),
                  onChanged: (v) => setState(() => v == true ? _sel.add(p.id) : _sel.remove(p.id)),
                )
              : ListTile(
                  dense: true,
                  title: Text(p.code, textDirection: TextDirection.ltr, textAlign: TextAlign.left),
                  subtitle: Text('${p.lat}, ${p.lng}', textDirection: TextDirection.ltr, textAlign: TextAlign.left),
                  onLongPress: () => setState(() {
                    _selRange = r.id;
                    _sel
                      ..clear()
                      ..add(p.id);
                  }),
                ),
        if (pts.length > 300) const Padding(padding: EdgeInsets.all(8), child: Text('تظهر أول 300 علامة.')),
      ],
    );
  }
}

// ======================= المزامنة =======================
class SyncTab extends StatelessWidget {
  final DataStore store;
  const SyncTab({super.key, required this.store});

  static const _modes = [
    ('instant', 'فورية', 'تصل التغييرات إلى الأعضاء حال حفظها.'),
    ('periodic', 'دورية', 'يحدّث التطبيق بياناته تلقائيًا كل مدة تحددها.'),
    ('open', 'عند فتح التطبيق', 'يحدّث العضو بياناته كلما فتح التطبيق.'),
    ('manual', 'يدوية', 'لا يرى الأعضاء التغييرات إلا بضغطهم «تحديث الآن» (إن سمحت لهم).'),
  ];
  static const _ints = [(1, 'كل دقيقة (للتجربة)'), (15, 'كل 15 دقيقة'), (30, 'كل 30 دقيقة'), (60, 'كل ساعة'), (360, 'كل 6 ساعات'), (1440, 'كل يوم')];

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final c = store.cfg;
        return ListView(padding: const EdgeInsets.all(12), children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('طريقة المزامنة', style: Theme.of(context).textTheme.titleMedium),
                RadioGroup<String>(
                  groupValue: c.syncMode,
                  onChanged: (v) => _run(context, () => AdminRepo.saveConfig({'syncMode': v})),
                  child: Column(children: [
                    for (final m in _modes) RadioListTile<String>(value: m.$1, title: Text(m.$2), subtitle: Text(m.$3)),
                  ]),
                ),
                if (c.syncMode == 'periodic')
                  DropdownButtonFormField<int>(
                    value: _ints.any((e) => e.$1 == c.syncIntervalMin) ? c.syncIntervalMin : 60,
                    decoration: const InputDecoration(labelText: 'مدة التحديث'),
                    items: [for (final i in _ints) DropdownMenuItem(value: i.$1, child: Text(i.$2))],
                    onChanged: (v) => _run(context, () => AdminRepo.saveConfig({'syncIntervalMin': v})),
                  ),
                if (c.syncMode != 'instant')
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text('السماح للعضو بزر «تحديث الآن» في الإعدادات'),
                    value: c.allowMemberRefresh,
                    onChanged: (v) => _run(context, () => AdminRepo.saveConfig({'allowMemberRefresh': v ?? true})),
                  ),
                const SizedBox(height: 8),
                Text('إيقاف التطبيق وإصدار التحديثات يتمّان من لوحة الويب الخاصة بك على GitHub Pages.',
                    style: Theme.of(context).textTheme.bodySmall),
              ]),
            ),
          ),
        ]);
      },
    );
  }
}
