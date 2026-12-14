import 'package:pdf/pdf.dart';

/// حجم ورق مع اسمه المعروض واسمه بمعيار IPP (PWG 5101.1).
class PaperSize {
  const PaperSize(this.id, this.label, this.widthMm, this.heightMm, this.ippMedia);

  final String id;
  final String label;
  final double widthMm;
  final double heightMm;
  final String ippMedia;

  /// الصيغة بالنقاط (1 نقطة = 1/72 إنش)، عمودية دائماً.
  PdfPageFormat get format =>
      PdfPageFormat(widthMm * PdfPageFormat.mm, heightMm * PdfPageFormat.mm);

  PdfPageFormat oriented(bool landscape) {
    final f = format;
    return landscape ? f.landscape : f.portrait;
  }

  static const a4 = PaperSize('a4', 'A4', 210, 297, 'iso_a4_210x297mm');

  static const all = <PaperSize>[
    a4,
    PaperSize('a3', 'A3', 297, 420, 'iso_a3_297x420mm'),
    PaperSize('a5', 'A5', 148, 210, 'iso_a5_148x210mm'),
    PaperSize('a6', 'A6', 105, 148, 'iso_a6_105x148mm'),
    PaperSize('b5', 'B5', 176, 250, 'iso_b5_176x250mm'),
    PaperSize('letter', 'Letter', 215.9, 279.4, 'na_letter_8.5x11in'),
    PaperSize('legal', 'Legal', 215.9, 355.6, 'na_legal_8.5x14in'),
    PaperSize('photo4x6', 'صورة 4×6 إنش', 101.6, 152.4, 'na_index-4x6_4x6in'),
    PaperSize('photo10x15', 'صورة 10×15 سم', 100, 150, 'om_small-photo_100x150mm'),
    PaperSize('photo5x7', 'صورة 5×7 إنش', 127, 177.8, 'na_5x7_5x7in'),
    PaperSize('photo13x18', 'صورة 13×18 سم', 130, 180, 'om_photo-13x18_130x180mm'),
  ];

  static PaperSize byId(String? id) =>
      all.firstWhere((p) => p.id == id, orElse: () => a4);
}

enum FitMode { contain, cover, original }

enum OrientationMode { auto, portrait, landscape }

enum MarginMode { none, narrow, normal }

enum DuplexMode { off, printer, manual }

extension FitModeLabel on FitMode {
  String get label => switch (this) {
        FitMode.contain => 'احتواء تلقائي',
        FitMode.cover => 'ملء الصفحة',
        FitMode.original => 'الحجم الأصلي',
      };
}

extension OrientationLabel on OrientationMode {
  String get label => switch (this) {
        OrientationMode.auto => 'تلقائي',
        OrientationMode.portrait => 'عمودي',
        OrientationMode.landscape => 'أفقي',
      };
}

extension MarginLabel on MarginMode {
  String get label => switch (this) {
        MarginMode.none => 'بدون',
        MarginMode.narrow => 'ضيقة',
        MarginMode.normal => 'عادية',
      };

  double get points => switch (this) {
        MarginMode.none => 0,
        MarginMode.narrow => 5 * PdfPageFormat.mm,
        MarginMode.normal => 12 * PdfPageFormat.mm,
      };
}

extension DuplexLabel on DuplexMode {
  String get label => switch (this) {
        DuplexMode.off => 'وجه واحد',
        DuplexMode.printer => 'وجهين (تلقائي)',
        DuplexMode.manual => 'وجهين (يدوي)',
      };
}

class JobSettings {
  JobSettings({
    this.paper = PaperSize.a4,
    this.orientation = OrientationMode.auto,
    this.fit = FitMode.contain,
    this.margin = MarginMode.narrow,
    this.perSheet = 1,
    this.grayscale = false,
    this.duplex = DuplexMode.off,
    this.shortEdge = false,
    this.pageRange = '',
    this.copies = 1,
    this.highQuality = false,
    this.reverseSecondPass = true,
  });

  PaperSize paper;
  OrientationMode orientation;
  FitMode fit;
  MarginMode margin;
  int perSheet;
  bool grayscale;
  DuplexMode duplex;
  bool shortEdge;
  String pageRange;
  int copies;
  bool highQuality;
  bool reverseSecondPass;

  static const perSheetOptions = [1, 2, 4, 6, 9];

  JobSettings copy() => JobSettings(
        paper: paper,
        orientation: orientation,
        fit: fit,
        margin: margin,
        perSheet: perSheet,
        grayscale: grayscale,
        duplex: duplex,
        shortEdge: shortEdge,
        pageRange: pageRange,
        copies: copies,
        highQuality: highQuality,
        reverseSecondPass: reverseSecondPass,
      );
}

/// يحلل نطاق الصفحات مثل "1-3, 5, 8-" ويرجع فهارس تبدأ من الصفر.
/// النص الفارغ يعني كل الصفحات. يرمي [FormatException] عند خطأ في الكتابة.
List<int> parsePageRange(String input, int total) {
  final src = _toWesternDigits(input)
      .replaceAll('،', ',')
      .replaceAll('–', '-')
      .trim();
  if (src.isEmpty) return List<int>.generate(total, (i) => i);

  final result = <int>[];
  for (final rawPart in src.split(',')) {
    final part = rawPart.trim();
    if (part.isEmpty) continue;
    final m = RegExp(r'^(\d*)\s*-\s*(\d*)$').firstMatch(part);
    int start;
    int end;
    if (m != null) {
      start = m.group(1)!.isEmpty ? 1 : int.parse(m.group(1)!);
      end = m.group(2)!.isEmpty ? total : int.parse(m.group(2)!);
    } else if (RegExp(r'^\d+$').hasMatch(part)) {
      start = end = int.parse(part);
    } else {
      throw FormatException('صيغة غير صحيحة: $part');
    }
    if (start < 1 || end < start) {
      throw FormatException('نطاق غير صحيح: $part');
    }
    for (var p = start; p <= end && p <= total; p++) {
      result.add(p - 1);
    }
  }
  if (result.isEmpty) throw const FormatException('لا توجد صفحات ضمن النطاق');
  return result;
}

String _toWesternDigits(String s) {
  const eastern = '٠١٢٣٤٥٦٧٨٩';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = eastern.indexOf(ch);
    b.write(i >= 0 ? '$i' : ch);
  }
  return b.toString();
}
