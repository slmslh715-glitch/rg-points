import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/theme.dart';
import '../data/activity.dart';
import '../data/models.dart';
import '../data/store.dart';

/// واجهة العضو: إقليم ← منطقة/مجلداتي ← تبويبات (تصفح / تنظيم / مجلد فرعي).
/// النصوص غير قابلة للتحديد أو النسخ (SelectionContainer.disabled)، ولا توجد قائمة سياقية.
class MemberHome extends StatefulWidget {
  final DataStore store;
  final VoidCallback? onOpenAdmin;
  const MemberHome({super.key, required this.store, this.onOpenAdmin});
  @override
  State<MemberHome> createState() => _MemberHomeState();
}

class _MemberHomeState extends State<MemberHome> {
  DataStore get s => widget.store;

  // ---- التجاوب مع لوحة المفاتيح ----
  final FocusNode _searchFocus = FocusNode();
  bool _kb = false; // لوحة المفاتيح ظاهرة (من viewInsets.bottom)
  bool _kbWasOpen = false;

  /// وضع البحث: حقل البحث مركَّز ولوحة المفاتيح ظاهرة → تُطوى العناصر العلوية
  /// ويصعد شريط البحث إلى أعلى الشاشة، وتبقى النتائج ظاهرة وقابلة للتمرير.
  bool get _searching => _kb && _searchFocus.hasFocus;

  @override
  void initState() {
    super.initState();
    _searchFocus.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _searchFocus.dispose();
    super.dispose();
  }

  /// يطوي الودجت بسلاسة (حركة ارتفاع) أثناء البحث ويعيده عند الانتهاء.
  Widget _collapse(Widget child) => AnimatedSize(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeInOut,
        alignment: Alignment.topCenter,
        child: _searching ? const SizedBox(width: double.infinity, height: 0) : child,
      );

  String? _agId, _rgId;
  bool _isOwn = false;
  int _tab = 0; // 0 تصفح، 1 تنظيم، 2 مجلد فرعي
  String? _subId;
  String _q = '';
  final Set<String> _sel = {};
  final Set<String> _ensured = {};

  // ---------- الاختيار الحالي ----------
  Agency? get _ag {
    if (s.agencies.isEmpty) return null;
    return s.agencies.firstWhere((a) => a.id == _agId, orElse: () => s.agencies.first);
  }

  List<Range> _rangesOf(Agency a) => s.ranges.where((r) => r.agencyId == a.id).toList();
  List<OwnFolder> _ownsOf(Agency a) => s.own.where((o) => o.agencyId == a.id).toList();

  Range? _curRange(Agency a) {
    if (_isOwn) return null;
    final rs = _rangesOf(a);
    if (rs.isEmpty) return null;
    return rs.firstWhere((r) => r.id == _rgId, orElse: () => rs.first);
  }

  OwnFolder? _curOwn(Agency a) {
    if (!_isOwn) return null;
    final os = _ownsOf(a);
    for (final o in os) {
      if (o.id == _rgId) return o;
    }
    return null;
  }

  String? _key(Agency a) => _curOwn(a)?.id ?? _curRange(a)?.id;

  List<SubFolder> _subs(Agency a) {
    final k = _key(a);
    return s.folders.where((f) => f.rangeId == k).toList();
  }

  SubFolder? _curSub(Agency a) {
    for (final f in _subs(a)) {
      if (f.id == _subId) return f;
    }
    return null;
  }

  void _ensureData(Agency a) {
    final own = _curOwn(a);
    final ids = own != null ? _rangesOf(a).map((r) => r.id) : [if (_curRange(a) != null) _curRange(a)!.id];
    for (final id in ids) {
      if (_ensured.add(id)) s.ensureRange(id);
    }
  }

  List<Pt> _base(Agency a) {
    final own = _curOwn(a);
    if (own != null) {
      final all = _rangesOf(a).expand((r) => s.visible(r.id));
      return all.where((p) => own.ids.contains(p.id)).toList();
    }
    final r = _curRange(a);
    return r == null ? [] : s.visible(r.id);
  }

