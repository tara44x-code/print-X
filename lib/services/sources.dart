import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:printing/printing.dart';

import 'layout_engine.dart';

enum SourceKind { image, pdfPage, prepared }

/// صفحة واحدة قابلة للطباعة: صورة، أو صفحة من PDF، أو صورة مجهزة (مقصوصة).
class PageSource {
  PageSource({
    required this.fileName,
    required this.kind,
    required this.bytes,
    required this.info,
    this.pdfPage = 0,
    this.pdfPageCount = 1,
    this.thumb,
  });

  final String fileName;
  final SourceKind kind;

  /// بايتات الملف الأصلي (مشتركة بين صفحات نفس الـ PDF)، أو JPEG للمجهزة.
  final Uint8List bytes;
  final SourceInfo info;
  final int pdfPage;
  final int pdfPageCount;
  Uint8List? thumb;

  String get label =>
      kind == SourceKind.pdfPage ? '$fileName • ص${pdfPage + 1}' : fileName;
}

bool isPdfBytes(Uint8List b) =>
    b.length > 4 && b[0] == 0x25 && b[1] == 0x50 && b[2] == 0x44 && b[3] == 0x46;

const imageExtensions = ['jpg', 'jpeg', 'png', 'webp', 'bmp', 'gif', 'heic', 'heif'];

/// الدقة الافتراضية التي نفترضها للصور عند "الحجم الأصلي".
const double kImageNominalDpi = 150;

class SourceLoader {
  /// يحمّل ملفاً (PDF أو صورة) ويرجع صفحاته مع صور مصغرة.
  static Future<List<PageSource>> load(String name, Uint8List bytes,
      {void Function(int done)? onPage}) async {
    if (isPdfBytes(bytes) || name.toLowerCase().endsWith('.pdf')) {
      return _loadPdf(name, bytes, onPage: onPage);
    }
    return [await _loadImage(name, bytes)];
  }

  static Future<List<PageSource>> _loadPdf(String name, Uint8List bytes,
      {void Function(int done)? onPage}) async {
    const dpi = 36.0;
    final rasters = <PdfRaster>[];
    await for (final r in Printing.raster(bytes, dpi: dpi)) {
      rasters.add(r);
      onPage?.call(rasters.length);
    }
    if (rasters.isEmpty) {
      throw Exception('ملف PDF فارغ أو تالف');
    }
    final out = <PageSource>[];
    for (var i = 0; i < rasters.length; i++) {
      final r = rasters[i];
      out.add(PageSource(
        fileName: name,
        kind: SourceKind.pdfPage,
        bytes: bytes,
        pdfPage: i,
        pdfPageCount: rasters.length,
        info: SourceInfo(r.width / dpi * 72, r.height / dpi * 72),
        thumb: await r.toPng(),
      ));
    }
    return out;
  }

  static Future<PageSource> _loadImage(String name, Uint8List bytes) async {
    final image = await decodeUiImage(bytes);
    try {
      final thumb = await renderToPng(image, maxSide: 360);
      return PageSource(
        fileName: name,
        kind: SourceKind.image,
        bytes: bytes,
        info: SourceInfo(image.width / kImageNominalDpi * 72,
            image.height / kImageNominalDpi * 72),
        thumb: thumb,
      );
    } finally {
      image.dispose();
    }
  }

  /// صورة مجهزة (مثلاً بطاقة مقصوصة) بأبعاد فعلية بالملم.
  static PageSource prepared(String name, Uint8List jpeg, double wMm, double hMm) {
    const mm = 72 / 25.4;
    return PageSource(
      fileName: name,
      kind: SourceKind.prepared,
      bytes: jpeg,
      info: SourceInfo(wMm * mm, hMm * mm),
      thumb: jpeg,
    );
  }
}

/// فك ترميز صورة (يطبق اتجاه EXIF تلقائياً).
Future<ui.Image> decodeUiImage(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  codec.dispose();
  return frame.image;
}

