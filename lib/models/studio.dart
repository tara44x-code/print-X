import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// إعدادات استوديو الصورة الشخصية.
class StudioSettings {
  bool removeBg = false;

  /// قناع الحذف (255 = يبقى، 0 = محذوف) بحجم الصورة.
  Uint8List? mask;
  Color bgColor = Colors.white;
  double brightness = 0; // -0.3..0.3
  double contrast = 1; // 0.7..1.4
  double warmth = 0; // -1..1
  bool gray = false;
  String? outfitPath;
  Offset outfitCenter = const Offset(0.5, 0.86); // نسبة من العرض/الارتفاع
  double outfitScale = 1.1; // عرض البدلة نسبة لعرض الصورة
  int frame = 0;
  Color frameColor = const Color(0xFF111827);

  static const bgColors = <Color>[
    Colors.white,
    Color(0xFF2B6CB0), // أزرق
    Color(0xFF93C5FD), // أزرق فاتح
    Color(0xFFD1D5DB), // رمادي
    Color(0xFFFDE68A), // كريمي
    Color(0xFFB91C1C), // أحمر
  ];

  static const frameColors = <Color>[
    Color(0xFF111827),
    Colors.white,
    Color(0xFFC9A227),
    Color(0xFF1D4ED8),
    Color(0xFFB91C1C),
  ];

  static const frameNames = <String>[
    'بدون',
    'خط رفيع',
    'خط مزدوج',
    'زوايا مزخرفة',
    'منقط',
    'ملكي',
    'موجي',
  ];

  /// مصفوفة الألوان (إضاءة، تباين، دفء، أبيض وأسود).
  List<double> get colorMatrix {
    final rows = gray
        ? const [
            [0.2126, 0.7152, 0.0722],
            [0.2126, 0.7152, 0.0722],
            [0.2126, 0.7152, 0.0722],
          ]
        : const [
            [1.0, 0.0, 0.0],
            [0.0, 1.0, 0.0],
            [0.0, 0.0, 1.0],
          ];
    final c = contrast;
    final base = 128 * (1 - c) + 255 * brightness;
    final warm = gray ? 0.0 : warmth * 18;
    final offsets = [base + warm, base + warm * 0.3, base - warm];
    final m = <double>[];
    for (var i = 0; i < 3; i++) {
      m.addAll([rows[i][0] * c, rows[i][1] * c, rows[i][2] * c, 0, offsets[i]]);
    }
    m.addAll([0, 0, 0, 1, 0]);
    return m;
  }

  bool get isIdentityColor => !gray && brightness == 0 && contrast == 1 && warmth == 0;
}

/// يرسم الصورة كاملة: الخلفية، الشخص، البدلة، الإطار.
/// خط فرشاة: مسح أو إرجاع، بإحداثيات الصورة الأصلية (بكسل).
class BrushStroke {
  BrushStroke({required this.restore, required this.radius});
  final bool restore;
  final double radius;
  final List<Offset> points = [];
}

class StudioPainter extends CustomPainter {
  StudioPainter({
    required this.person,
    required this.cutout,
    required this.outfit,
    required this.s,
    this.strokes = const [],
  });

  final ui.Image person;
  final ui.Image? cutout;
  final ui.Image? outfit;
  final StudioSettings s;

  /// خطوط الفرشاة الجارية (تنرسم مباشرة قبل ما تنحفظ بالقناع).
  final List<BrushStroke> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final useCutout = s.removeBg && cutout != null;
    if (useCutout || strokes.isNotEmpty) canvas.drawRect(rect, Paint()..color = s.bgColor);
    final img = useCutout ? cutout! : person;
    final paint = Paint()..filterQuality = FilterQuality.high;
    if (!s.isIdentityColor) paint.colorFilter = ColorFilter.matrix(s.colorMatrix);
    final src = Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());
    if (strokes.isEmpty) {
      canvas.drawImageRect(img, src, rect, paint);
    } else {
      final k = size.width / person.width;
      canvas.saveLayer(rect, Paint());
      canvas.drawImageRect(img, src, rect, paint);
      for (final st in strokes) {
        if (st.points.isEmpty) continue;
        final path = Path()..moveTo(st.points.first.dx * k, st.points.first.dy * k);
        for (final pt in st.points.skip(1)) {
          path.lineTo(pt.dx * k, pt.dy * k);
        }
        if (st.points.length == 1) path.lineTo(st.points.first.dx * k + 0.1, st.points.first.dy * k);
        final brush = Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = st.radius * 2 * k;
        if (!st.restore) {
          canvas.drawPath(path, brush..blendMode = BlendMode.clear);
        } else {
          canvas.saveLayer(rect, Paint());
          canvas.drawPath(path, brush..color = Colors.white);
          final pp = Paint()
            ..filterQuality = FilterQuality.high
            ..blendMode = BlendMode.srcIn
            ..colorFilter = s.isIdentityColor ? null : ColorFilter.matrix(s.colorMatrix);
          canvas.drawImageRect(person,
              Rect.fromLTWH(0, 0, person.width.toDouble(), person.height.toDouble()), rect, pp);
          canvas.restore();
        }
      }
      canvas.restore();
    }

    final o = outfit;
    if (o != null) {
      final w = size.width * s.outfitScale;
      final h = w * o.height / o.width;
      final c = Offset(s.outfitCenter.dx * size.width, s.outfitCenter.dy * size.height);
      canvas.save();
      canvas.clipRect(rect);
      canvas.drawImageRect(
        o,
        Rect.fromLTWH(0, 0, o.width.toDouble(), o.height.toDouble()),
        Rect.fromCenter(center: c, width: w, height: h),
        Paint()..filterQuality = FilterQuality.high,
      );
      canvas.restore();
    }
    paintFrame(canvas, size, s.frame, s.frameColor);
  }

  @override
  bool shouldRepaint(StudioPainter old) => true;
}

