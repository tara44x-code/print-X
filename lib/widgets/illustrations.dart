import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/neon_theme.dart';

/// رسومات نيون خطية مرسومة بالكود، تتلون حسب الثيم.
enum Art { files, scan, documents, photos, printer, themes, copy }

class NeonArt extends StatelessWidget {
  const NeonArt(this.art, {super.key, this.primary, this.secondary});
  final Art art;
  final Color? primary;
  final Color? secondary;

  @override
  Widget build(BuildContext context) {
    final t = NeonScope.of(context);
    return CustomPaint(
      painter: _ArtPainter(
        art,
        primary ?? t.palette.primary,
        secondary ?? t.palette.secondary,
        t.glow,
        t.palette.dark,
      ),
      child: const SizedBox.expand(),
    );
  }
}

class _ArtPainter extends CustomPainter {
  _ArtPainter(this.art, this.a, this.b, this.glow, this.dark);
  final Art art;
  final Color a;
  final Color b;
  final double glow;
  final bool dark;

  late Canvas _c;
  late double _k;

  Paint _stroke(Color c, double w, {bool blur = false}) => Paint()
    ..color = blur ? c.withValues(alpha: 0.55 * glow) : c
    ..style = PaintingStyle.stroke
    ..strokeWidth = (blur ? w * 2.6 : w) * _k
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..maskFilter = blur ? MaskFilter.blur(BlurStyle.normal, 4 * _k) : null;

  Paint _fill(Color c, [double alpha = 1]) => Paint()..color = c.withValues(alpha: alpha);

  /// يرسم المسار مرتين: توهج ثم خط واضح.
  void _neon(Path p, Color c, [double w = 2.4]) {
    if (glow > 0.05) _c.drawPath(p, _stroke(c, w, blur: true));
    _c.drawPath(p, _stroke(c, w));
  }

  Path _rr(double x, double y, double w, double h, double r) => Path()
    ..addRRect(RRect.fromRectAndRadius(
        Rect.fromLTWH(x * _k, y * _k, w * _k, h * _k), Radius.circular(r * _k)));

  Path _line(List<Offset> pts) {
    final p = Path()..moveTo(pts.first.dx * _k, pts.first.dy * _k);
    for (final o in pts.skip(1)) {
      p.lineTo(o.dx * _k, o.dy * _k);
    }
    return p;
  }

  Path _circle(double x, double y, double r) =>
      Path()..addOval(Rect.fromCircle(center: Offset(x * _k, y * _k), radius: r * _k));

  Path _arc(double x, double y, double r, double start, double sweep) => Path()
    ..addArc(Rect.fromCircle(center: Offset(x * _k, y * _k), radius: r * _k), start, sweep);

  void _textLines(double x, double y, double w, int n, Color c, {double gap = 7}) {
    for (var i = 0; i < n; i++) {
      final lw = w * (i == n - 1 ? 0.55 : (i.isEven ? 1 : 0.82));
      _c.drawPath(_line([Offset(x, y + i * gap), Offset(x + lw, y + i * gap)]),
          _stroke(c.withValues(alpha: 0.75), 1.6));
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    // مساحة رسم 160×100 تتوسط الحجم المتاح.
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
    }
    canvas.restore();
  }

  void _files() {
    _c.drawPath(_rr(62, 12, 50, 66, 6), _fill(b, 0.08));
    _neon(_rr(62, 12, 50, 66, 6), b, 2);
    _textLines(70, 26, 34, 5, b);
    _c.drawPath(_rr(42, 22, 50, 66, 6), _fill(dark ? Colors.black : Colors.white, 0.6));
    _neon(_rr(42, 22, 50, 66, 6), a);
    // صورة: جبل وشمس
    _neon(_line(const [Offset(48, 72), Offset(60, 56), Offset(68, 66), Offset(76, 58), Offset(86, 72)]),
        a, 2);
    _c.drawPath(_circle(78, 38, 5), _fill(b, 0.9));
    _neon(_rr(48, 30, 38, 44, 3), a.withValues(alpha: 0.5), 1.2);
  }

