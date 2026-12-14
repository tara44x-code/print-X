// محرك الماسح الضوئي: تحديد حواف الورقة، تصحيح المنظور، والفلاتر.
// مكتوب بـ Dart خالص حتى يشتغل بـ Isolate وبالاختبارات بدون واجهة.
import 'dart:math' as math;
import 'dart:typed_data';

class Pt {
  const Pt(this.x, this.y);
  final double x;
  final double y;

  Pt operator *(double k) => Pt(x * k, y * k);

  double dist(Pt o) => math.sqrt((x - o.x) * (x - o.x) + (y - o.y) * (y - o.y));

  @override
  String toString() => '(${x.toStringAsFixed(1)}, ${y.toStringAsFixed(1)})';
}

enum ScanFilter { original, enhanced, gray, bw, bwColorInk, inkSaver }

extension ScanFilterLabel on ScanFilter {
  String get label => switch (this) {
        ScanFilter.original => 'الأصلي',
        ScanFilter.enhanced => 'ملون محسّن',
        ScanFilter.gray => 'رمادي',
        ScanFilter.bw => 'أبيض وأسود',
        ScanFilter.bwColorInk => 'أسود + ختم ملون',
        ScanFilter.inkSaver => 'توفير حبر',
      };
}

double _quadArea(List<Pt> q) {
  var s = 0.0;
  for (var i = 0; i < q.length; i++) {
    final a = q[i];
    final b = q[(i + 1) % q.length];
    s += a.x * b.y - b.x * a.y;
  }
  return s.abs() / 2;
}

/// يرتب الزوايا: أعلى يسار، أعلى يمين، أسفل يمين، أسفل يسار.
List<Pt> orderCorners(List<Pt> pts) {
  final cx = pts.fold<double>(0, (s, p) => s + p.x) / pts.length;
  final cy = pts.fold<double>(0, (s, p) => s + p.y) / pts.length;
  final sorted = List<Pt>.of(pts)
    ..sort((a, b) => math.atan2(a.y - cy, a.x - cx).compareTo(math.atan2(b.y - cy, b.x - cx)));
  var i0 = 0;
  for (var i = 1; i < sorted.length; i++) {
    if (sorted[i].x + sorted[i].y < sorted[i0].x + sorted[i0].y) i0 = i;
  }
  return [...sorted.sublist(i0), ...sorted.sublist(0, i0)];
}

/// مستطيل افتراضي بهامش بسيط عند فشل التحديد التلقائي.
List<Pt> defaultQuad(int w, int h, {double inset = 0.04}) {
  final dx = w * inset;
  final dy = h * inset;
  return [Pt(dx, dy), Pt(w - dx, dy), Pt(w - dx, h - dy), Pt(dx, h - dy)];
}

