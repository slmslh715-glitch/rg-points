import 'package:xml/xml.dart';

class KmlPoint {
  final String code;
  final double lat, lng;
  const KmlPoint(this.code, this.lat, this.lng);
}

class KmlGroup {
  final String name;
  final List<KmlPoint> points;
  KmlGroup(this.name, this.points);
}

/// يقرأ ملف KML ويجمّع العلامات حسب المجلد (Folder). العلامات خارج أي مجلد
/// تُجمَّع باسم الملف. يرمي استثناء إن كان الملف غير صالح.
List<KmlGroup> parseKml(String text, String fileName) {
  final doc = XmlDocument.parse(text);
  final groups = <String, List<KmlPoint>>{};
  for (final pm in doc.findAllElements('Placemark')) {
    String co = '';
    for (final e in pm.findAllElements('coordinates')) {
      final t = e.innerText.trim();
      if (t.isNotEmpty) {
        co = t;
        break;
      }
    }
    if (co.isEmpty) continue;
    final f = co.split(RegExp(r'\s+')).first.split(',');
    if (f.length < 2) continue;
    final lng = double.tryParse(f[0]);
    final lat = double.tryParse(f[1]);
    if (lat == null || lng == null || lat.abs() > 90 || lng.abs() > 180) continue;

    var group = fileName;
    XmlNode? n = pm.parent;
    while (n != null) {
      if (n is XmlElement && n.name.local == 'Folder') {
        final fn = n.getElement('name')?.innerText.trim();
        if (fn != null && fn.isNotEmpty) group = fn;
        break;
      }
      n = n.parent;
    }
    final list = groups.putIfAbsent(group, () => []);
    final name = pm.getElement('name')?.innerText.trim() ?? '';
    list.add(KmlPoint(name.isEmpty ? 'P${list.length + 1}' : name,
        double.parse(lat.toStringAsFixed(6)), double.parse(lng.toStringAsFixed(6))));
  }
  return groups.entries.map((e) => KmlGroup(e.key, e.value)).toList();
}
