import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

/// نوع مستمسك مع حجمه الحقيقي بالملم (قابل للتعديل من التطبيق).
class DocType {
  const DocType(this.id, this.label, this.wMm, this.hMm);
  final String id;
  final String label;
  final double wMm;
  final double hMm;

  static const all = <DocType>[
    DocType('national', 'البطاقة الوطنية', 85.6, 54),
    DocType('military', 'الهوية العسكرية', 85.6, 54),
    DocType('ration', 'البطاقة التموينية', 85.6, 54),
    DocType('residence', 'بطاقة السكن', 95, 65),
    DocType('driving', 'إجازة السوق', 85.6, 54),
    DocType('custom', 'مستمسك آخر', 85.6, 54),
  ];

  static DocType byId(String id) =>
      all.firstWhere((d) => d.id == id, orElse: () => all.first);
}

/// مستمسك واحد بالورقة: نوعه ومقاسه وصورة الوجه والظهر.
class DocItem {
  DocItem(this.type, {double? wMm, double? hMm})
      : wMm = wMm ?? type.wMm,
        hMm = hMm ?? type.hMm;

  final DocType type;
  double wMm;
  double hMm;
  Uint8List? front;
  Uint8List? back;

  /// الصور الأصلية قبل السكنر (حتى نعدل القص والفلتر بدون تصوير جديد).
  Uint8List? rawFront;
  Uint8List? rawBack;

  /// تبديل مكان الوجه والظهر بالورقة.
  bool swapped = false;

  /// عدد نسخ هذا المستمسك بنفس الورقة.
  int count = 1;

  bool get isEmpty => front == null && back == null;
  double get aspect => wMm / hMm;
}

/// المقاسات المعدلة من المستخدم لكل نوع.
class DocSizes {
  static Future<DocItem> newItem(DocType type) async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('docsize_${type.id}');
    if (raw != null) {
      final parts = raw.split(',');
      final w = double.tryParse(parts.first);
      final h = parts.length > 1 ? double.tryParse(parts[1]) : null;
      if (w != null && h != null) return DocItem(type, wMm: w, hMm: h);
    }
    return DocItem(type);
  }

  static Future<void> save(DocType type, double w, double h) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('docsize_${type.id}', '$w,$h');
  }
}

/// قوالب محفوظة (مجموعة مستمسكات تتكرر، مثل عسكرية + وطنية).
class DocTemplate {
  DocTemplate(this.name, this.typeIds);
  final String name;
  final List<String> typeIds;

  static Future<List<DocTemplate>> load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getStringList('doc_templates') ?? [];
    final out = <DocTemplate>[];
    for (final s in raw) {
      try {
        final m = jsonDecode(s) as Map<String, dynamic>;
        out.add(DocTemplate(m['name'] as String, (m['types'] as List).cast<String>()));
      } catch (_) {}
    }
    return out;
  }

  static Future<void> saveAll(List<DocTemplate> list) async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList('doc_templates', [
      for (final t in list) jsonEncode({'name': t.name, 'types': t.typeIds})
    ]);
  }
}