/// يرسم الصورة على خلفية بيضاء مع تصغير اختياري وقص وتدوير.
/// [crop] مستطيل نسبي (0..1) من الصورة.
Future<ui.Image> renderImage(
  ui.Image src, {
  int maxSide = 3000,
  ui.Rect? crop,
  int? outW,
  int? outH,
  int quarterTurns = 0,
}) async {
  final c = crop ?? const ui.Rect.fromLTWH(0, 0, 1, 1);
  final srcRect = ui.Rect.fromLTWH(c.left * src.width, c.top * src.height,
      c.width * src.width, c.height * src.height);
  final turns = quarterTurns % 4;
  final rotW = turns.isOdd ? srcRect.height : srcRect.width;
  final rotH = turns.isOdd ? srcRect.width : srcRect.height;
  int w, h;
  if (outW != null && outH != null) {
    w = outW;
    h = outH;
  } else {
    final scale = math.min(1.0, maxSide / math.max(rotW, rotH));
    w = math.max(1, (rotW * scale).round());
    h = math.max(1, (rotH * scale).round());
  }
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      ui.Paint()..color = const ui.Color(0xFFFFFFFF));
  canvas.save();
  canvas.translate(w / 2, h / 2);
  canvas.rotate(turns * math.pi / 2);
  final dw = turns.isOdd ? h.toDouble() : w.toDouble();
  final dh = turns.isOdd ? w.toDouble() : h.toDouble();
  canvas.drawImageRect(
    src,
    srcRect,
    ui.Rect.fromCenter(center: ui.Offset.zero, width: dw, height: dh),
    ui.Paint()..filterQuality = ui.FilterQuality.high,
  );
  canvas.restore();
  final picture = recorder.endRecording();
  final out = await picture.toImage(w, h);
  picture.dispose();
  return out;
}

Future<Uint8List> renderToPng(ui.Image image, {int maxSide = 360}) async {
  final small = await renderImage(image, maxSide: maxSide);
  try {
    final data = await small.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  } finally {
    small.dispose();
  }
}

/// تحويل ui.Image إلى JPEG (مع رمادي اختياري) في Isolate منفصل.
Future<Uint8List> uiImageToJpeg(ui.Image image, {bool gray = false, int quality = 90}) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  return rgbaToJpeg(data!.buffer.asUint8List(), image.width, image.height,
      gray: gray, quality: quality);
}

Future<Uint8List> rgbaToJpeg(Uint8List rgba, int w, int h,
    {bool gray = false, int quality = 90}) {
  return compute(_encodeJpeg, _JpegJob(rgba, w, h, gray, quality));
}

Future<Uint8List> grayJpeg(Uint8List jpeg) => compute(_grayJpeg, jpeg);

class _JpegJob {
  _JpegJob(this.rgba, this.w, this.h, this.gray, this.quality);
  final Uint8List rgba;
  final int w;
  final int h;
  final bool gray;
  final int quality;
}

Uint8List _encodeJpeg(_JpegJob j) {
  // دمج أي شفافية فوق خلفية بيضاء حتى لا تظهر سوداء.
  final p = j.rgba;
  for (var i = 0; i + 3 < p.length; i += 4) {
    final a = p[i + 3];
    if (a != 255) {
      final inv = 255 - a;
      p[i] = (p[i] * a + 255 * inv) ~/ 255;
      p[i + 1] = (p[i + 1] * a + 255 * inv) ~/ 255;
      p[i + 2] = (p[i + 2] * a + 255 * inv) ~/ 255;
      p[i + 3] = 255;
    }
  }
  var image = img.Image.fromBytes(
    width: j.w,
    height: j.h,
    bytes: j.rgba.buffer,
    bytesOffset: j.rgba.offsetInBytes,
    numChannels: 4,
    order: img.ChannelOrder.rgba,
  );
  if (j.gray) image = img.grayscale(image);
  return img.encodeJpg(image, quality: j.quality);
}

Uint8List _grayJpeg(Uint8List jpeg) {
  final decoded = img.decodeJpg(jpeg);
  if (decoded == null) return jpeg;
  return img.encodeJpg(img.grayscale(decoded), quality: 90);
}