  /// كل إزالة علامة من مجلد (فرعي أو «مجلداتي») تمر من هنا: نافذة تأكيد ثم التنفيذ.
  Future<void> _confirmRemove(Pt p, Future<void> Function() remove) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('تأكيد الإزالة'),
        content: Text('هل أنت متأكد من إزالة العلامة ${p.code} من هذا المجلد؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(c).colorScheme.error,
              foregroundColor: Theme.of(c).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('تأكيد الإزالة'),
          ),
        ],
      ),
    );
    if (ok == true) {
      try {
        await remove();
      } catch (_) {
        if (mounted) toast(context, 'تعذّرت الإزالة');
      }
    }
  }

  List<Pt> _points(Agency a) {
    var pts = _base(a);
    if (_tab == 2) {
      final sub = _curSub(a);
      pts = sub == null ? [] : pts.where((p) => sub.ids.contains(p.id)).toList();
    }
    final q = _q.trim().toLowerCase();
    if (_tab != 0 && q.isNotEmpty) pts = _rank(pts, q);
    return pts;
  }

  /// ترتيب نتائج البحث: الأولوية لمن يبدأ رمزه بالنص المكتوب (الموضع 0)،
  /// ثم من يحويه في موضع أبعد بترتيب تصاعدي للموضع. التعادل يحفظ الترتيب الأصلي.
  List<Pt> _rank(List<Pt> pts, String q) {
    final hits = <(int, int, Pt)>[];
    for (var i = 0; i < pts.length; i++) {
      final idx = pts[i].code.toLowerCase().indexOf(q);
      if (idx >= 0) hits.add((idx, i, pts[i]));
    }
    hits.sort((x, y) => x.$1 != y.$1 ? x.$1.compareTo(y.$1) : x.$2.compareTo(y.$2));
    return [for (final h in hits) h.$3];
  }

  // ---------- أفعال ----------
  Future<void> _go(Pt p) async {
    final q = '${p.lat},${p.lng}';
    final url = Prefs.mapMode.value == 'view'
        ? 'https://www.google.com/maps/search/?api=1&query=$q'
        : 'https://www.google.com/maps/dir/?api=1&destination=$q';
    ActivityService.I.log('go', p.code);
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (!ok && mounted) toast(context, 'تعذّر فتح خرائط قوقل');
  }

  void _setTab(int t) => setState(() {
        _searchFocus.unfocus();
        _tab = t;
        _q = '';
        _sel.clear();
      });

  void _sheet(Widget Function(BuildContext) b) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(c).viewInsets.bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.8),
          child: b(c),
        ),
      ),
    );
  }

  void _pickAgency() => _sheet((c) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(12), children: [
        for (final a in s.agencies)
          ListTile(
            title: Text(a.name),
            subtitle: Text('${_rangesOf(a).length} منطقة'),
            selected: a.id == _ag?.id,
            onTap: () {
              Navigator.pop(c);
              setState(() {
                _agId = a.id;
                _rgId = null;
                _isOwn = false;
                _tab = 0;
                _subId = null;
                _sel.clear();
                _q = '';
              });
            },
          ),
      ]));

  void _pickRange(Agency a) => _sheet((c) {
        final owns = _ownsOf(a);
        return ListView(shrinkWrap: true, padding: const EdgeInsets.all(12), children: [
          for (final r in _rangesOf(a))
            ListTile(
              title: Text(r.name),
              subtitle: Text('${s.visible(r.id).isEmpty && !s.points.containsKey(r.id) ? r.pointCount : s.visible(r.id).length} علامة'),
              selected: !_isOwn && _curRange(a)?.id == r.id,
              onTap: () {
                Navigator.pop(c);
                _select(r.id, false);
              },
            ),
          if (owns.isNotEmpty) const Padding(padding: EdgeInsets.fromLTRB(16, 12, 16, 4), child: Text('مجلداتي')),
          for (final o in owns)
            ListTile(
              title: Text(o.name),
              subtitle: Text('${o.ids.length} علامة'),
              selected: _isOwn && _curOwn(a)?.id == o.id,
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  if (await confirm(c, 'حذف المجلد «${o.name}»؟', ok: 'حذف')) {
                    await s.deleteOwn(o.id);
                    if (_rgId == o.id) setState(() => _isOwn = false);
                    if (c.mounted) Navigator.pop(c);
                  }
                },
              ),
              onTap: () {
                Navigator.pop(c);
                _select(o.id, true);
              },
            ),
        ]);
      });

  void _select(String id, bool own) => setState(() {
        _rgId = id;
        _isOwn = own;
        _tab = 0;
        _subId = null;
        _sel.clear();
        _q = '';
      });

  Future<void> _addOwn(Agency a) async {
    final n = await askText(context, 'مجلد خاص جديد', hint: 'اسم المجلد');
    if (n == null) return;
    final id = await s.createOwn(a.id, n);
    _select(id, true);
    if (mounted) toast(context, 'تم إنشاء «$n». حدّد علامات من «تنظيم» وانسخها إليه');
  }

  void _openSubs(Agency a) {
    final k = _key(a);
    if (k == null) return;
    _sheet((c) => StatefulBuilder(builder: (c, setS) {
          final subs = _subs(a);
          return ListView(shrinkWrap: true, padding: const EdgeInsets.all(12), children: [
            if (subs.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('لا توجد مجلدات فرعية بعد.')),
            for (final f in subs)
              ListTile(
                title: Text(f.name),
                subtitle: Text('${f.ids.length} علامة'),
                selected: f.id == _subId,
                onTap: () {
                  Navigator.pop(c);
                  setState(() {
                    _subId = f.id;
                    _tab = 2;
                    _q = '';
                    _sel.clear();
                  });
                },
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () async {
                      final n = await askText(c, 'اسم المجلد', initial: f.name);
                      if (n != null) await s.renameFolder(f.id, n);
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      if (await confirm(c, 'حذف «${f.name}»؟', ok: 'حذف')) {
                        await s.deleteFolder(f.id);
                        if (_subId == f.id) setState(() {
                          _subId = null;
                          if (_tab == 2) _tab = 0;
                        });
                      }
                    },
                  ),
                ]),
              ),
            const SizedBox(height: 8),
            FilledButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('مجلد فرعي جديد'),
              onPressed: () async {
                final n = await askText(c, 'مجلد فرعي جديد', hint: 'اسم المجلد');
                if (n == null) return;
                final id = await s.createFolder(k, n);
                setState(() => _subId = id);
                if (c.mounted) setS(() {});
              },
            ),
          ]);
        }));
  }

  void _onSubTab(Agency a) {
    final subs = _subs(a);
    final cur = _curSub(a);
    if (cur != null) {
      _setTab(2);
    } else if (subs.length == 1) {
      setState(() {
        _subId = subs.first.id;
        _tab = 2;
        _q = '';
        _sel.clear();
      });
    } else {
      _openSubs(a);
    }
  }

  void _copy(Agency a) {
    _searchFocus.unfocus();
    if (_sel.isEmpty) {
      toast(context, 'حدّد علامة واحدة على الأقل');
      return;
    }
    final k = _key(a)!;
    _sheet((c) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(12), children: [
          Text('نسخ ${_sel.length} علامة إلى', style: Theme.of(c).textTheme.titleMedium),
          for (final f in _subs(a))
            ListTile(
              title: Text(f.name),
              subtitle: Text('${f.ids.length} علامة'),
              onTap: () => _doCopy(c, f.id, f.name),
            ),
          const SizedBox(height: 8),
          FilledButton.icon(
            icon: const Icon(Icons.create_new_folder_outlined),
            label: const Text('مجلد فرعي جديد ونسخ'),
            onPressed: () async {
              final n = await askText(c, 'مجلد فرعي جديد', hint: 'اسم المجلد');
              if (n == null) return;
              final id = await s.createFolder(k, n);
              setState(() => _subId = id);
              await _doCopy(c, id, n);
            },
          ),
        ]));
  }

  Future<void> _doCopy(BuildContext c, String folderId, String name) async {
    final n = _sel.length;
    await s.addToFolder(folderId, _sel);
    ActivityService.I.log('copy', '$n → $name');
    if (c.mounted) Navigator.pop(c);
    setState(_sel.clear);
    if (mounted) toast(context, 'تم نسخ $n علامة إلى «$name»');
  }

  void _settings() => _sheet((c) => StatefulBuilder(builder: (c, setS) {
        final canRefresh = s.isAdmin || (s.cfg.allowMemberRefresh && s.cfg.syncMode != 'instant');
        return ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
          Text('الإعدادات', style: Theme.of(c).textTheme.titleLarge),
          const SizedBox(height: 12),
          const Text('المظهر'),
          const SizedBox(height: 6),
          ValueListenableBuilder<ThemeMode>(
            valueListenable: Prefs.theme,
            builder: (_, m, __) => SegmentedButton<ThemeMode>(
              segments: const [
                ButtonSegment(value: ThemeMode.system, label: Text('حسب الجهاز')),
                ButtonSegment(value: ThemeMode.light, label: Text('فاتح')),
                ButtonSegment(value: ThemeMode.dark, label: Text('داكن')),
              ],
              selected: {m},
              onSelectionChanged: (v) => Prefs.setTheme(v.first),
            ),
          ),
          const SizedBox(height: 16),
          const Text('عند الضغط على سهم الانتقال'),
          const SizedBox(height: 6),
          ValueListenableBuilder<String>(
            valueListenable: Prefs.mapMode,
            builder: (_, m, __) => SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'dir', label: Text('بدء التوجيه')),
                ButtonSegment(value: 'view', label: Text('عرض الموقع')),
              ],
              selected: {m},
              onSelectionChanged: (v) => Prefs.setMapMode(v.first),
            ),
          ),
          if (canRefresh) ...[
            const SizedBox(height: 16),
            OutlinedButton.icon(
              icon: const Icon(Icons.refresh),
              label: const Text('تحديث الآن'),
              onPressed: () async {
                await s.refreshAll(server: true);
                ActivityService.I.log('refresh');
                if (c.mounted) toast(c, 'تم تحديث البيانات');
                setS(() {});
              },
            ),
            if (s.lastSync != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('آخر تحديث: ${TimeOfDay.fromDateTime(s.lastSync!).format(c)}',
                    style: Theme.of(c).textTheme.bodySmall),
              ),
          ],
        ]);
      }));

  // ---------- الواجهة ----------
  @override
  Widget build(BuildContext context) {
    // viewInsets.bottom يُقرأ هنا (فوق Scaffold) لأن Scaffold يستهلكه داخل الجسم.
    _kb = MediaQuery.of(context).viewInsets.bottom > 0;
    if (_kbWasOpen && !_kb && _searchFocus.hasFocus) {
      // أُغلقت اللوحة (زر الرجوع مثلًا): أزل التركيز لتعود الواجهة لوضعها الطبيعي.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchFocus.unfocus();
      });
    }
    _kbWasOpen = _kb;
    return SelectionContainer.disabled(
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        body: SafeArea(
          child: ListenableBuilder(
            listenable: s,
            builder: (context, _) {
              final a = _ag;
              return Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
                child: Column(children: [
                  _collapse(Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    IconButton(icon: const Icon(Icons.tune), tooltip: 'الإعدادات', onPressed: _settings),
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.menu),
                      onSelected: (v) async {
                        if (v == 'admin') widget.onOpenAdmin?.call();
                        if (v == 'out') {
                          await ActivityService.I.stop();
                          await FirebaseAuth.instance.signOut();
                        }
                      },
                      itemBuilder: (_) => [
                        if (widget.onOpenAdmin != null) const PopupMenuItem(value: 'admin', child: Text('لوحة التحكم')),
                        const PopupMenuItem(value: 'out', child: Text('تسجيل الخروج')),
                      ],
                    ),
                  ])),
                  if (a == null) Expanded(child: _empty(s.ready ? 'لا توجد بيانات متاحة حاليًا.' : 'جارٍ التحميل…')) else ..._body(a),
                ]),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _empty(String m) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(m, textAlign: TextAlign.center)));

  List<Widget> _body(Agency a) {
    _ensureData(a);
    final rng = _curRange(a), own = _curOwn(a), sub = _curSub(a);
    final pts = _points(a);
    final title = own?.name ?? rng?.name ?? 'لا مناطق';
    final cs = Theme.of(context).colorScheme;

    String emptyMsg() {
      if (_tab == 2) {
        if (sub == null) return 'اختر مجلدًا فرعيًا من الزر على اليمين.';
        return _q.trim().isNotEmpty ? 'لا توجد علامة بهذا التعيين.' : 'هذا المجلد الفرعي فارغ. انسخ إليه علامات من وضع التنظيم.';
      }
      if (_q.trim().isNotEmpty) return 'لا توجد علامة بهذا التعيين.';
      if (rng == null && own == null) return 'لا توجد مناطق في هذا الإقليم حاليًا.';
      if (own != null) return 'هذا المجلد فارغ. افتح «تنظيم» في إحدى المناطق، حدّد العلامات وانسخها إليه.';
      return 'لا توجد علامات في هذه المنطقة بعد.';
    }

    return [
      _collapse(Column(children: [
      OutlinedButton(
        onPressed: _pickAgency,
        child: Row(mainAxisSize: MainAxisSize.min, children: [Text(a.name), const Icon(Icons.expand_more)]),
      ),
      const SizedBox(height: 8),
      Row(children: [
        const SizedBox(width: 48),
        Expanded(
          child: OutlinedButton(
            onPressed: () => _pickRange(a),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Flexible(child: Text(title, overflow: TextOverflow.ellipsis)),
              const Icon(Icons.expand_more),
            ]),
          ),
        ),
        IconButton.outlined(icon: const Icon(Icons.add), tooltip: 'مجلد خاص جديد', onPressed: () => _addOwn(a)),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: _tabBtn('تصفح', _tab == 0, () => _setTab(0))),
        const SizedBox(width: 8),
        Expanded(child: _tabBtn('تنظيم', _tab == 1, () => _setTab(1))),
        const SizedBox(width: 8),
        Expanded(child: _tabBtn(sub?.name ?? 'مجلد فرعي', _tab == 2, () => _onSubTab(a))),
      ]),
      const SizedBox(height: 8),
      ])),
      Expanded(
        child: Card(
          child: Column(children: [
            if (_tab != 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
                child: Column(children: [
                  TextField(
                    key: ValueKey('q$_tab'),
                    focusNode: _searchFocus,
                    onChanged: (v) => setState(() => _q = v),
                    onSubmitted: (_) => _searchFocus.unfocus(),
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(
                      hintText: _tab == 2 && sub != null ? 'ابحث في «${sub.name}»' : 'ابحث بتعيين العلامة',
                      prefixIcon: const Icon(Icons.search),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(children: [
                    Text(_tab == 1 ? 'محدد: ${_sel.length}' : '${pts.length} علامة', style: Theme.of(context).textTheme.bodySmall),
                    const Spacer(),
                    if (_tab == 2) TextButton(onPressed: () => _openSubs(a), child: const Text('تغيير المجلد')),
                    if (_tab == 1) ...[
                      TextButton(
                        onPressed: () => setState(() {
                          final all = pts.every((p) => _sel.contains(p.id));
                          for (final p in pts) {
                            all ? _sel.remove(p.id) : _sel.add(p.id);
                          }
                        }),
                        child: const Text('تحديد الكل'),
                      ),
                      FilledButton(onPressed: () => _copy(a), child: const Text('نسخ إلى…')),
                    ],
                  ]),
                ]),
              ),
            Expanded(
              child: pts.isEmpty
                  ? _empty(emptyMsg())
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      itemCount: pts.length,
                      separatorBuilder: (_, __) => Divider(height: 1, color: cs.outlineVariant),
                      itemBuilder: (_, i) => _row(a, pts[i], sub, own),
                    ),
            ),
          ]),
        ),
      ),
    ];
  }

  Widget _tabBtn(String label, bool on, VoidCallback f) {
    final child = Text(label, maxLines: 1, overflow: TextOverflow.ellipsis);
    return on ? FilledButton(onPressed: f, child: child) : OutlinedButton(onPressed: f, child: child);
  }

  Widget _row(Agency a, Pt p, SubFolder? sub, OwnFolder? own) {
    final cs = Theme.of(context).colorScheme;
    final selected = _sel.contains(p.id);
    Widget lead;
    if (_tab == 1) {
      lead = SelectCircle(
        selected: selected,
        onTap: () => setState(() => selected ? _sel.remove(p.id) : _sel.add(p.id)),
      );
    } else {
      lead = Icon(Icons.check, color: cs.primary);
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        SizedBox(width: 40, child: Center(child: lead)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(p.code, textDirection: TextDirection.ltr, textAlign: TextAlign.left,
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w500)),
        ),
        if (_tab == 2 && sub != null)
          TextButton(
            onPressed: () => _confirmRemove(p, () => s.removeFromFolder(sub.id, p.id)),
            child: const Text('إزالة'),
          )
        else if (own != null && _tab == 0)
          TextButton(
            onPressed: () => _confirmRemove(p, () => s.removeFromOwn(own.id, p.id)),
            child: const Text('إزالة'),
          ),
        IconButton.outlined(icon: const Icon(Icons.navigation_outlined), tooltip: 'الانتقال إلى ${p.code}', onPressed: () => _go(p)),
      ]),
    );
  }
}