/// يحاول يلگه حواف الورقة (أكبر منطقة فاتحة وغير ملونة).
/// يرجع null إذا ما لگه شي واضح.
List<Pt>? detectDocument(Uint8List rgba, int w, int h) {
  final s = 320 / math.max(w, h);
  final sw = math.max(1, (w * s).round());
  final sh = math.max(1, (h * s).round());
  var score = Float64List(sw * sh);

  // تصغير بمعدل الكتل + درجة "ورقية": فاتحة وقليلة الألوان.
  for (var y = 0; y < sh; y++) {
    final y0 = (y * h / sh).floor();
    final y1 = math.max(y0 + 1, ((y + 1) * h / sh).floor());
    for (var x = 0; x < sw; x++) {
      final x0 = (x * w / sw).floor();
      final x1 = math.max(x0 + 1, ((x + 1) * w / sw).floor());
      var r = 0.0, g = 0.0, b = 0.0;
      var n = 0;
      for (var yy = y0; yy < y1; yy += 2) {
        for (var xx = x0; xx < x1; xx += 2) {
          final i = (yy * w + xx) * 4;
          r += rgba[i];
          g += rgba[i + 1];
          b += rgba[i + 2];
          n++;
        }
      }
      r /= n;
      g /= n;
      b /= n;
      final mx = math.max(r, math.max(g, b));
      final mn = math.min(r, math.min(g, b));
      score[y * sw + x] = 0.299 * r + 0.587 * g + 0.114 * b - 0.5 * (mx - mn);
    }
  }
  for (var k = 0; k < 2; k++) {
    score = _boxBlur(score, sw, sh);
  }

  // عتبة Otsu.
  final hist = List<int>.filled(256, 0);
  for (final v in score) {
    hist[v.clamp(0, 255).toInt()]++;
  }
  final total = score.length;
  var sumAll = 0.0;
  for (var i = 0; i < 256; i++) {
    sumAll += i * hist[i];
  }
  var wB = 0, sumB = 0.0, best = -1.0, t = 128;
  for (var i = 0; i < 256; i++) {
    wB += hist[i];
    if (wB == 0) continue;
    final wF = total - wB;
    if (wF == 0) break;
    sumB += i * hist[i];
    final mB = sumB / wB;
    final mF = (sumAll - sumB) / wF;
    final v = wB * wF * (mB - mF) * (mB - mF);
    if (v > best) {
      best = v;
      t = i;
    }
  }
  var mask = Uint8List(sw * sh);
  for (var i = 0; i < total; i++) {
    mask[i] = score[i] > t ? 1 : 0;
  }
  mask = _morph(_morph(mask, sw, sh, erode: true), sw, sh, erode: false);

  // أكبر منطقة متصلة.
  final labels = Int32List(sw * sh);
  var cur = 0, bestLabel = 0, bestCount = 0;
  final stack = <int>[];
  for (var i = 0; i < total; i++) {
    if (mask[i] == 0 || labels[i] != 0) continue;
    cur++;
    labels[i] = cur;
    stack.add(i);
    var count = 0;
    while (stack.isNotEmpty) {
      final p = stack.removeLast();
      count++;
      final px = p % sw;
      final py = p ~/ sw;
      void visit(int q) {
        if (mask[q] == 1 && labels[q] == 0) {
          labels[q] = cur;
          stack.add(q);
        }
      }

      if (px > 0) visit(p - 1);
      if (px < sw - 1) visit(p + 1);
      if (py > 0) visit(p - sw);
      if (py < sh - 1) visit(p + sw);
    }
    if (count > bestCount) {
      bestCount = count;
      bestLabel = cur;
    }
  }
  if (bestCount < 0.12 * total) return null;

  // نقاط الحافة ثم الغلاف المحدب.
  final pts = <math.Point<int>>[];
  bool inC(int x, int y) =>
      x >= 0 && y >= 0 && x < sw && y < sh && labels[y * sw + x] == bestLabel;
  for (var y = 0; y < sh; y++) {
    for (var x = 0; x < sw; x++) {
      if (!inC(x, y)) continue;
      if (!inC(x - 1, y) || !inC(x + 1, y) || !inC(x, y - 1) || !inC(x, y + 1)) {
        pts.add(math.Point(x, y));
      }
    }
  }
  final hull = _convexHull(pts).map((p) => Pt(p.x + 0.5, p.y + 0.5)).toList();
  if (hull.length < 4) return null;

  // تبسيط الغلاف ثم اختيار أكبر رباعي.
  while (hull.length > 16) {
    var minI = 0;
    var minA = double.infinity;
    for (var i = 0; i < hull.length; i++) {
      final a = _triArea(hull[(i - 1 + hull.length) % hull.length], hull[i],
          hull[(i + 1) % hull.length]);
      if (a < minA) {
        minA = a;
        minI = i;
      }
    }
    hull.removeAt(minI);
  }
  List<Pt>? bestQ;
  var bestA = -1.0;
  final n = hull.length;
  for (var a = 0; a < n; a++) {
    for (var b = a + 1; b < n; b++) {
      for (var c = b + 1; c < n; c++) {
        for (var d = c + 1; d < n; d++) {
          final q = [hull[a], hull[b], hull[c], hull[d]];
          final ar = _quadArea(q);
          if (ar > bestA) {
            bestA = ar;
            bestQ = q;
          }
        }
      }
    }
  }
  if (bestQ == null || bestA < 0.12 * total) return null;
  final inv = 1 / s;
  return orderCorners(bestQ).map((p) => p * inv).toList();
}

double _triArea(Pt a, Pt b, Pt c) =>
    ((b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)).abs() / 2;

