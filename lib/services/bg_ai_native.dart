import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:onnxruntime/onnxruntime.dart';

import 'bg_ai_common.dart';
import 'sources.dart';

/// حذف الخلفية بنموذج ذكاء اصطناعي داخل التطبيق (بدون إنترنت).
/// النموذج: silueta (من مشروع rembg) مصغّر int8.
class BgAi {
  static bool get supported => true;
  static const _asset = 'assets/models/bg.onnx';
  static const size = bgAiSize;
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

