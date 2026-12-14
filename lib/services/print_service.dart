import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/job_settings.dart';
import 'discovery.dart';
import 'ipp.dart';
import 'layout_engine.dart';
import 'sources.dart';

/// وجهة الطباعة.
sealed class PrintTarget {
  const PrintTarget();
  String get label;
}

/// نافذة الطباعة الخاصة بالنظام (أندرويد: تكتشف طابعات الواي فاي تلقائياً،
/// ويندوز: كل الطابعات المعرفة USB والشبكة).
class SystemTarget extends PrintTarget {
  const SystemTarget();
  @override
  String get label => 'نافذة طباعة النظام';
}

/// طابعة معرّفة على ويندوز (USB أو شبكة) — طباعة مباشرة.
class InstalledPrinterTarget extends PrintTarget {
  const InstalledPrinterTarget(this.printer);
  final Printer printer;
  @override
  String get label => printer.name;
}

/// طابعة شبكة عبر IPP مباشرة بدون تعريف.
class NetworkTarget extends PrintTarget {
  const NetworkTarget(this.printer);
  final NetPrinter printer;
  @override
  String get label => printer.name;
}

class PreparedJob {
  PreparedJob({
    required this.sheetCount,
    this.single,
    this.firstPass,
    this.secondPass,
    this.passthrough = false,
    this.copiesAttr = 1,
  });

  final int sheetCount;
  final Uint8List? single;
  final Uint8List? firstPass;
  final Uint8List? secondPass;
  final bool passthrough;

  /// عدد النسخ الذي يُرسل كإعداد للطابعة (عندما لا تُكرر الصفحات بالملف).
  final int copiesAttr;

  bool get isManualDuplex => firstPass != null;
}

class PrintService {
  PrintService(this.sources, this.settings);

  final List<PageSource> sources;
  final JobSettings settings;
  final Map<int, pw.ImageProvider> _cache = {};

  List<SourceInfo> get infos => [for (final s in sources) s.info];

  List<int> selectedPages() => parsePageRange(settings.pageRange, sources.length);

  List<Sheet> sheets() => layoutSheets(infos, selectedPages(), settings);

  /// ملف PDF واحد كامل بدون أي تعديل يمكن إرساله كما هو (أفضل جودة).
  bool canPassThrough(PrintTarget target) {
    if (sources.isEmpty) return false;
    final first = sources.first;
    if (first.kind != SourceKind.pdfPage) return false;
    if (sources.length != first.pdfPageCount) return false;
    for (var i = 0; i < sources.length; i++) {
      final s = sources[i];
      if (s.kind != SourceKind.pdfPage ||
          !identical(s.bytes, first.bytes) ||
          s.pdfPage != i) {
        return false;
      }
    }
    final network = target is NetworkTarget;
    final sel = selectedPages();
    if (sel.length != sources.length) return false;
    for (var i = 0; i < sel.length; i++) {
      if (sel[i] != i) return false;
    }
    if (settings.perSheet != 1) return false;
    if (settings.fit == FitMode.cover) return false;
    if (settings.orientation != OrientationMode.auto) return false;
    if (settings.duplex == DuplexMode.manual) return false;
    if (settings.grayscale && !network) return false;
    if (settings.copies > 1 && !network) return false;
    return true;
  }

