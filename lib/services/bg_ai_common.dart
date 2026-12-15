import 'dart:math' as math;
import 'dart:typed_data';

/// حجم إدخال النموذج.
const bgAiSize = 320;

/// تطبيع الصورة مثل rembg: قسمة على أعلى قيمة، ثم mean/std لكل قناة، ترتيب CHW.
Float32List preprocess(Uint8List rgba) {
  const n = bgAiSize * bgAiSize;
  var mx = 1;
  for (var i = 0; i < rgba.length; i += 4) {
    mx = math.max(mx, math.max(rgba[i], math.max(rgba[i + 1], rgba[i + 2])));
  }
  const mean = [0.485, 0.456, 0.406];
  const std = [0.229, 0.224, 0.225];
  final out = Float32List(3 * n);
  for (var p = 0; p < n; p++) {
    for (var c = 0; c < 3; c++) {
      out[c * n + p] = (rgba[p * 4 + c] / mx - mean[c]) / std[c];
    }
  }
  return out;
}

/// يحول ناتج النموذج المتداخل [1][1][H][W] إلى قائمة مسطحة.
Float32List flattenOutput(Object? v) {
  final out = <double>[];
  void walk(Object? x) {
    if (x is num) {
      out.add(x.toDouble());
    } else if (x is List) {
      for (final e in x) {
        walk(e);
      }
    }
  }

  walk(v);
  return Float32List.fromList(out);
}

/// تطبيع min-max ثم تكبير ثنائي الخطية لحجم الصورة الأصلية.
Uint8List postprocess(({Float32List pred, int w, int h}) a) {
  final n = a.pred.length;
  final side = math.sqrt(n).round();
  var mn = double.infinity, mx = -double.infinity;
  for (final v in a.pred) {
    if (v < mn) mn = v;
    if (v > mx) mx = v;
  }
  final range = math.max(1e-6, mx - mn);
  final out = Uint8List(a.w * a.h);
  for (var y = 0; y < a.h; y++) {
    final sy = ((y + 0.5) * side / a.h - 0.5).clamp(0.0, side - 1.0);
    final y0 = sy.floor();
    final y1 = math.min(y0 + 1, side - 1);
    final fy = sy - y0;
    for (var x = 0; x < a.w; x++) {
      final sx = ((x + 0.5) * side / a.w - 0.5).clamp(0.0, side - 1.0);
      final x0 = sx.floor();
      final x1 = math.min(x0 + 1, side - 1);
      final fx = sx - x0;
      final v = a.pred[y0 * side + x0] * (1 - fx) * (1 - fy) +
          a.pred[y0 * side + x1] * fx * (1 - fy) +
          a.pred[y1 * side + x0] * (1 - fx) * fy +
          a.pred[y1 * side + x1] * fx * fy;
      out[y * a.w + x] = (((v - mn) / range) * 255).round().clamp(0, 255);
    }
  }
  return out;
}
