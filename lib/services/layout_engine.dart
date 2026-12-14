import 'dart:math' as math;

import 'package:pdf/pdf.dart';

import '../models/job_settings.dart';

/// معلومات صفحة مصدر (صورة أو صفحة PDF) بالحجم الطبيعي بالنقاط.
class SourceInfo {
  const SourceInfo(this.widthPt, this.heightPt);
  final double widthPt;
  final double heightPt;
  bool get isLandscape => widthPt > heightPt * 1.02;
}

/// موضع عنصر على الورقة، الإحداثيات من أعلى اليسار بالنقاط.
class Placement {
  const Placement(this.source, this.x, this.y, this.w, this.h,
      {this.fit = FitMode.contain, this.cutGuide = false});
  final int source;
  final double x;
  final double y;
  final double w;
  final double h;
  final FitMode fit;
  final bool cutGuide;
}

class Sheet {
  const Sheet(this.format, this.items, {this.rotate180 = false});
  final PdfPageFormat format;
  final List<Placement> items;
  final bool rotate180;

  Sheet rotated() => Sheet(format, items, rotate180: !rotate180);
}

/// المستطيل الذي سيُرسم فيه المصدر داخل الخلية (قبل القص في وضع الملء).
({double x, double y, double w, double h}) fitRect(
    SourceInfo src, Placement p) {
  final sx = p.w / src.widthPt;
  final sy = p.h / src.heightPt;
  double scale;
  switch (p.fit) {
    case FitMode.contain:
      scale = math.min(sx, sy);
    case FitMode.cover:
      scale = math.max(sx, sy);
    case FitMode.original:
      scale = math.min(1.0, math.min(sx, sy));
  }
  final w = src.widthPt * scale;
  final h = src.heightPt * scale;
  return (x: p.x + (p.w - w) / 2, y: p.y + (p.h - h) / 2, w: w, h: h);
}

/// عدد الأعمدة والصفوف لعدد عناصر بالورقة.
({int cols, int rows}) gridFor(int n, bool landscapeSheet) {
  switch (n) {
    case 1:
      return (cols: 1, rows: 1);
    case 2:
      return landscapeSheet ? (cols: 2, rows: 1) : (cols: 1, rows: 2);
    case 4:
      return (cols: 2, rows: 2);
    case 6:
      return landscapeSheet ? (cols: 3, rows: 2) : (cols: 2, rows: 3);
    case 9:
      return (cols: 3, rows: 3);
    default:
      final c = math.sqrt(n).ceil();
      return (cols: c, rows: (n / c).ceil());
  }
}

/// اتجاه الورقة: الصورة الأفقية تُطبع على ورقة أفقية (عند عنصر واحد)،
/// وعند عنصرين تتعاكس حتى يستغل الورق بأفضل شكل.
bool sheetIsLandscape(JobSettings s, List<SourceInfo> chunk) {
  switch (s.orientation) {
    case OrientationMode.portrait:
      return false;
    case OrientationMode.landscape:
      return true;
    case OrientationMode.auto:
      final landscapeCount = chunk.where((c) => c.isLandscape).length;
      final mostlyLandscape = landscapeCount * 2 > chunk.length;
      if (s.perSheet == 2) return !mostlyLandscape;
      if (s.perSheet == 6) return mostlyLandscape;
      return mostlyLandscape;
  }
}

const double _gutter = 4 * PdfPageFormat.mm;

/// يرتب الصفحات المختارة على أوراق حسب الإعدادات.
List<Sheet> layoutSheets(
    List<SourceInfo> sources, List<int> selected, JobSettings s) {
  final sheets = <Sheet>[];
  final per = math.max(1, s.perSheet);
  for (var i = 0; i < selected.length; i += per) {
    final idx = selected.sublist(i, math.min(i + per, selected.length));
    final chunk = [for (final k in idx) sources[k]];
    final landscape = sheetIsLandscape(s, chunk);
    final format = s.paper.oriented(landscape);
    final m = s.margin.points;
    final g = gridFor(per, landscape);
    final gap = per > 1 ? _gutter : 0.0;
    final cellW = (format.width - 2 * m - gap * (g.cols - 1)) / g.cols;
    final cellH = (format.height - 2 * m - gap * (g.rows - 1)) / g.rows;
    final items = <Placement>[];
    for (var j = 0; j < idx.length; j++) {
      final col = j % g.cols;
      final row = j ~/ g.cols;
      items.add(Placement(
        idx[j],
        m + col * (cellW + gap),
        m + row * (cellH + gap),
        cellW,
        cellH,
        fit: s.fit,
      ));
    }
    sheets.add(Sheet(format, items));
  }
  return sheets;
}