  /// [custom]: أوراق جاهزة (مثل المستمسكات) بدل الترتيب التلقائي.
  Future<PreparedJob> prepare(PrintTarget target,
      {void Function(double p)? onProgress, List<Sheet>? custom}) async {
    if (custom == null && canPassThrough(target)) {
      return PreparedJob(
        sheetCount: sources.length,
        single: sources.first.bytes,
        passthrough: true,
        copiesAttr: settings.copies,
      );
    }
    final base = custom ?? sheets();
    final manual = settings.duplex == DuplexMode.manual;
    final all = expandCopies(base, settings.copies, padOdd: manual || settings.duplex == DuplexMode.printer);
    if (!manual) {
      final pdf = await buildPdf(all, onProgress: onProgress);
      return PreparedJob(sheetCount: all.length, single: pdf);
    }
    final split = splitManualDuplex(all,
        reverseSecond: settings.reverseSecondPass, rotateBack: settings.shortEdge);
    final total = split.first.length + split.second.length;
    final p1 = await buildPdf(split.first,
        onProgress: (p) => onProgress?.call(p * split.first.length / total));
    final p2 = await buildPdf(split.second,
        onProgress: (p) => onProgress?.call(
            (split.first.length + p * split.second.length) / total));
    return PreparedJob(sheetCount: all.length, firstPass: p1, secondPass: p2);
  }

  Future<pw.ImageProvider> _provider(int index) async {
    final cached = _cache[index];
    if (cached != null) return cached;
    final s = sources[index];
    final gray = settings.grayscale;
    Uint8List jpeg;
    switch (s.kind) {
      case SourceKind.pdfPage:
        final dpi = settings.highQuality ? 300.0 : 200.0;
        final raster =
            await Printing.raster(s.bytes, pages: [s.pdfPage], dpi: dpi).first;
        jpeg = await rgbaToJpeg(raster.pixels, raster.width, raster.height,
            gray: gray, quality: settings.highQuality ? 92 : 86);
      case SourceKind.image:
        final decoded = await decodeUiImage(s.bytes);
        try {
          final scaled = await renderImage(decoded,
              maxSide: settings.highQuality ? 4200 : 2800);
          try {
            jpeg = await uiImageToJpeg(scaled,
                gray: gray, quality: settings.highQuality ? 92 : 88);
          } finally {
            scaled.dispose();
          }
        } finally {
          decoded.dispose();
        }
      case SourceKind.prepared:
        jpeg = gray ? await grayJpeg(s.bytes) : s.bytes;
    }
    final provider = pw.MemoryImage(jpeg);
    _cache[index] = provider;
    return provider;
  }

  /// يبني PDF من أوراق جاهزة. القيمة null تعني ورقة فارغة.
  Future<Uint8List> buildPdf(List<Sheet?> sheets,
      {void Function(double p)? onProgress}) async {
    final doc = pw.Document(title: 'Print-X', creator: 'Print-X');
    final blank = settings.paper.format;
    for (var i = 0; i < sheets.length; i++) {
      final sheet = sheets[i];
      if (sheet == null) {
        doc.addPage(pw.Page(
            pageFormat: blank,
            margin: pw.EdgeInsets.zero,
            build: (_) => pw.SizedBox()));
      } else {
        final images = <int, pw.ImageProvider>{};
        for (final p in sheet.items) {
          images[p.source] ??= await _provider(p.source);
        }
        doc.addPage(pw.Page(
          pageFormat: sheet.format,
          margin: pw.EdgeInsets.zero,
          build: (_) => _sheetWidget(sheet, images),
        ));
      }
      onProgress?.call((i + 1) / math.max(1, sheets.length));
    }
    return doc.save();
  }

