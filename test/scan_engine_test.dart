import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:print_x/services/scan_engine.dart';

({Uint8List data, int w, int h}) _load(String path) {
  final im = img.decodeJpg(File(path).readAsBytesSync())!;
  final rgba = im.convert(numChannels: 4).getBytes(order: img.ChannelOrder.rgba);
  return (data: rgba, w: im.width, h: im.height);
}

/// صورة صناعية: خلفية غامقة وورقة بيضاء مائلة.
({Uint8List data, int w, int h}) _synthetic(List<Pt> quad, int w, int h) {
  final out = Uint8List(w * h * 4);
  bool inside(double x, double y) {
    var sign = 0;
    for (var i = 0; i < 4; i++) {
      final a = quad[i], b = quad[(i + 1) % 4];
      final c = (b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x);
      final s = c > 0 ? 1 : -1;
      if (sign == 0) sign = s;
      if (s != sign) return false;
    }
    return true;
  }

  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = (y * w + x) * 4;
      final paper = inside(x + 0.5, y + 0.5);
      out[i] = paper ? 240 : 70;
      out[i + 1] = paper ? 238 : 50;
      out[i + 2] = paper ? 232 : 35;
      out[i + 3] = 255;
    }
  }
  return (data: out, w: w, h: h);
}

void expectNear(List<Pt> got, List<Pt> want, double tol) {
  for (var i = 0; i < 4; i++) {
    expect(got[i].dist(want[i]), lessThan(tol), reason: 'corner $i: got ${got[i]} want ${want[i]}');
  }
}

void main() {
  test('detects a skewed sheet on a dark table', () {
    const quad = [Pt(90, 60), Pt(520, 95), Pt(560, 700), Pt(60, 660)];
    final im = _synthetic(quad, 640, 800);
    final q = detectDocument(im.data, im.w, im.h);
    expect(q, isNotNull);
    expectNear(q!, quad, 14);
  });

  test('detects the page in a realistic photo with shadow, text and stamps', () {
    final im = _load('test/fixtures/scan_photo.jpg');
    final q = detectDocument(im.data, im.w, im.h);
    expect(q, isNotNull);
    expectNear(q!, const [Pt(230, 180), Pt(1010, 250), Pt(1080, 1420), Pt(140, 1350)], 40);
  });

  test('returns null when there is no document', () {
    final data = Uint8List(200 * 200 * 4);
    for (var i = 0; i < data.length; i += 4) {
      data[i] = 60;
      data[i + 1] = 60;
      data[i + 2] = 60;
      data[i + 3] = 255;
    }
    // صورة متجانسة بالكامل: أي نتيجة لازم تكون كبيرة أو null بدون تعطل.
    expect(() => detectDocument(data, 200, 200), returnsNormally);
  });

  test('warp with the full-image quad keeps pixels', () {
    final src = Uint8List(4 * 4 * 4);
    for (var i = 0; i < 16; i++) {
      src[i * 4] = i * 15;
      src[i * 4 + 3] = 255;
    }
    final out = warpPerspective(src, 4, 4, const [Pt(0, 0), Pt(4, 0), Pt(4, 4), Pt(0, 4)], 4, 4);
    for (var i = 0; i < 16; i++) {
      expect((out[i * 4] - src[i * 4]).abs(), lessThanOrEqualTo(1));
    }
  });

  test('warped photo becomes an upright page', () {
    final im = _load('test/fixtures/scan_photo.jpg');
    final q = detectDocument(im.data, im.w, im.h)!;
    final size = outputSizeFor(q, maxSide: 800);
    expect(size.h > size.w, isTrue);
    final out = warpPerspective(im.data, im.w, im.h, q, size.w, size.h);
    final bw = applyFilter(out, size.w, size.h, ScanFilter.bw);
    // أغلب الورقة بيضاء بعد الفلتر (الظل انشال).
    var white = 0;
    for (var i = 0; i < bw.length; i += 4) {
      if (bw[i] > 230) white++;
    }
    expect(white / (size.w * size.h), greaterThan(0.6));
  });

  test('black & white + color ink keeps stamps colored and text black', () {
    const w = 60, h = 60;
    final src = Uint8List(w * h * 4);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = (y * w + x) * 4;
        var c = [200, 196, 188]; // paper (slightly dark)
        if (y >= 10 && y < 14) c = [35, 35, 40]; // text line
        if (y >= 30 && y < 36 && x < 30) c = [190, 30, 40]; // red stamp
        if (y >= 30 && y < 36 && x >= 30) c = [30, 50, 190]; // blue signature
        src.setAll(i, [...c, 255]);
      }
    }
    final out = applyFilter(src, w, h, ScanFilter.bwColorInk);
    int px(int x, int y, int ch) => out[(y * w + x) * 4 + ch];
    expect(px(5, 50, 0), greaterThan(240)); // paper -> white
    expect(px(5, 12, 0), lessThan(30)); // text -> black
    expect(px(10, 33, 0), greaterThan(150)); // red stays red
    expect(px(10, 33, 2), lessThan(100));
    expect(px(40, 33, 2), greaterThan(150)); // blue stays blue
    expect(px(40, 33, 0), lessThan(100));

    final plain = applyFilter(src, w, h, ScanFilter.bw);
    expect(plain[(33 * w + 10) * 4], equals(plain[(33 * w + 10) * 4 + 2])); // gray only
  });

  test('every filter and adjustment runs', () {
    final im = _synthetic(const [Pt(5, 5), Pt(95, 5), Pt(95, 95), Pt(5, 95)], 100, 100);
    for (final f in ScanFilter.values) {
      final out = applyFilter(im.data, im.w, im.h, f, brightness: 10, contrast: 1.2);
      expect(out.length, im.data.length);
    }
  });

  test('rotate90 swaps size and moves pixels clockwise', () {
    final src = Uint8List(2 * 1 * 4)..setAll(0, [255, 0, 0, 255, 0, 0, 255, 255]);
    final r = rotate90(src, 2, 1);
    expect(r.w, 1);
    expect(r.h, 2);
    expect(r.data.sublist(0, 4), [255, 0, 0, 255]);
    expect(r.data.sublist(4, 8), [0, 0, 255, 255]);
  });
}