List<math.Point<int>> _convexHull(List<math.Point<int>> input) {
  final pts = List<math.Point<int>>.of(input)
    ..sort((a, b) => a.x != b.x ? a.x.compareTo(b.x) : a.y.compareTo(b.y));
  if (pts.length < 3) return pts;
  int cross(math.Point<int> o, math.Point<int> a, math.Point<int> b) =>
      (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x);
  final lower = <math.Point<int>>[];
  for (final p in pts) {
    while (lower.length >= 2 && cross(lower[lower.length - 2], lower.last, p) <= 0) {
      lower.removeLast();
    }
    lower.add(p);
  }
  final upper = <math.Point<int>>[];
  for (final p in pts.reversed) {
    while (upper.length >= 2 && cross(upper[upper.length - 2], upper.last, p) <= 0) {
      upper.removeLast();
    }
    upper.add(p);
  }
  return [...lower.sublist(0, lower.length - 1), ...upper.sublist(0, upper.length - 1)];
}

Float64List _boxBlur(Float64List src, int w, int h) {
  final out = Float64List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var s = 0.0;
      for (var dy = -1; dy <= 1; dy++) {
        final yy = (y + dy).clamp(0, h - 1);
        for (var dx = -1; dx <= 1; dx++) {
          final xx = (x + dx).clamp(0, w - 1);
          s += src[yy * w + xx];
        }
      }
      out[y * w + x] = s / 9;
    }
  }
  return out;
}

Uint8List _morph(Uint8List m, int w, int h, {required bool erode}) {
  final out = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var v = erode ? 1 : 0;
      for (var dy = -1; dy <= 1 && (erode ? v == 1 : v == 0); dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          final xx = x + dx;
          final yy = y + dy;
          final inside = xx >= 0 && yy >= 0 && xx < w && yy < h;
          final s = inside ? m[yy * w + xx] : 0;
          if (erode && s == 0) {
            v = 0;
            break;
          }
          if (!erode && s == 1) {
            v = 1;
            break;
          }
        }
      }
      out[y * w + x] = v;
    }
  }
  return out;
}

/// حجم الناتج المناسب للرباعي (يحافظ على النسبة، بحد أقصى [maxSide]).
({int w, int h}) outputSizeFor(List<Pt> q, {int maxSide = 2400}) {
  final wTop = q[0].dist(q[1]);
  final wBottom = q[3].dist(q[2]);
  final hLeft = q[0].dist(q[3]);
  final hRight = q[1].dist(q[2]);
  var w = math.max(wTop, wBottom);
  var h = math.max(hLeft, hRight);
  final k = maxSide / math.max(w, h);
  w *= k;
  h *= k;
  return (w: math.max(1, w.round()), h: math.max(1, h.round()));
}

/// يحل مصفوفة التحويل المنظوري: من الناتج (u,v) إلى المصدر (x,y).
List<double> _homography(List<Pt> dst, List<Pt> src) {
  final a = List.generate(8, (_) => List<double>.filled(9, 0));
  for (var i = 0; i < 4; i++) {
    final x = dst[i].x, y = dst[i].y, u = src[i].x, v = src[i].y;
    a[2 * i]..setAll(0, [x, y, 1, 0, 0, 0, -u * x, -u * y, u]);
    a[2 * i + 1]..setAll(0, [0, 0, 0, x, y, 1, -v * x, -v * y, v]);
  }
  for (var c = 0; c < 8; c++) {
    var p = c;
    for (var r = c + 1; r < 8; r++) {
      if (a[r][c].abs() > a[p][c].abs()) p = r;
    }
    final tmp = a[c];
    a[c] = a[p];
    a[p] = tmp;
    final d = a[c][c];
    if (d.abs() < 1e-12) throw StateError('زوايا غير صالحة');
    for (var k = c; k < 9; k++) {
      a[c][k] /= d;
    }
    for (var r = 0; r < 8; r++) {
      if (r == c) continue;
      final f = a[r][c];
      if (f == 0) continue;
      for (var k = c; k < 9; k++) {
        a[r][k] -= f * a[c][k];
      }
    }
  }
  return [for (var i = 0; i < 8; i++) a[i][8]];
}

