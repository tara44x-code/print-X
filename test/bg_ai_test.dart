import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:print_x/services/bg_ai.dart';

void main() {
  test('preprocess normalizes like rembg in CHW order', () {
    const n = BgAi.size * BgAi.size;
    final rgba = Uint8List(n * 4);
    for (var p = 0; p < n; p++) {
      rgba.setAll(p * 4, [255, 128, 0, 255]);
    }
    final t = preprocess(rgba);
    expect(t.length, 3 * n);
    expect(t[0], closeTo((1.0 - 0.485) / 0.229, 1e-4)); // R
    expect(t[n], closeTo((128 / 255 - 0.456) / 0.224, 1e-4)); // G
    expect(t[2 * n], closeTo((0 - 0.406) / 0.225, 1e-4)); // B
  });

  test('flatten nested model output', () {
    final f = flattenOutput([
      [
        [
          [0.1, 0.2],
          [0.3, 0.4],
        ]
      ]
    ]);
    expect(f.length, 4);
    expect(f[3], closeTo(0.4, 1e-6));
  });

  test('postprocess scales mask to image size with min-max', () {
    final pred = Float32List.fromList([0, 1, 0, 1]); // 2×2: يسار فارغ، يمين شخص
    final m = postprocess((pred: pred, w: 8, h: 6));
    expect(m.length, 48);
    expect(m[0], 0);
    expect(m[7], 255);
  });
}