/// الإطارات: أكثر من نقش.
void paintFrame(Canvas canvas, Size size, int style, Color color) {
  if (style == 0) return;
  final u = math.min(size.width, size.height) / 100; // وحدة نسبية
  final stroke = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;
  final r = Offset.zero & size;
  switch (style) {
    case 1: // خط رفيع
      stroke.strokeWidth = 1.6 * u;
      canvas.drawRect(r.deflate(0.8 * u), stroke);
    case 2: // خط مزدوج
      stroke.strokeWidth = 1.4 * u;
      canvas.drawRect(r.deflate(0.7 * u), stroke);
      stroke.strokeWidth = 0.7 * u;
      canvas.drawRect(r.deflate(3.2 * u), stroke);
    case 3: // زوايا مزخرفة
      stroke.strokeWidth = 0.8 * u;
      canvas.drawRect(r.deflate(2.5 * u), stroke);
      stroke.strokeWidth = 1.8 * u;
      final l = 14 * u;
      final d = 1.2 * u;
      for (final c in [
        (Offset(d, d), 1.0, 1.0),
        (Offset(size.width - d, d), -1.0, 1.0),
        (Offset(size.width - d, size.height - d), -1.0, -1.0),
        (Offset(d, size.height - d), 1.0, -1.0),
      ]) {
        final p = c.$1;
        canvas.drawLine(p, p + Offset(l * c.$2, 0), stroke);
        canvas.drawLine(p, p + Offset(0, l * c.$3), stroke);
        final dia = Path()
          ..moveTo(p.dx + 6 * u * c.$2, p.dy + 3 * u * c.$3)
          ..lineTo(p.dx + 9 * u * c.$2, p.dy + 6 * u * c.$3)
          ..lineTo(p.dx + 6 * u * c.$2, p.dy + 9 * u * c.$3)
          ..lineTo(p.dx + 3 * u * c.$2, p.dy + 6 * u * c.$3)
          ..close();
        canvas.drawPath(dia, Paint()..color = color);
      }
    case 4: // منقط
      final dot = Paint()..color = color;
      final step = 4 * u;
      final rad = 0.9 * u;
      final inset = 1.6 * u;
      for (double x = inset; x <= size.width - inset + 0.1; x += step) {
        canvas.drawCircle(Offset(x, inset), rad, dot);
        canvas.drawCircle(Offset(x, size.height - inset), rad, dot);
      }
      for (double y = inset + step; y <= size.height - inset - step + 0.1; y += step) {
        canvas.drawCircle(Offset(inset, y), rad, dot);
        canvas.drawCircle(Offset(size.width - inset, y), rad, dot);
      }
    case 5: // ملكي: حافة عريضة متدرجة وخط داخلي
      final band = 4.5 * u;
      final outer = Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(r)
        ..addRect(r.deflate(band));
      canvas.drawPath(
        outer,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.lerp(color, Colors.white, 0.45)!,
              color,
              Color.lerp(color, Colors.black, 0.35)!,
              color,
            ],
          ).createShader(r),
      );
      stroke
        ..strokeWidth = 0.6 * u
        ..color = Color.lerp(color, Colors.white, 0.6)!;
      canvas.drawRect(r.deflate(band + 1.4 * u), stroke);
    case 6: // موجي
      final fill = Paint()..color = color;
      final rad = 2.6 * u;
      final step = rad * 2;
      for (double x = rad; x < size.width; x += step) {
        canvas.drawCircle(Offset(x, 0), rad, fill);
        canvas.drawCircle(Offset(x, size.height), rad, fill);
      }
      for (double y = rad; y < size.height; y += step) {
        canvas.drawCircle(Offset(0, y), rad, fill);
        canvas.drawCircle(Offset(size.width, y), rad, fill);
      }
      stroke.strokeWidth = 0.6 * u;
      canvas.drawRect(r.deflate(3.6 * u), stroke);
  }
}