/// تصحيح المنظور: يقص الرباعي [quad] ويحوله لمستطيل [ow]×[oh].
Uint8List warpPerspective(Uint8List src, int sw, int sh, List<Pt> quad, int ow, int oh) {
  final hm = _homography(
    [Pt(0, 0), Pt(ow.toDouble(), 0), Pt(ow.toDouble(), oh.toDouble()), Pt(0, oh.toDouble())],
    quad,
  );
  final out = Uint8List(ow * oh * 4);
  final maxX = sw - 1.001;
  final maxY = sh - 1.001;
  var o = 0;
  for (var v = 0; v < oh; v++) {
    final vc = v + 0.5;
    for (var u = 0; u < ow; u++) {
      final uc = u + 0.5;
      final d = hm[6] * uc + hm[7] * vc + 1;
      var x = (hm[0] * uc + hm[1] * vc + hm[2]) / d - 0.5;
      var y = (hm[3] * uc + hm[4] * vc + hm[5]) / d - 0.5;
      if (x < 0) x = 0;
      if (y < 0) y = 0;
      if (x > maxX) x = maxX;
      if (y > maxY) y = maxY;
      final x0 = x.toInt();
      final y0 = y.toInt();
      final fx = x - x0;
      final fy = y - y0;
      final i00 = (y0 * sw + x0) * 4;
      final i01 = i00 + 4;
      final i10 = i00 + sw * 4;
      final i11 = i10 + 4;
      final w00 = (1 - fx) * (1 - fy);
      final w01 = fx * (1 - fy);
      final w10 = (1 - fx) * fy;
      final w11 = fx * fy;
      for (var c = 0; c < 3; c++) {
        out[o + c] = (src[i00 + c] * w00 + src[i01 + c] * w01 + src[i10 + c] * w10 + src[i11 + c] * w11)
            .round();
      }
      out[o + 3] = 255;
      o += 4;
    }
  }
  return out;
}

/// تدوير 90 درجة باتجاه عقارب الساعة.
({Uint8List data, int w, int h}) rotate90(Uint8List src, int w, int h) {
  final out = Uint8List(w * h * 4);
  final nw = h;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final si = (y * w + x) * 4;
      final nx = h - 1 - y;
      final ny = x;
      final di = (ny * nw + nx) * 4;
      out[di] = src[si];
      out[di + 1] = src[si + 1];
      out[di + 2] = src[si + 2];
      out[di + 3] = src[si + 3];
    }
  }
  return (data: out, w: h, h: w);
}

/// تقدير لون خلفية الورقة (لإزالة الظل وتبييض الورق).
Float64List _background(Uint8List rgba, int w, int h) {
  final b = math.max(8, math.min(w, h) ~/ 40);
  final bw = (w + b - 1) ~/ b;
  final bh = (h + b - 1) ~/ b;
  var small = Float64List(bw * bh);
  for (var by = 0; by < bh; by++) {
    for (var bx = 0; bx < bw; bx++) {
      var mx = 0.0;
      final yEnd = math.min(h, (by + 1) * b);
      final xEnd = math.min(w, (bx + 1) * b);
      for (var y = by * b; y < yEnd; y += 2) {
        for (var x = bx * b; x < xEnd; x += 2) {
          final i = (y * w + x) * 4;
          final l = 0.299 * rgba[i] + 0.587 * rgba[i + 1] + 0.114 * rgba[i + 2];
          if (l > mx) mx = l;
        }
      }
      small[by * bw + bx] = mx;
    }
  }
  for (var k = 0; k < 3; k++) {
    small = _boxBlur(small, bw, bh);
  }
  final out = Float64List(w * h);
  for (var y = 0; y < h; y++) {
    var sy = (y + 0.5) / b - 0.5;
    if (sy < 0) sy = 0;
    if (sy > bh - 1.001) sy = bh - 1.001;
    final y0 = sy.toInt();
    final fy = sy - y0;
    final y1 = math.min(y0 + 1, bh - 1);
    for (var x = 0; x < w; x++) {
      var sx = (x + 0.5) / b - 0.5;
      if (sx < 0) sx = 0;
      if (sx > bw - 1.001) sx = bw - 1.001;
      final x0 = sx.toInt();
      final fx = sx - x0;
      final x1 = math.min(x0 + 1, bw - 1);
      final v = small[y0 * bw + x0] * (1 - fx) * (1 - fy) +
          small[y0 * bw + x1] * fx * (1 - fy) +
          small[y1 * bw + x0] * (1 - fx) * fy +
          small[y1 * bw + x1] * fx * fy;
      out[y * w + x] = math.max(24, v);
    }
  }
  return out;
}

