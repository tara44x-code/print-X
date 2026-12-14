import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:onnxruntime/onnxruntime.dart';

import 'sources.dart';

/// حذف الخلفية بنموذج ذكاء اصطناعي داخل التطبيق (بدون إنترنت).
/// النموذج: silueta (من مشروع rembg) مصغّر int8.
class BgAi {
  static const _asset = 'assets/models/bg.onnx';
  static const size = 320;
  static OrtSession? _session;

  static Future<OrtSession> _load() async {
    final s = _session;
    if (s != null) return s;
    OrtEnv.instance.init();
    final raw = await rootBundle.load(_asset);
    final opts = OrtSessionOptions();
    final session = OrtSession.fromBuffer(raw.buffer.asUint8List(), opts);
    _session = session;
    return session;
  }

  /// يرجع قناع شفافية (0..255) بحجم الصورة، أو يرمي خطأ.
  static Future<Uint8List> mask(ui.Image image) async {
    final session = await _load();
    // تصغير الصورة إلى 320×320 (بدون الحفاظ على النسبة، مثل التدريب).
    final small = await renderImage(image, outW: size, outH: size);
    final bd = await small.toByteData(format: ui.ImageByteFormat.rawRgba);
    small.dispose();
    final input = preprocess(bd!.buffer.asUint8List());
    final tensor = OrtValueTensor.createTensorWithDataList(input, [1, 3, size, size]);
    final runOpts = OrtRunOptions();
    final List<OrtValue?>? outputs = await session.runAsync(runOpts, {'input.1': tensor});
    tensor.release();
    runOpts.release();
    if (outputs == null || outputs.isEmpty || outputs.first == null) {
      throw StateError('النموذج ما رجع نتيجة');
    }
    final value = outputs.first!.value;
    for (final o in outputs) {
      o?.release();
    }
    final flat = flattenOutput(value);
    return compute(postprocess, (pred: flat, w: image.width, h: image.height));
  }
}

/// تطبيع الصورة مثل rembg: قسمة على أعلى قيمة، ثم mean/std لكل قناة، ترتيب CHW.
Float32List preprocess(Uint8List rgba) {
  const n = BgAi.size * BgAi.size;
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