  void _scan() {
    _neon(_rr(52, 6, 56, 88, 10), a);
    _neon(_line(const [Offset(74, 12), Offset(86, 12)]), a, 2);
    // ورقة داخل الإطار
    _c.drawPath(_rr(62, 24, 36, 50, 3), _fill(a, 0.08));
    _textLines(67, 33, 26, 5, a, gap: 6.5);
    // زوايا التحديد
    for (final c in const [
      [Offset(58, 28), Offset(58, 20), Offset(66, 20)],
      [Offset(94, 20), Offset(102, 20), Offset(102, 28)],
      [Offset(102, 70), Offset(102, 78), Offset(94, 78)],
      [Offset(66, 78), Offset(58, 78), Offset(58, 70)],
    ]) {
      _neon(_line(c), b, 2.4);
    }
    // ليزر المسح
    _neon(_line(const [Offset(54, 52), Offset(106, 52)]), b, 2);
    _c.drawRect(Rect.fromLTWH(56 * _k, 52 * _k, 48 * _k, 10 * _k), Paint()
      ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [b.withValues(alpha: 0.35), b.withValues(alpha: 0)])
          .createShader(Rect.fromLTWH(56 * _k, 52 * _k, 48 * _k, 10 * _k)));
  }

  void _documents() {
    // بطاقة خلفية
    _c.drawPath(_rr(58, 14, 70, 44, 6), _fill(b, 0.08));
    _neon(_rr(58, 14, 70, 44, 6), b, 2);
    _textLines(66, 26, 40, 3, b);
    // بطاقة أمامية
    _c.drawPath(_rr(32, 38, 76, 48, 6), _fill(dark ? Colors.black : Colors.white, 0.7));
    _neon(_rr(32, 38, 76, 48, 6), a);
    _neon(_circle(50, 56, 7), a, 2);
    _neon(_arc(50, 76, 12, math.pi, math.pi), a, 2);
    _textLines(66, 52, 32, 4, a, gap: 7);
    // ختم
    _neon(_circle(112, 80, 10), b, 2);
    _neon(_circle(112, 80, 5.5), b, 1.4);
  }

  void _photos() {
    for (var i = 0; i < 3; i++) {
      final x = 34.0 + i * 32;
      final c = i == 1 ? b : a;
      _c.drawPath(_rr(x, 18, 26, 34, 3), _fill(c, 0.08));
      _neon(_rr(x, 18, 26, 34, 3), c, 2);
      _neon(_circle(x + 13, 30, 5), c, 1.8);
      _neon(_arc(x + 13, 50, 10, math.pi, math.pi), c, 1.8);
    }
    for (var i = 0; i < 3; i++) {
      final x = 34.0 + i * 32;
      _neon(_rr(x, 58, 26, 34, 3), (i == 1 ? b : a).withValues(alpha: 0.45), 1.6);
    }
  }

  void _printer() {
    // موجات واي فاي
    for (var i = 0; i < 3; i++) {
      _neon(_arc(80, 30, 8.0 + i * 8, -math.pi * 0.78, math.pi * 0.56),
          b.withValues(alpha: 1 - i * 0.22), 2);
    }
    _c.drawCircle(Offset(80 * _k, 30 * _k), 2.6 * _k, _fill(b));
    _c.drawPath(_rr(48, 44, 64, 30, 7), _fill(a, 0.08));
    _neon(_rr(48, 44, 64, 30, 7), a);
    _c.drawCircle(Offset(102 * _k, 52 * _k), 2.4 * _k, _fill(b));
    _c.drawPath(_rr(58, 66, 44, 28, 2), _fill(dark ? Colors.black : Colors.white, 0.8));
    _neon(_line(const [Offset(58, 68), Offset(58, 94), Offset(102, 94), Offset(102, 68)]), b, 2);
    _textLines(64, 76, 30, 3, b, gap: 6);
  }

  void _themes() {
    final p = Path()
      ..moveTo(60 * _k, 22 * _k)
      ..cubicTo(96 * _k, 4 * _k, 132 * _k, 34 * _k, 118 * _k, 62 * _k)
      ..cubicTo(110 * _k, 78 * _k, 94 * _k, 66 * _k, 86 * _k, 78 * _k)
      ..cubicTo(78 * _k, 92 * _k, 44 * _k, 90 * _k, 38 * _k, 66 * _k)
      ..cubicTo(32 * _k, 44 * _k, 44 * _k, 30 * _k, 60 * _k, 22 * _k)
      ..close();
    _c.drawPath(p, _fill(a, 0.08));
    _neon(p, a);
    final dots = [(62.0, 38.0, a), (84.0, 28.0, b), (104.0, 42.0, a), (54.0, 60.0, b)];
    for (final d in dots) {
      _c.drawCircle(Offset(d.$1 * _k, d.$2 * _k), 6 * _k, _fill(d.$3, 0.9));
      if (glow > 0.05) {
        _c.drawCircle(Offset(d.$1 * _k, d.$2 * _k), 9 * _k, Paint()
          ..color = d.$3.withValues(alpha: 0.35 * glow)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 5 * _k));
      }
    }
    _neon(_line(const [Offset(80, 84), Offset(128, 26)]), b, 2.4);
  }

  void _copy() {
    _c.drawPath(_rr(28, 18, 40, 56, 4), _fill(a, 0.08));
    _neon(_rr(28, 18, 40, 56, 4), a);
    _textLines(34, 30, 28, 5, a);
    _neon(_line(const [Offset(74, 46), Offset(90, 46)]), b, 2.4);
    _neon(_line(const [Offset(84, 40), Offset(90, 46), Offset(84, 52)]), b, 2.4);
    _neon(_rr(104, 24, 40, 56, 4), a.withValues(alpha: 0.6), 1.8);
    _c.drawPath(_rr(98, 30, 40, 56, 4), _fill(dark ? Colors.black : Colors.white, 0.7));
    _neon(_rr(98, 30, 40, 56, 4), a);
    _textLines(104, 42, 28, 5, a);
  }

  @override
  bool shouldRepaint(_ArtPainter old) =>
      old.art != art || old.a != a || old.b != b || old.glow != glow || old.dark != dark;
}
