// العصا السحرية: حذف الخلفية بالضغط عليها (مثل الفوتوشوب)، بدون ذكاء اصطناعي.
import 'dart:math' as math;
import 'dart:typed_data';

/// متوسط لون منطقة 5×5 حول نقطة.
List<double> _avgColor(Uint8List rgba, int w, int h, int x, int y) {
  var r = 0.0, g = 0.0, b = 0.0;
  var n = 0;
  for (var dy = -2; dy <= 2; dy++) {
    final yy = (y + dy).clamp(0, h - 1);
    for (var dx = -2; dx <= 2; dx++) {
      final xx = (x + dx).clamp(0, w - 1);
      final i = (yy * w + xx) * 4;
      r += rgba[i];
      g += rgba[i + 1];
      b += rgba[i + 2];
      n++;
    }
  }
  return [r / n, g / n, b / n];
}

double _dist(Uint8List rgba, int i, double r, double g, double b) {
  final dr = rgba[i] - r, dg = rgba[i + 1] - g, db = rgba[i + 2] - b;
  // أوزان تقريبية لحساسية العين
  return math.sqrt(0.30 * dr * dr + 0.59 * dg * dg + 0.11 * db * db);
}

/// يحذف (يخلي شفاف) كل منطقة متصلة بلون مشابه لنقطة/نقاط البداية.
/// [keep]: قناع الحالي (255 = موجود، 0 = محذوف). ترجع قناع جديد.
/// [tolerance] تقريباً 10..80.
Uint8List floodErase(
  Uint8List rgba,
  int w,
  int h,
  Uint8List keep,
  List<(int, int)> seeds,
  double tolerance,
) {
  final out = Uint8List.fromList(keep);
  final visited = Uint8List(w * h);
  final queue = Int32List(w * h);
  for (final s in seeds) {
    final sx = s.$1.clamp(0, w - 1);
    final sy = s.$2.clamp(0, h - 1);
    final si = sy * w + sx;
    if (visited[si] == 1) continue;
    final c = _avgColor(rgba, w, h, sx, sy);
    var head = 0, tail = 0;
    queue[tail++] = si;
    visited[si] = 1;
    while (head < tail) {
      final p = queue[head++];
      out[p] = 0;
      final px = p % w;
      final py = p ~/ w;
      for (var k = 0; k < 4; k++) {
        final nx = k == 0 ? px - 1 : (k == 1 ? px + 1 : px);
        final ny = k == 2 ? py - 1 : (k == 3 ? py + 1 : py);
        if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
        final q = ny * w + nx;
        if (visited[q] == 1) continue;
        final qi = q * 4;
        final pi = p * 4;
        // قريب من لون البداية، وما بي قفزة حادة عن جاره (حتى يوقف عند حافة الشخص).
        final dSeed = _dist(rgba, qi, c[0], c[1], c[2]);
        final dNeigh = _dist(rgba, qi, rgba[pi].toDouble(), rgba[pi + 1].toDouble(),
            rgba[pi + 2].toDouble());
        if (dSeed <= tolerance && dNeigh <= tolerance * 0.55) {
          visited[q] = 1;
          queue[tail++] = q;
        }
      }
    }
  }
  return out;
}

/// حذف تلقائي للخلفية: يبدأ من الحافة العليا والجانبين بلون يشبه الزوايا العليا.
/// (الحافة السفلية عادة بيها الأكتاف والملابس فما نبدي منها).
Uint8List autoErase(Uint8List rgba, int w, int h, Uint8List keep, double tolerance) {
  final corners = [
    _avgColor(rgba, w, h, 3, 3),
    _avgColor(rgba, w, h, w - 4, 3),
  ];
  bool likeBg(int x, int y) {
    final i = (y * w + x) * 4;
    return corners.any((c) => _dist(rgba, i, c[0], c[1], c[2]) <= tolerance);
  }

  final seeds = <(int, int)>[];
  final step = math.max(2, w ~/ 60);
  for (var x = 0; x < w; x += step) {
    if (likeBg(x, 1)) seeds.add((x, 1));
  }
  for (var y = 0; y < (h * 0.75).round(); y += step) {
    if (likeBg(1, y)) seeds.add((1, y));
    if (likeBg(w - 2, y)) seeds.add((w - 2, y));
  }
  if (seeds.isEmpty) return Uint8List.fromList(keep);
  return floodErase(rgba, w, h, keep, seeds, tolerance);
}

/// حواف ناعمة: تنعيم القناع بكسل واحد حتى ما تبين الحافة مسننة.
Uint8List featherMask(Uint8List mask, int w, int h) {
  final out = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var s = 0;
      var n = 0;
      for (var dy = -1; dy <= 1; dy++) {
        final yy = y + dy;
        if (yy < 0 || yy >= h) continue;
        for (var dx = -1; dx <= 1; dx++) {
          final xx = x + dx;
          if (xx < 0 || xx >= w) continue;
          s += mask[yy * w + xx];
          n++;
        }
      }
      out[y * w + x] = s ~/ n;
    }
  }
  return out;
}
