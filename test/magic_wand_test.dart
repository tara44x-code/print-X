import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:print_x/services/magic_wand.dart';

/// صورة شخصية صناعية: حايط رمادي متدرج مع ضوضاء، ورأس وأكتاف.
({Uint8List rgba, int w, int h}) portrait() {
  const w = 240, h = 320;
  final rnd = math.Random(3);
  final px = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = (y * w + x) * 4;
      // حايط: رمادي فاتح يغمق تدريجياً لليمين
      var r = 205 - x * 0.12, g = 208 - x * 0.12, b = 212 - x * 0.12;
      final head = math.pow((x - 120) / 52, 2) + math.pow((y - 120) / 66, 2) <= 1;
      final hair = math.pow((x - 120) / 56, 2) + math.pow((y - 92) / 50, 2) <= 1 && y < 100;
      final body = y > 200 && math.pow((x - 120) / 115, 2) + math.pow((y - 330) / 140, 2) <= 1;
      if (body) {
        r = 30; g = 40; b = 70; // قميص غامق
      } else if (hair) {
        r = 40; g = 30; b = 25;
      } else if (head) {
        r = 214; g = 170; b = 140; // بشرة
      }
      final n = rnd.nextInt(9) - 4;
      px[i] = (r + n).clamp(0, 255).toInt();
      px[i + 1] = (g + n).clamp(0, 255).toInt();
      px[i + 2] = (b + n).clamp(0, 255).toInt();
      px[i + 3] = 255;
    }
  }
  return (rgba: px, w: w, h: h);
}

Uint8List full(int n) => Uint8List(n)..fillRange(0, n, 255);

void main() {
  test('tap on the wall removes the wall but keeps the person', () {
    final im = portrait();
    final m = floodErase(im.rgba, im.w, im.h, full(im.w * im.h), [(10, 10)], 32);
    int at(int x, int y) => m[y * im.w + x];
    expect(at(10, 10), 0); // حايط
    expect(at(230, 60), 0); // الحايط الأغمق باليمين
    expect(at(20, 180), 0);
    expect(at(120, 130), 255); // الوجه
    expect(at(120, 70), 255); // الشعر
    expect(at(120, 300), 255); // القميص
  });

  test('auto erase removes background from edges', () {
    final im = portrait();
    final m = autoErase(im.rgba, im.w, im.h, full(im.w * im.h), 32);
    final removed = m.where((v) => v == 0).length / m.length;
    expect(removed, greaterThan(0.4));
    expect(m[130 * im.w + 120], 255);
    expect(m[300 * im.w + 120], 255);
    expect(m[5 * im.w + 5], 0);
  });

  test('low tolerance stops at the face edge, erasing accumulates', () {
    final im = portrait();
    var m = floodErase(im.rgba, im.w, im.h, full(im.w * im.h), [(120, 130)], 20);
    // الضغط على الوجه يحذف الوجه بس، مو الحايط
    expect(m[130 * im.w + 120], 0);
    expect(m[10 * im.w + 10], 255);
    m = floodErase(im.rgba, im.w, im.h, m, [(10, 10)], 32);
    expect(m[10 * im.w + 10], 0);
    expect(m[130 * im.w + 120], 0);
  });

  test('feather keeps size and softens edges', () {
    final mask = Uint8List(9)..setAll(0, [0, 0, 0, 0, 255, 255, 0, 255, 255]);
    final f = featherMask(mask, 3, 3);
    expect(f.length, 9);
    expect(f[4], inExclusiveRange(0, 255));
  });
}
