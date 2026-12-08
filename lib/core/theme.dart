import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// تفضيلات محلية: المظهر ووضع زر الانتقال إلى الخرائط.
class Prefs {
  static late SharedPreferences _p;
  static final ValueNotifier<ThemeMode> theme = ValueNotifier(ThemeMode.system);
  static final ValueNotifier<String> mapMode = ValueNotifier('dir'); // dir | view

  static Future<void> load() async {
    _p = await SharedPreferences.getInstance();
    theme.value = switch (_p.getString('theme')) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    mapMode.value = _p.getString('mapMode') == 'view' ? 'view' : 'dir';
  }

  static Future<void> setTheme(ThemeMode m) async {
    theme.value = m;
    await _p.setString('theme', m.name);
  }

  static Future<void> setMapMode(String m) async {
    mapMode.value = m;
    await _p.setString('mapMode', m);
  }
}

ThemeData buildTheme(Brightness b) {
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF1E6FD9), brightness: b);
  final dark = b == Brightness.dark;
  final ring = selectRing(dark);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    // إطارات واضحة لأزرار الاختيار (Radio) ومربعات التحديد في الوضعين
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith(
          (st) => st.contains(WidgetState.selected) ? scheme.primary : ring),
    ),
    checkboxTheme: CheckboxThemeData(
      side: WidgetStateBorderSide.resolveWith((st) =>
          BorderSide(width: 2.2, color: st.contains(WidgetState.selected) ? scheme.primary : ring)),
    ),
    scaffoldBackgroundColor: Colors.transparent,
    appBarTheme: const AppBarTheme(backgroundColor: Colors.transparent, elevation: 0),
    cardTheme: CardThemeData(
      color: (dark ? const Color(0xFF14202B) : Colors.white).withOpacity(0.88),
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: (dark ? Colors.black : Colors.white).withOpacity(0.35),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      isDense: true,
    ),
  );
}

/// الخلفية المرفقة بشفافية 80%.
class AppBackground extends StatelessWidget {
  final Widget child;
  const AppBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Stack(children: [
      Positioned.fill(child: ColoredBox(color: dark ? const Color(0xFF0B1118) : Colors.white)),
      Positioned.fill(
        child: Opacity(
          opacity: 0.8,
          child: Image.asset('assets/bg.jpg', fit: BoxFit.cover),
        ),
      ),
      if (dark) Positioned.fill(child: ColoredBox(color: Colors.black.withOpacity(0.5))),
      Positioned.fill(child: child),
    ]);
  }
}

void toast(BuildContext c, String m) {
  ScaffoldMessenger.of(c)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m), behavior: SnackBarBehavior.floating));
}

Future<bool> confirm(BuildContext c, String msg, {String ok = 'تأكيد'}) async {
  final r = await showDialog<bool>(
    context: c,
    builder: (_) => AlertDialog(
      content: Text(msg),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(ok)),
      ],
    ),
  );
  return r ?? false;
}

Future<String?> askText(BuildContext c, String title, {String initial = '', String hint = ''}) {
  final ctl = TextEditingController(text: initial);
  return showDialog<String>(
    context: c,
    builder: (_) => AlertDialog(
      title: Text(title),
      content: TextField(controller: ctl, autofocus: true, decoration: InputDecoration(hintText: hint)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () => Navigator.pop(c, ctl.text.trim().isEmpty ? null : ctl.text.trim()),
          child: const Text('حفظ'),
        ),
      ],
    ),
  );
}


/// لون إطار عناصر الاختيار: داكن واضح في الفاتح، فاتح واضح في المظلم.
Color selectRing(bool dark) => dark ? const Color(0xFFE3EDF7) : const Color(0xFF1F2D3A);

/// دائرة التحديد الفردي: إطار سميك عالي التباين وتعبئة واضحة عند التحديد.
class SelectCircle extends StatelessWidget {
  final bool selected;
  final VoidCallback onTap;
  const SelectCircle({super.key, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;
    final ring = selectRing(dark);
    final Color fill;
    final Color border;
    final Color tick;
    if (selected) {
      fill = dark ? const Color(0xFF6FB1FF) : primary;
      border = dark ? Colors.white : const Color(0xFF1F2D3A);
      tick = dark ? const Color(0xFF0B1118) : Colors.white;
    } else {
      fill = dark ? Colors.white.withOpacity(0.10) : Colors.white;
      border = ring;
      tick = Colors.transparent;
    }
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: fill,
                border: Border.all(color: border, width: 2.4),
              ),
              child: Icon(Icons.check, size: 18, color: tick),
            ),
          ),
        ),
      ),
    );
  }
}
