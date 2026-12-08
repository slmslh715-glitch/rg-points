import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/store.dart';
import '../admin/admin_home.dart';
import 'member_home.dart';

/// يبدّل بين واجهة العضو ولوحة التحكم (للمسؤول فقط) ويعرض تنبيه التحديث الاختياري.
class Shell extends StatefulWidget {
  final DataStore store;
  final bool softUpdate;
  final String apkUrl, notes;
  const Shell({super.key, required this.store, required this.softUpdate, required this.apkUrl, required this.notes});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  bool _admin = false;
  bool _bannerHidden = false;

  @override
  Widget build(BuildContext context) {
    final body = (_admin && widget.store.isAdmin)
        ? AdminHome(store: widget.store, onExit: () => setState(() => _admin = false))
        : MemberHome(store: widget.store, onOpenAdmin: widget.store.isAdmin ? () => setState(() => _admin = true) : null);
    if (!widget.softUpdate || _bannerHidden) return body;
    return Column(children: [
      Material(
        color: Theme.of(context).colorScheme.primaryContainer,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(children: [
              Expanded(child: Text(widget.notes.isEmpty ? 'توجد نسخة جديدة من التطبيق' : widget.notes)),
              if (widget.apkUrl.isNotEmpty)
                TextButton(
                  onPressed: () => launchUrl(Uri.parse(widget.apkUrl), mode: LaunchMode.externalApplication),
                  child: const Text('تحديث'),
                ),
              IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () => setState(() => _bannerHidden = true)),
            ]),
          ),
        ),
      ),
      Expanded(child: MediaQuery.removePadding(context: context, removeTop: true, child: body)),
    ]);
  }
}
