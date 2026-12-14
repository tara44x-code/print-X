import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_selfie_segmentation/google_mlkit_selfie_segmentation.dart';
import 'package:path_provider/path_provider.dart';

/// حذف خلفية الصورة الشخصية بـ ML Kit (على الجهاز، بدون إنترنت).
class BgRemover {
  static bool get supported => Platform.isAndroid || Platform.isIOS;

  /// يرجع قناع شفافية (0..255) بحجم [w]×[h]، أو null إذا فشل.
  static Future<Uint8List?> mask(Uint8List jpeg, int w, int h) async {
    if (!supported) return null;
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/printx_segment.jpg');
    await file.writeAsBytes(jpeg, flush: true);
    final segmenter = SelfieSegmenter(mode: SegmenterMode.single);
    try {
      final m = await segmenter.processImage(InputImage.fromFilePath(file.path));
      if (m == null || m.confidences.isEmpty) return null;
      return await compute(_toAlpha, (
        conf: Float32List.fromList(m.confidences),
        mw: m.width,
        mh: m.height,
        w: w,
        h: h,
      ));
    } catch (e) {
      debugPrint('segmentation failed: $e');
      return null;
    } finally {
      await segmenter.close();
    }
  }
}

/// تحويل الثقة إلى شفافية ناعمة الحواف وبحجم الصورة.
Uint8List _toAlpha(({Float32List conf, int mw, int mh, int w, int h}) a) {
  // تنعيم خفيف للقناع (3×3) لحواف أنعم.
  final src = a.conf;
  final sm = Float32List(a.mw * a.mh);
  for (var y = 0; y < a.mh; y++) {
    for (var x = 0; x < a.mw; x++) {
      var s = 0.0;
      var n = 0;
      for (var dy = -1; dy <= 1; dy++) {
        final yy = y + dy;
        if (yy < 0 || yy >= a.mh) continue;
        for (var dx = -1; dx <= 1; dx++) {
          final xx = x + dx;
          if (xx < 0 || xx >= a.mw) continue;
          s += src[yy * a.mw + xx];
          n++;
        }
      }
      sm[y * a.mw + x] = s / n;
    }
  }
  final out = Uint8List(a.w * a.h);
  for (var y = 0; y < a.h; y++) {
    final sy = ((y + 0.5) * a.mh / a.h - 0.5).clamp(0.0, a.mh - 1.0);
    final y0 = sy.floor();
    final y1 = (y0 + 1).clamp(0, a.mh - 1);
    final fy = sy - y0;
    for (var x = 0; x < a.w; x++) {
      final sx = ((x + 0.5) * a.mw / a.w - 0.5).clamp(0.0, a.mw - 1.0);
      final x0 = sx.floor();
      final x1 = (x0 + 1).clamp(0, a.mw - 1);
      final fx = sx - x0;
      final v = sm[y0 * a.mw + x0] * (1 - fx) * (1 - fy) +
          sm[y0 * a.mw + x1] * fx * (1 - fy) +
          sm[y1 * a.mw + x0] * (1 - fx) * fy +
          sm[y1 * a.mw + x1] * fx * fy;
      // smoothstep بين 0.35 و 0.65
      var t = ((v - 0.35) / 0.3).clamp(0.0, 1.0);
      t = t * t * (3 - 2 * t);
      out[y * a.w + x] = (t * 255).round();
    }
  }
  return out;
}
