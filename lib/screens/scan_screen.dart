import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/scan_engine.dart';
import '../services/scan_worker.dart';
import '../services/sources.dart';
import '../theme/neon_theme.dart';
import '../widgets/neon.dart';
import 'pickers.dart';

/// نتيجة المسح: صورة JPEG جاهزة للطباعة.
class ScanResult {
  ScanResult(this.jpeg, this.w, this.h, this.filter);
  final Uint8List jpeg;
  final int w;
  final int h;
  final ScanFilter filter;
}

/// نوع المسح: بطاقة بحجم ثابت أو مستند/كتاب.
class ScanTarget {
  const ScanTarget.card({required this.aspect, required this.outW, this.key = 'card'});
  const ScanTarget.document({this.key = 'doc'})
      : aspect = null,
        outW = null;

  /// العرض ÷ الارتفاع للناتج (للبطاقات).
  final double? aspect;
  final int? outW;

  /// مفتاح حفظ الفلتر الأخير (يبقى ثابت للصور اللي بعدها).
  final String key;

  bool get isCard => aspect != null;
}

Future<ui.Image> scanToUi(ScanImage im) {
  final c = Completer<ui.Image>();
  ui.decodeImageFromPixels(im.data, im.w, im.h, ui.PixelFormat.rgba8888, c.complete);
  return c.future;
}

Future<ScanFilter> lastFilter(String key, ScanFilter fallback) async {
  final p = await SharedPreferences.getInstance();
  final i = p.getInt('scan_filter_$key');
  return i == null || i < 0 || i >= ScanFilter.values.length ? fallback : ScanFilter.values[i];
}