  pw.Widget _sheetWidget(Sheet sheet, Map<int, pw.ImageProvider> images) {
    final children = <pw.Widget>[];
    for (final p in sheet.items) {
      final info = sources[p.source].info;
      final r = fitRect(info, p);
      final image = images[p.source]!;
      if (p.fit == FitMode.cover) {
        children.add(pw.Positioned(
          left: p.x,
          top: p.y,
          child: pw.ClipRect(
            child: pw.SizedBox(
              width: p.w,
              height: p.h,
              child: pw.Image(image, fit: pw.BoxFit.cover, width: p.w, height: p.h),
            ),
          ),
        ));
      } else {
        children.add(pw.Positioned(
          left: r.x,
          top: r.y,
          child: pw.Image(image, width: r.w, height: r.h, fit: pw.BoxFit.fill),
        ));
      }
      if (p.cutGuide) {
        children.add(pw.Positioned(
          left: p.x,
          top: p.y,
          child: pw.Container(
            width: p.w,
            height: p.h,
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey500, width: 0.4),
            ),
          ),
        ));
      }
    }
    pw.Widget content = pw.SizedBox(
      width: sheet.format.width,
      height: sheet.format.height,
      child: pw.Stack(children: children),
    );
    if (sheet.rotate180) {
      content = pw.Transform.rotate(angle: math.pi, child: content);
    }
    return content;
  }

  /// إرسال PDF جاهز إلى الوجهة. ترجع false إذا ألغى المستخدم.
  static Future<bool> send(
    Uint8List pdf,
    PrintTarget target,
    JobSettings settings, {
    String jobName = 'Print-X',
    bool singleSided = false,
    int copiesAttr = 1,
  }) async {
    switch (target) {
      case SystemTarget():
        return Printing.layoutPdf(
          onLayout: (_) async => pdf,
          name: jobName,
          format: settings.paper.format,
        );
      case InstalledPrinterTarget(:final printer):
        return Printing.directPrintPdf(
          printer: printer,
          onLayout: (_) async => pdf,
          name: jobName,
          format: settings.paper.format,
        );
      case NetworkTarget(:final printer):
        await sendIpp(pdf, printer, settings,
            jobName: jobName, singleSided: singleSided, copiesAttr: copiesAttr);
        return true;
    }
  }

  static Future<void> sendIpp(
    Uint8List pdf,
    NetPrinter printer,
    JobSettings settings, {
    String jobName = 'Print-X',
    bool singleSided = false,
    int copiesAttr = 1,
  }) async {
    if (!printer.canPrintDirect) {
      throw IppException(
          'هذه الطابعة لا تعلن عن IPP. استخدم نافذة طباعة النظام بدلها.');
    }
    final client = IppClient(printer.uri);
    PrinterCapabilities? caps;
    try {
      caps = await client.getCapabilities();
    } on IppException {
      caps = null; // نجرب الطباعة على أي حال
    }
    final sides = singleSided || settings.duplex != DuplexMode.printer
        ? 'one-sided'
        : (settings.shortEdge ? 'two-sided-short-edge' : 'two-sided-long-edge');
    final copies = caps?.copiesMax != null
        ? math.min(copiesAttr, caps!.copiesMax!)
        : copiesAttr;

    if (caps == null || caps.formats.isEmpty || caps.supportsPdf) {
      await client.printDocument(pdf,
          format: 'application/pdf',
          jobName: jobName,
          sides: sides,
          media: settings.paper.ippMedia,
          copies: copies,
          monochrome: settings.grayscale,
          caps: caps);
      return;
    }
    if (caps.supportsJpeg) {
      // الطابعة لا تقرأ PDF: نرسل كل ورقة كصورة JPEG بدقة 300.
      final pages = <Uint8List>[];
      await for (final r in Printing.raster(pdf, dpi: 300)) {
        pages.add(await rgbaToJpeg(r.pixels, r.width, r.height,
            gray: settings.grayscale, quality: 92));
      }
      for (var c = 0; c < math.max(1, copiesAttr); c++) {
        for (var i = 0; i < pages.length; i++) {
          await client.printDocument(pages[i],
              format: 'image/jpeg',
              jobName: '$jobName (${i + 1})',
              media: settings.paper.ippMedia,
              monochrome: settings.grayscale,
              caps: caps);
        }
      }
      return;
    }
    if (caps.formats.contains('application/octet-stream')) {
      await client.printDocument(pdf,
          format: 'application/octet-stream',
          jobName: jobName,
          sides: sides,
          media: settings.paper.ippMedia,
          copies: copies,
          caps: caps);
      return;
    }
    throw IppException(
        'الطابعة لا تدعم استقبال PDF أو صور مباشرة. استخدم نافذة طباعة النظام.');
  }

  static bool get canListPrinters =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;
}