/// يكرر المستند حسب عدد النسخ (مرتبة). عند الطباعة على الوجهين تُضاف
/// ورقة فارغة للنسخة ذات الصفحات الفردية حتى لا تشترك نسختان بورقة.
List<Sheet?> expandCopies(List<Sheet> sheets, int copies, {bool padOdd = false}) {
  final out = <Sheet?>[];
  for (var c = 0; c < math.max(1, copies); c++) {
    out.addAll(sheets);
    if (padOdd && sheets.length.isOdd && copies > 1) out.add(null);
  }
  return out;
}

/// تقسيم الطباعة اليدوية على الوجهين إلى دفعتين.
/// الدفعة الأولى: الأوراق 1، 3، 5...  الدفعة الثانية: 2، 4، 6...
/// إذا كان العدد فردياً تُضاف صفحة فارغة لظهر الورقة الأخيرة.
/// [reverseSecond]: عكس ترتيب الدفعة الثانية (مناسب لأغلب الطابعات
/// التي تُخرج الورق ووجهه للأعلى).
({List<Sheet?> first, List<Sheet?> second}) splitManualDuplex(
  List<Sheet?> sheets, {
  bool reverseSecond = true,
  bool rotateBack = false,
}) {
  final first = <Sheet?>[];
  final second = <Sheet?>[];
  for (var i = 0; i < sheets.length; i++) {
    if (i.isEven) {
      first.add(sheets[i]);
    } else {
      final s = sheets[i];
      second.add(rotateBack && s != null ? s.rotated() : s);
    }
  }
  if (second.length < first.length) second.add(null);
  return (
    first: first,
    second: reverseSecond ? second.reversed.toList() : second,
  );
}

/// قالب البطاقة الوطنية/الهوية: الوجه والظهر على ورقة A4 بالحجم الحقيقي
/// (85.6 × 54 ملم). [twoSets] يطبع نسختين بنفس الورقة.
Sheet idCardSheet({
  required int front,
  required int back,
  PaperSize paper = PaperSize.a4,
  bool twoSets = false,
  double cardWmm = 85.6,
  double cardHmm = 54,
}) {
  const mm = PdfPageFormat.mm;
  final f = paper.format;
  final w = cardWmm * mm;
  final h = cardHmm * mm;
  final items = <Placement>[];
  if (!twoSets) {
    final x = (f.width - w) / 2;
    final y = 30 * mm;
    items
      ..add(Placement(front, x, y, w, h, fit: FitMode.cover, cutGuide: true))
      ..add(Placement(back, x, y + h + 15 * mm, w, h,
          fit: FitMode.cover, cutGuide: true));
  } else {
    final gapX = 10 * mm;
    final x1 = (f.width - (2 * w + gapX)) / 2;
    final x2 = x1 + w + gapX;
    final y1 = 30 * mm;
    final y2 = y1 + h + 15 * mm;
    for (final pos in [
      (front, x1, y1),
      (back, x1, y2),
      (front, x2, y1),
      (back, x2, y2),
    ]) {
      items.add(Placement(pos.$1, pos.$2, pos.$3, w, h,
          fit: FitMode.cover, cutGuide: true));
    }
  }
  return Sheet(f, items);
}

/// ورقة صور شخصية: تملأ الورقة بشبكة من نفس الصورة بالحجم المطلوب.
/// ترجع null إذا لم تتسع الورقة لصورة واحدة.
Sheet? passportSheet({
  required int source,
  required double photoWmm,
  required double photoHmm,
  PaperSize paper = PaperSize.a4,
  int? maxCount,
}) {
  const mm = PdfPageFormat.mm;
  final f = paper.format;
  final m = 6 * mm;
  final gap = 3 * mm;
  final w = photoWmm * mm;
  final h = photoHmm * mm;
  final cols = ((f.width - 2 * m + gap) / (w + gap)).floor();
  final rows = ((f.height - 2 * m + gap) / (h + gap)).floor();
  if (cols < 1 || rows < 1) return null;
  final total = maxCount == null ? cols * rows : math.min(maxCount, cols * rows);
  final usedW = cols * w + (cols - 1) * gap;
  final x0 = (f.width - usedW) / 2;
  final items = <Placement>[];
  for (var i = 0; i < total; i++) {
    final c = i % cols;
    final r = i ~/ cols;
    items.add(Placement(source, x0 + c * (w + gap), m + r * (h + gap), w, h,
        fit: FitMode.cover, cutGuide: true));
  }
  return Sheet(f, items);
}

int passportCapacity(double photoWmm, double photoHmm, PaperSize paper) {
  final s = passportSheet(
      source: 0, photoWmm: photoWmm, photoHmm: photoHmm, paper: paper);
  return s?.items.length ?? 0;
}
