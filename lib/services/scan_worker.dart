import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'scan_engine.dart';

typedef ScanImage = ({Uint8List data, int w, int h});

/// تشغيل عمليات الماسح الثقيلة في Isolate حتى ما تعلگ الواجهة.
class ScanWorker {
  static Future<List<Pt>?> detect(ScanImage im) => compute(_detect, im);

  static Future<ScanImage> warp(ScanImage im, List<Pt> quad, int ow, int oh) =>
      compute(_warp, (im: im, quad: quad, ow: ow, oh: oh));

  static Future<ScanImage> filter(ScanImage im, ScanFilter f,
          {double brightness = 0, double contrast = 1}) =>
      compute(_filter, (im: im, f: f, b: brightness, c: contrast));

  /// صور مصغرة لكل الفلاتر دفعة وحدة.
  static Future<List<ScanImage>> previews(ScanImage im, int maxSide) =>
      compute(_previews, (im: im, maxSide: maxSide));

  static Future<ScanImage> rotate(ScanImage im) => compute(_rotate, im);
}

List<Pt>? _detect(ScanImage im) => detectDocument(im.data, im.w, im.h);

ScanImage _warp(({ScanImage im, List<Pt> quad, int ow, int oh}) a) => (
      data: warpPerspective(a.im.data, a.im.w, a.im.h, a.quad, a.ow, a.oh),
      w: a.ow,
      h: a.oh,
    );

ScanImage _filter(({ScanImage im, ScanFilter f, double b, double c}) a) => (
      data: applyFilter(a.im.data, a.im.w, a.im.h, a.f, brightness: a.b, contrast: a.c),
      w: a.im.w,
      h: a.im.h,
    );

List<ScanImage> _previews(({ScanImage im, int maxSide}) a) {
  final small = downscale(a.im.data, a.im.w, a.im.h, a.maxSide);
  return [
    for (final f in ScanFilter.values)
      (data: applyFilter(small.data, small.w, small.h, f), w: small.w, h: small.h),
  ];
}

ScanImage _rotate(ScanImage im) => rotate90(im.data, im.w, im.h);