/// بدلة محفوظة: معرّف + بايتات PNG.
class OutfitItem {
  OutfitItem(this.id, this.bytes);
  final String id;
  final Uint8List bytes;
}

/// مكتبة البدلات (ملفات PNG يضيفها المستخدم).
/// بالموبايل والحاسبة: ملفات بمجلد التطبيق. بالويب: تخزين المتصفح.
class OutfitStore {
  static const _webKey = 'web_outfits';

  static Future<Directory> _dir() async {
    final d = Directory('${(await getApplicationDocumentsDirectory()).path}/outfits');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  static Future<List<OutfitItem>> list() async {
    if (kIsWeb) {
      final p = await SharedPreferences.getInstance();
      final out = <OutfitItem>[];
      for (final e in p.getStringList(_webKey) ?? const <String>[]) {
        final i = e.indexOf('|');
        if (i > 0) out.add(OutfitItem(e.substring(0, i), base64Decode(e.substring(i + 1))));
      }
      return out.reversed.toList();
    }
    final d = await _dir();
    final files = d
        .listSync()
        .whereType<File>()
        .where((f) => f.path.toLowerCase().endsWith('.png'))
        .toList()
      ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    return [for (final f in files) OutfitItem(f.path, f.readAsBytesSync())];
  }

  static Future<OutfitItem> add(Uint8List png) async {
    final id = 'outfit_${DateTime.now().millisecondsSinceEpoch}';
    if (kIsWeb) {
      final p = await SharedPreferences.getInstance();
      final list = p.getStringList(_webKey) ?? <String>[];
      list.add('$id|${base64Encode(png)}');
      try {
        await p.setStringList(_webKey, list);
      } catch (_) {
        // مساحة المتصفح امتلأت: تبقى البدلة لهاي الجلسة بس.
      }
      return OutfitItem(id, png);
    }
    final d = await _dir();
    final f = File('${d.path}/$id.png');
    await f.writeAsBytes(png, flush: true);
    return OutfitItem(f.path, png);
  }

  static Future<void> remove(OutfitItem item) async {
    if (kIsWeb) {
      final p = await SharedPreferences.getInstance();
      final list = (p.getStringList(_webKey) ?? <String>[])
        ..removeWhere((e) => e.startsWith('${item.id}|'));
      await p.setStringList(_webKey, list);
      return;
    }
    try {
      File(item.id).deleteSync();
    } catch (_) {}
  }
}

/// صورة الشخص بعد تطبيق قناع الشفافية.
Future<ui.Image> applyAlphaMask(ui.Image img, Uint8List alpha) async {
  final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
  final px = Uint8List.fromList(data!.buffer.asUint8List());
  for (var i = 0, j = 3; i < alpha.length && j < px.length; i++, j += 4) {
    px[j] = alpha[i];
  }
  final c = await ui.ImmutableBuffer.fromUint8List(px);
  final desc = ui.ImageDescriptor.raw(c,
      width: img.width, height: img.height, pixelFormat: ui.PixelFormat.rgba8888);
  final codec = await desc.instantiateCodec();
  final frame = await codec.getNextFrame();
  return frame.image;
}


/// يطبع خطوط الفرشاة على القناع (255 = يبقى، 0 = محذوف) بحواف ناعمة.
Uint8List bakeStrokes(
    ({Uint8List mask, int w, int h, List<(bool, double, List<double>)> strokes}) a) {
  final m = Uint8List.fromList(a.mask);
  for (final st in a.strokes) {
    final restore = st.$1;
    final r = st.$2;
    final pts = st.$3; // x0,y0,x1,y1,...
    final stamps = <Offset>[];
    for (var i = 0; i + 1 < pts.length; i += 2) {
      final p = Offset(pts[i], pts[i + 1]);
      if (stamps.isNotEmpty) {
        final q = stamps.last;
        final d = (p - q).distance;
        final step = math.max(1.0, r / 3);
        for (var t = step; t < d; t += step) {
          stamps.add(Offset.lerp(q, p, t / d)!);
        }
      }
      stamps.add(p);
    }
    final soft = math.max(1.5, r * 0.25);
    for (final c in stamps) {
      final x0 = math.max(0, (c.dx - r).floor());
      final x1 = math.min(a.w - 1, (c.dx + r).ceil());
      final y0 = math.max(0, (c.dy - r).floor());
      final y1 = math.min(a.h - 1, (c.dy + r).ceil());
      for (var y = y0; y <= y1; y++) {
        for (var x = x0; x <= x1; x++) {
          final d = math.sqrt((x - c.dx) * (x - c.dx) + (y - c.dy) * (y - c.dy));
          if (d > r) continue;
          final strength = ((r - d) / soft).clamp(0.0, 1.0);
          final i = y * a.w + x;
          if (restore) {
            final v = (255 * strength).round();
            if (v > m[i]) m[i] = v;
          } else {
            final v = (255 * (1 - strength)).round();
            if (v < m[i]) m[i] = v;
          }
        }
      }
    }
  }
  return m;
}
