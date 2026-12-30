import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:print_x/models/job_settings.dart';
import 'package:print_x/services/layout_engine.dart';

void main() {
  group('parsePageRange', () {
    test('empty means all pages', () {
      expect(parsePageRange('', 4), [0, 1, 2, 3]);
    });
    test('ranges and singles', () {
      expect(parsePageRange('1-3, 5', 10), [0, 1, 2, 4]);
      expect(parsePageRange('8-', 10), [7, 8, 9]);
      expect(parsePageRange('-2', 10), [0, 1]);
    });
    test('arabic digits and comma', () {
      expect(parsePageRange('١-٢، ٤', 5), [0, 1, 3]);
    });
    test('pages beyond total are ignored', () {
      expect(parsePageRange('3-99', 4), [2, 3]);
    });
    test('invalid input throws', () {
      expect(() => parsePageRange('abc', 3), throwsFormatException);
      expect(() => parsePageRange('5-2', 9), throwsFormatException);
      expect(() => parsePageRange('7', 3), throwsFormatException);
    });
  });

  group('layoutSheets', () {
    const portrait = SourceInfo(595, 842);
    const landscape = SourceInfo(842, 595);

    test('A4 default, landscape image gets landscape sheet', () {
      final s = JobSettings();
      final sheets = layoutSheets([portrait, landscape], [0, 1], s);
      expect(sheets.length, 2);
      expect(sheets[0].format.width < sheets[0].format.height, isTrue);
      expect(sheets[1].format.width > sheets[1].format.height, isTrue);
      expect(sheets[0].format.width, closeTo(PdfPageFormat.a4.width, 0.5));
    });

    test('forced portrait', () {
      final s = JobSettings(orientation: OrientationMode.portrait);
      final sheets = layoutSheets([landscape], [0], s);
      expect(sheets.single.format.width < sheets.single.format.height, isTrue);
    });

    test('4 per sheet makes 2x2 grid inside margins', () {
      final s = JobSettings(perSheet: 4, margin: MarginMode.normal);
      final src = List.filled(6, portrait);
      final sheets = layoutSheets(src, List.generate(6, (i) => i), s);
      expect(sheets.length, 2);
      expect(sheets[0].items.length, 4);
      expect(sheets[1].items.length, 2);
      final m = MarginMode.normal.points;
      for (final p in sheets[0].items) {
        expect(p.x >= m - 0.01, isTrue);
        expect(p.y >= m - 0.01, isTrue);
        expect(p.x + p.w <= sheets[0].format.width - m + 0.01, isTrue);
        expect(p.y + p.h <= sheets[0].format.height - m + 0.01, isTrue);
      }
    });

    test('2 portrait pages per sheet go side by side on landscape', () {
      final s = JobSettings(perSheet: 2);
      final sheets = layoutSheets([portrait, portrait], [0, 1], s);
      final f = sheets.single.format;
      expect(f.width > f.height, isTrue);
      expect(sheets.single.items[0].y, sheets.single.items[1].y);
    });
  });

  group('fitRect', () {
    test('contain keeps aspect and stays in cell', () {
      const src = SourceInfo(200, 100);
      const p = Placement(0, 0, 0, 100, 100);
      final r = fitRect(src, p);
      expect(r.w, closeTo(100, 0.01));
      expect(r.h, closeTo(50, 0.01));
      expect(r.y, closeTo(25, 0.01));
    });
    test('original never enlarges', () {
      const src = SourceInfo(50, 50);
      const p = Placement(0, 0, 0, 500, 500, fit: FitMode.original);
      final r = fitRect(src, p);
      expect(r.w, 50);
      expect(r.x, closeTo(225, 0.01));
    });
    test('cover fills cell', () {
      const src = SourceInfo(200, 100);
      const p = Placement(0, 0, 0, 100, 100, fit: FitMode.cover);
      final r = fitRect(src, p);
      expect(r.h, closeTo(100, 0.01));
      expect(r.w, closeTo(200, 0.01));
    });
  });

  group('manual duplex', () {
    Sheet sh(int i) => Sheet(PdfPageFormat.a4, [Placement(i, 0, 0, 1, 1)]);

    test('odd count adds blank back and reverses', () {
      final r = splitManualDuplex([sh(0), sh(1), sh(2)]);
      expect(r.first.map((s) => s!.items.first.source), [0, 2]);
      expect(r.second.length, 2);
      expect(r.second.first, isNull);
      expect(r.second.last!.items.first.source, 1);
    });

    test('without reverse keeps order', () {
      final r = splitManualDuplex([sh(0), sh(1), sh(2), sh(3)], reverseSecond: false);
      expect(r.second.map((s) => s!.items.first.source), [1, 3]);
    });

    test('rotate back flag', () {
      final r = splitManualDuplex([sh(0), sh(1)], rotateBack: true);
      expect(r.first.single!.rotate180, isFalse);
      expect(r.second.single!.rotate180, isTrue);
    });

    test('copies padding for duplex', () {
      final out = expandCopies([sh(0), sh(1), sh(2)], 2, padOdd: true);
      expect(out.length, 8);
      expect(out[3], isNull);
    });
  });

  group('id card & passport', () {
    test('card is real size and centered on A4', () {
      final s = idCardSheet(front: 0, back: 1);
      expect(s.items.length, 2);
      final card = s.items.first;
      expect(card.w / PdfPageFormat.mm, closeTo(85.6, 0.01));
      expect(card.h / PdfPageFormat.mm, closeTo(54, 0.01));
      expect(card.x + card.w / 2, closeTo(s.format.width / 2, 0.01));
    });
    test('two sets fit inside page', () {
      final s = idCardSheet(front: 0, back: 1, twoSets: true);
      expect(s.items.length, 4);
      for (final p in s.items) {
        expect(p.x >= 0 && p.x + p.w <= s.format.width, isTrue);
      }
    });
    test('passport 3x4 on A4', () {
      final n = passportCapacity(30, 40, PaperSize.a4);
      expect(n, greaterThanOrEqualTo(30));
      final s = passportSheet(source: 0, photoWmm: 30, photoHmm: 40, maxCount: 8)!;
      expect(s.items.length, 8);
    });
    test('photo too big returns null', () {
      expect(
          passportSheet(
              source: 0, photoWmm: 300, photoHmm: 400, paper: PaperSize.byId('a6')),
          isNull);
    });
  });

  group('multi documents', () {
    const mm = PdfPageFormat.mm;
    test('duplex puts each back exactly behind its front (mirrored)', () {
      final sheets = docsSheets(const [
        DocUnit(front: 0, back: 1, wMm: 85.6, hMm: 54),
        DocUnit(front: 2, back: 3, wMm: 85.6, hMm: 54),
      ], CardPrintMode.duplex);
      expect(sheets.length, 2);
      final front = sheets[0];
      final back = sheets[1];
      expect(front.items.map((e) => e.source), [0, 2]);
      expect(back.items.map((e) => e.source), [1, 3]);
      for (var i = 0; i < 2; i++) {
        final f = front.items[i];
        final b = back.items[i];
        expect(b.x, closeTo(front.format.width - f.x - f.w, 0.01));
        expect(b.y, closeTo(f.y, 0.01));
        expect(f.w / mm, closeTo(85.6, 0.01));
      }
    });

    test('same side: front and back next to each other', () {
      final sheets = docsSheets(const [
        DocUnit(front: 0, back: 1, wMm: 85.6, hMm: 54),
      ], CardPrintMode.sameSide);
      expect(sheets.length, 1);
      final it = sheets.single.items;
      expect(it.length, 2);
      expect(it[0].y, it[1].y);
      expect(it[1].x, greaterThan(it[0].x + it[0].w));
    });

    test('wide cards are stacked when they do not fit side by side', () {
      final sheets = docsSheets(const [
        DocUnit(front: 0, back: 1, wMm: 95, hMm: 65),
      ], CardPrintMode.sameSide);
      final it = sheets.single.items;
      expect(it[0].x, closeTo(it[1].x, 0.01));
      expect(it[1].y, greaterThan(it[0].y + it[0].h));
    });

    test('many cards flow onto more pages and stay inside the paper', () {
      final docs = [
        for (var i = 0; i < 9; i++) DocUnit(front: i * 2, back: i * 2 + 1, wMm: 85.6, hMm: 54)
      ];
      final sheets = docsSheets(docs, CardPrintMode.duplex);
      expect(sheets.length, 4);
      expect(sheets[0].items.length, 8);
      for (final sh in sheets) {
        for (final p in sh.items) {
          expect(p.x >= 0 && p.x + p.w <= sh.format.width + 0.01, isTrue);
          expect(p.y >= 0 && p.y + p.h <= sh.format.height + 0.01, isTrue);
        }
      }
    });

    test('fronts only: no empty back sheets', () {
      final sheets = docsSheets(const [
        DocUnit(front: 0, wMm: 85.6, hMm: 54),
        DocUnit(front: 1, wMm: 85.6, hMm: 54),
      ], CardPrintMode.duplex);
      expect(sheets.length, 1);
      expect(sheets.single.items.length, 2);
    });

    test('mixed sizes (national + residence + ration)', () {
      final sheets = docsSheets(const [
        DocUnit(front: 0, back: 1, wMm: 85.6, hMm: 54),
        DocUnit(front: 2, back: 3, wMm: 95, hMm: 65),
        DocUnit(front: 4, back: 5, wMm: 85.6, hMm: 54),
      ], CardPrintMode.sameSide);
      expect(sheets.length, 1);
      expect(sheets.single.items.length, 6);
    });
  });

  group('documents sheet options', () {
    const mm = PdfPageFormat.mm;
    const one = [DocUnit(front: 0, back: 1, wMm: 85.6, hMm: 54)];

    test('back calibration offset shifts only the back', () {
      final plain = docsSheets(one, CardPrintMode.duplex);
      final shifted = docsSheets(one, CardPrintMode.duplex, backDxMm: 1.5, backDyMm: -2);
      expect(shifted[0].items.single.x, closeTo(plain[0].items.single.x, 0.01));
      expect(shifted[1].items.single.x - plain[1].items.single.x, closeTo(1.5 * mm, 0.01));
      expect(shifted[1].items.single.y - plain[1].items.single.y, closeTo(-2 * mm, 0.01));
    });

    test('center vertically moves content down, top keeps the margin', () {
      final top = docsSheets(one, CardPrintMode.duplex);
      final mid = docsSheets(one, CardPrintMode.duplex, centerV: true);
      expect(top[0].items.single.y, closeTo(10 * mm, 0.01));
      final c = mid[0].items.single;
      expect(c.y + c.h / 2, closeTo(mid[0].format.height / 2, 0.5));
    });

    test('gap and cut guides', () {
      final s = docsSheets(one, CardPrintMode.sameSide, gapMm: 4, cutGuides: false);
      final it = s.single.items;
      expect(it[1].x - (it[0].x + it[0].w), closeTo(4 * mm, 0.01));
      expect(it.every((p) => !p.cutGuide), isTrue);
    });

    test('copies of one card fill the sheet', () {
      final docs = List.filled(4, const DocUnit(front: 0, back: 1, wMm: 85.6, hMm: 54));
      final s = docsSheets(docs, CardPrintMode.sameSide);
      expect(s.length, 1);
      expect(s.single.items.length, 8);
    });
  });
}
