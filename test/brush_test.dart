import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:print_x/models/studio.dart';

void main() {
  const w = 100, h = 60;
  Uint8List full() => Uint8List(w * h)..fillRange(0, w * h, 255);

  test('erase stroke clears along the line with soft edges', () {
    final m = bakeStrokes((
      mask: full(),
      w: w,
      h: h,
      strokes: [(false, 8.0, [10.0, 30.0, 90.0, 30.0])],
    ));
    expect(m[30 * w + 50], 0); // وسط الخط انمسح
    expect(m[30 * w + 10], 0);
    expect(m[5 * w + 50], 255); // بعيد عن الخط باقي
    final edge = m[37 * w + 50];
    expect(edge, inExclusiveRange(0, 255)); // الحافة ناعمة
  });

  test('restore brings back an erased area', () {
    final empty = Uint8List(w * h);
    final m = bakeStrokes((
      mask: empty,
      w: w,
      h: h,
      strokes: [(true, 10.0, [50.0, 30.0])],
    ));
    expect(m[30 * w + 50], 255);
    expect(m[30 * w + 90], 0);
  });

  test('strokes apply in order: erase then restore part of it', () {
    final m = bakeStrokes((
      mask: full(),
      w: w,
      h: h,
      strokes: [
        (false, 10.0, [10.0, 30.0, 90.0, 30.0]),
        (true, 6.0, [50.0, 30.0]),
      ],
    ));
    expect(m[30 * w + 20], 0);
    expect(m[30 * w + 50], 255);
  });
}
