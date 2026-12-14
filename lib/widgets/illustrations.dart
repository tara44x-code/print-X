import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/neon_theme.dart';

/// رسومات مسطحة ناعمة (بدون توهج) — خفيفة على الجهاز وقت التمرير.
enum Art { files, scan, documents, photos, printer, themes, copy, photo }

class NeonArt extends StatelessWidget {
  const NeonArt(this.art, {super.key, this.accent});
  final Art art;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final p = NeonScope.of(context).palette;
    return RepaintBoundary(
      child: CustomPaint(
        painter: _ArtPainter(art, accent ?? p.primary, p.dark),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _ArtPainter extends CustomPainter {
  _ArtPainter(this.art, this.accent, this.dark);
  final Art art;
  final Color accent;
  final bool dark;

  late Canvas _c;
  late double _k;

  Color get _paper => dark ? const Color(0xFFE6E9EF) : const Color(0xFFEEF1F6);
  Color get _paperEdge => dark ? const Color(0xFFCDD2DB) : const Color(0xFFD5DAE3);
  Color get _ink => const Color(0xFF6B7280);
  Color get _darkInk => const Color(0xFF374151);

  Rect _r(double x, double y, double w, double h) => Rect.fromLTWH(x * _k, y * _k, w * _k, h * _k);

  void _fillRR(double x, double y, double w, double h, double r, Color c) =>
      _c.drawRRect(RRect.fromRectAndRadius(_r(x, y, w, h), Radius.circular(r * _k)), Paint()..color = c);

  void _shadow(double x, double y, double w, double h, double r) => _fillRR(
      x + 1.5, y + 3, w, h, r, Colors.black.withValues(alpha: dark ? 0.28 : 0.10));

  /// ورقة بزاوية مطوية وخطوط كتابة.
  void _sheet(double x, double y, double w, double h,
      {int lines = 5, bool fold = true, double lineInset = 0.16}) {
    _shadow(x, y, w, h, 4);
    _fillRR(x, y, w, h, 4, _paper);
    if (fold) {
      final f = w * 0.18;
      final path = Path()
        ..moveTo((x + w - f) * _k, y * _k)
        ..lineTo((x + w) * _k, (y + f) * _k)
        ..lineTo((x + w - f) * _k, (y + f) * _k)
        ..close();
      _c.drawPath(path, Paint()..color = _paperEdge);
    }
    final lx = x + w * lineInset;
    final lw = w * (1 - 2 * lineInset);
    final top = y + h * 0.2;
    final gap = (h * 0.62) / math.max(1, lines - 1);
    for (var i = 0; i < lines; i++) {
      final ww = i == lines - 1 ? lw * 0.6 : lw;
      _line(lx, top + i * gap, lx + ww, top + i * gap, _ink, 2.6);
    }
  }

  void _line(double x1, double y1, double x2, double y2, Color c, double w) {
    _c.drawLine(
        Offset(x1 * _k, y1 * _k),
        Offset(x2 * _k, y2 * _k),
        Paint()
          ..color = c
          ..strokeWidth = w * _k
          ..strokeCap = StrokeCap.round);
  }

  void _brackets(double x, double y, double w, double h, double len) {
    final p = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2 * _k
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    Path corner(List<Offset> pts) {
      final path = Path()..moveTo(pts[0].dx * _k, pts[0].dy * _k);
      for (final o in pts.skip(1)) {
        path.lineTo(o.dx * _k, o.dy * _k);
      }
      return path;
    }

    _c.drawPath(corner([Offset(x, y + len), Offset(x, y), Offset(x + len, y)]), p);
    _c.drawPath(corner([Offset(x + w - len, y), Offset(x + w, y), Offset(x + w, y + len)]), p);
    _c.drawPath(corner([Offset(x + w, y + h - len), Offset(x + w, y + h), Offset(x + w - len, y + h)]), p);
    _c.drawPath(corner([Offset(x + len, y + h), Offset(x, y + h), Offset(x, y + h - len)]), p);
  }

  void _person(double cx, double cy, double s, Color c) {
    _c.drawCircle(Offset(cx * _k, (cy - s * 0.32) * _k), s * 0.24 * _k, Paint()..color = c);
    final body = Path()
      ..addArc(
          Rect.fromCenter(
              center: Offset(cx * _k, (cy + s * 0.42) * _k), width: s * 0.9 * _k, height: s * 0.8 * _k),
          math.pi,
          math.pi)
      ..close();
    _c.drawPath(body, Paint()..color = c);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width / 160, size.height / 100);
    canvas.save();
    canvas.translate((size.width - 160 * s) / 2, (size.height - 100 * s) / 2);
    _c = canvas;
    _k = s;
    switch (art) {
      case Art.files:
        _files();
      case Art.scan:
        _scan();
      case Art.documents:
        _documents();
      case Art.photos:
        _photos();
      case Art.printer:
        _printer();
      case Art.themes:
        _themes();
      case Art.copy:
        _copy();
      case Art.photo:
        _photo();
    }
    canvas.restore();
  }

  void _files() {
    _sheet(70, 10, 44, 58, lines: 5);
    _shadow(46, 24, 48, 62, 4);
    _fillRR(46, 24, 48, 62, 4, _paper);
    // صورة داخل الملف
    _fillRR(52, 32, 36, 30, 3, accent.withValues(alpha: 0.18));
    final m = Path()
      ..moveTo(52 * _k, 62 * _k)
      ..lineTo(64 * _k, 46 * _k)
      ..lineTo(72 * _k, 55 * _k)
      ..lineTo(78 * _k, 49 * _k)
      ..lineTo(88 * _k, 62 * _k)
      ..close();
    _c.drawPath(m, Paint()..color = accent);
    _c.drawCircle(Offset(80 * _k, 39 * _k), 3.6 * _k, Paint()..color = const Color(0xFFFBBF24));
    _line(54, 70, 86, 70, _ink, 2.6);
    _line(54, 77, 76, 77, _ink, 2.6);
  }

  void _scan() {
    _brackets(48, 6, 64, 88, 14);
    _sheet(58, 14, 44, 70, lines: 5);
    final y = 50.0;
    _c.drawRect(
        _r(52, y - 10, 56, 10),
        Paint()
          ..shader = LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [accent.withValues(alpha: 0), accent.withValues(alpha: 0.28)])
              .createShader(_r(52, y - 10, 56, 10)));
    _line(44, y, 116, y, accent, 3);
  }

  void _documents() {
    _shadow(60, 14, 70, 44, 6);
    _fillRR(60, 14, 70, 44, 6, _paperEdge);
    _line(70, 26, 110, 26, _ink, 2.4);
    _line(70, 34, 100, 34, _ink, 2.4);
    _shadow(30, 36, 78, 50, 6);
    _fillRR(30, 36, 78, 50, 6, _paper);
    _fillRR(30, 36, 78, 10, 6, accent);
    _fillRR(30, 42, 78, 4, 0, accent);
    _fillRR(38, 52, 22, 26, 3, accent.withValues(alpha: 0.2));
    _person(49, 66, 18, _darkInk);
    _line(66, 56, 100, 56, _ink, 2.6);
    _line(66, 64, 96, 64, _ink, 2.6);
    _line(66, 72, 88, 72, _ink, 2.6);
    final stamp = Paint()
      ..color = const Color(0xFFEF4444)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6 * _k;
    _c.drawCircle(Offset(112 * _k, 80 * _k), 10 * _k, stamp);
    _c.drawCircle(Offset(112 * _k, 80 * _k), 5 * _k, stamp..strokeWidth = 1.8 * _k);
  }

  void _photos() {
    for (var r = 0; r < 2; r++) {
      for (var c = 0; c < 3; c++) {
        final x = 37.0 + c * 30;
        final y = 14.0 + r * 38;
        final hi = r == 0 && c == 1;
        _shadow(x, y, 26, 34, 3);
        _fillRR(x, y, 26, 34, 3, hi ? accent : _paper);
        _person(x + 13, y + 18, 20, hi ? Colors.white : _darkInk);
      }
    }
  }

  void _printer() {
    // واي فاي
    final wifi = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.4 * _k;
    for (var i = 0; i < 3; i++) {
      final r = 7.0 + i * 7;
      _c.drawArc(Rect.fromCircle(center: Offset(80 * _k, 24 * _k), radius: r * _k),
          -math.pi * 0.8, math.pi * 0.6, false, wifi);
    }
    _c.drawCircle(Offset(80 * _k, 24 * _k), 3 * _k, Paint()..color = accent);
    _fillRR(56, 34, 48, 10, 2, const Color(0xFF6B7280));
    _shadow(44, 40, 72, 32, 8);
    _fillRR(44, 40, 72, 32, 8, const Color(0xFF4B5563));
    _c.drawCircle(Offset(106 * _k, 48 * _k), 2.8 * _k, Paint()..color = accent);
    _fillRR(54, 60, 52, 10, 2, const Color(0xFF1F2937));
    // ورقة خارجة
    final paper = Path()
      ..moveTo(58 * _k, 64 * _k)
      ..lineTo(102 * _k, 64 * _k)
      ..lineTo(106 * _k, 92 * _k)
      ..lineTo(54 * _k, 92 * _k)
      ..close();
    _c.drawPath(paper, Paint()..color = _paper);
    _line(62, 74, 98, 74, _ink, 2.4);
    _line(63, 81, 97, 81, _ink, 2.4);
    _line(64, 88, 84, 88, _ink, 2.4);
  }

  void _themes() {
    final p = Path()
      ..moveTo(60 * _k, 20 * _k)
      ..cubicTo(98 * _k, 4 * _k, 132 * _k, 32 * _k, 118 * _k, 60 * _k)
      ..cubicTo(110 * _k, 76 * _k, 94 * _k, 66 * _k, 86 * _k, 78 * _k)
      ..cubicTo(78 * _k, 92 * _k, 42 * _k, 90 * _k, 36 * _k, 66 * _k)
      ..cubicTo(30 * _k, 44 * _k, 42 * _k, 28 * _k, 60 * _k, 20 * _k)
      ..close();
    _c.drawPath(p.shift(Offset(1.5 * _k, 3 * _k)), Paint()..color = Colors.black.withValues(alpha: 0.25));
    _c.drawPath(p, Paint()..color = _paper);
    for (final d in const [
      (52.0, 56.0, Color(0xFFEF4444)),
      (64.0, 34.0, Color(0xFFFBBF24)),
      (86.0, 26.0, Color(0xFF22C55E)),
      (56.0, 74.0, Color(0xFF3B82F6)),
    ]) {
      _c.drawCircle(Offset(d.$1 * _k, d.$2 * _k), 7 * _k, Paint()..color = d.$3);
    }
    // فرشاة
    _line(84, 82, 116, 40, const Color(0xFF1F2937), 5);
    final tip = Path()
      ..moveTo(112 * _k, 42 * _k)
      ..lineTo(124 * _k, 24 * _k)
      ..lineTo(120 * _k, 40 * _k)
      ..close();
    _c.drawPath(tip, Paint()..color = const Color(0xFFB7794A));
    _line(110, 46, 116, 38, const Color(0xFF9CA3AF), 5.5);
  }

  void _copy() {
    _sheet(30, 18, 40, 54, lines: 5, fold: false);
    // سهم
    final arrow = Path()
      ..moveTo(76 * _k, 40 * _k)
      ..lineTo(86 * _k, 40 * _k)
      ..lineTo(86 * _k, 33 * _k)
      ..lineTo(98 * _k, 45 * _k)
      ..lineTo(86 * _k, 57 * _k)
      ..lineTo(86 * _k, 50 * _k)
      ..lineTo(76 * _k, 50 * _k)
      ..close();
    _c.drawPath(arrow, Paint()..color = accent);
    _sheet(104, 22, 40, 54, lines: 5);
    _line(136, 12, 138, 6, accent, 2.6);
    _line(141, 15, 146, 10, accent, 2.6);
    _line(130, 11, 129, 5, accent, 2.6);
  }

  void _photo() {
    _brackets(52, 8, 56, 84, 12);
    _sheet(60, 16, 40, 68, lines: 5, fold: false);
  }

  @override
  bool shouldRepaint(_ArtPainter old) =>
      old.art != art || old.accent != accent || old.dark != dark;
}
