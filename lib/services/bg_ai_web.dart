import 'dart:typed_data';
import 'dart:ui' as ui;

import 'bg_ai_common.dart';

/// نسخة الويب: حذف الخلفية بالذكاء الاصطناعي غير متوفر بالمتصفح (الفرشاة تشتغل).
class BgAi {
  static bool get supported => false;
  static const size = bgAiSize;

  static Future<Uint8List> mask(ui.Image image) =>
      Future.error(UnsupportedError('غير متوفر بنسخة الويب'));
}