int _c(double v) => v < 0 ? 0 : (v > 255 ? 255 : v.round());

double _curve(double v) => (v - 30) * 255 / 205;

/// تطبيق الفلتر + الإضاءة [brightness] (−100..100) والتباين [contrast] (0.5..1.8).
Uint8List applyFilter(Uint8List rgba, int w, int h, ScanFilter filter,
    {double brightness = 0, double contrast = 1}) {
  final out = Uint8List(rgba.length);
  final bg = filter == ScanFilter.original ? null : _background(rgba, w, h);
  for (var p = 0, i = 0; p < w * h; p++, i += 4) {
    var r = rgba[i].toDouble();
    var g = rgba[i + 1].toDouble();
    var b = rgba[i + 2].toDouble();
    if (bg != null) {
      final k = 245 / bg[p];
      final nr = math.min(255.0, r * k);
      final ng = math.min(255.0, g * k);
      final nb = math.min(255.0, b * k);
      final yn = 0.299 * nr + 0.587 * ng + 0.114 * nb;
      switch (filter) {
        case ScanFilter.original:
          break;
        case ScanFilter.enhanced:
          final cr = _curve(nr), cg = _curve(ng), cb = _curve(nb);
          final m = (cr + cg + cb) / 3;
          r = m + (cr - m) * 1.25;
          g = m + (cg - m) * 1.25;
          b = m + (cb - m) * 1.25;
        case ScanFilter.gray:
          r = g = b = _curve(yn);
        case ScanFilter.bw:
          r = g = b = (yn - 142) * 255 / 56;
        case ScanFilter.bwColorInk:
          final mx = math.max(nr, math.max(ng, nb));
          final mn = math.min(nr, math.min(ng, nb));
          final sat = (mx - mn) / math.max(mx, 1);
          if (sat > 0.3 && (mx - mn) > 45 && mn < 200) {
            final cr = _curve(nr), cg = _curve(ng), cb = _curve(nb);
            final m = (cr + cg + cb) / 3;
            r = m + (cr - m) * 1.4;
            g = m + (cg - m) * 1.4;
            b = m + (cb - m) * 1.4;
          } else {
            r = g = b = (yn - 142) * 255 / 56;
          }
        case ScanFilter.inkSaver:
          final v = _curve(yn).clamp(0.0, 255.0);
          r = g = b = v > 200 ? 255 : 255 - (255 - v) * 0.55;
      }
    }
    if (brightness != 0 || contrast != 1) {
      r = (r.clamp(0, 255) - 128) * contrast + 128 + brightness;
      g = (g.clamp(0, 255) - 128) * contrast + 128 + brightness;
      b = (b.clamp(0, 255) - 128) * contrast + 128 + brightness;
    }
    out[i] = _c(r);
    out[i + 1] = _c(g);
    out[i + 2] = _c(b);
    out[i + 3] = 255;
  }
  return out;
}

/// تصغير سريع (للمعاينات) بأخذ أقرب بكسل.
({Uint8List data, int w, int h}) downscale(Uint8List src, int w, int h, int maxSide) {
  final k = maxSide / math.max(w, h);
  if (k >= 1) return (data: src, w: w, h: h);
  final nw = math.max(1, (w * k).round());
  final nh = math.max(1, (h * k).round());
  final out = Uint8List(nw * nh * 4);
  for (var y = 0; y < nh; y++) {
    final sy = math.min(h - 1, (y / k).floor());
    for (var x = 0; x < nw; x++) {
      final sx = math.min(w - 1, (x / k).floor());
      final si = (sy * w + sx) * 4;
      final di = (y * nw + x) * 4;
      out[di] = src[si];
      out[di + 1] = src[si + 1];
      out[di + 2] = src[si + 2];
      out[di + 3] = 255;
    }
  }
  return (data: out, w: nw, h: nh);
}