/// شاشة الماسح: تحديد الحواف ← الفلتر ← تم.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key, required this.bytes, required this.target, required this.title});

  final Uint8List bytes;
  final ScanTarget target;
  final String title;

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  ScanImage? _src;
  ui.Image? _srcUi;
  List<Pt>? _quad;
  bool _autoFound = false;
  bool _edgeStage = true;
  bool _busy = true;
  String? _error;

  ScanImage? _warped; // معاينة بعد القص
  List<ui.Image>? _filterThumbs;
  ui.Image? _preview;
  ScanFilter _filter = ScanFilter.enhanced;
  double _brightness = 0;
  double _contrast = 1;
  int _previewToken = 0;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final fallback =
          widget.target.isCard ? ScanFilter.enhanced : ScanFilter.bwColorInk;
      _filter = await lastFilter(widget.target.key, fallback);
      final decoded = await decodeUiImage(widget.bytes);
      final scaled = await renderImage(decoded, maxSide: 2400);
      decoded.dispose();
      final bd = await scaled.toByteData(format: ui.ImageByteFormat.rawRgba);
      _src = (data: bd!.buffer.asUint8List(), w: scaled.width, h: scaled.height);
      _srcUi = scaled;
      final q = await ScanWorker.detect(_src!);
      _autoFound = q != null;
      _quad = q ?? defaultQuad(_src!.w, _src!.h);
      if (mounted) setState(() => _busy = false);
    } catch (e) {
      if (mounted) setState(() => _error = 'تعذر فتح الصورة');
    }
  }

  @override
  void dispose() {
    _srcUi?.dispose();
    _preview?.dispose();
    for (final t in _filterThumbs ?? const <ui.Image>[]) {
      t.dispose();
    }
    super.dispose();
  }

  /// للبطاقات: إذا الرباعي عمودي والبطاقة أفقية، ندوّر ترتيب الزوايا.
  List<Pt> _orientedQuad() {
    final q = _quad!;
    final a = widget.target.aspect;
    if (a == null) return q;
    final w = (q[0].dist(q[1]) + q[3].dist(q[2])) / 2;
    final h = (q[0].dist(q[3]) + q[1].dist(q[2])) / 2;
    if ((a >= 1) != (w >= h)) return [q[3], q[0], q[1], q[2]];
    return q;
  }

  ({int w, int h}) _outSize(int maxSide) {
    final a = widget.target.aspect;
    if (a != null) {
      final full = widget.target.outW!;
      final w = math.min(full, maxSide);
      return (w: w, h: (w / a).round());
    }
    return outputSizeFor(_orientedQuad(), maxSide: maxSide);
  }

  Future<void> _toFilters() async {
    setState(() => _busy = true);
    final size = _outSize(1000);
    _warped = await ScanWorker.warp(_src!, _orientedQuad(), size.w, size.h);
    final thumbs = await ScanWorker.previews(_warped!, 180);
    final uiThumbs = [for (final t in thumbs) await scanToUi(t)];
    for (final t in _filterThumbs ?? const <ui.Image>[]) {
      t.dispose();
    }
    _filterThumbs = uiThumbs;
    await _refreshPreview();
    if (mounted) {
      setState(() {
        _edgeStage = false;
        _busy = false;
      });
    }
  }

  Future<void> _refreshPreview() async {
    final token = ++_previewToken;
    final f = await ScanWorker.filter(_warped!, _filter,
        brightness: _brightness, contrast: _contrast);
    if (token != _previewToken) return;
    final img = await scanToUi(f);
    if (!mounted || token != _previewToken) {
      img.dispose();
      return;
    }
    setState(() {
      _preview?.dispose();
      _preview = img;
    });
  }

  Future<void> _rotate() async {
    setState(() => _busy = true);
    final r = await ScanWorker.rotate(_src!);
    final rUi = await scanToUi(r);
    _srcUi?.dispose();
    _src = r;
    _srcUi = rUi;
    final q = await ScanWorker.detect(r);
    _autoFound = q != null;
    _quad = q ?? defaultQuad(r.w, r.h);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _redetect() async {
    setState(() => _busy = true);
    final q = await ScanWorker.detect(_src!);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (q != null) {
        _quad = q;
        _autoFound = true;
      } else {
        showNeonSnack(context, 'ما گدرت أحدد الحواف تلقائياً، حددها بإيدك', error: true);
      }
    });
  }

  Future<void> _done() async {
    setState(() => _busy = true);
    try {
      final size = _outSize(widget.target.isCard ? widget.target.outW! : 2400);
      final full = await ScanWorker.warp(_src!, _orientedQuad(), size.w, size.h);
      final filtered = await ScanWorker.filter(full, _filter,
          brightness: _brightness, contrast: _contrast);
      final jpeg = await rgbaToJpeg(filtered.data, filtered.w, filtered.h, quality: 90);
      final p = await SharedPreferences.getInstance();
      await p.setInt('scan_filter_${widget.target.key}', _filter.index);
      if (mounted) Navigator.pop(context, ScanResult(jpeg, filtered.w, filtered.h, _filter));
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showNeonSnack(context, 'صار خطأ بالمعالجة', error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = NeonScope.of(context).palette;
    Widget body;
    if (_error != null) {
      body = Center(child: Text(_error!));
    } else if (_src == null || _quad == null) {
      body = Center(child: CircularProgressIndicator(color: p.primary));
    } else if (_edgeStage) {
      body = _edgeView(p);
    } else {
      body = _filterView(p);
    }
    return PopScope(
      canPop: _edgeStage,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _edgeStage = true);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: NeonBackground(
          child: SafeArea(
            child: Stack(
              children: [
                Positioned.fill(child: body),
                if (_busy && _src != null)
                  Positioned.fill(
                    child: ColoredBox(
                      color: p.background.withValues(alpha: 0.45),
                      child: Center(child: CircularProgressIndicator(color: p.primary)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _edgeView(NeonPalette p) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(
            _autoFound
                ? 'حددت الحواف تلقائياً ✨ اسحب الزوايا إذا تحتاج تعديل'
                : 'اسحب الزوايا الأربع على حواف الورقة',
            textAlign: TextAlign.center,
            style: TextStyle(color: p.muted),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: _CornerEditor(
              image: _srcUi!,
              quad: _quad!,
              color: p.primary,
              onChanged: (q) => setState(() => _quad = q),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: _ToolButton(
                        icon: Icons.auto_fix_high_rounded, label: 'تلقائي', onTap: _redetect),
                  ),
                  Expanded(
                    child: _ToolButton(
                      icon: Icons.fullscreen_rounded,
                      label: 'كامل الصورة',
                      onTap: () => setState(
                          () => _quad = defaultQuad(_src!.w, _src!.h, inset: 0)),
                    ),
                  ),
                  Expanded(
                    child: _ToolButton(
                        icon: Icons.rotate_90_degrees_cw_rounded, label: 'تدوير', onTap: _rotate),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              NeonButton(
                label: 'التالي: الفلتر',
                icon: Icons.arrow_forward_rounded,
                onPressed: _busy ? null : _toFilters,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _filterView(NeonPalette p) {
    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: _preview == null
                  ? CircularProgressIndicator(color: p.primary)
                  : Container(
                      decoration: BoxDecoration(
                        boxShadow: neonGlow(p.primary, 0.5, spread: 0.6),
                      ),
                      child: RawImage(image: _preview, fit: BoxFit.contain),
                    ),
            ),
          ),
        ),
        SizedBox(
          height: 112,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: ScanFilter.values.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (_, i) {
              final f = ScanFilter.values[i];
              final sel = f == _filter;
              return GestureDetector(
                onTap: () {
                  setState(() => _filter = f);
                  _refreshPreview();
                },
                child: Column(
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: 64,
                      height: 80,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: sel ? p.primary : p.text.withValues(alpha: 0.2),
                            width: sel ? 2.5 : 1),
                        boxShadow: sel ? neonGlow(p.primary, 0.7, spread: 0.4) : null,
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: _filterThumbs == null
                          ? null
                          : RawImage(image: _filterThumbs![i], fit: BoxFit.cover),
                    ),
                    const SizedBox(height: 4),
                    Text(f.label,
                        style: TextStyle(
                            fontSize: 11,
                            color: sel ? p.primary : p.text,
                            fontWeight: sel ? FontWeight.w800 : FontWeight.w500)),
                  ],
                ),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              _SliderRow(
                icon: Icons.light_mode_rounded,
                value: _brightness,
                min: -80,
                max: 80,
                onChanged: (v) => setState(() => _brightness = v),
                onEnd: (_) => _refreshPreview(),
              ),
              _SliderRow(
                icon: Icons.contrast_rounded,
                value: _contrast,
                min: 0.6,
                max: 1.6,
                onChanged: (v) => setState(() => _contrast = v),
                onEnd: (_) => _refreshPreview(),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Row(
            children: [
              Expanded(
                child: NeonButton(
                  label: 'الحواف',
                  icon: Icons.crop_rounded,
                  outlined: true,
                  onPressed: () => setState(() => _edgeStage = true),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: NeonButton(
                  label: 'تم',
                  icon: Icons.check_rounded,
                  busy: _busy,
                  onPressed: _done,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = NeonScope.of(context).palette;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: [
            Icon(icon, color: p.primary),
            const SizedBox(height: 2),
            Text(label, style: TextStyle(color: p.text, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.icon,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    required this.onEnd,
  });

  final IconData icon;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onEnd;

  @override
  Widget build(BuildContext context) {
    final p = NeonScope.of(context).palette;
    return Row(
      children: [
        Icon(icon, color: p.muted, size: 20),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            onChanged: onChanged,
            onChangeEnd: onEnd,
          ),
        ),
      ],
    );
  }
}

/// عرض الصورة مع 4 زوايا قابلة للسحب.
class _CornerEditor extends StatelessWidget {
  const _CornerEditor({
    required this.image,
    required this.quad,
    required this.color,
    required this.onChanged,
  });

  final ui.Image image;
  final List<Pt> quad;
  final Color color;
  final ValueChanged<List<Pt>> onChanged;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final k = math.min(box.maxWidth / image.width, box.maxHeight / image.height);
      final dw = image.width * k;
      final dh = image.height * k;
      final ox = (box.maxWidth - dw) / 2;
      final oy = (box.maxHeight - dh) / 2;
      Offset toView(Pt p) => Offset(ox + p.x * k, oy + p.y * k);

      return Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: ox,
              top: oy,
              width: dw,
              height: dh,
              child: RawImage(image: image, fit: BoxFit.fill),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _QuadPainter([for (final p in quad) toView(p)], color,
                      Rect.fromLTWH(ox, oy, dw, dh)),
                ),
              ),
            ),
            for (var i = 0; i < 4; i++)
              Positioned(
                left: toView(quad[i]).dx - 22,
                top: toView(quad[i]).dy - 22,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanUpdate: (d) {
                    final q = List<Pt>.of(quad);
                    final nx = (quad[i].x + d.delta.dx / k).clamp(0.0, image.width.toDouble());
                    final ny = (quad[i].y + d.delta.dy / k).clamp(0.0, image.height.toDouble());
                    q[i] = Pt(nx, ny);
                    onChanged(q);
                  },
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Center(
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: color.withValues(alpha: 0.35),
                          border: Border.all(color: color, width: 2.5),
                          boxShadow: [BoxShadow(color: color, blurRadius: 10)],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    });
  }
}

class _QuadPainter extends CustomPainter {
  _QuadPainter(this.pts, this.color, this.imageRect);
  final List<Offset> pts;
  final Color color;
  final Rect imageRect;

  @override
  void paint(Canvas canvas, Size size) {
    final quad = Path()..addPolygon(pts, true);
    final shade = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(imageRect)
      ..addPath(quad, Offset.zero);
    canvas.drawPath(shade, Paint()..color = Colors.black.withValues(alpha: 0.45));
    canvas.drawPath(
        quad,
        Paint()
          ..color = color.withValues(alpha: 0.6)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
    canvas.drawPath(
        quad,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2);
  }

  @override
  bool shouldRepaint(_QuadPainter old) => old.pts != pts || old.color != color;
}

/// يلتقط صورة (كاميرا/معرض/ملف) ويفتح الماسح عليها.
Future<ScanResult?> captureAndScan(BuildContext context,
    {required ScanTarget target, required String title}) async {
  final raw = await pickSingleImage(context);
  if (raw == null || !context.mounted) return null;
  return Navigator.push<ScanResult>(
    context,
    MaterialPageRoute(builder: (_) => ScanScreen(bytes: raw, target: target, title: title)),
  );
}
